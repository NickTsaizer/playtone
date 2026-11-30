import Base
import ./app_menu.bend as App
import ./artwork.bend as Artwork
import ./catalog.bend as Catalog
import ./catalog_io.bend as CatalogIO
import ./controls.bend as Controls
import ./cover_loader.bend as CoverLoader
import ./cover_state.bend as Covers
import ./errors.bend as Errors
import ./frame.bend as Frame
import ./history.bend as History
import ./keys.bend as Keys
import ./layout.bend as Layout
import ./result_rows.bend as ResultRows
import ./library.bend as Library
import ./library_menu.bend as Menu
import ./library_store.bend as Store
import ./list_pointer.bend as Lists
import ./mouse.bend as Mouse
import ./music_player.bend as MusicPlayer
import ./played_cache.bend as Cache
import ./playback.bend as Playback
import ./playlist_copy.bend as PlaylistCopy
import ./player_panel.bend as Panel
import ./selection.bend as Selection
import ./terminal.bend as Terminal
import ./terminal_io.bend as TerminalIO
import ./tty_session.bend as Tty
import ./tui_view.bend as View
import ./ytmusic.bend as Music

type CatalogJob is Data:
  SearchResults{query: String}
  BrowseResults{request: Catalog.Request}
  CopyResults{id: Catalog.PlaylistId, title: String}

type SearchReply is Data:
  SearchReply{ticket: Nat, family: Catalog.AddressFamily, result: Catalog.Search}
  CopyReply{ticket: Nat, family: Catalog.AddressFamily, title: String, result: Result<&2, &2, String, List<&2, Music.Track>>}

type Browser is Data:
  Browser{trail: History.Trail, draft: Maybe<&2, String>, editor_notice: String, menu: Menu.Menu}

type Lookup is Data:
  Lookup{family: Maybe<&2, Catalog.AddressFamily>, request: Catalog.Lookup, replies: Chan(SearchReply)}

type Worker is Data:
  Worker{generation: Nat, cancel: Chan(Unit), settings: Chan(Playback.Settings), reports: Chan(Playback.Report), sent: Playback.Settings}

type TrackView is Data:
  TrackView{track: Maybe<&2, Music.Track>, start: U32, estimated_frames: U32, total: Maybe<&2, U32>, carry: Maybe<&2, Chan(U32)>, warning: String}

type PlayRequest is Data:
  PlayRequest{track: Music.Track, queue: Controls.Queue, start: U32, paused: Bool, carry: Maybe<&2, Chan(U32)>}

type Sound is Data:
  Sound{
    state: Playback.State,
    worker: Maybe<&2, Worker>,
    track: TrackView,
    queue: Controls.Queue,
    pending: Maybe<&2, PlayRequest>,
    settings: Playback.Settings,
    restore_volume: U32
  }

type Session is Type:
  Session{lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, browser: Browser, lookup: Lookup, sound: Sound}

type Outcome is Type:
  Continue{session: Session}
  ExitTui{lease: Tty.Lease, lookup: Lookup, sound: Sound, code: U32, cause: String}

def search_family(found: Maybe<&2, Catalog.AddressFamily>) -> IO(Catalog.AddressFamily):
  match found:
    case Some{family}:
      IO.pure(Catalog.AddressFamily, family)
    case None{}:
      Catalog.probe_ipv6()

def fetch_catalog(job: CatalogJob, +address: Catalog.AddressFamily, ticket: Nat) -> IO(SearchReply):
  match job:
    case SearchResults{query}:
      do IO<SearchReply>:
        result : Catalog.Search <- CatalogIO.full_search(query, address)
        return SearchReply{ticket, address, result}
    case BrowseResults{request}:
      do IO<SearchReply>:
        result : Catalog.Search <- CatalogIO.load(request, address)
        return SearchReply{ticket, address, result}
    case CopyResults{id, title}:
      do IO<SearchReply>:
        result : Result<&2, &2, String, List<&2, Music.Track>> <- PlaylistCopy.load(id, address)
        return CopyReply{ticket, address, title, result}

def search_job(ticket: Nat, job: CatalogJob, family: Maybe<&2, Catalog.AddressFamily>, replies: Chan(SearchReply)) -> IO(Unit):
  do IO<Unit>:
    address : Catalog.AddressFamily <- search_family(family)
    reply : SearchReply <- fetch_catalog(job, address, ticket)
    Result<&1, &1, SearchReply, Unit> <- Chan.send(SearchReply, replies, reply)
    return Unit{}

def apply_search(result: Maybe<&2, Catalog.Search>, +ticket: Nat, address: Catalog.AddressFamily, +browser: Browser, +lookup: Lookup) -> Browser & Lookup:
  match result browser lookup:
    case Some{found} Browser{trail, draft, notice, menu} Lookup{_, _, bus}:
      (Browser{History.resolve(trail, ticket, found), draft, notice, menu}, Lookup{Some{address}, Catalog.IdleSearch{ticket}, bus})
    case _ _ _:
      (browser, lookup)

def log_menu(reply: Menu.Reply) -> IO(Unit):
  match reply:
    case Menu.Reply{_, _, cause, Some{area}}:
      Errors.write_error_log(area, cause)
    case _:
      IO.pure(Unit, Unit{})

def copied(reply: Menu.Reply, trail: History.Trail, draft: Maybe<&2, String>, lookup: Lookup) -> Browser & Lookup:
  match reply:
    case Menu.Reply{menu, _, notice, _}:
      (Browser{trail, draft, notice, menu}, lookup)

def apply_copy(same: Bool, result: Result<&2, &2, String, List<&2, Music.Track>>, title: String, browser: Browser, current: Lookup, next: Lookup) -> IO(Browser & Lookup):
  match same browser:
    case True{} Browser{trail, draft, _, menu}:
      do IO<Browser & Lookup>:
        +answer : Menu.Reply <- Menu.save_copy(result, title, menu)
        log_menu(answer)
        return copied(answer, trail, draft, next)
    case _ _:
      IO.pure(Browser & Lookup, (browser, current))

def search_receive(result: Poll<&1, &1, Maybe<&1, SearchReply>, Unit>, browser: Browser, +lookup: Lookup) -> IO(Browser & Lookup):
  match result lookup:
    case Ready{Some{SearchReply{+ticket, address, found}}} Lookup{_, request, _}:
      IO.pure(Browser & Lookup, apply_search(Catalog.receive(request, ticket, found), ticket, address, browser, lookup))
    case Ready{Some{CopyReply{+ticket, address, title, found}}} Lookup{_, Catalog.PendingSearch{expected}, bus}:
      apply_copy(Nat.is_eq(ticket, expected), found, title, browser, lookup, Lookup{Some{address}, Catalog.IdleSearch{ticket}, bus})
    case _ _:
      IO.pure(Browser & Lookup, (browser, lookup))

def search_poll(browser: Browser, +lookup: Lookup) -> IO(Browser & Lookup):
  match lookup:
    case Lookup{_, Catalog.IdleSearch{_}, _}:
      IO.pure(Browser & Lookup, (browser, lookup))
    case Lookup{_, Catalog.PendingSearch{_}, bus}:
      do IO<Browser & Lookup>:
        reply : Poll<&1, &1, Maybe<&1, SearchReply>, Unit> <- Chan.try_recv(SearchReply, bus, 0)
        search_receive(reply, browser, lookup)

def start_catalog(job: CatalogJob, +ticket: Nat, browser: Browser, lookup: Lookup) -> IO(Browser & Lookup):
  match lookup:
    case Lookup{+family, _, +replies}:
      do IO<Browser & Lookup>:
        IO.spawn(Unit, search_job(ticket, job, family, replies))
        return (browser, Lookup{family, Catalog.PendingSearch{ticket}, replies})

def begin_catalog(ticket: Maybe<&2, Nat>, job: CatalogJob, location: History.Location, browser: Browser, lookup: Lookup) -> IO(Browser & Lookup):
  match ticket browser:
    case None{} Browser{trail, draft, _, menu}:
      IO.pure(Browser & Lookup, (Browser{trail, draft, "Catalog request already running.", menu}, lookup))
    case Some{+generation} Browser{trail, _, _, menu}:
      start_catalog(job, generation, Browser{History.push(trail, History.Page{location, History.Awaiting{generation}}), None{}, "", menu}, lookup)

def submit_catalog(job: CatalogJob, location: History.Location, browser: Browser, +lookup: Lookup) -> IO(Browser & Lookup):
  match lookup:
    case Lookup{_, request, _}:
      begin_catalog(Catalog.claim(request), job, location, browser, lookup)

def launch_more(staged: Maybe<&2, +Sigma<Catalog.Continuation, _ => History.Trail>>, ticket: Nat, +browser: Browser, lookup: Lookup) -> IO(Browser & Lookup):
  match staged browser:
    case Some{(token, trail)} Browser{_, draft, _, menu}:
      start_catalog(BrowseResults{Catalog.ContinuePlaylist{token}}, ticket, Browser{trail, draft, "", menu}, lookup)
    case _ _:
      IO.pure(Browser & Lookup, (browser, lookup))

def request_more(allowed: Bool, +browser: Browser, +lookup: Lookup, visible: Nat, toward_end: Bool) -> IO(Browser & Lookup):
  match allowed browser lookup:
    case True{} Browser{trail, _, _, _} Lookup{_, Catalog.IdleSearch{generation}, _}:
      +ticket : Nat = 1n+generation
      launch_more(History.request_more(trail, ticket, visible, toward_end), ticket, browser, lookup)
    case _ _ _:
      IO.pure(Browser & Lookup, (browser, lookup))

def search_submit(empty: Bool, +query: String, trail: History.Trail, lookup: Lookup, menu: Menu.Menu) -> IO(Browser & Lookup):
  match empty:
    case True{}:
      IO.pure(Browser & Lookup, (Browser{trail, Some{query}, "Type a search query.", menu}, lookup))
    case False{}:
      submit_catalog(SearchResults{query}, History.SearchPage{query}, Browser{trail, Some{query}, "", menu}, lookup)

def display(+trail: History.Trail, menu: Menu.Menu) -> History.Page:
  History.materialize(History.current(trail), Menu.database(menu))

