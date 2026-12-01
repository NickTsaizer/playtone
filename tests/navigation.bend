import Base
import ../src/application/navigation.bend as Navigation
import ../src/catalog.bend as Catalog
import ../src/controls.bend as Controls
import ../src/history.bend as History
import ../src/keys.bend as Keys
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

def queue_id(found: Maybe<&2, Music.Track>) -> String:
  match found:
    case Some{Music.Track{Music.TrackId{id}, _, _, _, _, _}}:
      id
    case _:
      ""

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

def verify_open_local() -> IO(Unit):
  do IO<Unit>:
    +a : Music.Track = track("AAAAAAAAAAA", "A")
    +b : Music.Track = track("BBBBBBBBBBB", "B")
    +db : Library.Library = Library.Library{2, [], [], [Library.Playlist{1, "Mix", [a, b]}]}
    +trail : History.Trail = Navigation.open_local(History.initial(), Some{Library.Custom{1}})
    +page : History.Page = Navigation.current_page(trail, db)
    expect(Nat.is_eq(page_count(page), 2n), "Opening a local playlist did not materialize its tracks.")
    expect(String.eq(entry_id(History.selected(page)), "AAAAAAAAAAA"), "A newly opened local playlist did not start at its first track.")
    expect(String.eq(queue_id(Controls.queue_current(Navigation.queue_of(page))), "AAAAAAAAAAA"), "Playback queue was not captured from the materialized local playlist.")
    expect(is_custom_page(History.current(trail), 1), "Opening a local playlist did not push its target into History.")

def verify_local_target() -> IO(Unit):
  do IO<Unit>:
    +target : Library.Target = Library.Custom{42}
    expect(Maybe.is_some(&2, Library.Target, Navigation.active_local(History.LocalPage{target})), "A LocalPage did not resolve to its Library target.")
    expect(Bool.not(Maybe.is_some(&2, Library.Target, Navigation.active_local(History.SearchPage{"query"}))), "A SearchPage was incorrectly treated as a local Library page.")
    +unchanged : History.Trail = Navigation.open_local(History.initial(), None{})
    expect(is_start_page(History.current(unchanged)), "Opening no local target unexpectedly changed the history.")

def verify_history_movement() -> IO(Unit):
  do IO<Unit>:
    +db : Library.Library = Library.empty()
    +first : History.Page = History.Page{History.SearchPage{"first"}, History.found(Catalog.Rows{[]})}
    +second : History.Page = History.Page{History.SearchPage{"second"}, History.found(Catalog.Rows{[]})}
    +trail : History.Trail = History.push(History.push(History.initial(), first), second)
    +back : History.Trail = Navigation.navigate(False{}, Keys.Left{}, trail, 10n, db)
    +forward : History.Trail = Navigation.navigate(False{}, Keys.Right{}, back, 10n, db)
    +unchanged : History.Trail = Navigation.navigate(False{}, Keys.Down{}, trail, 10n, db)
    expect(String.eq(search_query(History.current(back)), "first"), "Left did not move to the previous History page.")
    expect(String.eq(search_query(History.current(forward)), "second"), "Right did not move to the next History page.")
    expect(String.eq(search_query(History.current(unchanged)), "second"), "A non-navigation key changed the History page.")

def verify_row_selection() -> IO(Unit):
  do IO<Unit>:
    +a : Music.Track = track("AAAAAAAAAAA", "A")
    +b : Music.Track = track("BBBBBBBBBBB", "B")
    +c : Music.Track = track("CCCCCCCCCCC", "C")
    +db : Library.Library = Library.empty()
    +page : History.Page = History.Page{History.SearchPage{"rows"}, History.found(Catalog.Rows{[Catalog.Song{a}, Catalog.Song{b}, Catalog.Song{c}]})}
    +trail : History.Trail = History.push(History.initial(), page)
    +moved : History.Trail = Navigation.navigate(True{}, Keys.Down{}, trail, 10n, db)
    expect(String.eq(entry_id(History.selected(History.current(moved))), "BBBBBBBBBBB"), "Down did not move selection to the next result.")
    +page_down : History.Trail = Navigation.navigate(True{}, Keys.PageDown{}, trail, 2n, db)
    expect(String.eq(entry_id(History.selected(History.current(page_down))), "CCCCCCCCCCC"), "PageDown did not use the visible row count.")
    
def main() -> IO(Unit):
  do IO<Unit>:
    verify_open_local()
    verify_local_target()
    verify_history_movement()
    verify_row_selection()
    IO.print("Navigation tests passed.")
