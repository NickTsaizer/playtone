import Base
import ./audio.bend as Sink
import ./controls.bend as Controls
import ./playback.bend as Playback

type Input is Data:
  Local{path: String, start: U32}
  Remote{url: String, agent: String, start: U32}

type Reader is Type:
  Reader{low: U32, high: U32}

type Block is Data:
  Block{frames: U32, samples: List<&2, F32>}

def open_av(source: String, agent: String, start: U32, rate: U32) -> IO(Result<&1, &1, U32 & String, Reader>):
  import "./ffmpeg_decode.c"

def read_pcm(reader: Reader, max_frames: U32) -> IO(Reader & Result<&1, &1, U32 & String, Maybe<&2, Block>>):
  import "./ffmpeg_decode.c"

def close_input(reader: Reader) -> IO(Unit):
  import "./ffmpeg_decode.c"

type CacheAction is Data:
  FindCached{id: String}
  SavePlayed{id: String, metadata: String}
  ScanCache{expiration: U32}
  DecodeCached{id: String, source: String, agent: String, cover_url: String}

def cache_disk(directory: String, rate: U32, action: CacheAction) -> IO(Result<&1, &1, U32 & String, String>):
  import "./ffmpeg_decode.c"

def stop_fills() -> IO(Unit):
  import "./ffmpeg_decode.c"

def open_input(input: Input) -> IO(Result<&1, &1, U32 & String, Reader>):
  match input:
    case Local{path, start}:
      open_av(path, "", start, Sink.rate())
    case Remote{url, agent, start}:
      open_av(url, agent, start, Sink.rate())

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

def latest(reply: Poll<&1, &1, Maybe<&1, Playback.Settings>, Unit>, current: Playback.Settings) -> Playback.Settings:
  match reply:
    case Ready{Some{value}}:
      value
    case _:
      current

def settings(port: Playback.Port, current: Playback.Settings) -> IO(Playback.Settings):
  match port:
    case Playback.Port{_, Some{bus}, _}:
      do IO<Playback.Settings>:
        reply : Poll<&1, &1, Maybe<&1, Playback.Settings>, Unit> <- Chan.try_recv(Playback.Settings, bus, 0)
        return latest(reply, current)
    case _:
      IO.pure(Playback.Settings, current)

type Feed is Data:
  Feed{deadline: Nat, settings: Playback.Settings, submitted: U32, report_at: Nat}

type Pump is Type:
  Reading{reader: Reader, audio: Audio, feed: Feed}
  Finishing{report: Playback.Report}

type Depth is Type:
  Depth{audio: Audio, queued: U32}

def depth_of(pair: Audio & U32) -> Depth:
  (audio, queued) = pair
  Depth{audio, queued}

def finish(reader: Reader, audio: Audio, report: Playback.Report) -> IO(Pump):
  do IO<Pump>:
    close_input(reader)
    Audio.close(audio)
    return Finishing{report}

def report_progress(due: Bool, +now: Nat, report_at: Nat, frames: U32, port: Playback.Port) -> IO(Nat):
  match due:
    case True{}:
      do IO<Nat>:
        publish(port, Playback.Progress{frames})
        return Nat.add(now, 250n)
    case False{}:
      IO.pure(Nat, report_at)

def heard(+submitted: U32, queued: U32) -> U32:
  U32.sub(submitted, U32.min(submitted, queued))

def finish_measured(depth: Depth, submitted: U32, report: Playback.Report, port: Playback.Port) -> IO(Pump):
  match depth:
    case Depth{audio, queued}:
      do IO<Pump>:
        publish(port, Playback.Progress{heard(submitted, queued)})
        Audio.close(audio)
        return Finishing{report}

def finish_segment(reader: Reader, audio: Audio, feed: Feed, report: Playback.Report, port: Playback.Port) -> IO(Pump):
  match feed:
    case Feed{_, _, submitted, _}:
      do IO<Pump>:
        depth : Audio & U32 <- Audio.write(audio, [])
        close_input(reader)
        finish_measured(depth_of(depth), submitted, report, port)

