import Base
import ../src/application/audio_engine.bend as AudioEngine
import ../src/application/audio_ports.bend as AudioPorts
import ../src/application/cache_ports.bend as CachePorts
import ../src/application/playback_coordinator.bend as TuiPlayback
import ../src/application/playback_policy.bend as Policy
import ../src/application/queue_ports.bend as QueuePorts
import ../src/queue.bend as Queue
import ../src/playback.bend as Playback
import ../src/ytmusic.bend as Music

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, label)

def settings() -> IO(Unit):
  do IO<Unit>:
    expect(Bool.not(AudioEngine.settings_changed(Playback.Settings{False{}, 70}, Playback.Settings{False{}, 70})), "identical settings must not enqueue an update")
    expect(AudioEngine.settings_changed(Playback.Settings{False{}, 70}, Playback.Settings{False{}, 71}), "volume changes must enqueue an update")
    expect(AudioEngine.settings_changed(Playback.Settings{False{}, 70}, Playback.Settings{True{}, 70}), "pause changes must enqueue an update")
    expect(AudioEngine.settings_changed(Playback.Settings{True{}, 70}, Playback.Settings{True{}, 71}), "volume updates must remain visible while paused")
    return Unit{}

def resolve_prefetch(id: Music.TrackId, cancel: Chan(Unit)) -> IO(AudioPorts.Resolution()):
  IO.die(AudioPorts.Resolution(), 1, "Prefetch resolved a track already in cache.")

def resolve_ok(id: Music.TrackId, cancel: Chan(Unit)) -> IO(AudioPorts.Resolution()):
  IO.pure(AudioPorts.Resolution(), Done{Music.Source{"https://example.invalid/audio", "agent", 0}})

def resolve_fail(id: Music.TrackId, cancel: Chan(Unit)) -> IO(AudioPorts.Resolution()):
  IO.pure(AudioPorts.Resolution(), Fail{"no source"})

def cache_prefetch(command: CachePorts.Command) -> IO(CachePorts.Reply()):
  match command:
    case CachePorts.Find{_}:
      IO.pure(CachePorts.Reply(), Done{CachePorts.Hit{"/virtual/cached.wav"}})
    case _:
      IO.die(CachePorts.Reply(), 1, "Prefetch issued an unexpected cache command.")

def cache_miss_fill(command: CachePorts.Command) -> IO(CachePorts.Reply()):
  match command:
    case CachePorts.Find{_}:
      IO.pure(CachePorts.Reply(), Done{CachePorts.Miss{}})
    case CachePorts.Fill{_, _}:
      IO.pure(CachePorts.Reply(), Done{CachePorts.DidFill{}})
    case _:
      IO.die(CachePorts.Reply(), 1, "Prefetch issued an unexpected cache command.")

def cache_miss_only(command: CachePorts.Command) -> IO(CachePorts.Reply()):
  match command:
    case CachePorts.Find{_}:
      IO.pure(CachePorts.Reply(), Done{CachePorts.Miss{}})
    case _:
      IO.die(CachePorts.Reply(), 1, "Prefetch issued an unexpected cache command.")

def track() -> Music.Track:
  Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "Prefetch test", "Test artist", None{}, None{}, None{}}

def is_track(id: Music.TrackId) -> Bool:
  match id:
    case Music.TrackId{value}:
      String.eq(value, "ABCDEFGHIJK")

def expect_prefetched(found: Poll<&1, &1, Maybe<&1, AudioEngine.PrefetchOutcome>, Unit>, label: String) -> IO(Unit):
  match found:
    case Ready{Some{AudioEngine.Prefetched{id}}}:
      expect(is_track(id), label)
    case _:
      IO.die(Unit, 1, label)

def expect_failed(found: Poll<&1, &1, Maybe<&1, AudioEngine.PrefetchOutcome>, Unit>, label: String) -> IO(Unit):
  match found:
    case Ready{Some{AudioEngine.PrefetchFailed{id, cause}}}:
      expect(is_track(id) && String.eq(cause, "no source"), label)
    case _:
      IO.die(Unit, 1, label)

def prefetch_hit() -> IO(Unit):
  do IO<Unit>:
    +replies : Chan(AudioEngine.PrefetchOutcome) <- Chan.new(AudioEngine.PrefetchOutcome, 1)
    AudioEngine.prefetch_job(~resolve_prefetch, ~cache_prefetch, track(), replies)
    found : Poll<&1, &1, Maybe<&1, AudioEngine.PrefetchOutcome>, Unit> <- Chan.try_recv(AudioEngine.PrefetchOutcome, replies, 0)
    expect_prefetched(found, "Cache hit must verify the prefetch candidate without resolving.")

def prefetch_resolved() -> IO(Unit):
  do IO<Unit>:
    +replies : Chan(AudioEngine.PrefetchOutcome) <- Chan.new(AudioEngine.PrefetchOutcome, 1)
    AudioEngine.prefetch_job(~resolve_ok, ~cache_miss_fill, track(), replies)
    found : Poll<&1, &1, Maybe<&1, AudioEngine.PrefetchOutcome>, Unit> <- Chan.try_recv(AudioEngine.PrefetchOutcome, replies, 0)
    expect_prefetched(found, "Resolved and filled candidate must verify.")

