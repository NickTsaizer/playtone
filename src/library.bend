import Base
import ./safe_text.bend as Text
import ./ytmusic.bend as Music

type Target is Data:
  Liked{}
  Custom{id: U32}
  Artist{artist: FavoriteArtist}
  RecentlyPlayed{}

type Playlist is Data:
  Playlist{id: U32, name: String, items: List<&2, Music.Track>}

type FavoriteArtist is Data:
  FavoriteArtist{id: String, name: String}

type Library is Data:
  Library{next_id: U32, liked: List<&2, Music.Track>, liked_artists: List<&2, FavoriteArtist>, playlists: List<&2, Playlist>}

type Imported is Data:
  ImportedFavorites{tracks: List<&2, Music.Track>}
  ImportedPlaylist{name: String, tracks: List<&2, Music.Track>}

type Command is Data:
  CreatePlaylist{name: String}
  RenamePlaylist{id: U32, name: String}
  DeletePlaylist{id: U32}
  SaveTrack{target: Target, track: Music.Track}
  ToggleLiked{track: Music.Track}
  ToggleArtist{artist: FavoriteArtist}
  FavoritePlaylist{id: U32}
  UnfavoritePlaylist{id: U32}
  RemoveTrack{target: Target, id: Music.TrackId}
  ImportPlaylists{lists: List<&2, Imported>}
  CopyPlaylist{name: String, tracks: List<&2, Music.Track>}

def empty() -> Library:
  Library{1, [], [], []}

def track_limit() -> Nat:
  65536n

def playlist_limit() -> Nat:
  64n

def metadata_limit() -> Nat:
  160n

def favorites_name() -> String:
  "Favorites"

def valid_name(+name: String) -> Bool:
  Bool.not(String.is_empty(name)) && Nat.is_le(String.length(name), 60n) && Text.has_no_controls(name) && String.eq(name, String.trim(name))

def track_id(track: Music.Track) -> Music.TrackId:
  match track:
    case Music.Track{id, _, _, _, _, _}:
      id

def same_id(a: Music.TrackId, b: Music.TrackId) -> Bool:
  match a b:
    case Music.TrackId{x} Music.TrackId{y}:
      String.eq(x, y)

def favorite_artists(db: Library) -> List<&2, FavoriteArtist>:
  match db:
    case Library{_, _, artists, _}:
      artists

def artist_key(artist: FavoriteArtist) -> String:
  match artist:
    case FavoriteArtist{id, _}:
      id

def has_favorite_artist(items: List<&2, FavoriteArtist>, +id: String) -> Bool:
  match items:
    case Nil{}:
      False{}
    case artist <> rest:
      String.eq(artist_key(artist), id) || has_favorite_artist(rest, id)

def erase_artist_if(same: Bool, artist: FavoriteArtist, tail: List<&2, FavoriteArtist>) -> List<&2, FavoriteArtist>:
  match same:
    case True{}:
      tail
    case False{}:
      artist <> tail

def erase_artist(items: List<&2, FavoriteArtist>, +id: String) -> List<&2, FavoriteArtist>:
  match items:
    case Nil{}:
      []
    case +artist <> rest:
      erase_artist_if(String.eq(artist_key(artist), id), artist, erase_artist(rest, id))

def has_track(items: List<&2, Music.Track>, +id: Music.TrackId) -> Bool:
  match items:
    case Nil{}:
      False{}
    case item <> rest:
      same_id(track_id(item), id) || has_track(rest, id)

def put_if(same: Bool, head: Music.Track, rest: List<&2, Music.Track>, changed: List<&2, Music.Track>) -> List<&2, Music.Track>:
  match same:
    case True{}:
      head <> rest
    case False{}:
      head <> changed

def put(items: List<&2, Music.Track>, +track: Music.Track) -> List<&2, Music.Track>:
  match items:
    case Nil{}:
      [track]
    case +head <> +rest:
      put_if(same_id(track_id(head), track_id(track)), head, rest, put(rest, track))

def keep_if(same: Bool, track: Music.Track, items: List<&2, Music.Track>) -> List<&2, Music.Track>:
  match same:
    case True{}:
      items
    case False{}:
      track <> items

def erase(items: List<&2, Music.Track>, +id: Music.TrackId) -> List<&2, Music.Track>:
  match items:
    case Nil{}:
      []
    case +track <> rest:
      keep_if(same_id(track_id(track), id), track, erase(rest, id))

