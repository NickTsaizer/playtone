import Base
import ../src/audio.bend as Sink
import ../src/tone.bend as Tone

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, label)

def drained_schedule(consumed: List<&2, U32>, +remaining: U32, +queued: U32) -> Bool:
  match consumed:
    case Nil{}:
      U32.is_zero(remaining) && U32.is_zero(queued)
    case +elapsed <> rest:
      +depth = (queued - elapsed : U32)
      +write = Sink.refill_frames(remaining, depth)
      U32.is_le(elapsed, queued) && U32.is_le((depth + write : U32), Sink.high_water()) &&
        drained_schedule(rest, (remaining - write : U32), (depth + write : U32))

def queue() -> IO(Unit):
  do IO<Unit>:
    +start : U32 = Sink.refill_frames(48000, 0)
    expect(U32.is_eq(start, 3840), "initial fill must queue 80 ms before the first wait")
    expect(U32.is_zero(Sink.refill_frames(10000, 2881)), "refill must wait above the low-water mark")
    expect(U32.is_eq(Sink.refill_frames(10000, 2880), 960), "refill must start at the low-water mark")
    expect(U32.is_eq(Sink.refill_frames(10000, 1440), 2400), "a delayed poll must refill the full deficit in one write")
    expect(U32.is_zero(Sink.refill_frames(10000, 5000)), "unexpected high depth must not wrap the refill size")
    expect(U32.is_eq(Sink.refill_frames(120, 2880), 120), "final write must not add frames past the end")
    expect(U32.is_zero(Sink.refill_frames(0, 0)), "drained source must not write more PCM")
    expect(drained_schedule([240, 240, 240, 1920, 240, 240, 240, 240, 3000], 2760, start), "queue must absorb a delayed refill and finish without losing frames")

def stereo_pair(samples: List<&2, F32>) -> Bool:
  match samples:
    case a <> b <> Nil{}:
      F32.is_eq(a, b)
    case _:
      False{}

def waveform() -> IO(Unit):
  do IO<Unit>:
    expect(F32.is_eq(Tone.tone_sample(0, 48000), 0.0), "tone must start at zero")
    expect(F32.is_eq(Tone.tone_sample(47999, 48000), 0.0), "tone must end at zero")
    expect(F32.is_lt(F32.abs(Tone.tone_sample(30, 48000)), 0.01), "onset must fade in")
    expect(F32.is_lt(F32.abs(Tone.tone_sample(47970, 48000)), 0.01), "tail must fade out")
    expect(F32.is_eq(Tone.tone_sample(990, 48000), Tone.tone_sample(1110, 48000)), "absolute phase must not reset at arbitrary block boundaries")
    expect(stereo_pair(Tone.samples(1n, 990, 48000)), "sample count and stereo pairing are wrong")
    +end : U32 = Tone.stop_end(987, 48000)
    expect(U32.is_eq(end, 1467), "cancel must leave one fade after the last submitted frame")
    expect(U32.is_eq(Tone.stop_end(47800, 48000), 48000), "cancel must not extend natural completion")
    expect(F32.is_lt(F32.abs((Tone.tone_sample(987, end) - Tone.tone_sample(986, 48000) : F32)), 0.007), "cancel must not jump at the start of the fade")
    expect(F32.is_eq(Tone.tone_sample((end - 1 : U32), end), 0.0), "cancel fade must end at zero")

def main() -> IO(Unit):
  do IO<Unit>:
    queue()
    waveform()
    IO.print("Audio buffer and waveform tests passed.")
