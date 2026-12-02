import Base
import ../../application/playback_coordinator.bend as PlaybackCoordinator
import ../../artwork.bend as Artwork
import ../../catalog.bend as Catalog
import ../../controls.bend as Controls
import ../../queue.bend as Queue
import ../../history.bend as History
import ../../library.bend as Library
import ../../library_menu.bend as Menu
import ../../playback.bend as Playback
import ../../player_panel.bend as Panel
import ../../ytmusic.bend as Music

type Header is Data:
  Header{back: Bool, forward: Bool, draft: Maybe<&2, String>, query: String}

type View is Data:
  View{header: Header, heading: String, items: List<&2, Catalog.Entry>, selected: Nat, first: Nat, notice: String, bar: Panel.Bar, menu: Menu.Snapshot, playing: Maybe<&2, Music.TrackId>}

def has_page(pages: List<&2, History.Page>) -> Bool:
  match pages:
    case Nil{}:
      False{}
    case _:
      True{}

def search_query(page: History.Page) -> String:
  match page:
    case History.Page{History.SearchPage{query}, _}:
      query
    case _:
      ""

def playlist_name(found: Maybe<&2, Library.Playlist>) -> String:
  match found:
    case Some{Library.Playlist{_, name, _}}:
      name
    case None{}:
      "Library"

def page_heading(location: History.Location, db: Library.Library) -> String:
  match location:
    case History.BrowsePage{title}:
      title
    case History.LocalPage{Library.Liked{}}:
      Library.favorites_name()
    case History.LocalPage{Library.Custom{id}}:
      playlist_name(Library.playlist(db, id))
    case History.RecentPage{}:
      "History"
    case _:
      "Results"

def with_notice(no_override: Bool, current: String, override: String) -> String:
  match no_override:
    case True{}:
      current
    case False{}:
      override

def snapshot_content(content: History.Content, header: Header, heading: String, plain: Bool, override: String, bar: Panel.Bar, menu: Menu.Snapshot, playing: Maybe<&2, Music.TrackId>) -> View:
  match content:
    case History.Welcome{}:
      View{header, heading, [], 0n, 0n, override, bar, menu, playing}
    case History.Awaiting{_}:
      View{header, heading, [], 0n, 0n, with_notice(plain, "Loading...", override), bar, menu, playing}
    case History.Rejected{cause}:
      View{header, heading, [], 0n, 0n, with_notice(plain, cause, override), bar, menu, playing}
    case History.Found{Nil{}, _, _, note, History.Exhausted{}}:
      View{header, heading, [], 0n, 0n, with_notice(plain, "No results. " ++ note, override), bar, menu, playing}
    case History.Found{items, selected, first, note, paging}:
      View{header, heading, items, selected, first, with_notice(plain, History.page_notice(paging, note), override), bar, menu, playing}
    case History.LocalRows{_, _}:
      View{header, heading, [], 0n, 0n, "Playlist could not be displayed.", bar, menu, playing}

def snapshot_page(+page: History.Page, back: Bool, forward: Bool, draft: Maybe<&2, String>, +notice: String, bar: Panel.Bar, db: Library.Library, menu: Menu.Snapshot, playing: Maybe<&2, Music.TrackId>) -> View:
  match page:
    case History.Page{location, content}:
      snapshot_content(content, Header{back, forward, draft, search_query(page)}, page_heading(location, db), String.is_empty(notice), notice, bar, menu, playing)

def snapshot(trail: History.Trail, draft: Maybe<&2, String>, notice: String, bar: Panel.Bar, +db: Library.Library, menu: Menu.Snapshot, playing: Maybe<&2, Music.TrackId>) -> View:
  match trail:
    case History.Trail{past, page, future}:
      snapshot_page(History.materialize(page, db), has_page(past), has_page(future), draft, notice, bar, db, menu, playing)

def selected_entry(view: View) -> Maybe<&2, Catalog.Entry>:
  match view:
    case View{_, _, items, selected, _, _, _, _, _}:
      List.get(&2, Catalog.Entry, items, selected)

def special_playlist(+id: String) -> Bool:
  String.starts_with(id, "H:") || String.starts_with(id, "P:") || String.starts_with(id, "B:")

def internal_playlist_id(+id: String) -> Bool:
  special_playlist(id) || String.starts_with(id, "A:")

def artwork_box(+slot: Artwork.Slot, item: Maybe<&2, Catalog.Entry>, lookup: Bool) -> Artwork.Box:
  match item:
    case Some{Catalog.Song{track}}:
      Artwork.song_box(slot, Some{track}, lookup)
    case Some{Catalog.Artist{Catalog.ArtistId{id}, _, _, cover}}:
      Artwork.entity_box(slot, id, cover)
    case Some{Catalog.Playlist{Catalog.PlaylistId{+id}, _, _, cover}}:
      Bool.pick(Artwork.Box, special_playlist(id), Artwork.Box{slot, None{}, ""}, Artwork.entity_box(slot, id, cover))
    case _:
      Artwork.Box{slot, None{}, ""}

