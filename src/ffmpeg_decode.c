#ifdef CID(open_av)
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/error.h>
#include <libavutil/mathematics.h>
#include <libswresample/swresample.h>
#include <pthread.h>
#include <stdatomic.h>
#include <alsa/asoundlib.h>

static atomic_bool playtone_cache_quitting;
static pthread_mutex_t playtone_cache_gate = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t playtone_cache_idle = PTHREAD_COND_INITIALIZER;
static unsigned playtone_cache_active;

// Only the playback worker owns this decoder. Each effect returns the same
// affine reader, except close, which consumes it. No FFmpeg call owns ALSA.
typedef struct PlaytonePump PlaytonePump;

typedef struct {
  AVFormatContext *input;
  AVCodecContext *codec;
  SwrContext *resampler;
  AVPacket *packet;
  AVFrame *frame;
  AVChannelLayout layout;
  int rate, format, stream, source_rate;
  int input_eof, codec_eof, resampler_eof;
  bool cache_job, remote;
  const atomic_bool *open_cancel;
  int64_t seek_us;
  uint64_t deadline;
  int16_t *samples;
  size_t capacity;
  int offset, frames;
  atomic_bool interrupt;
  PlaytonePump *pump;
} PlaytoneAv;

// Set while a cache-fill decode runs on this thread, so test fixtures can
// tell fill opens apart from playback opens.
_Thread_local bool playtone_cache_reader;

typedef struct {
  PlaytoneAv *reader;
  char *source, *agent;
  unsigned start_ms, rate;
  int error;
} PlaytoneAvOpen;

static int playtone_av_interrupted(void *opaque) {
  PlaytoneAv *reader = opaque;
  return atomic_load_explicit(&reader->interrupt, memory_order_relaxed) ||
    (reader->open_cancel && atomic_load_explicit(reader->open_cancel, memory_order_relaxed)) ||
    (reader->cache_job && atomic_load(&playtone_cache_quitting)) || io_tick() >= reader->deadline;
}

static void playtone_av_deadline(PlaytoneAv *reader) {
  reader->deadline = io_tick() + (reader->remote ? UINT64_C(63000000000) : UINT64_C(6500000000));
}

static void playtone_av_free(PlaytoneAv *reader) {
  swr_free(&reader->resampler);
  av_channel_layout_uninit(&reader->layout);
  av_frame_free(&reader->frame);
  av_packet_free(&reader->packet);
  avcodec_free_context(&reader->codec);
  avformat_close_input(&reader->input);
  av_free(reader->samples);
  free(reader);
}

static int playtone_av_options(AVDictionary **options, const char *agent) {
  if (*agent == '\0') {
    return av_dict_set(options, "protocol_whitelist", "file", 0);
  }

  const char *const entries[][2] = {
    {"protocol_whitelist", "https,tls,tcp,httpproxy"},
    {"tls_verify", "1"}, {"rw_timeout", "6000000"}, {"user_agent", agent},
    {"reconnect", "1"}, {"reconnect_on_network_error", "1"},
    {"reconnect_on_http_error", "408,429,500,502,503,504"}, {"reconnect_max_retries", "5"},
    {"reconnect_delay_max", "15"}, {"reconnect_delay_total_max", "26"}
  };
  for (size_t i = 0; i < sizeof(entries) / sizeof(entries[0]); ++i) {
    int rc = av_dict_set(options, entries[i][0], entries[i][1], 0);
    if (rc < 0) return rc;
  }
  return 0;
}

static int playtone_av_init(PlaytoneAvOpen *request) {
  PlaytoneAv *reader = request->reader;
  reader->rate = (int)request->rate;
  reader->input = avformat_alloc_context();
  reader->packet = av_packet_alloc();
  reader->frame = av_frame_alloc();
  if (!reader->input || !reader->packet || !reader->frame) return AVERROR(ENOMEM);

  reader->input->interrupt_callback = (AVIOInterruptCB){playtone_av_interrupted, reader};
  reader->input->error_recognition = AV_EF_EXPLODE;
  AVDictionary *options = NULL;
  int rc = playtone_av_options(&options, request->agent);
  if (rc >= 0) rc = avformat_open_input(&reader->input, request->source, NULL, &options);
  av_dict_free(&options);
  if (rc < 0) return rc;
  rc = avformat_find_stream_info(reader->input, NULL);
  if (rc < 0) return rc;

  reader->stream = -1;
  for (unsigned i = 0; i < reader->input->nb_streams; ++i) {
    AVStream *stream = reader->input->streams[i];
    if (reader->stream < 0 && stream->codecpar->codec_type == AVMEDIA_TYPE_AUDIO) {
      reader->stream = (int)i;
    } else {
      stream->discard = AVDISCARD_ALL;
    }
  }
  if (reader->stream < 0) return AVERROR_STREAM_NOT_FOUND;

  AVStream *stream = reader->input->streams[reader->stream];
  const AVCodec *decoder = avcodec_find_decoder(stream->codecpar->codec_id);
  if (!decoder) return AVERROR_DECODER_NOT_FOUND;
  reader->codec = avcodec_alloc_context3(decoder);
  if (!reader->codec) return AVERROR(ENOMEM);
  rc = avcodec_parameters_to_context(reader->codec, stream->codecpar);
  if (rc < 0) return rc;
  reader->codec->pkt_timebase = stream->time_base;
  reader->codec->err_recognition = AV_EF_EXPLODE;
  rc = avcodec_open2(reader->codec, decoder, NULL);
  if (rc < 0) return rc;

  reader->seek_us = AV_NOPTS_VALUE;
  if (request->start_ms > 0) {
    int64_t start = reader->input->start_time;
    if (start == AV_NOPTS_VALUE) start = 0;
    int64_t offset = (int64_t)request->start_ms * 1000;
    if (start > INT64_MAX - offset) return AVERROR(EOVERFLOW);
    reader->seek_us = start + offset;
    rc = avformat_seek_file(reader->input, -1, INT64_MIN, reader->seek_us, reader->seek_us, 0);
    if (rc < 0) return rc;
    avcodec_flush_buffers(reader->codec);
  }
  return 0;
}

