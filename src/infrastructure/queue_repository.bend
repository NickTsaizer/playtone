import Base
import ../application/queue_ports.bend as Ports
import ../queue.bend as Queue
import ../ytmusic.bend as Music
import ./session_blob.bend as Blob
import ./session_codec.bend as Codec

def decoded(track: Maybe<&2, Music.Track>) -> Result<&2, &2, String, Music.Track>:
  match track:
    case Some{value}:
      Done{value}
    case None{}:
      Fail{"Invalid track in session storage."}

def loaded(result: Result<&2, &2, String, String>) -> Result<&2, &2, String, Music.Track>:
  match result:
    case Done{text}:
      decoded(Codec.decode_track(text))
    case Fail{cause}:
      Fail{cause}

def run(+action: Ports.Action) -> Ports.Reply(action):
  match action:
    case Ports.Write{tracks}:
      Blob.store_rows(Codec.encode_tracks(tracks))
    case Ports.Read{Queue.TrackKey{batch, row}}:
      do IO<Result<&2, &2, String, Music.Track>>:
        result : Result<&2, &2, String, String> <- Blob.load_row(batch, row)
        return loaded(result)
    case Ports.Drop{batch}:
      Blob.discard_blob(batch)
