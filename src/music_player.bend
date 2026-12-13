import Base
import ./application/audio_ports.bend as Ports
import ./errors.bend as Errors
import ./library.bend as Library
import ./listened.bend as Listened
import ./application/cache_ports.bend as CachePorts
import ./playback.bend as Playback
import ./ytmusic.bend as Music

def play_ready(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), stopped: Bool, url: String, agent: String, start: U32, settings: Playback.Settings, port: Playback.Port) -> IO(Playback.Report):
  match stopped:
    case True{}:
      IO.pure(Playback.Report, Playback.Cancelled{})
    case False{}:
      decode(Ports.Remote{url, agent, start}, settings, port)

def wait_at(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), supported: Bool, duration: U32, url: String, agent: String, start: U32, settings: Playback.Settings, +port: Playback.Port) -> IO(Playback.Report):
  match supported:
    case False{}:
      IO.pure(Playback.Report, Playback.Fault{"YouTube did not make this stream available yet. Try again later."})
    case True{}:
      do IO<Playback.Report>:
        stopped : Bool <- Ports.stop_requested(port, duration)
        play_ready(~resolve_source, ~decode, stopped, url, agent, start, settings, port)

def wait_ms(+at: U32, +now: U32) -> U32:
  (1000 * (U32.max(at, now) - now) : U32)

def check_time(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), now: Maybe<&2, U32>, +at: U32, url: String, agent: String, start: U32, settings: Playback.Settings, port: Playback.Port) -> IO(Playback.Report):
  match now:
    case Some{+seconds}:
      wait_at(~resolve_source, ~decode, U32.is_le(at, (seconds + 20 : U32)), wait_ms(at, seconds), url, agent, start, settings, port)
    case None{}:
      IO.pure(Playback.Report, Playback.Fault{"Could not read the clock for YouTube stream availability."})

def clock(result: Result<&1, &1, U32 & String, U32 & (String & String)>) -> Maybe<&2, U32>:
  match result:
    case Done{(0, (seconds, _))}:
      U32.read(String.trim(seconds))
    case _:
      None{}

type Source is Data:
  OnDisk{path: String}
  RemoteMedia{source: Music.Source}

def play_source(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), source: Source, start: U32, settings: Playback.Settings, port: Playback.Port) -> IO(Playback.Report):
  match source:
    case OnDisk{path}:
      decode(Ports.Local{path, start}, settings, port)
    case RemoteMedia{Music.Source{url, agent, 0}}:
      wait_at(~resolve_source, ~decode, True{}, 0, url, agent, start, settings, port)
    case RemoteMedia{Music.Source{url, agent, at}}:
      do IO<Playback.Report>:
        stamp : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("date", ["-u", "+%s"], "", 512, 500)
        check_time(~resolve_source, ~decode, clock(stamp), at, url, agent, start, settings, port)

def counter() -> IO(Chan(U32)):
  do IO<Chan(U32)>:
    +carry : Chan(U32) <- Chan.new(U32, 1)
    Result<&1, &1, U32, Unit> <- Chan.send(U32, carry, 0)
    return carry

def keep_counter(existing: Maybe<&2, Chan(U32)>) -> IO(Chan(U32)):
  match existing:
    case Some{carry}:
      IO.pure(Chan(U32), carry)
    case None{}:
      counter()

def text_start(value: Maybe<&1, U32>) -> U32:
  match value:
    case Some{frames}:
      frames
    case None{}:
      0

def cache_warning(port: Playback.Port, +cause: String) -> IO(Unit):
  match port:
    case Playback.Port{_, _, reports}:
      do IO<Unit>:
        Errors.write_error_log("played cache", cause)
        Poll<&1, &1, Result<&1, &1, Playback.Report, Unit>, Playback.Report> <- Chan.try_send(Playback.Report, reports, Playback.Warning{"Played cache: " ++ cause}, 0)
        return Unit{}

def fill_result(result: CachePorts.Reply(), port: Playback.Port) -> IO(Unit):
  match result:
    case Done{CachePorts.DidFill{}}:
      IO.pure(Unit, Unit{})
    case Done{CachePorts.FillBusy{}}:
      IO.pure(Unit, Unit{})
    case Done{CachePorts.FillCancelled{}}:
      IO.pure(Unit, Unit{})
    case Fail{failure}:
      cache_warning(port, CachePorts.message(failure))
    case Done{_}:
      cache_warning(port, "Playback cache repository returned an unexpected fill result.")

def publish_fill(frames: U32, port: Playback.Port) -> IO(Unit):
  match frames port:
    case 0 _:
      IO.pure(Unit, Unit{})
    case _ Playback.Port{_, _, reports}:
      do IO<Unit>:
        Poll<&1, &1, Result<&1, &1, Playback.Report, Unit>, Playback.Report> <- Chan.try_send(Playback.Report, reports, Playback.FillProgress{frames}, 0)
        return Unit{}

def sample_fill(reply: CachePorts.Reply(), port: Playback.Port) -> IO(Unit):
  match reply:
    case Done{CachePorts.BufferedFrames{frames}}:
      publish_fill(frames, port)
    case Fail{_}:
      IO.pure(Unit, Unit{})
    case Done{_}:
      cache_warning(port, "Playback cache repository returned an unexpected buffer result.")

