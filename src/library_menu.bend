import Base
import ./keys.bend as Keys
import ./library.bend as Library
import ./application/library_ports.bend as Ports
import ./application/library_service.bend as LibraryService
import ./selection.bend as Selection
import ./presentation/input_map.bend as InputMap
import ./ytmusic.bend as Music
import ./lyrics.bend as Lyrics

type Editor is Data:
  MenuIdle{}
  NameNew{draft: String}
  NameExisting{id: U32, draft: String}
  ConfirmDelete{id: U32, name: String}

type Menu is Data:
  Menu{directory: String, data: Library.Library, focused: Bool, selected: Nat, first: Nat, displayed: Nat, editor: Editor, lyrics: Lyrics.State}

type Reply is Data:
  Reply{menu: Menu, opened: Maybe<&2, Library.Target>, notice: String, error_area: Maybe<&2, String>}

type Snapshot is Data:
  Snapshot{names: List<&2, String>, favorites: List<&2, Music.Track>, artist_count: Nat, focused: Bool, selected: Nat, displayed: Nat, first: Nat, prompt: String, draft: Maybe<&2, String>}

def init(directory: String, data: Library.Library) -> Menu:
  Menu{directory, data, False{}, 0n, 0n, 0n, MenuIdle{}, Lyrics.initial()}

def database(menu: Menu) -> Library.Library:
  match menu:
    case Menu{_, db, _, _, _, _, _, _}:
      db

def focused(menu: Menu) -> Bool:
  match menu:
    case Menu{_, _, active, _, _, _, _, _}:
      active

def editing(menu: Menu) -> Bool:
  match menu:
    case Menu{_, _, _, _, _, _, MenuIdle{}, _}:
      False{}
    case _:
      True{}

def focus(menu: Menu, active: Bool) -> Menu:
  match menu:
    case Menu{dir, db, _, index, first, displayed, editor, lyrics}:
      Menu{dir, db, active, index, first, displayed, editor, lyrics}

def names(items: List<&2, Library.Playlist>) -> List<&2, String>:
  match items:
    case Nil{}:
      ["History"]
    case Library.Playlist{_, name, _} <> rest:
      name <> names(rest)

def artist_names(items: List<&2, Library.FavoriteArtist>) -> List<&2, String>:
  match items:
    case Nil{}:
      []
    case Library.FavoriteArtist{_, name} <> rest:
      name <> artist_names(rest)

def prompt(editor: Editor) -> String:
  match editor:
    case MenuIdle{}:
      ""
    case NameNew{draft}:
      "New playlist: " ++ draft ++ "_"
    case NameExisting{_, _}:
      ""
    case ConfirmDelete{_, _}:
      ""

def playlist_names(db: Library.Library) -> List<&2, String>:
  match db:
    case Library.Library{_, _, artists, items}:
      Library.favorites_name() <> List.append(&2, String, artist_names(artists), names(items))

def rename_draft(editor: Editor) -> Maybe<&2, String>:
  match editor:
    case NameExisting{_, draft}:
      Some{draft}
    case _:
      None{}

def delete_confirmation(menu: Menu) -> Maybe<&2, U32>:
  match menu:
    case Menu{_, _, _, _, _, _, ConfirmDelete{id, _}, _}:
      Some{id}
    case _:
      None{}

def snapshot(menu: Menu) -> Snapshot:
  match menu:
    case Menu{_, +db, focus, index, first, displayed, +editor, _}:
      Snapshot{playlist_names(db), Maybe.default(&2, List<&2, Music.Track>, Library.tracks(db, Library.Liked{}), []), List.length(&2, Library.FavoriteArtist, Library.favorite_artists(db)), focus, index, displayed, first, prompt(editor), rename_draft(editor)}

def count(db: Library.Library) -> Nat:
  match db:
    case Library.Library{_, _, artists, items}:
      Nat.add(Nat.add(2n, List.length(&2, Library.FavoriteArtist, artists)), List.length(&2, Library.Playlist, items))