static int playtone_av_resample(PlaytoneAv *reader, const uint8_t *const *input, int count) {
  int capacity = swr_get_out_samples(reader->resampler, count);
  if (capacity < 0) return capacity;
  // Keep allocations bounded even if the input declares unreasonable frame sizes.
  if (capacity > 192000) return AVERROR_INVALIDDATA;
  if ((size_t)capacity > reader->capacity) {
    int16_t *samples = av_realloc_array(reader->samples, (size_t)capacity * 2, sizeof(int16_t));
    if (!samples) return AVERROR(ENOMEM);
    reader->samples = samples;
    reader->capacity = (size_t)capacity;
  }

  uint8_t *output[] = {(uint8_t *)reader->samples};
  int rc = swr_convert(reader->resampler, output, capacity, input, count);
  if (rc < 0) return rc;
  reader->offset = 0;
  reader->frames = rc;
  return 0;
}

static int playtone_av_frame(PlaytoneAv *reader) {
  AVFrame *frame = reader->frame;
  const AVChannelLayout *layout = &frame->ch_layout;
  if (frame->flags & AV_FRAME_FLAG_CORRUPT || frame->sample_rate < 1 || frame->nb_samples < 1 ||
      layout->nb_channels < 1 || layout->nb_channels > 64) return AVERROR_INVALIDDATA;

  int skip = 0;
  if (reader->seek_us != AV_NOPTS_VALUE) {
    if (frame->best_effort_timestamp == AV_NOPTS_VALUE) return AVERROR_INVALIDDATA;
    AVRational time_base = reader->input->streams[reader->stream]->time_base;
    AVRational sample_base = {1, frame->sample_rate};
    int64_t desired = av_rescale_q_rnd(reader->seek_us, AV_TIME_BASE_Q, sample_base, AV_ROUND_UP);
    int64_t at = av_rescale_q(frame->best_effort_timestamp, time_base, sample_base);
    if (desired >= at && (uint64_t)desired - (uint64_t)at >= (unsigned)frame->nb_samples) return 0;
    if (desired > at) skip = (int)(desired - at);
    reader->seek_us = AV_NOPTS_VALUE;
  }

  if (!reader->resampler) {
    AVChannelLayout stereo = AV_CHANNEL_LAYOUT_STEREO;
    int rc = av_channel_layout_copy(&reader->layout, layout);
    if (rc < 0) return rc;
    reader->format = frame->format;
    reader->source_rate = frame->sample_rate;
    rc = swr_alloc_set_opts2(&reader->resampler, &stereo, AV_SAMPLE_FMT_S16, reader->rate,
      &reader->layout, frame->format, frame->sample_rate, 0, NULL);
    if (rc < 0) return rc;
    rc = swr_init(reader->resampler);
    if (rc < 0) return rc;
  } else if (frame->format != reader->format || frame->sample_rate != reader->source_rate ||
      av_channel_layout_compare(layout, &reader->layout)) {
    return AVERROR_INPUT_CHANGED;
  }

  const uint8_t *input[64];
  int planar = av_sample_fmt_is_planar(frame->format);
  int channels = layout->nb_channels;
  int stride = av_get_bytes_per_sample(frame->format) * (planar ? 1 : channels);
  for (int i = 0; i < (planar ? channels : 1); ++i) {
    input[i] = frame->extended_data[i] + (size_t)skip * stride;
  }
  return playtone_av_resample(reader, input, frame->nb_samples - skip);
}

static int playtone_av_packet(PlaytoneAv *reader) {
  while (!playtone_av_interrupted(reader)) {
    AVIOContext *io = reader->input->pb;
    int rc = av_read_frame(reader->input, reader->packet);
    if (rc == AVERROR_EOF) {
      if (io && io->error < 0 && io->error != AVERROR_EOF) return io->error;
      reader->input_eof = 1;
      return avcodec_send_packet(reader->codec, NULL);
    }
    if (rc < 0) return rc;
    int selected = reader->packet->stream_index == reader->stream;
    if (selected) {
      rc = (reader->packet->flags & AV_PKT_FLAG_CORRUPT) ? AVERROR_INVALIDDATA :
        avcodec_send_packet(reader->codec, reader->packet);
    }
    av_packet_unref(reader->packet);
    if (selected) return rc;
  }
  return AVERROR(ETIMEDOUT);
}

static int playtone_av_fill(PlaytoneAv *reader) {
  while (reader->frames == reader->offset && !reader->resampler_eof) {
    if (playtone_av_interrupted(reader)) return AVERROR(ETIMEDOUT);
    if (reader->codec_eof) {
      if (reader->resampler) {
        int rc = playtone_av_resample(reader, NULL, 0);
        if (rc < 0) return rc;
      }
      reader->resampler_eof = reader->frames == reader->offset;
      continue;
    }

    int rc = avcodec_receive_frame(reader->codec, reader->frame);
    if (rc == AVERROR_EOF) {
      reader->codec_eof = 1;
      continue;
    }
    if (rc == AVERROR(EAGAIN) && !reader->input_eof) {
      rc = playtone_av_packet(reader);
    } else if (rc >= 0) {
      rc = playtone_av_frame(reader);
      av_frame_unref(reader->frame);
    }
    if (rc < 0) return rc;
  }
  return 0;
}

static void playtone_av_open_call(IoWork *w) {
  PlaytoneAvOpen *request = (void *)w->data;
  PlaytoneAv *reader = request->reader;
  reader->remote = *request->agent != '\0';
  reader->deadline = io_tick() + (reader->remote ? UINT64_C(12000000000) : UINT64_C(6500000000));

  int rc = playtone_av_init(request);
  // Keep the startup deadline and cancellation flag through the first PCM block.
  if (rc >= 0 && reader->remote) rc = playtone_av_fill(reader);
  if (reader->remote && io_tick() >= reader->deadline) rc = AVERROR(ETIMEDOUT);
  reader->open_cancel = NULL;
  request->error = rc;
  if (rc < 0) playtone_av_free(reader);
}