def drain(fuel: Nat, stopped: Bool, depth: Depth, +submitted: U32, +port: Playback.Port) -> IO(Pump):
  match fuel stopped depth:
    case _ True{} current:
      finish_measured(current, submitted, Playback.Cancelled{}, port)
    case _ False{} Depth{audio, 0}:
      do IO<Pump>:
        cancel : Bool <- stop_requested(port, 50)
        finish_measured(Depth{audio, 0}, submitted, Bool.pick(Playback.Report, cancel, Playback.Cancelled{}, Playback.Ended{}), port)
    case 0n False{} current:
      finish_measured(current, submitted, Playback.Fault{"Audio ring did not empty."}, port)
    case 1n+next False{} Depth{audio, _}:
      do IO<Pump>:
        cancel : Bool <- stop_requested(port, Sink.poll_ms())
        pair : Audio & U32 <- Audio.write(audio, [])
        drain(next, cancel, depth_of(pair), submitted, port)

def eof(report: Playback.Report, reader: Reader, audio: Audio, submitted: U32, port: Playback.Port) -> IO(Pump):
  match report:
    case Playback.Ended{}:
      do IO<Pump>:
        close_input(reader)
        depth : Audio & U32 <- Audio.write(audio, [])
        drain(600n, False{}, depth_of(depth), submitted, port)
    case other:
      finish(reader, audio, other)

def announce(submitted: U32, port: Playback.Port) -> IO(Unit):
  match submitted:
    case 0:
      publish(port, Playback.Loaded{})
    case _:
      IO.pure(Unit, Unit{})

def after_write(pair: Audio & U32, reader: Reader, feed: Feed) -> Pump:
  (audio, _) = pair
  Reading{reader, audio, feed}

def received(stop: Bool, reader: Reader, result: Result<&1, &1, U32 & String, Maybe<&2, Block>>, audio: Audio, feed: Feed, +port: Playback.Port) -> IO(Pump):
  match stop result feed:
    case True{} _ current:
      finish_segment(reader, audio, current, Playback.Cancelled{}, port)
    case False{} Fail{(_, cause)} current:
      finish_segment(reader, audio, current, Playback.Fault{cause}, port)
    case False{} Done{None{}} Feed{_, _, +submitted, _}:
      eof(Playback.end_report(Bool.not(U32.is_zero(submitted))), reader, audio, submitted, port)
    case False{} Done{Some{Block{frames, samples}}} Feed{_, Playback.Settings{paused, +volume}, +submitted, report_at}:
      do IO<Pump>:
        now : Nat <- IO.now()
        pair : Audio & U32 <- Audio.write(audio, Controls.apply_volume(volume, samples))
        announce(submitted, port)
        return after_write(pair, reader, Feed{Nat.add(now, 6500n), Playback.Settings{paused, volume}, U32.add(submitted, frames), report_at})

def handle_reply(stop: Bool, reply: Reader & Result<&1, &1, U32 & String, Maybe<&2, Block>>, audio: Audio, feed: Feed, port: Playback.Port) -> IO(Pump):
  (reader, result) = reply
  received(stop, reader, result, audio, feed, port)

def fill(frames: U32, expired: Bool, reader: Reader, audio: Audio, feed: Feed, +port: Playback.Port) -> IO(Pump):
  match frames expired:
    case 0 True{}:
      finish(reader, audio, Playback.Fault{"Audio ring stopped making room."})
    case 0 False{}:
      IO.pure(Pump, Reading{reader, audio, feed})
    case n _:
      do IO<Pump>:
        reply : Reader & Result<&1, &1, U32 & String, Maybe<&2, Block>> <- read_pcm(reader, n)
        stop : Bool <- stop_requested(port, 0)
        handle_reply(stop, reply, audio, feed, port)

