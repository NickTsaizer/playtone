import Base
import ../json.bend as Json
import ../library.bend as Library
import ../ytmusic.bend as Music

def optional(value: Maybe<&2, String>) -> String:
  match value:
    case Some{text}:
      text
    case None{}:
      ""

def optional_seconds(value: Maybe<&2, U32>) -> String:
  match value:
    case Some{seconds}:
      U32.show(seconds)
    case None{}:
      ""

def encode(track: Music.Track) -> String:
  match track:
    case Music.Track{Music.TrackId{id}, title, artist, _, album, duration}:
      "[" ++ String.join([Json.quote(id), Json.quote(title), Json.quote(artist), Json.quote(optional(album)), Json.quote(optional_seconds(duration))], ",") ++ "]"

def album(text: String) -> Maybe<&2, String>:
  match text:
    case "":
      None{}
    case value:
      Some{value}

def duration(text: String) -> Maybe<&2, Maybe<&2, U32>>:
  match text:
    case "":
      Some{None{}}
    case value:
      do Maybe<&2, Maybe<&2, U32>>:
        seconds : U32 <- U32.read(value)
        return Some{seconds}

def validated_track(ok: Bool, track: Music.Track) -> Maybe<&2, Music.Track>:
  match ok:
    case True{}:
      Some{track}
    case False{}:
      None{}

def decode(value: Json.Value) -> Maybe<&2, Music.Track>:
  match value:
    case Json.Array{Json.JsonText{id} <> Json.JsonText{title} <> Json.JsonText{artist} <> Json.JsonText{record} <> Json.JsonText{time} <> Nil{}}:
      do Maybe<&2, Music.Track>:
        seconds : Maybe<&2, U32> <- duration(time)
        +track : Music.Track = Music.Track{Music.TrackId{id}, title, artist, None{}, album(record), seconds}
        validated_track(Library.valid_track(track), track)
    case _:
      None{}
