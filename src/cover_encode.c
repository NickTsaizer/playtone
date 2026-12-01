#ifdef CID(encode_cover)
#include "cache_file.h"
#include <libavutil/base64.h>
#include <libswscale/swscale.h>
#include <sixel.h>
#include <zlib.h>

#define COVER_PIXEL_MAX (1024u * 1024)
#define COVER_OUTPUT_MAX (6u * 1024 * 1024)

typedef struct {
  char *url, *directory, *track;
  u32 width, height, cols, rows, kitty_id, colors, rate, inset;
  CoverBuffer output;
} CoverWork;

static uint8_t *cover_crop(AVFrame *frame, u32 width, u32 height) {
  if (frame->width <= 0 || frame->height <= 0) return NULL;
  uint64_t crop_w = (uint64_t)frame->height * width / height;
  uint64_t crop_h = (uint64_t)frame->width * height / width;
  if (crop_w < (uint64_t)frame->width) {
    size_t trim = (size_t)frame->width - (crop_w > 0 ? crop_w : 1);
    frame->crop_left += trim / 2;
    frame->crop_right += trim - trim / 2;
  } else if (crop_h < (uint64_t)frame->height) {
    size_t trim = (size_t)frame->height - (crop_h > 0 ? crop_h : 1);
    frame->crop_top += trim / 2;
    frame->crop_bottom += trim - trim / 2;
  }
  if (av_frame_apply_cropping(frame, AV_FRAME_CROP_UNALIGNED) < 0) return NULL;

  struct SwsContext *scale = sws_getContext(frame->width, frame->height, frame->format,
    (int)width, (int)height, AV_PIX_FMT_RGB24, SWS_LANCZOS, NULL, NULL, NULL);
  if (!scale) return NULL;
  uint8_t *rgb = av_malloc((size_t)width * height * 3 + AV_INPUT_BUFFER_PADDING_SIZE);
  int stride[4] = {(int)width * 3};
  uint8_t *dest[4] = {rgb};
  bool ok = rgb && sws_scale(scale, (const uint8_t *const *)frame->data, frame->linesize,
    0, frame->height, dest, stride) == (int)height;
  sws_freeContext(scale);
  if (!ok) av_freep(&rgb);
  return rgb;
}

static u32 cover_art_height(const CoverWork *cover) {
  return cover->height - cover->inset;
}

static bool cover_kitty(CoverWork *cover, const uint8_t *rgb) {
  u32 height = cover_art_height(cover);
  uLong bytes = (uLong)cover->width * height * 3;
  uLongf length = compressBound(bytes);
  uint8_t *compressed = malloc(length);
  if (!compressed) return false;
  bool ok = compress2(compressed, &length, rgb, bytes, Z_BEST_SPEED) == Z_OK;

  for (size_t at = 0; ok && at < length;) {
    size_t chunk = length - at > 3072 ? 3072 : length - at;
    int more = at + chunk < length;
    char header[128], payload[4097];
    int n;
    if (at) {
      n = snprintf(header, sizeof(header), "\033_Gm=%d;", more);
    } else if (cover->inset) {
      n = snprintf(header, sizeof(header), "\033_Ga=T,f=24,o=z,s=%u,v=%u,Y=%u,C=1,q=2,i=%u,m=%d;",
        cover->width, height, cover->inset, cover->kitty_id, more);
    } else {
      n = snprintf(header, sizeof(header), "\033_Ga=T,f=24,o=z,s=%u,v=%u,c=%u,r=%u,C=1,q=2,i=%u,m=%d;",
        cover->width, height, cover->cols, cover->rows, cover->kitty_id, more);
    }
    ok = n > 0 && (size_t)n < sizeof(header) && av_base64_encode(payload, sizeof(payload), compressed + at, (int)chunk) &&
      cover_append(&cover->output, header, n) && cover_append(&cover->output, payload, AV_BASE64_SIZE(chunk) - 1) &&
      cover_append(&cover->output, "\033\\", 2);
    at += chunk;
  }
  free(compressed);
  return ok;
}

static int cover_sixel_sink(char *data, int length, void *opaque) {
  // Leave unpainted pixels transparent, including the inset and any padding
  // in the final sixel band.
  CoverBuffer *out = opaque;
  if (!out->size && length >= 3 && !memcmp(data, "\033Pq", 3)) {
    if (!cover_append(out, "\033P0;1q", 6) || !cover_append(out, data + 3, length - 3)) return -1;
  } else if (!cover_append(out, data, length)) {
    return -1;
  }
  return length;
}

static uint8_t cover_palette_index(const uint8_t *rgb, const uint8_t *palette, int count) {
  int best = 3 * 255 * 255 + 1;
  uint8_t index = 0;
  for (int i = 0; i < count; i++) {
    int red = rgb[0] - palette[3 * i];
    int green = rgb[1] - palette[3 * i + 1];
    int blue = rgb[2] - palette[3 * i + 2];
    int distance = red * red + green * green + blue * blue;
    if (distance < best) {
      index = (uint8_t)i;
      best = distance;
      if (!best) break;
    }
  }
  return index;
}

