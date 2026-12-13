import Base
import ./audio.bend as Sink
import ./controls.bend as Controls
import ./application/audio_ports.bend as Ports
import ./playback.bend as Playback

type Reader is Type:
  Reader{low: U32, high: U32}

type Block is Data:
  Block{frames: U32, samples: List<&2, F32>}

type OpenSignal is Data:
  OpenSignal{low: U32, high: U32}

type OpenResult is Type:
  Opened{reader: Reader}
  OpenFailed{cause: String}
  OpenCancelled{}

def NativeOpen() -> Type:
  Result<&1, &1, U32 & String, Reader>

def open_av(source: String, agent: String, start: U32, rate: U32, low: U32, high: U32) -> IO(NativeOpen()):
  import "./ffmpeg_decode.c"

def new_open_signal() -> IO(OpenSignal):
  import "./ffmpeg_decode.c"

def cancel_open(low: U32, high: U32) -> IO(Unit):
  import "./ffmpeg_decode.c"

def free_open_signal(low: U32, high: U32) -> IO(Unit):
  import "./ffmpeg_decode.c"

def read_pcm(reader: Reader, max_frames: U32) -> IO(Reader & Result<&1, &1, U32 & String, Maybe<&2, Block>>):
  import "./ffmpeg_decode.c"

def close_input(reader: Reader) -> IO(Unit):
  import "./ffmpeg_decode.c"

type CacheAction is Data:
  FindCached{id: String}
  SavePlayed{id: String, metadata: String}
  ScanCache{expiration: U32}
  CacheProgress{id: String}
  DecodeCached{id: String, source: String, agent: String, cover_url: String, metadata: String}

type CacheValue is Data:
  CacheText{value: String}
  CacheFrames{frames: U32}
  CacheBusy{}
  CacheCancelled{}

def cache_disk(directory: String, rate: U32, action: CacheAction) -> IO(Result<&1, &1, U32 & String, CacheValue>):
  import "./ffmpeg_decode.c"

def stop_fills() -> IO(Unit):
  import "./ffmpeg_decode.c"

def finish_open(stopped: Bool, result: NativeOpen()) -> IO(OpenResult):
  match stopped result:
    case True{} Done{reader}:
      do IO<OpenResult>:
        close_input(reader)
        return OpenCancelled{}
    case True{} Fail{_}:
      IO.pure(OpenResult, OpenCancelled{})
    case False{} Fail{(_, cause)}:
      IO.pure(OpenResult, OpenFailed{cause})
    case False{} Done{reader}:
      IO.pure(OpenResult, Opened{reader})

def check_open(result: NativeOpen(), cancel: Chan(Unit)) -> IO(OpenResult):
  do IO<OpenResult>:
    stop : Poll<&1, &1, Maybe<&1, Unit>, Unit> <- Chan.try_recv(Unit, cancel, 0)
    finish_open(Playback.cancelled(stop), result)

def interrupt_open(stopped: Bool, pending: Chan(NativeOpen()), signal: OpenSignal) -> IO(OpenResult):
  match signal:
    case OpenSignal{low, high}:
      do IO<OpenResult>:
        cancel_open(low, high)
        joined : NativeOpen() <- IO.join(NativeOpen(), pending)
        finish_open(stopped, joined)

def wait_open(fuel: Nat, +stopped: Bool, result: Poll<&1, &1, Maybe<&1, NativeOpen()>, Unit>, +pending: Chan(NativeOpen()), +cancel: Chan(Unit), +signal: OpenSignal) -> IO(OpenResult):
  match fuel stopped result:
    case _ _ Ready{Some{value}}:
      do IO<OpenResult>:
        Chan.close(NativeOpen(), pending)
        finish_open(stopped, value)
    case _ _ Ready{None{}}:
      IO.pure(OpenResult, OpenFailed{"Decoder startup ended without a result."})
    case _ True{} Wait{_}:
      interrupt_open(True{}, pending, signal)
    case 0n False{} Wait{_}:
      interrupt_open(False{}, pending, signal)
    case 1n+left False{} Wait{_}:
      do IO<OpenResult>:
        next : Poll<&1, &1, Maybe<&1, NativeOpen()>, Unit> <- Chan.try_recv(NativeOpen(), pending, 25)
        stop : Poll<&1, &1, Maybe<&1, Unit>, Unit> <- Chan.try_recv(Unit, cancel, 0)
        wait_open(left, Playback.cancelled(stop), next, pending, cancel, signal)