def key(item: Playlist) -> U32:
  match item:
    case Playlist{id, _, _}:
      id

def match_playlist(same: Bool, item: Playlist, found: Maybe<&2, Playlist>) -> Maybe<&2, Playlist>:
  match same:
    case True{}:
      Some{item}
    case False{}:
      found

def find(items: List<&2, Playlist>, +id: U32) -> Maybe<&2, Playlist>:
  match items:
    case Nil{}:
      None{}
    case +item <> rest:
      match_playlist(U32.is_eq(id, key(item)), item, find(rest, id))

def playlist(db: Library, id: U32) -> Maybe<&2, Playlist>:
  match db:
    case Library{_, _, _, items}:
      find(items, id)

def list_tracks(item: Maybe<&2, Playlist>) -> Maybe<&2, List<&2, Music.Track>>:
  match item:
    case Some{Playlist{_, _, items}}:
      Some{items}
    case None{}:
      None{}

def tracks(db: Library, target: Target) -> Maybe<&2, List<&2, Music.Track>>:
  match db target:
    case Library{_, liked, _, _} Liked{}:
      Some{liked}
    case Library{_, _, _, items} Custom{id}:
      list_tracks(find(items, id))
    case _ Artist{_}:
      None{}
    case _ RecentlyPlayed{}:
      None{}

def count_lists(items: List<&2, Playlist>) -> Nat:
  match items:
    case Nil{}:
      0n
    case Playlist{_, _, tracks} <> rest:
      Nat.add(List.length(&2, Music.Track, tracks), count_lists(rest))

def total(db: Library) -> Nat:
  match db:
    case Library{_, liked, artists, items}:
      Nat.add(Nat.add(List.length(&2, Music.Track, liked), List.length(&2, FavoriteArtist, artists)), count_lists(items))

def id_named(items: List<&2, Playlist>, +except_id: U32, +name: String) -> Maybe<&2, U32>:
  match items:
    case Nil{}:
      None{}
    case Playlist{+id, title, _} <> rest:
      +matches = Bool.not(U32.is_eq(id, except_id)) && String.eq(title, name)
      Bool.pick(Maybe<&2, U32>, matches, Some{id}, id_named(rest, except_id, name))

def name_taken(items: List<&2, Playlist>, except_id: U32, name: String) -> Bool:
  Maybe.is_some(&2, U32, id_named(items, except_id, name))

def replace_if(same: Bool, original: Playlist, replacement: Maybe<&2, Playlist>, rest: List<&2, Playlist>) -> List<&2, Playlist>:
  match same replacement:
    case True{} Some{item}:
      item <> rest
    case True{} None{}:
      rest
    case False{} _:
      original <> rest

def replace(items: List<&2, Playlist>, +id: U32, +replacement: Maybe<&2, Playlist>) -> List<&2, Playlist>:
  match items:
    case Nil{}:
      []
    case +item <> rest:
      replace_if(U32.is_eq(id, key(item)), item, replacement, replace(rest, id, replacement))

def valid_custom_name(valid: Bool, duplicate: Bool) -> Maybe<&2, String>:
  match valid duplicate:
    case False{} _:
      Some{"Use a name of 1 to 60 characters other than " ++ favorites_name() ++ "."}
    case True{} True{}:
      Some{"A playlist with that name already exists."}
    case True{} False{}:
      None{}

def checked_name(+name: String, duplicate: Bool) -> Maybe<&2, String>:
  valid_custom_name(valid_name(name) && Bool.not(String.eq(name, favorites_name())), duplicate)

def add_playlist(problem: Maybe<&2, String>, full: Bool, +id: U32, liked: List<&2, Music.Track>, artists: List<&2, FavoriteArtist>, items: List<&2, Playlist>, name: String) -> Result<&2, &2, String, Library>:
  match problem full:
    case Some{cause} _:
      Fail{cause}
    case None{} True{}:
      Fail{"Cannot create another custom playlist."}
    case None{} False{}:
      Done{Library{(id + 1 : U32), liked, artists, List.append(&2, Playlist, items, [Playlist{id, name, []}])}}

def create(db: Library, +name: String) -> Result<&2, &2, String, Library>:
  match db:
    case Library{+id, liked, artists, +items}:
      add_playlist(checked_name(name, name_taken(items, 0, name)), U32.is_eq(id, 4294967295) || Nat.is_le(playlist_limit(), List.length(&2, Playlist, items)), id, liked, artists, items, name)

