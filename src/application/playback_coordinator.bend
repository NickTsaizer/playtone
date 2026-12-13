import Base
import ../controls.bend as Controls
import ../library.bend as Library
import ../queue.bend as Queue
import ./audio_engine.bend as AudioEngine
import ./audio_ports.bend as Ports
import ./cache_ports.bend as CachePorts
import ./catalog_ports.bend as CatalogPorts
import ./playback_policy.bend as PlaybackPolicy
import ./playback_snapshot.bend as PlaybackSnapshot
import ./queue_ports.bend as QueuePorts
import ../playback.bend as Playback
import ../radio_queue.bend as RadioQueue
import ../recommendations.bend as Recommendations
import ./recommendation_sampler.bend as RecommendationSampler
import ../ytmusic.bend as Music
import ./radio_coordinator.bend as RadioCoordinator

type TrackView is Data:
  TrackView{track: Maybe<&2, Music.Track>, start: U32, estimated_frames: U32, buffered_frames: U32, total: Maybe<&2, U32>, carry: Maybe<&2, Chan(U32)>, warning: String}

type PlayRequest is Data:
  PlayRequest{track: Music.Track, queue: Queue.Queue, start: U32, paused: Bool, carry: Maybe<&2, Chan(U32)>, injected: Bool}

type ModeState is Data:
  ModeState{epoch: Queue.Epoch, order: List<&2, Nat>, played: List<&2, PlaybackPolicy.Played>, pool: List<&2, Music.Track>, last_injected: Bool, pick: Maybe<&2, PlaybackPolicy.PendingPick>, sampler: Maybe<&2, RecommendationSampler.Handle>, buffered_next: Maybe<&2, Music.Track>, streaming: Bool, stream_title: String, pending_need: Bool, heard: List<&2, Music.Track>, played_batch: U32}

type SoundPrefs is Data:
  SoundPrefs{settings: Playback.Settings, restore_volume: U32, repeat: Playback.Repeat, shuffle: Playback.ShuffleMode, seed: U32, mode_state: ModeState}

type Sound is Data:
  Sound{
    state: Playback.State,
    worker: Maybe<&2, AudioEngine.Worker>,
    track: TrackView,
    queue: Queue.Queue,
    pending: Maybe<&2, PlayRequest>,
    preferences: SoundPrefs,
    radio: Maybe<&2, RadioCoordinator.Handle>
  }

def fresh_mode_state(+played_batch: U32) -> ModeState:
  ModeState{Queue.empty_epoch(), [], [], [], False{}, None{}, None{}, None{}, False{}, "", False{}, [], played_batch}

def initial_sound() -> Sound:
  Sound{Playback.State{0n, Playback.Idle{}}, None{}, TrackView{None{}, 0, 0, 0, None{}, None{}, ""}, Queue.Queue{[], 0n}, None{}, SoundPrefs{Playback.Settings{False{}, 70}, 70, Playback.Off{}, Playback.ShuffleOff{}, 2654435761, fresh_mode_state(0)}, None{}}

def sound_with_radio(sound: Sound, +radio: Maybe<&2, RadioCoordinator.Handle>) -> Sound:
  match sound:
    case Sound{state, worker, track, queue, pending, +preferences, _}:
      Sound{state, worker, track, queue, pending, preferences, radio}

def worker_exists(worker: Maybe<&2, AudioEngine.Worker>) -> Bool:
  match worker:
    case Some{_}:
      True{}
    case None{}:
      False{}

def pending_start(pending: Maybe<&2, PlayRequest>) -> Bool:
  match pending:
    case Some{_}:
      True{}
    case None{}:
      False{}

def requested_position(track: Maybe<&2, Music.Track>, pending: Maybe<&2, PlayRequest>, current: U32) -> U32:
  match track pending:
    case Some{item} Some{PlayRequest{next, _, offset, _, _, _}}:
      Bool.pick(U32, Library.same_id(Library.track_id(item), Library.track_id(next)), offset, current)
    case _ _:
      current

def seek_allowed(phase: Playback.Phase, active: Bool, pending: Maybe<&2, PlayRequest>, total: Maybe<&2, U32>) -> Bool:
  match phase active pending total:
    case Playback.Prepared{} True{} None{} Some{length}:
      U32.is_lt(1, length)
    case Playback.Playing{} True{} None{} Some{length}:
      U32.is_lt(1, length)
    case _ _ _ _:
      False{}

def stream_of(+mode_state: ModeState) -> Maybe<&2, PlaybackSnapshot.StreamInfo>:
  match mode_state:
    case ModeState{_, _, _, _, _, _, _, _, True{}, +stream_title, _, +heard, _}:
      Some{PlaybackSnapshot.StreamInfo{stream_title, heard}}
    case _:
      None{}

def stream_info(sound: Sound) -> Maybe<&2, PlaybackSnapshot.StreamInfo>:
  match sound:
    case Sound{_, _, _, _, _, SoundPrefs{_, _, _, _, _, mode_state}, _}:
      stream_of(mode_state)
    case _:
      None{}

def panel_snapshot(sound: Sound) -> PlaybackSnapshot.PanelSnapshot:
  match sound:
    case Sound{Playback.State{generation, +phase}, worker, TrackView{+track, +start, frames, buffered, +total, _, _}, queue, +pending, SoundPrefs{Playback.Settings{paused, volume}, _, rep, shuffle, _, mode_state}, _}:
      +current = Controls.within(total, Controls.elapsed(start, frames))
      +buffered_position = Controls.within(total, Controls.elapsed(start, buffered))
      +position = Controls.within(total, requested_position(track, pending, current))
      PlaybackSnapshot.PanelSnapshot{track, generation, seek_allowed(phase, worker_exists(worker), pending, total), position, buffered_position, total, volume, phase, pending_start(pending), paused, shuffle, rep, stream_of(mode_state)}

def notice(sound: Sound) -> String:
  match sound:
    case Sound{Playback.State{_, Playback.Failed{cause}}, _, _, _, _, _, _}:
      "Playback error: " ++ cause
    case Sound{_, _, TrackView{_, _, _, _, _, _, warning}, _, _, _, _}:
      warning

def active_track(sound: Sound) -> Maybe<&2, Music.TrackId>:
  match sound:
    case Sound{Playback.State{_, Playback.Idle{}}, _, _, _, None{}, _, _}:
      None{}
    case Sound{Playback.State{_, Playback.Failed{_}}, _, _, _, _, _, _}:
      None{}
    case Sound{_, _, TrackView{Some{track}, _, _, _, _, _, _}, _, _, _, _}:
      Some{Library.track_id(track)}
    case _:
      None{}

def current_track(sound: Sound) -> Maybe<&2, Music.Track>:
  match sound:
    case Sound{_, _, TrackView{track, _, _, _, _, _, _}, _, _, _, _}:
      track

def track_of(+view: TrackView) -> Maybe<&2, Music.Track>:
  match view:
    case TrackView{item, _, _, _, _, _, _}:
      item

def milliseconds(duration: Maybe<&2, U32>) -> Maybe<&2, U32>:
  match duration:
    case Some{seconds}:
      Some{(1000 * U32.min(seconds, 4294967) : U32)}
    case None{}:
      None{}

def elapsed(track: TrackView) -> U32:
  match track:
    case TrackView{_, start, frames, _, total, _, _}:
      Controls.within(total, Controls.elapsed(start, frames))

def total_of(+view: TrackView) -> Maybe<&2, U32>:
  match view:
    case TrackView{_, _, _, _, total, _, _}:
      total

def cancel_worker(worker: Maybe<&2, AudioEngine.Worker>) -> IO(Unit):
  match worker:
    case Some{handle}:
      AudioEngine.cancel(handle)
    case None{}:
      IO.pure(Unit, Unit{})

def release_worker(worker: Maybe<&2, AudioEngine.Worker>) -> IO(Unit):
  match worker:
    case Some{handle}:
      AudioEngine.release(handle)
    case None{}:
      IO.pure(Unit, Unit{})

def sound_batches(sound: Sound) -> List<&2, U32>:
  match sound:
    case Sound{_, _, _, queue, Some{PlayRequest{_, Queue.Queue{items, _}, _, _, _, _}}, _, _}:
      Queue.collect_batches(items, Queue.batches(queue))
    case Sound{_, _, _, queue, None{}, _, _}:
      Queue.batches(queue)

def drop_absent(~storage: QueuePorts.Storage(), batches: List<&2, U32>, +kept: List<&2, U32>) -> IO(Unit):
  match batches:
    case Nil{}:
      IO.pure(Unit, Unit{})
    case +batch <> rest:
      do IO<Unit>:
        Bool.pick(IO(Unit), List.contains(~U32, ~U32.is_eq, kept, batch), IO.pure(Unit, Unit{}), storage(QueuePorts.Drop{batch}))
        drop_absent(~storage, rest, kept)

def retire(~storage: QueuePorts.Storage(), previous: Sound, +next: Sound) -> IO(Sound):
  do IO<Sound>:
    drop_absent(~storage, sound_batches(previous), sound_batches(next))
    return next

def release_sound(~storage: QueuePorts.Storage(), +sound: Sound) -> IO(Unit):
  match sound:
    case Sound{_, worker, _, _, _, _, _}:
      do IO<Unit>:
        release_worker(worker)
        drop_absent(~storage, sound_batches(sound), [])

