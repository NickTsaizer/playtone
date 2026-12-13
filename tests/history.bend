import Base
import ../src/catalog.bend as Catalog
import ../src/history.bend as History
import ../src/composition/history.bend as Session
import ../src/infrastructure/session_blob.bend as Blob
import ../src/selection.bend as Selection
import ../src/library.bend as Library
import ../src/result_rows.bend as Rows
import ../src/ytmusic.bend as Music

def checked(result: Session.Changed()) -> IO(History.Trail):
  match result:
    case (trail, ""):
      IO.pure(History.Trail, trail)
    case (_, cause):
      IO.die(History.Trail, 1, cause)

def push(trail: History.Trail, page: History.Page) -> IO(History.Trail):
  do IO<History.Trail>:
    result : Session.Changed() <- Session.push(trail, page)
    checked(result)

def move(direction: Session.Direction, trail: History.Trail) -> IO(History.Trail):
  do IO<History.Trail>:
    result : Session.Changed() <- Session.move(direction, trail)
    checked(result)

def resolve(trail: History.Trail, ticket: Nat, reply: Catalog.Search) -> IO(History.Trail):
  do IO<History.Trail>:
    result : Session.Changed() <- Session.resolve(trail, ticket, reply)
    checked(result)

def completed(page: History.Page) -> IO(Unit):
  match page:
    case History.Page{History.SearchPage{"query"}, History.Found{_ <> Nil{}, 0n, 0n, "", History.Exhausted{}}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Forward did not restore the result loaded while away.")

def unchanged(trail: History.Trail) -> IO(Unit):
  match trail:
    case History.Trail{_, History.Page{History.SearchPage{"new"}, History.Awaiting{2n}}, Nil{}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "A discarded branch overwrote the new query or returned to Forward history.")

def same_offset(ok: Bool) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, "Scrolling did not preserve or adjust the offset as required by the viewport.")

def positioned(page: History.Page, offset: Nat) -> IO(Unit):
  match page:
    case History.Page{History.SearchPage{"query"}, History.Found{_, 4n, first, _, _}}:
      same_offset(Nat.is_eq(first, offset))
    case _:
      IO.die(Unit, 1, "Returning to a page lost its selected row.")