def current_page(browser: Browser) -> History.Page:
  match browser:
    case Browser{trail, _, _, menu}:
      display(trail, menu)

def queue_of(page: History.Page) -> Controls.Queue:
  match page:
    case History.Page{_, History.Found{items, index, _, _, _}}:
      Controls.capture(items, index)
    case _:
      Controls.Queue{[], 0n}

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

def start_worker(request: PlayRequest, state: Playback.State, volume: U32, restore: U32) -> IO(Sound):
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
          track_view(track, start, carry), queue, None{}, initial, restore}

def mark_stopping(+state: Playback.State) -> Playback.State:
  match state:
    case Playback.State{_, Playback.Idle{}}:
      state
    case _:
      Playback.step(state, Playback.Stop{})

def sound_request(request: PlayRequest, sound: Sound) -> IO(Sound):
  match sound:
    case Sound{state, None{}, _, _, _, Playback.Settings{_, volume}, restore}:
      start_worker(request, state, volume, restore)
    case Sound{state, +worker, track, queue, _, settings, restore}:
      do IO<Sound>:
        cancel_worker(worker)
        return Sound{mark_stopping(state), worker, track, queue, Some{request}, settings, restore}

def sound_stop(sound: Sound) -> IO(Sound):
  match sound:
    case Sound{state, +worker, track, queue, _, settings, restore}:
      do IO<Sound>:
        cancel_worker(worker)
        return Sound{mark_stopping(state), worker, track, queue, None{}, settings, restore}

def play_at(chosen: Maybe<&2, Music.Track>, queue: Controls.Queue, start: U32, paused: Bool, carry: Maybe<&2, Chan(U32)>, sound: Sound) -> IO(Sound):
  match chosen:
    case Some{track}:
      sound_request(PlayRequest{track, queue, start, paused, carry}, sound)
    case None{}:
      IO.pure(Sound, sound)

def sound_select(+queue: Controls.Queue, start: U32, paused: Bool, carry: Maybe<&2, Chan(U32)>, sound: Sound) -> IO(Sound):
  match queue:
    case Controls.Queue{items, index}:
      play_at(List.get(&2, Music.Track, items, index), queue, start, paused, carry, sound)

def sound_toggle(+sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, None{}, _, queue, _, _, _}:
      sound_select(queue, 0, False{}, None{}, sound)
    case Sound{state, worker, track, queue, Some{PlayRequest{next, next_queue, offset, paused, carry}}, settings, restore}:
      IO.pure(Sound, Sound{state, worker, track, queue, Some{PlayRequest{next, next_queue, offset, Bool.not(paused), carry}}, settings, restore})
    case Sound{Playback.State{_, Playback.Idle{}}, _, _, _, _, _, _}:
      IO.pure(Sound, sound)
    case Sound{state, worker, track, queue, pending, Playback.Settings{paused, volume}, restore}:
      IO.pure(Sound, Sound{state, worker, track, queue, pending, Playback.Settings{Bool.not(paused), volume}, restore})

def move_track(unchanged: Bool, restart: Bool, queue: Controls.Queue, sound: Sound) -> IO(Sound):
  match unchanged restart:
    case True{} False{}:
      IO.pure(Sound, sound)
    case _ _:
      sound_select(queue, 0, False{}, None{}, sound)

def sound_step(+forward: Bool, +sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, _, track, Controls.Queue{+items, +index}, _, _, _}:
      +position = elapsed(track)
      +target = Controls.step_target(index, List.length(&2, Music.Track, items), forward, position)
      move_track(Nat.is_eq(target, index), Bool.not(forward) && Controls.restart(position), Controls.Queue{items, target}, sound)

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
    case Sound{_, Some{_}, TrackView{_, start, frames, +total, carry, _}, queue, _, Playback.Settings{paused, _}, _}:
      +position = Controls.within(total, Controls.elapsed(start, frames))
      +offset = seek_offset(target, position, total)
      seek_at(U32.is_eq(position, offset), queue, offset, paused, carry, sound)
    case _:
      IO.pure(Sound, sound)

def change_level(+next: U32, restore: U32, sound: Sound) -> Sound:
  match sound:
    case Sound{state, worker, track, queue, pending, Playback.Settings{paused, _}, _}:
      Sound{state, worker, track, queue, pending, Playback.Settings{paused, next}, Bool.pick(U32, Controls.audible(next), next, restore)}

def sound_volume(louder: Bool, +sound: Sound) -> Sound:
  match sound:
    case Sound{_, _, _, _, _, Playback.Settings{_, +volume}, restore}:
      change_level(Bool.pick(U32, louder, Controls.louder(volume), Controls.quieter(volume)), restore, sound)

def sound_mute(+sound: Sound) -> Sound:
  match sound:
    case Sound{_, _, _, _, _, Playback.Settings{_, volume}, +restore}:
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

def sync_settings(+sound: Sound) -> IO(Sound):
  match sound:
    case Sound{Playback.State{_, Playback.Idle{}}, _, _, _, _, _, _}:
      IO.pure(Sound, sound)
    case Sound{state, Some{+worker}, track, queue, pending, +latest, restore}:
      match worker:
        case Worker{_, _, _, _, sent}:
          do IO<Sound>:
            updated : Worker <- flush_settings(changed_settings(sent, latest), worker, latest)
            return Sound{state, Some{updated}, track, queue, pending, latest, restore}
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
    case Playback.Current{} Sound{state, worker, track, queue, pending, settings, restore}:
      +item : Playback.Report = report
      Sound{Playback.step(state, Playback.Reported{generation, item}), worker, update_track(item, track), queue, pending, settings, restore}
    case _ _:
      sound

def after_release(pending: Maybe<&2, PlayRequest>, state: Playback.State, track: TrackView, queue: Controls.Queue, settings: Playback.Settings, restore: U32) -> IO(Sound):
  match pending settings:
    case Some{request} Playback.Settings{_, level}:
      start_worker(request, state, level, restore)
    case None{} _:
      IO.pure(Sound, Sound{state, None{}, track, queue, None{}, settings, restore})

def finish_terminal(terminal: Bool, sound: Sound) -> IO(Sound):
  match terminal sound:
    case True{} Sound{state, worker, track, queue, pending, settings, restore}:
      do IO<Sound>:
        release_worker(worker)
        after_release(pending, state, track, queue, settings, restore)
    case False{} _:
      sync_settings(sound)

def finish_worker(target: Playback.ReportTarget, +report: Playback.Report, sound: Sound) -> IO(Sound):
  match target report sound:
    case Playback.Stale{} _ _:
      sync_settings(sound)
    case Playback.Current{} Playback.Ended{} Sound{state, worker, track, Controls.Queue{+items, +index}, None{}, settings, restore}:
      do IO<Sound>:
        release_worker(worker)
        sound_select(Controls.Queue{items, 1n+index}, 0, False{}, None{}, Sound{state, None{}, track, Controls.Queue{items, index}, None{}, settings, restore})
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

def sound_poll(+sound: Sound) -> IO(Sound):
  match sound:
    case Sound{_, Some{Worker{_, _, _, reports, _}}, _, _, _, _, _}:
      do IO<Sound>:
        result : Poll<&1, &1, Maybe<&1, Playback.Report>, Unit> <- Chan.try_recv(Playback.Report, reports, 0)
        sound_receive(result, sound)
    case _:
      IO.pure(Sound, sound)

def play_face(phase: Playback.Phase, pending: Maybe<&2, PlayRequest>, paused: Bool) -> Panel.Face:
  match phase pending paused:
    case _ Some{_} _:
      Panel.ShowLoading{}
    case Playback.Loading{} _ _:
      Panel.ShowLoading{}
    case Playback.Prepared{} _ False{}:
      Panel.ShowLoading{}
    case Playback.Playing{} _ False{}:
      Panel.ShowPause{}
    case _ _ _:
      Panel.ShowPlay{}

def seek_enabled(phase: Playback.Phase, worker: Maybe<&2, Worker>, pending: Maybe<&2, PlayRequest>, total: Maybe<&2, U32>) -> Bool:
  match phase worker pending total:
    case Playback.Prepared{} Some{_} None{} Some{length}:
      U32.is_lt(1, length)
    case Playback.Playing{} Some{_} None{} Some{length}:
      U32.is_lt(1, length)
    case _ _ _ _:
      False{}

def liked(track: Maybe<&2, Music.Track>, db: Library.Library) -> Bool:
  match track db:
    case Some{item} Library.Library{_, items, _, _}:
      Library.has_track(items, Library.track_id(item))
    case _ _:
      False{}

def requested_elapsed(track: Maybe<&2, Music.Track>, pending: Maybe<&2, PlayRequest>, current: U32) -> U32:
  match track pending:
    case Some{item} Some{PlayRequest{next, _, offset, _, _}}:
      Bool.pick(U32, Library.same_id(Library.track_id(item), Library.track_id(next)), offset, current)
    case _ _:
      current

def sound_bar(sound: Sound, db: Library.Library) -> Panel.Bar:
  match sound:
    case Sound{Playback.State{generation, +phase}, worker, TrackView{+track, start, frames, +total, _, _}, _, +pending, Playback.Settings{paused, volume}, _}:
      +position = Controls.within(total, requested_elapsed(track, pending, Controls.elapsed(start, frames)))
      Panel.Bar{track, generation, liked(track, db), seek_enabled(phase, worker, pending, total), position, total, volume, play_face(phase, pending, paused)}

def sound_notice(sound: Sound) -> String:
  match sound:
    case Sound{Playback.State{_, Playback.Failed{cause}}, _, _, _, _, _, _}:
      "Playback error: " ++ cause
    case Sound{_, _, TrackView{_, _, _, _, _, warning}, _, _, _, _}:
      warning

def clamp_lists(browser: Browser, +visible: Nat) -> Browser:
  match browser:
    case Browser{trail, draft, notice, +menu}:
      Browser{History.position(trail, Menu.database(menu), History.ClampList{}, visible), draft, notice, Menu.clamp(menu, visible)}

