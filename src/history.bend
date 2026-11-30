import Base
import ./catalog.bend as Catalog
import ./keys.bend as Keys
import ./library.bend as Library
import ./result_rows.bend as Rows
import ./ytmusic.bend as Music
import ./selection.bend as Selection

type Paging is Data:
  Exhausted{}
  More{next: Catalog.Continuation, seen: List<&2, String>, fill: Bool}
  Fetching{next: Catalog.Continuation, seen: List<&2, String>, ticket: Nat}
  PageFailed{next: Catalog.Continuation, seen: List<&2, String>, cause: String}

type Content is Data:
  Welcome{}
  Awaiting{ticket: Nat}
  Found{items: List<&2, Catalog.Entry>, selected: Nat, first: Nat, notice: String, paging: Paging}
  LocalRows{selected: Nat, first: Nat}
  Rejected{cause: String}

type Location is Data:
  StartPage{}
  SearchPage{query: String}
  BrowsePage{title: String}
  LocalPage{target: Library.Target}
  RecentPage{}

type Page is Data:
  Page{location: Location, content: Content}

type Trail is Data:
  Trail{past: List<&2, Page>, active: Page, future: List<&2, Page>}

def initial() -> Trail:
  Trail{[], Page{StartPage{}, Welcome{}}, []}

def current(trail: Trail) -> Page:
  match trail:
    case Trail{_, page, _}:
      page

def back(trail: Trail) -> Trail:
  match trail:
    case Trail{before <> older, page, future}:
      Trail{older, before, page <> future}
    case unchanged:
      unchanged

def forward(trail: Trail) -> Trail:
  match trail:
    case Trail{past, page, after <> newer}:
      Trail{page <> past, after, newer}
    case unchanged:
      unchanged

def push(trail: Trail, page: Page) -> Trail:
  match trail:
    case Trail{past, active, _}:
      Trail{active <> List.take(&2, Page, past, 63n), page, []}

def available(next: Maybe<&2, Catalog.Continuation>, seen: List<&2, String>, fill: Bool) -> Paging:
  match next:
    case None{}:
      Exhausted{}
    case Some{token}:
      More{token, seen, fill}

def found(result: Catalog.Search) -> Content:
  match result:
    case Catalog.Rows{items}:
      Found{items, 0n, 0n, "", Exhausted{}}
    case Catalog.RowsOverIpv4{items}:
      Found{items, 0n, 0n, "Retried over IPv4.", Exhausted{}}
    case Catalog.PlaylistRows{items, next, notice}:
      Found{items, 0n, 0n, notice, available(next, [], True{})}
    case Catalog.SearchFailed{cause}:
      Rejected{cause}

def fill_if(same: Bool, saved: Nat, result: Catalog.Search) -> Content:
  match same:
    case True{}:
      found(result)
    case False{}:
      Awaiting{saved}

def seen_token(seen: List<&2, String>, +token: String) -> Bool:
  match seen:
    case Nil{}:
      False{}
    case value <> rest:
      String.eq(token, value) || seen_token(rest, token)

def repeated(next: Maybe<&2, Catalog.Continuation>, seen: List<&2, String>) -> Bool:
  match next:
    case Some{Catalog.Continuation{token}}:
      seen_token(seen, token)
    case None{}:
      False{}

def has_rows(items: List<&2, Catalog.Entry>) -> Bool:
  match items:
    case Nil{}:
      False{}
    case _:
      True{}

def append_rows(cycle: Bool, items: List<&2, Catalog.Entry>, index: Nat, first: Nat, notice: String, paging: Paging) -> Content:
  match cycle:
    case True{}:
      Found{items, index, first, "YouTube Music repeated a playlist continuation.", Exhausted{}}
    case False{}:
      Found{items, index, first, notice, paging}

