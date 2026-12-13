import Base
import ../audio.bend as Tuning
import ./audio_ports.bend as Ports
import ./cache_ports.bend as CachePorts
import ../errors.bend as Errors
import ../library.bend as Library
import ../tone.bend as Tone
import ../music_player.bend as MusicPlayer
import ../playback.bend as Playback
import ../ytmusic.bend as Music

def play_id(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), id: Music.TrackId, port: Playback.Port) -> IO(Playback.Report):
  MusicPlayer.play_id(~resolve_source, ~decode, ~cache_repository, id, port)

def play_file(~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), path: String, port: Playback.Port) -> IO(Playback.Report):
  do IO<Playback.Report>:
    +report : Playback.Report <- decode(Ports.Local{path, 0}, Playback.Settings{False{}, 100}, port)
    Errors.playback_fault("local audio", report)
    return report

def open_tone(~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), result: Result<&1, &1, U32 & String, Audio>, cancel: Chan(Unit), reports: Chan(Playback.Report)) -> IO(Playback.Report):
  match result:
    case Fail{(_, +cause)}:
      do IO<Playback.Report>:
        Errors.write_error_log("test tone", cause)
        return Playback.Fault{cause}
    case Done{audio}:
      do IO<Playback.Report>:
        Result<&1, &1, Playback.Report, Unit> <- Chan.send(Playback.Report, reports, Playback.Loaded{})
        +report : Playback.Report <- Tone.play(~write_audio, ~close_audio, audio, cancel)
        Errors.playback_fault("test tone", report)
        return report

def play_tone(~open_audio: U32 -> IO(Result<&1, &1, U32 & String, Audio>), ~write_audio: Audio -> List<&2, F32> -> IO(Audio & U32), ~close_audio: Audio -> IO(Unit), cancel: Chan(Unit), reports: Chan(Playback.Report)) -> IO(Playback.Report):
  do IO<Playback.Report>:
    result : Result<&1, &1, U32 & String, Audio> <- open_audio(Tuning.rate())
    open_tone(~write_audio, ~close_audio, result, cancel, reports)

type PrefetchOutcome is Data:
  Prefetched{id: Music.TrackId}
  PrefetchFailed{id: Music.TrackId, cause: String}

type Worker is Data:
  Worker{generation: Nat, cancel: Chan(Unit), settings: Chan(Playback.Settings), reports: Chan(Playback.Report), sent: Playback.Settings, counter: Chan(U32), prefetch_replies: Chan(PrefetchOutcome)}

def changed_settings(left: Playback.Settings, right: Playback.Settings) -> Bool:
  match left right:
    case Playback.Settings{True{}, _} Playback.Settings{False{}, _}:
      True{}
    case Playback.Settings{False{}, _} Playback.Settings{True{}, _}:
      True{}
    case Playback.Settings{_, previous} Playback.Settings{_, current}:
      U32.is_ne(previous, current)

def settings_changed(previous: Playback.Settings, latest: Playback.Settings) -> Bool:
  changed_settings(previous, latest)

def sent_settings(result: Poll<&1, &1, Result<&1, &1, Playback.Settings, Unit>, Playback.Settings>, worker: Worker, latest: Playback.Settings) -> Worker:
  match result worker:
    case Ready{Done{_}} Worker{generation, cancel, settings, reports, _, counter, prefetch_replies}:
      Worker{generation, cancel, settings, reports, latest, counter, prefetch_replies}
    case _ _:
      worker

def flush_settings(changed: Bool, +worker: Worker, +latest: Playback.Settings) -> IO(Worker):
  match changed worker:
    case True{} Worker{_, _, bus, _, _, _, _}:
      do IO<Worker>:
        result : Poll<&1, &1, Result<&1, &1, Playback.Settings, Unit>, Playback.Settings> <- Chan.try_send(Playback.Settings, bus, latest, 0)
        return sent_settings(result, worker, latest)
    case _ _:
      IO.pure(Worker, worker)

def sync_settings(+latest: Playback.Settings, +worker: Worker) -> IO(Worker):
  match worker:
    case Worker{_, _, _, _, +sent, _, _}:
      flush_settings(changed_settings(sent, latest), worker, latest)

def cancel(worker: Worker) -> IO(Unit):
  match worker:
    case Worker{_, signal, _, _, _, _, _}:
      Chan.close(Unit, signal)

def release(worker: Worker) -> IO(Unit):
  match worker:
    case Worker{_, cancel, settings, reports, _, _, prefetch_replies}:
      do IO<Unit>:
        Chan.close(Unit, cancel)
        Chan.close(Playback.Settings, settings)
        Chan.close(Playback.Report, reports)
        Chan.close(PrefetchOutcome, prefetch_replies)

