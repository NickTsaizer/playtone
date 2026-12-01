import Base
import ./app_menu.bend as App
import ./catalog.bend as Catalog
import ./controls.bend as Controls
import ./errors.bend as Errors
import ./frame.bend as Frame
import ./history.bend as History
import ./keys.bend as Keys
import ./layout.bend as Layout
import ./result_rows.bend as ResultRows
import ./library.bend as Library
import ./library_menu.bend as Menu
import ./application/library_service.bend as LibraryService
import ./mouse.bend as Mouse
import ./played_cache.bend as Cache
import ./playback.bend as Playback
import ./application/playback_coordinator.bend as PlaybackCoordinator
import ./presentation/tui/state.bend as TuiState
import ./presentation/tui/draw_runtime.bend as TuiDraw
import ./presentation/tui/draw_prepare.bend as TuiPrepare
import ./presentation/tui/render_types.bend as Render
import ./presentation/tui/context_menu.bend as ContextMenu
import ./player_panel.bend as Panel
import ./recommendations.bend as Recommendations
import ./application/radio_coordinator.bend as RadioCoordinator
import ./application/catalog_service.bend as CatalogService
import ./track_group.bend as Groups
import ./selection.bend as Selection
import ./terminal.bend as Terminal
import ./terminal_io.bend as TerminalIO
import ./tty_session.bend as Tty
import ./presentation/tui/view_model.bend as ViewModel
import ./ytmusic.bend as Music

def apply_search(found: Catalog.Search, ticket: Nat, +browser: TuiState.Browser) -> TuiState.Browser:
  match browser:
    case TuiState.Browser{trail, draft, notice, menu}:
      TuiState.Browser{History.resolve(trail, ticket, found), draft, notice, menu}

def log_menu(reply: Menu.Reply) -> IO(Unit):
  match reply:
    case Menu.Reply{_, _, cause, Some{area}}:
      Errors.write_error_log(area, cause)
    case _:
      IO.pure(Unit, Unit{})

def copied_browser(answer: Menu.Reply, trail: History.Trail, draft: Maybe<&2, String>) -> TuiState.Browser:
  match answer:
    case Menu.Reply{menu, _, notice, _}:
      TuiState.Browser{trail, draft, notice, menu}

def apply_copy(result: Result<&2, &2, String, List<&2, Music.Track>>, title: String, browser: TuiState.Browser) -> IO(TuiState.Browser):
  match browser:
    case TuiState.Browser{trail, draft, _, menu}:
      do IO<TuiState.Browser>:
        +answer : Menu.Reply <- Menu.save_copy(result, title, menu)
        log_menu(answer)
        return copied_browser(answer, trail, draft)

def apply_catalog_reply(reply: Maybe<&2, CatalogService.Reply>, browser: TuiState.Browser, state: CatalogService.State) -> IO(TuiState.Browser & CatalogService.State):
  match reply:
    case Some{CatalogService.CatalogResult{ticket, _, found}}:
      IO.pure(TuiState.Browser & CatalogService.State, (apply_search(found, ticket, browser), state))
    case Some{CatalogService.CopyResult{_, _, title, result}}:
      do IO<TuiState.Browser & CatalogService.State>:
        updated : TuiState.Browser <- apply_copy(result, title, browser)
        return (updated, state)
    case None{}:
      IO.pure(TuiState.Browser & CatalogService.State, (browser, state))

def catalog_polled(pair: CatalogService.State & Maybe<&2, CatalogService.Reply>, browser: TuiState.Browser) -> IO(TuiState.Browser & CatalogService.State):
  match pair:
    case (next, found):
      apply_catalog_reply(found, browser, next)

def search_poll(browser: TuiState.Browser, +lookup: CatalogService.State) -> IO(TuiState.Browser & CatalogService.State):
  do IO<TuiState.Browser & CatalogService.State>:
    pair : CatalogService.State & Maybe<&2, CatalogService.Reply> <- CatalogService.poll(lookup)
    catalog_polled(pair, browser)

def start_catalog(job: CatalogService.Job, ticket: Nat, browser: TuiState.Browser, lookup: CatalogService.State) -> IO(TuiState.Browser & CatalogService.State):
  do IO<TuiState.Browser & CatalogService.State>:
    next : CatalogService.State <- CatalogService.start(ticket, job, lookup)
    return (browser, next)

def apply_submitted(pair: CatalogService.State & Maybe<&2, Nat>, location: History.Location, browser: TuiState.Browser) -> IO(TuiState.Browser & CatalogService.State):
  match pair:
    case (next, Some{ticket}):
      match browser:
        case TuiState.Browser{trail, _, _, menu}:
          IO.pure(TuiState.Browser & CatalogService.State,
            (TuiState.Browser{History.push(trail, History.Page{location, History.Awaiting{ticket}}), None{}, "", menu}, next))
    case (next, None{}):
      match browser:
        case TuiState.Browser{trail, draft, _, menu}:
          IO.pure(TuiState.Browser & CatalogService.State,
            (TuiState.Browser{trail, draft, "Catalog request already running.", menu}, next))

def submit_catalog(job: CatalogService.Job, location: History.Location, browser: TuiState.Browser, lookup: CatalogService.State) -> IO(TuiState.Browser & CatalogService.State):
  do IO<TuiState.Browser & CatalogService.State>:
    pair : CatalogService.State & Maybe<&2, Nat> <- CatalogService.submit(job, lookup)
    apply_submitted(pair, location, browser)

def launch_more(staged: Maybe<&2, History.Staged>, ticket: Nat, +browser: TuiState.Browser, lookup: CatalogService.State) -> IO(TuiState.Browser & CatalogService.State):
  match staged browser:
    case Some{History.Staged{History.MoreRequest{Some{+next}, _, _, _}, trail}} TuiState.Browser{_, draft, _, menu}:
      start_catalog(CatalogService.BrowseJob{Catalog.ContinuePlaylist{next}}, ticket, TuiState.Browser{trail, draft, "", menu}, lookup)
    case Some{History.Staged{History.MoreRequest{None{}, +sources, +blocked, _}, trail}} TuiState.Browser{_, draft, _, menu}:
      start_catalog(CatalogService.RadioMoreJob{sources, blocked}, ticket, TuiState.Browser{trail, draft, "", menu}, lookup)
    case _ _:
      IO.pure(TuiState.Browser & CatalogService.State, (browser, lookup))

def request_more_ticket(ticket: Maybe<&2, Nat>, +browser: TuiState.Browser, lookup: CatalogService.State, visible: Nat, toward_end: Bool) -> IO(TuiState.Browser & CatalogService.State):
  match ticket browser:
    case Some{+generation} TuiState.Browser{trail, _, _, _}:
      launch_more(History.request_more(trail, generation, visible, toward_end), generation, browser, lookup)
    case _ _:
      IO.pure(TuiState.Browser & CatalogService.State, (browser, lookup))

def request_more(allowed: Bool, +browser: TuiState.Browser, +lookup: CatalogService.State, visible: Nat, toward_end: Bool) -> IO(TuiState.Browser & CatalogService.State):
  match allowed:
    case True{}:
      +ticket : Maybe<&2, Nat> = CatalogService.next_ticket(lookup)
      request_more_ticket(ticket, browser, lookup, visible, toward_end)
    case False{}:
      IO.pure(TuiState.Browser & CatalogService.State, (browser, lookup))

def search_submit(empty: Bool, +query: String, trail: History.Trail, lookup: CatalogService.State, menu: Menu.Menu) -> IO(TuiState.Browser & CatalogService.State):
  match empty:
    case True{}:
      IO.pure(TuiState.Browser & CatalogService.State, (TuiState.Browser{trail, Some{query}, "Type a search query.", menu}, lookup))
    case False{}:
      submit_catalog(CatalogService.SearchJob{query}, History.SearchPage{query}, TuiState.Browser{trail, Some{query}, "", menu}, lookup)