static uint64_t playtone_av_words(Term low, Term high) {
  return (uint64_t)(u32)low | ((uint64_t)(u32)high << 32);
}

#ifdef CID(new_open_signal)
static Term playtone_av_signal_new(Env e, Term *fields, IoWork *w) {
  (void)fields;
  (void)w;
  atomic_bool *signal = io_mem(malloc(sizeof(*signal)));
  atomic_init(signal, false);
  uint64_t bits = (uintptr_t)signal;
  return io_node(e, CID(OpenSignal), (u32)bits, (u32)(bits >> 32));
}

static Term playtone_av_signal_cancel(Env e, Term *fields, IoWork *w) {
  (void)e;
  (void)w;
  atomic_bool *signal = (void *)(uintptr_t)playtone_av_words(fields[0], fields[1]);
  atomic_store_explicit(signal, true, memory_order_relaxed);
  return term_pak(CID(Unit), 0);
}

static Term playtone_av_signal_free(Env e, Term *fields, IoWork *w) {
  (void)e;
  (void)w;
  free((void *)(uintptr_t)playtone_av_words(fields[0], fields[1]));
  return term_pak(CID(Unit), 0);
}
#endif

// Bend 2.0.40 does not provide custom opaque handle types. Reader is a
// private affine constructor with two machine words, packed only here.
static Term playtone_av_handle(Env e, PlaytoneAv *reader) {
  uint64_t pointer = (uintptr_t)reader;
  return io_node(e, CID(Reader), (u32)pointer, (u32)(pointer >> 32));
}

static PlaytoneAv *playtone_av_take(Env e, Term term) {
  Term words[2];
  spare_free(e, cls_fit(2), ctr_take(e, term, 2, words));
  return (PlaytoneAv *)(uintptr_t)playtone_av_words(words[0], words[1]);
}

static Term playtone_av_error(Env e, int code, const char *operation) {
  char detail[AV_ERROR_MAX_STRING_SIZE];
  char text[128];
  if (code == AVERROR_HTTP_FORBIDDEN) {
    return io_fail(e, 403, "Audio stream expired or was refused by YouTube (HTTP 403). Select the track again to resolve a fresh URL.");
  }
  if (code == AVERROR_HTTP_NOT_FOUND) {
    return io_fail(e, 404, "Audio stream is unavailable (HTTP 404).");
  }
  if (code == AVERROR_EXIT) code = AVERROR(ETIMEDOUT);
  av_strerror(code, detail, sizeof(detail));
  snprintf(text, sizeof(text), "FFmpeg could not %s the audio: %s.", operation, detail);
  return io_fail(e, (u32)(-(int64_t)code), text);
}

static Term playtone_av_open_pack(Env e, IoWork *w) {
  PlaytoneAvOpen *request = (void *)w->data;
  Term result = request->error < 0 ? playtone_av_error(e, request->error, "open") :
    io_done(e, playtone_av_handle(e, request->reader));
  free(request->agent);
  free(request->source);
  free(request);
  return result;
}

static Term playtone_av_open_run(Env e, Term *f, IoWork *w) {
  PlaytoneAvOpen *request = io_mem(calloc(1, sizeof(*request)));
  uint64_t length;
  request->source = io_cstr(e, f[0], &length);
  request->agent = io_cstr(e, f[1], &length);
  request->start_ms = (u32)f[2];
  request->rate = (u32)f[3];
  request->reader = io_mem(calloc(1, sizeof(*request->reader)));
  request->reader->open_cancel = (void *)(uintptr_t)playtone_av_words(f[4], f[5]);
  w->data = (void *)request;
  return io_work(w, playtone_av_open_call, playtone_av_open_pack);
}

#ifdef CID(read_pcm)
static void playtone_av_read_call(IoWork *w) {
  PlaytoneAv *reader = (void *)w->hand;
  playtone_av_deadline(reader);
  w->made = playtone_av_fill(reader);
}

static Term playtone_av_read_pack(Env e, IoWork *w) {
  PlaytoneAv *reader = (void *)w->hand;
  Term outcome;
  if (w->made < 0) {
    outcome = playtone_av_error(e, (int)w->made, "decode");
  } else {
    int count = reader->frames - reader->offset;
    if ((u64)count > w->word) count = (int)w->word;
    Term rest = term_pak(CID(None), 0);
    if (count > 0) {
      const int16_t *samples = reader->samples + reader->offset * 2;
      Term list = term_pak(CID(Nil), 0);
      for (int i = count * 2; i > 0; --i) {
        list = io_node(e, CID(Con), f32_rewrap(samples[i - 1] / 32768.0f), list);
      }
      reader->offset += count;
      rest = io_box(e, CID(Some), io_node(e, CID(Block), (Term)count, list));
    }
    outcome = io_done(e, rest);
  }
  return io_tup(e, playtone_av_handle(e, reader), outcome);
}

static Term playtone_av_read_run(Env e, Term *f, IoWork *w) {
  PlaytoneAv *reader = playtone_av_take(e, f[0]);
  if ((u32)f[1] == 0 || (u32)f[1] > 4096) {
    return io_tup(e, playtone_av_handle(e, reader), io_fail(e, EINVAL, "Invalid PCM block size."));
  }
  w->hand = (intptr_t)reader;
  w->word = (u32)f[1];
  return io_work(w, playtone_av_read_call, playtone_av_read_pack);
}
#endif

#ifdef CID(close_input)
static void playtone_av_close_call(IoWork *w) {
  PlaytoneAv *reader = (void *)w->hand;
  playtone_av_deadline(reader);
  playtone_av_free(reader);
}

static Term playtone_av_close_pack(Env e, IoWork *w) {
  return term_pak(CID(Unit), 0);
}