def append_reply(answer: Catalog.Search, +token: Catalog.Continuation, +seen: List<&2, String>, items: List<&2, Catalog.Entry>, index: Nat, first: Nat, notice: String) -> Content:
  match answer token:
    case Catalog.PlaylistRows{+more, +next, note} Catalog.Continuation{value}:
      +used : List<&2, String> = value <> seen
      append_rows(repeated(next, used), List.append(&2, Catalog.Entry, items, more), index, first, note, available(next, used, has_rows(more)))
    case Catalog.SearchFailed{cause} _:
      Found{items, index, first, notice, PageFailed{token, seen, cause}}
    case _ _:
      Found{items, index, first, notice, PageFailed{token, seen, "Unexpected playlist response."}}

def append_if(same: Bool, answer: Catalog.Search, +paging: Paging, items: List<&2, Catalog.Entry>, index: Nat, first: Nat, notice: String) -> Content:
  match same paging:
    case True{} Fetching{token, seen, _}:
      append_reply(answer, token, seen, items, index, first, notice)
    case _ _:
      Found{items, index, first, notice, paging}

def receive_page(page: Page, ticket: Nat, answer: Catalog.Search) -> Page:
  match page:
    case Page{query, Awaiting{+saved}}:
      Page{query, fill_if(Nat.is_eq(saved, ticket), saved, answer)}
    case Page{query, Found{items, index, first, notice, Fetching{token, seen, +saved}}}:
      Page{query, append_if(Nat.is_eq(saved, ticket), answer, Fetching{token, seen, saved}, items, index, first, notice)}
    case other:
      other

def receive_pages(pages: List<&2, Page>, +ticket: Nat, +answer: Catalog.Search) -> List<&2, Page>:
  match pages:
    case Nil{}:
      []
    case page <> rest:
      receive_page(page, ticket, answer) <> receive_pages(rest, ticket, answer)

def resolve(trail: Trail, +ticket: Nat, +answer: Catalog.Search) -> Trail:
  match trail:
    case Trail{past, active, future}:
      Trail{receive_pages(past, ticket, answer), receive_page(active, ticket, answer), receive_pages(future, ticket, answer)}

def songs(items: List<&2, Music.Track>) -> List<&2, Catalog.Entry>:
  match items:
    case Nil{}:
      []
    case track <> rest:
      Catalog.Song{track} <> songs(rest)

def show_tracks(result: Maybe<&2, List<&2, Music.Track>>, index: Nat, first: Nat) -> Content:
  match result:
    case None{}:
      Rejected{"Playlist no longer exists."}
    case Some{items}:
      Found{songs(items), index, first, "", Exhausted{}}

def show_liked(db: Library.Library, index: Nat, first: Nat) -> Content:
  match db:
    case Library.Library{_, tracks, _, _}:
      Found{songs(tracks), index, first, "", Exhausted{}}

def show_local(target: Library.Target, db: Library.Library, index: Nat, first: Nat) -> Content:
  match target:
    case Library.Liked{}:
      show_liked(db, index, first)
    case Library.Custom{id}:
      show_tracks(Library.tracks(db, Library.Custom{id}), index, first)
    case Library.Artist{_}:
      Rejected{"Favorite artist opens its catalog page."}
    case Library.RecentlyPlayed{}:
      Rejected{"Recently Played is read-only."}

def materialize(page: Page, db: Library.Library) -> Page:
  match page:
    case Page{LocalPage{+target}, LocalRows{index, first}}:
      Page{LocalPage{target}, show_local(target, db, index, first)}
    case unchanged:
      unchanged

def replace_cursor(page: Page, index: Nat, first: Nat) -> Page:
  match page:
    case Page{location, Found{items, _, _, notice, paging}}:
      Page{location, Found{items, index, first, notice, paging}}
    case Page{location, LocalRows{_, _}}:
      Page{location, LocalRows{index, first}}
    case unchanged:
      unchanged

type Position is Data:
  ClampList{}
  SelectRow{key: Keys.Key}
  SelectIndex{index: Nat}
  ScrollList{down: Bool}

