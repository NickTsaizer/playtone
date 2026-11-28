import Base
import ./drift_import.bend as Drift
import ./keys.bend as Keys
import ./library.bend as Library
import ./library_store.bend as Store
import ./selection.bend as Selection
import ./ytmusic.bend as Music

type Editor is Data:
  MenuIdle{}
  NameNew{draft: String}
  NameExisting{id: U32, draft: String}
  ConfirmDelete{id: U32, name: String}

type Menu is Data:
  Menu{directory: String, data: Library.Library, focused: Bool, selected: Nat, first: Nat, editor: Editor}

type Reply is Data:
  Reply{menu: Menu, opened: Maybe<&2, Library.Target>, notice: String, error_area: Maybe<&2, String>}

type Snapshot is Data:
  Snapshot{names: List<&2, String>, focused: Bool, selected: Nat, first: Nat, prompt: String}

def init(directory: String, data: Library.Library) -> Menu:
  Menu{directory, data, False{}, 0n, 0n, MenuIdle{}}

def database(menu: Menu) -> Library.Library:
  match menu:
    case Menu{_, db, _, _, _, _}:
      db

def focused(menu: Menu) -> Bool:
  match menu:
    case Menu{_, _, active, _, _, _}:
      active

def editing(menu: Menu) -> Bool:
  match menu:
    case Menu{_, _, _, _, _, MenuIdle{}}:
      False{}
    case _:
      True{}

def focus(menu: Menu, active: Bool) -> Menu:
  match menu:
    case Menu{dir, db, _, index, first, editor}:
      Menu{dir, db, active, index, first, editor}

def names(items: List<&2, Library.Playlist>) -> List<&2, String>:
  match items:
    case Nil{}:
      ["History"]
    case Library.Playlist{_, name, _} <> rest:
      name <> names(rest)

def prompt(editor: Editor) -> String:
  match editor:
    case MenuIdle{}:
      ""
    case NameNew{draft}:
      "New playlist: " ++ draft ++ "_"
    case NameExisting{_, draft}:
      "Rename playlist: " ++ draft ++ "_"
    case ConfirmDelete{_, name}:
      "Delete " ++ name ++ "? y: yes, Esc: cancel"

def snapshot(menu: Menu) -> Snapshot:
  match menu:
    case Menu{_, Library.Library{_, _, items}, focus, index, first, editor}:
      Snapshot{Library.favorites_name() <> names(items), focus, index, first, prompt(editor)}

def count(db: Library.Library) -> Nat:
  match db:
    case Library.Library{_, _, items}:
      Nat.add(2n, List.length(&2, Library.Playlist, items))

def index_on_row(+row: Nat, +last_row: Nat, snapshot: Snapshot) -> Maybe<&2, Nat>:
  match snapshot:
    case Snapshot{names, _, _, first, _}:
      +history = Nat.sub(List.length(&2, String, names), 1n)
      +index = Nat.add(first, row)
      Bool.pick(Maybe<&2, Nat>, Nat.is_eq(row, last_row), Some{history},
        Bool.pick(Maybe<&2, Nat>, Nat.is_lt(row, last_row) && Nat.is_lt(index, history), Some{index}, None{}))

def choose(menu: Menu, index: Nat) -> Menu:
  match menu:
    case Menu{dir, db, _, _, first, editor}:
      Menu{dir, db, True{}, index, first, editor}

def clamp(menu: Menu, visible: Nat) -> Menu:
  match menu:
    case Menu{dir, +db, active, index, first, editor}:
      +size = count(db)
      Menu{dir, db, active, Selection.clamp(size, index), Selection.clamp_first(Nat.sub(size, 1n), visible, first), editor}

def scroll(menu: Menu, down: Bool, visible: Nat) -> Menu:
  match menu:
    case Menu{dir, +db, active, index, first, editor}:
      Menu{dir, db, active, index, Selection.scroll(down, first, Nat.sub(count(db), 1n), visible), editor}

def move(movement: Bool, menu: Menu, key: Keys.Key, +visible: Nat) -> Menu:
  match movement menu:
    case True{} Menu{dir, +db, active, index, first, editor}:
      +size = count(db)
      +chosen = Selection.clamp(size, Selection.requested_index(key, index, visible, size))
      +regular = Nat.sub(size, 1n)
      +start = Selection.clamp_first(regular, visible, first)
      Menu{dir, db, active, chosen, Bool.pick(Nat, Nat.is_lt(chosen, regular), Selection.offset(visible, chosen, start), start), editor}
    case False{} current:
      current

def highlighted(menu: Menu) -> Maybe<&2, Library.Playlist>:
  match menu:
    case Menu{_, Library.Library{_, _, items}, _, 1n+index, _, _}:
      List.get(&2, Library.Playlist, items, index)
    case _:
      None{}

def custom_or_recent(playlist: Maybe<&2, Library.Playlist>) -> Library.Target:
  match playlist:
    case Some{Library.Playlist{id, _, _}}:
      Library.Custom{id}
    case None{}:
      Library.RecentlyPlayed{}