static bool cover_sixel_inset(const CoverWork *cover, const uint8_t *rgb, sixel_dither_t *dither, sixel_output_t *output) {
  int count = sixel_dither_get_num_of_palette_colors(dither);
  const uint8_t *palette = sixel_dither_get_palette(dither);
  if (count < 1 || (u32)count > cover->colors) return false;

  size_t pixels = (size_t)cover->width * cover->height;
  size_t inset = (size_t)cover->width * cover->inset;
  // Keep at least three indices so libsixel does not switch palettes.
  int transparent = count < 2 ? 2 : count;
  uint8_t *indices = malloc(pixels);
  if (!indices) return false;
  memset(indices, transparent, inset);
  for (size_t at = inset; at < pixels; at++, rgb += 3) {
    indices[at] = cover_palette_index(rgb, palette, count);
  }

  sixel_dither_t *indexed = NULL;
  bool ok = SIXEL_SUCCEEDED(sixel_dither_new(&indexed, transparent + 1, NULL));
  if (ok) {
    uint8_t colors[129 * 3] = {0};
    memcpy(colors, palette, (size_t)count * 3);
    sixel_dither_set_palette(indexed, colors);
    sixel_dither_set_pixelformat(indexed, SIXEL_PIXELFORMAT_PAL8);
    sixel_dither_set_transparent(indexed, transparent);
    ok = SIXEL_SUCCEEDED(sixel_encode(indices, cover->width, cover->height, 1, indexed, output));
    sixel_dither_unref(indexed);
  }
  free(indices);
  return ok;
}

static bool cover_sixel(CoverWork *cover, uint8_t *rgb) {
  sixel_dither_t *dither = NULL;
  sixel_output_t *output = NULL;
  bool ok = SIXEL_SUCCEEDED(sixel_dither_new(&dither, cover->colors, NULL)) &&
    SIXEL_SUCCEEDED(sixel_output_new(&output, cover_sixel_sink, &cover->output, NULL)) &&
    SIXEL_SUCCEEDED(sixel_dither_initialize(dither, rgb, cover->width, cover_art_height(cover),
      SIXEL_PIXELFORMAT_RGB888, SIXEL_LARGE_AUTO, SIXEL_REP_AUTO, SIXEL_QUALITY_HIGH));
  if (ok) {
    sixel_output_set_gri_arg_limit(output, 1);
    ok = cover->inset ? cover_sixel_inset(cover, rgb, dither, output) :
      SIXEL_SUCCEEDED(sixel_encode(rgb, cover->width, cover->height, 3, dither, output));
  }
  if (output) sixel_output_unref(output);
  if (dither) sixel_dither_unref(dither);
  return ok;
}

static AVFrame *cover_read_or_download(const CoverWork *cover) {
  if (!*cover->directory) return NULL;
  int dir = open(cover->directory, O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_RDONLY);
  if (dir < 0) {
    cover_problem(cover->track, strerror(errno));
    return NULL;
  }

  CoverBuffer input = {0};
  int error = 0;
  AVFrame *frame = pt_catalog_cover(dir, cover->track, cover->url, &input, &error, NULL);
  free(input.bytes);
  if (error) cover_problem(cover->track, strerror(error));
  if (!frame && !error && strlen(cover->track) == 11 && pt_id(cover->track))
    frame = pt_embedded_cover(dir, cover->track, cover->rate);
  close(dir);
  return frame;
}

static void cover_call(IoWork *work) {
  CoverWork *cover = (void *)work->data;
  AVFrame *frame = cover_read_or_download(cover);
  if (!frame) return;

  uint8_t *rgb = cover_crop(frame, cover->width, cover_art_height(cover));
  av_frame_free(&frame);
  if (!rgb) {
    cover_problem(cover->track, "Could not crop artwork.");
    return;
  }
  bool ok = cover->kitty_id ? cover_kitty(cover, rgb) : cover_sixel(cover, rgb);
  av_free(rgb);
  work->made = ok && !cover->output.failed && cover->output.size != 0;
  if (!work->made) cover_problem(cover->track, "Could not encode artwork for the terminal.");
}

static Term cover_pack(Env e, IoWork *work) {
  CoverWork *cover = (void *)work->data;
  Term result = term_pak(CID(None), 0);
  if (work->made) {
    result = io_box(e, CID(Some), io_str(e, cover->output.bytes, cover->output.size));
  }
  free(cover->output.bytes);
  free(cover->url);
  free(cover->directory);
  free(cover->track);
  free(cover);
  return result;
}

static Term cover_run(Env e, Term *fields, IoWork *work) {
  u32 width = fields[4], height = fields[5], kitty_id = fields[8], colors = fields[9];
  uint64_t length;
  CoverWork *cover = io_mem(calloc(1, sizeof(*cover)));
  *cover = (CoverWork){.url = io_cstr(e, fields[2], &length),
    .width = width, .height = height, .cols = fields[6], .rows = fields[7],
    .kitty_id = kitty_id, .colors = colors, .rate = fields[3], .inset = fields[10], .output = {.limit = COVER_OUTPUT_MAX}};
  bool valid_url = strlen(cover->url) == length;
  cover->directory = io_cstr(e, fields[0], &length);
  cover->track = io_cstr(e, fields[1], &length);
  if (!valid_url || !width || cover->inset >= height || width > 4096 || height > 4096 ||
      (uint64_t)width * height > COVER_PIXEL_MAX || length > 128 || !pt_art_id(cover->track) ||
      (!kitty_id && (colors < 2 || colors > 128))) {
    work->data = (void *)cover;
    work->made = 0;
    return cover_pack(e, work);
  }
  work->data = (void *)cover;
  work->made = 0;
  return io_work(work, cover_call, cover_pack);
}

static void __attribute__((constructor)) cover_register(void) {
  io_eff(CID(encode_cover), cover_run);
}
#endif