def custom_visible(first: Nat, +visible: Nat) -> Nat:
  Bool.pick(Nat, Nat.is_eq(first, 0n) && Nat.is_le(4n, visible), Nat.sub(visible, 3n), visible)

def row_index(row: Nat, margins: Bool, history: Nat, +first: Nat) -> Maybe<&2, Nat>:
  match row margins:
    case 0n True{}:
      None{}
    case 1n True{}:
      Some{0n}
    case 2n True{}:
      None{}
    case 3n+rest True{}:
      +index = Nat.add(first, 1n+rest)
      Bool.pick(Maybe<&2, Nat>, Nat.is_lt(index, history), Some{index}, None{})
    case 0n False{}:
      Bool.pick(Maybe<&2, Nat>, Nat.is_lt(first, history), Some{first}, None{})
    case 1n+rest False{}:
      +index = Nat.add(first, 1n+rest)
      Bool.pick(Maybe<&2, Nat>, Nat.is_lt(index, history), Some{index}, None{})

def last_or_row(is_last: Bool, row: Nat, history: Nat, first: Nat, margins: Bool) -> Maybe<&2, Nat>:
  match is_last:
    case True{}:
      Some{history}
    case False{}:
      row_index(row, margins, history, first)

def index_on_row(+row: Nat, +last_row: Nat, snapshot: Snapshot) -> Maybe<&2, Nat>:
  match row last_row snapshot:
    case _ _ Snapshot{names, _, _, _, _, _, +first, _, _}:
      +history = Nat.sub(List.length(&2, String, names), 1n)
      last_or_row(Nat.is_eq(row, last_row), row, history, first, Nat.is_eq(first, 0n) && Nat.is_le(4n, last_row))

def row_on_index(+row: Nat, +last_row: Nat, +wanted: Nat, +snapshot: Snapshot) -> Maybe<&2, Nat>:
  match row:
    case 0n:
      +found = index_on_row(0n, last_row, snapshot)
      +index = Maybe.default(&2, Nat, found, Nat.add(last_row, 1n))
      Bool.pick(Maybe<&2, Nat>, Nat.is_eq(index, wanted), Some{0n}, None{})
    case 1n+rest:
      +found = index_on_row(row, last_row, snapshot)
      +index = Maybe.default(&2, Nat, found, Nat.add(last_row, 1n))
      Bool.pick(Maybe<&2, Nat>, Nat.is_eq(index, wanted), Some{row}, row_on_index(rest, last_row, wanted, snapshot))

def choose(menu: Menu, index: Nat) -> Menu:
  match menu:
    case Menu{dir, db, _, _, first, displayed, editor, lyrics}:
      Menu{dir, db, True{}, index, first, displayed, editor, lyrics}

def opened(menu: Menu) -> Menu:
  match menu:
    case Menu{dir, db, _, +index, first, _, editor, lyrics}:
      Menu{dir, db, False{}, index, first, index, editor, lyrics}

def clamp(menu: Menu, visible: Nat) -> Menu:
  match menu:
    case Menu{dir, +db, active, index, +first, displayed, editor, lyrics}:
      +size = count(db)
      +last = Nat.sub(size, 1n)
      +slots = custom_visible(first, visible)
      Menu{dir, db, active, Selection.clamp(size, index), Selection.clamp_first(last, slots, first), displayed, editor, lyrics}

def scroll(menu: Menu, down: Bool, visible: Nat) -> Menu:
  match menu:
    case Menu{dir, +db, active, index, +first, displayed, editor, lyrics}:
      +last = Nat.sub(count(db), 1n)
      +slots = custom_visible(first, visible)
      Menu{dir, db, active, index, Selection.scroll(down, first, last, slots), displayed, editor, lyrics}

