import Base
import ../src/application/audio_ports.bend as AudioPorts
import ../src/application/cache_ports.bend as CachePorts
import ../src/infrastructure/playback_cache_repository.bend as Repository
import ../src/ytmusic.bend as Music
import ./audio_stream.bend as Capture
import ./decoder_reconnect.bend as Media

def first() -> Music.Track:
  Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "First Song", "First Artist", None{}, None{}, None{}}

def old() -> Music.Track:
  Music.Track{Music.TrackId{"LMNOPQRSTUV"}, "Old Song", "Old Artist", None{}, None{}, None{}}

def history(result: CachePorts.Reply()) -> IO(Unit):
  match result:
    case Done{CachePorts.Played{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "First Song", "First Artist", None{}, None{}, None{}} <> Nil{}}}:
      IO.pure(Unit, Unit{})
    case Fail{failure}:
      IO.die(Unit, 1, CachePorts.message(failure))
    case _:
      IO.die(Unit, 1, "Recently Played did not contain exactly the recorded track.")

def must_fail(result: CachePorts.Reply(), message: String) -> IO(Unit):
  match result:
    case Fail{CachePorts.StorageFailed{cause}}:
      Media.compare(Bool.not(String.is_empty(cause)), "Storage failure lost its cause.")
    case _:
      IO.die(Unit, 1, message)

def expect(result: CachePorts.Reply(), expected: CachePorts.Outcome) -> IO(Unit):
  match result expected:
    case Done{CachePorts.DidRecord{}} CachePorts.DidRecord{}:
      IO.pure(Unit, Unit{})
    case Done{CachePorts.DidFill{}} CachePorts.DidFill{}:
      IO.pure(Unit, Unit{})
    case Done{CachePorts.FillBusy{}} CachePorts.FillBusy{}:
      IO.pure(Unit, Unit{})
    case Done{CachePorts.FillCancelled{}} CachePorts.FillCancelled{}:
      IO.pure(Unit, Unit{})
    case Done{CachePorts.Closed{}} CachePorts.Closed{}:
      IO.pure(Unit, Unit{})
    case Done{CachePorts.Miss{}} CachePorts.Miss{}:
      IO.pure(Unit, Unit{})
    case Done{CachePorts.BufferedFrames{frames}} CachePorts.BufferedFrames{wanted}:
      Media.compare(U32.is_eq(frames, wanted), "Cache reported the wrong downloaded PCM length.")
    case Done{CachePorts.Played{[]}} CachePorts.Played{[]}:
      IO.pure(Unit, Unit{})
    case Done{CachePorts.Prepared{}} CachePorts.Prepared{}:
      IO.pure(Unit, Unit{})
    case Fail{failure} _:
      IO.die(Unit, 1, CachePorts.message(failure))
    case _ _:
      IO.die(Unit, 1, "Unexpected cache repository outcome.")

def check(command: CachePorts.Command, expected: CachePorts.Outcome) -> IO(Unit):
  do IO<Unit>:
    result : CachePorts.Reply() <- Repository.execute(command)
    expect(result, expected)

def check_history() -> IO(Unit):
  do IO<Unit>:
    result : CachePorts.Reply() <- Repository.execute(CachePorts.Recent{})
    history(result)

def cached_path(result: CachePorts.Reply()) -> IO(String):
  match result:
    case Done{CachePorts.Hit{path}}:
      IO.pure(String, path)
    case Done{_}:
      IO.die(String, 1, "Playback cache repository did not return the saved entry.")
    case Fail{failure}:
      IO.die(String, 1, CachePorts.message(failure))

def same_pcm(input: Media.Decode, saved: Media.Decode) -> IO(Unit):
  match input saved:
    case Media.End{samples, 24000} Media.End{cached, 24000}:
      Media.compare(Media.samples_equal(samples, cached), "Cache changed PCM samples or channel order.")
    case _ _:
      IO.die(Unit, 1, "Cached track lost frames or failed to decode.")

