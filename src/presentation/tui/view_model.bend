import Base
import ../../application/playback_snapshot.bend as PlaybackSnapshot
import ../../artwork.bend as Artwork
import ../../catalog.bend as Catalog
import ../../history.bend as History
import ../../library.bend as Library
import ../../library_menu.bend as Menu
import ../../playback.bend as Playback
import ./dashboard.bend as Dashboard
import ../../lyrics.bend as Lyrics
import ../../player_panel.bend as Panel
import ../../recommendations.bend as Recs
import ../../ytmusic.bend as Music

type Header is Data:
  Header{back: Bool, forward: Bool, draft: Maybe<&2, String>, query: String}

type LyricsView is Data:
  LyricsOff{}
  LyricsMessage{text: String}
  LyricsView{lines: List<&2, Lyrics.LineText>, active: Nat, position: U32}

type View is Data:
  View{header: Header, heading: String, items: List<&2, Catalog.Entry>, selected: Nat, first: Nat, notice: String, bar: Panel.Bar, menu: Menu.Snapshot, playing: Maybe<&2, Music.TrackId>, dashboard: Maybe<&2, Dashboard.DashboardView>, lyrics: LyricsView}

def has_page(pages: List<&2, History.PageRef>) -> Bool:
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
    case History.GroupRadioPage{title}:
      title
    case _:
      "Results"

def with_notice(no_override: Bool, current: String, override: String) -> String:
  match no_override:
    case True{}:
      current
    case False{}:
      override

def progress_of.take(+zero: Bool, +position: U32, +total: U32) -> Nat:
  match zero:
    case True{}:
      0n
    case False{}:
      Nat.min(1000n, Nat.div(Nat.mul(U32.to_nat(position), 1000n), U32.to_nat(total)))

def progress_of(+position: U32, +total: Maybe<&2, U32>) -> Nat:
  match total:
    case Some{length}:
      progress_of.take(U32.is_eq(length, 0), position, length)
    case None{}:
      0n

def dashboard_now(+track: Maybe<&2, Music.TrackId>, +title: String, +artist: String) -> +Sigma<String, _ => String>:
  match track:
    case Some{_}:
      (title, artist)
    case None{}:
      ("", "")

def dashboard_for.make(+title: String, +heard: List<&2, Music.Track>, +now: +Sigma<String, _ => String>, +position: U32, +total: Maybe<&2, U32>) -> Maybe<&2, Dashboard.DashboardView>:
  match now:
    case (now_title, now_artist):
      Some{Dashboard.DashboardView{title, Recs.artist_cloud(heard, 24n), now_title, now_artist, progress_of(position, total)}}

def dashboard_for.heard(+bar: Panel.Bar, +title: String, +heard: List<&2, Music.Track>) -> Maybe<&2, Dashboard.DashboardView>:
  match bar:
    case Panel.Bar{+track, +title, artist, _, _, _, _, _, position, _, total, _, _, _, _, _, _}:
      dashboard_for.make(title, heard, dashboard_now(track, title, artist), position, total)

def dashboard_for.stream(+stream: Maybe<&2, PlaybackSnapshot.StreamInfo>, +bar: Panel.Bar, +title: String) -> Maybe<&2, Dashboard.DashboardView>:
  match stream:
    case Some{PlaybackSnapshot.StreamInfo{stream_title, heard}}:
      dashboard_for.heard(bar, stream_title, heard)
    case None{}:
      dashboard_for.heard(bar, title, [])

def dashboard_for(+location: History.Location, +stream: Maybe<&2, PlaybackSnapshot.StreamInfo>, +bar: Panel.Bar) -> Maybe<&2, Dashboard.DashboardView>:
  match location:
    case History.GroupRadioPage{title}:
      dashboard_for.stream(stream, bar, title)
    case _:
      None{}

def lyrics_enabled(lyrics: LyricsView) -> Bool:
  match lyrics:
    case LyricsOff{}:
      False{}
    case _:
      True{}

