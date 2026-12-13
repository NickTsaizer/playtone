import Base
import ../queue.bend as Queue
import ../ytmusic.bend as Music

type Action is Data:
  Write{tracks: List<&2, Music.Track>}
  Read{key: Queue.TrackKey}
  Drop{batch: U32}

def Reply(action: Action) -> Type:
  match action:
    case Write{_}:
      IO(Result<&2, &2, String, U32>)
    case Read{_}:
      IO(Result<&2, &2, String, Music.Track>)
    case Drop{_}:
      IO(Unit)

def Storage() -> Type:
  @+action: Action -> Reply(action)
