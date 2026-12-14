import Base
import ./audio.bend as Sink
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

type PumpDev is Data:
  PumpDev{low: U32, high: U32}

type PumpDone is Data:
  PumpEnded{}
  PumpFault{cause: String}
  PumpCancelled{}

def open_pump(rate: U32) -> IO(Result<&1, &1, U32 & String, PumpDev>):
  import "./ffmpeg_decode.c"

def start_pump(reader: Reader, dev: PumpDev, paused: Bool, volume: U32) -> IO(Reader):
  import "./ffmpeg_decode.c"

def pump_cause(dev: PumpDev) -> IO(String):
  import "./ffmpeg_decode.c"

def pump_control(dev: PumpDev, paused: Bool, volume: U32) -> IO(Unit):
  import "./ffmpeg_decode.c"

def pump_stop(dev: PumpDev) -> IO(Unit):
  import "./ffmpeg_decode.c"

def pump_abort(dev: PumpDev, cause: String) -> IO(Unit):
  import "./ffmpeg_decode.c"

def pump_progress(dev: PumpDev) -> IO(U32 & U32):
  import "./ffmpeg_decode.c"

def close_pump(dev: PumpDev) -> IO(Unit):
  import "./ffmpeg_decode.c"

def settings_paused(next: Playback.Settings) -> Bool:
  match next:
    case Playback.Settings{paused, _}:
      paused

def watch_controls(dev: PumpDev, next: Playback.Settings) -> IO(Unit):
  match next:
    case Playback.Settings{paused, volume}:
      pump_control(dev, paused, volume)

def watch_stop(dev: PumpDev, active: Bool, stopped: Bool) -> IO(Unit):
  match active stopped:
    case True{} False{}:
      pump_stop(dev)
    case _ _:
      IO.pure(Unit, Unit{})

def watch_abort(dev: PumpDev, expired: Bool, aborted: Bool) -> IO(Unit):
  match expired aborted:
    case True{} False{}:
      pump_abort(dev, "Audio ring stopped making room.")
    case _ _:
      IO.pure(Unit, Unit{})

def watch_announce(port: Playback.Port, announce: Bool) -> IO(Unit):
  match announce:
    case True{}:
      Ports.publish(port, Playback.Loaded{})
    case False{}:
      IO.pure(Unit, Unit{})

type Watch is Data:
  Watch{current: Playback.Settings, report_at: Nat, deadline_at: Nat, last_submitted: U32, announced: Bool, stopped: Bool, aborted: Bool, finished: Bool}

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

def watch_values(+dev: PumpDev, +port: Playback.Port, progress: U32 & U32, current: Playback.Settings, +report_at: Nat, +deadline_at: Nat, last_submitted: U32, +announced: Bool, +stopped: Bool, +aborted: Bool) -> IO(Watch):
  match progress:
    case (+submitted, +packed):
      do IO<Watch>:
        +queued : U32 = (packed % 1073741824 : U32)
        +finished : U32 = (packed / 1073741824 : U32)
        +now : Nat <- IO.now()
        +next : Playback.Settings <- settings(port, current)
        +stop : Bool <- Ports.stop_requested(port, 50)
        +paused : Bool = settings_paused(next)
        +fresh : Bool = U32.is_ne(submitted, last_submitted)
        +deadline_next : Nat = Bool.pick(Nat, paused || fresh, Nat.add(now, 6500n), deadline_at)
        +expired : Bool = Bool.not(paused) && Bool.not(fresh) && Nat.is_ge(now, deadline_at)
        +announced_next : Bool = announced || U32.is_ne(submitted, 0)
        watch_controls(dev, next)
        watch_stop(dev, stop, stopped)
        watch_abort(dev, expired, aborted)
        watch_announce(port, Bool.not(announced) && U32.is_ne(submitted, 0))
        next_report : Nat <- report_progress(Nat.is_le(report_at, now) || U32.is_ne(finished, 0), now, report_at, heard(submitted, queued), submitted, port)
        return Watch{next, next_report, deadline_next, submitted, announced_next, stopped || stop, aborted || expired, U32.is_ne(finished, 0)}

def watch_progress(dev: PumpDev, port: Playback.Port, watch: Watch, progress: U32 & U32) -> IO(Watch):
  match watch:
    case Watch{+current, +report_at, +deadline_at, +last_submitted, +announced, +stopped, +aborted, _}:
      watch_values(dev, port, progress, current, report_at, deadline_at, last_submitted, announced, stopped, aborted)