static Term playtone_av_close_run(Env e, Term *f, IoWork *w) {
  w->hand = (intptr_t)playtone_av_take(e, f[0]);
  return io_work(w, playtone_av_close_call, playtone_av_close_pack);
}
#endif

// Dedicated playback pump: one native thread decodes and writes to the
// device at the device's pace. Nothing here runs on the evaluator or the
// shared IO helper pool, so catalog, artwork, and cache work cannot stall
// the audio stream. Bend owns control through the atomics below.
typedef struct {
  snd_pcm_t *pcm;
  snd_pcm_uframes_t buffer_frames;
  PlaytonePump *pump;
} PlaytonePumpDev;

struct PlaytonePump {
  PlaytoneAv *reader;
  PlaytonePumpDev *dev;
  atomic_bool stop, abort, paused;
  _Atomic float gain;
  atomic_uint_fast64_t submitted;
  _Atomic unsigned int queued;
  atomic_int finished;
  char *cause;
};

static void playtone_pump_hush(const char *file, int line, const char *fn, int err, const char *fmt, ...) { (void)file; (void)line; (void)fn; (void)err; (void)fmt; }

static char *playtone_pump_dup(const char *text) {
  size_t n = strlen(text) + 1;
  char *copy = malloc(n);
  if (copy) memcpy(copy, text, n);
  return copy;
}

static char *playtone_pump_decode_cause(int code) {
  char detail[AV_ERROR_MAX_STRING_SIZE];
  char *text;
  if (code == AVERROR_HTTP_FORBIDDEN) return playtone_pump_dup("Audio stream expired or was refused by YouTube (HTTP 403). Select the track again to resolve a fresh URL.");
  if (code == AVERROR_HTTP_NOT_FOUND) return playtone_pump_dup("Audio stream is unavailable (HTTP 404).");
  if (code == AVERROR_EXIT) code = AVERROR(ETIMEDOUT);
  av_strerror(code, detail, sizeof(detail));
  text = malloc(strlen(detail) + 64);
  if (text) snprintf(text, strlen(detail) + 64, "FFmpeg could not decode the audio: %s.", detail);
  return text;
}

static int playtone_pump_write_all(PlaytonePump *pump, float *buf, int frames) {
  snd_pcm_uframes_t done = 0;
  while (done < (snd_pcm_uframes_t)frames) {
    snd_pcm_sframes_t n = snd_pcm_writei(pump->dev->pcm, buf + (size_t)done * 2, (snd_pcm_uframes_t)frames - done);
    if (n > 0) { done += (snd_pcm_uframes_t)n; continue; }
    if (n == -EINTR) continue;
    if (n == -EPIPE || n == -ESTRPIPE) { if (snd_pcm_recover(pump->dev->pcm, (int)n, 1) < 0) return (int)n; continue; }
    if (n == 0) continue;
    return (int)n;
  }
  return 0;
}

static void playtone_pump_refresh_queued(PlaytonePump *pump) {
  snd_pcm_sframes_t avail = snd_pcm_avail_update(pump->dev->pcm);
  unsigned int queued = 0;
  if (avail < 0) { snd_pcm_recover(pump->dev->pcm, (int)avail, 1); avail = snd_pcm_avail_update(pump->dev->pcm); }
  if (avail >= 0 && pump->dev->buffer_frames > (snd_pcm_uframes_t)avail) queued = (unsigned int)(pump->dev->buffer_frames - (snd_pcm_uframes_t)avail);
  atomic_store_explicit(&pump->queued, queued, memory_order_relaxed);
}

static void *playtone_pump_thread(void *arg) {
  PlaytonePump *pump = (void *)arg;
  PlaytoneAv *reader = pump->reader;
  float out[4096 * 2];
  float silence[512 * 2];
  int result = 1;
  uint64_t epoch = io_tick();
  uint64_t fed = 0;
  memset(silence, 0, sizeof(silence));
  while (!atomic_load_explicit(&pump->stop, memory_order_relaxed) && !atomic_load_explicit(&pump->abort, memory_order_relaxed)) {
    if (atomic_load_explicit(&pump->paused, memory_order_relaxed)) {
      epoch = io_tick() - fed * 1000000000ull / 192000ull;
      int rc = playtone_pump_write_all(pump, silence, 512);
      if (rc < 0) { result = 3; pump->cause = playtone_pump_dup(snd_strerror(-rc)); break; }
      fed += 512;
      playtone_pump_refresh_queued(pump);
      continue;
    }
    // Pace ahead of instant devices (null/file sinks) at most 4x realtime;
    // a real device blocks in writei below this cap and never waits here.
    while (!atomic_load_explicit(&pump->stop, memory_order_relaxed) && !atomic_load_explicit(&pump->abort, memory_order_relaxed) && !atomic_load_explicit(&pump->paused, memory_order_relaxed)) {
      uint64_t now = io_tick();
      uint64_t elapsed = now - epoch;
      uint64_t allowed = (elapsed / 1000000000ull) * 192000ull + ((elapsed % 1000000000ull) * 192000ull) / 1000000000ull + pump->dev->buffer_frames;
      if (fed + 4096 <= allowed) break;
      struct timespec ts = {0, 5000000};
      nanosleep(&ts, NULL);
    }
    if (atomic_load_explicit(&pump->paused, memory_order_relaxed)) continue;
    if (reader->frames == reader->offset) {
      playtone_av_deadline(reader);
      int rc = playtone_av_fill(reader);
      if (rc < 0) { result = 3; pump->cause = playtone_pump_decode_cause(rc); break; }
      if (reader->frames == reader->offset) { result = 1; break; }
    }
    int count = reader->frames - reader->offset;
    if (count > 4096) count = 4096;
    float gain = atomic_load_explicit(&pump->gain, memory_order_relaxed);
    const int16_t *samples = reader->samples + (size_t)reader->offset * 2;
    if (gain == 1.0f) {
      for (int i = 0; i < count * 2; i += 1) out[i] = samples[i] / 32768.0f;
    } else {
      for (int i = 0; i < count * 2; i += 1) out[i] = samples[i] / 32768.0f * gain;
    }
    int rc = playtone_pump_write_all(pump, out, count);
    if (rc < 0) { result = 3; pump->cause = playtone_pump_dup(snd_strerror(-rc)); break; }
    reader->offset += count;
    atomic_fetch_add_explicit(&pump->submitted, (uint64_t)count, memory_order_relaxed);
    fed += (uint64_t)count;
    playtone_pump_refresh_queued(pump);
  }
  if (atomic_load_explicit(&pump->abort, memory_order_relaxed)) result = 3;
  else if (atomic_load_explicit(&pump->stop, memory_order_relaxed)) result = 2;
  if (result == 1) snd_pcm_drain(pump->dev->pcm);
  atomic_store_explicit(&pump->finished, result, memory_order_release);
  return NULL;
}