def age(path: String) -> IO(Unit):
  do IO<Unit>:
    file : File <- IO.try(File, File.open(path, "r+"))
    result : File & Result<&1, &1, U32 & String, Unit> <- File.write_at(file, 44, [1, 0, 0, 0, 0, 0, 0, 0])
    Capture.wrote(result)

def empty_file(path: String) -> IO(Unit):
  do IO<Unit>:
    file : File <- IO.try(File, File.open(path, "w"))
    File.close(file)

def verify_absent(result: Result<&1, &1, U32 & String, File>) -> IO(Unit):
  match result:
    case Fail{(2, _)}:
      IO.pure(Unit, Unit{})
    case Fail{(code, cause)}:
      IO.die(Unit, code, cause)
    case Done{file}:
      do IO<Unit>:
        File.close(file)
        IO.die(Unit, 1, "Abandoned cache file was not removed.")

def expired_fixture(path: String) -> IO(Unit):
  do IO<Unit>:
    result : Result<&1, &1, U32 & String, File> <- File.open(path, "r")
    verify_absent(result)

def old_art(+path: String) -> IO(Unit):
  do IO<Unit>:
    empty_file(path)
    result : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/touch", ["-m", "-d", "@1", "--", path], "", 1024, 1500))
    Capture.checked(result)

def temporary_present(result: Result<&1, &1, U32 & String, File>) -> IO(Bool):
  match result:
    case Done{file}:
      do IO<Bool>:
        File.close(file)
        return True{}
    case Fail{(2, _)}:
      do IO<Bool>:
        IO.sleep(5)
        return False{}
    case Fail{(code, cause)}:
      IO.die(Bool, code, cause)

def await_temporary(fuel: Nat, ready: Bool, +path: String) -> IO(Unit):
  match fuel ready:
    case _ True{}:
      IO.pure(Unit, Unit{})
    case 0n False{}:
      IO.die(Unit, 1, "The gated fill did not open its temporary file.")
    case 1n+left False{}:
      do IO<Unit>:
        result : Result<&1, &1, U32 & String, File> <- File.open(path, "r")
        present : Bool <- temporary_present(result)
        await_temporary(left, present, path)

def decoded_fixture(result: Media.Decode) -> IO(Unit):
  match result:
    case Media.End{_, 24000}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Could not open the gated fill fixture through the decoder.")

def cancel_active(+cached: String, +dir: String, +scratch: String) -> IO(Unit):
  do IO<Unit>:
    # The wrapper holds the second open at this URL until the cache cancels it.
    +url : String = "https://fixture.googlevideo.com/ABCDEFGHIJK"
    played : Media.Decode <- Media.decode(AudioPorts.Remote{url, "fixture", 0})
    decoded_fixture(played)
    moved : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/mv", ["--", cached, scratch ++ "/previous.wav"], "", 4096, 1500))
    Capture.checked(moved)
    check(CachePorts.Record{first()}, CachePorts.DidRecord{})

    +fill : CachePorts.Command = CachePorts.Fill{first(), Music.Source{url, "fixture", 0}}
    job : Chan(CachePorts.Reply()) <- IO.fork(CachePorts.Reply(), Repository.execute(fill))
    +temporary : String = dir ++ "/ABCDEFGHIJK.part"
    await_temporary(400n, False{}, temporary)
    check(CachePorts.Find{Music.TrackId{"ABCDEFGHIJK"}}, CachePorts.Miss{})
    check_history()
    check(CachePorts.Record{first()}, CachePorts.DidRecord{})
    check(fill, CachePorts.FillBusy{})

    check(CachePorts.Shutdown{}, CachePorts.Closed{})
    expired_fixture(temporary)
    stopped : CachePorts.Reply() <- IO.join(CachePorts.Reply(), job)
    expect(stopped, CachePorts.FillCancelled{})
    check(CachePorts.Find{Music.TrackId{"ABCDEFGHIJK"}}, CachePorts.Miss{})
    check_history()