def play_face.base(phase: Playback.Phase, pending: Maybe<&2, PlaybackCoordinator.PlayRequest>, paused: Bool) -> Panel.Face:
  match phase pending paused:
    case _ Some{_} _:
      Panel.ShowLoading{}
    case Playback.Loading{} _ _:
      Panel.ShowLoading{}
    case Playback.Prepared{} _ False{}:
      Panel.ShowLoading{}
    case Playback.Playing{} _ False{}:
      Panel.ShowPause{}
    case _ _ _:
      Panel.ShowPlay{}

def play_face.shuffle(shuffled: Bool, face: Panel.Face) -> Panel.Face:
  match shuffled face:
    case True{} Panel.ShowPlay{}:
      Panel.ShowPlayShuffle{}
    case True{} Panel.ShowPause{}:
      Panel.ShowPauseShuffle{}
    case True{} Panel.ShowLoading{}:
      Panel.ShowLoadingShuffle{}
    case _ _:
      face

def play_face(phase: Playback.Phase, pending: Maybe<&2, PlaybackCoordinator.PlayRequest>, paused: Bool, shuffled: Bool) -> Panel.Face:
  play_face.shuffle(shuffled, play_face.base(phase, pending, paused))

def seek_enabled(phase: Playback.Phase, worker: Maybe<&2, PlaybackCoordinator.Worker>, pending: Maybe<&2, PlaybackCoordinator.PlayRequest>, total: Maybe<&2, U32>) -> Bool:
  match phase worker pending total:
    case Playback.Prepared{} Some{_} None{} Some{length}:
      U32.is_lt(1, length)
    case Playback.Playing{} Some{_} None{} Some{length}:
      U32.is_lt(1, length)
    case _ _ _ _:
      False{}

def liked(track: Maybe<&2, Music.Track>, db: Library.Library) -> Bool:
  match track db:
    case Some{item} Library.Library{_, items, _, _}:
      Library.has_track(items, Library.track_id(item))
    case _ _:
      False{}

def requested_elapsed(track: Maybe<&2, Music.Track>, pending: Maybe<&2, PlaybackCoordinator.PlayRequest>, current: U32) -> U32:
  match track pending:
    case Some{item} Some{PlaybackCoordinator.PlayRequest{next, _, offset, _, _}}:
      Bool.pick(U32, Library.same_id(Library.track_id(item), Library.track_id(next)), offset, current)
    case _ _:
      current

def sound_bar(sound: PlaybackCoordinator.Sound, db: Library.Library) -> Panel.Bar:
  match sound:
    case PlaybackCoordinator.Sound{Playback.State{generation, +phase}, worker, PlaybackCoordinator.TrackView{+track, start, frames, +total, _, _}, queue, +pending, PlaybackCoordinator.SoundPrefs{Playback.Settings{paused, volume}, _}, _}:
      +position = Controls.within(total, requested_elapsed(track, pending, Controls.elapsed(start, frames)))
      Panel.Bar{track, generation, liked(track, db), seek_enabled(phase, worker, pending, total), position, total, volume, play_face(phase, pending, paused, Queue.queue_shuffled(queue))}

def sound_notice(sound: PlaybackCoordinator.Sound) -> String:
  match sound:
    case PlaybackCoordinator.Sound{Playback.State{_, Playback.Failed{cause}}, _, _, _, _, _, _}:
      "Playback error: " ++ cause
    case PlaybackCoordinator.Sound{_, _, PlaybackCoordinator.TrackView{_, _, _, _, _, warning}, _, _, _, _}:
      warning

def active_track(sound: PlaybackCoordinator.Sound) -> Maybe<&2, Music.TrackId>:
  match sound:
    case PlaybackCoordinator.Sound{Playback.State{_, Playback.Idle{}}, _, _, _, None{}, _, _}:
      None{}
    case PlaybackCoordinator.Sound{Playback.State{_, Playback.Failed{_}}, _, _, _, _, _, _}:
      None{}
    case PlaybackCoordinator.Sound{_, _, PlaybackCoordinator.TrackView{Some{track}, _, _, _, _, _}, _, _, _, _}:
      Some{Library.track_id(track)}
    case _:
      None{}

def current_track(sound: PlaybackCoordinator.Sound) -> Maybe<&2, Music.Track>:
  match sound:
    case PlaybackCoordinator.Sound{_, _, PlaybackCoordinator.TrackView{track, _, _, _, _, _}, _, _, _, _}:
      track


