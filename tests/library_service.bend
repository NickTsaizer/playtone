import Base
import ../src/application/library_ports.bend as Ports
import ../src/application/library_service.bend as Service
import ../src/infrastructure/library_repository.bend as Repository
import ../src/library.bend as Library
import ../src/ytmusic.bend as Music

def track(id: String, title: String) -> Music.Track:
  Music.Track{Music.TrackId{id}, title, "Artist", None{}, None{}, None{}}

def expect(ok: Bool, message: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def playlist_matches(found: Maybe<&2, Library.Playlist>, wanted: String, tracks: Nat) -> Bool:
  match found:
    case Some{Library.Playlist{_, name, items}}:
      String.eq(name, wanted) && Nat.is_eq(List.length(&2, Music.Track, items), tracks)
    case None{}:
      False{}

def playlist_is(db: Library.Library, id: U32, wanted: String, tracks: Nat) -> Bool:
  playlist_matches(Library.playlist(db, id), wanted, tracks)

def track_matches(found: Maybe<&2, List<&2, Music.Track>>, id: Music.TrackId) -> Bool:
  match found:
    case Some{items}:
      Library.has_track(items, id)
    case None{}:
      False{}

def has_track_in(db: Library.Library, target: Library.Target, id: Music.TrackId) -> Bool:
  track_matches(Library.tracks(db, target), id)

def verify_saved_snapshot(+data: Library.Library, wanted_playlist: Bool, wanted_favorite: Bool) -> IO(Unit):
  do IO<Unit>:
    +playlist_present : Bool = playlist_is(data, 1, "Mix", 0n)
    +favorite_present : Bool = has_track_in(data, Library.Liked{}, Music.TrackId{"AAAAAAAAAAA"})
    expect(Bool.pick(Bool, wanted_playlist, playlist_present, Bool.not(playlist_present)), "LibraryService did not publish its committed playlist snapshot.")
    expect(Bool.pick(Bool, wanted_favorite, favorite_present, Bool.not(favorite_present)), "LibraryService published an incorrect Favorites snapshot.")

def verify_saved(result: Ports.Commit, wanted_playlist: Bool, wanted_favorite: Bool) -> IO(Unit):
  match result:
    case Ports.Saved{+data, warning}:
      do IO<Unit>:
        expect(String.is_empty(warning), "LibraryService reported a warning after a successful commit.")
        verify_saved_snapshot(data, wanted_playlist, wanted_favorite)
    case Ports.SaveFailed{cause}:
      IO.die(Unit, 1, "LibraryService unexpectedly rejected a valid mutation: " ++ cause)

def expect_rejected(result: Ports.Commit) -> IO(Unit):
  match result:
    case Ports.SaveFailed{_}:
      IO.pure(Unit, Unit{})
    case Ports.Saved{_, _}:
      IO.die(Unit, 1, "LibraryService accepted the reserved Favorites playlist name.")

def verify_final_data(+data: Library.Library) -> IO(Unit):
  do IO<Unit>:
    +first_playlist : Bool = playlist_is(data, 1, "Mix", 0n)
    +copied_playlist : Bool = playlist_is(data, 2, "Mix_1", 1n)
    +favorite : Bool = has_track_in(data, Library.Liked{}, Music.TrackId{"AAAAAAAAAAA"})
    +copied_track : Bool = has_track_in(data, Library.Custom{2}, Music.TrackId{"BBBBBBBBBBB"})
    expect(first_playlist, "The first playlist was not persisted.")
    expect(copied_playlist, "Copy Playlist did not use the unique-name policy.")
    expect(favorite, "Favorites were not persisted.")
    expect(copied_track, "Copied playlist tracks were not persisted.")

def loaded_final(result: Result<&2, &2, String, Service.Opened>) -> IO(Unit):
  match result:
    case Done{Service.Opened{_, +data}}:
      verify_final_data(data)
    case Fail{cause}:
      IO.die(Unit, 1, "LibraryService could not reload committed data: " ++ cause)

def verify_empty(result: Result<&2, &2, String, Service.Opened>, expected_directory: String) -> IO(Unit):
  match result:
    case Done{Service.Opened{directory, data}}:
      do IO<Unit>:
        expect(String.eq(directory, expected_directory), "LibraryService lost the repository directory.")
        expect(Nat.is_eq(Library.total(data), 0n), "A new Library was not empty.")
    case Fail{cause}:
      IO.die(Unit, 1, "LibraryService could not load an empty repository: " ++ cause)

def suite(+directory: String) -> IO(Unit):
  do IO<Unit>:
    initial : Result<&2, &2, String, Service.Opened> <- Service.open(~Repository.load, Done{directory})
    verify_empty(initial, directory)

    created : Ports.Commit <- Repository.update(directory, Library.CreatePlaylist{"Mix"})
    verify_saved(created, True{}, False{})

    favorite : Ports.Commit <- Repository.update(directory, Library.ToggleLiked{track("AAAAAAAAAAA", "A")})
    verify_saved(favorite, True{}, True{})

    rejected : Ports.Commit <- Repository.update(directory, Library.CreatePlaylist{"Favorites"})
    expect_rejected(rejected)

    copied : Ports.Commit <- Repository.update(directory, Library.CopyPlaylist{"Mix", [track("BBBBBBBBBBB", "B")]})
    verify_saved(copied, True{}, True{})

    reloaded : Result<&2, &2, String, Service.Opened> <- Service.open(~Repository.load, Done{directory})
    loaded_final(reloaded)
    IO.print("LibraryService integration tests passed.")

def run_args(args: List<String>) -> IO(Unit):
  match args:
    case _ <> directory <> Nil{}:
      suite(directory)
    case _:
      IO.die(Unit, 2, "Pass an empty absolute directory for the test library.")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run_args(args)