def active_track(sound: Sound) -> Maybe<&2, Music.TrackId>:
  match sound:
    case Sound{Playback.State{_, Playback.Idle{}}, _, _, _, None{}, _, _}:
      None{}
    case Sound{Playback.State{_, Playback.Failed{_}}, _, _, _, _, _, _}:
      None{}
    case Sound{_, _, TrackView{Some{track}, _, _, _, _, _}, _, _, _, _}:
      Some{Library.track_id(track)}
    case _:
      None{}

def to_view(browser: Browser, bar: Panel.Bar, playing: Maybe<&2, Music.TrackId>) -> View.View:
  match browser:
    case Browser{trail, draft, notice, +menu}:
      View.snapshot(trail, draft, notice, bar, Menu.database(menu), Menu.snapshot(menu), playing)

def add_query(full: Bool, +query: String, char: Char) -> String:
  match full:
    case True{}:
      query
    case False{}:
      query ++ SCon{char, ""}

def edit_key(key: Keys.Key, +query: String, trail: History.Trail, notice: String, lookup: Lookup, menu: Menu.Menu) -> IO(Browser & Lookup):
  match key:
    case Keys.Enter{}:
      +clean = String.trim(query)
      search_submit(String.is_empty(clean), clean, trail, lookup, menu)
    case Keys.Escape{}:
      IO.pure(Browser & Lookup, (Browser{trail, None{}, "", menu}, lookup))
    case Keys.Erase{}:
      IO.pure(Browser & Lookup, (Browser{trail, Some{String.take(query, Nat.sub(String.length(query), 1n))}, "", menu}, lookup))
    case Keys.Character{char}:
      IO.pure(Browser & Lookup, (Browser{trail, Some{add_query(Nat.is_le(200n, String.length(query)), query, char)}, "", menu}, lookup))
    case _:
      IO.pure(Browser & Lookup, (Browser{trail, Some{query}, notice, menu}, lookup))

def navigate(movement: Bool, key: Keys.Key, trail: History.Trail, visible: Nat, menu: Menu.Menu) -> History.Trail:
  match movement key:
    case _ Keys.Left{}:
      History.back(trail)
    case _ Keys.Right{}:
      History.forward(trail)
    case True{} other:
      History.position(trail, Menu.database(menu), History.SelectRow{other}, visible)
    case _ _:
      trail

def after_edit(pair: Browser & Lookup, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, sound: Sound) -> Outcome:
  (updated, provider) = pair
  Continue{Session{lease, size, resize_at, painted, keys, updated, provider, sound}}

def activation(action: Catalog.Action, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, +browser: Browser, lookup: Lookup, sound: Sound) -> IO(Outcome):
  match action:
    case Catalog.NoAction{}:
      IO.pure(Outcome, Continue{Session{lease, size, resize_at, painted, keys, browser, lookup, sound}})
    case Catalog.PlaySong{track}:
      do IO<Outcome>:
        queue : Controls.Queue = queue_of(current_page(browser))
        changed : Sound <- sound_request(PlayRequest{track, queue, 0, False{}, None{}}, sound)
        return Continue{Session{lease, size, resize_at, painted, keys, browser, lookup, changed}}
    case Catalog.OpenPage{title, request}:
      do IO<Outcome>:
        updated : Browser & Lookup <- submit_catalog(BrowseResults{request}, History.BrowsePage{title}, browser, lookup)
        return after_edit(updated, lease, size, resize_at, painted, keys, sound)

def open_local(trail: History.Trail, target: Maybe<&2, Library.Target>) -> History.Trail:
  match target:
    case Some{value}:
      History.push(trail, History.Page{History.LocalPage{value}, History.LocalRows{0n, 0n}})
    case None{}:
      trail

def local_reply(reply: Menu.Reply, trail: History.Trail, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, lookup: Lookup, sound: Sound) -> Outcome:
  match reply:
    case Menu.Reply{next, opened, notice, _}:
      Continue{Session{lease, size, resize_at, painted, keys, Browser{open_local(trail, opened), None{}, notice, next}, lookup, sound}}

def recent_content(result: Result<&2, &2, String, List<&2, Music.Track>>) -> History.Content:
  match result:
    case Done{tracks}:
      History.Found{History.songs(tracks), 0n, 0n, "", History.Exhausted{}}
    case Fail{cause}:
      History.Rejected{"History: " ++ cause}

def open_menu(+reply: Menu.Reply, trail: History.Trail, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, lookup: Lookup, sound: Sound) -> IO(Outcome):
  match reply:
    case Menu.Reply{menu, Some{Library.RecentlyPlayed{}}, _, _}:
      do IO<Outcome>:
        entries : Result<&2, &2, String, List<&2, Music.Track>> <- Cache.recent()
        page : History.Page = History.Page{History.RecentPage{}, recent_content(entries)}
        return local_reply(Menu.Reply{menu, None{}, "", None{}}, History.push(trail, page), lease, size, resize_at, painted, keys, lookup, sound)
    case Menu.Reply{menu, Some{Library.Artist{Library.FavoriteArtist{id, title}}}, _, _}:
      do IO<Outcome>:
        updated : Browser & Lookup <- submit_catalog(BrowseResults{Catalog.BrowseArtist{Catalog.ArtistId{id}}}, History.BrowsePage{""}, Browser{trail, None{}, "", menu}, lookup)
        return after_edit(updated, lease, size, resize_at, painted, keys, sound)
    case _:
      IO.pure(Outcome, local_reply(reply, trail, lease, size, resize_at, painted, keys, lookup, sound))

def show_app_state(changed: Bool & Tty.Lease, size: Layout.Viewport, at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, browser: Browser, lookup: Lookup, sound: Sound) -> IO(Outcome):
  match changed:
    case (repaint, lease):
      +next_painted = Bool.pick(Maybe<&2, Frame.Painted>, repaint, None{}, painted)
      IO.pure(Outcome, Continue{Session{lease, size, at, next_painted, keys, browser, lookup, sound}})

def show_app(app: App.Menu, session: Session) -> IO(Outcome):
  match session:
    case Session{lease, size, at, painted, keys, browser, lookup, sound}:
      changed : Bool & Tty.Lease = Tty.set_app_menu_with_status(lease, app)
      show_app_state(changed, size, at, painted, keys, browser, lookup, sound)

def only_song(item: Maybe<&2, Catalog.Entry>) -> Maybe<&2, Music.Track>:
  match item:
    case Some{Catalog.Song{track}}:
      Some{track}
    case _:
      None{}

def tracks_or_empty(found: Maybe<&2, List<&2, Music.Track>>) -> List<&2, Music.Track>:
  match found:
    case Some{items}:
      items
    case None{}:
      []

def favorite_tracks(db: Library.Library) -> List<&2, Music.Track>:
  tracks_or_empty(Library.tracks(db, Library.Liked{}))

def playlist_context_items(found: Maybe<&2, Library.Playlist>, +favorites: List<&2, Music.Track>) -> List<&2, App.ContextItem>:
  match found:
    case Some{Library.Playlist{+id, _, +items}}:
      +can_add = Library.has_unliked(items, favorites)
      +can_remove = Library.has_liked(items, favorites)
      List.append(&2, App.ContextItem,
        [App.ContextItem{"Rename", App.RenamePlaylist{}}, App.ContextItem{"Delete", App.DeletePlaylist{}}],
        List.append(&2, App.ContextItem,
          Bool.pick(List<&2, App.ContextItem>, can_add, [App.ContextItem{"Add to Favorites", App.FavoritePlaylist{id}}], []),
          Bool.pick(List<&2, App.ContextItem>, can_remove, [App.ContextItem{"Remove from Favorites", App.UnfavoritePlaylist{id}}], [])))
    case None{}:
      []

def track_context_item(favorite: Bool, +track: Music.Track) -> List<&2, App.ContextItem>:
  match favorite:
    case True{}:
      [App.ContextItem{"Remove from Favorites", App.UnfavoriteTrack{track}}]
    case False{}:
      [App.ContextItem{"Add to Favorites", App.FavoriteTrack{track}}]

def playlist_track_context_items(items: List<&2, Library.Playlist>, +track: Music.Track) -> List<&2, App.ContextItem>:
  match items:
    case Nil{}:
      []
    case Library.Playlist{+id, +name, +tracks} <> rest:
      +present = Library.has_track(tracks, Library.track_id(track))
      +label = Bool.pick(String, present, "Remove from " ++ name, "Add to " ++ name)
      +command = Bool.pick(App.ContextCommand, present, App.RemoveTrackFromPlaylist{track, id}, App.AddTrackToPlaylist{track, id})
      App.ContextItem{label, command} <> playlist_track_context_items(rest, track)

def custom_playlists(db: Library.Library) -> List<&2, Library.Playlist>:
  match db:
    case Library.Library{_, _, _, items}:
      items

def track_context_items(found: Maybe<&2, Catalog.Entry>, +favorites: List<&2, Music.Track>, db: Library.Library) -> List<&2, App.ContextItem>:
  match found:
    case Some{Catalog.Song{+track}}:
      List.append(&2, App.ContextItem,
        track_context_item(Library.has_track(favorites, Library.track_id(track)), track),
        playlist_track_context_items(custom_playlists(db), track))
    case Some{Catalog.Artist{Catalog.ArtistId{+id}, +title, _, _}}:
      Bool.pick(List<&2, App.ContextItem>, Library.has_favorite_artist(Library.favorite_artists(db), id),
        [App.ContextItem{"Remove from Favorites", App.ToggleFavoriteArtist{id, title}}],
        [App.ContextItem{"Add to Favorites", App.ToggleFavoriteArtist{id, title}}])
    case _:
      []

def favorite_artist_context_items(found: Maybe<&2, Library.FavoriteArtist>) -> List<&2, App.ContextItem>:
  match found:
    case Some{Library.FavoriteArtist{id, name}}:
      [App.ContextItem{"Remove from Favorites", App.ToggleFavoriteArtist{id, name}}]
    case None{}:
      []

def library_context_items(+menu: Menu.Menu) -> List<&2, App.ContextItem>:
  List.append(&2, App.ContextItem,
    playlist_context_items(Menu.highlighted(menu), favorite_tracks(Menu.database(menu))),
    favorite_artist_context_items(Menu.highlighted_artist(menu)))