def display(+trail: History.Trail, menu: Menu.Menu) -> History.Page:
  History.materialize(History.current(trail), Menu.database(menu))

def current_page(browser: TuiState.Browser) -> History.Page:
  match browser:
    case TuiState.Browser{trail, _, _, menu}:
      display(trail, menu)

def queue_of(page: History.Page) -> Controls.Queue:
  match page:
    case History.Page{_, History.Found{items, index, _, _, _}}:
      Controls.capture(items, index)
    case _:
      Controls.Queue{[], 0n}

def radio_state_for_lookup(page: History.Page, lookup: CatalogService.State) -> Maybe<&2, RadioCoordinator.State>:
  RadioCoordinator.state_of(page, CatalogService.address_family(lookup))

def clamp_lists(browser: TuiState.Browser, +visible: Nat) -> TuiState.Browser:
  match browser:
    case TuiState.Browser{trail, draft, notice, +menu}:
      TuiState.Browser{History.position(trail, Menu.database(menu), History.ClampList{}, visible), draft, notice, Menu.clamp(menu, visible)}

def add_query(full: Bool, +query: String, char: Char) -> String:
  match full:
    case True{}:
      query
    case False{}:
      query ++ SCon{char, ""}

def edit_key(key: Keys.Key, +query: String, trail: History.Trail, notice: String, lookup: CatalogService.State, menu: Menu.Menu) -> IO(TuiState.Browser & CatalogService.State):
  match key:
    case Keys.Enter{}:
      +clean = String.trim(query)
      search_submit(String.is_empty(clean), clean, trail, lookup, menu)
    case Keys.Escape{}:
      IO.pure(TuiState.Browser & CatalogService.State, (TuiState.Browser{trail, None{}, "", menu}, lookup))
    case Keys.Erase{}:
      IO.pure(TuiState.Browser & CatalogService.State, (TuiState.Browser{trail, Some{String.take(query, Nat.sub(String.length(query), 1n))}, "", menu}, lookup))
    case Keys.Character{char}:
      IO.pure(TuiState.Browser & CatalogService.State, (TuiState.Browser{trail, Some{add_query(Nat.is_le(200n, String.length(query)), query, char)}, "", menu}, lookup))
    case _:
      IO.pure(TuiState.Browser & CatalogService.State, (TuiState.Browser{trail, Some{query}, notice, menu}, lookup))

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

def after_edit(pair: TuiState.Browser & CatalogService.State, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, sound: PlaybackCoordinator.Sound) -> TuiState.Outcome:
  (updated, provider) = pair
  TuiState.Continue{TuiState.Session{lease, size, resize_at, painted, keys, updated, provider, sound}}

