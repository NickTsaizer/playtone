import Base
import ../controls.bend as Controls
import ../music_player.bend as MusicPlayer
import ../playback.bend as Playback
import ../radio_queue.bend as RadioQueue
import ../ytmusic.bend as Music
import ./radio_coordinator.bend as RadioCoordinator

type Worker is Data:
  Worker{generation: Nat, cancel: Chan(Unit), settings: Chan(Playback.Settings), reports: Chan(Playback.Report), sent: Playback.Settings}

type TrackView is Data:
  TrackView{track: Maybe<&2, Music.Track>, start: U32, estimated_frames: U32, total: Maybe<&2, U32>, carry: Maybe<&2, Chan(U32)>, warning: String}

type PlayRequest is Data:
  PlayRequest{track: Music.Track, queue: Controls.Queue, start: U32, paused: Bool, carry: Maybe<&2, Chan(U32)>}

type SoundPrefs is Data:
  SoundPrefs{settings: Playback.Settings, restore_volume: U32}

type Sound is Data:
  Sound{
    state: Playback.State,
    worker: Maybe<&2, Worker>,
    track: TrackView,
    queue: Controls.Queue,
    pending: Maybe<&2, PlayRequest>,
    preferences: SoundPrefs,
    radio: Maybe<&2, RadioCoordinator.Handle>
  }

def sound_with_radio(sound: Sound, +radio: Maybe<&2, RadioCoordinator.Handle>) -> Sound:
  match sound:
    case Sound{state, worker, track, queue, pending, +preferences, _}:
      Sound{state, worker, track, queue, pending, preferences, radio}

def milliseconds(duration: Maybe<&2, U32>) -> Maybe<&2, U32>:
  match duration:
    case Some{seconds}:
      Some{(1000 * U32.min(seconds, 4294967) : U32)}
    case None{}:
      None{}

def elapsed(track: TrackView) -> U32:
  match track:
    case TrackView{_, start, frames, total, _, _}:
      Controls.within(total, Controls.elapsed(start, frames))

def sound_job(track: Music.Track, start: U32, settings: Playback.Settings, carry: Chan(U32), port: Playback.Port, reports: Chan(Playback.Report)) -> IO(Unit):
  do IO<Unit>:
    result : Playback.Report <- MusicPlayer.play(track, start, settings, carry, port)
    Result<&1, &1, Playback.Report, Unit> <- Chan.send(Playback.Report, reports, result)
    return Unit{}

def cancel_worker(worker: Maybe<&2, Worker>) -> IO(Unit):
  match worker:
    case Some{Worker{_, cancel, _, _, _}}:
      Chan.close(Unit, cancel)
    case None{}:
      IO.pure(Unit, Unit{})

def release_worker(worker: Maybe<&2, Worker>) -> IO(Unit):
  match worker:
    case Some{Worker{_, cancel, settings, reports, _}}:
      do IO<Unit>:
        Chan.close(Unit, cancel)
        Chan.close(Playback.Settings, settings)
        Chan.close(Playback.Report, reports)
    case None{}:
      IO.pure(Unit, Unit{})

def track_view(+track: Music.Track, start: U32, carry: Chan(U32)) -> TrackView:
  match track:
    case Music.Track{_, _, _, _, _, duration}:
      TrackView{Some{track}, start, 0, milliseconds(duration), Some{carry}, ""}

def start_worker(request: PlayRequest, state: Playback.State, volume: U32, restore: U32, radio: Maybe<&2, RadioCoordinator.Handle>) -> IO(Sound):
  match request state:
    case PlayRequest{+track, queue, +start, paused, previous} Playback.State{+generation, phase}:
      do IO<Sound>:
        +carry : Chan(U32) <- MusicPlayer.keep_counter(previous)
        +cancel : Chan(Unit) <- Chan.new(Unit, 1)
        +settings : Chan(Playback.Settings) <- Chan.new(Playback.Settings, 1)
        +reports : Chan(Playback.Report) <- Chan.new(Playback.Report, 4)
        +initial : Playback.Settings = Playback.Settings{paused, volume}
        IO.spawn(Unit, sound_job(track, start, initial, carry, Playback.Port{cancel, Some{settings}, reports}, reports))
        return Sound{Playback.step(Playback.State{generation, phase}, Playback.Load{}),
          Some{Worker{1n+generation, cancel, settings, reports, initial}},
          track_view(track, start, carry), queue, None{}, SoundPrefs{initial, restore}, radio}

