import Base
import ../src/drift_import.bend as Drift
import ../src/library.bend as Library
import ../src/infrastructure/library_repository.bend as Store
import ../src/ytmusic.bend as Music

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, label)

def changed(result: Result<&2, &2, String, Library.Library>) -> IO(Library.Library):
  match result:
    case Done{library}:
      IO.pure(Library.Library, library)
    case Fail{cause}:
      IO.die(Library.Library, 1, cause)

def rejected(result: Result<&2, &2, String, Library.Library>, label: String) -> IO(Unit):
  match result:
    case Fail{_}:
      IO.pure(Unit, Unit{})
    case Done{_}:
      IO.die(Unit, 1, label)

def verify_membership(items: Maybe<&2, List<&2, Music.Track>>) -> IO(Unit):
  match items:
    case Some{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "A \"song\"", "Artíst", None{}, Some{"Album"}, Some{185}} <> Nil{}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Membership duplicated or lost canonical metadata.")

def verify_rename(playlist: Maybe<&2, Library.Playlist>) -> IO(Unit):
  match playlist:
    case Some{Library.Playlist{1, "Renamed", _}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Rename changed the playlist ID or lost its name.")

def favorite_items_or_empty(found: Maybe<&2, List<&2, Music.Track>>) -> List<&2, Music.Track>:
  match found:
    case Some{items}:
      items
    case None{}:
      []

def favorite_items(db: Library.Library) -> List<&2, Music.Track>:
  favorite_items_or_empty(Library.tracks(db, Library.Liked{}))

def verify_artist(items: List<&2, Library.FavoriteArtist>) -> IO(Unit):
  match items:
    case [Library.FavoriteArtist{"UCabcdefghijklmnopqrstuv", "Favorite Artist"}]:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Favorite artist was missing, duplicated, or changed during persistence.")

def verify_no_artist(items: List<&2, Library.FavoriteArtist>) -> IO(Unit):
  match items:
    case Nil{}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Toggling a favorite artist off did not remove it.")

def verify_two_favorites(items: Maybe<&2, List<&2, Music.Track>>) -> IO(Unit):
  match items:
    case Some{_ <> _ <> Nil{}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Bulk Favorite did not include every playlist track.")

def verify_no_favorites(items: Maybe<&2, List<&2, Music.Track>>) -> IO(Unit):
  match items:
    case Some{Nil{}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Bulk Unfavorite did not remove every playlist track.")

def bulk_favorite_contract(+db: Library.Library) -> IO(Unit):
  do IO<Unit>:
    expect(Library.playlist_has_liked(Library.playlist(db, 1), favorite_items(db)), "Favorite membership was not detected in playlist.")
    expect(Library.playlist_has_unliked(Library.playlist(db, 1), favorite_items(db)), "Unfavorited membership was not detected in playlist.")
    +all_liked : Library.Library <- changed(Library.apply(db, Library.FavoritePlaylist{1}))
    verify_two_favorites(Library.tracks(all_liked, Library.Liked{}))
    +all_unliked : Library.Library <- changed(Library.apply(all_liked, Library.UnfavoritePlaylist{1}))
    verify_no_favorites(Library.tracks(all_unliked, Library.Liked{}))
    +roundtrip : Library.Library <- changed(Library.apply(all_unliked, Library.FavoritePlaylist{1}))
    +again : Library.Library <- changed(Library.apply(roundtrip, Library.FavoritePlaylist{1}))
    expect(String.eq(Store.encode(roundtrip), Store.encode(again)), "Bulk Favorite was not idempotent.")

def import_command(data: Result<&2, &2, String, Library.Command>) -> IO(Library.Command):
  match data:
    case Done{command}:
      IO.pure(Library.Command, command)
    case Fail{cause}:
      IO.die(Library.Command, 1, cause)

def rejected_drift(data: Result<&2, &2, String, Library.Command>) -> IO(Unit):
  match data:
    case Fail{_}:
      IO.pure(Unit, Unit{})
    case Done{_}:
      IO.die(Unit, 1, "An invalid Drift export parsed successfully.")

def verify_merge(items: Maybe<&2, List<&2, Music.Track>>) -> IO(Unit):
  match items:
    case Some{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "A \"song\"", _, _, _, _} <> Music.Track{Music.TrackId{"LMNOPQRSTUV"}, "New song", _, None{}, None{}, Some{162}} <> Nil{}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Import replaced existing metadata, duplicated an ID, or changed track order.")

def import_contract(db: Library.Library) -> IO(Unit):
  do IO<Unit>:
    rejected_drift(Drift.parse("{\"playlists\":{"))
    rejected_drift(Drift.parse("{\"playlists\":{\"Mix\":true}}"))
    rejected_drift(Drift.parse("{\"playlists\":{\"Mix\":[{\"duration\":1.5}]}}"))
    rejected_drift(Drift.parse("{\"playlists\":{\"Mix\":[{\"duration\":true}]}}"))
    rejected_drift(Drift.parse("{\"playlists\":{\"Mix\":[{\"duration\":4294967296}]}}"))

    +edit : Library.Command <- import_command(Drift.parse("{\"playlists\":{\"Renamed\":[{\"id\":\"ABCDEFGHIJK\",\"title\":\"Duplicate\"},{\"id\":\"LMNOPQRSTUV\",\"title\":\"New song\",\"duration\":162}],\"Empty\":[]}}"))
    +merged : Library.Library <- changed(Library.apply(db, edit))
    verify_rename(Library.playlist(merged, 1))
    verify_merge(Library.tracks(merged, Library.Custom{1}))
    +again : Library.Library <- changed(Library.apply(merged, edit))
    expect(String.eq(Store.encode(merged), Store.encode(again)) && Nat.is_eq(Library.total(again), 3n), "Reimport was not idempotent.")
    rejected(Library.apply(Library.Library{4294967295, [], [], []}, edit), "Import bypassed playlist ID exhaustion.")

def main() -> IO(Unit):
  do IO<Unit>:
    +artist : Library.FavoriteArtist = Library.FavoriteArtist{"UCabcdefghijklmnopqrstuv", "Favorite Artist"}
    +artist_added : Library.Library <- changed(Library.apply(Library.empty(), Library.ToggleArtist{artist}))
    expect(Library.has_favorite_artist(Library.favorite_artists(artist_added), "UCabcdefghijklmnopqrstuv"), "Artist was not added to Favorites.")
    +artist_json : String = Store.encode(artist_added)
    +artist_decoded : Result<&2, &2, String, Library.Library> = Store.decode(artist_json)
    +artist_roundtrip : Library.Library <- changed(artist_decoded)
    verify_artist(Library.favorite_artists(artist_roundtrip))
    +artist_removed : Library.Library <- changed(Library.apply(artist_added, Library.ToggleArtist{artist}))
    verify_no_artist(Library.favorite_artists(artist_removed))
    rejected(Library.apply(Library.empty(), Library.ToggleArtist{Library.FavoriteArtist{"invalid", "Bad Artist"}}), "Invalid artist ID was accepted.")

    +track : Music.Track = Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "A \"song\"", "Artíst", Some{"https://i.ytimg.com/cover.jpg"}, Some{"Album"}, Some{185}}
    +liked : Library.Library <- changed(Library.apply(Library.empty(), Library.SaveTrack{Library.Liked{}, track}))
    +liked_twice : Library.Library <- changed(Library.apply(liked, Library.SaveTrack{Library.Liked{}, track}))
    verify_membership(Library.tracks(liked_twice, Library.Liked{}))
    +created : Library.Library <- changed(Library.apply(liked_twice, Library.CreatePlaylist{" Mix "}))
    rejected(Library.apply(created, Library.CreatePlaylist{"Mix"}), "Duplicate playlist name was accepted.")
    rejected(Library.apply(created, Library.CreatePlaylist{"Favorites"}), "Reserved playlist name was accepted.")
    rejected(Library.apply(created, Library.RenamePlaylist{1, "Favorites"}), "Rename accepted a reserved playlist name.")
    Library.Library <- changed(Store.decode("[\"playtone-library-1\",\"2\",[],[[\"1\",\"Favorites\",[]]]]"))
    rejected(Library.apply(created, Library.CreatePlaylist{""}), "Empty playlist name was accepted.")
    rejected(Library.apply(created, Library.SaveTrack{Library.Custom{9}, track}), "A missing playlist accepted a track.")

    +added : Library.Library <- changed(Library.apply(created, Library.SaveTrack{Library.Custom{1}, track}))
    other : Music.Track = Music.Track{Music.TrackId{"LMNOPQRSTUV"}, "Other song", "Other artist", None{}, None{}, Some{162}}
    +filled : Library.Library <- changed(Library.apply(added, Library.SaveTrack{Library.Custom{1}, other}))
    bulk_favorite_contract(filled)
    renamed : Library.Library <- changed(Library.apply(added, Library.RenamePlaylist{1, "Renamed"}))
    +roundtrip : Library.Library <- changed(Store.decode(Store.encode(renamed)))
    verify_rename(Library.playlist(roundtrip, 1))
    verify_membership(Library.tracks(roundtrip, Library.Custom{1}))
    import_contract(roundtrip)
    +deleted : Library.Library <- changed(Library.apply(roundtrip, Library.DeletePlaylist{1}))
    rejected(Library.apply(deleted, Library.DeletePlaylist{1}), "Delete replaced a missing playlist.")
    verify_membership(Library.tracks(deleted, Library.Liked{}))
    rejected(Store.decode("[\"wrong-version\",\"1\",[],[]]"), "Unknown storage version accepted.")
    rejected(Store.decode("[\"playtone-library-1\",\"1\",[],[[\"1\",\"Mix\",[]]]]"), "Invalid next playlist ID accepted.")
    IO.print("Library contract tests passed.")