def queue_warning(sound: Sound, cause: String) -> Sound:
  match sound:
    case Sound{state, worker, TrackView{item, start, frames, buffered, total, carry, _}, queue, pending, preferences, radio}:
      Sound{state, worker, TrackView{item, start, frames, buffered, total, carry, "Playback queue: " ++ cause}, queue, pending, preferences, radio}

def cancel_mode_pick(+mode_state: ModeState) -> ModeState:
  match mode_state:
    case ModeState{epoch, order, played, _, last_injected, Some{PlaybackPolicy.PendingPick{pick, epoch_before, seed_before, order_before, _, pool_before}}, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}:
      ModeState{epoch_before, order_before, played, pool_before, last_injected, None{}, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}
    case unchanged:
      unchanged

def cancel_pick(sound: Sound) -> Sound:
  match sound:
    case Sound{state, worker, track, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, mode_state}, radio}:
      Sound{state, worker, track, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, cancel_mode_pick(mode_state)}, radio}

def played_of(+mode_state: ModeState) -> List<&2, PlaybackPolicy.Played>:
  match mode_state:
    case ModeState{_, _, played, _, _, _, _, _, _, _, _, _, _}:
      played

def played_batch_of(+mode_state: ModeState) -> U32:
  match mode_state:
    case ModeState{_, _, _, _, _, _, _, _, _, _, _, _, played_batch}:
      played_batch

def pool_of(+mode_state: ModeState) -> List<&2, Music.Track>:
  match mode_state:
    case ModeState{_, _, _, pool, _, _, _, _, _, _, _, _, _}:
      pool

def pick_of(+mode_state: ModeState) -> Maybe<&2, PlaybackPolicy.PendingPick>:
  match mode_state:
    case ModeState{_, _, _, _, _, pick, _, _, _, _, _, _, _}:
      pick

def sampler_of(+mode_state: ModeState) -> Maybe<&2, RecommendationSampler.Handle>:
  match mode_state:
    case ModeState{_, _, _, _, _, _, sampler, _, _, _, _, _, _}:
      sampler

def buffered_of(+mode_state: ModeState) -> Maybe<&2, Music.Track>:
  match mode_state:
    case ModeState{_, _, _, _, _, _, _, buffered_next, _, _, _, _, _}:
      buffered_next

def mode_streaming(+mode_state: ModeState) -> Bool:
  match mode_state:
    case ModeState{_, _, _, _, _, _, _, _, streaming, _, _, _, _}:
      streaming

def queue_current(+queue: Queue.Queue) -> Nat:
  match queue:
    case Queue.Queue{_, current}:
      current

def queue_at(+queue: Queue.Queue, +index: Nat) -> Queue.Queue:
  match queue:
    case Queue.Queue{items, _}:
      Queue.Queue{items, index}

def key_at(+queue: Queue.Queue, +index: Nat) -> Maybe<&2, Queue.TrackKey>:
  match queue:
    case Queue.Queue{items, _}:
      Queue.entry_key(List.get(&2, Queue.QueueEntry, items, index))

def heard_in(+heard: List<&2, Music.Track>, +id: Music.TrackId) -> Bool:
  match heard:
    case Nil{}:
      False{}
    case track <> rest:
      Library.same_id(Library.track_id(track), id) || heard_in(rest, id)

def heard_after.flag(+known: Bool, +heard: List<&2, Music.Track>, +track: Music.Track) -> List<&2, Music.Track>:
  match known:
    case True{}:
      heard
    case False{}:
      Bool.pick(List<&2, Music.Track>, Nat.is_le(128n, List.length(&2, Music.Track, heard)), heard, List.append(&2, Music.Track, heard, [track]))

def heard_after(+heard: List<&2, Music.Track>, +track: Music.Track) -> List<&2, Music.Track>:
  heard_after.flag(heard_in(heard, Library.track_id(track)), heard, track)

def played_dup(+found: Maybe<&2, PlaybackPolicy.Played>, +injected: Bool, +track: Music.Track, +index: Nat) -> Bool:
  match found:
    case Some{entry}:
      match entry:
        case PlaybackPolicy.QueuePlayed{played_index, _, _}:
          Bool.not(injected) && Nat.is_eq(played_index, index)
        case PlaybackPolicy.InjectedPlayed{heard_track, _, _}:
          injected && Library.same_id(Library.track_id(heard_track), Library.track_id(track))
    case None{}:
      False{}

def played_push(+played: List<&2, PlaybackPolicy.Played>, +dup: Bool, +entry: PlaybackPolicy.Played) -> List<&2, PlaybackPolicy.Played>:
  match dup:
    case True{}:
      played
    case False{}:
      List.append(&2, PlaybackPolicy.Played, played, [entry])

def played_entry(+injected: Bool, +track: Music.Track, +queue: Queue.Queue, +epoch: Queue.Epoch, +seed: U32) -> PlaybackPolicy.Played:
  match injected:
    case True{}:
      PlaybackPolicy.InjectedPlayed{track, epoch, seed}
    case False{}:
      PlaybackPolicy.QueuePlayed{queue_current(queue), epoch, seed}

def prefs_at_start.base(+same_batch: Bool, +injected: Bool, +track: Music.Track, +queue: Queue.Queue, +paused: Bool, +volume: U32, +restore: U32, +rep: Playback.Repeat, +shuffle: Playback.ShuffleMode, +seed: U32, +last_injected: Bool, +mode_state: ModeState) -> SoundPrefs:
  match same_batch mode_state:
    case True{} ModeState{+epoch, order, +played, pool, last_injected, _, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}:
      +entry = played_entry(injected, track, queue, epoch, seed)
      +dup = played_dup(PlaybackPolicy.last_from(played, None{}), injected, track, queue_current(queue))
      SoundPrefs{Playback.Settings{paused, volume}, restore, rep, shuffle, seed, ModeState{epoch, order, played_push(played, dup, entry), pool, last_injected, None{}, sampler, buffered_next, streaming, stream_title, pending_need, heard_after(heard, track), played_batch}}
    case False{} _:
      +batch = Queue.first_batch(queue)
      +entry = played_entry(injected, track, queue, Queue.empty_epoch(), seed)
      SoundPrefs{Playback.Settings{paused, volume}, restore, rep, shuffle, seed, ModeState{Queue.empty_epoch(), [], [entry], [], last_injected, None{}, None{}, None{}, False{}, "", False{}, [track], batch}}

def last_injected_of(+mode_state: ModeState) -> Bool:
  match mode_state:
    case ModeState{_, _, _, _, last_injected, _, _, _, _, _, _, _, _}:
      last_injected

def prefs_at_start(+injected: Bool, +track: Music.Track, +queue: Queue.Queue, +paused: Bool, +preferences: SoundPrefs) -> SoundPrefs:
  match preferences:
    case SoundPrefs{Playback.Settings{_, volume}, restore, rep, shuffle, seed, mode_state}:
      prefs_at_start.base(U32.is_eq(Queue.first_batch(queue), played_batch_of(mode_state)) || Nat.is_eq(Queue.count(queue), 0n), injected, track, queue, paused, volume, restore, rep, shuffle, seed, last_injected_of(mode_state), mode_state)

def injected_of(+found: Maybe<&2, PlaybackPolicy.Played>, +track: Music.Track) -> Bool:
  match found:
    case Some{entry}:
      PlaybackPolicy.same_injected(entry, track)
    case None{}:
      False{}

def current_injected(+played: List<&2, PlaybackPolicy.Played>, +found_track: Maybe<&2, Music.Track>) -> Bool:
  match found_track:
    case Some{track}:
      injected_of(PlaybackPolicy.last_from(played, None{}), track)
    case None{}:
      False{}

def track_view(+track: Music.Track, start: U32, carry: Chan(U32)) -> TrackView:
  match track:
    case Music.Track{_, _, _, _, _, duration}:
      TrackView{Some{track}, start, 0, 0, milliseconds(duration), Some{carry}, ""}

def start_worker(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), request: PlayRequest, state: Playback.State, +preferences: SoundPrefs, radio: Maybe<&2, RadioCoordinator.Handle>) -> IO(Sound):
  match request state preferences:
    case PlayRequest{+track, +queue, +start, +paused, previous, injected} Playback.State{+generation, phase} SoundPrefs{Playback.Settings{_, volume}, _, _, _, _, _}:
      do IO<Sound>:
        +initial : Playback.Settings = Playback.Settings{paused, volume}
        +worker : AudioEngine.Worker <- AudioEngine.start(~resolve_source, ~decode, ~cache_repository, 1n+generation, track, start, initial, previous)
        +prefs : SoundPrefs = prefs_at_start(injected, track, queue, paused, preferences)
        return Sound{Playback.step(Playback.State{generation, phase}, Playback.Load{}),
          Some{worker},
          track_view(track, start, AudioEngine.counter(worker)), queue, None{}, prefs, radio}

def mark_stopping(+state: Playback.State) -> Playback.State:
  match state:
    case Playback.State{_, Playback.Idle{}}:
      state
    case _:
      Playback.step(state, Playback.Stop{})

