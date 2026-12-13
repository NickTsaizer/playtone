import Base
import ../playback.bend as Playback
import ../ytmusic.bend as Music

type StreamInfo is Data:
  StreamInfo{title: String, heard: List<&2, Music.Track>}

type PanelSnapshot is Data:
  PanelSnapshot{track: Maybe<&2, Music.Track>, generation: Nat, can_seek: Bool, position: U32, buffered: U32, total: Maybe<&2, U32>, volume: U32, phase: Playback.Phase, loading: Bool, paused: Bool, shuffle: Playback.ShuffleMode, repeat: Playback.Repeat, stream: Maybe<&2, StreamInfo>}