def selected_context_items(library_focus: Bool, browser: Browser) -> List<&2, App.ContextItem>:
  match browser:
    case Browser{trail, None{}, _, +menu}:
      Bool.pick(List<&2, App.ContextItem>, library_focus,
        library_context_items(menu),
        track_context_items(History.selected(display(trail, menu)), favorite_tracks(Menu.database(menu)), Menu.database(menu)))
    case _:
      []

def context_overlay(items: List<&2, App.ContextItem>, point: Mouse.Point, size: Layout.Viewport, session: Session) -> IO(Outcome):
  match size:
    case Layout.Viewport{width, height, _}:
      show_app(App.open_context(items, point, width, height), session)

def show_context_if(items: List<&2, App.ContextItem>, point: Mouse.Point, session: Session) -> IO(Outcome):
  match items:
    case Nil{}:
      IO.pure(Outcome, Continue{session})
    case _:
      match session:
        case Session{_, +size, _, _, _, _, _, _}:
          context_overlay(items, point, size, session)

def page_text_row(page: History.Page) -> Nat:
  match page:
    case History.Page{_, History.Found{items, index, _, _, _}}:
      ResultRows.text_row(items, index)
    case _:
      0n

def menu_selected(menu: Menu.Menu) -> Nat:
  match menu:
    case Menu.Menu{_, _, _, index, _, _, _}:
      index

def library_context_point(+menu: Menu.Menu, size: Layout.Viewport) -> Mouse.Point:
  snapshot = Menu.snapshot(menu)
  +last = Layout.visible_rows(Layout.frame(size))
  +row = Maybe.default(&2, Nat, Menu.row_on_index(last, last, menu_selected(menu), snapshot), 0n)
  Mouse.Point{2n, Nat.add(2n, row)}

def keyboard_context_point(library_focus: Bool, browser: Browser, size: Layout.Viewport) -> Mouse.Point:
  match library_focus browser:
    case True{} Browser{_, _, _, +menu}:
      snapshot = Menu.snapshot(menu)
      +last = Layout.visible_rows(Layout.frame(size))
      +row = Maybe.default(&2, Nat, Menu.row_on_index(last, last, menu_selected(menu), snapshot), 0n)
      Mouse.Point{2n, Nat.add(2n, row)}
    case False{} Browser{+trail, _, _, +menu}:
      +row = page_text_row(display(trail, menu))
      Mouse.Point{2n, Nat.add(2n, row)}

def keyboard_context(+library_focus: Bool, session: Session) -> IO(Outcome):
  match session:
    case Session{_, +size, _, _, _, +browser, _, _}:
      point : Mouse.Point = keyboard_context_point(library_focus, browser, size)
      show_context_if(selected_context_items(library_focus, browser), point, session)

def context_command_reply(command: App.ContextCommand, menu: Menu.Menu, visible: Nat) -> IO(Menu.Reply):
  match command:
    case App.RenamePlaylist{}:
      Menu.key_press(Keys.Character{'r'}, menu, visible)
    case App.DeletePlaylist{}:
      Menu.key_press(Keys.Character{'d'}, menu, visible)
    case App.FavoritePlaylist{id}:
      Menu.perform(Library.FavoritePlaylist{id}, menu, "Playlist tracks added to Favorites.")
    case App.UnfavoritePlaylist{id}:
      Menu.perform(Library.UnfavoritePlaylist{id}, menu, "Playlist tracks removed from Favorites.")
    case App.FavoriteTrack{track}:
      Menu.toggle_liked(Some{track}, menu)
    case App.UnfavoriteTrack{track}:
      Menu.toggle_liked(Some{track}, menu)
    case App.ToggleFavoriteArtist{id, name}:
      Menu.toggle_favorite_artist(Library.FavoriteArtist{id, name}, menu)
    case App.AddTrackToPlaylist{track, id}:
      Menu.perform(Library.SaveTrack{Library.Custom{id}, track}, menu, "Track added to playlist.")
    case App.RemoveTrackFromPlaylist{track, id}:
      Menu.perform(Library.RemoveTrack{Library.Custom{id}, Library.track_id(track)}, menu, "Track removed from playlist.")
    case App.ConfirmDeletePlaylist{id}:
      Menu.perform(Library.DeletePlaylist{id}, menu, "Playlist deleted.")
    case App.CancelDeletePlaylist{}:
      Menu.key_press(Keys.Escape{}, menu, visible)

def confirmation_items(id: U32) -> List<&2, App.ContextItem>:
  [App.ContextItem{"Yes, I'm sure", App.ConfirmDeletePlaylist{id}}, App.ContextItem{"Cancel", App.CancelDeletePlaylist{}}]

def show_delete_confirmation(id: U32, point: Mouse.Point, session: Session) -> IO(Outcome):
  match session:
    case Session{lease, +size, at, painted, keys, browser, lookup, sound}:
      match size:
        case Layout.Viewport{width, height, _}:
          +app = App.open_context(confirmation_items(id), point, width, height)
          show_app(app, Session{lease, size, at, painted, keys, browser, lookup, sound})

def menu_key_confirmation(confirmation: Maybe<&2, U32>, +next_menu: Menu.Menu, reply: Menu.Reply, trail: History.Trail, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, lookup: Lookup, sound: Sound) -> IO(Outcome):
  match confirmation:
    case Some{id}:
      browser : Browser = Browser{trail, None{}, "", next_menu}
      point : Mouse.Point = library_context_point(next_menu, size)
      show_delete_confirmation(id, point, Session{lease, size, resize_at, painted, keys, browser, lookup, sound})
    case None{}:
      open_menu(reply, trail, lease, size, resize_at, painted, keys, lookup, sound)

def menu_key_reply(reply: Menu.Reply, trail: History.Trail, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, lookup: Lookup, sound: Sound) -> IO(Outcome):
  match reply:
    case Menu.Reply{+next_menu, _, _, _}:
      menu_key_confirmation(Menu.delete_confirmation(next_menu), next_menu, reply, trail, lease, size, resize_at, painted, keys, lookup, sound)

def on_menu_key(key: Keys.Key, menu: Menu.Menu, trail: History.Trail, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, lookup: Lookup, sound: Sound) -> IO(Outcome):
  do IO<Outcome>:
    +reply : Menu.Reply <- Menu.key_press(key, menu, Layout.visible_rows(Layout.frame(size)))
    log_menu(reply)
    menu_key_reply(reply, trail, lease, size, resize_at, painted, keys, lookup, sound)

def delete_context_result(confirmation: Maybe<&2, U32>, +next_menu: Menu.Menu, reply: Menu.Reply, point: Mouse.Point,
    trail: History.Trail, draft: Maybe<&2, String>, lease: Tty.Lease, +size: Layout.Viewport, at: Nat,
    painted: Maybe<&2, Frame.Painted>, keys: Keys.State, lookup: Lookup, sound: Sound) -> IO(Outcome):
  match confirmation:
    case Some{id}:
      show_delete_confirmation(id, point, Session{lease, size, at, painted, keys, Browser{trail, draft, "", next_menu}, lookup, sound})
    case None{}:
      IO.pure(Outcome, local_reply(reply, trail, Tty.set_app_menu(lease, App.Closed{}), size, at, None{}, keys, lookup, sound))

def delete_context_reply(reply: Menu.Reply, point: Mouse.Point, trail: History.Trail, draft: Maybe<&2, String>,
    lease: Tty.Lease, +size: Layout.Viewport, at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State,
    lookup: Lookup, sound: Sound) -> IO(Outcome):
  match reply:
    case Menu.Reply{+next_menu, _, _, _}:
      delete_context_result(Menu.delete_confirmation(next_menu), next_menu, reply, point, trail, draft, lease, size, at, painted, keys, lookup, sound)

def run_context_action(found: Maybe<&2, App.ContextCommand>, point: Mouse.Point, session: Session) -> IO(Outcome):
  match found session:
    case Some{App.DeletePlaylist{}} Session{lease, +size, at, painted, keys, Browser{trail, draft, _, +menu}, lookup, sound}:
      do IO<Outcome>:
        +reply : Menu.Reply <- Menu.key_press(Keys.Character{'d'}, menu, Layout.visible_rows(Layout.frame(size)))
        log_menu(reply)
        delete_context_reply(reply, point, trail, draft, lease, size, at, painted, keys, lookup, sound)
    case Some{command} Session{lease, +size, at, painted, keys, Browser{trail, _, _, menu}, lookup, sound}:
      do IO<Outcome>:
        +reply : Menu.Reply <- context_command_reply(command, menu, Layout.visible_rows(Layout.frame(size)))
        log_menu(reply)
        +next_painted : Maybe<&2, Frame.Painted> = None{}
        return local_reply(reply, trail, Tty.set_app_menu(lease, App.Closed{}), size, at, next_painted, keys, lookup, sound)
    case None{} _:
      IO.pure(Outcome, Continue{session})

def close_app_state(confirming: Bool, app: App.Menu, point: Mouse.Point, session: Session) -> IO(Outcome):
  match confirming:
    case True{}:
      run_context_action(Some{App.CancelDeletePlaylist{}}, point, session)
    case False{}:
      show_app(App.Closed{}, session)

def close_app(+app: App.Menu, point: Mouse.Point, session: Session) -> IO(Outcome):
  close_app_state(App.is_delete_confirmation(app), app, point, session)

def toggle_app_state(confirming: Bool, +app: App.Menu, session: Session) -> IO(Outcome):
  match confirming:
    case True{}:
      run_context_action(Some{App.CancelDeletePlaylist{}}, App.selected_point(app), session)
    case False{}:
      show_app(App.toggle(app), session)

def active_local(location: History.Location) -> Maybe<&2, Library.Target>:
  match location:
    case History.LocalPage{target}:
      Some{target}
    case _:
      None{}

def is_track_edit(key: Keys.Key) -> Bool:
  match key:
    case Keys.Character{'l'}:
      True{}
    case Keys.Character{'a'}:
      True{}
    case Keys.Character{'x'}:
      True{}
    case _:
      False{}

def start_copy(ticket: Maybe<&2, Nat>, id: Catalog.PlaylistId, title: String, browser: Browser, lookup: Lookup) -> IO(Browser & Lookup):
  match ticket browser:
    case Some{generation} Browser{trail, draft, _, menu}:
      start_catalog(CopyResults{id, title}, generation, Browser{trail, draft, "Saving playlist...", menu}, lookup)
    case None{} Browser{trail, draft, _, menu}:
      IO.pure(Browser & Lookup, (Browser{trail, draft, "Catalog request already running.", menu}, lookup))

