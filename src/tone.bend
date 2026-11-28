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

def finish(audio: Audio, report: Playback.Report) -> IO(Feed):
  do IO<Feed>:
    Audio.close(audio)
    return Complete{report}

def accepted(ok: Bool, audio: Audio, frame: U32, end: U32, stopping: Bool) -> IO(Feed):
  match ok:
    case True{}:
      IO.pure(Feed, More{audio, frame, end, stopping})
    case False{}:
      finish(audio, Playback.Fault{"Audio output did not accept the PCM block."})

def after_write(pair: Audio & U32, +count: U32, frame: U32, end: U32, stopping: Bool) -> IO(Feed):
  (audio, queued) = pair
  accepted(U32.is_ge(queued, count), audio, (frame + count : U32), end, stopping)

def refill(count: U32, drained: Bool, audio: Audio, +frame: U32, +end: U32, stopping: Bool) -> IO(Feed):
  match count drained:
    case 0 True{}:
      # The ALSA pump and device can still hold frames after the Bend ring empties.
      do IO<Feed>:
        IO.sleep(50)
        finish(audio, Playback.Ended{})
    case 0 False{}:
      IO.pure(Feed, More{audio, frame, end, stopping})
    case +n _:
      do IO<Feed>:
        pair : Audio & U32 <- Audio.write(audio, samples(U32.to_nat(n), frame, end))
        after_write(pair, n, frame, end, stopping)

def refill_at_depth(pair: Audio & U32, +frame: U32, +end: U32, stopping: Bool) -> IO(Feed):
  (audio, +queued) = pair
  refill(Sink.refill_frames((end - frame : U32), queued), U32.is_eq(frame, end) && U32.is_zero(queued), audio, frame, end, stopping)

def tick(audio: Audio, frame: U32, end: U32, stopping: Bool) -> IO(Feed):
  do IO<Feed>:
    # This is the only writer, so free space cannot shrink between the depth read and write.
    depth : Audio & U32 <- Audio.write(audio, [])
    refill_at_depth(depth, frame, end, stopping)

def on_signal(signal: Poll<&1, &1, Maybe<&1, Unit>, Unit>, audio: Audio, +frame: U32, end: U32) -> IO(Feed):
  match signal:
    case Ready{_}:
      tick(audio, frame, stop_end(frame, end), True{})
    case Wait{_}:
      tick(audio, frame, end, False{})

def wait(stopping: Bool, cancel: Chan(Unit), audio: Audio, frame: U32, end: U32) -> IO(Feed):
  match stopping:
    case True{}:
      do IO<Feed>:
        IO.sleep(Sink.poll_ms())
        tick(audio, frame, end, True{})
    case False{}:
      do IO<Feed>:
        signal : Poll<&1, &1, Maybe<&1, Unit>, Unit> <- Chan.try_recv(Unit, cancel, Sink.poll_ms())
        on_signal(signal, audio, frame, end)

def feed(fuel: Nat, state: Feed, +cancel: Chan(Unit)) -> IO(Playback.Report):
  match fuel state:
    case _ Complete{report}:
      IO.pure(Playback.Report, report)
    case 0n More{audio, _, _, _}:
      do IO<Playback.Report>:
        Audio.close(audio)
        return Playback.Fault{"Audio output did not drain before the watchdog expired."}
    case 1n+next More{audio, frame, end, stopping}:
      do IO<Playback.Report>:
        updated : Feed <- wait(stopping, cancel, audio, frame, end)
        feed(next, updated, cancel)

def play(audio: Audio, cancel: Chan(Unit)) -> IO(Playback.Report):
  do IO<Playback.Report>:
    initial : Feed <- tick(audio, 0, Sink.rate(), False{})
    feed(600n, initial, cancel)