def open_remote(url: String, agent: String, start: U32, cancel: Chan(Unit), +signal: OpenSignal) -> IO(OpenResult):
  match signal:
    case OpenSignal{+low, +high}:
      do IO<OpenResult>:
        pending : Chan(NativeOpen()) <- IO.fork(NativeOpen(), open_av(url, agent, start, Sink.rate(), low, high))
        result : OpenResult <- wait_open(640n, False{}, Wait{Unit{}}, pending, cancel, signal)
        free_open_signal(low, high)
        return result

def start_open(stopped: Bool, input: Ports.Input, cancel: Chan(Unit)) -> IO(OpenResult):
  match stopped input:
    case True{} _:
      IO.pure(OpenResult, OpenCancelled{})
    case False{} Ports.Local{path, start}:
      do IO<OpenResult>:
        result : NativeOpen() <- open_av(path, "", start, Sink.rate(), 0, 0)
        check_open(result, cancel)
    case False{} Ports.Remote{url, agent, start}:
      do IO<OpenResult>:
        signal : OpenSignal <- new_open_signal()
        open_remote(url, agent, start, cancel, signal)

def open_input(input: Ports.Input, +cancel: Chan(Unit)) -> IO(OpenResult):
  do IO<OpenResult>:
    stop : Poll<&1, &1, Maybe<&1, Unit>, Unit> <- Chan.try_recv(Unit, cancel, 0)
    start_open(Playback.cancelled(stop), input, cancel)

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

def finish(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), reader: Reader, audio: Audio, report: Playback.Report) -> IO(Pump):
  do IO<Pump>:
    close_input(reader)
    close_audio(audio)
    return Finishing{report}

def report_progress(due: Bool, +now: Nat, report_at: Nat, frames: U32, buffered: U32, port: Playback.Port) -> IO(Nat):
  match due:
    case True{}:
      do IO<Nat>:
        Ports.publish(port, Playback.Progress{frames, buffered})
        return Nat.add(now, 250n)
    case False{}:
      IO.pure(Nat, report_at)

def heard(+submitted: U32, queued: U32) -> U32:
  U32.sub(submitted, U32.min(submitted, queued))

def finish_measured(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), depth: Depth, +submitted: U32, report: Playback.Report, port: Playback.Port) -> IO(Pump):
  match depth:
    case Depth{audio, queued}:
      do IO<Pump>:
        Ports.publish(port, Playback.Progress{heard(submitted, queued), submitted})
        close_audio(audio)
        return Finishing{report}

def finish_segment(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), reader: Reader, audio: Audio, feed: Feed, report: Playback.Report, port: Playback.Port) -> IO(Pump):
  match feed:
    case Feed{_, _, submitted, _}:
      do IO<Pump>:
        depth : Audio & U32 <- write_audio(audio, [])
        close_input(reader)
        finish_measured(~open_audio, ~write_audio, ~close_audio, depth_of(depth), submitted, report, port)

def drain(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), fuel: Nat, stopped: Bool, depth: Depth, +submitted: U32, +port: Playback.Port) -> IO(Pump):
  match fuel stopped depth:
    case _ True{} current:
      finish_measured(~open_audio, ~write_audio, ~close_audio, current, submitted, Playback.Cancelled{}, port)
    case _ False{} Depth{audio, 0}:
      do IO<Pump>:
        cancel : Bool <- Ports.stop_requested(port, 50)
        finish_measured(~open_audio, ~write_audio, ~close_audio, Depth{audio, 0}, submitted, Bool.pick(Playback.Report, cancel, Playback.Cancelled{}, Playback.Ended{}), port)
    case 0n False{} current:
      finish_measured(~open_audio, ~write_audio, ~close_audio, current, submitted, Playback.Fault{"Audio ring did not empty."}, port)
    case 1n+next False{} Depth{audio, _}:
      do IO<Pump>:
        cancel : Bool <- Ports.stop_requested(port, Sink.poll_ms())
        pair : Audio & U32 <- write_audio(audio, [])
        drain(~open_audio, ~write_audio, ~close_audio, next, cancel, depth_of(pair), submitted, port)