def rename_existing(found: Maybe<&2, Playlist>, problem: Maybe<&2, String>, db: Library, name: String) -> Result<&2, &2, String, Library>:
  match found problem db:
    case None{} _ _:
      Fail{"Playlist no longer exists."}
    case _ Some{cause} _:
      Fail{cause}
    case Some{Playlist{+id, _, tracks}} None{} Library{next, liked, artists, items}:
      Done{Library{next, liked, artists, replace(items, id, Some{Playlist{id, name, tracks}})}}

def rename(db: Library, +id: U32, +name: String) -> Result<&2, &2, String, Library>:
  match db:
    case Library{next, liked, artists, +items}:
      rename_existing(find(items, id), checked_name(name, name_taken(items, id, name)), Library{next, liked, artists, items}, name)

def delete_existing(found: Maybe<&2, Playlist>, db: Library) -> Result<&2, &2, String, Library>:
  match found db:
    case None{} _:
      Fail{"Playlist no longer exists."}
    case Some{Playlist{id, _, _}} Library{next, liked, artists, items}:
      Done{Library{next, liked, artists, replace(items, id, None{})}}

def delete(+db: Library, id: U32) -> Result<&2, &2, String, Library>:
  delete_existing(playlist(db, id), db)

def cleaned(value: String) -> String:
  String.trim(Text.sanitize(String.take(value, metadata_limit())))

def clean_album(album: Maybe<&2, String>) -> Maybe<&2, String>:
  match album:
    case Some{text}:
      +clean = cleaned(text)
      Bool.pick(Maybe<&2, String>, String.is_empty(clean), None{}, Some{clean})
    case None{}:
      None{}

def clean_track(track: Music.Track) -> Music.Track:
  match track:
    case Music.Track{id, title, artist, _, album, duration}:
      Music.Track{id, cleaned(title), cleaned(artist), None{}, clean_album(album), duration}

def valid_field(nonempty: Bool, +value: String) -> Bool:
  (Bool.not(nonempty) || Bool.not(String.is_empty(value))) && Nat.is_le(String.length(value), metadata_limit()) && Text.has_no_controls(value) && String.eq(value, String.trim(value))

def clean_artist(artist: FavoriteArtist) -> FavoriteArtist:
  match artist:
    case FavoriteArtist{id, name}:
      FavoriteArtist{id, cleaned(name)}

def valid_artist(artist: FavoriteArtist) -> Bool:
  match artist:
    case FavoriteArtist{+id, +name}:
      String.starts_with(id, "UC") && Nat.is_eq(String.length(id), 24n) && Music.valid_chars(id) && valid_field(True{}, name)

def valid_album(album: Maybe<&2, String>) -> Bool:
  match album:
    case Some{value}:
      valid_field(True{}, value)
    case None{}:
      True{}

def valid_id(id: Maybe<&2, Music.TrackId>) -> Bool:
  match id:
    case Some{_}:
      True{}
    case None{}:
      False{}

def valid_track(track: Music.Track) -> Bool:
  match track:
    case Music.Track{Music.TrackId{id}, title, artist, None{}, album, _}:
      valid_id(Music.track_id(id)) && valid_field(True{}, title) && valid_field(False{}, artist) && valid_album(album)
    case _:
      False{}

def write_custom(found: Maybe<&2, Playlist>, db: Library, tracks: List<&2, Music.Track>) -> Result<&2, &2, String, Library>:
  match found db:
    case Some{Playlist{+id, name, _}} Library{next, liked, artists, items}:
      Done{Library{next, liked, artists, replace(items, id, Some{Playlist{id, name, tracks}})}}
    case None{} _:
      Fail{"Playlist no longer exists."}

def write_tracks(db: Library, target: Target, items: List<&2, Music.Track>) -> Result<&2, &2, String, Library>:
  match db target:
    case Library{next, _, artists, playlists} Liked{}:
      Done{Library{next, items, artists, playlists}}
    case +library Custom{id}:
      write_custom(playlist(library, id), library, items)
    case _ Artist{_}:
      Fail{"Favorite artists are not track playlists."}
    case _ RecentlyPlayed{}:
      Fail{"Recently Played is read-only."}

def save_if(present: Bool, full: Bool, db: Library, target: Target, items: List<&2, Music.Track>, track: Music.Track) -> Result<&2, &2, String, Library>:
  match present full:
    case True{} _:
      Done{db}
    case False{} True{}:
      Fail{"Library holds at most 65,536 track memberships."}
    case False{} False{}:
      write_tracks(db, target, put(items, track))