def launch_request(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), request: PlayRequest, sound: Sound) -> IO(Sound):
  match sound:
    case Sound{state, None{}, _, _, _, +preferences, +radio}:
      start_worker(~resolve_source, ~decode, ~cache_repository, request, state, preferences, radio)
    case Sound{state, +worker, track, queue, _, +preferences, +radio}:
      do IO<Sound>:
        cancel_worker(worker)
        return Sound{mark_stopping(state), worker, track, queue, Some{request}, preferences, radio}

def sound_request(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), request: PlayRequest, +sound: Sound) -> IO(Sound):
  do IO<Sound>:
    next : Sound <- launch_request(~resolve_source, ~decode, ~cache_repository, request, sound)
    retire(~storage, sound, next)

def sound_stop(~storage: QueuePorts.Storage(), +sound: Sound) -> IO(Sound):
  match sound:
    case Sound{state, +worker, track, +queue, _, SoundPrefs{settings, restore, rep, shuffle, seed, _}, _}:
      do IO<Sound>:
        cancel_worker(worker)
        retire(~storage, sound, Sound{mark_stopping(state), worker, track, queue, None{}, SoundPrefs{settings, restore, rep, shuffle, seed, fresh_mode_state(Queue.first_batch(queue))}, None{}})

def play_loaded(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), loaded: Result<&2, &2, String, Music.Track>, queue: Queue.Queue, start: U32, paused: Bool, carry: Maybe<&2, Chan(U32)>, injected: Bool, sound: Sound) -> IO(Sound):
  match loaded:
    case Done{track}:
      sound_request(~resolve_source, ~decode, ~cache_repository, ~storage, PlayRequest{track, queue, start, paused, carry, injected}, sound)
    case Fail{cause}:
      IO.pure(Sound, queue_warning(sound, cause))

def play_at(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), chosen: Maybe<&2, Queue.TrackKey>, queue: Queue.Queue, start: U32, paused: Bool, carry: Maybe<&2, Chan(U32)>, injected: Bool, sound: Sound) -> IO(Sound):
  match chosen:
    case Some{key}:
      do IO<Sound>:
        loaded : Result<&2, &2, String, Music.Track> <- storage(QueuePorts.Read{key})
        play_loaded(~resolve_source, ~decode, ~cache_repository, ~storage, loaded, queue, start, paused, carry, injected, sound)
    case None{}:
      IO.pure(Sound, sound)

def sound_select(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +queue: Queue.Queue, start: U32, paused: Bool, carry: Maybe<&2, Chan(U32)>, injected: Bool, sound: Sound) -> IO(Sound):
  play_at(~resolve_source, ~decode, ~cache_repository, ~storage, Queue.current_key(queue), queue, start, paused, carry, injected, sound)

def repeat_is_one(+rep: Playback.Repeat) -> Bool:
  match rep:
    case Playback.One{}:
      True{}
    case _:
      False{}

def is_off(+mode: Playback.ShuffleMode) -> Bool:
  match mode:
    case Playback.ShuffleOff{}:
      True{}
    case _:
      False{}

def is_smart(+mode: Playback.ShuffleMode) -> Bool:
  match mode:
    case Playback.Smart{}:
      True{}
    case _:
      False{}

def shuffle_effective(+streaming: Bool, +cycled: Playback.ShuffleMode) -> Playback.ShuffleMode:
  match streaming:
    case True{}:
      Playback.ShuffleOff{}
    case False{}:
      cycled

def sound_repeat.apply(+is_one: Bool, +next_rep: Playback.Repeat, +settings: Playback.Settings, +restore: U32, +shuffle: Playback.ShuffleMode, +seed: U32, +mode_state: ModeState, +state: Playback.State, +worker: Maybe<&2, AudioEngine.Worker>, +track: TrackView, +queue: Queue.Queue, +pending: Maybe<&2, PlayRequest>, +radio: Maybe<&2, RadioCoordinator.Handle>) -> Sound:
  match is_one:
    case True{}:
      Sound{state, worker, track, queue, pending, SoundPrefs{settings, restore, next_rep, shuffle, seed, cancel_mode_pick(mode_state)}, radio}
    case False{}:
      Sound{state, worker, track, queue, pending, SoundPrefs{settings, restore, next_rep, shuffle, seed, mode_state}, radio}

def sound_repeat(sound: Sound) -> Sound:
  match sound:
    case Sound{state, worker, track, queue, pending, SoundPrefs{settings, restore, +rep, shuffle, seed, +mode_state}, radio}:
      +next_rep = Bool.pick(Playback.Repeat, mode_streaming(mode_state), Playback.cycle_repeat_one_only(rep), Playback.cycle_repeat(rep))
      sound_repeat.apply(repeat_is_one(next_rep), next_rep, settings, restore, shuffle, seed, mode_state, state, worker, track, queue, pending, radio)

def shuffle_apply.mode(+effective: Playback.ShuffleMode, +prev_off: Bool, +now_seed: U32, +state: Playback.State, +worker: Maybe<&2, AudioEngine.Worker>, +view: TrackView, +queue: Queue.Queue, +pending: Maybe<&2, PlayRequest>, +settings: Playback.Settings, +restore: U32, +rep: Playback.Repeat, +seed: U32, +mode_state: ModeState, +radio: Maybe<&2, RadioCoordinator.Handle>) -> Sound:
  match effective:
    case Playback.ShuffleOff{}:
      match view mode_state:
        case TrackView{item, start, frames, buffered, total, carry, _} ModeState{epoch, order, played, _, last_injected, _, _, _, _, _, _, heard, played_batch}:
          Sound{state, worker, TrackView{item, start, frames, buffered, total, carry, "Shuffle off."}, queue, pending, SoundPrefs{settings, restore, rep, effective, seed, ModeState{epoch, order, played, [], last_injected, None{}, None{}, None{}, False{}, "", False{}, heard, played_batch}}, radio}
    case Playback.Shuffle{}:
      match view mode_state:
        case TrackView{item, start, frames, buffered, total, carry, _} ModeState{_, _, played, _, last_injected, _, _, buffered_next, _, stream_title, _, heard, played_batch}:
          +seed2 = Bool.pick(U32, prev_off, now_seed, seed)
          Sound{state, worker, TrackView{item, start, frames, buffered, total, carry, "Shuffle on."}, queue, pending, SoundPrefs{settings, restore, rep, effective, seed2, ModeState{Queue.empty_epoch(), [], played, [], last_injected, None{}, None{}, buffered_next, False{}, stream_title, False{}, heard, played_batch}}, radio}
    case Playback.Smart{}:
      match view mode_state:
        case TrackView{item, start, frames, buffered, total, carry, _} ModeState{_, _, played, pool, last_injected, _, sampler, buffered_next, _, stream_title, _, heard, played_batch}:
          +seed2 = Bool.pick(U32, prev_off, now_seed, seed)
          Sound{state, worker, TrackView{item, start, frames, buffered, total, carry, "Smart Shuffle on."}, queue, pending, SoundPrefs{settings, restore, rep, effective, seed2, ModeState{Queue.empty_epoch(), [], played, pool, last_injected, None{}, sampler, buffered_next, False{}, stream_title, False{}, heard, played_batch}}, radio}

def shuffle_apply(+sound: Sound, +now_seed: U32) -> Sound:
  match sound:
    case Sound{state, worker, +view, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, +mode_state}, radio}:
      shuffle_apply.mode(shuffle_effective(mode_streaming(mode_state), Playback.cycle_shuffle(shuffle)), is_off(shuffle), now_seed, state, worker, view, queue, pending, settings, restore, rep, seed, mode_state, radio)

def sound_shuffle(+sound: Sound) -> IO(Sound):
  do IO<Sound>:
    now : Nat <- IO.now()
    return shuffle_apply(sound, U32.from_nat(now))

def sound_toggle(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, None{}, track, queue, _, SoundPrefs{_, _, _, _, _, mode_state}, _}:
      sound_select(~resolve_source, ~decode, ~cache_repository, ~storage, queue, 0, False{}, None{}, current_injected(played_of(mode_state), track_of(track)), sound)
    case Sound{state, worker, track, queue, Some{PlayRequest{next, next_queue, offset, paused, carry, injected}}, +preferences, radio}:
      IO.pure(Sound, Sound{state, worker, track, queue, Some{PlayRequest{next, next_queue, offset, Bool.not(paused), carry, injected}}, preferences, radio})
    case Sound{Playback.State{_, Playback.Idle{}}, _, _, _, _, _, _}:
      IO.pure(Sound, sound)
    case Sound{state, worker, track, queue, pending, SoundPrefs{Playback.Settings{paused, volume}, restore, rep, shuffle, seed, mode_state}, radio}:
      IO.pure(Sound, Sound{state, worker, track, queue, pending, SoundPrefs{Playback.Settings{Bool.not(paused), volume}, restore, rep, shuffle, seed, mode_state}, radio})

def prefetch_loaded(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), +worker: AudioEngine.Worker, loaded: Result<&2, &2, String, Music.Track>) -> IO(AudioEngine.Worker):
  match loaded:
    case Done{track}:
      AudioEngine.prefetch(~resolve_source, ~cache_repository, worker, track)
    case Fail{_}:
      IO.pure(AudioEngine.Worker, worker)

