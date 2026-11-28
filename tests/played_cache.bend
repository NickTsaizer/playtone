import Base
import ../src/decoder.bend as Decoder
import ../src/played_cache.bend as Cache
import ../src/ytmusic.bend as Music
import ./audio_stream.bend as Capture
import ./decoder_reconnect.bend as Media

def checked(result: Result<&2, &2, String, String>) -> IO(String):
  match result:
    case Done{value}:
      IO.pure(String, value)
    case Fail{cause}:
      IO.die(String, 1, cause)

def first() -> Music.Track:
  Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "First Song", "First Artist", None{}, None{}, None{}}

def old() -> Music.Track:
  Music.Track{Music.TrackId{"LMNOPQRSTUV"}, "Old Song", "Old Artist", None{}, None{}, None{}}

def history(result: Result<&2, &2, String, List<&2, Music.Track>>) -> IO(Unit):
  match result:
    case Done{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "First Song", "First Artist", None{}, None{}, None{}} <> Nil{}}:
      IO.pure(Unit, Unit{})
    case Fail{cause}:
      IO.die(Unit, 1, cause)
    case _:
      IO.die(Unit, 1, "Recently Played did not contain exactly the recorded track.")

def must_fail(result: Result<&2, &2, String, String>) -> IO(Unit):
  match result:
    case Fail{_}:
      IO.pure(Unit, Unit{})
    case Done{_}:
      IO.die(Unit, 1, "A missing input published a cache file.")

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

def checked_result(act: IO(Result<&2, &2, String, String>)) -> IO(String):
  do IO<String>:
    result : Result<&2, &2, String, String> <- act
    checked(result)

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

def run(binary: String, +scratch: String) -> IO(Unit):
  do IO<Unit>:
    +dir : String = scratch ++ "/playtone"
    +wav : String = scratch ++ "/signal.wav"
    +id : Music.TrackId = Music.TrackId{"ABCDEFGHIJK"}
    Media.ffmpeg(["-f", "lavfi", "-i", "aevalsrc=0.25|-0.125:s=48000:d=0.5", "-c:a", "pcm_s16le", wav])

    String <- checked_result(Cache.record(dir, first()))
    # History is available before decoded samples are ready.
    recent : Result<&2, &2, String, List<&2, Music.Track>> <- Cache.recent_at(Done{dir})
    history(recent)
    miss : String <- checked_result(Cache.lookup(dir, id))
    Media.compare(String.is_empty(miss), "A history-only entry was offered as cached playback.")
    failed : Result<&2, &2, String, String> <- Cache.fill(dir, first(), Music.Source{scratch ++ "/missing.wav", "", 0})
    must_fail(failed)
    after_failure : Result<&2, &2, String, List<&2, Music.Track>> <- Cache.recent_at(Done{dir})
    history(after_failure)

    String <- checked_result(Cache.fill(dir, first(), Music.Source{wav, "", 0}))
    +cached : String <- checked_result(Cache.lookup(dir, id))
    Media.compare(String.eq(cached, dir ++ "/ABCDEFGHIJK.wav"), "Cache did not publish the complete WAV.")
    original : Media.Decode <- Media.decode(Decoder.Local{wav, 0})
    replay : Media.Decode <- Media.decode(Decoder.Local{cached, 0})
    same_pcm(original, replay)

    age(cached)
    String <- checked_result(Cache.record(dir, first()))
    String <- checked_result(Cache.record(dir, old()))
    age(dir ++ "/LMNOPQRSTUV.wav")
    empty_file(dir ++ "/LMNOPQRSTUV.part")
    empty_file(dir ++ "/LMNOPQRSTUV.art~")
    old_art(dir ++ "/LMNOPQRSTUV.art")
    old_art(dir ++ "/ABCDEFGHIJK.art")
    empty_file(dir ++ "/keep-me")

    # Public startup sweeps by the header timestamp, not filesystem mtime.
    launch : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/env", ["XDG_CACHE_HOME=" ++ scratch, "PATH=/nonexistent", "ALSA_CONFIG_PATH=tests/fixtures/alsa-null.conf", binary, "--play-id", "ABCDEFGHIJK"], "", 8192, 5000))
    Capture.checked(launch)
    visible : Result<&2, &2, String, List<&2, Music.Track>> <- Cache.recent_at(Done{dir})
    history(visible)
    untouched : File <- IO.try(File, File.open(dir ++ "/keep-me", "r"))
    File.close(untouched)
    expired_fixture(dir ++ "/LMNOPQRSTUV.part")
    expired_fixture(dir ++ "/LMNOPQRSTUV.art~")
    expired_fixture(dir ++ "/LMNOPQRSTUV.art")
    recent_art : File <- IO.try(File, File.open(dir ++ "/ABCDEFGHIJK.art", "r"))
    File.close(recent_art)
    IO.print("Played history survives failed fills, exact PCM replays offline, and startup removes only expired or abandoned cache entries.")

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
