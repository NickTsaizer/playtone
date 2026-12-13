import Base
import ../application/audio_engine.bend as AudioEngine
import ../application/cache_ports.bend as CachePorts
import ../application/playback_coordinator.bend as PlaybackCoordinator
import ../application/queue_ports.bend as QueuePorts
import ../application/radio_coordinator.bend as RadioCoordinator
import ../errors.bend as Errors
import ../infrastructure/audio_backend.bend as Backend
import ../infrastructure/catalog_provider.bend as CatalogProvider
import ../infrastructure/playback_cache_repository.bend as CacheRepository
import ../infrastructure/queue_repository.bend as QueueRepository
import ../playback.bend as Playback
import ../queue.bend as Queue
import ../ytmusic.bend as Music

def play_saved(result: Result<&2, &2, String, U32>, track: Music.Track, count: Nat, index: Nat, radio: Maybe<&2, RadioCoordinator.State>, sound: PlaybackCoordinator.Sound) -> IO(PlaybackCoordinator.Sound):
  match result:
    case Done{batch}:
      do IO<PlaybackCoordinator.Sound>:
        handle : Maybe<&2, RadioCoordinator.Handle> <- RadioCoordinator.store_state(radio)
        PlaybackCoordinator.sound_request(~Backend.resolve_source, ~Backend.decode, ~CacheRepository.execute, ~QueueRepository.run,
          PlaybackCoordinator.PlayRequest{track, Queue.create(batch, count, index), 0, False{}, None{}, False{}}, PlaybackCoordinator.sound_with_radio(sound, handle))
    case Fail{+cause}:
      do IO<PlaybackCoordinator.Sound>:
        Errors.write_error_log("playback queue", cause)
        return PlaybackCoordinator.queue_warning(sound, "Could not save tracks: " ++ cause)

def play_selection(projection: List<&2, Music.Track> & Nat, track: Music.Track, radio: Maybe<&2, RadioCoordinator.State>, sound: PlaybackCoordinator.Sound) -> IO(PlaybackCoordinator.Sound):
  match projection:
    case (+tracks, index):
      do IO<PlaybackCoordinator.Sound>:
        saved : Result<&2, &2, String, U32> <- QueueRepository.run(QueuePorts.Write{tracks})
        play_saved(saved, track, List.length(&2, Music.Track, tracks), index, radio, sound)

def sound_shuffle(+sound: PlaybackCoordinator.Sound) -> IO(PlaybackCoordinator.Sound):
  PlaybackCoordinator.sound_shuffle(sound)

def start_smart(tracks: List<&2, Music.Track>, index: Nat, sound: PlaybackCoordinator.Sound) -> IO(PlaybackCoordinator.Sound):
  PlaybackCoordinator.sound_start_smart(~Backend.resolve_source, ~Backend.decode, ~CacheRepository.execute, ~QueueRepository.run, tracks, index, sound)

def start_group_stream(tracks: List<&2, Music.Track>, title: String, sound: PlaybackCoordinator.Sound) -> IO(PlaybackCoordinator.Sound):
  PlaybackCoordinator.sound_start_stream(~QueueRepository.run, tracks, title, sound)

def sound_toggle(+sound: PlaybackCoordinator.Sound) -> IO(PlaybackCoordinator.Sound):
  PlaybackCoordinator.sound_toggle(~Backend.resolve_source, ~Backend.decode, ~CacheRepository.execute, ~QueueRepository.run, sound)

def sound_step(+forward: Bool, +sound: PlaybackCoordinator.Sound) -> IO(PlaybackCoordinator.Sound):
  PlaybackCoordinator.sound_step(~Backend.resolve_source, ~Backend.decode, ~CacheRepository.execute, ~QueueRepository.run, forward, sound)

def sound_seek(target: PlaybackCoordinator.SeekTo, +sound: PlaybackCoordinator.Sound) -> IO(PlaybackCoordinator.Sound):
  PlaybackCoordinator.sound_seek(~Backend.resolve_source, ~Backend.decode, ~CacheRepository.execute, ~QueueRepository.run, target, sound)

def sound_stop(sound: PlaybackCoordinator.Sound) -> IO(PlaybackCoordinator.Sound):
  PlaybackCoordinator.sound_stop(~QueueRepository.run, sound)

def release_sound(sound: PlaybackCoordinator.Sound) -> IO(Unit):
  PlaybackCoordinator.release_sound(~QueueRepository.run, sound)

def sound_poll(+sound: PlaybackCoordinator.Sound) -> IO(PlaybackCoordinator.Sound):
  PlaybackCoordinator.sound_poll(~Backend.resolve_source, ~Backend.decode, ~CacheRepository.execute, ~QueueRepository.run, ~CatalogProvider.fetch, sound)

def play_id(id: Music.TrackId, port: Playback.Port) -> IO(Playback.Report):
  AudioEngine.play_id(~Backend.resolve_source, ~Backend.decode, ~CacheRepository.execute, id, port)

def play_file(path: String, port: Playback.Port) -> IO(Playback.Report):
  AudioEngine.play_file(~Backend.decode, path, port)

def play_tone(cancel: Chan(Unit), reports: Chan(Playback.Report)) -> IO(Playback.Report):
  AudioEngine.play_tone(~Backend.open_audio, ~Backend.write_audio, ~Backend.close_audio, cancel, reports)

def cache_warning(area: String, +cause: String) -> IO(Unit):
  do IO<Unit>:
    Errors.write_error_log(area, cause)
    IO.print_err("Played cache: " ++ cause)

def cache_lifecycle(command: CachePorts.Command, result: CachePorts.Reply(), area: String) -> IO(Unit):
  match command result:
    case CachePorts.Prepare{} Done{CachePorts.Prepared{}}:
      IO.pure(Unit, Unit{})
    case CachePorts.Shutdown{} Done{CachePorts.Closed{}}:
      IO.pure(Unit, Unit{})
    case _ Fail{failure}:
      cache_warning(area, CachePorts.message(failure))
    case _ _:
      cache_warning(area, "Playback cache repository returned an unexpected lifecycle result.")

def prepare_cache() -> IO(Unit):
  do IO<Unit>:
    result : CachePorts.Reply() <- CacheRepository.execute(CachePorts.Prepare{})
    cache_lifecycle(CachePorts.Prepare{}, result, "played cache startup")

def shutdown_cache() -> IO(Unit):
  do IO<Unit>:
    result : CachePorts.Reply() <- CacheRepository.execute(CachePorts.Shutdown{})
    cache_lifecycle(CachePorts.Shutdown{}, result, "played cache shutdown")

def history_failure(+cause: String) -> IO(Result<&2, &2, String, List<&2, Music.Track>>):
  do IO<Result<&2, &2, String, List<&2, Music.Track>>>:
    Errors.write_error_log("history", cause)
    return Fail{cause}

def history_result(result: CachePorts.Reply()) -> IO(Result<&2, &2, String, List<&2, Music.Track>>):
  match result:
    case Done{CachePorts.Played{tracks}}:
      IO.pure(Result<&2, &2, String, List<&2, Music.Track>>, Done{tracks})
    case Fail{failure}:
      history_failure(CachePorts.message(failure))
    case Done{_}:
      history_failure("Playback cache repository returned an unexpected history result.")

def recent() -> IO(Result<&2, &2, String, List<&2, Music.Track>>):
  do IO<Result<&2, &2, String, List<&2, Music.Track>>>:
    result : CachePorts.Reply() <- CacheRepository.execute(CachePorts.Recent{})
    history_result(result)