def prefetch_key(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +worker: AudioEngine.Worker, found: Maybe<&2, Queue.TrackKey>) -> IO(AudioEngine.Worker):
  match found:
    case Some{key}:
      do IO<AudioEngine.Worker>:
        loaded : Result<&2, &2, String, Music.Track> <- storage(QueuePorts.Read{key})
        prefetch_loaded(~resolve_source, ~cache_repository, worker, loaded)
    case None{}:
      IO.pure(AudioEngine.Worker, worker)

def pool_track(pool: List<&2, Music.Track>, +id: Music.TrackId) -> Maybe<&2, Music.Track>:
  match pool:
    case Nil{}:
      None{}
    case +track <> rest:
      Bool.pick(Maybe<&2, Music.Track>, Library.same_id(Library.track_id(track), id), Some{track}, pool_track(rest, id))

def prefetch_found(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), +worker: AudioEngine.Worker, found: Maybe<&2, Music.Track>) -> IO(AudioEngine.Worker):
  match found:
    case Some{track}:
      AudioEngine.prefetch(~resolve_source, ~cache_repository, worker, track)
    case None{}:
      IO.pure(AudioEngine.Worker, worker)

def prefetch_pick(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +worker: AudioEngine.Worker, pick: PlaybackPolicy.Pick, queue: Queue.Queue, pool_before: List<&2, Music.Track>) -> IO(AudioEngine.Worker):
  match pick:
    case PlaybackPolicy.InjectedPick{id}:
      prefetch_found(~resolve_source, ~cache_repository, worker, pool_track(pool_before, id))
    case PlaybackPolicy.QueuePick{index}:
      prefetch_key(~resolve_source, ~cache_repository, ~storage, worker, key_at(queue, index))

def prefetch_for(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), worker: Maybe<&2, AudioEngine.Worker>, pick: PlaybackPolicy.Pick, queue: Queue.Queue, pool_before: List<&2, Music.Track>) -> IO(Maybe<&2, AudioEngine.Worker>):
  match worker:
    case Some{+current}:
      do IO<Maybe<&2, AudioEngine.Worker>>:
        updated : AudioEngine.Worker <- prefetch_pick(~resolve_source, ~cache_repository, ~storage, current, pick, queue, pool_before)
        return Some{updated}
    case None{}:
      IO.pure(Maybe<&2, AudioEngine.Worker>, None{})

def compute_pick.apply(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), found: Maybe<&2, PlaybackPolicy.Outcome>, sound: Sound) -> IO(Sound):
  match found:
    case Some{PlaybackPolicy.Outcome{+pick, epoch, seed, order, pool, last_injected}}:
      match sound:
        case Sound{state, worker, track, +queue, pending, SoundPrefs{settings, restore, rep, shuffle, old_seed, ModeState{epoch_before, order_before, played, +pool_before, prev_injected, _, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}}, radio}:
          do IO<Sound>:
            updated : Maybe<&2, AudioEngine.Worker> <- prefetch_for(~resolve_source, ~cache_repository, ~storage, worker, pick, queue, pool_before)
            return Sound{state, updated, track, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{epoch, order, played, pool, last_injected, Some{PlaybackPolicy.PendingPick{pick, epoch_before, old_seed, order_before, prev_injected, pool_before}}, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}}, radio}
    case None{}:
      IO.pure(Sound, sound)

def compute_pick(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, _, _, +queue, _, SoundPrefs{_, _, +rep, +shuffle, +seed, ModeState{+epoch, +order, +played, +pool, +last_injected, None{}, _, _, _, _, _, _, _}}, _}:
      compute_pick.apply(~resolve_source, ~decode, ~cache_repository, ~storage, PlaybackPolicy.pick_next(shuffle, rep, Queue.count(queue), queue_current(queue), played, epoch, seed, order, pool, last_injected), sound)
    case _:
      IO.pure(Sound, sound)

def start_injected(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), found: Maybe<&2, Music.Track>, +queue: Queue.Queue, sound: Sound) -> IO(Sound):
  match found:
    case Some{track}:
      sound_request(~resolve_source, ~decode, ~cache_repository, ~storage, PlayRequest{track, queue, 0, False{}, None{}, True{}}, sound)
    case None{}:
      IO.pure(Sound, sound)

def start_pick(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), sound: Sound) -> IO(Sound):
  match sound:
    case Sound{state, worker, trackview, +queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{epoch, order, played, pool, last_injected, Some{PlaybackPolicy.PendingPick{pick, _, _, _, _, pool_before}}, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}}, radio}:
      match pick:
        case PlaybackPolicy.QueuePick{index}:
          sound_select(~resolve_source, ~decode, ~cache_repository, ~storage, queue_at(queue, index), 0, False{}, None{}, False{}, Sound{state, worker, trackview, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{epoch, order, played, pool, last_injected, None{}, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}}, radio})
        case PlaybackPolicy.InjectedPick{id}:
          start_injected(~resolve_source, ~decode, ~cache_repository, ~storage, pool_track(pool_before, id), queue, Sound{state, worker, trackview, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{epoch, order, played, pool, last_injected, None{}, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}}, radio})
    case _:
      IO.pure(Sound, sound)

def batch_after(+empty: Bool, +batch: U32, +played_batch: U32) -> U32:
  match empty:
    case True{}:
      batch
    case False{}:
      played_batch

def append_done(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), result: Result<&2, &2, String, U32>, track: Music.Track, sound: Sound) -> IO(Sound):
  match result sound:
    case Done{+batch} Sound{state, worker, trackview, +queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{epoch, order, played, pool, last_injected, pick, sampler, _, streaming, stream_title, _, heard, played_batch}}, radio}:
      +old_count = Queue.count(queue)
      +new_queue = queue_at(RadioQueue.append(queue, batch, 1n), old_count)
      +prefs : SoundPrefs = SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{epoch, order, played, pool, last_injected, pick, sampler, None{}, streaming, stream_title, False{}, heard, batch_after(Nat.is_eq(old_count, 0n), batch, played_batch)}}
      sound_request(~resolve_source, ~decode, ~cache_repository, ~storage, PlayRequest{track, new_queue, 0, False{}, None{}, False{}}, Sound{state, worker, trackview, queue, pending, prefs, radio})
    case Fail{cause} _:
      IO.pure(Sound, queue_warning(sound, cause))

def append_and_start(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +track: Music.Track, sound: Sound) -> IO(Sound):
  do IO<Sound>:
    result : Result<&2, &2, String, U32> <- storage(QueuePorts.Write{[track]})
    append_done(~resolve_source, ~decode, ~cache_repository, ~storage, result, track, sound)

def wait_for_sample(sound: Sound) -> IO(Sound):
  match sound:
    case Sound{state, +worker, track, queue, _, SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{epoch, order, played, pool, last_injected, _, sampler, buffered_next, streaming, stream_title, _, heard, played_batch}}, radio}:
      do IO<Sound>:
        release_worker(worker)
        return Sound{mark_stopping(state), None{}, track, queue, None{}, SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{epoch, order, played, pool, last_injected, None{}, sampler, buffered_next, streaming, stream_title, True{}, heard, played_batch}}, radio}

def next_step.go(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), streaming: Bool, buffered: Maybe<&2, Music.Track>, sound: Sound) -> IO(Sound):
  match streaming:
    case True{}:
      match buffered:
        case Some{track}:
          append_and_start(~resolve_source, ~decode, ~cache_repository, ~storage, track, sound)
        case None{}:
          wait_for_sample(sound)
    case False{}:
      do IO<Sound>:
        picked : Sound <- compute_pick(~resolve_source, ~decode, ~cache_repository, ~storage, sound)
        start_pick(~resolve_source, ~decode, ~cache_repository, ~storage, picked)

def next_step(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, _, _, _, _, SoundPrefs{_, _, _, _, _, +mode_state}, _}:
      next_step.go(~resolve_source, ~decode, ~cache_repository, ~storage, mode_streaming(mode_state), buffered_of(mode_state), sound)

def restart_apply(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), injected: Bool, found_track: Maybe<&2, Music.Track>, sound: Sound) -> IO(Sound):
  match injected:
    case True{}:
      match found_track:
        case Some{track}:
          match sound:
            case Sound{state, worker, trackview, +queue, pending, preferences, radio}:
              sound_request(~resolve_source, ~decode, ~cache_repository, ~storage, PlayRequest{track, queue, 0, False{}, None{}, True{}}, Sound{state, worker, trackview, queue, pending, preferences, radio})
        case None{}:
          IO.pure(Sound, sound)
    case False{}:
      match sound:
        case Sound{_, _, _, +queue, _, _, _}:
          sound_select(~resolve_source, ~decode, ~cache_repository, ~storage, queue, 0, False{}, None{}, False{}, sound)