static PlaytonePumpDev *playtone_pump_dev_take(Env e, Term term);

static Term playtone_pump_start_run(Env e, Term *f, IoWork *w) {
  (void)w;
  PlaytonePump *pump = io_mem(calloc(1, sizeof(*pump)));
  PlaytonePumpDev *dev = playtone_pump_dev_take(e, f[1]);
  u32 volume = (u32)f[3];
  pthread_t thread;
  if (volume > 100) volume = 100;
  pump->reader = playtone_av_take(e, f[0]);
  pump->dev = dev;
  atomic_init(&pump->paused, term_aux(f[2]) == CID_True);
  atomic_init(&pump->gain, volume / 100.0f);
  atomic_store_explicit(&pump->reader->interrupt, false, memory_order_relaxed);
  pump->reader->pump = pump;
  dev->pump = pump;
  if (pthread_create(&thread, NULL, playtone_pump_thread, pump) == 0) {
    pthread_detach(thread);
  } else {
    pump->cause = playtone_pump_dup("Audio output failed: cannot start playback thread.");
    atomic_store_explicit(&pump->finished, 3, memory_order_release);
  }
  return playtone_av_handle(e, pump->reader);
}

static Term playtone_pump_cause_run(Env e, Term *f, IoWork *w) {
  (void)w;
  PlaytonePumpDev *dev = playtone_pump_dev_take(e, f[0]);
  const char *cause = dev && dev->pump && dev->pump->cause ? dev->pump->cause : "";
  return io_str(e, cause, strlen(cause));
}

static Term playtone_pump_dev_handle(Env e, void *ptr) {
  uint64_t pointer = (uintptr_t)ptr;
  return io_node(e, CID(PumpDev), (u32)pointer, (u32)(pointer >> 32));
}

static PlaytonePumpDev *playtone_pump_dev_take(Env e, Term term) {
  Term words[2];
  spare_free(e, cls_fit(2), ctr_take(e, term, 2, words));
  return (void *)(uintptr_t)playtone_av_words(words[0], words[1]);
}

static Term playtone_pump_open_run(Env e, Term *f, IoWork *w) {
  (void)w;
  u32 rate = (u32)f[0];
  PlaytonePumpDev *dev = io_mem(calloc(1, sizeof(*dev)));
  snd_pcm_uframes_t period = 0;
  snd_lib_error_set_handler(playtone_pump_hush);
  if (snd_pcm_open(&dev->pcm, "default", SND_PCM_STREAM_PLAYBACK, 0) < 0 ||
      snd_pcm_set_params(dev->pcm, SND_PCM_FORMAT_FLOAT_LE, SND_PCM_ACCESS_RW_INTERLEAVED, 2, rate, 1, 200000) < 0 ||
      snd_pcm_get_params(dev->pcm, &dev->buffer_frames, &period) < 0) {
    if (dev->pcm) snd_pcm_close(dev->pcm);
    free(dev);
    return io_fail(e, ENODEV, "Audio.open: no audio output");
  }
  return io_done(e, playtone_pump_dev_handle(e, dev));
}

static Term playtone_pump_control_run(Env e, Term *f, IoWork *w) {
  (void)w;
  PlaytonePumpDev *dev = playtone_pump_dev_take(e, f[0]);
  if (dev && dev->pump) {
    u32 volume = (u32)f[2];
    if (volume > 100) volume = 100;
    atomic_store_explicit(&dev->pump->paused, term_aux(f[1]) == CID_True, memory_order_relaxed);
    atomic_store_explicit(&dev->pump->gain, volume / 100.0f, memory_order_relaxed);
  }
  return term_pak(CID(Unit), 0);
}

static Term playtone_pump_stop_run(Env e, Term *f, IoWork *w) {
  (void)w;
  PlaytonePumpDev *dev = playtone_pump_dev_take(e, f[0]);
  if (dev && dev->pump) {
    atomic_store_explicit(&dev->pump->stop, true, memory_order_relaxed);
    atomic_store_explicit(&dev->pump->reader->interrupt, true, memory_order_relaxed);
  }
  return term_pak(CID(Unit), 0);
}

static Term playtone_pump_abort_run(Env e, Term *f, IoWork *w) {
  (void)w;
  PlaytonePumpDev *dev = playtone_pump_dev_take(e, f[0]);
  if (dev && dev->pump && !atomic_load_explicit(&dev->pump->abort, memory_order_relaxed)) {
    uint64_t length;
    dev->pump->cause = io_cstr(e, f[1], &length);
    atomic_store_explicit(&dev->pump->abort, true, memory_order_relaxed);
    atomic_store_explicit(&dev->pump->reader->interrupt, true, memory_order_relaxed);
  }
  return term_pak(CID(Unit), 0);
}

static Term playtone_pump_progress_run(Env e, Term *f, IoWork *w) {
  (void)w;
  PlaytonePumpDev *dev = playtone_pump_dev_take(e, f[0]);
  uint64_t submitted = 0;
  u32 queued = 0, finished = 0;
  if (dev && dev->pump) {
    PlaytonePump *pump = dev->pump;
    uint64_t total = atomic_load_explicit(&pump->submitted, memory_order_relaxed);
    submitted = total > UINT32_MAX ? UINT32_MAX : total;
    finished = (u32)atomic_load_explicit(&pump->finished, memory_order_relaxed);
    queued = atomic_load_explicit(&pump->queued, memory_order_relaxed);
  }
  return io_tup(e, (Term)submitted, (Term)(u32)(((uint64_t)finished << 30) | (queued & 0x3FFFFFFF)));
}

