import Base
import ../src/library.bend as Library
import ../src/library_menu.bend as Menu

def expect(ok: Bool, message: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def artist_target(target: Library.Target) -> IO(Unit):
  match target:
    case Library.Artist{Library.FavoriteArtist{"UCabcdefghijklmnopqrstuv", "Saved Artist"}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "The saved artist is not the first artist entry in Library.")

def playlist_target(target: Library.Target) -> IO(Unit):
  match target:
    case Library.Custom{1}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "The playlist is not positioned after saved artists.")

def history_target(target: Library.Target) -> IO(Unit):
  match target:
    case Library.RecentlyPlayed{}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "History is not pinned after the saved artists and playlists.")

def valid_names(snapshot: Menu.Snapshot) -> Bool:
  match snapshot:
    case Menu.Snapshot{["Favorites", "Saved Artist", "Mix", "History"], _, 1n, _, _, _, _, "", None{}}:
      True{}
    case _:
      False{}

def is_liked(target: Library.Target) -> Bool:
  match target:
    case Library.Liked{}:
      True{}
    case _:
      False{}

def main() -> IO(Unit):
  do IO<Unit>:
    +artist : Library.FavoriteArtist = Library.FavoriteArtist{"UCabcdefghijklmnopqrstuv", "Saved Artist"}
    +db : Library.Library = Library.Library{2, [], [artist], [Library.Playlist{1, "Mix", []}]}
    +menu : Menu.Menu = Menu.init("", db)
    expect(Nat.is_eq(Menu.count(db), 4n), "Library must contain Favorites, the saved artist, the playlist, and History.")
    expect(valid_names(Menu.snapshot(menu)), "Library entries are not ordered Favorites, artists, playlists, History.")
    expect(is_liked(Menu.target(Menu.choose(menu, 0n))), "Favorites no longer opens the liked-track collection.")
    artist_target(Menu.target(Menu.choose(menu, 1n)))
    playlist_target(Menu.target(Menu.choose(menu, 2n)))
    history_target(Menu.target(Menu.choose(menu, 3n)))
