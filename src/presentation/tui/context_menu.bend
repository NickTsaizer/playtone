import Base
import ../../app_menu.bend as App
import ../../catalog.bend as Catalog
import ../../history.bend as History
import ../../library.bend as Library
import ../../library_menu.bend as Menu
import ../../track_group.bend as Groups
import ../../ytmusic.bend as Music

def entry_tracks(items: List<&2, Catalog.Entry>) -> List<&2, Music.Track>:
  match items:
    case Nil{}:
      []
    case Catalog.Song{track} <> rest:
      track <> entry_tracks(rest)
    case _ <> rest:
      entry_tracks(rest)

def tracks_or_empty(found: Maybe<&2, List<&2, Music.Track>>) -> List<&2, Music.Track>:
  match found:
    case Some{items}:
      items
    case None{}:
      []

def favorite_tracks(db: Library.Library) -> List<&2, Music.Track>:
  tracks_or_empty(Library.tracks(db, Library.Liked{}))

def playlist_context_items(found: Maybe<&2, Library.Playlist>, +favorites: List<&2, Music.Track>) -> List<&2, App.ContextItem>:
  match found:
    case Some{Library.Playlist{+id, +name, +items}}:
      +can_add = Library.has_unliked(items, favorites)
      +can_remove = Library.has_liked(items, favorites)
      +group = Groups.make(items, Some{name}, Groups.LibraryPlaylist{})
      +radio = Bool.pick(List<&2, App.ContextItem>, Nat.is_eq(List.length(&2, Music.Track, items), 0n), [],
        [App.ContextItem{"Group Radio", App.Recommendation{0n, group, "", name}}, App.ContextItem{"Smart Shuffle", App.Recommendation{1n, group, "", name}}])
      List.append(&2, App.ContextItem,
        [App.ContextItem{"Rename", App.RenamePlaylist{}}, App.ContextItem{"Delete", App.DeletePlaylist{}}],
        List.append(&2, App.ContextItem, radio,
          List.append(&2, App.ContextItem,
            Bool.pick(List<&2, App.ContextItem>, can_add, [App.ContextItem{"Add to Favorites", App.FavoritePlaylist{id}}], []),
            Bool.pick(List<&2, App.ContextItem>, can_remove, [App.ContextItem{"Remove from Favorites", App.UnfavoritePlaylist{id}}], []))))
    case None{}:
      []

def track_context_item(favorite: Bool, +track: Music.Track) -> List<&2, App.ContextItem>:
  match favorite:
    case True{}:
      [App.ContextItem{"Remove from Favorites", App.UnfavoriteTrack{track}}, App.ContextItem{"Track Radio", App.Recommendation{0n, Groups.make([track], Some{"Track"}, Groups.ManualSelection{}), "", "Track"}}]
    case False{}:
      [App.ContextItem{"Add to Favorites", App.FavoriteTrack{track}}, App.ContextItem{"Track Radio", App.Recommendation{0n, Groups.make([track], Some{"Track"}, Groups.ManualSelection{}), "", "Track"}}]

def playlist_track_context_items(items: List<&2, Library.Playlist>, +track: Music.Track) -> List<&2, App.ContextItem>:
  match items:
    case Nil{}:
      []
    case Library.Playlist{+id, +name, +tracks} <> rest:
      +present = Library.has_track(tracks, Library.track_id(track))
      +label = Bool.pick(String, present, "Remove from " ++ name, "Add to " ++ name)
      +command = Bool.pick(App.ContextCommand, present, App.RemoveTrackFromPlaylist{track, id}, App.AddTrackToPlaylist{track, id})
      App.ContextItem{label, command} <> playlist_track_context_items(rest, track)

def custom_playlists(db: Library.Library) -> List<&2, Library.Playlist>:
  match db:
    case Library.Library{_, _, _, items}:
      items

def track_context_items(found: Maybe<&2, Catalog.Entry>, +favorites: List<&2, Music.Track>, db: Library.Library) -> List<&2, App.ContextItem>:
  match found:
    case Some{Catalog.Song{+track}}:
      List.append(&2, App.ContextItem,
        track_context_item(Library.has_track(favorites, Library.track_id(track)), track),
        playlist_track_context_items(custom_playlists(db), track))
    case Some{Catalog.Artist{Catalog.ArtistId{+id}, +title, _, _}}:
      +favorite = Bool.pick(List<&2, App.ContextItem>, Library.has_favorite_artist(Library.favorite_artists(db), id),
        [App.ContextItem{"Remove from Favorites", App.ToggleFavoriteArtist{id, title}}],
        [App.ContextItem{"Add to Favorites", App.ToggleFavoriteArtist{id, title}}])
      List.append(&2, App.ContextItem, favorite, [App.ContextItem{"Artist Radio", App.Recommendation{2n, Groups.make([], Some{title}, Groups.Favorites{}), id, title}}])
    case _:
      []

def favorite_artist_context_items(found: Maybe<&2, Library.FavoriteArtist>) -> List<&2, App.ContextItem>:
  match found:
    case Some{Library.FavoriteArtist{+id, +name}}:
      [App.ContextItem{"Remove from Favorites", App.ToggleFavoriteArtist{id, name}},
       App.ContextItem{"Artist Radio", App.Recommendation{2n, Groups.make([], Some{name}, Groups.Favorites{}), id, name}}]
    case None{}:
      []

def liked_context_items(target: Library.Target, db: Library.Library) -> List<&2, App.ContextItem>:
  match target:
    case Library.Liked{}:
      +group = Groups.favorites(favorite_tracks(db))
      [App.ContextItem{"Group Radio", App.Recommendation{0n, group, "", "Favorites"}},
       App.ContextItem{"Smart Shuffle", App.Recommendation{1n, group, "", "Favorites"}}]
    case _:
      []

def library_context_items(+menu: Menu.Menu) -> List<&2, App.ContextItem>:
  +db = Menu.database(menu)
  List.append(&2, App.ContextItem,
    liked_context_items(Menu.target(menu), db),
    List.append(&2, App.ContextItem,
      playlist_context_items(Menu.highlighted(menu), favorite_tracks(db)),
      favorite_artist_context_items(Menu.highlighted_artist(menu))))

def recent_group_context_items(page: History.Page) -> List<&2, App.ContextItem>:
  match page:
    case History.Page{History.RecentPage{}, History.Found{items, _, _, _, _}}:
      +tracks = entry_tracks(items)
      +group = Groups.recently_played(tracks)
      Bool.pick(List<&2, App.ContextItem>, Nat.is_eq(List.length(&2, Music.Track, tracks), 0n), [],
        [App.ContextItem{"Group Radio", App.Recommendation{0n, group, "", "Recently Played"}},
         App.ContextItem{"Smart Shuffle", App.Recommendation{1n, group, "", "Recently Played"}}])
    case _:
      []

def result_context_items(+page: History.Page, +db: Library.Library) -> List<&2, App.ContextItem>:
  List.append(&2, App.ContextItem,
    track_context_items(History.selected(page), favorite_tracks(db), db),
    recent_group_context_items(page))