static Term playtone_pump_close_run(Env e, Term *f, IoWork *w) {
  (void)w;
  PlaytonePumpDev *dev = playtone_pump_dev_take(e, f[0]);
  if (dev) {
    if (dev->pump) { free(dev->pump->cause); free(dev->pump); }
    if (dev->pcm) snd_pcm_close(dev->pcm);
    free(dev);
  }
  return term_pak(CID(Unit), 0);
}

#ifdef CID(start_pump)
static void __attribute__((constructor)) playtone_pump_start_register(void) { io_eff(CID(start_pump), playtone_pump_start_run); }
#endif
#ifdef CID(pump_cause)
static void __attribute__((constructor)) playtone_pump_cause_register(void) { io_eff(CID(pump_cause), playtone_pump_cause_run); }
#endif
#ifdef CID(open_pump)
static void __attribute__((constructor)) playtone_pump_open_register(void) { io_eff(CID(open_pump), playtone_pump_open_run); }
#endif
#ifdef CID(pump_control)
static void __attribute__((constructor)) playtone_pump_control_register(void) { io_eff(CID(pump_control), playtone_pump_control_run); }
#endif
#ifdef CID(pump_stop)
static void __attribute__((constructor)) playtone_pump_stop_register(void) { io_eff(CID(pump_stop), playtone_pump_stop_run); }
#endif
#ifdef CID(pump_abort)
static void __attribute__((constructor)) playtone_pump_abort_register(void) { io_eff(CID(pump_abort), playtone_pump_abort_run); }
#endif
#ifdef CID(pump_progress)
static void __attribute__((constructor)) playtone_pump_progress_register(void) { io_eff(CID(pump_progress), playtone_pump_progress_run); }
#endif
#ifdef CID(close_pump)
static void __attribute__((constructor)) playtone_pump_close_register(void) { io_eff(CID(close_pump), playtone_pump_close_run); }
#endif

#ifdef CID(cache_disk)
#include "cache_file.h"

typedef struct {
  char *directory, *id, *text, *source, *agent, *cover_url;
  uint32_t rate, expiration, operation, frames;
  int error, av_error;
  PlaytoneRecent *rows;
  size_t count;
  bool cached;
  enum { PT_READY, PT_BUSY, PT_CANCELLED } fill_outcome;
} PlaytoneCacheWork;

enum { PT_LOOKUP, PT_RECORD, PT_SCAN, PT_PROGRESS, PT_FILL };

static bool pt_start_fill(void) {
  pthread_mutex_lock(&playtone_cache_gate);
  bool live = !atomic_load(&playtone_cache_quitting);
  if (live) ++playtone_cache_active;
  pthread_mutex_unlock(&playtone_cache_gate);
  return live;
}

static void pt_end_fill(void) {
  pthread_mutex_lock(&playtone_cache_gate);
  if (--playtone_cache_active == 0) pthread_cond_broadcast(&playtone_cache_idle);
  pthread_mutex_unlock(&playtone_cache_gate);
}

static int pt_decode_file(PlaytoneCacheWork *work, int fd, uint32_t *length) {
  PlaytoneAv *reader = calloc(1, sizeof(*reader));
  if (!reader) return ENOMEM;
  reader->cache_job = true;
  playtone_cache_reader = true;
  reader->remote = *work->agent != '\0';
  PlaytoneAvOpen request = {reader, work->source, work->agent, 0, work->rate, 0};
  playtone_av_deadline(reader);
  int rc = playtone_av_init(&request);
  int error = 0;
  while (rc >= 0 && !atomic_load(&playtone_cache_quitting)) {
    playtone_av_deadline(reader);
    rc = playtone_av_fill(reader);
    if (rc < 0 || reader->resampler_eof) break;

    uint32_t count = (uint32_t)reader->frames * 4;
    if (count > UINT32_MAX - PT_HEADER - *length) {
      error = EFBIG;
      break;
    }

    if (htole16(1) != 1) {
      for (uint32_t i = 0; i < count / 2; ++i) {
        reader->samples[i] = (int16_t)htole16((uint16_t)reader->samples[i]);
      }
    }
    error = pt_write(fd, reader->samples, count, (off_t)PT_HEADER + *length);
    if (error) break;
    *length += count;
    reader->offset = reader->frames;
  }
  playtone_av_free(reader);
  playtone_cache_reader = false;

  if (atomic_load(&playtone_cache_quitting)) {
    work->fill_outcome = PT_CANCELLED;
    return error;
  }
  work->av_error = rc < 0 ? rc : 0;
  if (!error && !work->av_error && !*length) return ENODATA;
  return error;
}

static int pt_publish_fill(PlaytoneCacheWork *work, int dir, const char *temporary, const char *name) {
  // Serialize the final rename with shutdown. Never wait for a directory under this gate.
  pthread_mutex_lock(&playtone_cache_gate);
  int error = 0;
  if (atomic_load(&playtone_cache_quitting)) work->fill_outcome = PT_CANCELLED;
  else if (renameat(dir, temporary, dir, name) < 0) error = errno;
  pthread_mutex_unlock(&playtone_cache_gate);
  return error;
}