def prev_apply(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), found: Maybe<&2, +Sigma<PlaybackPolicy.Played, _ => List<&2, PlaybackPolicy.Played>>>, +played: List<&2, PlaybackPolicy.Played>, +mode_state: ModeState, +view: TrackView, +settings: Playback.Settings, +restore: U32, +rep: Playback.Repeat, +shuffle: Playback.ShuffleMode, +seed: U32, +state: Playback.State, +worker: Maybe<&2, AudioEngine.Worker>, +queue: Queue.Queue, +pending: Maybe<&2, PlayRequest>, +radio: Maybe<&2, RadioCoordinator.Handle>) -> IO(Sound):
  match found:
    case Some{(entry, popped)}:
      match entry mode_state:
        case PlaybackPolicy.QueuePlayed{index, epoch, entry_seed} ModeState{_, order, _, pool, last_injected, _, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}:
          +prefs : SoundPrefs = SoundPrefs{settings, restore, rep, shuffle, entry_seed, ModeState{epoch, order, popped, pool, last_injected, None{}, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}}
          sound_select(~resolve_source, ~decode, ~cache_repository, ~storage, queue_at(queue, index), 0, False{}, None{}, False{}, Sound{state, worker, view, queue, pending, prefs, radio})
        case PlaybackPolicy.InjectedPlayed{track, epoch, entry_seed} ModeState{_, order, _, pool, last_injected, _, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}:
          +prefs : SoundPrefs = SoundPrefs{settings, restore, rep, shuffle, entry_seed, ModeState{epoch, order, popped, pool, last_injected, None{}, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}}
          sound_request(~resolve_source, ~decode, ~cache_repository, ~storage, PlayRequest{track, queue, 0, False{}, None{}, True{}}, Sound{state, worker, view, queue, pending, prefs, radio})
    case None{}:
      restart_apply(~resolve_source, ~decode, ~cache_repository, ~storage, current_injected(played, track_of(view)), track_of(view), Sound{state, worker, view, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, mode_state}, radio})

def prev_step.apply(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +restart_flag: Bool, +played: List<&2, PlaybackPolicy.Played>, +mode_state: ModeState, +view: TrackView, +settings: Playback.Settings, +restore: U32, +rep: Playback.Repeat, +shuffle: Playback.ShuffleMode, +seed: U32, +state: Playback.State, +worker: Maybe<&2, AudioEngine.Worker>, +queue: Queue.Queue, +pending: Maybe<&2, PlayRequest>, +radio: Maybe<&2, RadioCoordinator.Handle>) -> IO(Sound):
  match restart_flag:
    case True{}:
      restart_apply(~resolve_source, ~decode, ~cache_repository, ~storage, current_injected(played, track_of(view)), track_of(view), Sound{state, worker, view, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, mode_state}, radio})
    case False{}:
      prev_apply(~resolve_source, ~decode, ~cache_repository, ~storage, PlaybackPolicy.previous_step(played), played, mode_state, view, settings, restore, rep, shuffle, seed, state, worker, queue, pending, radio)

def prev_step(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), sound: Sound) -> IO(Sound):
  match sound:
    case Sound{state, worker, +view, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, +mode_state}, radio}:
      prev_step.apply(~resolve_source, ~decode, ~cache_repository, ~storage, Queue.restart(elapsed(view)), played_of(mode_state), mode_state, view, settings, restore, rep, shuffle, seed, state, worker, queue, pending, radio)

def sound_step(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +forward: Bool, +sound: Sound) -> IO(Sound):
  match forward sound:
    case True{} _:
      next_step(~resolve_source, ~decode, ~cache_repository, ~storage, sound)
    case False{} _:
      prev_step(~resolve_source, ~decode, ~cache_repository, ~storage, sound)

def seek_injected_found(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), queue: Queue.Queue, offset: U32, paused: Bool, carry: Maybe<&2, Chan(U32)>, found: Maybe<&2, Music.Track>, sound: Sound) -> IO(Sound):
  match found:
    case Some{track}:
      match sound:
        case Sound{state, worker, trackview, +queue, pending, preferences, radio}:
          sound_request(~resolve_source, ~decode, ~cache_repository, ~storage, PlayRequest{track, queue, offset, paused, carry, True{}}, Sound{state, worker, trackview, queue, pending, preferences, radio})
    case None{}:
      IO.pure(Sound, sound)

def seek_at(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), same: Bool, queue: Queue.Queue, offset: U32, paused: Bool, carry: Maybe<&2, Chan(U32)>, injected: Bool, sound: Sound) -> IO(Sound):
  match same injected:
    case True{} _:
      IO.pure(Sound, sound)
    case False{} True{}:
      match sound:
        case Sound{_, _, +view, _, _, _, _}:
          seek_injected_found(~resolve_source, ~decode, ~cache_repository, ~storage, queue, offset, paused, carry, track_of(view), sound)
    case False{} False{}:
      sound_select(~resolve_source, ~decode, ~cache_repository, ~storage, queue, offset, paused, carry, injected, sound)

type SeekTo is Data:
  Relative{forward: Bool}
  Slider{cell: Nat, width: Nat}

def seek_offset(target: SeekTo, position: U32, total: Maybe<&2, U32>) -> U32:
  match target:
    case Relative{forward}:
      Controls.seek(forward, position, total)
    case Slider{cell, width}:
      Controls.seek_slider(cell, width, total)

def sound_seek(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), target: SeekTo, +sound: Sound) -> IO(Sound):
  match sound:
    case Sound{Playback.State{_, Playback.Idle{}}, _, _, _, _, _, _}:
      IO.pure(Sound, sound)
    case Sound{state, worker, TrackView{+item, start, frames, buffered, +total, +carry, warning}, queue, pending, SoundPrefs{Playback.Settings{paused, volume}, restore, rep, shuffle, seed, +mode_state}, radio}:
      +position = Controls.within(total, Controls.elapsed(start, frames))
      +offset = seek_offset(target, position, total)
      +clean : Sound = Sound{state, worker, TrackView{item, start, frames, buffered, total, carry, warning}, queue, pending, SoundPrefs{Playback.Settings{paused, volume}, restore, rep, shuffle, seed, cancel_mode_pick(mode_state)}, radio}
      seek_at(~resolve_source, ~decode, ~cache_repository, ~storage, U32.is_eq(position, offset), queue, offset, paused, carry, current_injected(played_of(mode_state), item), clean)
    case _:
      IO.pure(Sound, sound)

def change_level(+next: U32, restore: U32, sound: Sound) -> Sound:
  match sound:
    case Sound{state, worker, track, queue, pending, SoundPrefs{Playback.Settings{paused, _}, restore, rep, shuffle, seed, mode_state}, +radio}:
      Sound{state, worker, track, queue, pending, SoundPrefs{Playback.Settings{paused, next}, Bool.pick(U32, Controls.audible(next), next, restore), rep, shuffle, seed, mode_state}, radio}

def sound_volume(louder: Bool, +sound: Sound) -> Sound:
  match sound:
    case Sound{_, _, _, _, _, SoundPrefs{Playback.Settings{_, +volume}, restore, _, _, _, _}, _}:
      change_level(Bool.pick(U32, louder, Controls.louder(volume), Controls.quieter(volume)), restore, sound)

def sound_mute(+sound: Sound) -> Sound:
  match sound:
    case Sound{_, _, _, _, _, SoundPrefs{Playback.Settings{_, volume}, +restore, _, _, _, _}, _}:
      change_level(Bool.pick(U32, Controls.audible(volume), 0, restore), restore, sound)

def sound_set_volume(next: U32, +sound: Sound) -> Sound:
  match sound:
    case Sound{_, _, _, _, _, SoundPrefs{_, restore, _, _, _, _}, _}:
      change_level(next, restore, sound)

def sync_settings(+sound: Sound) -> IO(Sound):
  match sound:
    case Sound{Playback.State{_, Playback.Idle{}}, _, _, _, _, _, _}:
      IO.pure(Sound, sound)
    case Sound{state, Some{+worker}, track, queue, pending, SoundPrefs{+latest, restore, rep, shuffle, seed, mode_state}, +radio}:
      do IO<Sound>:
        updated : AudioEngine.Worker <- AudioEngine.sync_settings(latest, worker)
        return Sound{state, Some{updated}, track, queue, pending, SoundPrefs{latest, restore, rep, shuffle, seed, mode_state}, radio}
    case _:
      IO.pure(Sound, sound)

def update_track(report: Playback.Report, track: TrackView) -> TrackView:
  match report track:
    case Playback.Progress{frames, buffered} TrackView{item, +start, _, +existing, total, carry, warning}:
      TrackView{item, start, frames, U32.max(existing, buffered), total, carry, warning}
    case Playback.FillProgress{+filled} TrackView{item, +start, frames, +existing, total, carry, warning}:
      TrackView{item, start, frames, U32.max(existing, U32.sub(filled, U32.min(filled, U32.mul(start, 48)))), total, carry, warning}
    case Playback.Warning{cause} TrackView{item, start, frames, buffered, total, carry, _}:
      TrackView{item, start, frames, buffered, total, carry, cause}
    case _ _:
      track

def report_state(target: Playback.ReportTarget, generation: Nat, report: Playback.Report, sound: Sound) -> Sound:
  match target sound:
    case Playback.Current{} Sound{state, worker, track, queue, pending, +preferences, radio}:
      +item : Playback.Report = report
      Sound{Playback.step(state, Playback.Reported{generation, item}), worker, update_track(item, track), queue, pending, preferences, radio}
    case _ _:
      sound

def after_release(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), pending: Maybe<&2, PlayRequest>, state: Playback.State, track: TrackView, queue: Queue.Queue, +preferences: SoundPrefs, radio: Maybe<&2, RadioCoordinator.Handle>) -> IO(Sound):
  match pending preferences:
    case Some{request} _:
      start_worker(~resolve_source, ~decode, ~cache_repository, request, state, preferences, radio)
    case None{} _:
      IO.pure(Sound, Sound{state, None{}, track, queue, None{}, preferences, radio})

