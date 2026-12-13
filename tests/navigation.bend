import Base
import ../src/application/navigation.bend as Navigation
import ../src/catalog.bend as Catalog
import ../src/composition/history.bend as Session
import ../src/history.bend as History
import ../src/keys.bend as Keys
import ../src/selection.bend as Selection
import ../src/presentation/input_map.bend as InputMap
import ../src/library.bend as Library
import ../src/ytmusic.bend as Music

def track(id: String, title: String) -> Music.Track:
  Music.Track{Music.TrackId{id}, title, "Artist", None{}, None{}, None{}}

def entry_id(found: Maybe<&2, Catalog.Entry>) -> String:
  match found:
    case Some{Catalog.Song{Music.Track{Music.TrackId{id}, _, _, _, _, _}}}:
      id
    case _:
      ""

def checked(result: Session.Changed()) -> IO(History.Trail):
  match result:
    case (trail, ""):
      IO.pure(History.Trail, trail)
    case (_, cause):
      IO.die(History.Trail, 1, cause)

def track_id(found: Maybe<&2, Music.Track>) -> String:
  match found:
    case Some{Music.Track{Music.TrackId{id}, _, _, _, _, _}}:
      id
    case _:
      ""

def projected_id(projection: List<&2, Music.Track> & Nat) -> String:
  (tracks, index) = projection
  track_id(List.get(&2, Music.Track, tracks, index))

def page_count(page: History.Page) -> Nat:
  match page:
    case History.Page{_, History.Found{items, _, _, _, _}}:
      List.length(&2, Catalog.Entry, items)
    case _:
      0n

def is_start_page(page: History.Page) -> Bool:
  match page:
    case History.Page{History.StartPage{}, History.Welcome{}}:
      True{}
    case _:
      False{}

def is_custom_page(page: History.Page, wanted: U32) -> Bool:
  match page:
    case History.Page{History.LocalPage{Library.Custom{id}}, _}:
      U32.is_eq(id, wanted)
    case _:
      False{}

def search_query(page: History.Page) -> String:
  match page:
    case History.Page{History.SearchPage{query}, _}:
      query
    case _:
      ""