def generation(worker: Worker) -> Nat:
  match worker:
    case Worker{generation, _, _, _, _, _, _}:
      generation

def counter(worker: Worker) -> Chan(U32):
  match worker:
    case Worker{_, _, _, _, _, carry, _}:
      carry

def poll(worker: Worker) -> IO(Poll<&1, &1, Maybe<&1, Playback.Report>, Unit>):
  match worker:
    case Worker{_, _, _, reports, _, _, _}:
      Chan.try_recv(Playback.Report, reports, 0)

def poll_prefetch(worker: Worker) -> IO(Poll<&1, &1, Maybe<&1, PrefetchOutcome>, Unit>):
  match worker:
    case Worker{_, _, _, _, _, _, prefetch_replies}:
      Chan.try_recv(PrefetchOutcome, prefetch_replies, 0)

def run(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), track: Music.Track, start: U32, settings: Playback.Settings, carry: Chan(U32), cancel: Chan(Unit), updates: Chan(Playback.Settings), +reports: Chan(Playback.Report)) -> IO(Unit):
  do IO<Unit>:
    result : Playback.Report <- MusicPlayer.play(~resolve_source, ~decode, ~cache_repository, track, start, settings, carry, Playback.Port{cancel, Some{updates}, reports})
    Result<&1, &1, Playback.Report, Unit> <- Chan.send(Playback.Report, reports, result)
    return Unit{}

def prefetch_resolved(~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), +track: Music.Track, result: Ports.Resolution()) -> IO(Maybe<&2, String>):
  match result:
    case Done{source}:
      do IO<Maybe<&2, String>>:
        CachePorts.Reply() <- cache_repository(CachePorts.Fill{track, source})
        return None{}
    case Fail{cause}:
      IO.pure(Maybe<&2, String>, Some{cause})

def prefetch_found_step(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), +track: Music.Track, found: CachePorts.Reply()) -> IO(Maybe<&2, String>):
  match found:
    case Done{CachePorts.Hit{_}}:
      IO.pure(Maybe<&2, String>, None{})
    case _:
      do IO<Maybe<&2, String>>:
        cancel : Chan(Unit) <- Chan.new(Unit, 1)
        result : Ports.Resolution() <- resolve_source(Library.track_id(track), cancel)
        prefetch_resolved(~cache_repository, track, result)

def prefetch_try(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), +track: Music.Track) -> IO(Maybe<&2, String>):
  do IO<Maybe<&2, String>>:
    found : CachePorts.Reply() <- cache_repository(CachePorts.Find{Library.track_id(track)})
    prefetch_found_step(~resolve_source, ~cache_repository, track, found)

def prefetch_outcome_of(+track: Music.Track, tried: Maybe<&2, String>) -> PrefetchOutcome:
  match tried:
    case None{}:
      Prefetched{Library.track_id(track)}
    case Some{cause}:
      PrefetchFailed{Library.track_id(track), cause}

def prefetch_verify(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), +track: Music.Track) -> IO(PrefetchOutcome):
  do IO<PrefetchOutcome>:
    tried : Maybe<&2, String> <- prefetch_try(~resolve_source, ~cache_repository, track)
    IO.pure(PrefetchOutcome, prefetch_outcome_of(track, tried))

def prefetch_job(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), +track: Music.Track, +replies: Chan(PrefetchOutcome)) -> IO(Unit):
  do IO<Unit>:
    outcome : PrefetchOutcome <- prefetch_verify(~resolve_source, ~cache_repository, track)
    Result<&1, &1, PrefetchOutcome, Unit> <- Chan.send(PrefetchOutcome, replies, outcome)
    return Unit{}

def prefetch(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), +worker: Worker, +track: Music.Track) -> IO(Worker):
  match worker:
    case Worker{_, _, _, _, _, _, +replies}:
      do IO<Worker>:
        IO.spawn(Unit, prefetch_job(~resolve_source, ~cache_repository, track, replies))
        return worker

def start(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), generation: Nat, track: Music.Track, start: U32, +initial: Playback.Settings, previous: Maybe<&2, Chan(U32)>) -> IO(Worker):
  do IO<Worker>:
    +carry : Chan(U32) <- MusicPlayer.keep_counter(previous)
    +cancel : Chan(Unit) <- Chan.new(Unit, 1)
    +settings : Chan(Playback.Settings) <- Chan.new(Playback.Settings, 1)
    +reports : Chan(Playback.Report) <- Chan.new(Playback.Report, 4)
    +prefetch_replies : Chan(PrefetchOutcome) <- Chan.new(PrefetchOutcome, 4)
    IO.spawn(Unit, run(~resolve_source, ~decode, ~cache_repository, track, start, initial, carry, cancel, settings, reports))
    return Worker{generation, cancel, settings, reports, initial, carry, prefetch_replies}