def prefetch_failed() -> IO(Unit):
  do IO<Unit>:
    +replies : Chan(AudioEngine.PrefetchOutcome) <- Chan.new(AudioEngine.PrefetchOutcome, 1)
    AudioEngine.prefetch_job(~resolve_fail, ~cache_miss_only, track(), replies)
    found : Poll<&1, &1, Maybe<&1, AudioEngine.PrefetchOutcome>, Unit> <- Chan.try_recv(AudioEngine.PrefetchOutcome, replies, 0)
    expect_failed(found, "Exhausted retries must report the failed candidate and cause.")

def seek_fake_resolve(id: Music.TrackId, cancel: Chan(Unit)) -> IO(AudioPorts.Resolution()):
  IO.die(AudioPorts.Resolution(), 1, "Injected seek resolved through the queue path.")

def seek_fake_decode(input: AudioPorts.Input, settings: Playback.Settings, port: Playback.Port) -> IO(Playback.Report):
  IO.die(Playback.Report, 1, "Injected seek started a worker instead of a pending replacement.")

def seek_fake_cache(command: CachePorts.Command) -> IO(CachePorts.Reply()):
  IO.die(CachePorts.Reply(), 1, "Injected seek touched the cache.")

def seek_fake_storage(+action: QueuePorts.Action) -> QueuePorts.Reply(action):
  match action:
    case QueuePorts.Write{_}:
      IO.die(Result<&2, &2, String, U32>, 1, "Injected seek read the queue storage.")
    case QueuePorts.Read{_}:
      IO.die(Result<&2, &2, String, Music.Track>, 1, "Injected seek read the queue storage.")
    case QueuePorts.Drop{_}:
      IO.die(Unit, 1, "Injected seek read the queue storage.")

def track_id_is(+track: Music.Track, +id: String) -> Bool:
  match track:
    case Music.Track{Music.TrackId{value}, _, _, _, _, _}:
      String.eq(value, id)

def pending_is(sound: TuiPlayback.Sound, +id: String, +min_start: U32) -> Bool:
  match sound:
    case TuiPlayback.Sound{_, _, _, _, Some{TuiPlayback.PlayRequest{track, _, start, _, _, True{}}}, _, _}:
      track_id_is(track, id) && U32.is_ge(start, min_start)
    case _:
      False{}

def injected_seek() -> IO(Unit):
  do IO<Unit>:
    +injected : Music.Track = Music.Track{Music.TrackId{"INJECTED001"}, "Injected Song", "Injected Artist", None{}, None{}, Some{205}}
    +queue : Queue.Queue = Queue.create(1, 1n, 0n)
    +epoch : Queue.Epoch = Queue.empty_epoch()
    +mode_state : TuiPlayback.ModeState = TuiPlayback.ModeState{epoch, [], [Policy.QueuePlayed{0n, epoch, 0}, Policy.InjectedPlayed{injected, epoch, 0}], [], True{}, None{}, None{}, None{}, False{}, "", False{}, [], 1}
    +cancel : Chan(Unit) <- Chan.new(Unit, 1)
    +settings : Chan(Playback.Settings) <- Chan.new(Playback.Settings, 1)
    +reports : Chan(Playback.Report) <- Chan.new(Playback.Report, 4)
    +counter : Chan(U32) <- Chan.new(U32, 1)
    +prefetch : Chan(AudioEngine.PrefetchOutcome) <- Chan.new(AudioEngine.PrefetchOutcome, 4)
    +worker : AudioEngine.Worker = AudioEngine.Worker{8n, cancel, settings, reports, Playback.Settings{False{}, 75}, counter, prefetch}
    +view : TuiPlayback.TrackView = TuiPlayback.TrackView{Some{injected}, 0, 60000, 60000, Some{205000}, Some{counter}, ""}
    +sound : TuiPlayback.Sound = TuiPlayback.Sound{Playback.State{8n, Playback.Playing{}}, Some{worker}, view, queue, None{}, TuiPlayback.SoundPrefs{Playback.Settings{False{}, 75}, 75, Playback.Off{}, Playback.Smart{}, 0, mode_state}, None{}}
    seeked : TuiPlayback.Sound <- TuiPlayback.sound_seek(~seek_fake_resolve, ~seek_fake_decode, ~seek_fake_cache, ~seek_fake_storage, TuiPlayback.Slider{50n, 100n}, sound)
    expect(pending_is(seeked, "INJECTED001", 100000), "Seek on an injected track replaced it with the playlist track.")

def main() -> IO(Unit):
  do IO<Unit>:
    settings()
    prefetch_hit()
    prefetch_resolved()
    prefetch_failed()
    injected_seek()
    IO.print("AudioEngine contract tests passed.")