def edited(reply: Menu.Reply, trail: History.Trail, lookup: Lookup) -> Browser & Lookup:
  match reply:
    case Menu.Reply{menu, opened, notice, _}:
      (Browser{open_local(trail, opened), None{}, notice, menu}, lookup)

def edit_entry(+key: Keys.Key, location: History.Location, entry: Maybe<&2, Catalog.Entry>, trail: History.Trail, +menu: Menu.Menu, +lookup: Lookup) -> IO(Browser & Lookup):
  match key location entry lookup:
    case Keys.Character{'l'} History.SearchPage{_} Some{Catalog.Playlist{id, title, _, _}} Lookup{_, request, _}:
      start_copy(Catalog.claim(request), id, title, Browser{trail, None{}, "", menu}, lookup)
    case Keys.Character{'l'} _ Some{Catalog.Artist{Catalog.ArtistId{id}, title, _, _}} _:
      do IO<Browser & Lookup>:
        +reply : Menu.Reply <- Menu.toggle_favorite_artist(Library.FavoriteArtist{id, title}, menu)
        log_menu(reply)
        return edited(reply, trail, lookup)
    case _ _ _ _:
      do IO<Browser & Lookup>:
        +reply : Menu.Reply <- Menu.edit_track(key, only_song(entry), active_local(location), menu)
        log_menu(reply)
        return edited(reply, trail, lookup)

def edit_selection(page: History.Page, key: Keys.Key, trail: History.Trail, menu: Menu.Menu, lookup: Lookup) -> IO(Browser & Lookup):
  match page:
    case History.Page{+location, content}:
      edit_entry(key, location, History.selected(History.Page{location, content}), trail, menu, lookup)

def track_or_nav(edit: Bool, +key: Keys.Key, +menu: Menu.Menu, +trail: History.Trail, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, lookup: Lookup, sound: Sound) -> IO(Outcome):
  match edit:
    case True{}:
      do IO<Outcome>:
        result : Browser & Lookup <- edit_selection(display(trail, menu), key, trail, menu, lookup)
        return after_edit(result, lease, size, resize_at, painted, keys, sound)
    case False{}:
      do IO<Outcome>:
        +visible : Nat = Layout.visible_rows(Layout.frame(size))
        updated : History.Trail = navigate(Selection.moves(key), key, trail, visible, menu)
        next : Browser & Lookup <- request_more(Layout.usable(size) && Selection.toward_end(key), Browser{updated, None{}, "", Menu.focus(menu, False{})}, lookup, visible, True{})
        return after_edit(next, lease, size, resize_at, painted, keys, sound)

def wheel_at(pane: Layout.Pane, +down: Bool, +visible: Nat, +browser: Browser, lookup: Lookup) -> IO(Browser & Lookup):
  match pane browser:
    case Layout.ResultsPane{} Browser{trail, draft, notice, +menu}:
      updated = History.position(trail, Menu.database(menu), History.ScrollList{down}, visible)
      request_more(down, Browser{updated, draft, notice, menu}, lookup, visible, True{})
    case Layout.LibraryPane{} Browser{trail, draft, notice, menu}:
      IO.pure(Browser & Lookup, (Browser{trail, draft, notice, Menu.scroll(menu, down, visible)}, lookup))
    case _ _:
      IO.pure(Browser & Lookup, (browser, lookup))

def wheel(usable: Bool, down: Bool, column: Nat, row: Nat, +frame: Layout.Frame, +browser: Browser, lookup: Lookup) -> IO(Browser & Lookup):
  match usable browser:
    case True{} Browser{_, _, _, menu}:
      wheel_at(Layout.scroll_pane(frame, column, row, Menu.focused(menu)), down, Layout.visible_rows(frame), browser, lookup)
    case _ _:
      IO.pure(Browser & Lookup, (browser, lookup))

# Transport keys are read before navigation so they work from any pane. They
# stay inert while a text field is focused.
type Tune is Data:
  Toggle{}
  Reroll{}
  ForwardTrack{}
  Reverse{}
  Advance{}
  Louder{}
  Quieter{}
  Silence{}
  Bare{}

def tune_of(key: Keys.Key) -> Tune:
  match key:
    case Keys.Character{' '}:
      Toggle{}
    case Keys.Character{'['}:
      Reverse{}
    case Keys.Character{']'}:
      ForwardTrack{}
    case Keys.Character{','}:
      Reroll{}
    case Keys.Character{'.'}:
      Advance{}
    case Keys.Character{'-'}:
      Quieter{}
    case Keys.Character{'+'}:
      Louder{}
    case Keys.Character{'m'}:
      Silence{}
    case _:
      Bare{}

def apply_tune(tune: Tune, sound: Sound) -> IO(Sound):
  match tune:
    case Toggle{}:
      sound_toggle(sound)
    case Reverse{}:
      sound_step(False{}, sound)
    case ForwardTrack{}:
      sound_step(True{}, sound)
    case Reroll{}:
      sound_seek(Relative{False{}}, sound)
    case Advance{}:
      sound_seek(Relative{True{}}, sound)
    case Louder{}:
      IO.pure(Sound, sound_volume(True{}, sound))
    case Quieter{}:
      IO.pure(Sound, sound_volume(False{}, sound))
    case Silence{}:
      IO.pure(Sound, sound_mute(sound))
    case Bare{}:
      IO.pure(Sound, sound)

def transport_done(tune: Tune, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, browser: Browser, lookup: Lookup, sound: Sound) -> IO(Outcome):
  do IO<Outcome>:
    changed : Sound <- apply_tune(tune, sound)
    return Continue{Session{lease, size, resize_at, painted, keys, browser, lookup, changed}}

def route_key(+key: Keys.Key, editing_menu: Bool, menu_focus: Bool, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, +browser: Browser, lookup: Lookup, sound: Sound) -> IO(Outcome):
  match key editing_menu menu_focus browser:
    case Keys.Interrupt{} _ _ _:
      IO.pure(Outcome, ExitTui{lease, lookup, sound, 130, ""})
    case _ _ _ Browser{trail, Some{query}, notice, menu}:
      do IO<Outcome>:
        updated : Browser & Lookup <- edit_key(key, query, trail, notice, lookup, menu)
        return after_edit(updated, lease, size, resize_at, painted, keys, sound)
    case Keys.ContextMenu{} False{} _ Browser{_, None{}, _, menu}:
      keyboard_context(Menu.focused(menu), Session{lease, size, resize_at, painted, keys, browser, lookup, sound})
    case _ True{} _ Browser{trail, None{}, _, menu}:
      on_menu_key(key, menu, trail, lease, size, resize_at, painted, keys, lookup, sound)
    case Keys.Character{'q'} _ _ _:
      IO.pure(Outcome, ExitTui{lease, lookup, sound, 0, ""})
    case Keys.Tab{} _ _ Browser{trail, None{}, _, +menu}:
      IO.pure(Outcome, Continue{Session{lease, size, resize_at, painted, keys, Browser{trail, None{}, "", Menu.focus(menu, Bool.not(Menu.focused(menu)))}, lookup, sound}})
    case Keys.Character{'/'} _ _ Browser{+trail, None{}, _, menu}:
      query = View.search_query(History.current(trail))
      IO.pure(Outcome, Continue{Session{lease, size, resize_at, painted, keys, Browser{trail, Some{query}, "", Menu.focus(menu, False{})}, lookup, sound}})
    case Keys.Character{'s'} _ _ _:
      do IO<Outcome>:
        changed : Sound <- sound_stop(sound)
        return Continue{Session{lease, size, resize_at, painted, keys, browser, lookup, changed}}
    case _ _ True{} Browser{trail, None{}, _, menu}:
      on_menu_key(key, menu, trail, lease, size, resize_at, painted, keys, lookup, sound)
    case Keys.Enter{} _ _ Browser{trail, None{}, _, menu}:
      activation(Catalog.activate(History.selected(display(trail, menu))), lease, size, resize_at, painted, keys, browser, lookup, sound)
    case _ _ _ Browser{trail, None{}, _, menu}:
      track_or_nav(is_track_edit(key), key, menu, trail, lease, size, resize_at, painted, keys, lookup, sound)

def is_menu_key(key: Keys.Key, active: Bool) -> Bool:
  match key:
    case Keys.Left{}:
      False{}
    case Keys.Right{}:
      False{}
    case _:
      active

def busy(browser: Browser) -> Bool:
  match browser:
    case Browser{_, Some{_}, _, _}:
      True{}
    case Browser{_, None{}, _, menu}:
      Menu.editing(menu)

def navigate_key(+key: Keys.Key, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, +browser: Browser, lookup: Lookup, sound: Sound) -> IO(Outcome):
  match browser:
    case Browser{_, _, _, +menu}:
      route_key(key, Menu.editing(menu), is_menu_key(key, Menu.focused(menu)), lease, size, resize_at, painted, keys, browser, lookup, sound)

def dispatch(tune: Tune, editing: Bool, key: Keys.Key, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, browser: Browser, lookup: Lookup, sound: Sound) -> IO(Outcome):
  match tune editing:
    case Bare{} _:
      navigate_key(key, lease, size, resize_at, painted, keys, browser, lookup, sound)
    case _ True{}:
      navigate_key(key, lease, size, resize_at, painted, keys, browser, lookup, sound)
    case action False{}:
      transport_done(action, lease, size, resize_at, painted, keys, browser, lookup, sound)

def context_action_dispatch(pair: Maybe<&2, App.ContextCommand> & Mouse.Point, session: Session) -> IO(Outcome):
  match pair:
    case (found, point):
      run_context_action(found, point, session)

def run_context_item(index: Nat, +app: App.Menu, session: Session) -> IO(Outcome):
  context_action_dispatch(App.context_command_point(app, index), session)