def failure_content(page: History.Page) -> IO(Unit):
  match page:
    case History.Page{History.SearchPage{"query"}, History.Rejected{"offline"}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Provider failure was lost or turned into empty results.")

def empty_content(page: History.Page) -> IO(Unit):
  match page:
    case History.Page{History.SearchPage{"query"}, History.Found{Nil{}, 0n, 0n, "", History.Exhausted{}}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Empty results were not retained as a distinct loaded page.")

def staged(result: Maybe<&2, History.Staged>) -> IO(History.Trail):
  match result:
    case Some{History.Staged{History.MoreRequest{Some{Catalog.Continuation{"next"}}, _, _, _}, trail}}:
      IO.pure(History.Trail, trail)
    case _:
      IO.die(History.Trail, 1, "Expected the saved continuation to be requested.")

def no_request(result: Maybe<&2, History.Staged>, message: String) -> IO(Unit):
  match result:
    case None{}:
      IO.pure(Unit, Unit{})
    case Some{_}:
      IO.die(Unit, 1, message)

def last_row(row: Maybe<&2, Catalog.Entry>) -> IO(Unit):
  match row:
    case Some{Catalog.Song{Music.Track{Music.TrackId{"PLNEXT00001"}, _, _, _, _, _}}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "A continuation did not append its new track after the existing rows.")

def loaded_page(page: History.Page) -> IO(Unit):
  match page:
    case History.Page{_, History.Found{+items, 0n, 3n, note, History.Exhausted{}}}:
      do IO<Unit>:
        same_offset(Nat.is_eq(List.length(&2, Catalog.Entry, items), 7n) && String.eq(note, "YouTube Music repeated a playlist continuation."))
        last_row(List.last(&2, Catalog.Entry, items))
    case _:
      IO.die(Unit, 1, "Continuation changed the viewport or failed to stop on a repeated token.")

def appended(+trail: History.Trail) -> IO(Unit):
  match trail:
    case History.Trail{_, History.Page{History.StartPage{}, History.Welcome{}}, [_]}:
      do IO<Unit>:
        restored : History.Trail <- move(Session.Forward{}, trail)
        loaded_page(History.current(restored))
    case _:
      IO.die(Unit, 1, "Continuation selected a page in Forward history.")

def paging(+row: Catalog.Entry) -> IO(Unit):
  do IO<Unit>:
    +rows : List<&2, Catalog.Entry> = List.replicate(Catalog.Entry, 6n, row)
    +next : Maybe<&2, Catalog.Continuation> = Some{Catalog.Continuation{"next"}}
    +trail : History.Trail <- push(History.initial(), History.Page{History.BrowsePage{"Playlist"}, History.found(Catalog.PlaylistRows{rows, next, "", [], []})})
    no_request(History.request_more(trail, 1n, 1n, True{}), "Playlist requested more before approaching its end.")
    +scrolled : History.Trail = History.position(trail, Library.empty(), History.ScrollList{True{}}, 1n)
    +pending : History.Trail <- staged(History.request_more(scrolled, 1n, 1n, True{}))
    no_request(History.request_more(pending, 9n, 1n, True{}), "Playlist repeated an in-flight request.")

    +failed : History.Trail <- resolve(pending, 1n, Catalog.SearchFailed{"offline"})
    no_request(History.request_more(failed, 2n, 10n, False{}), "A failed continuation was retried without user input.")
    retry : History.Trail <- staged(History.request_more(failed, 2n, 1n, True{}))
    away : History.Trail <- move(Session.Back{}, retry)
    +new : Catalog.Entry = Catalog.Song{Music.Track{Music.TrackId{"PLNEXT00001"}, "Next", "Artist", None{}, None{}, None{}}}
    +answer : Catalog.Search = Catalog.PlaylistRows{[new], next, "", [], []}
    still_pending : History.Trail <- resolve(away, 1n, answer)
    updated : History.Trail <- resolve(still_pending, 2n, answer)
    appended(updated)

def mixed_cursor(page: History.Page, +index: Nat, +first: Nat) -> IO(Unit):
  match page:
    case History.Page{_, History.Found{_, chosen, offset, _, _}}:
      same_offset(Nat.is_eq(index, chosen) && Nat.is_eq(first, offset))
    case _:
      IO.die(Unit, 1, "Mixed results disappeared during navigation.")

def padding(rows: List<&2, Rows.Lane>) -> IO(Unit):
  match rows:
    case Rows.Padding{0n} <> Rows.Label{0n, Catalog.Artist{_, _, _, _}} <> Rows.Padding{0n} <> Rows.Label{1n, Catalog.Song{_}} <> Rows.Padding{2n} <> Rows.Label{2n, Catalog.Playlist{_, _, _, _}} <> Rows.Padding{2n} <> Rows.Label{3n, Catalog.Song{_}} <> Nil{}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Padding lost its artist or playlist selection index.")

def single_row(rows: List<&2, Rows.Lane>) -> IO(Unit):
  match rows:
    case [Rows.Label{0n, Catalog.Artist{_, _, _, _}}]:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Padding hid the result in a one-row viewport.")

def category_layout(+song: Catalog.Entry) -> IO(Unit):
  do IO<Unit>:
    +first : Catalog.Entry = Catalog.Playlist{Catalog.PlaylistId{"H:"}, "Albums", "", None{}}
    +second : Catalog.Entry = Catalog.Playlist{Catalog.PlaylistId{"H:"}, "Singles & EPs", "", None{}}
    +items : List<&2, Catalog.Entry> = [first, song, second, song]
    same_offset(Nat.is_eq(Rows.total(items), 6n))
    same_offset(Nat.is_eq(Rows.text_row(items, 0n), 1n))
    same_offset(Nat.is_eq(Rows.text_row(items, 2n), 4n))
    same_offset(Nat.is_eq(Rows.selectable_index(True{}, items, 0n), 1n))
    same_offset(Nat.is_eq(Rows.selectable_index(False{}, items, 2n), 1n))
    same_offset(Nat.is_eq(Rows.selectable_index(True{}, items, 2n), 3n))

def mixed(+song: Catalog.Entry) -> IO(Unit):
  do IO<Unit>:
    +artist : Catalog.Entry = Catalog.Artist{Catalog.ArtistId{"UCabcdefghijklmnopqrstuv"}, "Artist", "", None{}}
    +playlist : Catalog.Entry = Catalog.Playlist{Catalog.PlaylistId{"VLPLexample"}, "Playlist", "", None{}}
    +items : List<&2, Catalog.Entry> = [artist, song, playlist, song]
    padding(Rows.visible(items, 0n, 8n))
    single_row(Rows.visible(items, 0n, 1n))
    single_row(Rows.visible(items, 2n, 1n))

    +db : Library.Library = Library.empty()
    start : History.Trail <- push(History.initial(), History.Page{History.SearchPage{"mixed"}, History.found(Catalog.Rows{items})})
    +scrolled : History.Trail = History.position(start, db, History.ScrollList{True{}}, 3n)
    mixed_cursor(History.current(scrolled), 0n, 3n)
    +track : History.Trail = History.position(scrolled, db, History.SelectRow{Selection.Next{}}, 3n)
    mixed_cursor(History.current(track), 1n, 3n)
    +listed : History.Trail = History.position(track, db, History.SelectRow{Selection.NextPage{}}, 3n)
    mixed_cursor(History.current(listed), 2n, 4n)
    +short : History.Trail = History.position(track, db, History.SelectRow{Selection.Next{}}, 2n)
    mixed_cursor(History.current(short), 2n, 4n)
    +bottom : History.Trail = History.position(listed, db, History.SelectRow{Selection.NextPage{}}, 3n)
    mixed_cursor(History.current(bottom), 3n, 5n)
    back : History.Trail <- move(Session.Back{}, bottom)
    restored : History.Trail <- move(Session.Forward{}, back)
    again : History.Trail = History.position(restored, db, History.SelectRow{Selection.PreviousPage{}}, 3n)
    mixed_cursor(History.current(again), 2n, 4n)

def staged_radio(result: Maybe<&2, History.Staged>) -> IO(History.Trail):
  match result:
    case Some{History.Staged{History.MoreRequest{None{}, _, _, _}, trail}}:
      IO.pure(History.Trail, trail)
    case _:
      IO.die(History.Trail, 1, "Expected active radio sources to request another page.")

def radio_last_row(row: Maybe<&2, Catalog.Entry>) -> IO(Unit):
  match row:
    case Some{Catalog.Song{Music.Track{Music.TrackId{"RADIOREC0003"}, _, _, _, _, _}}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Radio continuation did not exclude seen IDs or append the new recommendation.")

def radio_result(page: History.Page) -> IO(Unit):
  match page:
    case History.Page{_, History.Found{+items, 0n, 0n, _, History.Exhausted{}}}:
      do IO<Unit>:
        same_offset(Nat.is_eq(List.length(&2, Catalog.Entry, items), 3n))
        radio_last_row(List.last(&2, Catalog.Entry, items))
    case _:
      IO.die(Unit, 1, "Radio continuation did not finish after every source was exhausted.")

def radio_paging() -> IO(Unit):
  do IO<Unit>:
    +seed : Music.Track = Music.Track{Music.TrackId{"RADIOSEED0001"}, "Seed", "Seed Artist", None{}, None{}, None{}}
    +one : Catalog.Entry = Catalog.Song{Music.Track{Music.TrackId{"RADIOREC0001"}, "One", "Artist", None{}, None{}, None{}}}
    +two : Catalog.Entry = Catalog.Song{Music.Track{Music.TrackId{"RADIOREC0002"}, "Two", "Artist", None{}, None{}, None{}}}
    +three : Catalog.Entry = Catalog.Song{Music.Track{Music.TrackId{"RADIOREC0003"}, "Three", "Artist", None{}, None{}, None{}}}
    +source : Catalog.RadioSource = Catalog.RadioSource{Library.track_id(seed), Some{Catalog.Continuation{"radio-next"}}, []}
    +blocked : List<&2, Music.TrackId> = [Library.track_id(seed)]
    +initial : Catalog.Search = Catalog.PlaylistRows{[Catalog.Song{seed}, one, two], None{}, "", [source], blocked}
    +trail : History.Trail <- push(History.initial(), History.Page{History.BrowsePage{"Track Radio"}, History.found(initial)})
    +pending : History.Trail <- staged_radio(History.request_more(trail, 1n, 2n, True{}))
    +finished_source : Catalog.RadioSource = Catalog.RadioSource{Library.track_id(seed), None{}, ["radio-next"]}
    +next_page : Catalog.Search = Catalog.PlaylistRows{[two, three], None{}, "", [finished_source], blocked}
    updated : History.Trail <- resolve(pending, 1n, next_page)
    radio_result(History.current(updated))

def forward_ref(trail: History.Trail) -> IO(U32):
  match trail:
    case History.Trail{_, _, [History.PageRef{fd, _}]}:
      IO.pure(U32, fd)
    case _:
      IO.die(U32, 1, "Back did not archive the former active page.")

def closed(result: Result<&2, &2, String, String>) -> IO(Unit):
  match result:
    case Fail{_}:
      IO.pure(Unit, Unit{})
    case Done{_}:
      IO.die(Unit, 1, "A discarded history file is still open.")

def verify_retention() -> IO(Unit):
  do IO<Unit>:
    saved : History.Trail <- push(History.initial(), History.Page{History.SearchPage{"discard me"}, History.Awaiting{1n}})
    +away : History.Trail <- move(Session.Back{}, saved)
    fd : U32 <- forward_ref(away)
    branch : History.Trail <- push(away, History.Page{History.SearchPage{"new"}, History.Awaiting{2n}})
    result : Result<&2, &2, String, String> <- Blob.load_page(fd)
    closed(result)
    updated : History.Trail <- resolve(branch, 1n, Catalog.Rows{[]})
    unchanged(updated)

def main() -> IO(Unit):
  do IO<Unit>:
    +row : Catalog.Entry = Catalog.Song{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "Title", "Artist", None{}, None{}, None{}}}
    pending : History.Trail <- push(History.initial(), History.Page{History.SearchPage{"query"}, History.Awaiting{1n}})
    away : History.Trail <- move(Session.Back{}, pending)
    arrived : History.Trail <- resolve(away, 1n, Catalog.Rows{[row]})
    +forward : History.Trail <- move(Session.Forward{}, arrived)
    completed(History.current(forward))
    returned : History.Trail <- move(Session.Back{}, forward)
    branch : History.Trail <- push(returned, History.Page{History.SearchPage{"new"}, History.Awaiting{2n}})
    +stale : History.Trail <- resolve(branch, 1n, Catalog.Rows{[row]})
    unchanged(stale)

    +pending_page : History.Page = History.Page{History.SearchPage{"query"}, History.Awaiting{1n}}
    +result : History.Trail = History.Trail{[], History.receive_page(pending_page, 1n, Catalog.Rows{List.replicate(Catalog.Entry, 6n, row)}), []}
    +db : Library.Library = Library.empty()
    selected : History.Trail = History.position(History.position(result, db, History.SelectRow{Selection.Last{}}, 2n), db, History.SelectRow{Selection.Previous{}}, 2n)
    back : History.Trail <- push(selected, History.current(stale))
    +restored : History.Trail <- move(Session.Back{}, back)
    positioned(History.current(History.position(restored, db, History.ClampList{}, 2n)), 4n)
    positioned(History.current(History.position(restored, db, History.ClampList{}, 6n)), 0n)
    offscreen : History.Trail = History.position(restored, db, History.ScrollList{False{}}, 2n)
    positioned(History.current(History.position(offscreen, db, History.ClampList{}, 2n)), 1n)

    failure_content(History.receive_page(pending_page, 1n, Catalog.SearchFailed{"offline"}))
    empty_content(History.receive_page(pending_page, 1n, Catalog.Rows{[]}))
    paging(row)
    radio_paging()
    category_layout(row)
    mixed(row)
    verify_retention()
    IO.print("History contract tests passed.")
