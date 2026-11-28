import Base

# Return a fixed source for either fixture track. The test linker maps it
# to a local WAV and leaves decoding to the real FFmpeg libraries.
def track_url(id: String) -> String:
  "https://fixture.googlevideo.com/" ++ id

def resolved_url(reject: Bool, id: String) -> IO(Unit):
  match reject:
    case True{}:
      do IO<Unit>:
        IO.print("private-fixture-stdout")
        IO.die(Unit, 1, "ERROR: [youtube] Unable to download API page: HTTP Error 503: Service Unavailable\nFixture diagnostic beyond the terminal notice.\nRequest: https://fixture.googlevideo.com/audio?sig=private-fixture-url\nCookie: private-fixture-cookie")
    case False{}:
      IO.print(track_url(id) ++ "\nPlaytone fixture\n0")

def close_log(pair: File & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (file, result) = pair
  do IO<Unit>:
    File.close(file)
    IO.try(Unit, IO.pure(Result<&1, &1, U32 & String, Unit>, result))

def read_log(pair: File & Result<&1, &1, U32 & String, String>) -> IO(Nat):
  (file, result) = pair
  do IO<Nat>:
    File.close(file)
    text : String <- IO.try(String, IO.pure(Result<&1, &1, U32 & String, String>, result))
    return String.length(text)

def attempts(+path: String) -> IO(Nat):
  do IO<Nat>:
    log : File <- IO.try(File, File.open(path, "a"))
    result : File & Result<&1, &1, U32 & String, Unit> <- File.write(log, "x")
    close_log(result)
    file : File <- IO.try(File, File.open(path, "r"))
    read : File & Result<&1, &1, U32 & String, String> <- File.read(file, 32)
    read_log(read)

def simulated(id: String, mode: Result<&1, &1, U32 & String, String>) -> IO(Unit):
  match mode:
    case Done{""}:
      resolved_url(False{}, id)
    case Done{+setting}:
      do IO<Unit>:
        path : String <- IO.try(String, IO.get_env("PLAYTONE_TEST_RESOLVE_LOG"))
        count : Nat <- attempts(path)
        resolved_url(String.eq(setting, "fail") || Nat.is_le(count, 5n), id)
    case Fail{_}:
      resolved_url(False{}, id)

def resolve_id(valid: Bool, id: String) -> IO(Unit):
  match valid:
    case True{}:
      do IO<Unit>:
        mode : Result<&1, &1, U32 & String, String> <- IO.get_env("PLAYTONE_TEST_RESOLVE")
        simulated(id, mode)
    case False{}:
      IO.die(Unit, 99, "Resolver received an invalid track URL.")

def resolve(args: List<String>) -> IO(Unit):
  match args:
    case Nil{}:
      IO.die(Unit, 99, "Expected the requested track URL.")
    case +url <> Nil{}:
      +id = String.drop(url, 34n)
      expected = "https://music.youtube.com/watch?v=" ++ id
      resolve_id(String.eq(expected, url) && Nat.is_eq(String.length(id), 11n), id)
    case _ <> rest:
      resolve(rest)

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> tail:
      resolve(tail)
    case Nil{}:
      IO.die(Unit, 99, "Missing executable name.")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