def app_action(target: Mouse.Target, +app: App.Menu, session: Session) -> IO(Outcome):
  match target session:
    case Mouse.AppMenu{} _:
      toggle_app_state(App.is_delete_confirmation(app), app, session)
    case Mouse.ImportPlaylists{} Session{lease, size, at, painted, keys, Browser{trail, _, _, menu}, lookup, sound}:
      do IO<Outcome>:
        +reply : Menu.Reply <- Menu.import_drift(menu)
        log_menu(reply)
        return local_reply(reply, trail, Tty.set_app_menu(lease, App.Closed{}), size, at, painted, keys, lookup, sound)
    case Mouse.QuitApp{} Session{lease, _, _, _, _, _, lookup, sound}:
      IO.pure(Outcome, ExitTui{lease, lookup, sound, 0, ""})
    case Mouse.ContextItem{index} _:
      run_context_item(index, app, session)
    case _ _:
      IO.pure(Outcome, Continue{session})

def app_key(key: Keys.Key, +app: App.Menu, session: Session) -> IO(Outcome):
  match key session:
    case Keys.Interrupt{} Session{lease, _, _, _, _, _, lookup, sound}:
      IO.pure(Outcome, ExitTui{lease, lookup, sound, 130, ""})
    case Keys.Character{'q'} _:
      app_action(Mouse.QuitApp{}, app, session)
    case Keys.Character{'M'} _:
      app_action(Mouse.AppMenu{}, app, session)
    case Keys.Escape{} _:
      close_app(app, App.selected_point(app), session)
    case Keys.Up{} _:
      show_app(App.move(app, False{}), session)
    case Keys.Down{} _:
      show_app(App.move(app, True{}), session)
    case Keys.Enter{} _:
      app_action(App.selection(app), app, session)
    case _ _:
      IO.pure(Outcome, Continue{session})

def on_key(+app: App.Menu, usable: Bool, +editing: Bool, +key: Keys.Key, session: Session) -> IO(Outcome):
  match app usable editing key session:
    case App.Closed{} True{} False{} Keys.Character{'M'} _:
      app_action(Mouse.AppMenu{}, app, session)
    case App.Closed{} _ _ _ Session{lease, size, at, painted, keys, browser, lookup, sound}:
      dispatch(tune_of(key), editing, key, lease, size, at, painted, keys, browser, lookup, sound)
    case _ _ _ _ _:
      app_key(key, app, session)

def keyboard(key: Keys.Key, lease: Tty.Lease, +size: Layout.Viewport, at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, +browser: Browser, lookup: Lookup, sound: Sound) -> IO(Outcome):
  match lease:
    case Tty.Lease{device, saved, input, output, +display}:
      current = Tty.keyboard(Tty.Lease{device, saved, input, output, display})
      on_key(Tty.app_menu(display), Layout.usable(size), busy(browser), key, Session{current, size, at, painted, keys, browser, lookup, sound})

def player_bar(browser: Browser, sound: Sound) -> Panel.Bar:
  match browser:
    case Browser{_, _, _, menu}:
      sound_bar(sound, Menu.database(menu))

def regions_for(allowed: Bool, app: App.Menu, layout: Layout.Frame, view: View.View, geo: Panel.Geometry, bar: Panel.Bar, status: String) -> List<&2, Mouse.Region>:
  match allowed app:
    case False{} _:
      []
    case True{} App.Closed{}:
      App.button() <> List.append(&2, Mouse.Region, Panel.regions_for(True{}, True{}, geo, bar), Lists.regions(layout, view, status))
    case True{} _:
      App.regions(app)

def pointer_allowed_closed(usable: Bool, browser: Browser) -> Bool:
  match usable browser:
    case False{} _:
      False{}
    case True{} Browser{_, Some{_}, _, _}:
      True{}
    case True{} other:
      Bool.not(busy(other))

def pointer_allowed_state(usable: Bool, opened: Bool, browser: Browser) -> Bool:
  match opened:
    case True{}:
      usable
    case False{}:
      pointer_allowed_closed(usable, browser)

def pointer_allowed(usable: Bool, app: App.Menu, browser: Browser) -> Bool:
  pointer_allowed_state(usable, App.opened(app), browser)

def clickable_regions(+size: Layout.Viewport, browser: Browser, +app: App.Menu, view: View.View, geo: Panel.Geometry, bar: Panel.Bar, status: String) -> List<&2, Mouse.Region>:
  regions_for(pointer_allowed(Layout.usable(size), app, browser), app, Layout.frame(size), view, geo, bar, status)

def current_track(sound: Sound) -> Maybe<&2, Music.Track>:
  match sound:
    case Sound{_, _, TrackView{track, _, _, _, _, _}, _, _, _, _}:
      track

def absolute_volume(value: U32, +sound: Sound) -> Sound:
  match sound:
    case Sound{_, _, _, _, _, _, restore}:
      change_level(value, restore, sound)

def after_like(reply: Menu.Reply, trail: History.Trail, draft: Maybe<&2, String>, lookup: Lookup, sound: Sound) -> Browser & (Lookup & Sound):
  match reply:
    case Menu.Reply{menu, _, notice, _}:
      (Browser{trail, draft, notice, menu}, (lookup, sound))

def pointer_tune(tune: Tune, browser: Browser, lookup: Lookup, sound: Sound) -> IO(Browser & (Lookup & Sound)):
  do IO<Browser & (Lookup & Sound)>:
    changed : Sound <- apply_tune(tune, sound)
    return (browser, (lookup, changed))

def with_sound(pair: Browser & Lookup, sound: Sound) -> Browser & (Lookup & Sound):
  (page, provider) = pair
  (page, (provider, sound))

def pointer_action(action: Mouse.Action, +size: Layout.Viewport, +browser: Browser, lookup: Lookup, +sound: Sound) -> IO(Browser & (Lookup & Sound)):
  match action browser:
    case Mouse.Click{Mouse.Search{}} Browser{trail, None{}, _, menu}:
      IO.pure(Browser & (Lookup & Sound),
        (Browser{trail, Some{View.search_query(History.current(trail))}, "", Menu.focus(menu, False{})}, (lookup, sound)))
    case Mouse.Click{Mouse.Back{}} Browser{trail, _, _, menu}:
      IO.pure(Browser & (Lookup & Sound), (Browser{History.back(trail), None{}, "", Menu.focus(menu, False{})}, (lookup, sound)))
    case Mouse.Click{Mouse.Forward{}} Browser{trail, _, _, menu}:
      IO.pure(Browser & (Lookup & Sound), (Browser{History.forward(trail), None{}, "", Menu.focus(menu, False{})}, (lookup, sound)))
    case Mouse.ScrollBy{down, Mouse.Point{x, y}} _:
      do IO<Browser & (Lookup & Sound)>:
        pair : Browser & Lookup <- wheel(Layout.usable(size) && Bool.not(busy(browser)), down, x, y, Layout.frame(size), browser, lookup)
        return with_sound(pair, sound)
    case Mouse.Click{Mouse.Like{_}} Browser{trail, draft, _, menu}:
      do IO<Browser & (Lookup & Sound)>:
        +reply : Menu.Reply <- Menu.toggle_liked(current_track(sound), menu)
        log_menu(reply)
        return after_like(reply, trail, draft, lookup, sound)
    case Mouse.Click{Mouse.Previous{}} _:
      pointer_tune(Reverse{}, browser, lookup, sound)
    case Mouse.Click{Mouse.Toggle{}} _:
      pointer_tune(Toggle{}, browser, lookup, sound)
    case Mouse.Click{Mouse.Next{}} _:
      pointer_tune(ForwardTrack{}, browser, lookup, sound)
    case Mouse.Slide{Mouse.Volume{}, cell, width, _} _:
      IO.pure(Browser & (Lookup & Sound), (browser, (lookup, absolute_volume(Controls.slider_value(cell, width, Controls.volume_max()), sound))))
    case Mouse.Slide{Mouse.Seek{_}, cell, width, True{}} _:
      do IO<Browser & (Lookup & Sound)>:
        changed : Sound <- sound_seek(Slider{cell, width}, sound)
        return (browser, (lookup, changed))
    case _ _:
      IO.pure(Browser & (Lookup & Sound), (browser, (lookup, sound)))

def pointer_out(result: Browser & (Lookup & Sound), lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State) -> Outcome:
  (page, (provider, audio)) = result
  Continue{Session{lease, size, resize_at, painted, keys, page, provider, audio}}

def choose_row(target: Mouse.Target, browser: Browser, visible: Nat) -> Browser:
  match target browser:
    case Mouse.ResultRow{index} Browser{trail, draft, _, +menu}:
      Browser{History.position(trail, Menu.database(menu), History.SelectIndex{index}, visible), draft, "", Menu.focus(menu, False{})}
    case Mouse.LibraryRow{index} Browser{trail, draft, _, menu}:
      Browser{trail, draft, "", Menu.choose(menu, index)}
    case _ _:
      browser

def context_for_library(browser: Browser) -> Browser & List<&2, App.ContextItem>:
  match browser:
    case Browser{_, _, _, +menu}:
      (browser, library_context_items(menu))

def context_for_results(browser: Browser) -> Browser & List<&2, App.ContextItem>:
  match browser:
    case Browser{+trail, _, _, +menu}:
      (browser, track_context_items(History.selected(display(trail, menu)), favorite_tracks(Menu.database(menu)), Menu.database(menu)))

def context_for_row(target: Maybe<&2, Mouse.Target>, +browser: Browser, visible: Nat) -> Browser & List<&2, App.ContextItem>:
  match target:
    case Some{Mouse.LibraryRow{index}}:
      context_for_library(choose_row(Mouse.LibraryRow{index}, browser, visible))
    case Some{Mouse.ResultRow{index}}:
      context_for_results(choose_row(Mouse.ResultRow{index}, browser, visible))
    case _:
      (browser, [])

def show_context_decide(items: List<&2, App.ContextItem>, is_open: Bool, point: Mouse.Point, session: Session) -> IO(Outcome):
  match items is_open:
    case Nil{} True{}:
      show_app(App.Closed{}, session)
    case Nil{} False{}:
      IO.pure(Outcome, Continue{session})
    case _ _:
      show_context_if(items, point, session)

def show_context_or_close(items: List<&2, App.ContextItem>, point: Mouse.Point, app: App.Menu, session: Session) -> IO(Outcome):
  show_context_decide(items, App.opened(app), point, session)