def finish_terminal(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), terminal: Bool, +sound: Sound) -> IO(Sound):
  match terminal sound:
    case True{} Sound{state, worker, track, queue, pending, +preferences, radio}:
      do IO<Sound>:
        release_worker(worker)
        next : Sound <- after_release(~resolve_source, ~decode, ~cache_repository, pending, state, track, queue, preferences, radio)
        retire(~storage, sound, next)
    case False{} _:
      sync_settings(sound)

def eof_next.mode(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), streaming: Bool, buffered: Maybe<&2, Music.Track>, sound: Sound) -> IO(Sound):
  match streaming:
    case True{}:
      match buffered:
        case Some{track}:
          append_and_start(~resolve_source, ~decode, ~cache_repository, ~storage, track, sound)
        case None{}:
          wait_for_sample(sound)
    case False{}:
      do IO<Sound>:
        picked : Sound <- compute_pick(~resolve_source, ~decode, ~cache_repository, ~storage, sound)
        start_pick(~resolve_source, ~decode, ~cache_repository, ~storage, picked)

def eof_next(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), state: Playback.State, +track: TrackView, queue: Queue.Queue, +preferences: SoundPrefs, radio: Maybe<&2, RadioCoordinator.Handle>) -> IO(Sound):
  match preferences:
    case SoundPrefs{settings, restore, Playback.One{}, shuffle, seed, +mode_state}:
      +sound0 : Sound = Sound{state, None{}, track, queue, None{}, SoundPrefs{settings, restore, Playback.One{}, shuffle, seed, mode_state}, radio}
      restart_apply(~resolve_source, ~decode, ~cache_repository, ~storage, current_injected(played_of(mode_state), track_of(track)), track_of(track), sound0)
    case SoundPrefs{settings, restore, rep, shuffle, seed, +mode_state}:
      eof_next.mode(~resolve_source, ~decode, ~cache_repository, ~storage, mode_streaming(mode_state), buffered_of(mode_state), Sound{state, None{}, track, queue, None{}, SoundPrefs{settings, restore, rep, shuffle, seed, mode_state}, radio})

def finish_worker(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), target: Playback.ReportTarget, +report: Playback.Report, sound: Sound) -> IO(Sound):
  match target report sound:
    case Playback.Stale{} _ _:
      sync_settings(sound)
    case Playback.Current{} Playback.Ended{} Sound{state, worker, track, queue, None{}, +preferences, radio}:
      do IO<Sound>:
        release_worker(worker)
        eof_next(~resolve_source, ~decode, ~cache_repository, ~storage, state, track, queue, preferences, radio)
    case Playback.Current{} Playback.Fault{cause} Sound{state, +worker, TrackView{item, start, 0, buffered, total, carry, _}, queue, None{}, SoundPrefs{settings, restore, rep, shuffle, seed, +mode_state}, radio}:
      do IO<Sound>:
        release_worker(worker)
        eof_next.mode(~resolve_source, ~decode, ~cache_repository, ~storage, mode_streaming(mode_state), buffered_of(mode_state), Sound{state, None{}, TrackView{item, start, 0, buffered, total, carry, cause}, queue, None{}, SoundPrefs{settings, restore, rep, shuffle, seed, mode_state}, radio})
    case _ _ _:
      finish_terminal(~resolve_source, ~decode, ~cache_repository, ~storage, Playback.terminal_report(report), sound)

def sound_received(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +target: Playback.ReportTarget, generation: Nat, +report: Playback.Report, sound: Sound) -> IO(Sound):
  finish_worker(~resolve_source, ~decode, ~cache_repository, ~storage, target, report, report_state(target, generation, report, sound))

def sound_receive(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), result: Poll<&1, &1, Maybe<&1, Playback.Report>, Unit>, +sound: Sound) -> IO(Sound):
  match result sound:
    case Ready{Some{+report}} Sound{+state, Some{worker}, _, _, _, _, _}:
      sound_received(~resolve_source, ~decode, ~cache_repository, ~storage, Playback.report_target(state, AudioEngine.generation(worker), report), AudioEngine.generation(worker), report, sound)
    case _ _:
      sync_settings(sound)

def radio_resume(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +queue: Queue.Queue, sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, None{}, _, _, None{}, _, _}:
      sound_select(~resolve_source, ~decode, ~cache_repository, ~storage, queue, 0, False{}, None{}, False{}, sound)
    case _:
      IO.pure(Sound, sound)

def publish_radio_batch(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +next_queue: Queue.Queue, +sound: Sound) -> IO(Sound):
  match sound:
    case Sound{state, worker, track, _, pending, preferences, radio}:
      do IO<Sound>:
        next : Sound <- retire(~storage, sound, Sound{state, worker, track, next_queue, pending, preferences, radio})
        radio_resume(~resolve_source, ~decode, ~cache_repository, ~storage, next_queue, next)

def stored_radio_batch(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), result: Result<&2, &2, String, U32>, count: Nat, kept: Queue.Queue, sound: Sound) -> IO(Sound):
  match result:
    case Done{batch}:
      publish_radio_batch(~resolve_source, ~decode, ~cache_repository, ~storage, RadioQueue.append(kept, batch, count), sound)
    case Fail{cause}:
      IO.pure(Sound, queue_warning(sound, "Could not save Radio tracks: " ++ cause))

def store_radio_batch(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +tracks: List<&2, Music.Track>, kept: Queue.Queue, sound: Sound) -> IO(Sound):
  match tracks:
    case Nil{}:
      publish_radio_batch(~resolve_source, ~decode, ~cache_repository, ~storage, kept, sound)
    case _:
      do IO<Sound>:
        result : Result<&2, &2, String, U32> <- storage(QueuePorts.Write{tracks})
        stored_radio_batch(~resolve_source, ~decode, ~cache_repository, ~storage, result, List.length(&2, Music.Track, tracks), kept, sound)

def radio_update(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), update: RadioCoordinator.Update, +sound: Sound) -> IO(Sound):
  match update sound:
    case RadioCoordinator.Candidates{tracks} Sound{_, _, _, queue, _, _, _}:
      +kept = RadioQueue.trimmed(queue)
      store_radio_batch(~resolve_source, ~decode, ~cache_repository, ~storage, List.take(&2, Music.Track, tracks, RadioQueue.room(kept)), kept, sound)
    case _ _:
      IO.pure(Sound, sound)

def apply_radio_pair(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), pair: RadioCoordinator.Handle & RadioCoordinator.Update, sound: Sound) -> IO(Sound):
  match pair:
    case (handle, update):
      radio_update(~resolve_source, ~decode, ~cache_repository, ~storage, update, sound_with_radio(sound, Some{handle}))

def poll_radio(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), ~fetch_catalog: CatalogPorts.Fetch(), sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, _, _, +queue, _, _, Some{+handle}}:
      do IO<Sound>:
        pair : RadioCoordinator.Handle & RadioCoordinator.Update <- RadioCoordinator.poll(~fetch_catalog, handle, RadioQueue.waiting(queue))
        apply_radio_pair(~resolve_source, ~decode, ~cache_repository, ~storage, pair, sound)
    case _:
      IO.pure(Sound, sound)

def maybe_track(+loaded: Result<&2, &2, String, Music.Track>) -> Maybe<&2, Music.Track>:
  match loaded:
    case Done{track}:
      Some{track}
    case Fail{_}:
      None{}

def read_tracks.step(~storage: QueuePorts.Storage(), +items: List<&2, Queue.QueueEntry>, +acc: List<&2, Music.Track>, +found_track: Maybe<&2, Music.Track>) -> IO(List<&2, Music.Track>):
  match items found_track:
    case Nil{} Some{track}:
      IO.pure(List<&2, Music.Track>, List.append(&2, Music.Track, acc, [track]))
    case Nil{} None{}:
      IO.pure(List<&2, Music.Track>, acc)
    case Queue.QueueEntry{key, _} <> rest Some{track}:
      do IO<List<&2, Music.Track>>:
        loaded : Result<&2, &2, String, Music.Track> <- storage(QueuePorts.Read{key})
        read_tracks.step(~storage, rest, List.append(&2, Music.Track, acc, [track]), maybe_track(loaded))
    case Queue.QueueEntry{key, _} <> rest None{}:
      do IO<List<&2, Music.Track>>:
        loaded : Result<&2, &2, String, Music.Track> <- storage(QueuePorts.Read{key})
        read_tracks.step(~storage, rest, acc, maybe_track(loaded))

def read_queue_tracks(~storage: QueuePorts.Storage(), +items: List<&2, Queue.QueueEntry>) -> IO(List<&2, Music.Track>):
  read_tracks.step(~storage, items, [], None{})

def with_sampler(+mode_state: ModeState, +handle: RecommendationSampler.Handle) -> ModeState:
  match mode_state:
    case ModeState{epoch, order, played, pool, last_injected, pick, _, buffered_next, streaming, stream_title, pending_need, heard, played_batch}:
      ModeState{epoch, order, played, pool, last_injected, pick, Some{handle}, buffered_next, streaming, stream_title, pending_need, heard, played_batch}

