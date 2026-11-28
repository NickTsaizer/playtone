import Base
import ./audio_source.bend as AudioSource
import ./decoder.bend as Decoder
import ./errors.bend as Errors
import ./library.bend as Library
import ./listened.bend as Listened
import ./played_cache.bend as Cache
import ./playback.bend as Playback
import ./ytmusic.bend as Music

def play_ready(stopped: Bool, url: String, agent: String, start: U32, settings: Playback.Settings, port: Playback.Port) -> IO(Playback.Report):
  match stopped:
    case True{}:
      IO.pure(Playback.Report, Playback.Cancelled{})
    case False{}:
      Decoder.play(Decoder.Remote{url, agent, start}, settings, port)

def wait_at(supported: Bool, duration: U32, url: String, agent: String, start: U32, settings: Playback.Settings, +port: Playback.Port) -> IO(Playback.Report):
  match supported:
    case False{}:
      IO.pure(Playback.Report, Playback.Fault{"YouTube did not make this stream available yet. Try again later."})
    case True{}:
      do IO<Playback.Report>:
        stopped : Bool <- Decoder.stop_requested(port, duration)
        play_ready(stopped, url, agent, start, settings, port)

def wait_ms(+at: U32, +now: U32) -> U32:
  (1000 * (U32.max(at, now) - now) : U32)

def check_time(now: Maybe<&2, U32>, +at: U32, url: String, agent: String, start: U32, settings: Playback.Settings, port: Playback.Port) -> IO(Playback.Report):
  match now:
    case Some{+seconds}:
      wait_at(U32.is_le(at, (seconds + 20 : U32)), wait_ms(at, seconds), url, agent, start, settings, port)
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

def play_source(source: Source, start: U32, settings: Playback.Settings, port: Playback.Port) -> IO(Playback.Report):
  match source:
    case OnDisk{path}:
      Decoder.play(Decoder.Local{path, start}, settings, port)
    case RemoteMedia{Music.Source{url, agent, 0}}:
      wait_at(True{}, 0, url, agent, start, settings, port)
    case RemoteMedia{Music.Source{url, agent, at}}:
      do IO<Playback.Report>:
        stamp : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("date", ["-u", "+%s"], "", 512, 500)
        check_time(clock(stamp), at, url, agent, start, settings, port)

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

def warn(result: Result<&2, &2, String, String>, port: Playback.Port) -> IO(Unit):
  match result:
    case Done{_}:
      IO.pure(Unit, Unit{})
    case Fail{cause}:
      cache_warning(port, cause)

def fill_cache(dir: String, track: Music.Track, source: Music.Source, port: Playback.Port) -> IO(Unit):
  do IO<Unit>:
    result : Result<&2, &2, String, String> <- Cache.fill(dir, track, source)
    warn(result, port)

def after_record(written: Result<&2, &2, String, String>, dir: String, track: Music.Track, source: Source, port: Playback.Port) -> IO(Unit):
  match written source:
    case Fail{cause} _:
      cache_warning(port, cause)
    case Done{_} RemoteMedia{media}:
      IO.spawn(Unit, fill_cache(dir, track, media, port))
    case Done{_} _:
      IO.pure(Unit, Unit{})

type Session is Data:
  Listening{track: Music.Track, cache: Maybe<&2, String>, source: Source, prior: U32, carry: Chan(U32)}

def qualify(needed: Bool, session: Session, port: Playback.Port) -> IO(Unit):
  match needed session:
    case True{} Listening{+track, Some{+dir}, source, _, _}:
      do IO<Unit>:
        written : Result<&2, &2, String, String> <- Cache.record(dir, track)
        after_record(written, dir, track, source, port)
    case _ _:
      IO.pure(Unit, Unit{})

def finished(carry: Chan(U32), total: U32, report: Playback.Report) -> IO(Playback.Report):
  do IO<Playback.Report>:
    Result<&1, &1, U32, Unit> <- Chan.send(U32, carry, total)
    return report

def monitor(fuel: Nat, received: Maybe<Playback.Report>, +best: U32, +session: Session, +input: Chan(Playback.Report), +port: Playback.Port) -> IO(Playback.Report):
  match fuel received session:
    case 1n+left Some{Playback.Progress{+frames}} Listening{_, _, _, prior, _}:
      do IO<Playback.Report>:
        +total : U32 = Listened.total(prior, frames)
        qualify(Bool.not(Listened.qualifies(best)) && Listened.qualifies(total), session, port)
        Decoder.publish(port, Playback.Progress{frames})
        next : Maybe<Playback.Report> <- Chan.recv(Playback.Report, input)
        monitor(left, next, U32.max(best, total), session, input, port)
    case 1n+left Some{Playback.Opened{}} _:
      do IO<Playback.Report>:
        Decoder.publish(port, Playback.Opened{})
        next : Maybe<Playback.Report> <- Chan.recv(Playback.Report, input)
        monitor(left, next, best, session, input, port)
    case 1n+left Some{Playback.Loaded{}} _:
      do IO<Playback.Report>:
        Decoder.publish(port, Playback.Loaded{})
        next : Maybe<Playback.Report> <- Chan.recv(Playback.Report, input)
        monitor(left, next, best, session, input, port)
    case _ Some{report} Listening{_, _, _, _, carry}:
      finished(carry, best, report)
    case _ None{} Listening{_, _, _, _, carry}:
      finished(carry, best, Playback.Fault{"Decoder closed without a playback result."})

