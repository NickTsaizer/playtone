import Base

# Return a fixed source for either fixture track. The test linker maps it
# to a local WAV and leaves decoding to the real FFmpeg libraries.
def track_url(id: String) -> String:
  "https://fixture.googlevideo.com/" ++ id

def resolve_id(valid: Bool, id: String) -> IO(Unit):
  match valid:
    case True{}:
      IO.print(track_url(id) ++ "\nPlaytone fixture\n0")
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
