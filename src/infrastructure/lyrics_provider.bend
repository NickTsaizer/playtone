import Base
import ../errors.bend as Errors
import ../json.bend as Json
import ../lyrics.bend as Lyrics
import ../ytmusic.bend as Music

def duration_of(+track: Music.Track) -> U32:
  match track:
    case Music.Track{_, _, _, _, _, duration}:
      match duration:
        case Some{seconds}:
          seconds
        case None{}:
          0

def args(+track: Music.Track) -> List<String>:
  match track:
    case Music.Track{_, title, artist, _, album, _}:
      ["-s", "-f", "-A", "playtone (https://lrclib.net/)",
        "https://lrclib.net/api/get?track_name=" ++ Lyrics.percent_encode(title) ++
        "&artist_name=" ++ Lyrics.percent_encode(artist) ++
        "&album_name=" ++ Lyrics.percent_encode(Maybe.default(&2, String, album, "")) ++
        "&duration=" ++ U32.show(duration_of(track))]

def text_of(value: Json.Value) -> String:
  match value:
    case Json.JsonText{text}:
      text
    case _:
      ""

def text_field(+root: Json.Value, +key: String) -> String:
  text_of(Json.field(root, key))

# Each field crosses the native boundary in one word. Convert to the lyric
# model here rather than depending on the layout of its sum types in C.
type DecodedWord is Data:
  DecodedWord{start: U32, end: U32, text: String}

type DecodedLine is Data:
  DecodedLine{start: U32, text: String, words: List<&2, DecodedWord>}

def decode_lyricsfile(yaml: String) -> IO(Maybe<&2, List<&2, DecodedLine>>):
  import "./lyricsfile.c"

def timed_words(words: List<&2, DecodedWord>) -> List<&2, Lyrics.TimedWord>:
  match words:
    case Nil{}:
      []
    case DecodedWord{start, end, text} <> rest:
      Lyrics.TimedWord{start, end, text} <> timed_words(rest)

def line_content(text: String, words: List<&2, DecodedWord>) -> Lyrics.LineText:
  match words:
    case Nil{}:
      Lyrics.LineText{text}
    case head <> rest:
      Lyrics.WordText{timed_words(head <> rest)}

def timed_lines(lines: List<&2, DecodedLine>) -> List<&2, Lyrics.Line>:
  match lines:
    case Nil{}:
      []
    case DecodedLine{start, text, words} <> rest:
      Lyrics.Line{start, line_content(text, words)} <> timed_lines(rest)

def timed_reply(decoded: Maybe<&2, List<&2, DecodedLine>>, synced: String, plain: String) -> IO(Maybe<&2, Lyrics.Song>):
  match decoded:
    case None{}:
      do IO<Maybe<&2, Lyrics.Song>>:
        Errors.write_error_log("lyrics", "LRCLIB sent an invalid or unsupported Lyricsfile.")
        return Some{Lyrics.song_of(synced, plain)}
    case Some{Nil{}}:
      IO.pure(Maybe<&2, Lyrics.Song>, Some{Lyrics.song_of(synced, plain)})
    case Some{line <> rest}:
      IO.pure(Maybe<&2, Lyrics.Song>, Some{Lyrics.Song{timed_lines(line <> rest), []}})

def decode_song(yaml: String, synced: String, plain: String) -> IO(Maybe<&2, Lyrics.Song>):
  match yaml:
    case SNil{}:
      IO.pure(Maybe<&2, Lyrics.Song>, Some{Lyrics.song_of(synced, plain)})
    case SCon{c, rest}:
      do IO<Maybe<&2, Lyrics.Song>>:
        lines : Maybe<&2, List<&2, DecodedLine>> <- decode_lyricsfile(SCon{c, rest})
        timed_reply(lines, synced, plain)

def song_of_root(root: Maybe<&2, Json.Value>) -> IO(Maybe<&2, Lyrics.Song>):
  match root:
    case Some{+value}:
      decode_song(text_field(value, "lyricsfile"), text_field(value, "syncedLyrics"), text_field(value, "plainLyrics"))
    case None{}:
      IO.pure(Maybe<&2, Lyrics.Song>, None{})

def song_of_body(body: String) -> IO(Maybe<&2, Lyrics.Song>):
  song_of_root(Json.parse(body))

def song_reply(result: Result<&1, &1, U32 & String, U32 & (String & String)>) -> IO(Maybe<&2, Lyrics.Song>):
  match result:
    case Done{(0, (body, _))}:
      song_of_body(body)
    case _:
      IO.pure(Maybe<&2, Lyrics.Song>, None{})

def fetch(+track: Music.Track) -> IO(Maybe<&2, Lyrics.Song>):
  do IO<Maybe<&2, Lyrics.Song>>:
    result : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("curl", args(track), "", 262144, 10000)
    song_reply(result)