def mark_stopping(+state: Playback.State) -> Playback.State:
  match state:
    case Playback.State{_, Playback.Idle{}}:
      state
    case _:
      Playback.step(state, Playback.Stop{})

def sound_request(request: PlayRequest, sound: Sound) -> IO(Sound):
  match sound:
    case Sound{state, None{}, _, _, _, SoundPrefs{Playback.Settings{_, volume}, restore}, +radio}:
      start_worker(request, state, volume, restore, radio)
    case Sound{state, +worker, track, queue, _, +preferences, +radio}:
      do IO<Sound>:
        cancel_worker(worker)
        return Sound{mark_stopping(state), worker, track, queue, Some{request}, preferences, radio}

def sound_stop(sound: Sound) -> IO(Sound):
  match sound:
    case Sound{state, +worker, track, queue, _, +preferences, +radio}:
      do IO<Sound>:
        cancel_worker(worker)
        return Sound{mark_stopping(state), worker, track, queue, None{}, preferences, None{}}

def play_at(chosen: Maybe<&2, Music.Track>, queue: Controls.Queue, start: U32, paused: Bool, carry: Maybe<&2, Chan(U32)>, sound: Sound) -> IO(Sound):
  match chosen:
    case Some{track}:
      sound_request(PlayRequest{track, queue, start, paused, carry}, sound)
    case None{}:
      IO.pure(Sound, sound)

def sound_select(+queue: Controls.Queue, start: U32, paused: Bool, carry: Maybe<&2, Chan(U32)>, sound: Sound) -> IO(Sound):
  match queue:
    case Controls.Queue{_, _}:
      play_at(Controls.queue_current(queue), queue, start, paused, carry, sound)

def sound_shuffle.apply(+sound: Sound, +seed: U32) -> Sound:
  match sound:
    case Sound{state, worker, track, queue, Some{PlayRequest{next, next_queue, offset, paused, carry}}, +preferences, radio}:
      Sound{state, worker, track, queue, Some{PlayRequest{next, Controls.toggle_shuffle(next_queue, seed), offset, paused, carry}}, preferences, radio}
    case Sound{state, worker, track, queue, None{}, +preferences, radio}:
      Sound{state, worker, track, Controls.toggle_shuffle(queue, seed), None{}, preferences, radio}

def sound_shuffle(+sound: Sound) -> IO(Sound):
  do IO<Sound>:
    now : Nat <- IO.now()
    return sound_shuffle.apply(sound, U32.from_nat(now))

def sound_toggle(+sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, None{}, _, queue, _, _, _}:
      sound_select(queue, 0, False{}, None{}, sound)
    case Sound{state, worker, track, queue, Some{PlayRequest{next, next_queue, offset, paused, carry}}, +preferences, radio}:
      IO.pure(Sound, Sound{state, worker, track, queue, Some{PlayRequest{next, next_queue, offset, Bool.not(paused), carry}}, preferences, radio})
    case Sound{Playback.State{_, Playback.Idle{}}, _, _, _, _, _, _}:
      IO.pure(Sound, sound)
    case Sound{state, worker, track, queue, pending, SoundPrefs{Playback.Settings{paused, volume}, restore}, radio}:
      IO.pure(Sound, Sound{state, worker, track, queue, pending, SoundPrefs{Playback.Settings{Bool.not(paused), volume}, restore}, radio})

def move_track(unchanged: Bool, restart: Bool, +queue: Controls.Queue, sound: Sound) -> IO(Sound):
  match unchanged restart:
    case True{} False{}:
      IO.pure(Sound, sound)
    case _ _:
      sound_select(queue, 0, False{}, None{}, sound)

def move_step(step: Controls.Step, sound: Sound) -> IO(Sound):
  match step:
    case Controls.Step{queue, unchanged, restart}:
      move_track(unchanged, restart, queue, sound)

def sound_step(+forward: Bool, +sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, _, track, queue, _, _, _}:
      +position = elapsed(track)
      move_step(Controls.step_queue(queue, forward, position), sound)

def seek_at(same: Bool, queue: Controls.Queue, offset: U32, paused: Bool, carry: Maybe<&2, Chan(U32)>, sound: Sound) -> IO(Sound):
  match same:
    case True{}:
      IO.pure(Sound, sound)
    case False{}:
      sound_select(queue, offset, paused, carry, sound)

