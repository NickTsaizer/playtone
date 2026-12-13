import Base
import ../src/application/library_ports.bend as Ports
import ../src/application/library_service.bend as Service
import ../src/keys.bend as Keys
import ../src/library.bend as Library
import ../src/library_menu.bend as Menu

def saved_snapshot() -> Library.Library:
  Library.Library{2, [], [], [Library.Playlist{1, "Mix", []}]}

def fixture_load(path: String) -> IO(Result<&2, &2, String, Library.Library>):
  match path:
    case "fixture":
      IO.pure(Result<&2, &2, String, Library.Library>, Done{saved_snapshot()})
    case "unreadable":
      IO.pure(Result<&2, &2, String, Library.Library>, Fail{"read failed"})
    case _:
      IO.die(Result<&2, &2, String, Library.Library>, 1, "Unexpected repository load.")

def fixture_update(path: String, command: Library.Command) -> IO(Ports.Commit):
  match path command:
    case "fixture" Library.CreatePlaylist{"Mix"}:
      IO.pure(Ports.Commit, Ports.Saved{saved_snapshot(), ""})
    case "fixture" Library.CreatePlaylist{"Blocked"}:
      IO.pure(Ports.Commit, Ports.SaveFailed{"write failed"})
    case "fixture" Library.ImportPlaylists{[Library.ImportedPlaylist{"Mix", []}]}:
      IO.pure(Ports.Commit, Ports.Saved{saved_snapshot(), "lock warning"})
    case "fixture" Library.ImportPlaylists{[Library.ImportedPlaylist{"Blocked", []}]}:
      IO.pure(Ports.Commit, Ports.SaveFailed{"write failed"})
    case _ _:
      IO.die(Ports.Commit, 1, "Unexpected repository update.")

def verify_opened(opened: Service.Opened) -> IO(Unit):
  match opened:
    case Service.Opened{"fixture", Library.Library{2, [], [], [Library.Playlist{1, "Mix", []}]}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "LibraryService did not open the injected repository snapshot.")

def verify_open(result: Result<&2, &2, String, Service.Opened>) -> IO(Unit):
  match result:
    case Done{+opened}:
      verify_opened(opened)
    case _:
      IO.die(Unit, 1, "LibraryService did not open the injected repository snapshot.")

def expect(ok: Bool, cause: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, cause)

def verify_open_failure(result: Result<&2, &2, String, Service.Opened>, expected: String) -> IO(Unit):
  match result:
    case Fail{+cause}:
      expect(String.eq(cause, expected), "Open returned the wrong cause: " ++ cause)
    case Done{_}:
      IO.die(Unit, 1, "Open returned a snapshot after failing.")

def verify_commit(commit: Ports.Commit) -> IO(Unit):
  match commit:
    case Ports.Saved{Library.Library{2, [], [], [Library.Playlist{1, "Mix", []}]}, "lock warning"}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Import lost the committed snapshot or cleanup warning.")

def verify_import(result: Service.Import) -> IO(Unit):
  match result:
    case Service.Imported{+commit}:
      verify_commit(commit)
    case _:
      IO.die(Unit, 1, "Import lost the committed snapshot or cleanup warning.")

def verify_import_failure(result: Service.Import) -> IO(Unit):
  match result:
    case Service.Imported{Ports.SaveFailed{"write failed"}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Import lost the repository write failure.")

def verify_rejected(result: Service.Import) -> IO(Unit):
  match result:
    case Service.ImportRejected{"invalid import"}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Invalid import was not rejected before saving.")

def verify_saved_snapshot(data: Library.Library) -> IO(Unit):
  match data:
    case Library.Library{2, [], [], [Library.Playlist{1, "Mix", []}]}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "The menu did not publish the written snapshot.")

def verify_initial_snapshot(data: Library.Library) -> IO(Unit):
  match data:
    case Library.Library{1, [], [], []}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "The menu lost its previous snapshot or draft after a failed save.")

def verify_saved_menu(menu: Menu.Menu) -> IO(Unit):
  match menu:
    case Menu.Menu{"fixture", +data, _, _, _, _, Menu.MenuIdle{}, _}:
      verify_saved_snapshot(data)
    case _:
      IO.die(Unit, 1, "The menu did not publish the written snapshot.")

def verify_menu_saved(reply: Menu.Reply) -> IO(Unit):
  match reply:
    case Menu.Reply{+menu, None{}, "Playlist created.", None{}}:
      verify_saved_menu(menu)
    case _:
      IO.die(Unit, 1, "The menu did not publish the written snapshot.")

def verify_failed_menu(menu: Menu.Menu) -> IO(Unit):
  match menu:
    case Menu.Menu{"fixture", +data, _, _, _, _, Menu.NameNew{"Blocked"}, _}:
      verify_initial_snapshot(data)
    case _:
      IO.die(Unit, 1, "The menu lost its previous snapshot or draft after a failed save.")

def verify_menu_failed(reply: Menu.Reply) -> IO(Unit):
  match reply:
    case Menu.Reply{+menu, None{}, "Library: write failed", Some{"library"}}:
      verify_failed_menu(menu)
    case _:
      IO.die(Unit, 1, "The menu lost its previous snapshot or draft after a failed save.")

def main() -> IO(Unit):
  do IO<Unit>:
    initial : Result<&2, &2, String, Service.Opened> <- Service.open(~fixture_load, Done{"fixture"})
    verify_open(initial)
    unreadable : Result<&2, &2, String, Service.Opened> <- Service.open(~fixture_load, Done{"unreadable"})
    verify_open_failure(unreadable, "Library: read failed")
    no_directory : Result<&2, &2, String, Service.Opened> <- Service.open(~fixture_load, Fail{"missing directory"})
    verify_open_failure(no_directory, "missing directory")

    imported : Service.Import <- Service.import_drift(~fixture_update, Done{Library.ImportPlaylists{[Library.ImportedPlaylist{"Mix", []}]}}, "fixture")
    verify_import(imported)
    write_failed : Service.Import <- Service.import_drift(~fixture_update, Done{Library.ImportPlaylists{[Library.ImportedPlaylist{"Blocked", []}]}}, "fixture")
    verify_import_failure(write_failed)
    rejected : Service.Import <- Service.import_drift(~fixture_update, Fail{"invalid import"}, "fixture")
    verify_rejected(rejected)

    +menu : Menu.Menu = Menu.init("fixture", Library.empty())
    saved : Menu.Reply <- Menu.key_press(~fixture_update, Keys.Enter{}, Menu.change_editor(menu, Menu.NameNew{"Mix"}), 20n)
    verify_menu_saved(saved)
    failed : Menu.Reply <- Menu.key_press(~fixture_update, Keys.Enter{}, Menu.change_editor(menu, Menu.NameNew{"Blocked"}), 20n)
    verify_menu_failed(failed)
    IO.print("Library repository port tests passed.")