def positioned(action: Position, page: Page, +items: List<&2, Catalog.Entry>, +index: Nat, +first: Nat, +visible: Nat) -> Page:
  match action:
    case ClampList{}:
      +clamped = Selection.clamp(List.length(&2, Catalog.Entry, items), index)
      +chosen = Rows.selectable_index(True{}, items, clamped)
      replace_cursor(page, chosen, Selection.clamp_first(Rows.total(items), visible, first))
    case SelectRow{+key}:
      +count = List.length(&2, Catalog.Entry, items)
      +requested = Selection.clamp(count, Rows.requested(key, items, index, visible, count))
      +chosen = Rows.selectable_index(Rows.forward_key(key), items, requested)
      +start = Selection.clamp_first(Rows.total(items), visible, first)
      replace_cursor(page, chosen, Rows.reveal(visible, Rows.locate(items, chosen, 0n), start))
    case SelectIndex{chosen}:
      +clamped = Selection.clamp(List.length(&2, Catalog.Entry, items), chosen)
      replace_cursor(page, Rows.selectable_index(True{}, items, clamped), first)
    case ScrollList{down}:
      replace_cursor(page, index, Selection.scroll(down, first, Rows.total(items), visible))

def position_page(display: Page, page: Page, action: Position, visible: Nat) -> Page:
  match display:
    case Page{_, Found{items, index, first, _, _}}:
      positioned(action, page, items, index, first, visible)
    case _:
      page

def position(trail: Trail, db: Library.Library, action: Position, visible: Nat) -> Trail:
  match trail:
    case Trail{past, +page, future}:
      Trail{past, position_page(materialize(page, db), page, action, visible), future}

def selected(page: Page) -> Maybe<&2, Catalog.Entry>:
  match page:
    case Page{_, Found{items, index, _, _, _}}:
      List.get(&2, Catalog.Entry, items, index)
    case _:
      None{}

def page_notice(paging: Paging, notice: String) -> String:
  match paging:
    case Fetching{_, _, _}:
      "Loading more tracks..."
    case PageFailed{_, _, cause}:
      "Scroll down to retry: " ++ cause
    case _:
      notice

def wanted(paging: Paging, near_end: Bool, short: Bool) -> Maybe<&2, +Sigma<Catalog.Continuation, _ => List<&2, String>>>:
  match paging near_end short:
    case More{token, seen, _} True{} _:
      Some{(token, seen)}
    case More{token, seen, True{}} _ True{}:
      Some{(token, seen)}
    case PageFailed{token, seen, _} True{} _:
      Some{(token, seen)}
    case _ _ _:
      None{}

def stage_more(choice: Maybe<&2, +Sigma<Catalog.Continuation, _ => List<&2, String>>>, +ticket: Nat, context: Location, items: List<&2, Catalog.Entry>, index: Nat, first: Nat, notice: String, past: List<&2, Page>, future: List<&2, Page>) -> Maybe<&2, +Sigma<Catalog.Continuation, _ => Trail>>:
  match choice:
    case Some{(+token, seen)}:
      Some{(token, Trail{past, Page{context, Found{items, index, first, notice, Fetching{token, seen, ticket}}}, future})}
    case None{}:
      None{}

def request_more(trail: Trail, ticket: Nat, +visible: Nat, toward_end: Bool) -> Maybe<&2, +Sigma<Catalog.Continuation, _ => Trail>>:
  match trail visible:
    case Trail{_, Page{_, Found{_, _, _, _, Exhausted{}}}, _} _:
      None{}
    case Trail{past, Page{location, Found{+items, index, +first, notice, paging}}, future} 1n+rest:
      +count = Rows.total(items)
      +room : Nat = 1n+rest
      +near_end = toward_end && Nat.is_le(count, Nat.add(Nat.add(first, room), Selection.wheel_rows()))
      stage_more(wanted(paging, near_end, Nat.is_lt(count, room)), ticket, location, items, index, first, notice, past, future)
    case _ _:
      None{}