def watch_step(dev: PumpDev, port: Playback.Port, watch: Watch, progress: U32 & U32) -> IO(Watch):
  match watch:
    case Watch{+current, +report_at, +deadline_at, +last_submitted, +announced, +stopped, +aborted, _}:
      watch_progress(dev, port, Watch{current, report_at, deadline_at, last_submitted, announced, stopped, aborted, False{}}, progress)

def pump_loop(fuel: Nat, +dev: PumpDev, +port: Playback.Port, watch: Watch) -> IO(Watch):
  match fuel watch:
    case _ Watch{current, report_at, deadline_at, last_submitted, announced, stopped, aborted, True{}}:
      IO.pure(Watch, Watch{current, report_at, deadline_at, last_submitted, announced, stopped, aborted, True{}})
    case 0n Watch{current, report_at, deadline_at, last_submitted, announced, stopped, aborted, False{}}:
      IO.pure(Watch, Watch{current, report_at, deadline_at, last_submitted, announced, stopped, aborted, False{}})
    case 1n+left Watch{current, report_at, deadline_at, last_submitted, announced, stopped, aborted, False{}}:
      do IO<Watch>:
        progress : U32 & U32 <- pump_progress(dev)
        next : Watch <- watch_step(dev, port, Watch{current, report_at, deadline_at, last_submitted, announced, stopped, aborted, False{}}, progress)
        pump_loop(left, dev, port, next)

def pump_report(result: PumpDone, submitted: U32) -> Playback.Report:
  match result:
    case PumpEnded{}:
      Playback.end_report(U32.is_ne(submitted, 0))
    case PumpFault{cause}:
      Playback.Fault{cause}
    case PumpCancelled{}:
      Playback.Cancelled{}

def pump_result(finished: U32, cause: String) -> PumpDone:
  match finished:
    case 1:
      PumpEnded{}
    case 2:
      PumpCancelled{}
    case _:
      PumpFault{cause}

def pump_finish(progress: U32 & U32, cause: String) -> Playback.Report:
  match progress:
    case (submitted, packed):
      pump_report(pump_result((packed / 1073741824 : U32), cause), submitted)

def run_pump_main(reader: Reader, +dev: PumpDev, +initial: Playback.Settings, +port: Playback.Port) -> IO(Playback.Report):
  match initial:
    case Playback.Settings{paused, volume}:
      do IO<Playback.Report>:
        Ports.publish(port, Playback.Opened{})
        +now : Nat <- IO.now()
        started : Reader <- start_pump(reader, dev, paused, volume)
        looped : Watch <- pump_loop(10000000n, dev, port, Watch{initial, now, Nat.add(now, 6500n), 0, False{}, False{}, False{}, False{}})
        progress : U32 & U32 <- pump_progress(dev)
        cause : String <- pump_cause(dev)
        close_pump(dev)
        close_input(started)
        return pump_finish(progress, cause)

def pump_opened(device: Result<&1, &1, U32 & String, PumpDev>, reader: Reader, initial: Playback.Settings, +port: Playback.Port) -> IO(Playback.Report):
  match device:
    case Fail{(_, cause)}:
      do IO<Playback.Report>:
        close_input(reader)
        return Playback.Fault{cause}
    case Done{+dev}:
      run_pump_main(reader, dev, initial, port)

def opened(result: OpenResult, initial: Playback.Settings, port: Playback.Port) -> IO(Playback.Report):
  match result:
    case OpenCancelled{}:
      IO.pure(Playback.Report, Playback.Cancelled{})
    case OpenFailed{cause}:
      IO.pure(Playback.Report, Playback.Fault{cause})
    case Opened{reader}:
      do IO<Playback.Report>:
        device : Result<&1, &1, U32 & String, PumpDev> <- open_pump(Sink.rate())
        pump_opened(device, reader, initial, port)

def play(input: Ports.Input, initial: Playback.Settings, +port: Playback.Port) -> IO(Playback.Report):
  match port:
    case Playback.Port{cancel, _, _}:
      do IO<Playback.Report>:
        result : OpenResult <- open_input(input, cancel)
        opened(result, initial, port)