def poll_fill(~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), fuel: Nat, stopped: Poll<&1, &1, Maybe<&1, Unit>, Unit>, +id: Music.TrackId, +stop: Chan(Unit), +port: Playback.Port) -> IO(Unit):
  match fuel stopped:
    case 1n+left Wait{_}:
      do IO<Unit>:
        reply : CachePorts.Reply() <- cache_repository(CachePorts.Buffered{id})
        sample_fill(reply, port)
        next : Poll<&1, &1, Maybe<&1, Unit>, Unit> <- Chan.try_recv(Unit, stop, 250)
        poll_fill(~cache_repository, left, next, id, stop, port)
    case _ _:
      IO.pure(Unit, Unit{})

def fill_cache(~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), track: Music.Track, source: Music.Source, port: Playback.Port) -> IO(Unit):
  do IO<Unit>:
    result : CachePorts.Reply() <- cache_repository(CachePorts.Fill{track, source})
    fill_result(result, port)

def after_record(written: CachePorts.Reply(), port: Playback.Port) -> IO(Unit):
  match written:
    case Fail{failure}:
      cache_warning(port, CachePorts.message(failure))
    case Done{CachePorts.DidRecord{}}:
      IO.pure(Unit, Unit{})
    case Done{_}:
      cache_warning(port, "Playback cache repository returned an unexpected record result.")

type Session is Data:
  Listening{track: Music.Track, cache_enabled: Bool, source: Source, prior: U32, carry: Chan(U32), stop: Chan(Unit)}

def qualify(~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), needed: Bool, session: Session, port: Playback.Port) -> IO(Unit):
  match needed session:
    case True{} Listening{track, True{}, _, _, _, _}:
      do IO<Unit>:
        written : CachePorts.Reply() <- cache_repository(CachePorts.Record{track})
        after_record(written, port)
    case _ _:
      IO.pure(Unit, Unit{})

def finished(carry: Chan(U32), total: U32, report: Playback.Report) -> IO(Playback.Report):
  do IO<Playback.Report>:
    Result<&1, &1, U32, Unit> <- Chan.send(U32, carry, total)
    return report

def monitor(~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), fuel: Nat, received: Maybe<Playback.Report>, +best: U32, +session: Session, +input: Chan(Playback.Report), +port: Playback.Port) -> IO(Playback.Report):
  match fuel received session:
    case 1n+left Some{Playback.Progress{+frames, buffered}} Listening{_, _, _, prior, _, _}:
      do IO<Playback.Report>:
        +total : U32 = Listened.total(prior, frames)
        qualify(~cache_repository, Bool.not(Listened.qualifies(best)) && Listened.qualifies(total), session, port)
        Ports.publish(port, Playback.Progress{frames, buffered})
        next : Maybe<Playback.Report> <- Chan.recv(Playback.Report, input)
        monitor(~cache_repository, left, next, U32.max(best, total), session, input, port)
    case 1n+left Some{Playback.Opened{}} _:
      do IO<Playback.Report>:
        Ports.publish(port, Playback.Opened{})
        next : Maybe<Playback.Report> <- Chan.recv(Playback.Report, input)
        monitor(~cache_repository, left, next, best, session, input, port)
    case 1n+left Some{Playback.Loaded{}} Listening{+track, True{}, RemoteMedia{media}, _, _, stop}:
      do IO<Playback.Report>:
        Ports.publish(port, Playback.Loaded{})
        IO.spawn(Unit, fill_cache(~cache_repository, track, media, port))
        IO.spawn(Unit, poll_fill(~cache_repository, 10000000n, Wait{Unit{}}, Library.track_id(track), stop, port))
        next : Maybe<Playback.Report> <- Chan.recv(Playback.Report, input)
        monitor(~cache_repository, left, next, best, session, input, port)
    case 1n+left Some{Playback.Loaded{}} _:
      do IO<Playback.Report>:
        Ports.publish(port, Playback.Loaded{})
        next : Maybe<Playback.Report> <- Chan.recv(Playback.Report, input)
        monitor(~cache_repository, left, next, best, session, input, port)
    case _ Some{report} Listening{_, _, _, _, carry, _}:
      finished(carry, best, report)
    case _ None{} Listening{_, _, _, _, carry, _}:
      finished(carry, best, Playback.Fault{"Decoder closed without a playback result."})

def decode_job(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), source: Source, start: U32, initial: Playback.Settings, port: Playback.Port, +reports: Chan(Playback.Report)) -> IO(Unit):
  do IO<Unit>:
    result : Playback.Report <- play_source(~resolve_source, ~decode, source, start, initial, port)
    Result<&1, &1, Playback.Report, Unit> <- Chan.send(Playback.Report, reports, result)
    Chan.close(Playback.Report, reports)

def playback_area(track: Music.Track) -> String:
  match track:
    case Music.Track{Music.TrackId{id}, _, _, _, _, _}:
      "playback track " ++ id

