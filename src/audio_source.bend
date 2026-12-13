import Base
import ./errors.bend as Errors
import ./network_retry.bend as Retry
import ./ytmusic.bend as Music

def Resolution() -> Data:
  Result<&2, &2, String, Music.Source>

type Attempt is Data:
  Attempt{retry: Bool, outcome: Resolution()}

def transient(+detail: String) -> Bool:
  String.contains(detail, "http error 408") || String.contains(detail, "http error 429") ||
    String.contains(detail, "http error 500") || String.contains(detail, "http error 502") ||
    String.contains(detail, "http error 503") || String.contains(detail, "http error 504") ||
    String.contains(detail, "timed out") || String.contains(detail, "connection reset") ||
    String.contains(detail, "network is unreachable") || String.contains(detail, "connection refused") ||
    String.contains(detail, "remote end closed connection") || String.contains(detail, "temporary failure in name resolution") ||
    String.contains(detail, "unexpected eof while reading")

def checked_metadata(result: Resolution(), item: String) -> IO(Attempt):
  match result:
    case Fail{+cause}:
      do IO<Attempt>:
        Errors.write_error_log(item, cause)
        return Attempt{False{}, Fail{cause}}
    case Done{source}:
      IO.pure(Attempt, Attempt{False{}, Done{source}})

def resolved(result: Result<&1, &1, U32 & String, U32 & (String & String)>, item: String) -> IO(Attempt):
  match result:
    case Done{(0, (out, _))}:
      checked_metadata(Music.source_lines(String.lines(String.trim_end(out))), item)
    case Done{(status, (_, err))}:
      do IO<Attempt>:
        +diagnostic : String = String.trim(err)
        +message : String = "yt-dlp could not resolve audio (exit " ++ U32.show(status) ++ ")"
        +detail : String = Music.first_line(String.lines(diagnostic))
        Errors.write_error_log(item, message ++ ":\n" ++ Bool.pick(String, String.is_empty(diagnostic), detail, diagnostic))
        return Attempt{transient(String.to_lower(detail)), Fail{message ++ ": " ++ detail}}
    case Fail{(+code, cause)}:
      do IO<Attempt>:
        +message : String = "Could not run yt-dlp: " ++ cause
        Errors.write_error_log(item, "process error " ++ U32.show(code) ++ ": " ++ message)
        return Attempt{U32.is_eq(code, 110), Fail{message}}

def resolve_once(+id: Music.TrackId, timeout: U32) -> IO(Attempt):
  match id:
    case Music.TrackId{value}:
      do IO<Attempt>:
        result : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("yt-dlp", ["--ignore-config", "--no-warnings", "--no-playlist", "--socket-timeout", "7", "--retries", "0", "--extractor-retries", "0", "-f", "bestaudio[protocol=https]", "--print", "%(url)s", "--print", "%(http_headers.User-Agent)s", "--print", "%(available_at|0)s", "--", Music.watch_url(id)], "", 65536, timeout)
        resolved(result, "yt-dlp track " ++ value)

def resolve_before(wait: Poll<&1, &1, Maybe<&1, Unit>, Unit>, timeout: U32, id: Music.TrackId, prior: Resolution()) -> IO(Attempt):
  match wait timeout:
    case Ready{_} _:
      IO.pure(Attempt, Attempt{False{}, prior})
    case _ 0:
      IO.pure(Attempt, Attempt{False{}, prior})
    case _ available:
      resolve_once(id, available)

def resolve_attempts(remaining: Nat, attempt: Attempt, +id: Music.TrackId, +deadline: Nat, +cancel: Chan(Unit), +pause: U32) -> IO(Resolution()):
  match remaining attempt:
    case 1n+left Attempt{True{}, result}:
      do IO<Resolution()>:
        wait : Poll<&1, &1, Maybe<&1, Unit>, Unit> <- Chan.try_recv(Unit, cancel, pause)
        now : Nat <- IO.now()
        timeout : U32 = U32.from_nat(Nat.min(20000n, Nat.sub(deadline, now)))
        next : Attempt <- resolve_before(wait, timeout, id, result)
        resolve_attempts(left, next, id, deadline, cancel, U32.add(pause, Retry.delay_step()))
    case _ Attempt{_, result}:
      IO.pure(Resolution(), result)

# Audio lookup budget per song: the first attempt plus two retries (three
# tries total), shared by playback start and prefetch verification. Catalog
# requests keep Retry.count() retries.
def song_retries() -> Nat:
  2n

def resolve(+id: Music.TrackId, +cancel: Chan(Unit)) -> IO(Resolution()):
  do IO<Resolution()>:
    now : Nat <- IO.now()
    wait : Poll<&1, &1, Maybe<&1, Unit>, Unit> <- Chan.try_recv(Unit, cancel, 0)
    first : Attempt <- resolve_before(wait, 20000, id, Fail{"Audio lookup cancelled."})
    resolve_attempts(song_retries(), first, id, Nat.add(now, 55000n), cancel, Retry.delay_step())