def move_selected(found: Maybe<&2, Selection.Move>, +menu: Menu, +visible: Nat) -> Menu:
  match found menu:
    case Some{movement} Menu{dir, +db, active, +index, +first, displayed, editor, lyrics}:
      +size = count(db)
      +regular = Nat.sub(size, 1n)
      +slots = custom_visible(first, visible)
      +step = Bool.pick(Nat, Nat.is_lt(0n, slots), slots, 1n)
      +chosen = Selection.clamp(size, Selection.requested_index(movement, index, step, size))
      +start = Selection.clamp_first(regular, step, first)
      +scrolled = Selection.offset(step, chosen, start)
      +next_first = Bool.pick(Nat, Nat.is_lt(0n, chosen) && Nat.is_lt(chosen, regular), scrolled, start)
      Menu{dir, db, active, chosen, next_first, displayed, editor, lyrics}
    case _ current:
      current

def move(found: Maybe<&2, Selection.Move>, menu: Menu, visible: Nat) -> Menu:
  move_selected(found, menu, visible)

def selected_playlist(artist: Maybe<&2, Library.FavoriteArtist>, offset: Nat, artists: List<&2, Library.FavoriteArtist>, items: List<&2, Library.Playlist>) -> Maybe<&2, Library.Playlist>:
  match artist:
    case Some{_}:
      None{}
    case None{}:
      List.get(&2, Library.Playlist, items, Nat.sub(offset, List.length(&2, Library.FavoriteArtist, artists)))

def highlighted_offset(+offset: Nat, +artists: List<&2, Library.FavoriteArtist>, items: List<&2, Library.Playlist>) -> Maybe<&2, Library.Playlist>:
  selected_playlist(List.get(&2, Library.FavoriteArtist, artists, offset), offset, artists, items)

def highlighted(menu: Menu) -> Maybe<&2, Library.Playlist>:
  match menu:
    case Menu{_, Library.Library{_, _, artists, items}, _, 1n+offset, _, _, _, _}:
      highlighted_offset(offset, artists, items)
    case _:
      None{}

def highlighted_artist(menu: Menu) -> Maybe<&2, Library.FavoriteArtist>:
  match menu:
    case Menu{_, Library.Library{_, _, artists, _}, _, 1n+offset, _, _, _, _}:
      List.get(&2, Library.FavoriteArtist, artists, offset)
    case _:
      None{}

def playlist_item(menu: Menu, index: Nat) -> Maybe<&2, Library.Playlist>:
  match menu:
    case Menu{_, Library.Library{_, _, artists, items}, _, _, _, _, _, _}:
      match index:
        case 1n+offset:
          highlighted_offset(offset, artists, items)
        case _:
          None{}

def custom_or_recent(playlist: Maybe<&2, Library.Playlist>) -> Library.Target:
  match playlist:
    case Some{Library.Playlist{id, _, _}}:
      Library.Custom{id}
    case None{}:
      Library.RecentlyPlayed{}

def target_after_favorite(artist: Maybe<&2, Library.FavoriteArtist>, playlist: Maybe<&2, Library.Playlist>) -> Library.Target:
  match artist:
    case Some{item}:
      Library.Artist{item}
    case None{}:
      custom_or_recent(playlist)

def target_from_offset(+offset: Nat, db: Library.Library) -> Library.Target:
  match db:
    case Library.Library{_, _, +artists, items}:
      target_after_favorite(List.get(&2, Library.FavoriteArtist, artists, offset), List.get(&2, Library.Playlist, items, Nat.sub(offset, List.length(&2, Library.FavoriteArtist, artists))))

def target_from_index(index: Nat, db: Library.Library) -> Library.Target:
  match index:
    case 0n:
      Library.Liked{}
    case 1n+offset:
      target_from_offset(offset, db)

def target(+menu: Menu) -> Library.Target:
  match menu:
    case Menu{_, db, _, index, _, _, _, _}:
      target_from_index(index, db)

def report(menu: Menu, notice: String) -> IO(Reply):
  IO.pure(Reply, Reply{menu, None{}, notice, None{}})