// Called with the directory locked. Release it while decoding so ordinary
// playback and history reads never wait for the download to finish.
static int pt_fill(PlaytoneCacheWork *work, int dir, const char *name) {
  uint8_t head[PT_HEADER];
  int prior = pt_open(dir, name, O_RDONLY);
  int error = 0;
  if (prior < 0) {
    // Fill can start before the track qualifies for history: no prior file
    // yet, publish synthesizes the header from the fill metadata instead.
    if (errno != ENOENT) return errno;
  } else {
    error = pt_read_header(prior, head, work->rate, NULL);
    close(prior);
    if (error || pt_le32(head + PT_DATA)) return error;
  }

  char temporary[17];
  pt_name(temporary, work->id, ".part");
  int fd = pt_open(dir, temporary, O_CREAT | O_RDWR);
  if (fd < 0) return errno;
  if (flock(fd, LOCK_EX | LOCK_NB) < 0) {
    error = errno;
    close(fd);
    if (error != EWOULDBLOCK) return error;
    work->fill_outcome = PT_BUSY;
    return 0;
  }
  struct stat info;
  if (fstat(fd, &info) < 0 || !S_ISREG(info.st_mode) || info.st_nlink != 1) {
    close(fd);
    return EINVAL;
  }
  if (ftruncate(fd, 0) < 0) error = errno;
  if (flock(dir, LOCK_UN) < 0 && !error) error = errno;

  uint32_t length = 0, cover_size = 0;
  int cover_error = 0;
  if (!error) error = pt_decode_file(work, fd, &length);
  if (!error && !work->av_error && work->fill_outcome == PT_READY) {
    // From this point on, growing file size can include artwork rather than PCM.
    uint8_t pcm_size[4];
    pt_put32(pcm_size, length);
    error = pt_write(fd, pcm_size, sizeof(pcm_size), PT_DATA);
  }
  if (!error && !work->av_error && work->fill_outcome == PT_READY && !atomic_load(&playtone_cache_quitting)) {
    CoverBuffer cover = {0};
    AVFrame *validated = pt_catalog_cover(dir, work->id, work->cover_url, &cover, &cover_error, &playtone_cache_quitting);
    if (validated) {
      cover_size = (uint32_t)cover.size;
      error = pt_write_cover(fd, length, &cover);
    }
    av_frame_free(&validated);
    free(cover.bytes);
  }
  if (!error && !work->av_error && work->fill_outcome == PT_READY && fdatasync(fd) < 0) error = errno;

  if (flock(dir, LOCK_EX) < 0 && !error) error = errno;
  if (!error && !work->av_error && work->fill_outcome == PT_READY) {
    prior = pt_open(dir, name, O_RDONLY);
    if (prior < 0) {
      if (errno != ENOENT) {
        error = errno;
      } else {
        size_t length_text = strlen(work->text);
        if (!length_text || length_text > PT_META) error = EINVAL;
        else {
          pt_header(head, work->rate);
          pt_put32(head + PT_META_LENGTH, (uint32_t)length_text);
          memcpy(head + PT_TEXT, work->text, length_text);
        }
      }
    } else {
      error = pt_read_header(prior, head, work->rate, NULL);
      close(prior);
    }
    if (!error && !pt_le32(head + PT_DATA)) {
      error = pt_save_header(fd, head, length, cover_size);
      if (!error) error = pt_publish_fill(work, dir, temporary, name);
    }
  }
  if (unlinkat(dir, temporary, 0) < 0 && errno != ENOENT && !error) error = errno;
  close(fd);
  return error ? error : cover_error;
}

static int pt_progress(PlaytoneCacheWork *work, int dir, const char *wav) {
  uint8_t head[PT_HEADER];
  int fd = pt_open(dir, wav, O_RDONLY);
  if (fd >= 0) {
    int error = pt_read_header(fd, head, work->rate, NULL);
    close(fd);
    if (error) return error;
    work->frames = pt_le32(head + PT_DATA) / 4;
    if (work->frames) return 0;
  } else if (errno != ENOENT) {
    return errno;
  }

  char part[17];
  pt_name(part, work->id, ".part");
  fd = pt_open(dir, part, O_RDONLY);
  if (fd < 0) return errno == ENOENT ? 0 : errno;
  struct stat info;
  int error = fstat(fd, &info) < 0 ? errno : 0;
  if (!error && (!S_ISREG(info.st_mode) || info.st_nlink != 1)) error = EINVAL;
  if (!error && info.st_size > PT_HEADER) {
    uint8_t pcm_size[4];
    error = pt_read(fd, pcm_size, sizeof(pcm_size), PT_DATA);
    if (!error) {
      uint32_t length = pt_le32(pcm_size);
      uint64_t bytes = (uint64_t)(info.st_size - PT_HEADER);
      work->frames = (uint32_t)((length && length < bytes ? length : bytes) / 4);
    }
  }
  close(fd);
  return error;
}

static int pt_cache_at(PlaytoneCacheWork *work, int dir) {
  if (work->operation == PT_SCAN) {
    uint64_t cutoff = 0;
    if (work->expiration) {
      uint64_t now = pt_clock();
      if (!now) return EIO;
      cutoff = now > work->expiration ? now - work->expiration : 1;
    } else {
      work->rows = calloc(PT_RECENT, sizeof(*work->rows));
      if (!work->rows) return ENOMEM;
    }
    return pt_scan(dir, work->rate, cutoff, work->rows, &work->count);
  }
  if (strlen(work->id) != 11 || !pt_id(work->id)) return EINVAL;
  if (work->operation == PT_RECORD) {
    uint64_t now = pt_clock();
    return now ? pt_store_history(dir, work->id, work->text, work->rate, now) : EIO;
  }

  char name[17];
  pt_name(name, work->id, ".wav");
  if (work->operation == PT_FILL) return pt_fill(work, dir, name);
  if (work->operation == PT_PROGRESS) return pt_progress(work, dir, name);
  if (work->operation != PT_LOOKUP) return EINVAL;

  uint8_t head[PT_HEADER];
  int fd = pt_open(dir, name, O_RDONLY);
  if (fd < 0) return errno == ENOENT ? 0 : errno;
  int error = pt_read_header(fd, head, work->rate, NULL);
  if (!error) work->cached = pt_le32(head + PT_DATA) != 0;
  close(fd);
  return error;
}

