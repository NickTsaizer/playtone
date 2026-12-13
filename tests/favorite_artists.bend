import Base
import ../src/library.bend as Library
import ../src/infrastructure/library_repository.bend as Store

def changed(result: Result<&2, &2, String, Library.Library>) -> IO(Library.Library):
  match result:
    case Done{db}:
      IO.pure(Library.Library, db)
    case Fail{cause}:
      IO.die(Library.Library, 1, cause)

def verify_artist(items: List<&2, Library.FavoriteArtist>) -> IO(Unit):
  match items:
    case [Library.FavoriteArtist{"UCabcdefghijklmnopqrstuv", "Saved Artist"}]:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Favorite artist did not survive serialization.")

def verify_empty(items: List<&2, Library.FavoriteArtist>) -> IO(Unit):
  match items:
    case Nil{}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Removing an artist did not clear the favorite.")

def reject(result: Result<&2, &2, String, Library.Library>) -> IO(Unit):
  match result:
    case Fail{_}:
      IO.pure(Unit, Unit{})
    case Done{_}:
      IO.die(Unit, 1, "Invalid artist metadata was accepted.")

def main() -> IO(Unit):
  do IO<Unit>:
    +artist : Library.FavoriteArtist = Library.FavoriteArtist{"UCabcdefghijklmnopqrstuv", "Saved Artist"}
    +added : Library.Library <- changed(Library.apply(Library.empty(), Library.ToggleArtist{artist}))
    verify_artist(Library.favorite_artists(added))
    +saved : String = Store.encode(added)
    +decoded : Library.Library <- changed(Store.decode(saved))
    verify_artist(Library.favorite_artists(decoded))
    +removed : Library.Library <- changed(Library.apply(decoded, Library.ToggleArtist{artist}))
    verify_empty(Library.favorite_artists(removed))
    reject(Library.apply(Library.empty(), Library.ToggleArtist{Library.FavoriteArtist{"invalid", "Bad"}}))
    IO.print("Favorite artist contract tests passed.")
