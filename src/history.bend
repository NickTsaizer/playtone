import Base
import ./catalog.bend as Catalog
import ./library.bend as Library
import ./result_rows.bend as Rows
import ./ytmusic.bend as Music
import ./selection.bend as Selection

type Paging is Data:
  Exhausted{}
  More{next: Catalog.Continuation, seen: List<&2, String>, fill: Bool, sources: List<&2, Catalog.RadioSource>, blocked: List<&2, Music.TrackId>, radio_seen: List<&2, Music.TrackId>}
  Fetching{next: Catalog.Continuation, seen: List<&2, String>, ticket: Nat, sources: List<&2, Catalog.RadioSource>, blocked: List<&2, Music.TrackId>, radio_seen: List<&2, Music.TrackId>}
  PageFailed{next: Catalog.Continuation, seen: List<&2, String>, cause: String, sources: List<&2, Catalog.RadioSource>, blocked: List<&2, Music.TrackId>, radio_seen: List<&2, Music.TrackId>}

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

type MoreRequest is Data:
  MoreRequest{next: Maybe<&2, Catalog.Continuation>, sources: List<&2, Catalog.RadioSource>, blocked: List<&2, Music.TrackId>, radio_seen: List<&2, Music.TrackId>}

type Staged is Data:
  Staged{request: MoreRequest, trail: Trail}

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
      More{token, seen, fill, [], [], []}

def has_track_id(items: List<&2, Music.TrackId>, +id: Music.TrackId) -> Bool:
  match items:
    case Nil{}:
      False{}
    case value <> rest:
      Library.same_id(value, id) || has_track_id(rest, id)

def entry_ids(items: List<&2, Catalog.Entry>) -> List<&2, Music.TrackId>:
  match items:
    case Nil{}:
      []
    case Catalog.Song{track} <> rest:
      Library.track_id(track) <> entry_ids(rest)
    case _ <> rest:
      entry_ids(rest)

def prepend_radio_song(skip: Bool, track: Music.Track, tail: List<&2, Catalog.Entry>) -> List<&2, Catalog.Entry>:
  match skip:
    case True{}:
      tail
    case False{}:
      Catalog.Song{track} <> tail

def filter_radio_entries(items: List<&2, Catalog.Entry>, +blocked: List<&2, Music.TrackId>, +seen: List<&2, Music.TrackId>) -> List<&2, Catalog.Entry>:
  match items:
    case Nil{}:
      []
    case Catalog.Song{+track} <> +rest:
      +id = Library.track_id(track)
      +skip = has_track_id(blocked, id) || has_track_id(seen, id)
      +next_seen = Bool.pick(List<&2, Music.TrackId>, skip, seen, id <> seen)
      +tail = filter_radio_entries(rest, blocked, next_seen)
      prepend_radio_song(skip, track, tail)
    case entry <> +rest:
      entry <> filter_radio_entries(rest, blocked, seen)

def bounded_seen(+ids: List<&2, Music.TrackId>) -> List<&2, Music.TrackId>:
  List.drop(&2, Music.TrackId, ids, Nat.sub(List.length(&2, Music.TrackId, ids), Nat.min(512n, List.length(&2, Music.TrackId, ids))))

def radio_has_next(sources: List<&2, Catalog.RadioSource>) -> Bool:
  match sources:
    case Nil{}:
      False{}
    case Catalog.RadioSource{_, Some{_}, _} <> _:
      True{}
    case _ <> rest:
      radio_has_next(rest)

def found(result: Catalog.Search) -> Content:
  match result:
    case Catalog.Rows{items}:
      Found{items, 0n, 0n, "", Exhausted{}}
    case Catalog.RowsOverIpv4{items}:
      Found{items, 0n, 0n, "Retried over IPv4.", Exhausted{}}
    case Catalog.PlaylistRows{+items, +next, +notice, +sources, +blocked}:
      match sources:
        case Nil{}:
          Found{items, 0n, 0n, notice, available(next, [], True{})}
        case _:
          +filtered = filter_radio_entries(items, blocked, [])
          +radio_seen = bounded_seen(entry_ids(filtered))
          Bool.pick(Content, radio_has_next(sources),
            Found{filtered, 0n, 0n, notice, More{Catalog.Continuation{""}, [], True{}, sources, blocked, radio_seen}},
            Found{filtered, 0n, 0n, notice, Exhausted{}})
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
    case Catalog.PlaylistRows{+more, +next, note, _, _} Catalog.Continuation{value}:
      +used : List<&2, String> = value <> seen
      append_rows(repeated(next, used), List.append(&2, Catalog.Entry, items, more), index, first, note, available(next, used, has_rows(more)))
    case Catalog.SearchFailed{cause} _:
      Found{items, index, first, notice, PageFailed{token, seen, cause, [], [], []}}
    case _ _:
      Found{items, index, first, notice, PageFailed{token, seen, "Unexpected playlist response.", [], [], []}}

def radio_reply_paging(+sources: List<&2, Catalog.RadioSource>, +blocked: List<&2, Music.TrackId>, +seen: List<&2, Music.TrackId>, +filtered: List<&2, Catalog.Entry>) -> Paging:
  +updated_seen = bounded_seen(List.append(&2, Music.TrackId, seen, entry_ids(filtered)))
  Bool.pick(Paging, radio_has_next(sources),
    More{Catalog.Continuation{""}, [], True{}, sources, blocked, updated_seen},
    Exhausted{})

