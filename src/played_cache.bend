import Base
import ./errors.bend as Errors
import ./infrastructure/storage_io.bend as Storage

def cache_path(value: String, suffix: String) -> Result<&2, &2, String, String>:
  Storage.absolute_path(value, suffix, "Library requires an absolute XDG_DATA_HOME or HOME path without control characters.")

def home(result: Result<&1, &1, U32 & String, String>) -> Result<&2, &2, String, String>:
  match result:
    case Fail{(_, cause)}:
      Fail{"Could not locate the cache: " ++ cause}
    case Done{value}:
      cache_path(value, "/.cache/playtone")

def choose(empty: Bool, path: String) -> IO(Result<&2, &2, String, String>):
  match empty:
    case False{}:
      IO.pure(Result<&2, &2, String, String>, cache_path(path, "/playtone"))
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

def ensure(dir: String) -> IO(Result<&2, &2, String, String>):
  Storage.command("/usr/bin/mkdir", ["-p", "-m", "700", "--", dir])

def report_artwork_startup(result: Result<&2, &2, String, String>) -> IO(Unit):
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
      report_artwork_startup(Fail{cause})
    case Done{dir}:
      do IO<Unit>:
        result : Result<&2, &2, String, String> <- ensure(dir)
        report_artwork_startup(result)

def prepare_artwork() -> IO(Unit):
  do IO<Unit>:
    root : Result<&2, &2, String, String> <- directory()
    prepare_art_at(root)
