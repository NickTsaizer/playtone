import Base
import ./audio_stream.bend as Capture

# The child owns the audio handle. The parent holds the FIFO open without
# reading and supervises the child so a blocked native effect cannot hang the test.
def close_if_full(full: Bool, audio: Audio, marker: String) -> IO(Unit):
  match full:
    case True{}:
      do IO<Unit>:
        file : File <- IO.try(File, File.open(marker, "w"))
        outcome : File & Result<&1, &1, U32 & String, Unit> <- File.write(file, "Ring full for 250 ms; entering Audio.close.\n")
        Capture.wrote(outcome)
        Audio.close(audio)
    case False{}:
      IO.die(Unit, 2, "The software ring was not full at both samples.")

def close_probe(pair: Audio & U32, full_before: U32, marker: String) -> IO(Unit):
  match pair:
    case (audio, 4096):
      close_if_full(U32.is_eq(full_before, 4096), audio, marker)
    case _:
      IO.die(Unit, 2, "The ALSA output did not stall: the audio ring was not full.")

def observe_stall(pair: Audio & U32, marker: String) -> IO(Unit):
  (audio, depth) = pair
  do IO<Unit>:
    IO.sleep(250)
    later : Audio & U32 <- Audio.write(audio, [])
    close_probe(later, depth, marker)

def probe(marker: String) -> IO(Unit):
  do IO<Unit>:
    audio : Audio <- IO.try(Audio, Audio.open(48000))
    IO.sleep(250)
    filled : Audio & U32 <- Audio.write(audio, List.replicate(F32, 8192n, (0.25 : F32)))
    observe_stall(filled, marker)

def marker_text(pair: File & Result<&1, &1, U32 & String, String>) -> IO(String):
  (file, status) = pair
  do IO<String>:
    File.close(file)
    IO.try(String, IO.pure(Result<&1, &1, U32 & String, String>, status))

def read_marker(result: Result<&1, &1, U32 & String, File>) -> IO(String):
  match result:
    case Done{file}:
      do IO<String>:
        pair : File & Result<&1, &1, U32 & String, String> <- File.read(file, 256)
        marker_text(pair)
    case Fail{(2, _)}:
      IO.pure(String, "")
    case Fail{(code, cause)}:
      IO.die(String, code, cause)

def verdict(status: Result<&1, &1, U32 & String, U32 & (String & String)>, reached: Bool) -> IO(Unit):
  match status reached:
    case Fail{(110, _)} True{}:
      IO.die(Unit, 1, "Stalled ALSA sink: ring stayed full for 250 ms and Audio.close did not return before the five-second process deadline.")
    case Done{(0, _)} True{}:
      IO.print("Audio.close returned within the deadline with ALSA output stalled.")
    case Done{(code, (_, err))} _:
      IO.die(Unit, 2, "Close probe failed before proving bounded shutdown (exit " ++ U32.show(code) ++ "): " ++ err)
    case Fail{(_, cause)} _:
      IO.die(Unit, 2, "Could not verify stalled-sink shutdown: " ++ cause)

def write_config(path: String, fifo: String) -> IO(Unit):
  do IO<Unit>:
    file : File <- IO.try(File, File.open(path, "w"))
    outcome : File & Result<&1, &1, U32 & String, Unit> <- File.write(file, "pcm.silent { type null }\npcm.!default { type file slave.pcm \"silent\" format \"raw\" file \"" ++ fifo ++ "\" }\n")
    Capture.wrote(outcome)

def test(binary: String, +scratch: String) -> IO(Unit):
  do IO<Unit>:
    +fifo : String = scratch ++ "/blocked.pcm"
    +config : String = scratch ++ "/alsa.conf"
    +marker : String = scratch ++ "/close.marker"
    made : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/mkfifo", [fifo], "", 1024, 1000))
    Capture.checked(made)
    write_config(config, fifo)

    reader : File <- IO.try(File, File.open(fifo, "r+"))
    result : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("/usr/bin/env", ["ALSA_CONFIG_PATH=" ++ config, binary, "--close-probe", marker], "", 8192, 5000)
    File.close(reader)

    opened : Result<&1, &1, U32 & String, File> <- File.open(marker, "r")
    witness : String <- read_marker(opened)
    verdict(result, String.eq(witness, "Ring full for 250 ms; entering Audio.close.\n"))

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "--close-probe" <> marker <> Nil{}:
      probe(marker)
    case binary <> scratch <> Nil{}:
      test(binary, scratch)
    case _:
      IO.die(Unit, 2, "Pass an empty absolute scratch directory.")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
