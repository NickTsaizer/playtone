import Base
import ./playback.bend as Playback

def write_error_log(area: String, message: String) -> IO(Unit):
  import "./error_log.c"

def die(-A: Type, area: String, code: U32, +message: String) -> IO(A):
  do IO<A>:
    write_error_log(area, message)
    IO.die(A, code, message)

def playback_fault(area: String, report: Playback.Report) -> IO(Unit):
  match report:
    case Playback.Fault{cause}:
      write_error_log(area, cause)
    case _:
      IO.pure(Unit, Unit{})
