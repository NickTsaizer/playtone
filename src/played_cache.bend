import Base
import ./audio.bend as Sink
import ./decoder.bend as Decoder
import ./errors.bend as Errors
import ./json.bend as Json
import ./library.bend as Library
import ./library_store.bend as Store
import ./listened.bend as Listened
import ./ytmusic.bend as Music

def home(result: Result<&1, &1, U32 & String, String>) -> Result<&2, &2, String, String>:
  match result:
    case Fail{(_, cause)}:
      Fail{"Could not locate the cache: " ++ cause}
    case Done{value}:
      Store.path(value, "/.cache/playtone")

def choose(empty: Bool, path: String) -> IO(Result<&2, &2, String, String>):
  match empty:
    case False{}:
      IO.pure(Result<&2, &2, String, String>, Store.path(path, "/playtone"))
    case True{}:
      do IO<Result<&2, &2, String, String>>:
        result : Result<&1, &1, U32 & String, String> <- IO.get_env("HOME")
        return home(result)

def directory_env(result: Result<&1, &1, U32 & String, String>) -> IO(Result<&2, &2, String, String>):
  match result:
    case Done{+path}:
      choose(String.is_empty(path), path)
    case Fail{(2, _)}:
      choose(True{}, "")
    case Fail{(_, cause)}:
      IO.pure(Result<&2, &2, String, String>, Fail{"Could not read XDG_CACHE_HOME: " ++ cause})

def directory() -> IO(Result<&2, &2, String, String>):
  do IO<Result<&2, &2, String, String>>:
    env : Result<&1, &1, U32 & String, String> <- IO.get_env("XDG_CACHE_HOME")
    directory_env(env)

def readable(result: Result<&1, &1, U32 & String, String>) -> Result<&2, &2, String, String>:
  match result:
    case Fail{(_, cause)}:
      Fail{cause}
    case Done{value}:
      Done{value}

def lookup(dir: String, id: Music.TrackId) -> IO(Result<&2, &2, String, String>):
  match id:
    case Music.TrackId{value}:
      do IO<Result<&2, &2, String, String>>:
        result : Result<&1, &1, U32 & String, String> <- Decoder.cache_disk(dir, Sink.rate(), Decoder.FindCached{value})
        return readable(result)

def written(made: Result<&2, &2, String, String>, dir: String, id: Music.TrackId, metadata: String) -> IO(Result<&2, &2, String, String>):
  match made id:
    case Fail{cause} _:
      IO.pure(Result<&2, &2, String, String>, Fail{cause})
    case Done{_} Music.TrackId{value}:
      do IO<Result<&2, &2, String, String>>:
        result : Result<&1, &1, U32 & String, String> <- Decoder.cache_disk(dir, Sink.rate(), Decoder.SavePlayed{value, metadata})
        return readable(result)

def ensure(dir: String) -> IO(Result<&2, &2, String, String>):
  Store.command("/usr/bin/mkdir", ["-p", "-m", "700", "--", dir])

def record(+dir: String, +track: Music.Track) -> IO(Result<&2, &2, String, String>):
  do IO<Result<&2, &2, String, String>>:
    made : Result<&2, &2, String, String> <- ensure(dir)
    written(made, dir, Library.track_id(track), Store.encode_track(Library.clean_track(track)))

def scan(dir: String, expiration: U32) -> IO(Result<&2, &2, String, String>):
  do IO<Result<&2, &2, String, String>>:
    result : Result<&1, &1, U32 & String, String> <- Decoder.cache_disk(dir, Sink.rate(), Decoder.ScanCache{expiration})
    return readable(result)

def fill(dir: String, track: Music.Track, source: Music.Source) -> IO(Result<&2, &2, String, String>):
  match track source:
    case Music.Track{Music.TrackId{value}, _, _, cover, _, _} Music.Source{url, agent, _}:
      do IO<Result<&2, &2, String, String>>:
        cover_url : String = Maybe.default(&2, String, cover, "")
        result : Result<&1, &1, U32 & String, String> <- Decoder.cache_disk(dir, Sink.rate(), Decoder.DecodeCached{value, url, agent, cover_url})
        return readable(result)

