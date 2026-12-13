import Base
import ../playback.bend as Playback
import ../ytmusic.bend as Music

type Input is Data:
  Local{path: String, start: U32}
  Remote{url: String, agent: String, start: U32}

def Resolution() -> Data:
  Result<&2, &2, String, Music.Source>

def publish(port: Playback.Port, report: Playback.Report) -> IO(Unit):
  match port:
    case Playback.Port{_, _, events}:
      do IO<Unit>:
        Result<&1, &1, Playback.Report, Unit> <- Chan.send(Playback.Report, events, report)
        return Unit{}

def stop_requested(port: Playback.Port, wait: U32) -> IO(Bool):
  match port:
    case Playback.Port{cancel, _, _}:
      do IO<Bool>:
        stop : Poll<&1, &1, Maybe<&1, Unit>, Unit> <- Chan.try_recv(Unit, cancel, wait)
        return Playback.cancelled(stop)