type SeekTo is Data:
  Relative{forward: Bool}
  Slider{cell: Nat, width: Nat}

def seek_offset(target: SeekTo, position: U32, total: Maybe<&2, U32>) -> U32:
  match target:
    case Relative{forward}:
      Controls.seek(forward, position, total)
    case Slider{cell, width}:
      Controls.seek_slider(cell, width, total)

def sound_seek(target: SeekTo, +sound: Sound) -> IO(Sound):
  match sound:
    case Sound{Playback.State{_, Playback.Idle{}}, _, _, _, _, _, _}:
      IO.pure(Sound, sound)
    case Sound{_, Some{_}, TrackView{_, start, frames, +total, carry, _}, queue, _, SoundPrefs{Playback.Settings{paused, _}, _}, _}:
      +position = Controls.within(total, Controls.elapsed(start, frames))
      +offset = seek_offset(target, position, total)
      seek_at(U32.is_eq(position, offset), queue, offset, paused, carry, sound)
    case _:
      IO.pure(Sound, sound)

def change_level(+next: U32, restore: U32, sound: Sound) -> Sound:
  match sound:
    case Sound{state, worker, track, queue, pending, SoundPrefs{Playback.Settings{paused, _}, restore}, +radio}:
      Sound{state, worker, track, queue, pending, SoundPrefs{Playback.Settings{paused, next}, Bool.pick(U32, Controls.audible(next), next, restore)}, radio}

def sound_volume(louder: Bool, +sound: Sound) -> Sound:
  match sound:
    case Sound{_, _, _, _, _, SoundPrefs{Playback.Settings{_, +volume}, restore}, _}:
      change_level(Bool.pick(U32, louder, Controls.louder(volume), Controls.quieter(volume)), restore, sound)

def sound_mute(+sound: Sound) -> Sound:
  match sound:
    case Sound{_, _, _, _, _, SoundPrefs{Playback.Settings{_, volume}, +restore}, _}:
      change_level(Bool.pick(U32, Controls.audible(volume), 0, restore), restore, sound)

def changed_settings(left: Playback.Settings, right: Playback.Settings) -> Bool:
  match left right:
    case Playback.Settings{True{}, _} Playback.Settings{False{}, _}:
      True{}
    case Playback.Settings{False{}, _} Playback.Settings{True{}, _}:
      True{}
    case Playback.Settings{_, previous} Playback.Settings{_, current}:
      U32.is_ne(previous, current)

def sent_settings(result: Poll<&1, &1, Result<&1, &1, Playback.Settings, Unit>, Playback.Settings>, worker: Worker, latest: Playback.Settings) -> Worker:
  match result worker:
    case Ready{Done{_}} Worker{generation, cancel, settings, reports, _}:
      Worker{generation, cancel, settings, reports, latest}
    case _ _:
      worker

def flush_settings(changed: Bool, +worker: Worker, +latest: Playback.Settings) -> IO(Worker):
  match changed worker:
    case True{} Worker{_, _, bus, _, _}:
      do IO<Worker>:
        result : Poll<&1, &1, Result<&1, &1, Playback.Settings, Unit>, Playback.Settings> <- Chan.try_send(Playback.Settings, bus, latest, 0)
        return sent_settings(result, worker, latest)
    case _ _:
      IO.pure(Worker, worker)

def worker_sent(+worker: Worker) -> Playback.Settings:
  match worker:
    case Worker{_, _, _, _, sent}:
      sent

def sync_settings(+sound: Sound) -> IO(Sound):
  match sound:
    case Sound{Playback.State{_, Playback.Idle{}}, _, _, _, _, _, _}:
      IO.pure(Sound, sound)
    case Sound{state, Some{+worker}, track, queue, pending, SoundPrefs{+latest, restore}, +radio}:
      do IO<Sound>:
        updated : Worker <- flush_settings(changed_settings(worker_sent(worker), latest), worker, latest)
        return Sound{state, Some{updated}, track, queue, pending, SoundPrefs{latest, restore}, radio}
    case _:
      IO.pure(Sound, sound)

def update_track(report: Playback.Report, track: TrackView) -> TrackView:
  match report track:
    case Playback.Progress{frames} TrackView{item, start, _, total, carry, warning}:
      TrackView{item, start, frames, total, carry, warning}
    case Playback.Warning{cause} TrackView{item, start, frames, total, carry, _}:
      TrackView{item, start, frames, total, carry, cause}
    case _ _:
      track