def expect(ok: Bool, message: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def maps_previous(found: Maybe<&2, Selection.Move>) -> Bool:
  match found:
    case Some{Selection.Previous{}}:
      True{}
    case _:
      False{}

def maps_next_page(found: Maybe<&2, Selection.Move>) -> Bool:
  match found:
    case Some{Selection.NextPage{}}:
      True{}
    case _:
      False{}

def maps_last(found: Maybe<&2, Selection.Move>) -> Bool:
  match found:
    case Some{Selection.Last{}}:
      True{}
    case _:
      False{}

def maps_back(found: Maybe<&2, Navigation.Intent>) -> Bool:
  match found:
    case Some{Navigation.Back{}}:
      True{}
    case _:
      False{}

def maps_forward(found: Maybe<&2, Navigation.Intent>) -> Bool:
  match found:
    case Some{Navigation.Forward{}}:
      True{}
    case _:
      False{}

def verify_input_mapping() -> IO(Unit):
  do IO<Unit>:
    expect(maps_previous(InputMap.selection_move(Keys.Up{})), "Up was not mapped to Previous.")
    expect(maps_next_page(InputMap.selection_move(Keys.PageDown{})), "PageDown was not mapped to NextPage.")
    expect(maps_last(InputMap.selection_move(Keys.End{})), "End was not mapped to Last.")
    expect(maps_back(InputMap.navigation_intent(Keys.Left{})), "Left was not mapped to Back.")
    expect(maps_forward(InputMap.navigation_intent(Keys.Right{})), "Right was not mapped to Forward.")
    expect(Navigation.toward_end(Some{Navigation.Select{Selection.Next{}}}), "Down did not trigger near-end pagination policy.")
    expect(Navigation.toward_end(Some{Navigation.Select{Selection.NextPage{}}}), "PageDown did not trigger near-end pagination policy.")
    expect(Bool.not(Navigation.toward_end(Some{Navigation.Select{Selection.Previous{}}})), "Up incorrectly triggered near-end pagination policy.")
    expect(Bool.not(Maybe.is_some(&2, Navigation.Intent, InputMap.navigation_intent(Keys.Character{'x'}))), "An unrelated key created a navigation intent.")

def verify_open_local() -> IO(Unit):
  do IO<Unit>:
    +a : Music.Track = track("AAAAAAAAAAA", "A")
    +b : Music.Track = track("BBBBBBBBBBB", "B")
    +db : Library.Library = Library.Library{2, [], [], [Library.Playlist{1, "Mix", [a, b]}]}
    opened : Session.Changed() <- Session.open_local(History.initial(), Some{Library.Custom{1}})
    +trail : History.Trail <- checked(opened)
    +page : History.Page = Navigation.current_page(trail, db)
    expect(Nat.is_eq(page_count(page), 2n), "Opening a local playlist did not materialize its tracks.")
    expect(String.eq(entry_id(History.selected(page)), "AAAAAAAAAAA"), "A newly opened local playlist did not start at its first track.")
    expect(String.eq(projected_id(Navigation.playback_rows(page)), "AAAAAAAAAAA"), "Playback queue was not captured from the materialized local playlist.")
    expect(is_custom_page(History.current(trail), 1), "Opening a local playlist did not push its target into History.")

def verify_local_target() -> IO(Unit):
  do IO<Unit>:
    +target : Library.Target = Library.Custom{42}
    expect(Maybe.is_some(&2, Library.Target, Navigation.active_local(History.LocalPage{target})), "A LocalPage did not resolve to its Library target.")
    expect(Bool.not(Maybe.is_some(&2, Library.Target, Navigation.active_local(History.SearchPage{"query"}))), "A SearchPage was incorrectly treated as a local Library page.")
    opened : Session.Changed() <- Session.open_local(History.initial(), None{})
    unchanged : History.Trail <- checked(opened)
    expect(is_start_page(History.current(unchanged)), "Opening no local target unexpectedly changed the history.")

def verify_history_movement() -> IO(Unit):
  do IO<Unit>:
    +db : Library.Library = Library.empty()
    +first : History.Page = History.Page{History.SearchPage{"first"}, History.found(Catalog.Rows{[]})}
    +second : History.Page = History.Page{History.SearchPage{"second"}, History.found(Catalog.Rows{[]})}
    opened : Session.Changed() <- Session.push(History.initial(), first)
    first_trail : History.Trail <- checked(opened)
    opened_second : Session.Changed() <- Session.push(first_trail, second)
    trail : History.Trail <- checked(opened_second)
    moved_back : Session.Changed() <- Session.navigate(Some{Navigation.Back{}}, trail, 10n, db)
    +back : History.Trail <- checked(moved_back)
    expect(String.eq(search_query(History.current(back)), "first"), "Left did not move to the previous History page.")
    moved_forward : Session.Changed() <- Session.navigate(Some{Navigation.Forward{}}, back, 10n, db)
    +forward : History.Trail <- checked(moved_forward)
    expect(String.eq(search_query(History.current(forward)), "second"), "Right did not move to the next History page.")
    stayed : Session.Changed() <- Session.navigate(None{}, forward, 10n, db)
    unchanged : History.Trail <- checked(stayed)
    expect(String.eq(search_query(History.current(unchanged)), "second"), "A non-navigation key changed the History page.")

def verify_projection(projection: List<&2, Music.Track> & Nat) -> IO(Unit):
  match projection:
    case (+tracks, index):
      do IO<Unit>:
        expect(Nat.is_eq(List.length(&2, Music.Track, tracks), 2n), "Catalog projection did not exclude non-track entries from the playback queue.")
        expect(String.eq(track_id(List.get(&2, Music.Track, tracks, index)), "BBBBBBBBBBB"), "Catalog projection did not preserve the selected song's index.")

def verify_catalog_queue_projection() -> IO(Unit):
  do IO<Unit>:
    +a : Music.Track = track("AAAAAAAAAAA", "A")
    +b : Music.Track = track("BBBBBBBBBBB", "B")
    +page : History.Page = History.Page{History.SearchPage{"mixed"}, History.Found{
      [Catalog.Artist{Catalog.ArtistId{"artist"}, "Artist", "", None{}},
       Catalog.Song{a},
       Catalog.Playlist{Catalog.PlaylistId{"playlist"}, "Playlist", "", None{}},
       Catalog.Song{b}], 3n, 0n, "", History.Exhausted{}}}
    verify_projection(Navigation.playback_rows(page))

def verify_row_selection() -> IO(Unit):
  do IO<Unit>:
    +a : Music.Track = track("AAAAAAAAAAA", "A")
    +b : Music.Track = track("BBBBBBBBBBB", "B")
    +c : Music.Track = track("CCCCCCCCCCC", "C")
    +db : Library.Library = Library.empty()
    +page : History.Page = History.Page{History.SearchPage{"rows"}, History.found(Catalog.Rows{[Catalog.Song{a}, Catalog.Song{b}, Catalog.Song{c}]})}
    +trail : History.Trail = History.Trail{[], page, []}
    next : Session.Changed() <- Session.navigate(Some{Navigation.Select{Selection.Next{}}}, trail, 10n, db)
    moved : History.Trail <- checked(next)
    expect(String.eq(entry_id(History.selected(History.current(moved))), "BBBBBBBBBBB"), "Down did not move selection to the next result.")
    next_page : Session.Changed() <- Session.navigate(Some{Navigation.Select{Selection.NextPage{}}}, trail, 2n, db)
    page_down : History.Trail <- checked(next_page)
    expect(String.eq(entry_id(History.selected(History.current(page_down))), "CCCCCCCCCCC"), "PageDown did not use the visible row count.")
def main() -> IO(Unit):
  do IO<Unit>:
    verify_input_mapping()
    verify_open_local()
    verify_local_target()
    verify_history_movement()
    verify_catalog_queue_projection()
    verify_row_selection()
    IO.print("Navigation tests passed.")