def duration_frames(+track: Music.Track) -> U32:
  match track:
    case Music.Track{_, _, _, _, _, duration}:
      match duration:
        case Some{seconds}:
          (U32.min(seconds, 80000) * 48000 : U32)
        case None{}:
          0

def publish_local_total(+source: Source, +track: Music.Track, port: Playback.Port) -> IO(Unit):
  match source:
    case OnDisk{_}:
      Ports.publish(port, Playback.FillProgress{duration_frames(track)})
    case RemoteMedia{_}:
      IO.pure(Unit, Unit{})

def segment(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), +track: Music.Track, cache_enabled: Bool, +source: Source, start: U32, initial: Playback.Settings, +carry: Chan(U32), +port: Playback.Port) -> IO(Playback.Report):
  match port:
    case Playback.Port{cancel, settings, _}:
      do IO<Playback.Report>:
        saved : Maybe<U32> <- Chan.recv(U32, carry)
        +prior : U32 = text_start(saved)
        +input : Chan(Playback.Report) <- Chan.new(Playback.Report, 4)
        publish_local_total(source, track, port)
        IO.spawn(Unit, decode_job(~resolve_source, ~decode, source, start, initial, Playback.Port{cancel, settings, input}, input))
        first : Maybe<Playback.Report> <- Chan.recv(Playback.Report, input)
        +stop : Chan(Unit) <- Chan.new(Unit, 1)
        +result : Playback.Report <- monitor(~cache_repository, 10000000n, first, prior, Listening{track, cache_enabled, source, prior, carry, stop}, input, port)
        Chan.close(Unit, stop)
        Errors.playback_fault(playback_area(track), result)
        return result

def stream_ready(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), stopped: Bool, result: Ports.Resolution(), track: Music.Track, cache_enabled: Bool, start: U32, initial: Playback.Settings, carry: Chan(U32), port: Playback.Port) -> IO(Playback.Report):
  match stopped result:
    case True{} _:
      IO.pure(Playback.Report, Playback.Cancelled{})
    case False{} Fail{cause}:
      IO.pure(Playback.Report, Playback.Fault{cause})
    case False{} Done{source}:
      segment(~resolve_source, ~decode, ~cache_repository, track, cache_enabled, RemoteMedia{source}, start, initial, carry, port)

def stream(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), +track: Music.Track, cache_enabled: Bool, start: U32, initial: Playback.Settings, carry: Chan(U32), +port: Playback.Port) -> IO(Playback.Report):
  match port:
    case Playback.Port{cancel, _, _}:
      do IO<Playback.Report>:
        result : Ports.Resolution() <- resolve_source(Library.track_id(track), cancel)
        stopped : Bool <- Ports.stop_requested(port, 0)
        stream_ready(~resolve_source, ~decode, ~cache_repository, stopped, result, track, cache_enabled, start, initial, carry, port)

def use_cache(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), result: CachePorts.Reply(), track: Music.Track, start: U32, initial: Playback.Settings, carry: Chan(U32), +port: Playback.Port) -> IO(Playback.Report):
  match result:
    case Fail{CachePorts.Unavailable{cause}}:
      do IO<Playback.Report>:
        cache_warning(port, cause)
        stream(~resolve_source, ~decode, ~cache_repository, track, False{}, start, initial, carry, port)
    case Fail{CachePorts.StorageFailed{cause}}:
      do IO<Playback.Report>:
        cache_warning(port, cause)
        stream(~resolve_source, ~decode, ~cache_repository, track, True{}, start, initial, carry, port)
    case Done{CachePorts.Miss{}}:
      stream(~resolve_source, ~decode, ~cache_repository, track, True{}, start, initial, carry, port)
    case Done{CachePorts.Hit{path}}:
      segment(~resolve_source, ~decode, ~cache_repository, track, True{}, OnDisk{path}, start, initial, carry, port)
    case Done{CachePorts.FillBusy{}}:
      stream(~resolve_source, ~decode, ~cache_repository, track, True{}, start, initial, carry, port)
    case Done{CachePorts.FillCancelled{}}:
      stream(~resolve_source, ~decode, ~cache_repository, track, True{}, start, initial, carry, port)
    case Done{_}:
      IO.pure(Playback.Report, Playback.Fault{"Playback cache repository returned an unexpected operation result."})

def play(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), +track: Music.Track, start: U32, initial: Playback.Settings, carry: Chan(U32), port: Playback.Port) -> IO(Playback.Report):
  do IO<Playback.Report>:
    cached : CachePorts.Reply() <- cache_repository(CachePorts.Find{Library.track_id(track)})
    use_cache(~resolve_source, ~decode, ~cache_repository, cached, track, start, initial, carry, port)

def play_id(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), id: Music.TrackId, port: Playback.Port) -> IO(Playback.Report):
  match id:
    case Music.TrackId{+value}:
      do IO<Playback.Report>:
        carry : Chan(U32) <- counter()
        play(~resolve_source, ~decode, ~cache_repository, Music.Track{Music.TrackId{value}, value, "", None{}, None{}, None{}}, 0, Playback.Settings{False{}, 100}, carry, port)