def stop_fills() -> IO(Unit):
  Decoder.stop_fills()

def report(result: Result<&2, &2, String, String>) -> IO(Unit):
  match result:
    case Done{_}:
      IO.pure(Unit, Unit{})
    case Fail{+cause}:
      do IO<Unit>:
        Errors.write_error_log("played cache startup", cause)
        IO.print_err("Played cache: " ++ cause)

def prepare_art_at(root: Result<&2, &2, String, String>) -> IO(Unit):
  match root:
    case Fail{cause}:
      report(Fail{cause})
    case Done{dir}:
      do IO<Unit>:
        result : Result<&2, &2, String, String> <- ensure(dir)
        report(result)

def prepare_artwork() -> IO(Unit):
  do IO<Unit>:
    root : Result<&2, &2, String, String> <- directory()
    prepare_art_at(root)

def prepare_at(root: Result<&2, &2, String, String>) -> IO(Unit):
  match root:
    case Fail{cause}:
      report(Fail{cause})
    case Done{dir}:
      do IO<Unit>:
        result : Result<&2, &2, String, String> <- scan(dir, Listened.retention())
        report(result)

def prepare() -> IO(Unit):
  do IO<Unit>:
    root : Result<&2, &2, String, String> <- directory()
    prepare_at(root)

def prepend(track: Maybe<&2, Music.Track>, rest: Result<&2, &2, String, List<&2, Music.Track>>) -> Result<&2, &2, String, List<&2, Music.Track>>:
  match track rest:
    case Some{item} Done{items}:
      Done{item <> items}
    case _ _:
      Fail{"Invalid Recently Played metadata."}

def parse_row(line: String) -> Maybe<&2, Music.Track>:
  do Maybe<&2, Music.Track>:
    node : Json.Value <- Json.parse(line)
    Store.decode_track(node)

def parse_rows(lines: List<&2, String>) -> Result<&2, &2, String, List<&2, Music.Track>>:
  match lines:
    case Nil{}:
      Done{[]}
    case line <> rest:
      prepend(parse_row(line), parse_rows(rest))

def recent_rows(result: Result<&2, &2, String, String>) -> Result<&2, &2, String, List<&2, Music.Track>>:
  match result:
    case Fail{cause}:
      Fail{cause}
    case Done{+text}:
      Bool.pick(Result<&2, &2, String, List<&2, Music.Track>>, String.is_empty(text), Done{[]}, parse_rows(String.lines(String.trim_end(text))))

def recent_at(root: Result<&2, &2, String, String>) -> IO(Result<&2, &2, String, List<&2, Music.Track>>):
  match root:
    case Fail{cause}:
      IO.pure(Result<&2, &2, String, List<&2, Music.Track>>, Fail{cause})
    case Done{dir}:
      do IO<Result<&2, &2, String, List<&2, Music.Track>>>:
        result : Result<&2, &2, String, String> <- scan(dir, 0)
        return recent_rows(result)

def history_result(result: Result<&2, &2, String, List<&2, Music.Track>>) -> IO(Result<&2, &2, String, List<&2, Music.Track>>):
  match result:
    case Fail{+cause}:
      do IO<Result<&2, &2, String, List<&2, Music.Track>>>:
        Errors.write_error_log("history", cause)
        return Fail{cause}
    case ready:
      IO.pure(Result<&2, &2, String, List<&2, Music.Track>>, ready)

def recent() -> IO(Result<&2, &2, String, List<&2, Music.Track>>):
  do IO<Result<&2, &2, String, List<&2, Music.Track>>>:
    root : Result<&2, &2, String, String> <- directory()
    result : Result<&2, &2, String, List<&2, Music.Track>> <- recent_at(root)
    history_result(result)