def context_pointer_pair(pair: Browser & List<&2, App.ContextItem>, point: Mouse.Point, app: App.Menu, mouse: Mouse.State, session: Session) -> IO(Outcome):
  (updated, items) = pair
  match session:
    case Session{lease, size, at, painted, keys, _, lookup, sound}:
      current : Session = Session{Tty.set_mouse(lease, mouse), size, at, painted, keys, updated, lookup, sound}
      show_context_or_close(items, point, app, current)

def context_pointer(target: Maybe<&2, Mouse.Target>, point: Mouse.Point, app: App.Menu, mouse: Mouse.State, session: Session) -> IO(Outcome):
  match session:
    case Session{_, +size, _, _, _, +browser, _, _}:
      context_pointer_pair(context_for_row(target, browser, Layout.visible_rows(Layout.frame(size))), point, app, mouse, session)

def row_activation(double: Bool, state: Session) -> IO(Outcome):
  match double state:
    case True{} Session{lease, size, at, painted, keys, browser, lookup, sound}:
      navigate_key(Keys.Enter{}, lease, size, at, painted, keys, browser, lookup, sound)
    case False{} _:
      IO.pure(Outcome, Continue{state})

def ranked_row(rank: +Sigma<Bool, _ => Mouse.State>, target: Mouse.Target, state: Session) -> IO(Outcome):
  match rank target state:
    case (double, mouse) Mouse.LibraryRow{index} Session{lease, +size, at, painted, keys, browser, lookup, sound}:
      updated = choose_row(Mouse.LibraryRow{index}, browser, Layout.visible_rows(Layout.frame(size)))
      navigate_key(Keys.Enter{}, Tty.set_mouse(lease, mouse), size, at, painted, keys, updated, lookup, sound)
    case (double, mouse) Mouse.ResultRow{index} Session{lease, +size, at, painted, keys, browser, lookup, sound}:
      updated = choose_row(Mouse.ResultRow{index}, browser, Layout.visible_rows(Layout.frame(size)))
      current : Session = Session{Tty.set_mouse(lease, mouse), size, at, painted, keys, updated, lookup, sound}
      row_activation(double, current)
    case (_, mouse) _ Session{lease, size, at, painted, keys, browser, lookup, sound}:
      IO.pure(Outcome, Continue{Session{Tty.set_mouse(lease, mouse), size, at, painted, keys, browser, lookup, sound}})

def pointer_dispatch(row: Maybe<&2, Mouse.Target>, action: Mouse.Action, mouse: Mouse.State, session: Session) -> IO(Outcome):
  match row session:
    case Some{+target} current:
      do IO<Outcome>:
        now : Nat <- IO.now()
        ranked_row(Mouse.rank_click(mouse, target, now), target, current)
    case None{} Session{lease, +size, at, painted, keys, browser, lookup, sound}:
      do IO<Outcome>:
        result : Browser & (Lookup & Sound) <- pointer_action(action, size, browser, lookup, sound)
        return pointer_out(result, Tty.set_mouse(lease, mouse), size, at, painted, keys)

def app_pointer(+action: Mouse.Action, +app: App.Menu, outside: Bool, mouse: Mouse.State, session: Session) -> IO(Outcome):
  match action outside session:
    case _ True{} Session{lease, size, at, painted, keys, browser, lookup, sound}:
      close_app(app, App.selected_point(app), Session{Tty.set_mouse(lease, mouse), size, at, painted, keys, browser, lookup, sound})
    case Mouse.Click{Mouse.AppMenu{}} _ Session{lease, size, at, painted, keys, browser, lookup, sound}:
      app_action(Mouse.AppMenu{}, app, Session{Tty.set_mouse(lease, mouse), size, at, painted, keys, browser, lookup, sound})
    case Mouse.Click{Mouse.ImportPlaylists{}} _ _:
      app_action(Mouse.ImportPlaylists{}, app, session)
    case Mouse.Click{Mouse.QuitApp{}} _ _:
      app_action(Mouse.QuitApp{}, app, session)
    case Mouse.Click{Mouse.ContextItem{index}} _ _:
      app_action(Mouse.ContextItem{index}, app, session)
    case _ _ _:
      pointer_dispatch(Mouse.row_click(action), action, mouse, session)

def outside_press(event: Mouse.PointerEvent, opened: Bool, regions: List<&2, Mouse.Region>) -> Bool:
  match event opened:
    case Mouse.Release{point} True{}:
      Bool.not(Maybe.is_some(&2, Mouse.Region, Mouse.hit(regions, point)))
    case _ _:
      False{}

def outside_search_click(event: Mouse.PointerEvent, regions: List<&2, Mouse.Region>) -> Bool:
  match event:
    case Mouse.Release{point}:
      Bool.not(Mouse.is_target(Mouse.hit(regions, point), Mouse.Search{}))
    case _:
      False{}

def blur_search(outside: Bool, +browser: Browser) -> Browser:
  match outside browser:
    case True{} Browser{trail, Some{_}, _, menu}:
      Browser{trail, None{}, "", menu}
    case _ _:
      browser

def pointer_routed(reply: Mouse.Response, hovered: Maybe<&2, App.Menu>, modal: Bool, app: App.Menu, outside: Bool, session: Session) -> IO(Outcome):
  match reply hovered modal session:
    case Mouse.Response{mouse, _} Some{next} _ Session{lease, size, at, painted, keys, browser, lookup, sound}:
      show_app(next, Session{Tty.set_mouse(lease, mouse), size, at, painted, keys, browser, lookup, sound})
    case Mouse.Response{mouse, Mouse.ContextClick{target, point}} _ _ _:
      context_pointer(target, point, app, mouse, session)
    case Mouse.Response{mouse, Mouse.ScrollBy{_, _}} _ True{} _:
      pointer_dispatch(None{}, Mouse.NoneTaken{}, mouse, session)
    case Mouse.Response{mouse, action} _ _ _:
      app_pointer(action, app, outside, mouse, session)

def on_pointer(+event: Mouse.PointerEvent, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, +browser: Browser, lookup: Lookup, +sound: Sound) -> IO(Outcome):
  match lease:
    case Tty.Lease{device, saved, input, output, +display}:
      match display:
        case Tty.Display{_, mouse, _, _, _, +app}:
          +bar = player_bar(browser, sound)
          +playing = active_track(sound)
          view = to_view(browser, bar, playing)
          +regions = clickable_regions(size, browser, app, view, Panel.geometry(Layout.frame(size), bar), bar, sound_notice(sound))
          +modal = App.opened(app)
          +reply = Mouse.route(event, Mouse.reconcile(mouse, regions), regions)
          +updated = blur_search(outside_search_click(event, regions), browser)
          pointer_routed(reply, App.hover(event, regions, app), modal, app, outside_press(event, modal, regions),
            Session{Tty.Lease{device, saved, input, output, display}, size, resize_at, painted, keys, updated, lookup, sound})

def input_received(input: Tty.Input, size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, browser: Browser, lookup: Lookup, sound: Sound) -> IO(Outcome):
  match input:
    case Tty.InputFailure{lease, code, cause}:
      IO.pure(Outcome, ExitTui{lease, lookup, sound, code, "Terminal input: " ++ cause})
    case Tty.Input{lease, Keys.Step{state, None{}}}:
      IO.pure(Outcome, Continue{Session{lease, size, resize_at, painted, state, browser, lookup, sound}})
    case Tty.Input{lease, Keys.Step{state, Some{Keys.PaletteReply{reply}}}}:
      IO.pure(Outcome, Continue{Session{Tty.record_reply(lease, reply), size, resize_at, painted, state, browser, lookup, sound}})
    case Tty.Input{lease, Keys.Step{state, Some{Keys.GraphicsReply{reply}}}}:
      IO.pure(Outcome, Continue{Session{Tty.record_graphics(lease, reply), size, resize_at, painted, state, browser, lookup, sound}})
    case Tty.Input{lease, Keys.Step{state, Some{Keys.Pointer{event}}}}:
      on_pointer(event, lease, size, resize_at, painted, state, browser, lookup, sound)
    case Tty.Input{lease, Keys.Step{state, Some{key}}}:
      keyboard(key, lease, size, resize_at, painted, state, browser, lookup, sound)

def read_next(session: Session) -> IO(Outcome):
  match session:
    case Session{lease, size, resize_at, painted, state, browser, lookup, sound}:
      do IO<Outcome>:
        got : Tty.Input <- Tty.read(lease, state)
        input_received(got, size, resize_at, painted, browser, lookup, sound)

def write_result(reply: File & Result<&1, &1, U32 & String, Unit>, device: String, saved: String, input: Tty.InputQueue, backgrounds: Tty.Display, size: Layout.Viewport, resize_at: Nat, frame: Frame.Painted, keys: Keys.State, browser: Browser, lookup: Lookup, sound: Sound) -> IO(Outcome):
  match reply:
    case (output, Done{_}):
      read_next(Session{Tty.Lease{device, saved, input, output, backgrounds}, size, resize_at, Some{frame}, keys, browser, lookup, sound})
    case (output, Fail{(code, cause)}):
      IO.pure(Outcome, ExitTui{Tty.Lease{device, saved, input, output, backgrounds}, lookup, sound, code, "Terminal output: " ++ cause})

def draw_text(empty: Bool, text: String, frame: Frame.Painted, session: Session) -> IO(Outcome):
  match empty session:
    case True{} current:
      read_next(current)
    case False{} Session{Tty.Lease{device, saved, input, output, backgrounds}, size, resize_at, _, keys, browser, lookup, sound}:
      do IO<Outcome>:
        written : File & Result<&1, &1, U32 & String, Unit> <- File.write(output, text)
        write_result(written, device, saved, input, backgrounds, size, resize_at, frame, keys, browser, lookup, sound)

def draw_frame(+frame: Frame.Painted, previous: Maybe<&2, Frame.Painted>, before: String, after: String, session: Session) -> IO(Outcome):
  +text = before ++ Frame.paint(previous, frame) ++ after
  draw_text(String.is_empty(text), text, frame, session)