def decode_job(source: Source, start: U32, initial: Playback.Settings, port: Playback.Port, +reports: Chan(Playback.Report)) -> IO(Unit):
  do IO<Unit>:
    result : Playback.Report <- play_source(source, start, initial, port)
    Result<&1, &1, Playback.Report, Unit> <- Chan.send(Playback.Report, reports, result)
    Chan.close(Playback.Report, reports)

def playback_area(track: Music.Track) -> String:
  match track:
    case Music.Track{Music.TrackId{id}, _, _, _, _, _}:
      "playback track " ++ id

def segment(+track: Music.Track, dir: Maybe<&2, String>, +source: Source, start: U32, initial: Playback.Settings, +carry: Chan(U32), +port: Playback.Port) -> IO(Playback.Report):
  match port:
    case Playback.Port{cancel, settings, _}:
      do IO<Playback.Report>:
        saved : Maybe<U32> <- Chan.recv(U32, carry)
        +prior : U32 = text_start(saved)
        +input : Chan(Playback.Report) <- Chan.new(Playback.Report, 4)
        IO.spawn(Unit, decode_job(source, start, initial, Playback.Port{cancel, settings, input}, input))
        first : Maybe<Playback.Report> <- Chan.recv(Playback.Report, input)
        +result : Playback.Report <- monitor(10000000n, first, prior, Listening{track, dir, source, prior, carry}, input, port)
        Errors.playback_fault(playback_area(track), result)
        return result

def stream_ready(stopped: Bool, result: AudioSource.Resolution(), track: Music.Track, dir: Maybe<&2, String>, start: U32, initial: Playback.Settings, carry: Chan(U32), port: Playback.Port) -> IO(Playback.Report):
  match stopped result:
    case True{} _:
      IO.pure(Playback.Report, Playback.Cancelled{})
    case False{} Fail{cause}:
      IO.pure(Playback.Report, Playback.Fault{cause})
    case False{} Done{source}:
      segment(track, dir, RemoteMedia{source}, start, initial, carry, port)

def stream(+track: Music.Track, dir: Maybe<&2, String>, start: U32, initial: Playback.Settings, carry: Chan(U32), +port: Playback.Port) -> IO(Playback.Report):
  match port:
    case Playback.Port{cancel, _, _}:
      do IO<Playback.Report>:
        result : AudioSource.Resolution() <- AudioSource.resolve(Library.track_id(track), cancel)
        stopped : Bool <- Decoder.stop_requested(port, 0)
        stream_ready(stopped, result, track, dir, start, initial, carry, port)

def use_cache(result: Result<&2, &2, String, String>, track: Music.Track, dir: String, start: U32, initial: Playback.Settings, carry: Chan(U32), +port: Playback.Port) -> IO(Playback.Report):
  match result:
    case Fail{cause}:
      do IO<Playback.Report>:
        cache_warning(port, cause)
        stream(track, Some{dir}, start, initial, carry, port)
    case Done{""}:
      stream(track, Some{dir}, start, initial, carry, port)
    case Done{path}:
      segment(track, Some{dir}, OnDisk{path}, start, initial, carry, port)

def with_root(root: Result<&2, &2, String, String>, +track: Music.Track, start: U32, initial: Playback.Settings, carry: Chan(U32), +port: Playback.Port) -> IO(Playback.Report):
  match root:
    case Fail{cause}:
      do IO<Playback.Report>:
        cache_warning(port, cause)
        stream(track, None{}, start, initial, carry, port)
    case Done{+dir}:
      do IO<Playback.Report>:
        result : Result<&2, &2, String, String> <- Cache.lookup(dir, Library.track_id(track))
        use_cache(result, track, dir, start, initial, carry, port)

def play(track: Music.Track, start: U32, initial: Playback.Settings, carry: Chan(U32), port: Playback.Port) -> IO(Playback.Report):
  do IO<Playback.Report>:
    root : Result<&2, &2, String, String> <- Cache.directory()
    with_root(root, track, start, initial, carry, port)

def play_id(id: Music.TrackId, port: Playback.Port) -> IO(Playback.Report):
  match id:
    case Music.TrackId{+value}:
      do IO<Playback.Report>:
        carry : Chan(U32) <- counter()
        play(Music.Track{Music.TrackId{value}, value, "", None{}, None{}, None{}}, 0, Playback.Settings{False{}, 100}, carry, port)