def synced_texts(lines: List<&2, Lyrics.Line>) -> List<&2, Lyrics.LineText>:
  match lines:
    case Nil{}:
      []
    case Lyrics.Line{_, text} <> rest:
      text <> synced_texts(rest)

def plain_texts(lines: List<&2, String>) -> List<&2, Lyrics.LineText>:
  match lines:
    case Nil{}:
      []
    case text <> rest:
      Lyrics.LineText{text} <> plain_texts(rest)

def plain_active_of(+plain: List<&2, String>, position: U32, total: Maybe<&2, U32>) -> Nat:
  match total:
    case Some{ms}:
      Lyrics.plain_active(List.length(&2, String, plain), position, ms)
    case None{}:
      0n

def lyrics_view_of(song: Lyrics.Song, +position: U32, total: Maybe<&2, U32>) -> LyricsView:
  match song:
    case Lyrics.Song{Nil{}, Nil{}}:
      LyricsMessage{"No lyrics found."}
    case Lyrics.Song{Nil{}, +plain}:
      LyricsView{plain_texts(plain), plain_active_of(plain, position, total), position}
    case Lyrics.Song{+synced, _}:
      LyricsView{synced_texts(synced), Lyrics.active_at(synced, position), position}

def lyrics_for_request(same: Bool, song: Maybe<&2, Lyrics.Song>, pending: Bool, position: U32, total: Maybe<&2, U32>) -> LyricsView:
  match same song pending:
    case True{} Some{item} _:
      lyrics_view_of(item, position, total)
    case True{} None{} False{}:
      LyricsMessage{"No lyrics found."}
    case _ _ _:
      LyricsMessage{"Loading lyrics…"}

def lyrics_for_track(state: Lyrics.State, bar: Panel.Bar) -> LyricsView:
  match state bar:
    case Lyrics.State{False{}, _, _, _} _:
      LyricsOff{}
    case _ Panel.Bar{None{}, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _}:
      LyricsMessage{"No current track."}
    case Lyrics.State{True{}, Some{id}, song, reply} Panel.Bar{Some{tid}, _, _, _, _, _, _, _, position, _, total, _, _, _, _, _, _}:
      lyrics_for_request(Library.same_id(id, tid), song, Maybe.is_some(&2, Chan(Maybe<&2, Lyrics.Song>), reply), position, total)
    case _ _:
      LyricsMessage{"Loading lyrics…"}

def make_view(header: Header, heading: String, items: List<&2, Catalog.Entry>, selected: Nat, first: Nat, notice: String, bar: Panel.Bar, menu: Menu.Snapshot, playing: Maybe<&2, Music.TrackId>, dashboard: Maybe<&2, Dashboard.DashboardView>) -> View:
  View{header, heading, items, selected, first, notice, bar, menu, playing, dashboard, LyricsOff{}}

def snapshot_content(content: History.Content, header: Header, heading: String, plain: Bool, override: String, bar: Panel.Bar, menu: Menu.Snapshot, playing: Maybe<&2, Music.TrackId>, dashboard: Maybe<&2, Dashboard.DashboardView>) -> View:
  match content:
    case History.Welcome{}:
      make_view(header, heading, [], 0n, 0n, override, bar, menu, playing, dashboard)
    case History.Awaiting{_}:
      make_view(header, heading, [], 0n, 0n, with_notice(plain, "Loading...", override), bar, menu, playing, dashboard)
    case History.Rejected{cause}:
      make_view(header, heading, [], 0n, 0n, with_notice(plain, cause, override), bar, menu, playing, dashboard)
    case History.Found{Nil{}, _, _, note, History.Exhausted{}}:
      make_view(header, heading, [], 0n, 0n, with_notice(plain, "No results. " ++ note, override), bar, menu, playing, dashboard)
    case History.Found{items, selected, first, note, paging}:
      make_view(header, heading, items, selected, first, with_notice(plain, History.page_notice(paging, note), override), bar, menu, playing, dashboard)
    case History.LocalRows{_, _}:
      make_view(header, heading, [], 0n, 0n, "Playlist could not be displayed.", bar, menu, playing, dashboard)

