import Base
import ../../catalog.bend as Catalog
import ../../errors.bend as Errors
import ../../history.bend as History
import ../../keys.bend as Keys
import ../../library.bend as Library
import ../../library_menu.bend as Menu
import ../../application/catalog_service.bend as CatalogService
import ../../application/navigation.bend as Navigation
import ../../application/radio_coordinator.bend as RadioCoordinator
import ../../composition/catalog.bend as CatalogComposition
import ../../composition/history.bend as HistoryComposition
import ../../composition/library.bend as LibraryComposition
import ../../composition/lyrics.bend as LyricsComposition
import ../../lyrics.bend as Lyrics
import ./state.bend as TuiState
import ../../ytmusic.bend as Music

def lyrics_send(+replies: Chan(Maybe<&2, Lyrics.Song>), result: Maybe<&2, Lyrics.Song>) -> IO(Unit):
  do IO<Unit>:
    Result<&1, &1, Maybe<&2, Lyrics.Song>, Unit> <- Chan.send(Maybe<&2, Lyrics.Song>, replies, result)
    return Unit{}

def lyrics_job(+track: Music.Track, +replies: Chan(Maybe<&2, Lyrics.Song>)) -> IO(Unit):
  do IO<Unit>:
    result : Maybe<&2, Lyrics.Song> <- LyricsComposition.fetch(track)
    lyrics_send(replies, result)
    Chan.close(Maybe<&2, Lyrics.Song>, replies)

def lyrics_polled(found: Poll<&1, &1, Maybe<&1, Maybe<&2, Lyrics.Song>>, Unit>, +state: Lyrics.State) -> Lyrics.State:
  match found state:
    case Ready{Some{song}} Lyrics.State{_, track, _, _}:
      Lyrics.State{True{}, track, song, None{}}
    case Ready{None{}} Lyrics.State{_, track, _, _}:
      Lyrics.State{True{}, track, None{}, None{}}
    case _ current:
      current

def lyrics_polled_state(+state: Lyrics.State, reply: Maybe<&2, Chan(Maybe<&2, Lyrics.Song>)>) -> IO(Lyrics.State):
  match reply:
    case Some{chan}:
      do IO<Lyrics.State>:
        found : Poll<&1, &1, Maybe<&1, Maybe<&2, Lyrics.Song>>, Unit> <- Chan.try_recv(Maybe<&2, Lyrics.Song>, chan, 0)
        IO.pure(Lyrics.State, lyrics_polled(found, state))
    case None{}:
      IO.pure(Lyrics.State, state)

def lyrics_spawn(+track: Music.Track) -> IO(Lyrics.State):
  do IO<Lyrics.State>:
    +replies : Chan(Maybe<&2, Lyrics.Song>) <- Chan.new(Maybe<&2, Lyrics.Song>, 1)
    IO.spawn(Unit, lyrics_job(track, replies))
    return Lyrics.State{True{}, Some{Library.track_id(track)}, None{}, Some{replies}}

def lyrics_ready_same(+track: Music.Track, +state: Lyrics.State, reply: Maybe<&2, Chan(Maybe<&2, Lyrics.Song>)>, same: Bool) -> IO(Lyrics.State):
  match same:
    case True{}:
      lyrics_polled_state(state, reply)
    case False{}:
      lyrics_spawn(track)

def lyrics_ready(+track: Music.Track, +state: Lyrics.State) -> IO(Lyrics.State):
  match state:
    case Lyrics.State{True{}, Some{id}, _, reply}:
      lyrics_ready_same(track, state, reply, Library.same_id(id, Library.track_id(track)))
    case Lyrics.State{True{}, _, _, _}:
      lyrics_spawn(track)
    case current:
      IO.pure(Lyrics.State, current)

def lyrics_poll_on(+browser: TuiState.Browser, +track: Music.Track, on: Bool) -> IO(TuiState.Browser):
  match browser:
    case TuiState.Browser{trail, draft, notice, +menu}:
      match on:
        case True{}:
          do IO<TuiState.Browser>:
            state : Lyrics.State <- lyrics_ready(track, Menu.lyrics_state(menu))
            return TuiState.Browser{trail, draft, notice, Menu.set_lyrics(menu, state)}
        case False{}:
          IO.pure(TuiState.Browser, TuiState.Browser{trail, draft, notice, menu})

