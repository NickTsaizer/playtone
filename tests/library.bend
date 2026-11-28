import Base
import ../src/drift_import.bend as Drift
import ../src/library.bend as Library
import ../src/library_store.bend as Store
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
    rejected(Library.apply(Library.Library{4294967295, [], []}, edit), "Import bypassed playlist ID exhaustion.")

def main() -> IO(Unit):
  do IO<Unit>:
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

    added : Library.Library <- changed(Library.apply(created, Library.SaveTrack{Library.Custom{1}, track}))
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