static void pt_cache_call(IoWork *w) {
  PlaytoneCacheWork *work = (void *)w->data;
  const bool fill = work->operation == PT_FILL;
  if (fill && !pt_start_fill()) {
    work->fill_outcome = PT_CANCELLED;
    return;
  }

  int dir = open(work->directory, O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_RDONLY);
  if (dir < 0) {
    const bool optional = work->operation == PT_LOOKUP || work->operation == PT_SCAN || work->operation == PT_PROGRESS;
    work->error = optional && errno == ENOENT ? 0 : errno;
  } else {
    const bool read_only = work->operation == PT_LOOKUP || work->operation == PT_PROGRESS ||
      (work->operation == PT_SCAN && !work->expiration);
    const int lock = read_only ? LOCK_SH : LOCK_EX;
    work->error = flock(dir, lock) < 0 ? errno : pt_cache_at(work, dir);
    close(dir);
  }

  if (fill) pt_end_fill();
}

static Term pt_cache_pack(Env e, IoWork *w) {
  PlaytoneCacheWork *work = (void *)w->data;
  Term result;
  if (work->av_error) {
    result = playtone_av_error(e, work->av_error, "cache");
  } else if (work->error) {
    result = io_fail(e, work->error, NULL);
  } else if (work->operation == PT_PROGRESS) {
    result = io_done(e, term_pak(CID(CacheFrames), work->frames));
  } else if (work->fill_outcome == PT_CANCELLED) {
    result = io_done(e, term_pak(CID(CacheCancelled), 0));
  } else if (work->fill_outcome == PT_BUSY) {
    result = io_done(e, term_pak(CID(CacheBusy), 0));
  } else {
    char *output = NULL;
    size_t length = 0;
    if (work->cached) {
      length = strlen(work->directory) + 16;
      output = io_mem(malloc(length + 1));
      snprintf(output, length + 1, "%s/%s.wav", work->directory, work->id);
    } else if (work->count) {
      output = io_mem(malloc(work->count * (PT_META + 1)));
      for (size_t i = 0; i < work->count; ++i) {
        PlaytoneRecent *row = &work->rows[i];
        memcpy(output + length, row->text, row->size);
        length += row->size;
        output[length++] = '\n';
      }
    }
    result = io_done(e, io_box(e, CID(CacheText), io_str(e, output ? output : "", length)));
    free(output);
  }

  free(work->directory);
  free(work->id);
  free(work->text);
  free(work->source);
  free(work->agent);
  free(work->cover_url);
  free(work->rows);
  free(work);
  return result;
}

static Term pt_cache_run(Env e, Term *f, IoWork *w) {
  PlaytoneCacheWork *work = io_mem(calloc(1, sizeof(*work)));
  u64 length;
  work->directory = io_cstr(e, f[0], &length);
  work->rate = (u32)f[1];

  u32 kind = term_aux(f[2]);
  u32 arity = cid_arity(kind);
  Term fields[5];
  if (arity > 5) abort();
  if (term_tag(f[2]) == TAG_PAK) fields[0] = term_loc(f[2]);
  else spare_free(e, cls_fit(arity), ctr_take(e, f[2], arity, fields));
  switch (kind) {
    case CID(FindCached):
      work->operation = PT_LOOKUP;
      work->id = io_cstr(e, fields[0], &length);
      break;
    case CID(SavePlayed):
      work->operation = PT_RECORD;
      work->id = io_cstr(e, fields[0], &length);
      work->text = io_cstr(e, fields[1], &length);
      break;
    case CID(ScanCache):
      work->operation = PT_SCAN;
      work->expiration = (u32)fields[0];
      break;
    case CID(CacheProgress):
      work->operation = PT_PROGRESS;
      work->id = io_cstr(e, fields[0], &length);
      break;
    case CID(DecodeCached):
      work->operation = PT_FILL;
      work->id = io_cstr(e, fields[0], &length);
      work->source = io_cstr(e, fields[1], &length);
      work->agent = io_cstr(e, fields[2], &length);
      work->cover_url = io_cstr(e, fields[3], &length);
      work->text = io_cstr(e, fields[4], &length);
      break;
    default:
      abort();
  }

  w->data = (void *)work;
  return io_work(w, pt_cache_call, pt_cache_pack);
}
#endif

#ifdef CID(stop_fills)
static void pt_cache_stop_call(IoWork *w) {
  pthread_mutex_lock(&playtone_cache_gate);
  while (playtone_cache_active) pthread_cond_wait(&playtone_cache_idle, &playtone_cache_gate);
  pthread_mutex_unlock(&playtone_cache_gate);
}

static Term pt_cache_stop_pack(Env e, IoWork *w) {
  return term_pak(CID(Unit), 0);
}

static Term pt_cache_stop_run(Env e, Term *f, IoWork *w) {
  pthread_mutex_lock(&playtone_cache_gate);
  atomic_store(&playtone_cache_quitting, true);
  const bool draining = playtone_cache_active != 0;
  pthread_mutex_unlock(&playtone_cache_gate);
  return draining ? io_work(w, pt_cache_stop_call, pt_cache_stop_pack) : term_pak(CID(Unit), 0);
}
#endif

static void __attribute__((constructor)) playtone_av_register(void) {
  // FFmpeg logs can include signed URLs. Errors use the code conversion above.
  av_log_set_level(AV_LOG_QUIET);
  io_eff(CID(open_av), playtone_av_open_run);
#ifdef CID(new_open_signal)
  io_eff(CID(new_open_signal), playtone_av_signal_new);
  io_eff(CID(cancel_open), playtone_av_signal_cancel);
  io_eff(CID(free_open_signal), playtone_av_signal_free);
#endif
#ifdef CID(cache_disk)
  io_eff(CID(cache_disk), pt_cache_run);
#endif
#ifdef CID(stop_fills)
  io_eff(CID(stop_fills), pt_cache_stop_run);
#endif
#ifdef CID(read_pcm)
  io_eff(CID(read_pcm), playtone_av_read_run);
#endif
#ifdef CID(close_input)
  io_eff(CID(close_input), playtone_av_close_run);
#endif
}
#endif