def append_radio_reply(answer: Catalog.Search, +sources: List<&2, Catalog.RadioSource>, +blocked: List<&2, Music.TrackId>, +seen: List<&2, Music.TrackId>, items: List<&2, Catalog.Entry>, index: Nat, first: Nat, notice: String) -> Content:
  match answer:
    case Catalog.PlaylistRows{+more, _, note, +next_sources, _}:
      +filtered = filter_radio_entries(more, blocked, seen)
      +paging = radio_reply_paging(next_sources, blocked, seen, filtered)
      append_rows(False{}, List.append(&2, Catalog.Entry, items, filtered), index, first, note, paging)
    case Catalog.SearchFailed{cause}:
      Found{items, index, first, notice, PageFailed{Catalog.Continuation{""}, [], cause, sources, blocked, seen}}
    case _:
      Found{items, index, first, notice, PageFailed{Catalog.Continuation{""}, [], "Unexpected radio response.", sources, blocked, seen}}

def append_radio_or_playlist(is_radio: Bool, answer: Catalog.Search, token: Catalog.Continuation, seen: List<&2, String>, sources: List<&2, Catalog.RadioSource>, blocked: List<&2, Music.TrackId>, radio_seen: List<&2, Music.TrackId>, items: List<&2, Catalog.Entry>, index: Nat, first: Nat, notice: String) -> Content:
  match is_radio:
    case True{}:
      append_radio_reply(answer, sources, blocked, radio_seen, items, index, first, notice)
    case False{}:
      append_reply(answer, token, seen, items, index, first, notice)

def append_if(same: Bool, answer: Catalog.Search, +paging: Paging, items: List<&2, Catalog.Entry>, index: Nat, first: Nat, notice: String) -> Content:
  match same paging:
    case True{} Fetching{token, seen, _, sources, blocked, radio_seen}:
      append_radio_or_playlist(Nat.is_gt(List.length(&2, Catalog.RadioSource, sources), 0n), answer, token, seen, sources, blocked, radio_seen, items, index, first, notice)
    case _ _:
      Found{items, index, first, notice, paging}

def receive_page(page: Page, ticket: Nat, answer: Catalog.Search) -> Page:
  match page:
    case Page{query, Awaiting{+saved}}:
      Page{query, fill_if(Nat.is_eq(saved, ticket), saved, answer)}
    case Page{query, Found{items, index, first, notice, Fetching{token, seen, +saved, sources, blocked, radio_seen}}}:
      Page{query, append_if(Nat.is_eq(saved, ticket), answer, Fetching{token, seen, saved, sources, blocked, radio_seen}, items, index, first, notice)}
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
  SelectRow{movement: Selection.Move}
  SelectIndex{index: Nat}
  ScrollList{down: Bool}

def positioned(action: Position, page: Page, +items: List<&2, Catalog.Entry>, +index: Nat, +first: Nat, +visible: Nat) -> Page:
  match action:
    case ClampList{}:
      +clamped = Selection.clamp(List.length(&2, Catalog.Entry, items), index)
      +chosen = Rows.selectable_index(True{}, items, clamped)
      replace_cursor(page, chosen, Selection.clamp_first(Rows.total(items), visible, first))
    case SelectRow{+movement}:
      +count = List.length(&2, Catalog.Entry, items)
      +requested = Selection.clamp(count, Rows.requested(movement, items, index, visible, count))
      +chosen = Rows.selectable_index(Rows.forward_move(movement), items, requested)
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
    case Fetching{_, _, _, Nil{}, _, _}:
      "Loading more tracks..."
    case Fetching{_, _, _, _ <> _, _, _}:
      "Loading more radio recommendations..."
    case PageFailed{_, _, cause, Nil{}, _, _}:
      "Scroll down to retry: " ++ cause
    case PageFailed{_, _, cause, _ <> _, _, _}:
      "Scroll down to retry radio: " ++ cause
    case _:
      notice

def wanted(paging: Paging, near_end: Bool, short: Bool) -> Maybe<&2, MoreRequest>:
  match paging near_end short:
    case More{token, seen, _, Nil{}, _, _} True{} _:
      Some{MoreRequest{Some{token}, [], [], []}}
    case More{token, seen, True{}, Nil{}, _, _} _ True{}:
      Some{MoreRequest{Some{token}, [], [], []}}
    case PageFailed{token, seen, _, Nil{}, _, _} True{} _:
      Some{MoreRequest{Some{token}, [], [], []}}
    case More{_, _, _, sources, blocked, radio_seen} True{} _:
      Some{MoreRequest{None{}, sources, blocked, radio_seen}}
    case More{_, _, True{}, sources, blocked, radio_seen} _ True{}:
      Some{MoreRequest{None{}, sources, blocked, radio_seen}}
    case PageFailed{_, _, _, sources, blocked, radio_seen} True{} _:
      Some{MoreRequest{None{}, sources, blocked, radio_seen}}
    case _ _ _:
      None{}

def stage_more(choice: Maybe<&2, MoreRequest>, +ticket: Nat, context: Location, items: List<&2, Catalog.Entry>, index: Nat, first: Nat, notice: String, past: List<&2, Page>, future: List<&2, Page>) -> Maybe<&2, Staged>:
  match choice:
    case Some{MoreRequest{Some{+token}, _, _, _}}:
      +request : MoreRequest = MoreRequest{Some{token}, [], [], []}
      Some{Staged{request, Trail{past, Page{context, Found{items, index, first, notice, Fetching{token, [], ticket, [], [], []}}}, future}}}
    case Some{MoreRequest{None{}, +sources, +blocked, +radio_seen}}:
      +request : MoreRequest = MoreRequest{None{}, sources, blocked, radio_seen}
      Some{Staged{request, Trail{past, Page{context, Found{items, index, first, notice, Fetching{Catalog.Continuation{""}, [], ticket, sources, blocked, radio_seen}}}, future}}}
    case None{}:
      None{}

def request_more(trail: Trail, ticket: Nat, +visible: Nat, toward_end: Bool) -> Maybe<&2, Staged>:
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
