import Base

type TrackId is Data:
  TrackId{value: String}

type Source is Data:
  Source{url: String, agent: String, available_at: U32}

type Track is Data:
  Track{id: TrackId, title: String, artist: String, artwork: Maybe<&2, String>, album: Maybe<&2, String>, duration: Maybe<&2, U32>}

def valid_chars(value: String) -> Bool:
  match value:
    case SNil{}:
      True{}
    case SCon{+c, rest}:
      (Char.is_alpha(c) || Char.is_digit(c) || Char.is_eq(c, '_') || Char.is_eq(c, '-')) && valid_chars(rest)

def checked_id(valid: Bool, value: String) -> Maybe<&2, TrackId>:
  match valid:
    case True{}:
      Some{TrackId{value}}
    case False{}:
      None{}

def track_id(+value: String) -> Maybe<&2, TrackId>:
  checked_id(Nat.is_eq(String.length(value), 11n) && valid_chars(value), value)

def watch_url(id: TrackId) -> String:
  match id:
    case TrackId{value}:
      "https://music.youtube.com/watch?v=" ++ value

def visible(text: String, +low: U32) -> Bool:
  match text:
    case SNil{}:
      True{}
    case SCon{c, rest}:
      +code = Char.to_u32(c)
      U32.is_ge(code, low) && U32.is_le(code, 126) && visible(rest, low)

def host_chars(s: String) -> Bool:
  match s:
    case SNil{}:
      True{}
    case SCon{+c, rest}:
      (Char.is_lower(c) || Char.is_digit(c) || Char.is_eq(c, '.') || Char.is_eq(c, '-')) && host_chars(rest)

def googlevideo(parts: List<&2, String>) -> Bool:
  match parts:
    case _ <> _ <> +host <> _ <> _:
      host_chars(host) && String.ends_with(host, ".googlevideo.com")
    case _:
      False{}

def stream_url(+url: String) -> Bool:
  String.starts_with(url, "https://") && visible(url, 33) && googlevideo(String.split(url, '/'))

def check_source(ok: Bool, url: String, agent: String, time: Maybe<&2, U32>) -> Result<&2, &2, String, Source>:
  match ok time:
    case True{} Some{at}:
      Done{Source{url, agent, at}}
    case _ _:
      Fail{"yt-dlp returned invalid audio stream metadata."}

def source_lines(lines: List<&2, String>) -> Result<&2, &2, String, Source>:
  match lines:
    case +url <> +agent <> available <> Nil{}:
      check_source(stream_url(url) && visible(agent, 32) && Bool.not(String.is_empty(agent)), url, agent, U32.read(available))
    case _:
      Fail{"yt-dlp did not return one audio-only stream."}

def first_line(lines: List<&2, String>) -> String:
  match lines:
    case line <> _:
      String.take(line, 250n)
    case Nil{}:
      "no error details"

def resolved(result: Result<&1, &1, U32 & String, U32 & (String & String)>) -> Result<&2, &2, String, Source>:
  match result:
    case Done{(0, (out, _))}:
      source_lines(String.lines(String.trim_end(out)))
    case Done{(status, (_, err))}:
      Fail{"yt-dlp could not resolve audio (exit " ++ U32.show(status) ++ "): " ++ first_line(String.lines(String.trim(err)))}
    case Fail{(_, cause)}:
      Fail{"Could not run yt-dlp: " ++ cause}

def resolve(id: TrackId) -> IO(Result<&2, &2, String, Source>):
  do IO<Result<&2, &2, String, Source>>:
    result : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("yt-dlp", ["--ignore-config", "--no-warnings", "--no-playlist", "--socket-timeout", "7", "--retries", "0", "--extractor-retries", "0", "-f", "bestaudio[protocol=https]", "--print", "%(url)s", "--print", "%(http_headers.User-Agent)s", "--print", "%(available_at|0)s", "--", watch_url(id)], "", 65536, 20000)
    return resolved(result)
