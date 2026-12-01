import ./library.bend as Library
import ./ytmusic.bend as Music

type Origin is Data:
  LibraryPlaylist{}
  Favorites{}
  RecentlyPlayed{}
  ArtistTopTracks{}
  ManualSelection{}
  PlaybackQueue{}
  CatalogGroup{}

type TrackGroup is Data:
  TrackGroup{tracks: List<&2, Music.Track>, title: Maybe<&2, String>, origin: Origin}

def make(tracks: List<&2, Music.Track>, title: Maybe<&2, String>, origin: Origin) -> TrackGroup:
  TrackGroup{tracks, title, origin}

def from_playlist(playlist: Library.Playlist) -> TrackGroup:
  match playlist:
    case Library.Playlist{_, name, items}:
      TrackGroup{items, Some{name}, LibraryPlaylist{}}

def favorites(items: List<&2, Music.Track>) -> TrackGroup:
  TrackGroup{items, Some{"Favorites"}, Favorites{}}

def recently_played(items: List<&2, Music.Track>) -> TrackGroup:
  TrackGroup{items, Some{"Recently Played"}, RecentlyPlayed{}}

def artist_top_tracks(name: String, items: List<&2, Music.Track>) -> TrackGroup:
  TrackGroup{items, Some{name}, ArtistTopTracks{}}

def tracks(group: TrackGroup) -> List<&2, Music.Track>:
  match group:
    case TrackGroup{items, _, _}:
      items

def size(group: TrackGroup) -> Nat:
  List.length(&2, Music.Track, tracks(group))

def seeds_at(items: List<&2, Music.Track>, index: Nat) -> Maybe<&2, Music.Track>:
  List.get(&2, Music.Track, items, index)

def append_seed(found: Maybe<&2, Music.Track>, rest: List<&2, Music.Track>) -> List<&2, Music.Track>:
  match found:
    case Some{track}:
      track <> rest
    case None{}:
      rest

def sample_indices(+items: List<&2, Music.Track>, count: Nat, +position: Nat, +total: Nat, +last: Nat) -> List<&2, Music.Track>:
  match count:
    case 0n:
      []
    case 1n:
      +index = Bool.pick(Nat, Nat.is_eq(total, 1n), Nat.div(last, 2n), last)
      append_seed(seeds_at(items, index), [])
    case 1n+remaining:
      +index = Nat.div(Nat.mul(position, last), Nat.sub(total, 1n))
      append_seed(seeds_at(items, index), sample_indices(items, remaining, Nat.add(position, 1n), total, last))

def seeds_count(+items: List<&2, Music.Track>, +count: Nat) -> List<&2, Music.Track>:
  match count:
    case 0n:
      []
    case _:
      sample_indices(items, count, 0n, count, Nat.sub(List.length(&2, Music.Track, items), 1n))

def seeds_limit(+items: List<&2, Music.Track>, limit: Nat) -> List<&2, Music.Track>:
  seeds_count(items, Nat.min(limit, List.length(&2, Music.Track, items)))

def seeds_for(items: List<&2, Music.Track>, limit: Nat) -> List<&2, Music.Track>:
  seeds_limit(items, limit)

def seeds(group: TrackGroup, limit: Nat) -> List<&2, Music.Track>:
  seeds_for(tracks(group), limit)