def lazy_apply(+base: List<&2, Music.Track>, +settings: Playback.Settings, +restore: U32, +rep: Playback.Repeat, +shuffle: Playback.ShuffleMode, +seed: U32, +mode_state: ModeState, +state: Playback.State, +worker: Maybe<&2, AudioEngine.Worker>, +track: TrackView, +queue: Queue.Queue, +pending: Maybe<&2, PlayRequest>, +radio: Maybe<&2, RadioCoordinator.Handle>) -> IO(Sound):
  match base:
    case Nil{}:
      IO.pure(Sound, Sound{state, worker, track, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, mode_state}, radio})
    case _:
      do IO<Sound>:
        handle : RecommendationSampler.Handle <- RecommendationSampler.start(base, Recommendations.track_ids(base), seed)
        return Sound{state, worker, track, queue, pending, SoundPrefs{settings, restore, rep, shuffle, Queue.random_next(seed), with_sampler(mode_state, handle)}, radio}


def lazy_start(~storage: QueuePorts.Storage(), sound: Sound) -> IO(Sound):
  match sound:
    case Sound{state, worker, track, Queue.Queue{+items, current}, pending, SoundPrefs{settings, restore, rep, shuffle, seed, mode_state}, radio}:
      do IO<Sound>:
        base : List<&2, Music.Track> <- read_queue_tracks(~storage, items)
        lazy_apply(base, settings, restore, rep, shuffle, seed, mode_state, state, worker, track, Queue.Queue{items, current}, pending, radio)

def sampler_apply(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), update: RecommendationSampler.Update, +handle: RecommendationSampler.Handle, sound: Sound) -> IO(Sound):
  match update:
    case RecommendationSampler.Candidate{track}:
      match sound:
        case Sound{state, worker, trackview, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{+epoch, +order, +played, +pool, +last_injected, +pick, _, +buffered_next, +streaming, +stream_title, +pending_need, +heard, +played_batch}}, radio}:
          match streaming:
            case True{}:
              match pending_need:
                case True{}:
                  append_and_start(~resolve_source, ~decode, ~cache_repository, ~storage, track, Sound{state, worker, trackview, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{epoch, order, played, pool, last_injected, pick, Some{handle}, buffered_next, streaming, stream_title, pending_need, heard, played_batch}}, radio})
                case False{}:
                  IO.pure(Sound, Sound{state, worker, trackview, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{epoch, order, played, pool, last_injected, pick, Some{handle}, Some{track}, streaming, stream_title, pending_need, heard, played_batch}}, radio})
            case False{}:
              IO.pure(Sound, Sound{state, worker, trackview, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{epoch, order, played, List.append(&2, Music.Track, pool, [track]), last_injected, pick, Some{handle}, buffered_next, streaming, stream_title, pending_need, heard, played_batch}}, radio})
    case RecommendationSampler.Exhausted{cause}:
      match sound:
        case Sound{state, worker, TrackView{item, start, frames, buffered, total, carry, warning}, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{epoch, order, played, pool, last_injected, pick, _, buffered_next, streaming, stream_title, pending_need, heard, played_batch}}, radio}:
          match streaming:
            case True{}:
              IO.pure(Sound, Sound{state, worker, TrackView{item, start, frames, buffered, total, carry, cause}, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{epoch, order, played, pool, last_injected, pick, Some{handle}, buffered_next, False{}, stream_title, False{}, heard, played_batch}}, radio})
            case False{}:
              IO.pure(Sound, Sound{state, worker, TrackView{item, start, frames, buffered, total, carry, warning}, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, ModeState{epoch, order, played, pool, last_injected, pick, Some{handle}, buffered_next, streaming, stream_title, pending_need, heard, played_batch}}, radio})
    case RecommendationSampler.NoUpdate{}:
      match sound:
        case Sound{state, worker, trackview, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, mode_state}, radio}:
          IO.pure(Sound, Sound{state, worker, trackview, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, with_sampler(mode_state, handle)}, radio})

def sampler_pair(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), ~fetch_catalog: CatalogPorts.Fetch(), pair: RecommendationSampler.Handle & RecommendationSampler.Update, sound: Sound) -> IO(Sound):
  match pair:
    case (handle, update):
      sampler_apply(~resolve_source, ~decode, ~cache_repository, ~storage, update, handle, sound)

def poll_now(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), ~fetch_catalog: CatalogPorts.Fetch(), sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, _, _, _, _, SoundPrefs{_, _, _, _, _, ModeState{_, _, _, _, _, _, sampler, _, _, _, _, _, _}}, _}:
      match sampler:
        case Some{+handle}:
          do IO<Sound>:
            now : Nat <- IO.now()
            pair : RecommendationSampler.Handle & RecommendationSampler.Update <- RecommendationSampler.poll(~fetch_catalog, handle, True{}, now)
            sampler_pair(~resolve_source, ~decode, ~cache_repository, ~storage, ~fetch_catalog, pair, sound)
        case None{}:
          IO.pure(Sound, sound)

# Smart sampling pauses while the pool already holds six candidates; streaming keeps its own fast path.
def sampler_mode(+smart_flag: Bool, +streaming_flag: Bool, +has_sampler: Bool, +has_buffered: Bool, +pending_need_flag: Bool, +lazy_ready: Bool, +pool_low: Bool) -> Nat:
  +stream_code = Bool.pick(Nat, has_buffered, Bool.pick(Nat, pending_need_flag, 2n, 0n), Bool.pick(Nat, has_sampler, 5n, 0n))
  +smart_code = Bool.pick(Nat, smart_flag && pool_low, Bool.pick(Nat, has_sampler, 4n, Bool.pick(Nat, lazy_ready, 3n, 0n)), 0n)
  Bool.pick(Nat, streaming_flag, stream_code, smart_code)

def poll_sampler.decide(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), ~fetch_catalog: CatalogPorts.Fetch(), mode: Nat, buffered: Maybe<&2, Music.Track>, sound: Sound) -> IO(Sound):
  match mode:
    case 2n:
      match buffered:
        case Some{track}:
          append_and_start(~resolve_source, ~decode, ~cache_repository, ~storage, track, sound)
        case None{}:
          IO.pure(Sound, sound)
    case 3n:
      lazy_start(~storage, sound)
    case 4n:
      poll_now(~resolve_source, ~decode, ~cache_repository, ~storage, ~fetch_catalog, sound)
    case 5n:
      poll_now(~resolve_source, ~decode, ~cache_repository, ~storage, ~fetch_catalog, sound)
    case _:
      IO.pure(Sound, sound)

def pending_of(+mode_state: ModeState) -> Bool:
  match mode_state:
    case ModeState{_, _, _, _, _, _, _, _, _, _, pending_need, _, _}:
      pending_need

def poll_sampler(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), ~fetch_catalog: CatalogPorts.Fetch(), sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, _, _, +queue, _, SoundPrefs{_, _, _, +shuffle, _, +mode_state}, _}:
      poll_sampler.decide(~resolve_source, ~decode, ~cache_repository, ~storage, ~fetch_catalog, sampler_mode(is_smart(shuffle), mode_streaming(mode_state), Bool.not(Maybe.is_none(&2, RecommendationSampler.Handle, sampler_of(mode_state))), Bool.not(Maybe.is_none(&2, Music.Track, buffered_of(mode_state))), pending_of(mode_state), Nat.is_lt(0n, Queue.count(queue)), Nat.is_lt(List.length(&2, Music.Track, pool_of(mode_state)), 6n)), buffered_of(mode_state), sound)

def near_end(+total: Maybe<&2, U32>, +position: U32) -> Bool:
  match total:
    case Some{length}:
      U32.is_lt(position, length) && U32.is_le(length, U32.add(position, 20000))
    case None{}:
      False{}

def maybe_prefetch.go(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), pick_none: Bool, streaming_flag: Bool, is_one: Bool, near: Bool, sound: Sound) -> IO(Sound):
  match pick_none:
    case True{}:
      match streaming_flag:
        case False{}:
          match is_one:
            case False{}:
              match near:
                case True{}:
                  compute_pick(~resolve_source, ~decode, ~cache_repository, ~storage, sound)
                case False{}:
                  IO.pure(Sound, sound)
            case True{}:
              IO.pure(Sound, sound)
        case True{}:
          IO.pure(Sound, sound)
    case False{}:
      IO.pure(Sound, sound)

def maybe_prefetch(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, Some{_}, +view, _, _, SoundPrefs{_, _, +rep, _, _, +mode_state}, _}:
      maybe_prefetch.go(~resolve_source, ~decode, ~cache_repository, ~storage, Bool.not(Maybe.is_some(&2, PlaybackPolicy.PendingPick, pick_of(mode_state))), mode_streaming(mode_state), repeat_is_one(rep), near_end(total_of(view), elapsed(view)), sound)
    case _:
      IO.pure(Sound, sound)

def sound_poll_worker(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, Some{worker}, _, _, _, _, _}:
      do IO<Sound>:
        result : Poll<&1, &1, Maybe<&1, Playback.Report>, Unit> <- AudioEngine.poll(worker)
        sound_receive(~resolve_source, ~decode, ~cache_repository, ~storage, result, sound)
    case _:
      sync_settings(sound)

