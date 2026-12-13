import Base
import ./json.bend as Json
import ./library.bend as Library
import ./infrastructure/storage_io.bend as Storage
import ./safe_text.bend as Text
import ./ytmusic.bend as Music

def optional_text(value: Json.Value) -> Maybe<&2, Maybe<&2, String>>:
  match value:
    case Json.Scalar{}:
      Some{None{}}
    case Json.JsonText{title}:
      Some{Some{title}}
    case _:
      None{}

def duration(value: Json.Value) -> Maybe<&2, Maybe<&2, U32>>:
  match value:
    case Json.Scalar{}:
      Some{None{}}
    case Json.Number{Some{0}}:
      Some{None{}}
    case Json.Number{Some{seconds}}:
      Some{Some{seconds}}
    case _:
      None{}

def track(+value: Json.Value) -> Maybe<&2, Music.Track>:
  do Maybe<&2, Music.Track>:
    record : Maybe<&2, String> <- optional_text(Json.field(value, "album"))
    artist : Maybe<&2, String> <- optional_text(Json.field(value, "artist"))
    seconds : Maybe<&2, U32> <- duration(Json.field(value, "duration"))
    return Music.Track{Music.TrackId{Json.text(Json.field(value, "id"))}, Json.text(Json.field(value, "title")),
      Maybe.default(&2, String, artist, ""), None{}, record, seconds}

def tracks(items: List<&2, Json.Value>) -> Maybe<&2, List<&2, Music.Track>>:
  match items:
    case Nil{}:
      Some{[]}
    case item <> rest:
      do Maybe<&2, List<&2, Music.Track>>:
        head : Music.Track <- track(item)
        tail : List<&2, Music.Track> <- tracks(rest)
        return head <> tail

def named(name: String, rows: List<&2, Music.Track>) -> Library.Imported:
  match name:
    case "Liked Songs":
      Library.ImportedFavorites{rows}
    case other:
      Library.ImportedPlaylist{other, rows}

def playlists(fields: List<&2, Json.Field>) -> Maybe<&2, List<&2, Library.Imported>>:
  match fields:
    case Nil{}:
      Some{[]}
    case Json.Field{name, Json.Array{rows}} <> rest:
      do Maybe<&2, List<&2, Library.Imported>>:
        items : List<&2, Music.Track> <- tracks(rows)
        tail : List<&2, Library.Imported> <- playlists(rest)
        return named(name, items) <> tail
    case _:
      None{}

def list_object(value: Json.Value) -> Maybe<&2, List<&2, Library.Imported>>:
  match value:
    case Json.Object{fields}:
      playlists(fields)
    case _:
      None{}

def command(data: Maybe<&2, List<&2, Library.Imported>>) -> Result<&2, &2, String, Library.Command>:
  match data:
    case Some{lists}:
      Done{Library.ImportPlaylists{lists}}
    case None{}:
      Fail{"Drift playlists.json has invalid playlist data."}

def decoded(data: Maybe<&2, Json.Value>) -> Result<&2, &2, String, Library.Command>:
  match data:
    case Some{value}:
      command(list_object(Json.field(value, "playlists")))
    case None{}:
      Fail{"Drift playlists.json is not valid JSON."}

def parse(text: String) -> Result<&2, &2, String, Library.Command>:
  decoded(Json.parse(text))

def read_result(result: Result<&2, &2, String, String>) -> Result<&2, &2, String, Library.Command>:
  match result:
    case Done{body}:
      parse(body)
    case Fail{cause}:
      Fail{"Could not read Drift playlists.json: " ++ cause}

def captured(result: Result<&1, &1, U32 & String, U32 & (String & String)>) -> Result<&2, &2, String, Library.Command>:
  match result:
    case Fail{(27, _)}:
      Fail{"Drift playlists.json exceeds 2 MiB."}
    case _:
      read_result(Storage.command_result(result))

def read_path(valid: Bool, home: String) -> IO(Result<&2, &2, String, Library.Command>):
  match valid:
    case True{}:
      do IO<Result<&2, &2, String, Library.Command>>:
        +limit : U32 = 2097152
        found : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("/usr/bin/head",
          ["-c", U32.show((limit + 1 : U32)), "--", home ++ "/.config/drift/playlists.json"], "", limit, 2000)
        return captured(found)
    case False{}:
      IO.pure(Result<&2, &2, String, Library.Command>, Fail{"Drift import requires an absolute HOME path."})

def from_home(home: Result<&1, &1, U32 & String, String>) -> IO(Result<&2, &2, String, Library.Command>):
  match home:
    case Done{+path}:
      read_path(String.starts_with(path, "/") && Text.has_no_controls(path), path)
    case Fail{(_, cause)}:
      IO.pure(Result<&2, &2, String, Library.Command>, Fail{"Could not locate Drift playlists: " ++ cause})

def read() -> IO(Result<&2, &2, String, Library.Command>):
  do IO<Result<&2, &2, String, Library.Command>>:
    home : Result<&1, &1, U32 & String, String> <- IO.get_env("HOME")
    from_home(home)