def lyrics_poll(browser: TuiState.Browser, found: Maybe<&2, Music.Track>) -> IO(TuiState.Browser):
  match browser found:
    case TuiState.Browser{trail, draft, notice, +menu} Some{track}:
      lyrics_poll_on(TuiState.Browser{trail, draft, notice, menu}, track, Menu.lyrics_on(menu))
    case current None{}:
      IO.pure(TuiState.Browser, current)

def history_notice(+cause: String, fallback: String) -> IO(String):
  match cause:
    case "":
      IO.pure(String, fallback)
    case _:
      do IO<String>:
        Errors.write_error_log("navigation history", cause)
        return cause

def changed_browser(change: HistoryComposition.Changed(), draft: Maybe<&2, String>, notice: String, menu: Menu.Menu) -> IO(TuiState.Browser):
  (trail, error) = change
  do IO<TuiState.Browser>:
    message : String <- history_notice(error, notice)
    return TuiState.Browser{trail, draft, message, menu}

def apply_search(found: Catalog.Search, ticket: Nat, browser: TuiState.Browser) -> IO(TuiState.Browser):
  match browser:
    case TuiState.Browser{trail, draft, notice, menu}:
      do IO<TuiState.Browser>:
        updated : HistoryComposition.Changed() <- HistoryComposition.resolve(trail, ticket, found)
        changed_browser(updated, draft, notice, menu)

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
        +answer : Menu.Reply <- Menu.save_copy(~LibraryComposition.update, result, title, menu)
        log_menu(answer)
        return copied_browser(answer, trail, draft)

def apply_catalog_reply(reply: Maybe<&2, CatalogService.Reply>, browser: TuiState.Browser, state: CatalogService.State) -> IO(TuiState.Browser & CatalogService.State):
  match reply:
    case Some{CatalogService.CatalogResult{ticket, _, found}}:
      do IO<TuiState.Browser & CatalogService.State>:
        updated : TuiState.Browser <- apply_search(found, ticket, browser)
        return (updated, state)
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
    next : CatalogService.State <- CatalogComposition.start(ticket, job, lookup)
    return (browser, next)

def start_if_archived(change: HistoryComposition.Changed(), job: CatalogService.Job, ticket: Nat, draft: Maybe<&2, String>, menu: Menu.Menu, lookup: CatalogService.State) -> IO(TuiState.Browser & CatalogService.State):
  match change:
    case (trail, ""):
      start_catalog(job, ticket, TuiState.Browser{trail, None{}, "", menu}, lookup)
    case (trail, +cause):
      do IO<TuiState.Browser & CatalogService.State>:
        Errors.write_error_log("navigation history", cause)
        return (TuiState.Browser{trail, draft, cause, menu}, lookup)

def submit_catalog_at(next: Maybe<&2, Nat>, job: CatalogService.Job, location: History.Location, browser: TuiState.Browser, lookup: CatalogService.State) -> IO(TuiState.Browser & CatalogService.State):
  match next browser:
    case Some{+ticket} TuiState.Browser{trail, draft, _, menu}:
      do IO<TuiState.Browser & CatalogService.State>:
        change : HistoryComposition.Changed() <- HistoryComposition.push(trail, History.Page{location, History.Awaiting{ticket}})
        start_if_archived(change, job, ticket, draft, menu, lookup)
    case None{} TuiState.Browser{trail, draft, _, menu}:
      IO.pure(TuiState.Browser & CatalogService.State, (TuiState.Browser{trail, draft, "Catalog request already running.", menu}, lookup))

def submit_catalog(job: CatalogService.Job, location: History.Location, browser: TuiState.Browser, +lookup: CatalogService.State) -> IO(TuiState.Browser & CatalogService.State):
  submit_catalog_at(CatalogService.next_ticket(lookup), job, location, browser, lookup)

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

def current_page(browser: TuiState.Browser) -> History.Page:
  match browser:
    case TuiState.Browser{trail, _, _, menu}:
      Navigation.current_page(trail, Menu.database(menu))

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