def pending_pick_of(+mode_state: ModeState) -> Maybe<&2, PlaybackPolicy.Pick>:
  match mode_state:
    case ModeState{_, _, _, _, _, Some{PlaybackPolicy.PendingPick{pick, _, _, _, _, _}}, _, _, _, _, _, _, _}:
      Some{pick}
    case _:
      None{}

def candidate_of_loaded(loaded: Result<&2, &2, String, Music.Track>) -> Maybe<&2, Music.TrackId>:
  match loaded:
    case Done{track}:
      Some{Library.track_id(track)}
    case Fail{_}:
      None{}

def candidate_for_key(~storage: QueuePorts.Storage(), found: Maybe<&2, Queue.TrackKey>) -> IO(Maybe<&2, Music.TrackId>):
  match found:
    case Some{key}:
      do IO<Maybe<&2, Music.TrackId>>:
        loaded : Result<&2, &2, String, Music.Track> <- storage(QueuePorts.Read{key})
        IO.pure(Maybe<&2, Music.TrackId>, candidate_of_loaded(loaded))
    case None{}:
      IO.pure(Maybe<&2, Music.TrackId>, None{})

def candidate_id(~storage: QueuePorts.Storage(), pick: PlaybackPolicy.Pick, +queue: Queue.Queue) -> IO(Maybe<&2, Music.TrackId>):
  match pick:
    case PlaybackPolicy.InjectedPick{id}:
      IO.pure(Maybe<&2, Music.TrackId>, Some{id})
    case PlaybackPolicy.QueuePick{index}:
      candidate_for_key(~storage, key_at(queue, index))

def skipped_mode_state(+pick: PlaybackPolicy.Pick, +seed: U32, +mode_state: ModeState) -> ModeState:
  match pick mode_state:
    case PlaybackPolicy.QueuePick{index} ModeState{epoch, order, +played, pool, _, _, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}:
      ModeState{epoch, order, List.append(&2, PlaybackPolicy.Played, played, [PlaybackPolicy.QueuePlayed{index, epoch, seed}]), pool, False{}, None{}, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}
    case PlaybackPolicy.InjectedPick{_} ModeState{epoch, order, played, pool, _, _, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}:
      ModeState{epoch, order, played, pool, False{}, None{}, sampler, buffered_next, streaming, stream_title, pending_need, heard, played_batch}

def with_skipped_pick(sound: Sound, +pick: PlaybackPolicy.Pick, +seed: U32, +mode_state: ModeState) -> Sound:
  match sound:
    case Sound{state, worker, track, queue, pending, SoundPrefs{settings, restore, rep, shuffle, _, _}, radio}:
      Sound{state, worker, track, queue, pending, SoundPrefs{settings, restore, rep, shuffle, seed, skipped_mode_state(pick, seed, mode_state)}, radio}

def skip_if_same(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), pick: PlaybackPolicy.Pick, +seed: U32, +mode_state: ModeState, same: Bool, sound: Sound) -> IO(Sound):
  match same:
    case True{}:
      do IO<Sound>:
        +skipped : Sound = queue_warning(with_skipped_pick(sound, pick, seed, mode_state), "Skipped a track that failed to load.")
        compute_pick(~resolve_source, ~decode, ~cache_repository, ~storage, skipped)
    case False{}:
      IO.pure(Sound, sound)

def skip_decided(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +failed: Music.TrackId, pick: PlaybackPolicy.Pick, +seed: U32, +mode_state: ModeState, candidate: Maybe<&2, Music.TrackId>, sound: Sound) -> IO(Sound):
  match candidate:
    case Some{id}:
      skip_if_same(~resolve_source, ~decode, ~cache_repository, ~storage, pick, seed, mode_state, Library.same_id(id, failed), sound)
    case None{}:
      IO.pure(Sound, sound)

def skip_failed_pick_of(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +failed: Music.TrackId, queue: Queue.Queue, picked: Maybe<&2, PlaybackPolicy.Pick>, seed: U32, +mode_state: ModeState, sound: Sound) -> IO(Sound):
  match picked:
    case Some{+pick}:
      do IO<Sound>:
        candidate : Maybe<&2, Music.TrackId> <- candidate_id(~storage, pick, queue)
        skip_decided(~resolve_source, ~decode, ~cache_repository, ~storage, failed, pick, seed, mode_state, candidate, sound)
    case None{}:
      IO.pure(Sound, sound)

def skip_failed_pick(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +failed: Music.TrackId, sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, _, _, +queue, _, SoundPrefs{_, _, _, _, +seed, +mode_state}, _}:
      skip_failed_pick_of(~resolve_source, ~decode, ~cache_repository, ~storage, failed, queue, pending_pick_of(mode_state), seed, mode_state, sound)
    case _:
      IO.pure(Sound, sound)

def prefetch_polled(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), found: Poll<&1, &1, Maybe<&1, AudioEngine.PrefetchOutcome>, Unit>, sound: Sound) -> IO(Sound):
  match found:
    case Ready{Some{AudioEngine.PrefetchFailed{id, _}}}:
      skip_failed_pick(~resolve_source, ~decode, ~cache_repository, ~storage, id, sound)
    case _:
      IO.pure(Sound, sound)

def poll_prefetch(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, Some{+worker}, _, _, _, SoundPrefs{_, _, _, _, _, ModeState{_, _, _, _, _, Some{_}, _, _, _, _, _, _, _}}, _}:
      do IO<Sound>:
        found : Poll<&1, &1, Maybe<&1, AudioEngine.PrefetchOutcome>, Unit> <- AudioEngine.poll_prefetch(worker)
        prefetch_polled(~resolve_source, ~decode, ~cache_repository, ~storage, found, sound)
    case _:
      IO.pure(Sound, sound)

def sound_poll(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), ~fetch_catalog: CatalogPorts.Fetch(), sound: Sound) -> IO(Sound):
  do IO<Sound>:
    radio : Sound <- poll_radio(~resolve_source, ~decode, ~cache_repository, ~storage, ~fetch_catalog, sound)
    sampled : Sound <- poll_sampler(~resolve_source, ~decode, ~cache_repository, ~storage, ~fetch_catalog, radio)
    prefetched : Sound <- maybe_prefetch(~resolve_source, ~decode, ~cache_repository, ~storage, sampled)
    verified : Sound <- poll_prefetch(~resolve_source, ~decode, ~cache_repository, ~storage, prefetched)
    sound_poll_worker(~resolve_source, ~decode, ~cache_repository, ~storage, verified)

def smart_saved(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), result: Result<&2, &2, String, U32>, +track: Music.Track, +tracks: List<&2, Music.Track>, index: Nat, sound: Sound) -> IO(Sound):
  match result sound:
    case Done{+batch} Sound{state, worker, trackview, queue, pending, SoundPrefs{settings, restore, rep, _, seed, _}, radio}:
      +new_queue = Queue.create(batch, List.length(&2, Music.Track, tracks), index)
      +prefs : SoundPrefs = SoundPrefs{settings, restore, rep, Playback.Smart{}, seed, fresh_mode_state(batch)}
      sound_request(~resolve_source, ~decode, ~cache_repository, ~storage, PlayRequest{track, new_queue, 0, False{}, None{}, False{}}, Sound{state, worker, trackview, queue, pending, prefs, radio})
    case Fail{cause} _:
      IO.pure(Sound, queue_warning(sound, cause))

def smart_track(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), found: Maybe<&2, Music.Track>, +tracks: List<&2, Music.Track>, index: Nat, sound: Sound) -> IO(Sound):
  match found:
    case Some{track}:
      do IO<Sound>:
        result : Result<&2, &2, String, U32> <- storage(QueuePorts.Write{tracks})
        smart_saved(~resolve_source, ~decode, ~cache_repository, ~storage, result, track, tracks, index, sound)
    case None{}:
      IO.pure(Sound, sound)

def sound_start_smart(~resolve_source: Music.TrackId -> Chan(Unit) -> IO(Ports.Resolution()), ~decode: Ports.Input -> Playback.Settings -> Playback.Port -> IO(Playback.Report), ~cache_repository: CachePorts.Command -> IO(CachePorts.Reply()), ~storage: QueuePorts.Storage(), +tracks: List<&2, Music.Track>, +index: Nat, sound: Sound) -> IO(Sound):
  smart_track(~resolve_source, ~decode, ~cache_repository, ~storage, List.get(&2, Music.Track, tracks, index), tracks, index, sound)

def sound_start_stream(~storage: QueuePorts.Storage(), +base: List<&2, Music.Track>, +title: String, sound: Sound) -> IO(Sound):
  match sound:
    case Sound{+state, +worker, +track, +queue, _, SoundPrefs{+settings, +restore, +rep, _, +seed, _}, _}:
      do IO<Sound>:
        cancel_worker(worker)
        handle : RecommendationSampler.Handle <- RecommendationSampler.start(base, Recommendations.track_ids(base), seed)
        +mode_state : ModeState = ModeState{Queue.empty_epoch(), [], [], [], False{}, None{}, Some{handle}, None{}, True{}, title, True{}, [], 0}
        +prefs : SoundPrefs = SoundPrefs{settings, restore, rep, Playback.ShuffleOff{}, Queue.random_next(seed), mode_state}
        +next : Sound = Sound{mark_stopping(state), worker, track, Queue.Queue{[], 0n}, None{}, prefs, None{}}
        retire(~storage, sound, next)