def draw_with_pointer(update: +Sigma<String, _ => Tty.Display>, frame: Frame.Painted, erase: String, draw: String, current: Session) -> IO(Outcome):
  match update current:
    case (pointer, display) Session{Tty.Lease{device, saved, input, output, _}, size, resize_at, +painted, keys, browser, lookup, sound}:
      draw_frame(frame, painted, pointer ++ erase, draw, Session{Tty.Lease{device, saved, input, output, display}, size, resize_at, painted, keys, browser, lookup, sound})

def draw_overlay(update: Covers.Update, place: Artwork.Slot, view: View.View, item: Maybe<&2, Catalog.Entry>, geo: Panel.Geometry, +regions: List<&2, Mouse.Region>, now: Nat, current: Session) -> IO(Outcome):
  match update place current:
    case Covers.Update{+next, image, player_image, erase, draw} Artwork.Slot{_, _, _, cover_rows, _} Session{Tty.Lease{device, saved, input, output, Tty.Display{Tty.Backgrounds{+black, +default_bg}, +mouse, +supported, +sent, _, +app}}, +size, resize_at, painted, keys, browser, lookup, +sound}:
      +display : Tty.Display = Tty.Display{Tty.Backgrounds{black, default_bg}, mouse, supported, sent, next, app}
      +background = View.dim_background(black, default_bg)
      frame = App.paint(app, View.render(size, view, background, geo, mouse, regions, sound_notice(sound), now, View.Details{item, cover_rows, image, background, player_image}))
      draw_with_pointer(Tty.pointer_change(display, regions), frame, erase, draw ++ App.render(app), Session{Tty.Lease{device, saved, input, output, display}, size, resize_at, painted, keys, browser, lookup, sound})

def lookup_selected_cover(browser: Browser) -> Bool:
  match browser:
    case Browser{History.Trail{_, History.Page{History.RecentPage{}, _}, _}, _, _, _}:
      False{}
    case _:
      True{}

def draw_view(lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, +painted: Maybe<&2, Frame.Painted>, keys: Keys.State, +browser: Browser, lookup: Lookup, +sound: Sound, +now: Nat) -> IO(Outcome):
  match lease:
    case Tty.Lease{device, saved, input, output, Tty.Display{backgrounds, old_mouse, pointer_supported, sent, +art, +app}}:
      do IO<Outcome>:
        +layout : Layout.Frame = Layout.frame(size)
        +bar : Panel.Bar = player_bar(browser, sound)
        +playing : Maybe<&2, Music.TrackId> = active_track(sound)
        +geo : Panel.Geometry = Panel.geometry(layout, bar)
        +view : View.View = to_view(browser, bar, playing)
        +regions : List<&2, Mouse.Region> = clickable_regions(size, browser, app, view, geo, bar, sound_notice(sound))
        +mouse : Mouse.State = Mouse.reconcile(old_mouse, regions)
        +item : Maybe<&2, Catalog.Entry> = View.selected_entry(view)
        +place : Artwork.Slot = Artwork.slot(layout)

        detail : Artwork.Box = View.artwork_box(place, item, lookup_selected_cover(browser))
        cover : Artwork.Box = Panel.cover_box(geo, bar)
        update : Covers.Update <- CoverLoader.update(art, Bool.not(Frame.same_viewport(painted, size)), detail, cover, now)
        display : Tty.Display = Tty.Display{backgrounds, mouse, pointer_supported, sent, art, app}
        draw_overlay(update, place, view, item, geo, regions, now, Session{Tty.Lease{device, saved, input, output, display}, size, resize_at, painted, keys, browser, lookup, sound})

def fill_visible(+browser: Browser, lookup: Lookup, layout: Layout.Frame, usable: Bool, visible: Nat) -> IO(Browser & Lookup):
  match browser layout:
    case Browser{_, _, _, menu} Layout.Frame{_, _, Layout.Columns{left, _, _}, _}:
      +show_results = Bool.not(Layout.library_in_list(left, Menu.focused(menu)))
      request_more(usable && show_results && Bool.not(busy(browser)), browser, lookup, visible, False{})

def draw_browser(pair: Browser & Lookup, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, sound: Sound, now: Nat) -> IO(Outcome):
  (browser, lookup) = pair
  draw_view(lease, size, resize_at, painted, keys, browser, lookup, sound, now)

def pulse_draw(pair: Browser & Lookup, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, sound: Sound, now: Nat) -> IO(Outcome):
  (page, provider) = pair
  do IO<Outcome>:
    +layout : Layout.Frame = Layout.frame(size)
    +visible : Nat = Layout.visible_rows(layout)
    filled : Browser & Lookup <- fill_visible(clamp_lists(page, visible), provider, layout, Layout.usable(size), visible)
    draw_browser(filled, lease, size, resize_at, painted, keys, sound, now)

def pulse(lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, browser: Browser, lookup: Lookup, sound: Sound, now: Nat) -> IO(Outcome):
  match lease:
    case Tty.Lease{device, saved, input, output, +display}:
      do IO<Outcome>:
        page : Browser & Lookup <- search_poll(browser, lookup)
        audio : Sound <- sound_poll(sound)
        pulse_draw(page, Tty.Lease{device, saved, input, output, display}, Tty.fit_size(display, size), resize_at, painted, keys, audio, now)

def fit_app(usable: Bool, lease: Tty.Lease) -> Tty.Lease:
  match usable:
    case True{}:
      lease
    case False{}:
      Tty.set_app_menu(lease, App.Closed{})

def resized(result: Result<&2, &2, String, Layout.Viewport>, lease: Tty.Lease, +now: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, browser: Browser, lookup: Lookup, sound: Sound) -> IO(Outcome):
  match result:
    case Done{+size}:
      pulse(fit_app(Layout.usable(size), lease), size, Nat.add(now, 250n), painted, keys, browser, lookup, sound, now)
    case Fail{cause}:
      IO.pure(Outcome, ExitTui{lease, lookup, sound, 1, cause})

def tick(due: Bool, now: Nat, session: Session) -> IO(Outcome):
  match due session:
    case True{} Session{Tty.Lease{+device, saved, input, output, backgrounds}, _, _, painted, keys, browser, lookup, sound}:
      do IO<Outcome>:
        result : Result<&2, &2, String, Layout.Viewport> <- Tty.size(device)
        resized(result, Tty.Lease{device, saved, input, output, backgrounds}, now, painted, keys, browser, lookup, sound)
    case False{} Session{lease, size, deadline, painted, keys, browser, lookup, sound}:
      pulse(lease, size, deadline, painted, keys, browser, lookup, sound, now)

def deadline(session: Session) -> Nat & Session:
  match session:
    case Session{lease, size, +at, painted, keys, browser, lookup, sound}:
      (at, Session{lease, size, at, painted, keys, browser, lookup, sound})

def tick_due(pair: Nat & Session, +now: Nat) -> IO(Outcome):
  (at, current) = pair
  tick(Nat.is_le(at, now), now, current)

def finish(result: Result<&2, &2, String, Unit>, code: U32, cause: String) -> IO(Unit):
  match result code:
    case Done{_} 0:
      IO.pure(Unit, Unit{})
    case Done{_} 130:
      IO.die(Unit, 130, cause)
    case Done{_} status:
      Errors.die(Unit, "fullscreen terminal", status, cause)
    case Fail{cleanup} _:
      Errors.die(Unit, "fullscreen cleanup", 1, cause ++ " " ++ cleanup)

def close(lease: Tty.Lease, lookup: Lookup, sound: Sound, code: U32, cause: String) -> IO(Unit):
  match lookup sound:
    case Lookup{_, _, replies} Sound{_, worker, _, _, _, _, _}:
      do IO<Unit>:
        done : Result<&2, &2, String, Unit> <- Tty.release(lease)
        release_worker(worker)
        Chan.close(SearchReply, replies)
        finish(done, code, cause)

def loop(fuel: Nat, outcome: Outcome) -> IO(Unit):
  match fuel outcome:
    case _ ExitTui{lease, lookup, sound, code, cause}:
      close(lease, lookup, sound, code, cause)
    case 0n Continue{Session{lease, _, _, _, _, _, lookup, sound}}:
      close(lease, lookup, sound, 1, "Terminal event limit reached.")
    case 1n+left Continue{session}:
      do IO<Unit>:
        now : Nat <- IO.now()
        next : Outcome <- tick_due(deadline(session), now)
        loop(left, next)

def start(open: Result<&2, &1, String, Tty.Lease>, menu: Menu.Menu) -> IO(Unit):
  match open:
    case Fail{cause}:
      Errors.die(Unit, "fullscreen startup", 1, cause)
    case Done{lease}:
      do IO<Unit>:
        replies : Chan(SearchReply) <- Chan.new(SearchReply, 1)
        sound : Sound = Sound{Playback.State{0n, Playback.Idle{}}, None{}, TrackView{None{}, 0, 0, None{}, None{}, ""}, Controls.Queue{[], 0n}, None{}, Playback.Settings{False{}, 70}, 70}
        loop(10000000n, Continue{Session{lease, Layout.viewport(0n, 0n), 0n, None{}, Keys.Ground{}, Browser{History.initial(), None{}, "", menu}, Lookup{None{}, Catalog.IdleSearch{0n}, replies}, sound}})

def loaded(result: Result<&2, &2, String, Library.Library>, directory: String) -> IO(Unit):
  match result:
    case Fail{cause}:
      Errors.die(Unit, "library startup", 1, "Library: " ++ cause)
    case Done{db}:
      do IO<Unit>:
        Cache.prepare_artwork()
        input : File <- TerminalIO.open_stream("/dev/stdin", "r", "input")
        output : File <- TerminalIO.open_stream("/dev/stdout", "a", "output")
        lease : Result<&2, &1, String, Tty.Lease> <- Tty.acquire(input, output)
        start(lease, Menu.init(directory, db))

def open_directory(result: Result<&2, &2, String, String>) -> IO(Unit):
  match result:
    case Fail{cause}:
      Errors.die(Unit, "library startup", 1, cause)
    case Done{+dir}:
      do IO<Unit>:
        db : Result<&2, &2, String, Library.Library> <- Store.load(dir)
        loaded(db, dir)

def run() -> IO(Unit):
  do IO<Unit>:
    directory : Result<&2, &2, String, String> <- Store.directory()
    open_directory(directory)