def target(+menu: Menu) -> Library.Target:
  match menu:
    case Menu{_, _, _, 0n, _, _}:
      Library.Liked{}
    case _:
      custom_or_recent(highlighted(menu))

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

def persisted(result: Store.Commit, menu: Menu, message: String, editor: Editor) -> IO(Reply):
  match result menu:
    case Store.Saved{db, warning} Menu{dir, _, active, index, first, _}:
      saved_notice(warning, Menu{dir, db, active, index, first, editor}, message)
    case Store.SaveFailed{cause} current:
      report_error("library", current, "Library: " ++ cause)

def perform(edit: Library.Command, +menu: Menu, message: String) -> IO(Reply):
  match menu:
    case Menu{dir, _, _, _, _, _}:
      do IO<Reply>:
        result : Store.Commit <- Store.update(dir, edit)
        persisted(result, menu, message, MenuIdle{})

def save_copy(result: Result<&2, &2, String, List<&2, Music.Track>>, title: String, +menu: Menu) -> IO(Reply):
  match result menu:
    case Done{tracks} Menu{dir, _, _, _, _, editor}:
      do IO<Reply>:
        saved : Store.Commit <- Store.update(dir, Library.CopyPlaylist{title, tracks})
        persisted(saved, menu, "Playlist saved to Library.", editor)
    case Fail{cause} _:
      report_error("playlist copy", menu, "Could not save playlist: " ++ cause)

def import_command(result: Result<&2, &2, String, Library.Command>, menu: Menu) -> IO(Reply):
  match result:
    case Done{command}:
      perform(command, menu, "Drift playlists imported.")
    case Fail{cause}:
      report_error("drift import", menu, cause)

def import_drift(menu: Menu) -> IO(Reply):
  do IO<Reply>:
    result : Result<&2, &2, String, Library.Command> <- Drift.read()
    import_command(result, menu)

def change_editor(menu: Menu, editor: Editor) -> Menu:
  match menu:
    case Menu{dir, db, active, index, first, _}:
      Menu{dir, db, active, index, first, editor}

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

def key_press(+key: Keys.Key, +menu: Menu, visible: Nat) -> IO(Reply):
  match key menu:
    case Keys.Escape{} _:
      report(change_editor(menu, MenuIdle{}), "")
    case Keys.Enter{} Menu{_, _, _, _, _, NameNew{draft}}:
      perform(Library.CreatePlaylist{draft}, menu, "Playlist created.")
    case Keys.Enter{} Menu{_, _, _, _, _, NameExisting{id, draft}}:
      perform(Library.RenamePlaylist{id, draft}, menu, "Playlist renamed.")
    case _ Menu{_, _, _, _, _, NameNew{draft}}:
      report(change_editor(menu, NameNew{input_name(key, draft)}), "")
    case _ Menu{_, _, _, _, _, NameExisting{id, draft}}:
      report(change_editor(menu, NameExisting{id, input_name(key, draft)}), "")
    case Keys.Character{'y'} Menu{_, _, _, _, _, ConfirmDelete{id, _}}:
      perform(Library.DeletePlaylist{id}, menu, "Playlist deleted.")
    case Keys.Character{'n'} Menu{_, _, _, _, _, ConfirmDelete{_, _}}:
      report(change_editor(menu, MenuIdle{}), "")
    case _ Menu{_, _, _, _, _, ConfirmDelete{_, _}}:
      report(menu, "")
    case Keys.Enter{} _:
      IO.pure(Reply, Reply{focus(menu, False{}), Some{target(menu)}, "", None{}})
    case Keys.Character{'n'} _:
      report(change_editor(menu, NameNew{""}), "")
    case Keys.Character{'r'} _:
      rename_editor(highlighted(menu), menu)
    case Keys.Character{'d'} _:
      delete_editor(highlighted(menu), menu)
    case _ _:
      report(move(Selection.moves(key), menu, key, visible), "")

def add_track(menu: Menu, target: Library.Target, track: Music.Track) -> IO(Reply):
  match target:
    case Library.Custom{id}:
      perform(Library.SaveTrack{Library.Custom{id}, track}, menu, "Track saved to playlist.")
    case _:
      report(menu, "Select a custom playlist in Library first.")

def toggle_liked(item: Maybe<&2, Music.Track>, menu: Menu) -> IO(Reply):
  match item:
    case Some{track}:
      perform(Library.ToggleLiked{track}, menu, Library.favorites_name() ++ " updated.")
    case None{}:
      report(menu, "Select a track first.")

def edit_track(key: Keys.Key, item: Maybe<&2, Music.Track>, location: Maybe<&2, Library.Target>, +menu: Menu) -> IO(Reply):
  match key item location:
    case _ None{} _:
      report(menu, "Select a track first.")
    case Keys.Character{'l'} Some{track} _:
      toggle_liked(Some{track}, menu)
    case Keys.Character{'a'} Some{track} _:
      add_track(menu, target(menu), track)
    case Keys.Character{'x'} Some{track} Some{target}:
      perform(Library.RemoveTrack{target, Library.track_id(track)}, menu, "Track removed.")
    case _ _ _:
      report(menu, "Open a local playlist to remove a track.")