def refill(paused: Bool, reader: Reader, audio: Audio, queued: U32, +now: Nat, feed: Feed, port: Playback.Port) -> IO(Pump):
  match paused feed:
    case True{} Feed{_, current, submitted, report_at}:
      IO.pure(Pump, Reading{reader, audio, Feed{Nat.add(now, 6500n), current, submitted, report_at}})
    case False{} Feed{+deadline, current, submitted, report_at}:
      fill(Sink.refill_frames(Sink.high_water(), queued), Nat.is_ge(now, deadline), reader, audio, Feed{deadline, current, submitted, report_at}, port)

def service_depth(depth: Depth, reader: Reader, feed: Feed, +current: Playback.Settings, +port: Playback.Port) -> IO(Pump):
  match depth feed current:
    case Depth{audio, +queued} Feed{deadline, _, +submitted, +report_at} Playback.Settings{paused, _}:
      do IO<Pump>:
        +now : Nat <- IO.now()
        +estimated : U32 = heard(submitted, queued)
        next_report : Nat <- report_progress(Nat.is_le(report_at, now), now, report_at, estimated, port)
        refill(paused, reader, audio, queued, now, Feed{deadline, current, submitted, next_report}, port)

def pump_step(stop: Bool, reader: Reader, audio: Audio, +feed: Feed, +port: Playback.Port) -> IO(Pump):
  match stop feed:
    case True{} current:
      finish_segment(reader, audio, current, Playback.Cancelled{}, port)
    case False{} Feed{_, current, _, _}:
      do IO<Pump>:
        next : Playback.Settings <- settings(port, current)
        depth : Audio & U32 <- Audio.write(audio, [])
        service_depth(depth_of(depth), reader, feed, next, port)

def pump(fuel: Nat, state: Pump, +port: Playback.Port) -> IO(Playback.Report):
  match fuel state:
    case _ Finishing{report}:
      IO.pure(Playback.Report, report)
    case 0n Reading{reader, audio, _}:
      do IO<Playback.Report>:
        close_input(reader)
        Audio.close(audio)
        return Playback.Fault{"Playback limit reached."}
    case 1n+next Reading{reader, audio, feed}:
      do IO<Playback.Report>:
        stop : Bool <- stop_requested(port, Sink.poll_ms())
        updated : Pump <- pump_step(stop, reader, audio, feed, port)
        pump(next, updated, port)

def open_sink(result: Result<&1, &1, U32 & String, Audio>, reader: Reader, initial: Playback.Settings, +port: Playback.Port) -> IO(Playback.Report):
  match result:
    case Fail{(_, cause)}:
      do IO<Playback.Report>:
        close_input(reader)
        return Playback.Fault{cause}
    case Done{audio}:
      do IO<Playback.Report>:
        publish(port, Playback.Opened{})
        +now : Nat <- IO.now()
        pump(10000000n, Reading{reader, audio, Feed{Nat.add(now, 6500n), initial, 0, now}}, port)

def opened(stop: Bool, result: Result<&1, &1, U32 & String, Reader>, initial: Playback.Settings, port: Playback.Port) -> IO(Playback.Report):
  match stop result:
    case True{} Done{reader}:
      do IO<Playback.Report>:
        close_input(reader)
        return Playback.Cancelled{}
    case True{} Fail{_}:
      IO.pure(Playback.Report, Playback.Cancelled{})
    case False{} Fail{(_, cause)}:
      IO.pure(Playback.Report, Playback.Fault{cause})
    case False{} Done{reader}:
      do IO<Playback.Report>:
        device : Result<&1, &1, U32 & String, Audio> <- Audio.open(Sink.rate())
        open_sink(device, reader, initial, port)

def play(input: Input, initial: Playback.Settings, +port: Playback.Port) -> IO(Playback.Report):
  do IO<Playback.Report>:
    result : Result<&1, &1, U32 & String, Reader> <- open_input(input)
    stop : Bool <- stop_requested(port, 0)
    opened(stop, result, initial, port)