def eof(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), report: Playback.Report, reader: Reader, audio: Audio, submitted: U32, port: Playback.Port) -> IO(Pump):
  match report:
    case Playback.Ended{}:
      do IO<Pump>:
        close_input(reader)
        depth : Audio & U32 <- write_audio(audio, [])
        drain(~open_audio, ~write_audio, ~close_audio, 600n, False{}, depth_of(depth), submitted, port)
    case other:
      finish(~open_audio, ~write_audio, ~close_audio, reader, audio, other)

def announce(submitted: U32, port: Playback.Port) -> IO(Unit):
  match submitted:
    case 0:
      Ports.publish(port, Playback.Loaded{})
    case _:
      IO.pure(Unit, Unit{})

def after_write(pair: Audio & U32, reader: Reader, feed: Feed) -> Pump:
  (audio, _) = pair
  Reading{reader, audio, feed}

def received(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), stop: Bool, reader: Reader, result: Result<&1, &1, U32 & String, Maybe<&2, Block>>, audio: Audio, feed: Feed, +port: Playback.Port) -> IO(Pump):
  match stop result feed:
    case True{} _ current:
      finish_segment(~open_audio, ~write_audio, ~close_audio, reader, audio, current, Playback.Cancelled{}, port)
    case False{} Fail{(_, cause)} current:
      finish_segment(~open_audio, ~write_audio, ~close_audio, reader, audio, current, Playback.Fault{cause}, port)
    case False{} Done{None{}} Feed{_, _, +submitted, _}:
      eof(~open_audio, ~write_audio, ~close_audio, Playback.end_report(Bool.not(U32.is_zero(submitted))), reader, audio, submitted, port)
    case False{} Done{Some{Block{frames, samples}}} Feed{_, Playback.Settings{paused, +volume}, +submitted, report_at}:
      do IO<Pump>:
        now : Nat <- IO.now()
        pair : Audio & U32 <- write_audio(audio, Controls.apply_volume(volume, samples))
        announce(submitted, port)
        return after_write(pair, reader, Feed{Nat.add(now, 6500n), Playback.Settings{paused, volume}, U32.add(submitted, frames), report_at})

def handle_reply(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), stop: Bool, reply: Reader & Result<&1, &1, U32 & String, Maybe<&2, Block>>, audio: Audio, feed: Feed, port: Playback.Port) -> IO(Pump):
  (reader, result) = reply
  received(~open_audio, ~write_audio, ~close_audio, stop, reader, result, audio, feed, port)

def fill(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), frames: U32, expired: Bool, reader: Reader, audio: Audio, feed: Feed, +port: Playback.Port) -> IO(Pump):
  match frames expired:
    case 0 True{}:
      finish(~open_audio, ~write_audio, ~close_audio, reader, audio, Playback.Fault{"Audio ring stopped making room."})
    case 0 False{}:
      IO.pure(Pump, Reading{reader, audio, feed})
    case n _:
      do IO<Pump>:
        reply : Reader & Result<&1, &1, U32 & String, Maybe<&2, Block>> <- read_pcm(reader, U32.min(n, 4096))
        stop : Bool <- Ports.stop_requested(port, 0)
        handle_reply(~open_audio, ~write_audio, ~close_audio, stop, reply, audio, feed, port)