def report_state(target: Playback.ReportTarget, generation: Nat, report: Playback.Report, sound: Sound) -> Sound:
  match target sound:
    case Playback.Current{} Sound{state, worker, track, queue, pending, +preferences, radio}:
      +item : Playback.Report = report
      Sound{Playback.step(state, Playback.Reported{generation, item}), worker, update_track(item, track), queue, pending, preferences, radio}
    case _ _:
      sound

def after_release(pending: Maybe<&2, PlayRequest>, state: Playback.State, track: TrackView, queue: Controls.Queue, +preferences: SoundPrefs, radio: Maybe<&2, RadioCoordinator.Handle>) -> IO(Sound):
  match pending preferences:
    case Some{request} SoundPrefs{Playback.Settings{_, level}, restore}:
      start_worker(request, state, level, restore, radio)
    case None{} _:
      IO.pure(Sound, Sound{state, None{}, track, queue, None{}, preferences, radio})

def finish_terminal(terminal: Bool, sound: Sound) -> IO(Sound):
  match terminal sound:
    case True{} Sound{state, worker, track, queue, pending, +preferences, radio}:
      do IO<Sound>:
        release_worker(worker)
        after_release(pending, state, track, queue, preferences, radio)
    case False{} _:
      sync_settings(sound)

def finish_worker(target: Playback.ReportTarget, +report: Playback.Report, sound: Sound) -> IO(Sound):
  match target report sound:
    case Playback.Stale{} _ _:
      sync_settings(sound)
    case Playback.Current{} Playback.Ended{} Sound{state, worker, track, +queue, None{}, +preferences, +radio}:
      do IO<Sound>:
        release_worker(worker)
        sound_select(Controls.advance_queue(queue), 0, False{}, None{}, Sound{state, None{}, track, queue, None{}, preferences, radio})
    case _ _ _:
      finish_terminal(Playback.terminal_report(report), sound)

def sound_received(+target: Playback.ReportTarget, generation: Nat, +report: Playback.Report, sound: Sound) -> IO(Sound):
  finish_worker(target, report, report_state(target, generation, report, sound))

def sound_receive(result: Poll<&1, &1, Maybe<&1, Playback.Report>, Unit>, +sound: Sound) -> IO(Sound):
  match result sound:
    case Ready{Some{+report}} Sound{+state, Some{Worker{+generation, _, _, _, _}}, _, _, _, _, _}:
      sound_received(Playback.report_target(state, generation, report), generation, report, sound)
    case _ _:
      sync_settings(sound)

def radio_resume(+queue: Controls.Queue, sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, None{}, _, _, None{}, _, _}:
      sound_select(queue, 0, False{}, None{}, sound)
    case _:
      IO.pure(Sound, sound)

def radio_update(update: RadioCoordinator.Update, sound: Sound) -> IO(Sound):
  match update:
    case RadioCoordinator.Candidates{tracks}:
      match sound:
        case Sound{state, worker, track, +queue, pending, +preferences, radio}:
          +next_queue = RadioQueue.append(queue, tracks)
          updated : Sound = Sound{state, worker, track, next_queue, pending, preferences, radio}
          radio_resume(next_queue, updated)
    case _:
      IO.pure(Sound, sound)

def apply_radio_pair(pair: RadioCoordinator.Handle & RadioCoordinator.Update, sound: Sound) -> IO(Sound):
  match pair:
    case (handle, update):
      radio_update(update, sound_with_radio(sound, Some{handle}))

def poll_radio(sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, _, _, +queue, _, _, Some{+handle}}:
      do IO<Sound>:
        pair : RadioCoordinator.Handle & RadioCoordinator.Update <- RadioCoordinator.poll(handle, RadioQueue.waiting(queue))
        apply_radio_pair(pair, sound)
    case _:
      IO.pure(Sound, sound)

def sound_poll_worker(+sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, Some{Worker{_, _, _, reports, _}}, _, _, _, _, _}:
      do IO<Sound>:
        result : Poll<&1, &1, Maybe<&1, Playback.Report>, Unit> <- Chan.try_recv(Playback.Report, reports, 0)
        sound_receive(result, sound)
    case _:
      sync_settings(sound)

def sound_poll(+sound: Sound) -> IO(Sound):
  do IO<Sound>:
    radio : Sound <- poll_radio(sound)
    sound_poll_worker(radio)
