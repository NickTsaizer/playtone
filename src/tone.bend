import Base
import ./audio.bend as Sink
import ./playback.bend as Playback

type Feed is Type:
  More{audio: Audio, frame: U32, end: U32, stopping: Bool}
  Complete{report: Playback.Report}

def fade_frames() -> U32:
  480

def stop_end(frame: U32, end: U32) -> U32:
  U32.min(end, (frame + fade_frames() : U32))

def tone_sample(+frame: U32, end: U32) -> F32:
  phase = (U32.to_f32((frame % 120 : U32)) * 0.05235987756 : F32)
  edge = U32.min(frame, (end - 1 - frame : U32))
  gain = (U32.to_f32(U32.min(edge, fade_frames())) / U32.to_f32(fade_frames()) : F32)
  (0.12 * gain * F32.sin(phase) : F32)

def samples(frames: Nat, +frame: U32, +end: U32) -> List<&2, F32>:
  match frames:
    case 0n:
      []
    case 1n+n:
      +sample = tone_sample(frame, end)
      sample <> sample <> samples(n, (frame + 1 : U32), end)

def finish(~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), audio: Audio, report: Playback.Report) -> IO(Feed):
  do IO<Feed>:
    close_audio(audio)
    return Complete{report}

def accepted(~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), ok: Bool, audio: Audio, frame: U32, end: U32, stopping: Bool) -> IO(Feed):
  match ok:
    case True{}:
      IO.pure(Feed, More{audio, frame, end, stopping})
    case False{}:
      finish(~write_audio, ~close_audio, audio, Playback.Fault{"Audio output did not accept the PCM block."})

def after_write(~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), pair: Audio & U32, +count: U32, frame: U32, end: U32, stopping: Bool) -> IO(Feed):
  (audio, queued) = pair
  accepted(~write_audio, ~close_audio, U32.is_ge(queued, count), audio, (frame + count : U32), end, stopping)

def refill(~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), count: U32, drained: Bool, audio: Audio, +frame: U32, +end: U32, stopping: Bool) -> IO(Feed):
  match count drained:
    case 0 True{}:
      # The ALSA pump and device can still hold frames after the Bend ring empties.
      do IO<Feed>:
        IO.sleep(50)
        finish(~write_audio, ~close_audio, audio, Playback.Ended{})
    case 0 False{}:
      IO.pure(Feed, More{audio, frame, end, stopping})
    case +n _:
      do IO<Feed>:
        pair : Audio & U32 <- write_audio(audio, samples(U32.to_nat(n), frame, end))
        after_write(~write_audio, ~close_audio, pair, n, frame, end, stopping)

def refill_at_depth(~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), pair: Audio & U32, +frame: U32, +end: U32, stopping: Bool) -> IO(Feed):
  (audio, +queued) = pair
  refill(~write_audio, ~close_audio, Sink.refill_frames((end - frame : U32), queued), U32.is_eq(frame, end) && U32.is_zero(queued), audio, frame, end, stopping)

def tick(~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), audio: Audio, frame: U32, end: U32, stopping: Bool) -> IO(Feed):
  do IO<Feed>:
    # This is the only writer, so free space cannot shrink between the depth read and write.
    depth : Audio & U32 <- write_audio(audio, [])
    refill_at_depth(~write_audio, ~close_audio, depth, frame, end, stopping)

def on_signal(~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), signal: Poll<&1, &1, Maybe<&1, Unit>, Unit>, audio: Audio, +frame: U32, end: U32) -> IO(Feed):
  match signal:
    case Ready{_}:
      tick(~write_audio, ~close_audio, audio, frame, stop_end(frame, end), True{})
    case Wait{_}:
      tick(~write_audio, ~close_audio, audio, frame, end, False{})

def wait(~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), stopping: Bool, cancel: Chan(Unit), audio: Audio, frame: U32, end: U32) -> IO(Feed):
  match stopping:
    case True{}:
      do IO<Feed>:
        IO.sleep(Sink.poll_ms())
        tick(~write_audio, ~close_audio, audio, frame, end, True{})
    case False{}:
      do IO<Feed>:
        signal : Poll<&1, &1, Maybe<&1, Unit>, Unit> <- Chan.try_recv(Unit, cancel, Sink.poll_ms())
        on_signal(~write_audio, ~close_audio, signal, audio, frame, end)

def feed(~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), fuel: Nat, state: Feed, +cancel: Chan(Unit)) -> IO(Playback.Report):
  match fuel state:
    case _ Complete{report}:
      IO.pure(Playback.Report, report)
    case 0n More{audio, _, _, _}:
      do IO<Playback.Report>:
        close_audio(audio)
        return Playback.Fault{"Audio output did not drain before the watchdog expired."}
    case 1n+next More{audio, frame, end, stopping}:
      do IO<Playback.Report>:
        updated : Feed <- wait(~write_audio, ~close_audio, stopping, cancel, audio, frame, end)
        feed(~write_audio, ~close_audio, next, updated, cancel)

def play(~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), audio: Audio, cancel: Chan(Unit)) -> IO(Playback.Report):
  do IO<Playback.Report>:
    initial : Feed <- tick(~write_audio, ~close_audio, audio, 0, Sink.rate(), False{})
    feed(~write_audio, ~close_audio, 600n, initial, cancel)