def report_error(area: String, menu: Menu, cause: String) -> IO(Reply):
  IO.pure(Reply, Reply{menu, None{}, cause, Some{area}})

def saved_notice(warning: String, menu: Menu, message: String) -> IO(Reply):
  match warning:
    case "":
      report(menu, message)
    case cause:
      report_error("library", menu, cause)

def persisted(result: Ports.Commit, menu: Menu, message: String, editor: Editor) -> IO(Reply):
  match result menu:
    case Ports.Saved{db, warning} Menu{dir, _, active, index, first, displayed, _, lyrics}:
      saved_notice(warning, Menu{dir, db, active, index, first, displayed, editor, lyrics}, message)
    case Ports.SaveFailed{cause} current:
      report_error("library", current, "Library: " ++ cause)

def perform(~update: Ports.Update(), edit: Library.Command, +menu: Menu, message: String) -> IO(Reply):
  match menu:
    case Menu{dir, _, _, _, _, _, _, _}:
      do IO<Reply>:
        result : Ports.Commit <- update(dir, edit)
        persisted(result, menu, message, MenuIdle{})

def save_copy(~update: Ports.Update(), result: Result<&2, &2, String, List<&2, Music.Track>>, title: String, +menu: Menu) -> IO(Reply):
  match result menu:
    case Done{tracks} Menu{dir, _, _, _, _, _, editor, _}:
      do IO<Reply>:
        saved : Ports.Commit <- update(dir, Library.CopyPlaylist{title, tracks})
        persisted(saved, menu, "Playlist saved to Library.", editor)
    case Fail{cause} _:
      report_error("playlist copy", menu, "Could not save playlist: " ++ cause)

def import_result(result: LibraryService.Import, menu: Menu) -> IO(Reply):
  match result:
    case LibraryService.Imported{commit}:
      persisted(commit, menu, "Drift playlists imported.", MenuIdle{})
    case LibraryService.ImportRejected{cause}:
      report_error("drift import", menu, cause)

def import_drift(~import_library: String -> IO(LibraryService.Import), +menu: Menu) -> IO(Reply):
  match menu:
    case Menu{dir, _, _, _, _, _, _, _}:
      do IO<Reply>:
        result : LibraryService.Import <- import_library(dir)
        import_result(result, menu)

def change_editor(menu: Menu, editor: Editor) -> Menu:
  match menu:
    case Menu{dir, db, active, index, first, displayed, _, lyrics}:
      Menu{dir, db, active, index, first, displayed, editor, lyrics}

def lyrics_state(menu: Menu) -> Lyrics.State:
  match menu:
    case Menu{_, _, _, _, _, _, _, lyrics}:
      lyrics

def lyrics_on(menu: Menu) -> Bool:
  match menu:
    case Menu{_, _, _, _, _, _, _, Lyrics.State{on, _, _, _}}:
      on

def set_lyrics(menu: Menu, +state: Lyrics.State) -> Menu:
  match menu:
    case Menu{dir, db, active, index, first, displayed, editor, _}:
      Menu{dir, db, active, index, first, displayed, editor, state}

def toggle_lyrics(menu: Menu) -> Menu:
  match menu:
    case Menu{dir, db, active, index, first, displayed, editor, Lyrics.State{on, track, song, reply}}:
      Menu{dir, db, active, index, first, displayed, editor, Lyrics.State{Bool.not(on), track, song, reply}}

def rename_editor(item: Maybe<&2, Library.Playlist>, menu: Menu) -> IO(Reply):
  match item:
    case Some{Library.Playlist{id, name, _}}:
      report(change_editor(menu, NameExisting{id, name}), "")
    case None{}:
      report(menu, "Select a custom playlist to rename.")