def refill(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), paused: Bool, reader: Reader, audio: Audio, queued: U32, +now: Nat, feed: Feed, port: Playback.Port) -> IO(Pump):
  match paused feed:
    case True{} Feed{_, current, submitted, report_at}:
      IO.pure(Pump, Reading{reader, audio, Feed{Nat.add(now, 6500n), current, submitted, report_at}})
    case False{} Feed{+deadline, current, submitted, report_at}:
      fill(~open_audio, ~write_audio, ~close_audio, Sink.refill_frames(Sink.high_water(), queued), Nat.is_ge(now, deadline), reader, audio, Feed{deadline, current, submitted, report_at}, port)

def service_depth(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), depth: Depth, reader: Reader, feed: Feed, +current: Playback.Settings, +port: Playback.Port) -> IO(Pump):
  match depth feed current:
    case Depth{audio, +queued} Feed{deadline, _, +submitted, +report_at} Playback.Settings{paused, _}:
      do IO<Pump>:
        +now : Nat <- IO.now()
        +estimated : U32 = heard(submitted, queued)
        next_report : Nat <- report_progress(Nat.is_le(report_at, now), now, report_at, estimated, submitted, port)
        refill(~open_audio, ~write_audio, ~close_audio, paused, reader, audio, queued, now, Feed{deadline, current, submitted, next_report}, port)

def pump_step(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), stop: Bool, reader: Reader, audio: Audio, +feed: Feed, +port: Playback.Port) -> IO(Pump):
  match stop feed:
    case True{} current:
      finish_segment(~open_audio, ~write_audio, ~close_audio, reader, audio, current, Playback.Cancelled{}, port)
    case False{} Feed{_, current, _, _}:
      do IO<Pump>:
        next : Playback.Settings <- settings(port, current)
        depth : Audio & U32 <- write_audio(audio, [])
        service_depth(~open_audio, ~write_audio, ~close_audio, depth_of(depth), reader, feed, next, port)

def pump(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), fuel: Nat, state: Pump, +port: Playback.Port) -> IO(Playback.Report):
  match fuel state:
    case _ Finishing{report}:
      IO.pure(Playback.Report, report)
    case 0n Reading{reader, audio, _}:
      do IO<Playback.Report>:
        close_input(reader)
        close_audio(audio)
        return Playback.Fault{"Playback limit reached."}
    case 1n+next Reading{reader, audio, feed}:
      do IO<Playback.Report>:
        stop : Bool <- Ports.stop_requested(port, Sink.poll_ms())
        updated : Pump <- pump_step(~open_audio, ~write_audio, ~close_audio, stop, reader, audio, feed, port)
        pump(~open_audio, ~write_audio, ~close_audio, next, updated, port)

def open_sink(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), result: Result<&1, &1, U32 & String, Audio>, reader: Reader, initial: Playback.Settings, +port: Playback.Port) -> IO(Playback.Report):
  match result:
    case Fail{(_, cause)}:
      do IO<Playback.Report>:
        close_input(reader)
        return Playback.Fault{cause}
    case Done{audio}:
      do IO<Playback.Report>:
        Ports.publish(port, Playback.Opened{})
        +now : Nat <- IO.now()
        pump(~open_audio, ~write_audio, ~close_audio, 10000000n, Reading{reader, audio, Feed{Nat.add(now, 6500n), initial, 0, now}}, port)

def opened(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), result: OpenResult, initial: Playback.Settings, port: Playback.Port) -> IO(Playback.Report):
  match result:
    case OpenCancelled{}:
      IO.pure(Playback.Report, Playback.Cancelled{})
    case OpenFailed{cause}:
      IO.pure(Playback.Report, Playback.Fault{cause})
    case Opened{reader}:
      do IO<Playback.Report>:
        device : Result<&1, &1, U32 & String, Audio> <- open_audio(Sink.rate())
        open_sink(~open_audio, ~write_audio, ~close_audio, device, reader, initial, port)

def play(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), input: Ports.Input, initial: Playback.Settings, +port: Playback.Port) -> IO(Playback.Report):
  match port:
    case Playback.Port{cancel, _, _}:
      do IO<Playback.Report>:
        result : OpenResult <- open_input(input, cancel)
        opened(~open_audio, ~write_audio, ~close_audio, result, initial, port)