def snapshot_page(+page: History.Page, back: Bool, forward: Bool, draft: Maybe<&2, String>, +notice: String, +bar: Panel.Bar, db: Library.Library, menu: Menu.Snapshot, playing: Maybe<&2, Music.TrackId>, stream: Maybe<&2, PlaybackSnapshot.StreamInfo>) -> View:
  match page:
    case History.Page{location, content}:
      snapshot_content(content, Header{back, forward, draft, search_query(page)}, page_heading(location, db), String.is_empty(notice), notice, bar, menu, playing, dashboard_for(location, stream, bar))

def with_lyrics(view: View, +lyrics: LyricsView) -> View:
  match view:
    case View{header, heading, items, selected, first, notice, bar, menu, playing, dashboard, _}:
      View{header, heading, items, selected, first, notice, bar, menu, playing, dashboard, lyrics}

def snapshot(trail: History.Trail, draft: Maybe<&2, String>, notice: String, +bar: Panel.Bar, +db: Library.Library, menu: Menu.Snapshot, playing: Maybe<&2, Music.TrackId>, stream: Maybe<&2, PlaybackSnapshot.StreamInfo>, +lyrics_state: Lyrics.State) -> View:
  match trail:
    case History.Trail{past, page, future}:
      with_lyrics(snapshot_page(History.materialize(page, db), has_page(past), has_page(future), draft, notice, bar, db, menu, playing, stream), lyrics_for_track(lyrics_state, bar))

def view_lyrics(view: View) -> LyricsView:
  match view:
    case View{_, _, _, _, _, _, _, _, _, _, lyrics}:
      lyrics

def selected_entry(view: View) -> Maybe<&2, Catalog.Entry>:
  match view:
    case View{_, _, items, selected, _, _, _, _, _, _, _}:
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

def play_face.base(phase: Playback.Phase, loading: Bool, paused: Bool) -> Panel.Face:
  match phase loading paused:
    case _ True{} _:
      Panel.ShowLoading{}
    case Playback.Loading{} _ _:
      Panel.ShowLoading{}
    case Playback.Prepared{} _ False{}:
      Panel.ShowLoading{}
    case Playback.Playing{} _ False{}:
      Panel.ShowPause{}
    case _ _ _:
      Panel.ShowPlay{}

def play_face(phase: Playback.Phase, loading: Bool, paused: Bool) -> Panel.Face:
  play_face.base(phase, loading, paused)

def liked_id(track: Maybe<&2, Music.TrackId>, db: Library.Library) -> Bool:
  match track db:
    case Some{id} Library.Library{_, items, _, _}:
      Library.has_track(items, id)
    case _ _:
      False{}

def bar_radio(+stream: Maybe<&2, PlaybackSnapshot.StreamInfo>) -> Bool:
  Maybe.is_some(&2, PlaybackSnapshot.StreamInfo, stream)

def sound_bar(snapshot: PlaybackSnapshot.PanelSnapshot, db: Library.Library, +lyrics_on: Bool) -> Panel.Bar:
  match snapshot:
    case PlaybackSnapshot.PanelSnapshot{track, generation, can_seek, position, buffered, total, volume, phase, loading, paused, shuffle_mode, rep, stream}:
      match track:
        case Some{Music.Track{+tid, title, artist, artwork, album, _}}:
          Panel.Bar{Some{tid}, title, artist, artwork, album, generation, liked_id(Some{tid}, db), can_seek, position, buffered, total, volume, play_face(phase, loading, paused), rep, shuffle_mode, bar_radio(stream), lyrics_on}
        case None{}:
          Panel.Bar{None{}, "", "", None{}, None{}, generation, False{}, can_seek, position, buffered, total, volume, play_face(phase, loading, paused), rep, shuffle_mode, bar_radio(stream), lyrics_on}


