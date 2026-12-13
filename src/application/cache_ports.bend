import Base
import ../ytmusic.bend as Music

type Command is Data:
  Find{id: Music.TrackId}
  Record{track: Music.Track}
  Fill{track: Music.Track, source: Music.Source}
  Buffered{id: Music.TrackId}
  Recent{}
  Prepare{}
  Shutdown{}

type Outcome is Data:
  Miss{}
  Hit{path: String}
  DidRecord{}
  DidFill{}
  FillBusy{}
  FillCancelled{}
  BufferedFrames{frames: U32}
  Played{tracks: List<&2, Music.Track>}
  Prepared{}
  Closed{}

type Failure is Data:
  Unavailable{cause: String}
  StorageFailed{cause: String}

def Reply() -> Data:
  Result<&2, &2, Failure, Outcome>

def message(failure: Failure) -> String:
  match failure:
    case Unavailable{cause}:
      cause
    case StorageFailed{cause}:
      cause