def save_existing(found: Maybe<&2, List<&2, Music.Track>>, +db: Library, target: Target, +track: Music.Track) -> Result<&2, &2, String, Library>:
  match found:
    case None{}:
      Fail{"Playlist no longer exists."}
    case Some{+items}:
      save_if(has_track(items, track_id(track)), Nat.is_le(track_limit(), total(db)), db, target, items, track)

def remove_existing(found: Maybe<&2, List<&2, Music.Track>>, db: Library, target: Target, id: Music.TrackId) -> Result<&2, &2, String, Library>:
  match found:
    case None{}:
      Fail{"Playlist no longer exists."}
    case Some{items}:
      write_tracks(db, target, erase(items, id))

def save_clean(valid: Bool, +db: Library, +target: Target, track: Music.Track) -> Result<&2, &2, String, Library>:
  match valid:
    case False{}:
      Fail{"Track metadata cannot be saved."}
    case True{}:
      save_existing(tracks(db, target), db, target, track)

def save(db: Library, target: Target, +track: Music.Track) -> Result<&2, &2, String, Library>:
  save_clean(valid_track(track), db, target, track)

def toggle(found: Bool, db: Library, track: Music.Track) -> Result<&2, &2, String, Library>:
  match found db:
    case True{} Library{next, liked, artists, items}:
      Done{Library{next, erase(liked, track_id(track)), artists, items}}
    case False{} database:
      save(database, Liked{}, clean_track(track))

def toggle_liked(+db: Library, +track: Music.Track) -> Result<&2, &2, String, Library>:
  match db:
    case Library{_, liked, _, _}:
      toggle(has_track(liked, track_id(track)), db, track)

def add_artist_if(valid: Bool, full: Bool, +next: U32, liked: List<&2, Music.Track>, artists: List<&2, FavoriteArtist>, playlists: List<&2, Playlist>, artist: FavoriteArtist) -> Result<&2, &2, String, Library>:
  match valid full:
    case False{} _:
      Fail{"Artist metadata cannot be saved."}
    case True{} True{}:
      Fail{"Library holds at most 65,536 memberships."}
    case True{} False{}:
      Done{Library{next, liked, List.append(&2, FavoriteArtist, artists, [clean_artist(artist)]), playlists}}

def toggle_artist_existing(found: Bool, +db: Library, +artist: FavoriteArtist) -> Result<&2, &2, String, Library>:
  match found db:
    case True{} Library{next, liked, artists, playlists}:
      Done{Library{next, liked, erase_artist(artists, artist_key(artist)), playlists}}
    case False{} Library{next, liked, artists, playlists}:
      add_artist_if(valid_artist(artist), Nat.is_le(track_limit(), total(db)), next, liked, artists, playlists, artist)

def toggle_favorite_artist(+db: Library, +artist: FavoriteArtist) -> Result<&2, &2, String, Library>:
  match db:
    case Library{_, _, artists, _}:
      toggle_artist_existing(has_favorite_artist(artists, artist_key(artist)), db, artist)

def has_liked(items: List<&2, Music.Track>, +liked: List<&2, Music.Track>) -> Bool:
  match items:
    case Nil{}:
      False{}
    case track <> rest:
      has_track(liked, track_id(track)) || has_liked(rest, liked)

def has_unliked(items: List<&2, Music.Track>, +liked: List<&2, Music.Track>) -> Bool:
  match items:
    case Nil{}:
      False{}
    case track <> rest:
      Bool.not(has_track(liked, track_id(track))) || has_unliked(rest, liked)

def playlist_has_liked(found: Maybe<&2, Playlist>, liked: List<&2, Music.Track>) -> Bool:
  match found:
    case Some{Playlist{_, _, items}}:
      has_liked(items, liked)
    case None{}:
      False{}

def playlist_has_unliked(found: Maybe<&2, Playlist>, liked: List<&2, Music.Track>) -> Bool:
  match found:
    case Some{Playlist{_, _, items}}:
      has_unliked(items, liked)
    case None{}:
      False{}

def favorite_all(items: List<&2, Music.Track>, state: Result<&2, &2, String, Library>) -> Result<&2, &2, String, Library>:
  match items state:
    case track <> rest Done{db}:
      favorite_all(rest, save(db, Liked{}, track))
    case _ _:
      state