def run(binary: String, +scratch: String) -> IO(Unit):
  do IO<Unit>:
    +dir : String = scratch ++ "/playtone"
    +wav : String = scratch ++ "/signal.wav"
    +id : Music.TrackId = Music.TrackId{"ABCDEFGHIJK"}
    Media.ffmpeg(["-f", "lavfi", "-i", "aevalsrc=0.25|-0.125:s=48000:d=0.5", "-c:a", "pcm_s16le", wav])

    check(CachePorts.Find{id}, CachePorts.Miss{})
    check(CachePorts.Buffered{id}, CachePorts.BufferedFrames{0})
    failed : CachePorts.Reply() <- Repository.execute(CachePorts.Fill{first(), Music.Source{scratch ++ "/missing.wav", "", 0}})
    must_fail(failed, "A missing input did not report a storage failure.")
    check(CachePorts.Recent{}, CachePorts.Played{[]})

    check(CachePorts.Fill{first(), Music.Source{wav, "", 0}}, CachePorts.DidFill{})
    check(CachePorts.Buffered{id}, CachePorts.BufferedFrames{24000})
    check(CachePorts.Prepare{}, CachePorts.Prepared{})
    check(CachePorts.Recent{}, CachePorts.Played{[]})
    found : CachePorts.Reply() <- Repository.execute(CachePorts.Find{id})
    +cached : String <- cached_path(found)
    Media.compare(String.eq(cached, dir ++ "/ABCDEFGHIJK.wav"), "Cache did not publish the complete WAV.")
    original : Media.Decode <- Media.decode(AudioPorts.Local{wav, 0})
    replay : Media.Decode <- Media.decode(AudioPorts.Local{cached, 0})
    same_pcm(original, replay)

    age(cached)
    check(CachePorts.Record{first()}, CachePorts.DidRecord{})
    check(CachePorts.Record{old()}, CachePorts.DidRecord{})
    age(dir ++ "/LMNOPQRSTUV.wav")
    empty_file(dir ++ "/LMNOPQRSTUV.part")
    empty_file(dir ++ "/LMNOPQRSTUV.art~")
    old_art(dir ++ "/LMNOPQRSTUV.art")
    old_art(dir ++ "/ABCDEFGHIJK.art")
    empty_file(dir ++ "/keep-me")

    # Public startup sweeps by the header timestamp, not filesystem mtime.
    launch : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/env", ["XDG_CACHE_HOME=" ++ scratch, "PATH=/nonexistent", "ALSA_CONFIG_PATH=tests/fixtures/alsa-null.conf", binary, "--play-id", "ABCDEFGHIJK"], "", 8192, 5000))
    Capture.checked(launch)
    check_history()
    untouched : File <- IO.try(File, File.open(dir ++ "/keep-me", "r"))
    File.close(untouched)
    expired_fixture(dir ++ "/LMNOPQRSTUV.part")
    expired_fixture(dir ++ "/LMNOPQRSTUV.art~")
    expired_fixture(dir ++ "/LMNOPQRSTUV.art")
    recent_art : File <- IO.try(File, File.open(dir ++ "/ABCDEFGHIJK.art", "r"))
    File.close(recent_art)

    cancel_active(cached, dir, scratch)
    empty_file(dir ++ "/BBBBBBBBBBB.wav")
    corrupt : CachePorts.Reply() <- Repository.execute(CachePorts.Find{Music.TrackId{"BBBBBBBBBBB"}})
    must_fail(corrupt, "A corrupt entry was treated as a cache miss.")
    broken_history : CachePorts.Reply() <- Repository.execute(CachePorts.Recent{})
    must_fail(broken_history, "History hid a storage failure.")

    check(CachePorts.Shutdown{}, CachePorts.Closed{})
    check(CachePorts.Fill{old(), Music.Source{wav, "", 0}}, CachePorts.FillCancelled{})
    expired_fixture(dir ++ "/LMNOPQRSTUV.part")
    IO.print("Played cache passed: history, offline PCM, expiration, explicit failures, concurrent access, and shutdown.")

def args(values: List<String>) -> IO(Unit):
  match values:
    case _ <> binary <> scratch <> Nil{}:
      run(binary, scratch)
    case _:
      IO.die(Unit, 2, "Pass the Playtone binary and an empty scratch directory.")

def main() -> IO(Unit):
  do IO<Unit>:
    values : List<String> <- IO.args()
    args(values)
