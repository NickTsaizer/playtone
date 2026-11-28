import Base

# Requires a running PipeWire session and its ALSA module. The file plugin
# captures the native stream before the underlying device, without changing it.
type Capture is Data:
  Before{}
  Signal{frames: U32}
  After{frames: U32}
  Bad{}

def inspect_frame(signal: Bool, silence: Bool, state: Capture) -> Capture:
  match signal silence state:
    case True{} _ Before{}:
      Signal{1}
    case True{} _ Signal{frames}:
      Signal{U32.add(frames, 1)}
    case _ True{} Before{}:
      Before{}
    case _ True{} Signal{frames}:
      After{frames}
    case _ True{} After{frames}:
      After{frames}
    case _ _ _:
      Bad{}

def scan(bytes: List<&2, U32>, state: Capture) -> Capture:
  match bytes:
    case 0 <> 0 <> 128 <> 62 <> 0 <> 0 <> 0 <> 190 <> rest:
      scan(rest, inspect_frame(True{}, False{}, state))
    case 0 <> 0 <> 0 <> 0 <> 0 <> 0 <> 0 <> 0 <> rest:
      scan(rest, inspect_frame(False{}, True{}, state))
    case Nil{}:
      state
    case _:
      Bad{}

def verify_frames(same: Bool, frames: U32) -> IO(Unit):
  match same:
    case True{}:
      IO.print("Captured exactly 48,000 contiguous stereo signal frames.")
    case False{}:
      IO.die(Unit, 1, "Expected 48,000 captured frames, got " ++ U32.show(frames))

def finish(state: Capture) -> IO(Unit):
  match state:
    case Signal{+frames}:
      verify_frames(U32.is_eq(frames, 48000), frames)
    case After{+frames}:
      verify_frames(U32.is_eq(frames, 48000), frames)
    case Before{}:
      IO.die(Unit, 1, "Capture contained no signal.")
    case Bad{}:
      IO.die(Unit, 1, "Capture contained a gap, misaligned bytes, or wrong stereo samples.")

type ReadNext is Type:
  Reading{file: File, state: Capture}
  Finished{state: Capture}

def read_result(reply: File & Result<&1, &1, U32 & String, List<&2, U32>>, state: Capture) -> IO(ReadNext):
  match reply:
    case (file, Done{Nil{}}):
      do IO<ReadNext>:
        File.close(file)
        return Finished{state}
    case (file, Done{bytes}):
      IO.pure(ReadNext, Reading{file, scan(bytes, state)})
    case (file, Fail{(code, cause)}):
      do IO<ReadNext>:
        File.close(file)
        IO.die(ReadNext, code, cause)

def read_capture(fuel: Nat, next: ReadNext) -> IO(Unit):
  match fuel next:
    case _ Finished{state}:
      finish(state)
    case 0n Reading{file, _}:
      do IO<Unit>:
        File.close(file)
        IO.die(Unit, 1, "Capture exceeded the expected size.")
    case 1n+left Reading{file, state}:
      do IO<Unit>:
        reply : File & Result<&1, &1, U32 & String, List<&2, U32>> <- File.read_bytes(file, 8192)
        step : ReadNext <- read_result(reply, state)
        read_capture(left, step)

def wrote(pair: File & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (file, result) = pair
  do IO<Unit>:
    File.close(file)
    IO.try(Unit, IO.pure(Result<&1, &1, U32 & String, Unit>, result))

def write_config(path: String, capture: String) -> IO(Unit):
  do IO<Unit>:
    file : File <- IO.try(File, File.open(path, "w"))
    result : File & Result<&1, &1, U32 & String, Unit> <- File.write(file, "pcm.paced { type pipewire }\npcm.!default { type file slave.pcm \"paced\" format \"raw\" file \"" ++ capture ++ "\" }\n")
    wrote(result)

def checked(value: U32 & (String & String)) -> IO(Unit):
  match value:
    case (0, _):
      IO.pure(Unit, Unit{})
    case (code, (_, err)):
      IO.die(Unit, code, err)

def suite(binary: String, +scratch: String) -> IO(Unit):
  do IO<Unit>:
    +wav : String = scratch ++ "/signal.wav"
    +capture : String = scratch ++ "/capture.raw"
    +config : String = scratch ++ "/alsa.conf"
    generated : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("ffmpeg", ["-nostdin", "-loglevel", "error", "-f", "lavfi", "-i", "aevalsrc=0.25|-0.125:s=48000:d=1", "-c:a", "pcm_s16le", wav], "", 4096, 5000))
    checked(generated)
    write_config(config, capture)

    # Playback must work without an FFmpeg command on PATH.
    output : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/env", ["PATH=/nonexistent", "ALSA_CONFIG_PATH=" ++ config, binary, "--play-file", wav], "", 8192, 5000))
    checked(output)
    file : File <- IO.try(File, File.open(capture, "r"))
    read_capture(256n, Reading{file, Before{}})

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> binary <> scratch <> Nil{}:
      suite(binary, scratch)
    case _:
      IO.die(Unit, 2, "Pass the Playtone executable and an empty absolute scratch directory.")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