def unfavorite_all(items: List<&2, Music.Track>, +liked: List<&2, Music.Track>) -> List<&2, Music.Track>:
  match items:
    case Nil{}:
      liked
    case track <> rest:
      unfavorite_all(rest, erase(liked, track_id(track)))

def favorite_playlist(found: Maybe<&2, Playlist>, db: Library) -> Result<&2, &2, String, Library>:
  match found:
    case Some{Playlist{_, _, items}}:
      favorite_all(items, Done{db})
    case None{}:
      Fail{"Playlist no longer exists."}

def unfavorite_playlist(found: Maybe<&2, Playlist>, db: Library) -> Result<&2, &2, String, Library>:
  match found db:
    case Some{Playlist{_, _, items}} Library{next, liked, artists, playlists}:
      Done{Library{next, unfavorite_all(items, liked), artists, playlists}}
    case None{} _:
      Fail{"Playlist no longer exists."}

def import_tracks(items: List<&2, Music.Track>, state: Result<&2, &2, String, Library>, +target: Target) -> Result<&2, &2, String, Library>:
  match items state:
    case track <> rest Done{db}:
      import_tracks(rest, save(db, target, clean_track(track)), target)
    case _ _:
      state

def import_custom(found: Maybe<&2, U32>, db: Library, next: U32, name: String, items: List<&2, Music.Track>) -> Result<&2, &2, String, Library>:
  match found:
    case Some{id}:
      import_tracks(items, Done{db}, Custom{id})
    case None{}:
      import_tracks(items, create(db, name), Custom{next})

def import_list(+db: Library, source: Imported) -> Result<&2, &2, String, Library>:
  match db source:
    case _ ImportedFavorites{items}:
      import_tracks(items, Done{db}, Liked{})
    case Library{next, _, _, lists} ImportedPlaylist{+name, items}:
      +title = String.trim(name)
      import_custom(id_named(lists, 0, title), db, next, title, items)

def import_lists(sources: List<&2, Imported>, state: Result<&2, &2, String, Library>) -> Result<&2, &2, String, Library>:
  match sources state:
    case item <> rest Done{db}:
      import_lists(rest, import_list(db, item))
    case _ _:
      state

def reserved_or_taken(lists: List<&2, Playlist>, +name: String) -> Bool:
  String.eq(name, favorites_name()) || name_taken(lists, 0, name)

def suffixed(+base: String, index: Nat) -> String:
  +suffix = "_" ++ Nat.show(index)
  String.take(base, Nat.sub(60n, String.length(suffix))) ++ suffix

def available_name(fuel: Nat, taken: Bool, +candidate: String, +base: String, +index: Nat, +lists: List<&2, Playlist>) -> String:
  match fuel taken:
    case _ False{}:
      candidate
    case 0n True{}:
      ""
    case 1n+left True{}:
      +next = suffixed(base, index)
      available_name(left, reserved_or_taken(lists, next), next, base, 1n+index, lists)

def copy_playlist(+db: Library, +name: String, tracks: List<&2, Music.Track>) -> Result<&2, &2, String, Library>:
  match db:
    case Library{next, _, _, +lists}:
      +base = String.trim(String.take(String.trim(Text.sanitize(name)), 60n))
      +chosen = available_name(1n+playlist_limit(), reserved_or_taken(lists, base), base, base, 1n, lists)
      import_tracks(tracks, create(db, chosen), Custom{next})

def apply(+db: Library, command: Command) -> Result<&2, &2, String, Library>:
  match command:
    case CreatePlaylist{name}:
      create(db, String.trim(name))
    case RenamePlaylist{id, name}:
      rename(db, id, String.trim(name))
    case DeletePlaylist{id}:
      delete(db, id)
    case SaveTrack{target, track}:
      save(db, target, clean_track(track))
    case ToggleLiked{track}:
      toggle_liked(db, track)
    case ToggleArtist{artist}:
      toggle_favorite_artist(db, artist)
    case FavoritePlaylist{id}:
      favorite_playlist(playlist(db, id), db)
    case UnfavoritePlaylist{id}:
      unfavorite_playlist(playlist(db, id), db)
    case RemoveTrack{+target, id}:
      remove_existing(tracks(db, target), db, target, id)
    case ImportPlaylists{lists}:
      import_lists(lists, Done{db})
    case CopyPlaylist{name, items}:
      copy_playlist(db, name, items)