def activation(action: Catalog.Action, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, +browser: TuiState.Browser, +lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match action:
    case Catalog.NoAction{}:
      IO.pure(TuiState.Outcome, TuiState.Continue{TuiState.Session{lease, size, resize_at, painted, keys, browser, lookup, sound}})
    case Catalog.PlaySong{track}:
      do IO<TuiState.Outcome>:
        +page : History.Page = current_page(browser)
        queue : Controls.Queue = queue_of(page)
        radio : Maybe<&2, RadioCoordinator.State> = radio_state_for_lookup(page, lookup)
        radio_handle : Maybe<&2, RadioCoordinator.Handle> <- RadioCoordinator.store_state(radio)
        changed : PlaybackCoordinator.Sound <- PlaybackCoordinator.sound_request(PlaybackCoordinator.PlayRequest{track, queue, 0, False{}, None{}}, PlaybackCoordinator.sound_with_radio(sound, radio_handle))
        return TuiState.Continue{TuiState.Session{lease, size, resize_at, painted, keys, browser, lookup, changed}}
    case Catalog.OpenPage{title, request}:
      do IO<TuiState.Outcome>:
        updated : TuiState.Browser & CatalogService.State <- submit_catalog(CatalogService.BrowseJob{request}, History.BrowsePage{title}, browser, lookup)
        return after_edit(updated, lease, size, resize_at, painted, keys, sound)

def open_local(trail: History.Trail, target: Maybe<&2, Library.Target>) -> History.Trail:
  match target:
    case Some{value}:
      History.push(trail, History.Page{History.LocalPage{value}, History.LocalRows{0n, 0n}})
    case None{}:
      trail

def local_reply(reply: Menu.Reply, trail: History.Trail, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> TuiState.Outcome:
  match reply:
    case Menu.Reply{next, opened, notice, _}:
      TuiState.Continue{TuiState.Session{lease, size, resize_at, painted, keys, TuiState.Browser{open_local(trail, opened), None{}, notice, next}, lookup, sound}}

def recent_content(result: Result<&2, &2, String, List<&2, Music.Track>>) -> History.Content:
  match result:
    case Done{tracks}:
      History.Found{History.songs(tracks), 0n, 0n, "", History.Exhausted{}}
    case Fail{cause}:
      History.Rejected{"History: " ++ cause}

def open_menu(+reply: Menu.Reply, trail: History.Trail, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match reply:
    case Menu.Reply{menu, Some{Library.RecentlyPlayed{}}, _, _}:
      do IO<TuiState.Outcome>:
        entries : Result<&2, &2, String, List<&2, Music.Track>> <- Cache.recent()
        page : History.Page = History.Page{History.RecentPage{}, recent_content(entries)}
        return local_reply(Menu.Reply{menu, None{}, "", None{}}, History.push(trail, page), lease, size, resize_at, painted, keys, lookup, sound)
    case Menu.Reply{menu, Some{Library.Artist{Library.FavoriteArtist{id, title}}}, _, _}:
      do IO<TuiState.Outcome>:
        updated : TuiState.Browser & CatalogService.State <- submit_catalog(CatalogService.BrowseJob{Catalog.BrowseArtist{Catalog.ArtistId{id}}}, History.BrowsePage{""}, TuiState.Browser{trail, None{}, "", menu}, lookup)
        return after_edit(updated, lease, size, resize_at, painted, keys, sound)
    case _:
      IO.pure(TuiState.Outcome, local_reply(reply, trail, lease, size, resize_at, painted, keys, lookup, sound))

def show_app_state(changed: Bool & Tty.Lease, size: Layout.Viewport, at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, browser: TuiState.Browser, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match changed:
    case (repaint, lease):
      +next_painted = Bool.pick(Maybe<&2, Frame.Painted>, repaint, None{}, painted)
      IO.pure(TuiState.Outcome, TuiState.Continue{TuiState.Session{lease, size, at, next_painted, keys, browser, lookup, sound}})

def show_app(app: App.Menu, session: TuiState.Session) -> IO(TuiState.Outcome):
  match session:
    case TuiState.Session{lease, size, at, painted, keys, browser, lookup, sound}:
      changed : Bool & Tty.Lease = Tty.set_app_menu_with_status(lease, app)
      show_app_state(changed, size, at, painted, keys, browser, lookup, sound)

def only_song(item: Maybe<&2, Catalog.Entry>) -> Maybe<&2, Music.Track>:
  match item:
    case Some{Catalog.Song{track}}:
      Some{track}
    case _:
      None{}

def selected_context_items(library_focus: Bool, browser: TuiState.Browser) -> List<&2, App.ContextItem>:
  match browser:
    case TuiState.Browser{+trail, None{}, _, +menu}:
      +page = display(trail, menu)
      +db = Menu.database(menu)
      Bool.pick(List<&2, App.ContextItem>, library_focus,
        ContextMenu.library_context_items(menu),
        ContextMenu.result_context_items(page, db))
    case _:
      []

def context_overlay(items: List<&2, App.ContextItem>, point: Mouse.Point, size: Layout.Viewport, session: TuiState.Session) -> IO(TuiState.Outcome):
  match size:
    case Layout.Viewport{width, height, _}:
      show_app(App.open_context(items, point, width, height), session)

def show_context_if(items: List<&2, App.ContextItem>, point: Mouse.Point, session: TuiState.Session) -> IO(TuiState.Outcome):
  match items:
    case Nil{}:
      IO.pure(TuiState.Outcome, TuiState.Continue{session})
    case _:
      match session:
        case TuiState.Session{_, +size, _, _, _, _, _, _}:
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

def keyboard_context_point(library_focus: Bool, browser: TuiState.Browser, size: Layout.Viewport) -> Mouse.Point:
  match library_focus browser:
    case True{} TuiState.Browser{_, _, _, +menu}:
      snapshot = Menu.snapshot(menu)
      +last = Layout.visible_rows(Layout.frame(size))
      +row = Maybe.default(&2, Nat, Menu.row_on_index(last, last, menu_selected(menu), snapshot), 0n)
      Mouse.Point{2n, Nat.add(2n, row)}
    case False{} TuiState.Browser{+trail, _, _, +menu}:
      +row = page_text_row(display(trail, menu))
      Mouse.Point{2n, Nat.add(2n, row)}

def keyboard_context(+library_focus: Bool, session: TuiState.Session) -> IO(TuiState.Outcome):
  match session:
    case TuiState.Session{_, +size, _, _, _, +browser, _, _}:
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
    case App.Recommendation{_, _, _, _}:
      Menu.key_press(Keys.Escape{}, menu, visible)

def confirmation_items(id: U32) -> List<&2, App.ContextItem>:
  [App.ContextItem{"Yes, I'm sure", App.ConfirmDeletePlaylist{id}}, App.ContextItem{"Cancel", App.CancelDeletePlaylist{}}]

def show_delete_confirmation(id: U32, point: Mouse.Point, session: TuiState.Session) -> IO(TuiState.Outcome):
  match session:
    case TuiState.Session{lease, +size, at, painted, keys, browser, lookup, sound}:
      match size:
        case Layout.Viewport{width, height, _}:
          +app = App.open_context(confirmation_items(id), point, width, height)
          show_app(app, TuiState.Session{lease, size, at, painted, keys, browser, lookup, sound})

def menu_key_confirmation(confirmation: Maybe<&2, U32>, +next_menu: Menu.Menu, reply: Menu.Reply, trail: History.Trail, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match confirmation:
    case Some{id}:
      browser : TuiState.Browser = TuiState.Browser{trail, None{}, "", next_menu}
      point : Mouse.Point = library_context_point(next_menu, size)
      show_delete_confirmation(id, point, TuiState.Session{lease, size, resize_at, painted, keys, browser, lookup, sound})
    case None{}:
      open_menu(reply, trail, lease, size, resize_at, painted, keys, lookup, sound)

def menu_key_reply(reply: Menu.Reply, trail: History.Trail, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match reply:
    case Menu.Reply{+next_menu, _, _, _}:
      menu_key_confirmation(Menu.delete_confirmation(next_menu), next_menu, reply, trail, lease, size, resize_at, painted, keys, lookup, sound)

def on_menu_key(key: Keys.Key, menu: Menu.Menu, trail: History.Trail, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  do IO<TuiState.Outcome>:
    +reply : Menu.Reply <- Menu.key_press(key, menu, Layout.visible_rows(Layout.frame(size)))
    log_menu(reply)
    menu_key_reply(reply, trail, lease, size, resize_at, painted, keys, lookup, sound)

def delete_context_result(confirmation: Maybe<&2, U32>, +next_menu: Menu.Menu, reply: Menu.Reply, point: Mouse.Point,
    trail: History.Trail, draft: Maybe<&2, String>, lease: Tty.Lease, +size: Layout.Viewport, at: Nat,
    painted: Maybe<&2, Frame.Painted>, keys: Keys.State, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match confirmation:
    case Some{id}:
      show_delete_confirmation(id, point, TuiState.Session{lease, size, at, painted, keys, TuiState.Browser{trail, draft, "", next_menu}, lookup, sound})
    case None{}:
      IO.pure(TuiState.Outcome, local_reply(reply, trail, Tty.set_app_menu(lease, App.Closed{}), size, at, None{}, keys, lookup, sound))

def delete_context_reply(reply: Menu.Reply, point: Mouse.Point, trail: History.Trail, draft: Maybe<&2, String>,
    lease: Tty.Lease, +size: Layout.Viewport, at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State,
    lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match reply:
    case Menu.Reply{+next_menu, _, _, _}:
      delete_context_result(Menu.delete_confirmation(next_menu), next_menu, reply, point, trail, draft, lease, size, at, painted, keys, lookup, sound)

def launch_recommendation(mode: Nat, +group: Groups.TrackGroup, artist_id: String, title: String, session: TuiState.Session) -> IO(TuiState.Outcome):
  match session:
    case TuiState.Session{lease, +size, at, painted, keys, TuiState.Browser{trail, _, _, menu}, lookup, sound}:
      do IO<TuiState.Outcome>:
        updated : TuiState.Browser & CatalogService.State <- submit_catalog(CatalogService.RecommendationJob{mode, group, artist_id, title}, History.BrowsePage{"Recommendations"},
          TuiState.Browser{trail, None{}, "Loading recommendations...", menu}, lookup)
        return after_edit(updated, Tty.set_app_menu(lease, App.Closed{}), size, at, painted, keys, sound)

def run_context_action(found: Maybe<&2, App.ContextCommand>, point: Mouse.Point, session: TuiState.Session) -> IO(TuiState.Outcome):
  match found session:
    case Some{App.Recommendation{mode, +group, artist_id, +title}} _:
      launch_recommendation(mode, group, artist_id, title, session)
    case Some{App.DeletePlaylist{}} TuiState.Session{lease, +size, at, painted, keys, TuiState.Browser{trail, draft, _, +menu}, lookup, sound}:
      do IO<TuiState.Outcome>:
        +reply : Menu.Reply <- Menu.key_press(Keys.Character{'d'}, menu, Layout.visible_rows(Layout.frame(size)))
        log_menu(reply)
        delete_context_reply(reply, point, trail, draft, lease, size, at, painted, keys, lookup, sound)
    case Some{command} TuiState.Session{lease, +size, at, painted, keys, TuiState.Browser{trail, _, _, menu}, lookup, sound}:
      do IO<TuiState.Outcome>:
        +reply : Menu.Reply <- context_command_reply(command, menu, Layout.visible_rows(Layout.frame(size)))
        log_menu(reply)
        +next_painted : Maybe<&2, Frame.Painted> = None{}
        return local_reply(reply, trail, Tty.set_app_menu(lease, App.Closed{}), size, at, next_painted, keys, lookup, sound)
    case None{} _:
      IO.pure(TuiState.Outcome, TuiState.Continue{session})

def close_app_state(confirming: Bool, app: App.Menu, point: Mouse.Point, session: TuiState.Session) -> IO(TuiState.Outcome):
  match confirming:
    case True{}:
      run_context_action(Some{App.CancelDeletePlaylist{}}, point, session)
    case False{}:
      show_app(App.Closed{}, session)

def close_app(+app: App.Menu, point: Mouse.Point, session: TuiState.Session) -> IO(TuiState.Outcome):
  close_app_state(App.is_delete_confirmation(app), app, point, session)

def toggle_app_state(confirming: Bool, +app: App.Menu, session: TuiState.Session) -> IO(TuiState.Outcome):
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

def copy_submitted(pair: CatalogService.State & Maybe<&2, Nat>, browser: TuiState.Browser) -> TuiState.Browser & CatalogService.State:
  match pair:
    case (next, Some{_}):
      match browser:
        case TuiState.Browser{trail, draft, _, menu}:
          (TuiState.Browser{trail, draft, "Saving playlist...", menu}, next)
    case (next, None{}):
      match browser:
        case TuiState.Browser{trail, draft, _, menu}:
          (TuiState.Browser{trail, draft, "Catalog request already running.", menu}, next)

def start_copy(id: Catalog.PlaylistId, title: String, browser: TuiState.Browser, lookup: CatalogService.State) -> IO(TuiState.Browser & CatalogService.State):
  do IO<TuiState.Browser & CatalogService.State>:
    pair : CatalogService.State & Maybe<&2, Nat> <- CatalogService.submit(CatalogService.CopyJob{id, title}, lookup)
    return copy_submitted(pair, browser)

def edited(reply: Menu.Reply, trail: History.Trail, lookup: CatalogService.State) -> TuiState.Browser & CatalogService.State:
  match reply:
    case Menu.Reply{menu, opened, notice, _}:
      (TuiState.Browser{open_local(trail, opened), None{}, notice, menu}, lookup)

def edit_entry(+key: Keys.Key, location: History.Location, entry: Maybe<&2, Catalog.Entry>, trail: History.Trail, +menu: Menu.Menu, +lookup: CatalogService.State) -> IO(TuiState.Browser & CatalogService.State):
  match key location entry lookup:
    case Keys.Character{'l'} History.SearchPage{_} Some{Catalog.Playlist{id, title, _, _}} _:
      start_copy(id, title, TuiState.Browser{trail, None{}, "", menu}, lookup)
    case Keys.Character{'l'} _ Some{Catalog.Artist{Catalog.ArtistId{id}, title, _, _}} _:
      do IO<TuiState.Browser & CatalogService.State>:
        +reply : Menu.Reply <- Menu.toggle_favorite_artist(Library.FavoriteArtist{id, title}, menu)
        log_menu(reply)
        return edited(reply, trail, lookup)
    case _ _ _ _:
      do IO<TuiState.Browser & CatalogService.State>:
        +reply : Menu.Reply <- Menu.edit_track(key, only_song(entry), active_local(location), menu)
        log_menu(reply)
        return edited(reply, trail, lookup)

def edit_selection(page: History.Page, key: Keys.Key, trail: History.Trail, menu: Menu.Menu, lookup: CatalogService.State) -> IO(TuiState.Browser & CatalogService.State):
  match page:
    case History.Page{+location, content}:
      edit_entry(key, location, History.selected(History.Page{location, content}), trail, menu, lookup)

def track_or_nav(edit: Bool, +key: Keys.Key, +menu: Menu.Menu, +trail: History.Trail, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match edit:
    case True{}:
      do IO<TuiState.Outcome>:
        result : TuiState.Browser & CatalogService.State <- edit_selection(display(trail, menu), key, trail, menu, lookup)
        return after_edit(result, lease, size, resize_at, painted, keys, sound)
    case False{}:
      do IO<TuiState.Outcome>:
        +visible : Nat = Layout.visible_rows(Layout.frame(size))
        updated : History.Trail = navigate(Selection.moves(key), key, trail, visible, menu)
        next : TuiState.Browser & CatalogService.State <- request_more(Layout.usable(size) && Selection.toward_end(key), TuiState.Browser{updated, None{}, "", Menu.focus(menu, False{})}, lookup, visible, True{})
        return after_edit(next, lease, size, resize_at, painted, keys, sound)

def wheel_at(pane: Layout.Pane, +down: Bool, +visible: Nat, +browser: TuiState.Browser, lookup: CatalogService.State) -> IO(TuiState.Browser & CatalogService.State):
  match pane browser:
    case Layout.ResultsPane{} TuiState.Browser{trail, draft, notice, +menu}:
      updated = History.position(trail, Menu.database(menu), History.ScrollList{down}, visible)
      request_more(down, TuiState.Browser{updated, draft, notice, menu}, lookup, visible, True{})
    case Layout.LibraryPane{} TuiState.Browser{trail, draft, notice, menu}:
      IO.pure(TuiState.Browser & CatalogService.State, (TuiState.Browser{trail, draft, notice, Menu.scroll(menu, down, visible)}, lookup))
    case _ _:
      IO.pure(TuiState.Browser & CatalogService.State, (browser, lookup))

def wheel(usable: Bool, down: Bool, column: Nat, row: Nat, +frame: Layout.Frame, +browser: TuiState.Browser, lookup: CatalogService.State) -> IO(TuiState.Browser & CatalogService.State):
  match usable browser:
    case True{} TuiState.Browser{_, _, _, menu}:
      wheel_at(Layout.scroll_pane(frame, column, row, Menu.focused(menu)), down, Layout.visible_rows(frame), browser, lookup)
    case _ _:
      IO.pure(TuiState.Browser & CatalogService.State, (browser, lookup))

# Transport keys are read before navigation so they work from any pane. They
# stay inert while a text field is focused.
type Tune is Data:
  Toggle{}
  Shuffle{}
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
    case Keys.Character{'S'}:
      Shuffle{}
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

def apply_tune(tune: Tune, sound: PlaybackCoordinator.Sound) -> IO(PlaybackCoordinator.Sound):
  match tune:
    case Toggle{}:
      PlaybackCoordinator.sound_toggle(sound)
    case Shuffle{}:
      PlaybackCoordinator.sound_shuffle(sound)
    case Reverse{}:
      PlaybackCoordinator.sound_step(False{}, sound)
    case ForwardTrack{}:
      PlaybackCoordinator.sound_step(True{}, sound)
    case Reroll{}:
      PlaybackCoordinator.sound_seek(PlaybackCoordinator.Relative{False{}}, sound)
    case Advance{}:
      PlaybackCoordinator.sound_seek(PlaybackCoordinator.Relative{True{}}, sound)
    case Louder{}:
      IO.pure(PlaybackCoordinator.Sound, PlaybackCoordinator.sound_volume(True{}, sound))
    case Quieter{}:
      IO.pure(PlaybackCoordinator.Sound, PlaybackCoordinator.sound_volume(False{}, sound))
    case Silence{}:
      IO.pure(PlaybackCoordinator.Sound, PlaybackCoordinator.sound_mute(sound))
    case Bare{}:
      IO.pure(PlaybackCoordinator.Sound, sound)

def transport_done(tune: Tune, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, browser: TuiState.Browser, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  do IO<TuiState.Outcome>:
    changed : PlaybackCoordinator.Sound <- apply_tune(tune, sound)
    return TuiState.Continue{TuiState.Session{lease, size, resize_at, painted, keys, browser, lookup, changed}}

def route_key(+key: Keys.Key, editing_menu: Bool, menu_focus: Bool, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, +browser: TuiState.Browser, +lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match key editing_menu menu_focus browser:
    case Keys.Interrupt{} _ _ _:
      IO.pure(TuiState.Outcome, TuiState.ExitTui{lease, lookup, sound, 130, ""})
    case _ _ _ TuiState.Browser{trail, Some{query}, notice, menu}:
      do IO<TuiState.Outcome>:
        updated : TuiState.Browser & CatalogService.State <- edit_key(key, query, trail, notice, lookup, menu)
        return after_edit(updated, lease, size, resize_at, painted, keys, sound)
    case Keys.ContextMenu{} False{} _ TuiState.Browser{_, None{}, _, menu}:
      keyboard_context(Menu.focused(menu), TuiState.Session{lease, size, resize_at, painted, keys, browser, lookup, sound})
    case _ True{} _ TuiState.Browser{trail, None{}, _, menu}:
      on_menu_key(key, menu, trail, lease, size, resize_at, painted, keys, lookup, sound)
    case Keys.Character{'q'} _ _ _:
      IO.pure(TuiState.Outcome, TuiState.ExitTui{lease, lookup, sound, 0, ""})
    case Keys.Tab{} _ _ TuiState.Browser{trail, None{}, _, +menu}:
      IO.pure(TuiState.Outcome, TuiState.Continue{TuiState.Session{lease, size, resize_at, painted, keys, TuiState.Browser{trail, None{}, "", Menu.focus(menu, Bool.not(Menu.focused(menu)))}, lookup, sound}})
    case Keys.Character{'/'} _ _ TuiState.Browser{+trail, None{}, _, menu}:
      query = ViewModel.search_query(History.current(trail))
      IO.pure(TuiState.Outcome, TuiState.Continue{TuiState.Session{lease, size, resize_at, painted, keys, TuiState.Browser{trail, Some{query}, "", Menu.focus(menu, False{})}, lookup, sound}})
    case Keys.Character{'s'} _ _ _:
      do IO<TuiState.Outcome>:
        changed : PlaybackCoordinator.Sound <- PlaybackCoordinator.sound_stop(sound)
        return TuiState.Continue{TuiState.Session{lease, size, resize_at, painted, keys, browser, lookup, changed}}
    case _ _ True{} TuiState.Browser{trail, None{}, _, menu}:
      on_menu_key(key, menu, trail, lease, size, resize_at, painted, keys, lookup, sound)
    case Keys.Enter{} _ _ TuiState.Browser{trail, None{}, _, menu}:
      activation(Catalog.activate(History.selected(display(trail, menu))), lease, size, resize_at, painted, keys, browser, lookup, sound)
    case _ _ _ TuiState.Browser{trail, None{}, _, menu}:
      track_or_nav(is_track_edit(key), key, menu, trail, lease, size, resize_at, painted, keys, lookup, sound)

def is_menu_key(key: Keys.Key, active: Bool) -> Bool:
  match key:
    case Keys.Left{}:
      False{}
    case Keys.Right{}:
      False{}
    case _:
      active

def busy(browser: TuiState.Browser) -> Bool:
  match browser:
    case TuiState.Browser{_, Some{_}, _, _}:
      True{}
    case TuiState.Browser{_, None{}, _, menu}:
      Menu.editing(menu)

def player_bar(browser: TuiState.Browser, sound: PlaybackCoordinator.Sound) -> Panel.Bar:
  match browser:
    case TuiState.Browser{_, _, _, menu}:
      ViewModel.sound_bar(sound, Menu.database(menu))

def to_view(browser: TuiState.Browser, bar: Panel.Bar, playing: Maybe<&2, Music.TrackId>) -> ViewModel.View:
  match browser:
    case TuiState.Browser{trail, draft, notice, +menu}:
      ViewModel.snapshot(trail, draft, notice, bar, Menu.database(menu), Menu.snapshot(menu), playing)

def lookup_selected_cover(browser: TuiState.Browser) -> Bool:
  match browser:
    case TuiState.Browser{History.Trail{_, History.Page{History.RecentPage{}, _}, _}, _, _, _}:
      False{}
    case _:
      True{}

def pointer_allowed_closed(usable: Bool, browser: TuiState.Browser) -> Bool:
  match usable browser:
    case False{} _:
      False{}
    case True{} TuiState.Browser{_, Some{_}, _, _}:
      True{}
    case True{} other:
      Bool.not(busy(other))

def pointer_allowed_opened(opened: Bool, usable: Bool, browser: TuiState.Browser) -> Bool:
  match opened:
    case True{}:
      usable
    case False{}:
      pointer_allowed_closed(usable, browser)

def pointer_allowed(usable: Bool, app: App.Menu, browser: TuiState.Browser) -> Bool:
  pointer_allowed_opened(App.opened(app), usable, browser)

def clickable_regions(+size: Layout.Viewport, browser: TuiState.Browser, +app: App.Menu, view: ViewModel.View, geo: Panel.Geometry, bar: Panel.Bar, status: String) -> List<&2, Mouse.Region>:
  TuiPrepare.regions_for(pointer_allowed(Layout.usable(size), app, browser), app, Layout.frame(size), view, geo, bar, status)


def navigate_key(+key: Keys.Key, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, +browser: TuiState.Browser, +lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match browser:
    case TuiState.Browser{_, _, _, +menu}:
      route_key(key, Menu.editing(menu), is_menu_key(key, Menu.focused(menu)), lease, size, resize_at, painted, keys, browser, lookup, sound)

def dispatch(tune: Tune, editing: Bool, key: Keys.Key, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, browser: TuiState.Browser, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match tune editing:
    case Bare{} _:
      navigate_key(key, lease, size, resize_at, painted, keys, browser, lookup, sound)
    case _ True{}:
      navigate_key(key, lease, size, resize_at, painted, keys, browser, lookup, sound)
    case action False{}:
      transport_done(action, lease, size, resize_at, painted, keys, browser, lookup, sound)

def context_action_dispatch(pair: Maybe<&2, App.ContextCommand> & Mouse.Point, session: TuiState.Session) -> IO(TuiState.Outcome):
  match pair:
    case (found, point):
      run_context_action(found, point, session)

def run_context_item(index: Nat, +app: App.Menu, session: TuiState.Session) -> IO(TuiState.Outcome):
  context_action_dispatch(App.context_command_point(app, index), session)

def app_action(target: Mouse.Target, +app: App.Menu, session: TuiState.Session) -> IO(TuiState.Outcome):
  match target session:
    case Mouse.AppMenu{} _:
      toggle_app_state(App.is_delete_confirmation(app), app, session)
    case Mouse.ImportPlaylists{} TuiState.Session{lease, size, at, painted, keys, TuiState.Browser{trail, _, _, menu}, lookup, sound}:
      do IO<TuiState.Outcome>:
        +reply : Menu.Reply <- Menu.import_drift(menu)
        log_menu(reply)
        return local_reply(reply, trail, Tty.set_app_menu(lease, App.Closed{}), size, at, painted, keys, lookup, sound)
    case Mouse.QuitApp{} TuiState.Session{lease, _, _, _, _, _, lookup, sound}:
      IO.pure(TuiState.Outcome, TuiState.ExitTui{lease, lookup, sound, 0, ""})
    case Mouse.ContextItem{index} _:
      run_context_item(index, app, session)
    case _ _:
      IO.pure(TuiState.Outcome, TuiState.Continue{session})

def app_key(key: Keys.Key, +app: App.Menu, session: TuiState.Session) -> IO(TuiState.Outcome):
  match key session:
    case Keys.Interrupt{} TuiState.Session{lease, _, _, _, _, _, lookup, sound}:
      IO.pure(TuiState.Outcome, TuiState.ExitTui{lease, lookup, sound, 130, ""})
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
      IO.pure(TuiState.Outcome, TuiState.Continue{session})

def on_key(+app: App.Menu, usable: Bool, +editing: Bool, +key: Keys.Key, session: TuiState.Session) -> IO(TuiState.Outcome):
  match app usable editing key session:
    case App.Closed{} True{} False{} Keys.Character{'M'} _:
      app_action(Mouse.AppMenu{}, app, session)
    case App.Closed{} _ _ _ TuiState.Session{lease, size, at, painted, keys, browser, lookup, sound}:
      dispatch(tune_of(key), editing, key, lease, size, at, painted, keys, browser, lookup, sound)
    case _ _ _ _ _:
      app_key(key, app, session)

def keyboard(key: Keys.Key, lease: Tty.Lease, +size: Layout.Viewport, at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, +browser: TuiState.Browser, +lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match lease:
    case Tty.Lease{device, saved, input, output, +display}:
      current = Tty.keyboard(Tty.Lease{device, saved, input, output, display})
      on_key(Tty.app_menu(display), Layout.usable(size), busy(browser), key, TuiState.Session{current, size, at, painted, keys, browser, lookup, sound})

def absolute_volume(value: U32, +sound: PlaybackCoordinator.Sound) -> PlaybackCoordinator.Sound:
  match sound:
    case PlaybackCoordinator.Sound{_, _, _, _, _, PlaybackCoordinator.SoundPrefs{_, restore}, _}:
      PlaybackCoordinator.change_level(value, restore, sound)

def after_like(reply: Menu.Reply, trail: History.Trail, draft: Maybe<&2, String>, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound):
  match reply:
    case Menu.Reply{menu, _, notice, _}:
      (TuiState.Browser{trail, draft, notice, menu}, (lookup, sound))

def pointer_tune(tune: Tune, browser: TuiState.Browser, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound)):
  do IO<TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound)>:
    changed : PlaybackCoordinator.Sound <- apply_tune(tune, sound)
    return (browser, (lookup, changed))

def with_sound(pair: TuiState.Browser & CatalogService.State, sound: PlaybackCoordinator.Sound) -> TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound):
  (page, provider) = pair
  (page, (provider, sound))

def pointer_action(action: Mouse.Action, +size: Layout.Viewport, +browser: TuiState.Browser, lookup: CatalogService.State, +sound: PlaybackCoordinator.Sound) -> IO(TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound)):
  match action browser:
    case Mouse.Click{Mouse.Search{}} TuiState.Browser{trail, None{}, _, menu}:
      IO.pure(TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound),
        (TuiState.Browser{trail, Some{ViewModel.search_query(History.current(trail))}, "", Menu.focus(menu, False{})}, (lookup, sound)))
    case Mouse.Click{Mouse.Back{}} TuiState.Browser{trail, _, _, menu}:
      IO.pure(TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound), (TuiState.Browser{History.back(trail), None{}, "", Menu.focus(menu, False{})}, (lookup, sound)))
    case Mouse.Click{Mouse.Forward{}} TuiState.Browser{trail, _, _, menu}:
      IO.pure(TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound), (TuiState.Browser{History.forward(trail), None{}, "", Menu.focus(menu, False{})}, (lookup, sound)))
    case Mouse.ScrollBy{down, Mouse.Point{x, y}} _:
      do IO<TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound)>:
        pair : TuiState.Browser & CatalogService.State <- wheel(Layout.usable(size) && Bool.not(busy(browser)), down, x, y, Layout.frame(size), browser, lookup)
        return with_sound(pair, sound)
    case Mouse.Click{Mouse.Like{_}} TuiState.Browser{trail, draft, _, menu}:
      do IO<TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound)>:
        +reply : Menu.Reply <- Menu.toggle_liked(ViewModel.current_track(sound), menu)
        log_menu(reply)
        return after_like(reply, trail, draft, lookup, sound)
    case Mouse.Click{Mouse.Previous{}} _:
      pointer_tune(Reverse{}, browser, lookup, sound)
    case Mouse.Click{Mouse.Toggle{}} _:
      pointer_tune(Toggle{}, browser, lookup, sound)
    case Mouse.Click{Mouse.Next{}} _:
      pointer_tune(ForwardTrack{}, browser, lookup, sound)
    case Mouse.Click{Mouse.Shuffle{}} _:
      pointer_tune(Shuffle{}, browser, lookup, sound)
    case Mouse.Slide{Mouse.Volume{}, cell, width, _} _:
      IO.pure(TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound), (browser, (lookup, absolute_volume(Controls.slider_value(cell, width, Controls.volume_max()), sound))))
    case Mouse.Slide{Mouse.Seek{_}, cell, width, True{}} _:
      do IO<TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound)>:
        changed : PlaybackCoordinator.Sound <- PlaybackCoordinator.sound_seek(PlaybackCoordinator.Slider{cell, width}, sound)
        return (browser, (lookup, changed))
    case _ _:
      IO.pure(TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound), (browser, (lookup, sound)))

def pointer_out(result: TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound), lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State) -> TuiState.Outcome:
  (page, (provider, audio)) = result
  TuiState.Continue{TuiState.Session{lease, size, resize_at, painted, keys, page, provider, audio}}

def choose_row(target: Mouse.Target, browser: TuiState.Browser, visible: Nat) -> TuiState.Browser:
  match target browser:
    case Mouse.ResultRow{index} TuiState.Browser{trail, draft, _, +menu}:
      TuiState.Browser{History.position(trail, Menu.database(menu), History.SelectIndex{index}, visible), draft, "", Menu.focus(menu, False{})}
    case Mouse.LibraryRow{index} TuiState.Browser{trail, draft, _, menu}:
      TuiState.Browser{trail, draft, "", Menu.choose(menu, index)}
    case _ _:
      browser

def context_for_library(browser: TuiState.Browser) -> TuiState.Browser & List<&2, App.ContextItem>:
  match browser:
    case TuiState.Browser{_, _, _, +menu}:
      (browser, ContextMenu.library_context_items(menu))

def context_for_results(browser: TuiState.Browser) -> TuiState.Browser & List<&2, App.ContextItem>:
  match browser:
    case TuiState.Browser{+trail, _, _, +menu}:
      +page = display(trail, menu)
      +db = Menu.database(menu)
      (browser, ContextMenu.result_context_items(page, db))

def context_for_row(target: Maybe<&2, Mouse.Target>, +browser: TuiState.Browser, visible: Nat) -> TuiState.Browser & List<&2, App.ContextItem>:
  match target:
    case Some{Mouse.LibraryRow{index}}:
      context_for_library(choose_row(Mouse.LibraryRow{index}, browser, visible))
    case Some{Mouse.ResultRow{index}}:
      context_for_results(choose_row(Mouse.ResultRow{index}, browser, visible))
    case _:
      (browser, [])

def show_context_decide(items: List<&2, App.ContextItem>, is_open: Bool, point: Mouse.Point, session: TuiState.Session) -> IO(TuiState.Outcome):
  match items is_open:
    case Nil{} True{}:
      show_app(App.Closed{}, session)
    case Nil{} False{}:
      IO.pure(TuiState.Outcome, TuiState.Continue{session})
    case _ _:
      show_context_if(items, point, session)

def show_context_or_close(items: List<&2, App.ContextItem>, point: Mouse.Point, app: App.Menu, session: TuiState.Session) -> IO(TuiState.Outcome):
  show_context_decide(items, App.opened(app), point, session)

def context_pointer_pair(pair: TuiState.Browser & List<&2, App.ContextItem>, point: Mouse.Point, app: App.Menu, mouse: Mouse.State, session: TuiState.Session) -> IO(TuiState.Outcome):
  (updated, items) = pair
  match session:
    case TuiState.Session{lease, size, at, painted, keys, _, lookup, sound}:
      current : TuiState.Session = TuiState.Session{Tty.set_mouse(lease, mouse), size, at, painted, keys, updated, lookup, sound}
      show_context_or_close(items, point, app, current)

def context_pointer(target: Maybe<&2, Mouse.Target>, point: Mouse.Point, app: App.Menu, mouse: Mouse.State, session: TuiState.Session) -> IO(TuiState.Outcome):
  match session:
    case TuiState.Session{_, +size, _, _, _, +browser, _, _}:
      context_pointer_pair(context_for_row(target, browser, Layout.visible_rows(Layout.frame(size))), point, app, mouse, session)

def row_activation(double: Bool, state: TuiState.Session) -> IO(TuiState.Outcome):
  match double state:
    case True{} TuiState.Session{lease, size, at, painted, keys, browser, lookup, sound}:
      navigate_key(Keys.Enter{}, lease, size, at, painted, keys, browser, lookup, sound)
    case False{} _:
      IO.pure(TuiState.Outcome, TuiState.Continue{state})

def ranked_row(rank: +Sigma<Bool, _ => Mouse.State>, target: Mouse.Target, state: TuiState.Session) -> IO(TuiState.Outcome):
  match rank target state:
    case (double, mouse) Mouse.LibraryRow{index} TuiState.Session{lease, +size, at, painted, keys, browser, lookup, sound}:
      updated = choose_row(Mouse.LibraryRow{index}, browser, Layout.visible_rows(Layout.frame(size)))
      navigate_key(Keys.Enter{}, Tty.set_mouse(lease, mouse), size, at, painted, keys, updated, lookup, sound)
    case (double, mouse) Mouse.ResultRow{index} TuiState.Session{lease, +size, at, painted, keys, browser, lookup, sound}:
      updated = choose_row(Mouse.ResultRow{index}, browser, Layout.visible_rows(Layout.frame(size)))
      current : TuiState.Session = TuiState.Session{Tty.set_mouse(lease, mouse), size, at, painted, keys, updated, lookup, sound}
      row_activation(double, current)
    case (_, mouse) _ TuiState.Session{lease, size, at, painted, keys, browser, lookup, sound}:
      IO.pure(TuiState.Outcome, TuiState.Continue{TuiState.Session{Tty.set_mouse(lease, mouse), size, at, painted, keys, browser, lookup, sound}})

def pointer_dispatch(row: Maybe<&2, Mouse.Target>, action: Mouse.Action, mouse: Mouse.State, session: TuiState.Session) -> IO(TuiState.Outcome):
  match row session:
    case Some{+target} current:
      do IO<TuiState.Outcome>:
        now : Nat <- IO.now()
        ranked_row(Mouse.rank_click(mouse, target, now), target, current)
    case None{} TuiState.Session{lease, +size, at, painted, keys, browser, lookup, sound}:
      do IO<TuiState.Outcome>:
        result : TuiState.Browser & (CatalogService.State & PlaybackCoordinator.Sound) <- pointer_action(action, size, browser, lookup, sound)
        return pointer_out(result, Tty.set_mouse(lease, mouse), size, at, painted, keys)

def app_pointer(+action: Mouse.Action, +app: App.Menu, outside: Bool, mouse: Mouse.State, session: TuiState.Session) -> IO(TuiState.Outcome):
  match action outside session:
    case _ True{} TuiState.Session{lease, size, at, painted, keys, browser, lookup, sound}:
      close_app(app, App.selected_point(app), TuiState.Session{Tty.set_mouse(lease, mouse), size, at, painted, keys, browser, lookup, sound})
    case Mouse.Click{Mouse.AppMenu{}} _ TuiState.Session{lease, size, at, painted, keys, browser, lookup, sound}:
      app_action(Mouse.AppMenu{}, app, TuiState.Session{Tty.set_mouse(lease, mouse), size, at, painted, keys, browser, lookup, sound})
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

def blur_search(outside: Bool, +browser: TuiState.Browser) -> TuiState.Browser:
  match outside browser:
    case True{} TuiState.Browser{trail, Some{_}, _, menu}:
      TuiState.Browser{trail, None{}, "", menu}
    case _ _:
      browser

def pointer_routed(reply: Mouse.Response, hovered: Maybe<&2, App.Menu>, modal: Bool, app: App.Menu, outside: Bool, session: TuiState.Session) -> IO(TuiState.Outcome):
  match reply hovered modal session:
    case Mouse.Response{mouse, _} Some{next} _ TuiState.Session{lease, size, at, painted, keys, browser, lookup, sound}:
      show_app(next, TuiState.Session{Tty.set_mouse(lease, mouse), size, at, painted, keys, browser, lookup, sound})
    case Mouse.Response{mouse, Mouse.ContextClick{target, point}} _ _ _:
      context_pointer(target, point, app, mouse, session)
    case Mouse.Response{mouse, Mouse.ScrollBy{_, _}} _ True{} _:
      pointer_dispatch(None{}, Mouse.NoneTaken{}, mouse, session)
    case Mouse.Response{mouse, action} _ _ _:
      app_pointer(action, app, outside, mouse, session)

def on_pointer(+event: Mouse.PointerEvent, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, +browser: TuiState.Browser, lookup: CatalogService.State, +sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match lease:
    case Tty.Lease{device, saved, input, output, +display}:
      match display:
        case Tty.Display{_, mouse, _, _, _, +app}:
          +bar = player_bar(browser, sound)
          +playing = ViewModel.active_track(sound)
          view = to_view(browser, bar, playing)
          +regions = clickable_regions(size, browser, app, view, Panel.geometry(Layout.frame(size), bar), bar, ViewModel.sound_notice(sound))
          +modal = App.opened(app)
          +reply = Mouse.route(event, Mouse.reconcile(mouse, regions), regions)
          +updated = blur_search(outside_search_click(event, regions), browser)
          pointer_routed(reply, App.hover(event, regions, app), modal, app, outside_press(event, modal, regions),
            TuiState.Session{Tty.Lease{device, saved, input, output, display}, size, resize_at, painted, keys, updated, lookup, sound})

def input_received(input: Tty.Input, size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, browser: TuiState.Browser, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match input:
    case Tty.InputFailure{lease, code, cause}:
      IO.pure(TuiState.Outcome, TuiState.ExitTui{lease, lookup, sound, code, "Terminal input: " ++ cause})
    case Tty.Input{lease, Keys.Step{state, None{}}}:
      IO.pure(TuiState.Outcome, TuiState.Continue{TuiState.Session{lease, size, resize_at, painted, state, browser, lookup, sound}})
    case Tty.Input{lease, Keys.Step{state, Some{Keys.PaletteReply{reply}}}}:
      IO.pure(TuiState.Outcome, TuiState.Continue{TuiState.Session{Tty.record_reply(lease, reply), size, resize_at, painted, state, browser, lookup, sound}})
    case Tty.Input{lease, Keys.Step{state, Some{Keys.GraphicsReply{reply}}}}:
      IO.pure(TuiState.Outcome, TuiState.Continue{TuiState.Session{Tty.record_graphics(lease, reply), size, resize_at, painted, state, browser, lookup, sound}})
    case Tty.Input{lease, Keys.Step{state, Some{Keys.Pointer{event}}}}:
      on_pointer(event, lease, size, resize_at, painted, state, browser, lookup, sound)
    case Tty.Input{lease, Keys.Step{state, Some{key}}}:
      keyboard(key, lease, size, resize_at, painted, state, browser, lookup, sound)

def read_next(session: TuiState.Session) -> IO(TuiState.Outcome):
  match session:
    case TuiState.Session{lease, size, resize_at, painted, state, browser, lookup, sound}:
      do IO<TuiState.Outcome>:
        got : Tty.Input <- Tty.read(lease, state)
        input_received(got, size, resize_at, painted, browser, lookup, sound)

def fill_visible(+browser: TuiState.Browser, lookup: CatalogService.State, layout: Layout.Frame, usable: Bool, visible: Nat) -> IO(TuiState.Browser & CatalogService.State):
  match browser layout:
    case TuiState.Browser{_, _, _, menu} Layout.Frame{_, _, Layout.Columns{left, _, _}, _}:
      +show_results = Bool.not(Layout.library_in_list(left, Menu.focused(menu)))
      request_more(usable && show_results && Bool.not(busy(browser)), browser, lookup, visible, False{})


def after_draw(result: Render.DrawResult, size: Layout.Viewport, resize_at: Nat, keys: Keys.State, browser: TuiState.Browser, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match result:
    case Render.Drawn{lease, frame}:
      read_next(TuiState.Session{lease, size, resize_at, Some{frame}, keys, browser, lookup, sound})
    case Render.Failed{lease, code, cause}:
      IO.pure(TuiState.Outcome, TuiState.ExitTui{lease, lookup, sound, code, "Terminal output: " ++ cause})

def draw_browser(pair: TuiState.Browser & CatalogService.State, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, +sound: PlaybackCoordinator.Sound, now: Nat) -> IO(TuiState.Outcome):
  match pair lease:
    case (+browser, lookup) Tty.Lease{device, saved, input, output, Tty.Display{backgrounds, mouse, pointer_supported, sent, art, +app}}:
      +bar = player_bar(browser, sound)
      +playing = ViewModel.active_track(sound)
      +view = to_view(browser, bar, playing)
      +notice = ViewModel.sound_notice(sound)
      +detail_lookup = lookup_selected_cover(browser)
      +allowed = pointer_allowed(Layout.usable(size), app, browser)
      current : Tty.Lease = Tty.Lease{device, saved, input, output, Tty.Display{backgrounds, mouse, pointer_supported, sent, art, app}}
      request : Render.Input = Render.Input{current, size, painted, view, bar, notice, detail_lookup, allowed, now}
      do IO<TuiState.Outcome>:
        result : Render.DrawResult <- TuiDraw.draw(request)
        after_draw(result, size, resize_at, keys, browser, lookup, sound)

def pulse_draw(pair: TuiState.Browser & CatalogService.State, lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, sound: PlaybackCoordinator.Sound, now: Nat) -> IO(TuiState.Outcome):
  (page, provider) = pair
  do IO<TuiState.Outcome>:
    +layout : Layout.Frame = Layout.frame(size)
    +visible : Nat = Layout.visible_rows(layout)
    filled : TuiState.Browser & CatalogService.State <- fill_visible(clamp_lists(page, visible), provider, layout, Layout.usable(size), visible)
    draw_browser(filled, lease, size, resize_at, painted, keys, sound, now)

def pulse(lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, browser: TuiState.Browser, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound, now: Nat) -> IO(TuiState.Outcome):
  match lease:
    case Tty.Lease{device, saved, input, output, +display}:
      do IO<TuiState.Outcome>:
        page : TuiState.Browser & CatalogService.State <- search_poll(browser, lookup)
        audio : PlaybackCoordinator.Sound <- PlaybackCoordinator.sound_poll(sound)
        pulse_draw(page, Tty.Lease{device, saved, input, output, display}, Tty.fit_size(display, size), resize_at, painted, keys, audio, now)

def fit_app(usable: Bool, lease: Tty.Lease) -> Tty.Lease:
  match usable:
    case True{}:
      lease
    case False{}:
      Tty.set_app_menu(lease, App.Closed{})

def resized(result: Result<&2, &2, String, Layout.Viewport>, lease: Tty.Lease, +now: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, browser: TuiState.Browser, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound) -> IO(TuiState.Outcome):
  match result:
    case Done{+size}:
      pulse(fit_app(Layout.usable(size), lease), size, Nat.add(now, 250n), painted, keys, browser, lookup, sound, now)
    case Fail{cause}:
      IO.pure(TuiState.Outcome, TuiState.ExitTui{lease, lookup, sound, 1, cause})

def tick(due: Bool, now: Nat, session: TuiState.Session) -> IO(TuiState.Outcome):
  match due session:
    case True{} TuiState.Session{Tty.Lease{+device, saved, input, output, backgrounds}, _, _, painted, keys, browser, lookup, sound}:
      do IO<TuiState.Outcome>:
        result : Result<&2, &2, String, Layout.Viewport> <- Tty.size(device)
        resized(result, Tty.Lease{device, saved, input, output, backgrounds}, now, painted, keys, browser, lookup, sound)
    case False{} TuiState.Session{lease, size, deadline, painted, keys, browser, lookup, sound}:
      pulse(lease, size, deadline, painted, keys, browser, lookup, sound, now)

def deadline(session: TuiState.Session) -> Nat & TuiState.Session:
  match session:
    case TuiState.Session{lease, size, +at, painted, keys, browser, lookup, sound}:
      (at, TuiState.Session{lease, size, at, painted, keys, browser, lookup, sound})

def tick_due(pair: Nat & TuiState.Session, +now: Nat) -> IO(TuiState.Outcome):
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

def close(lease: Tty.Lease, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound, code: U32, cause: String) -> IO(Unit):
  match sound:
    case PlaybackCoordinator.Sound{_, worker, _, _, _, _, _}:
      do IO<Unit>:
        done : Result<&2, &2, String, Unit> <- Tty.release(lease)
        Cache.stop_fills()
        PlaybackCoordinator.release_worker(worker)
        CatalogService.close(lookup)
        finish(done, code, cause)

def loop(fuel: Nat, outcome: TuiState.Outcome) -> IO(Unit):
  match fuel outcome:
    case _ TuiState.ExitTui{lease, lookup, sound, code, cause}:
      close(lease, lookup, sound, code, cause)
    case 0n TuiState.Continue{TuiState.Session{lease, _, _, _, _, _, lookup, sound}}:
      close(lease, lookup, sound, 1, "Terminal event limit reached.")
    case 1n+left TuiState.Continue{session}:
      do IO<Unit>:
        now : Nat <- IO.now()
        next : TuiState.Outcome <- tick_due(deadline(session), now)
        loop(left, next)

def start(open: Result<&2, &1, String, Tty.Lease>, menu: Menu.Menu, family: Catalog.AddressFamily) -> IO(Unit):
  match open:
    case Fail{cause}:
      Errors.die(Unit, "fullscreen startup", 1, cause)
    case Done{lease}:
      do IO<Unit>:
        lookup : CatalogService.State <- CatalogService.initial(family)
        sound : PlaybackCoordinator.Sound = PlaybackCoordinator.Sound{Playback.State{0n, Playback.Idle{}}, None{}, PlaybackCoordinator.TrackView{None{}, 0, 0, None{}, None{}, ""}, Controls.Queue{[], 0n}, None{}, PlaybackCoordinator.SoundPrefs{Playback.Settings{False{}, 70}, 70}, None{}}
        loop(10000000n, TuiState.Continue{TuiState.Session{lease, Layout.viewport(0n, 0n), 0n, None{}, Keys.Ground{}, TuiState.Browser{History.initial(), None{}, "", menu}, lookup, sound}})

def loaded(result: Result<&2, &2, String, Library.Library>, directory: String) -> IO(Unit):
  match result:
    case Fail{cause}:
      Errors.die(Unit, "library startup", 1, "Library: " ++ cause)
    case Done{db}:
      do IO<Unit>:
        Cache.prepare_artwork()
        input : File <- TerminalIO.open_stream("/dev/stdin", "r", "input")
        output : File <- TerminalIO.open_stream("/dev/stdout", "a", "output")
        +family : Catalog.AddressFamily <- Catalog.probe_ipv6()
        lease : Result<&2, &1, String, Tty.Lease> <- Tty.acquire(input, output, family)
        start(lease, Menu.init(directory, db), family)

def open_directory(result: Result<&2, &2, String, String>) -> IO(Unit):
  match result:
    case Fail{cause}:
      Errors.die(Unit, "library startup", 1, cause)
    case Done{+dir}:
      do IO<Unit>:
        db : Result<&2, &2, String, Library.Library> <- LibraryService.load(dir)
        loaded(db, dir)

def run() -> IO(Unit):
  do IO<Unit>:
    directory : Result<&2, &2, String, String> <- LibraryService.directory()
    open_directory(directory)