def delete_editor(item: Maybe<&2, Library.Playlist>, menu: Menu) -> IO(Reply):
  match item:
    case Some{Library.Playlist{id, name, _}}:
      report(change_editor(menu, ConfirmDelete{id, name}), "")
    case None{}:
      report(menu, "Select a custom playlist to delete.")

def append_name(full: Bool, name: String, char: Char) -> String:
  match full:
    case True{}:
      name
    case False{}:
      name ++ SCon{char, ""}

def input_name(key: Keys.Key, +draft: String) -> String:
  match key:
    case Keys.Erase{}:
      String.take(draft, Nat.sub(String.length(draft), 1n))
    case Keys.Character{char}:
      append_name(Nat.is_le(60n, String.length(draft)), draft, char)
    case _:
      draft

def key_press(~update: Ports.Update(), +key: Keys.Key, +menu: Menu, visible: Nat) -> IO(Reply):
  match key menu:
    case Keys.Escape{} _:
      report(change_editor(menu, MenuIdle{}), "")
    case Keys.Enter{} Menu{_, _, _, _, _, _, NameNew{draft}, _}:
      perform(~update, Library.CreatePlaylist{draft}, menu, "Playlist created.")
    case Keys.Enter{} Menu{_, _, _, _, _, _, NameExisting{id, draft}, _}:
      perform(~update, Library.RenamePlaylist{id, draft}, menu, "Playlist renamed.")
    case _ Menu{_, _, _, _, _, _, NameNew{draft}, _}:
      report(change_editor(menu, NameNew{input_name(key, draft)}), "")
    case _ Menu{_, _, _, _, _, _, NameExisting{id, draft}, _}:
      report(change_editor(menu, NameExisting{id, input_name(key, draft)}), "")
    case _ Menu{_, _, _, _, _, _, ConfirmDelete{_, _}, _}:
      report(change_editor(menu, MenuIdle{}), "")
    case Keys.Enter{} _:
      IO.pure(Reply, Reply{opened(menu), Some{target(menu)}, "", None{}})
    case Keys.Character{'n'} _:
      report(change_editor(menu, NameNew{""}), "")
    case Keys.Character{'r'} _:
      rename_editor(highlighted(menu), menu)
    case Keys.Character{'d'} _:
      delete_editor(highlighted(menu), menu)
    case _ _:
      report(move(InputMap.selection_move(key), menu, visible), "")

def add_track(~update: Ports.Update(), menu: Menu, target: Library.Target, track: Music.Track) -> IO(Reply):
  match target:
    case Library.Custom{id}:
      perform(~update, Library.SaveTrack{Library.Custom{id}, track}, menu, "Track saved to playlist.")
    case _:
      report(menu, "Select a custom playlist in Library first.")

def toggle_liked(~update: Ports.Update(), item: Maybe<&2, Music.Track>, menu: Menu) -> IO(Reply):
  match item:
    case Some{track}:
      perform(~update, Library.ToggleLiked{track}, menu, Library.favorites_name() ++ " updated.")
    case None{}:
      report(menu, "Select a track first.")

def toggle_favorite_artist(~update: Ports.Update(), artist: Library.FavoriteArtist, menu: Menu) -> IO(Reply):
  perform(~update, Library.ToggleArtist{artist}, menu, Library.favorites_name() ++ " updated.")

def edit_track(~update: Ports.Update(), key: Keys.Key, item: Maybe<&2, Music.Track>, location: Maybe<&2, Library.Target>, +menu: Menu) -> IO(Reply):
  match key item location:
    case _ None{} _:
      report(menu, "Select a track first.")
    case Keys.Character{'l'} Some{track} _:
      toggle_liked(~update, Some{track}, menu)
    case Keys.Character{'a'} Some{track} _:
      add_track(~update, menu, target(menu), track)
    case Keys.Character{'x'} Some{track} Some{target}:
      perform(~update, Library.RemoveTrack{target, Library.track_id(track)}, menu, "Track removed.")
    case _ _ _:
      report(menu, "Open a local playlist to remove a track.")