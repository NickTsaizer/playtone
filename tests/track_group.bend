import ../src/library.bend as Library
import ../src/track_group.bend as Groups
import ../src/ytmusic.bend as Music

def track(+id: String) -> Music.Track:
  Music.Track{Music.TrackId{id}, id, "Artist", None{}, None{}, None{}}

def ids(items: List<&2, Music.Track>) -> String:
  match items:
    case Music.Track{Music.TrackId{id}, _, _, _, _, _} <> rest:
      id ++ "," ++ ids(rest)
    case Nil{}:
      ""

def expect(ok: Bool, message: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def verify_playlist_group(group: Groups.TrackGroup) -> IO(Unit):
  match group:
    case Groups.TrackGroup{items, Some{"Local mix"}, Groups.LibraryPlaylist{}}:
      expect(Nat.is_eq(List.length(&2, Music.Track, items), 7n), "Library playlist conversion lost its tracks.")
    case _:
      IO.die(Unit, 1, "Library playlist was not converted into a titled TrackGroup.")

def main() -> IO(Unit):
  do IO<Unit>:
    +items : List<&2, Music.Track> = [track("AAAAAAAAAAA"), track("BBBBBBBBBBB"), track("CCCCCCCCCCC"), track("DDDDDDDDDDD"), track("EEEEEEEEEEE"), track("FFFFFFFFFFF"), track("GGGGGGGGGGG")]
    +group : Groups.TrackGroup = Groups.make(items, Some{"Local mix"}, Groups.LibraryPlaylist{})
    +playlist : Library.Playlist = Library.Playlist{4, "Local mix", items}
    verify_playlist_group(Groups.from_playlist(playlist))
    expect(Nat.is_eq(Groups.size(group), 7n), "TrackGroup size did not match its ordered track list.")
    expect(String.eq(ids(Groups.seeds(group, 3n)), "AAAAAAAAAAA,DDDDDDDDDDD,GGGGGGGGGGG,"), "Seed selection did not sample the full group evenly.")
    expect(String.eq(ids(Groups.seeds(group, 1n)), "DDDDDDDDDDD,"), "A single seed was not selected from the group midpoint.")
    expect(String.eq(ids(Groups.seeds(group, 10n)), ids(items)), "Seed selection did not clamp to the group size.")
    expect(String.is_empty(ids(Groups.seeds(Groups.make([], None{}, Groups.Favorites{}), 3n))), "Empty TrackGroup returned seed tracks.")
    IO.print("TrackGroup tests passed.")
