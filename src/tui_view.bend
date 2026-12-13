import Base
import ./app_menu.bend as App
import ./presentation/tui/view_model.bend as ViewModel
import ./presentation/tui/dashboard.bend as Dashboard
import ./artwork.bend as Artwork
import ./catalog.bend as Catalog
import ./color.bend as Color
import ./duration.bend as Duration
import ./frame.bend as Frame
import ./history.bend as History
import ./layout.bend as Layout
import ./lyrics.bend as Lyrics
import ./library.bend as Library
import ./library_menu.bend as Menu
import ./mouse.bend as Mouse
import ./player_panel.bend as Panel
import ./result_rows.bend as Rows
import ./terminal.bend as Terminal
import ./ytmusic.bend as Music

def fit_color(+width: Nat, style: String, text: String) -> String:
  match width:
    case 0n:
      ""
    case _:
      style ++ Frame.fit(width, text) ++ Terminal.csi("0m")

type TopColumns is Data:
  TopColumns{left: Nat, field: Nat, right: Nat}

def place_search(mode: Layout.WidthMode, +remaining: Nat, field: Nat) -> TopColumns:
  match mode:
    case Layout.Compact{}:
      TopColumns{remaining, field, 0n}
    case _:
      +left = Nat.div(remaining, 2n)
      TopColumns{left, field, Nat.sub(remaining, left)}

def history_margin() -> Nat:
  2n

def history_width() -> Nat:
  Nat.add(3n, history_margin())

def top_columns(+width: Nat) -> TopColumns:
  +navigation = Nat.add(App.left_margin(), Nat.add(App.title_width(), history_width()))
  +field = Nat.min(Nat.sub(width, navigation), Nat.min(36n, Nat.max(15n, Nat.div(width, 3n))))
  place_search(Layout.width_mode(width), Nat.sub(width, field), field)

def header_regions_at(columns: TopColumns, header: ViewModel.Header) -> List<&2, Mouse.Region>:
  match columns header:
    case TopColumns{+left, +field, _} ViewModel.Header{back, forward, _, _}:
      +margin = App.left_margin()
      +title = Nat.sub(left, Nat.add(history_width(), margin))
      +back_column = Nat.add(margin, Nat.add(title, 1n))
      +forward_column = Nat.add(back_column, 2n)
      +search_column = Nat.add(left, 1n)
      +back_regions = Bool.pick(List<&2, Mouse.Region>, back,
        [Mouse.Region{Mouse.Back{}, Mouse.Span{back_column, 1n, 1n}, Mouse.Button{}}], [])
      +forward_regions = Bool.pick(List<&2, Mouse.Region>, forward,
        [Mouse.Region{Mouse.Forward{}, Mouse.Span{forward_column, 1n, 1n}, Mouse.Button{}}], [])
      +search_regions = Bool.pick(List<&2, Mouse.Region>, Nat.is_lt(0n, field),
        [Mouse.Region{Mouse.Search{}, Mouse.Span{search_column, 1n, field}, Mouse.Button{}}], [])
      List.append(&2, Mouse.Region, back_regions, List.append(&2, Mouse.Region, forward_regions, search_regions))

def header_regions(+width: Nat, header: ViewModel.Header) -> List<&2, Mouse.Region>:
  header_regions_at(top_columns(width), header)

def arrow(enabled: Bool, glyph: String) -> String:
  match enabled:
    case True{}:
      glyph
    case False{}:
      Terminal.csi("90m") ++ glyph ++ Terminal.csi("39m")

def search_value(draft: Maybe<&2, String>, query: String, width: Nat) -> String:
  match draft query:
    case Some{text} _:
      Terminal.csi("37m") ++ Frame.fit_end(width, text ++ "_")
    case None{} "":
      Frame.fit(width, "search...")
    case None{} text:
      Terminal.csi("37m") ++ Frame.fit(width, text)

def dim_background(black: Maybe<&2, Color.Rgb>, background: Maybe<&2, Color.Rgb>) -> String:
  Maybe.default(&2, String, Terminal.blended_background(Terminal.Truecolor{}, [black], Color.Default{background}, Color.Indexed{0}, 50), Terminal.bg_index(0))

def search_field(width: Nat, draft: Maybe<&2, String>, query: String, background: String) -> String:
  background ++ "  " ++ Terminal.csi("90m") ++ "⌕ " ++
    search_value(draft, query, Nat.sub(width, 6n)) ++ "  " ++ Terminal.csi("39m")

def message_row(+width: Nat, +message: String) -> String:
  +room = Nat.sub(width, 1n)
  +cells = Nat.min(room, Frame.width(message))
  String.repeat(" ", Nat.sub(room, cells)) ++ Frame.fit(cells, message) ++ String.repeat(" ", Nat.min(width, 1n))

def top_segments(columns: TopColumns, header: ViewModel.Header, message: String, search_bg: String) -> String:
  match columns header:
    case TopColumns{left, field, right} ViewModel.Header{back, forward, draft, query}:
      +black = Terminal.bg_index(0)
      +margin = App.left_margin()
      black ++ String.repeat(" ", margin) ++ Frame.fit(Nat.sub(left, Nat.add(history_width(), margin)), App.title()) ++ arrow(back, "≪") ++ " " ++ arrow(forward, "≫") ++
        String.repeat(" ", history_margin()) ++ search_field(field, draft, query, search_bg) ++
        black ++ message_row(right, message) ++ Terminal.csi("0m")

def top_row(width: Nat, header: ViewModel.Header, message: String, search_bg: String) -> String:
  top_segments(top_columns(width), header, message, search_bg)

def message_overflow(columns: TopColumns, +message: String) -> String:
  match columns:
    case TopColumns{_, _, right}:
      Bool.pick(String, Nat.is_lt(Nat.sub(right, 1n), Frame.width(message)), message, "")

def current_message(menu: Menu.Snapshot, notice: String) -> String:
  match menu:
    case Menu.Snapshot{_, _, _, _, _, _, _, "", _}:
      notice
    case Menu.Snapshot{_, _, _, _, _, _, _, prompt, _}:
      prompt

def duration_text(duration: Maybe<&2, U32>) -> String:
  match duration:
    case Some{seconds}:
      Duration.format(seconds)
    case None{}:
      ""

def album_cells(width: Nat, album: Maybe<&2, String>, dim: Bool) -> String:
  match width album dim:
    case 0n _ _:
      ""
    case _ Some{name} True{}:
      Terminal.csi("90m") ++ Frame.fit(width, name) ++ Terminal.csi("37m")
    case _ Some{name} False{}:
      Frame.fit(width, name)
    case _ None{} _:
      Frame.fit(width, "")

def favorite_mark(favorite: Bool, selected: Bool, playing: Bool) -> String:
  match favorite:
    case True{}:
      Terminal.csi("93m") ++ "✶" ++ Terminal.csi(Bool.pick(String, selected, "30;1m", Bool.pick(String, playing, "32m", "37m")))
    case False{}:
      ""

def title_cells(+width: Nat, favorite: Bool, +selected: Bool, +playing: Bool, +title: String) -> String:
  match favorite:
    case True{}:
      +name_width = Nat.min(Frame.width(title), Nat.sub(width, 2n))
      +padding = Nat.sub(width, Nat.add(name_width, 2n))
      Frame.fit(name_width, title) ++ " " ++ favorite_mark(True{}, selected, playing) ++ String.repeat(" ", padding)
    case False{}:
      Frame.fit(width, title)

def track_cells(+width: Nat, +playing: Bool, +favorite: Bool, +selected: Bool, title: String, artist: String, album: Maybe<&2, String>, duration: Maybe<&2, U32>, dim_album: Bool) -> String:
  +room = Nat.sub(width, 16n)
  +title_width = Nat.div(Nat.mul(room, 5n), 12n)
  +credit_width = Nat.sub(room, title_width)
  +artist_width = Nat.min(Nat.div(room, 3n), Nat.sub(credit_width, 4n))

  +stamp = duration_text(duration)
  +extra = Nat.sub(String.length(stamp), 9n)
  +album_width = Nat.sub(Nat.sub(credit_width, artist_width), extra)
  +clock = String.repeat(" ", Nat.sub(9n, String.length(stamp))) ++ stamp
  " " ++ Bool.pick(String, playing, "▶", "◎") ++ " " ++ title_cells(title_width, favorite, selected, playing, title) ++
    " " ++ Frame.fit(artist_width, artist) ++ " " ++
    album_cells(album_width, album, dim_album) ++ " " ++ clock ++ " "

def entry_is_playing(item: Catalog.Entry, playing: Maybe<&2, Music.TrackId>) -> Bool:
  match item playing:
    case Catalog.Song{Music.Track{id, _, _, _, _, _}} Some{active}:
      Library.same_id(id, active)
    case _ _:
      False{}

def playlist_icon() -> String:
  "≅ "

def playlist_cells(+width: Nat, +id: String, +title: String, description: String, +selected: Bool) -> String:
  +heading = String.starts_with(id, "H:")
  +album = String.starts_with(id, "A:")
  +more = String.starts_with(id, "P:") || String.starts_with(id, "B:")
  Bool.pick(String, heading,
    Bool.pick(String, selected, Frame.fit(width, "  " ++ title),
      Terminal.csi("1;36m") ++ Frame.fit(width, "  " ++ title) ++ Terminal.csi("0m")),
    Bool.pick(String, album, Frame.fit(width, " " ++ playlist_icon() ++ title),
      Bool.pick(String, more, Bool.pick(String, selected, Frame.fit(width, "  → " ++ title),
        Terminal.csi("36m") ++ Frame.fit(width, "  → " ++ title) ++ Terminal.csi("0m")),
        Frame.fit(width, " " ++ playlist_icon() ++ title))))

def playlist_metadata_id(+id: String) -> String:
  Bool.pick(String, ViewModel.internal_playlist_id(id), "", " ID: " ++ id)

def playlist_metadata_description(+id: String, description: String) -> String:
  Bool.pick(String, ViewModel.internal_playlist_id(id), "", " " ++ description)

def track_favorite(id: Music.TrackId, favorites: List<&2, Music.Track>) -> Bool:
  Library.has_track(favorites, id)

def artist_profile(description: String) -> Bool:
  String.starts_with(description, "@profile@\n")

def artist_profile_line(description: String, index: Nat) -> String:
  Maybe.default(&2, String, List.get(&2, String, String.lines(String.drop(description, 10n)), index), "")

def entry_cells(+width: Nat, item: Catalog.Entry, +playing: Bool, +selected: Bool, favorites: List<&2, Music.Track>) -> String:
  match item:
    case Catalog.Song{Music.Track{+id, title, artist, _, album, duration}}:
      track_cells(width, playing, track_favorite(id, favorites), selected, title, artist, album, duration, Bool.not(selected || playing))
    case Catalog.Artist{_, +title, description, _}:
      Bool.pick(String, artist_profile(description) && Bool.not(selected),
        Terminal.csi("1;36m") ++ Frame.fit(width, " ♟  " ++ title) ++ Terminal.csi("0m"),
        Frame.fit(width, " ♟ " ++ title))
    case Catalog.Playlist{Catalog.PlaylistId{+id}, +title, description, _}:
      playlist_cells(width, id, title, description, selected)

def row_style(selected: Bool, playing: Bool) -> String:
  match selected playing:
    case True{} _:
      Terminal.bg_index(6) ++ Terminal.csi("30m") ++ Terminal.csi("1m")
    case False{} True{}:
      Terminal.bg_index(0) ++ Terminal.csi("32m")
    case False{} False{}:
      Terminal.bg_index(0) ++ Terminal.csi("37m")

def center_cells(width: Nat, heading: String, row: Maybe<&2, Rows.Lane>, selected: Nat, playing: Maybe<&2, Music.TrackId>, favorites: List<&2, Music.Track>) -> String:
  match row:
    case Some{Rows.Label{index, +entry}}:
      +active = entry_is_playing(entry, playing)
      +chosen = Nat.is_eq(index, selected)
      row_style(chosen, active) ++ entry_cells(width, entry, active, chosen, favorites) ++ Terminal.csi("0m")
    case Some{Rows.Padding{index}}:
      fit_color(width, row_style(Nat.is_eq(index, selected), False{}), "")
    case None{}:
      fit_color(width, row_style(False{}, False{}), heading)

def menu_label(+index: Nat, +artist_count: Nat, +marked: Bool, history: Bool, name: String) -> String:
  +prefix = Bool.pick(String, marked, "|", " ")
  +artist_row = Nat.is_lt(index, Nat.add(1n, artist_count))
  +icon = Bool.pick(String, history, "⟳ ", Bool.pick(String, Nat.is_eq(index, 0n), Panel.favorite_icon() ++ " ", Bool.pick(String, artist_row, "♟ ", playlist_icon())))
  prefix ++ icon ++ name

def drafted_name(same: Bool, draft: Maybe<&2, String>, name: String) -> String:
  match same draft:
    case True{} Some{value}:
      value ++ "_"
    case _ _:
      name

def menu_cells(found: Maybe<&2, Nat>, +width: Nat, history: Bool, menu: Menu.Snapshot) -> String:
  match found menu:
    case Some{+index} Menu.Snapshot{names, _, artist_count, active, selected, displayed, _, _, Some{draft}}:
      +chosen = Nat.is_eq(index, selected)
      +marked = Nat.is_eq(index, displayed)
      +name = Maybe.default(&2, String, List.get(&2, String, names, index), "")
      +style = Bool.pick(String, active && chosen, Terminal.csi("36m"), Bool.pick(String, Nat.is_eq(index, 0n), Terminal.csi("93m"), ""))
      fit_color(width, style, menu_label(index, artist_count, marked, history, drafted_name(chosen, Some{draft}, name)))
    case Some{+index} Menu.Snapshot{names, _, artist_count, active, selected, displayed, _, _, None{}}:
      +chosen = Nat.is_eq(index, selected)
      +marked = Nat.is_eq(index, displayed)
      +name = Maybe.default(&2, String, List.get(&2, String, names, index), "")
      +style = Bool.pick(String, active && chosen, Terminal.csi("36m"), Bool.pick(String, Nat.is_eq(index, 0n), Terminal.csi("93m"), ""))
      fit_color(width, style, menu_label(index, artist_count, marked, history, name))
    case _ _:
      fit_color(width, "", "")

def menu_row(+row: Nat, +last: Nat, width: Nat, +menu: Menu.Snapshot) -> String:
  menu_cells(Menu.index_on_row(row, last, menu), width, Nat.is_eq(row, last), menu)

def narrow_menu(width: Nat, menu: Menu.Snapshot) -> Bool:
  match menu:
    case Menu.Snapshot{_, _, _, active, _, _, _, _, _}:
      Layout.library_in_list(width, active)

type Details is Data:
  Details{item: Maybe<&2, Catalog.Entry>, cover_rows: Nat, image: Bool, background: String, player_image: Bool, lyrics: ViewModel.LyricsView}

def metadata(width: Nat, row: Nat, item: Maybe<&2, Catalog.Entry>) -> String:
  match row item:
    case 0n Some{Catalog.Song{Music.Track{_, title, _, _, _, _}}}:
      fit_color(width, Terminal.csi("1m"), " " ++ title)
    case 0n Some{Catalog.Artist{_, title, _, _}}:
      fit_color(width, Terminal.csi("1;36m"), " ♟  " ++ title)
    case 0n Some{Catalog.Playlist{_, title, _, _}}:
      fit_color(width, Terminal.csi("1m"), " " ++ title)
    case 1n Some{Catalog.Song{Music.Track{_, _, artist, _, _, _}}}:
      fit_color(width, "", " " ++ artist)
    case 1n Some{Catalog.Artist{_, _, +description, _}}:
      fit_color(width, "", " " ++ Bool.pick(String, artist_profile(description), artist_profile_line(description, 0n), description))
    case 2n Some{Catalog.Artist{_, _, +description, _}}:
      fit_color(width, "", " " ++ Bool.pick(String, artist_profile(description), artist_profile_line(description, 1n), ""))
    case 1n Some{Catalog.Playlist{Catalog.PlaylistId{+id}, _, description, _}}:
      fit_color(width, "", playlist_metadata_description(id, description))
    case 2n Some{Catalog.Song{Music.Track{_, _, _, _, Some{album}, _}}}:
      fit_color(width, Terminal.csi("3;90m"), " " ++ album)
    case 3n Some{Catalog.Song{Music.Track{Music.TrackId{id}, _, _, _, _, _}}}:
      fit_color(width, "", " ID: " ++ id)
    case 3n Some{Catalog.Artist{Catalog.ArtistId{id}, _, _, _}}:
      fit_color(width, "", "ID: " ++ id)
    case 3n Some{Catalog.Playlist{Catalog.PlaylistId{+id}, _, _, _}}:
      fit_color(width, "", playlist_metadata_id(id))
    case 4n Some{Catalog.Song{Music.Track{_, _, _, _, _, Some{duration}}}}:
      fit_color(width, "", " Duration: " ++ Duration.format(duration))

    case _ _:
      fit_color(width, "", "")

def karaoke_cells(words: List<&2, Lyrics.TimedWord>, width: Nat, +index: Nat, +active: Nat) -> String:
  match words width:
    case _ 0n:
      ""
    case Nil{} _:
      Frame.fit(width, "")
    case Lyrics.TimedWord{_, _, +text} <> rest +room:
      +cells = Nat.min(room, Frame.width(text))
      style = Bool.pick(String, Nat.is_eq(index, active), Terminal.csi("92m"), "")
      fit_color(cells, style, text) ++ karaoke_cells(rest, Nat.sub(room, cells), 1n+index, active)

def karaoke_row(active: Maybe<&2, Nat>, words: List<&2, Lyrics.TimedWord>, width: Nat) -> String:
  match active width:
    case _ 0n:
      ""
    case Some{index} 1n+rest:
      " " ++ karaoke_cells(words, rest, 0n, index)
    case None{} _:
      fit_color(width, "", " " ++ Lyrics.words_text(words))

def lyric_text(item: Maybe<&2, Lyrics.LineText>, active: Bool, width: Nat, +position: U32) -> String:
  match item active:
    case Some{Lyrics.WordText{+words}} True{}:
      karaoke_row(Lyrics.active_word(words, position), words, width)
    case Some{Lyrics.WordText{words}} False{}:
      fit_color(width, Terminal.csi("90m"), " " ++ Lyrics.words_text(words))
    case Some{Lyrics.LineText{text}} +focused:
      fit_color(width, Bool.pick(String, focused, Terminal.csi("1m"), Terminal.csi("90m")), " " ++ text)
    case None{} _:
      Frame.fit(width, "")

def lyrics_row(width: Nat, row: Nat, lines: List<&2, Lyrics.LineText>, +active: Nat, position: U32) -> String:
  +index = Nat.add(Nat.sub(active, 3n), row)
  lyric_text(List.get(&2, Lyrics.LineText, lines, index), Nat.is_eq(index, active), width, position)

def detail_body(in_cover: Bool, image: Bool, width: Nat, +line: Nat, +cover: Nat, item: Maybe<&2, Catalog.Entry>, background: String) -> String:
  match in_cover image:
    case True{} True{}:
      ""
    case True{} False{}:
      Artwork.placeholder(Nat.is_eq(line, Nat.div(Nat.sub(cover, 1n), 2n)), width, background)
    case _ _:
      metadata(width, Nat.sub(line, cover), item)

def detail_row(width: Nat, +row: Nat, detail: Details) -> String:
  match detail:
    case Details{_, _, _, _, _, ViewModel.LyricsView{lines, active, position}}:
      lyrics_row(width, row, lines, active, position)
    case Details{_, _, _, _, _, ViewModel.LyricsMessage{text}}:
      lyric_text(Bool.pick(Maybe<&2, Lyrics.LineText>, Nat.is_eq(row, 0n), Some{Lyrics.LineText{text}}, None{}), False{}, width, 0)
    case Details{item, +cover, image, background, _, ViewModel.LyricsOff{}}:
      detail_body(Nat.is_lt(row, cover), image, width, row, cover, item, background)

def snapshot_favorites(menu: Menu.Snapshot) -> List<&2, Music.Track>:
  match menu:
    case Menu.Snapshot{_, favorites, _, _, _, _, _, _, _}:
      favorites

def panes(show_menu: Bool, widths: Layout.Columns, +row: Nat, last: Nat, item: Maybe<&2, Rows.Lane>, selected: Nat, detail: Details, heading: String, +menu: Menu.Snapshot, playing: Maybe<&2, Music.TrackId>) -> String:
  match show_menu widths:
    case True{} Layout.Columns{_, center, _}:
      menu_row(row, last, center, menu)
    case False{} Layout.Columns{left, center, right}:
      menu_row(row, last, left, menu) ++ center_cells(center, heading, item, selected, playing, snapshot_favorites(menu)) ++ detail_row(right, row, detail)

def content_row(+widths: Layout.Columns, row: Nat, last: Nat, item: Maybe<&2, Rows.Lane>, selected: Nat, detail: Details, heading: String, +menu: Menu.Snapshot, playing: Maybe<&2, Music.TrackId>) -> String:
  match widths:
    case Layout.Columns{left, _, _}:
      panes(narrow_menu(left, menu), widths, row, last, item, selected, detail, heading, menu, playing)

def body(height: Nat, +row: Nat, +last: Nat, items: List<&2, Rows.Lane>, +columns: Layout.Columns, +selected: Nat, +detail: Details, +menu: Menu.Snapshot, +playing: Maybe<&2, Music.TrackId>) -> List<&2, String>:
  match height items:
    case 0n _:
      []
    case 1n+left Nil{}:
      content_row(columns, row, last, None{}, selected, detail, "", menu, playing) <> body(left, 1n+row, last, [], columns, selected, detail, menu, playing)
    case 1n+left item <> rest:
      content_row(columns, row, last, Some{item}, selected, detail, "", menu, playing) <> body(left, 1n+row, last, rest, columns, selected, detail, menu, playing)

def spill_heading(+columns: Layout.Columns, last: Nat, overflow: String, +menu: Menu.Snapshot, +details: Details) -> String:
  match columns details:
    case Layout.Columns{+left, +center, +right} Details{item, _, _, _, _, lyrics}:
      +occupied = Nat.is_lt(0n, right) && (ViewModel.lyrics_enabled(lyrics) || Maybe.is_some(&2, Catalog.Entry, item))
      width = Bool.pick(Nat, occupied, center, Nat.add(center, right))
      tail = Bool.pick(String, occupied, detail_row(right, 0n, details), "")
      menu_row(0n, last, left, menu) ++ fit_color(width, row_style(False{}, False{}), " " ++ overflow) ++ tail

def body_heading(spill: Bool, +last: Nat, overflow: String, columns: Layout.Columns, heading: String, +menu: Menu.Snapshot, details: Details) -> String:
  match spill:
    case True{}:
      spill_heading(columns, last, overflow, menu, details)
    case False{}:
      content_row(columns, 0n, last, None{}, 0n, details, heading, menu, None{})

def content_rows(height: Nat, +columns: Layout.Columns, +selected: Nat, +first: Nat, +items: List<&2, Catalog.Entry>, heading: String, +overflow: String, +menu: Menu.Snapshot, playing: Maybe<&2, Music.TrackId>, +details: Details) -> List<&2, String>:
  match height:
    case 0n:
      []
    case 1n+left:
      +room = left
      body_heading(Bool.not(String.is_empty(overflow)), room, overflow, columns, heading, menu, details) <>
        body(room, 1n, room, Rows.visible(items, first, room), columns, selected, details, menu, playing)

def message_for(menu: Menu.Snapshot, +notice: String, status: String) -> String:
  current_message(menu, Bool.pick(String, String.is_empty(notice), status, notice))

def heading_notice(heading: String, +message: String, +status: String) -> String:
  +audio = Bool.pick(String, String.eq(message, status) || String.is_empty(status), "", "  " ++ status)
  " " ++ heading ++ "  " ++ audio

def player_rows(details: Details, geo: Panel.Geometry, audio: Panel.Bar, mouse: Mouse.State, regions: List<&2, Mouse.Region>, now: Nat) -> List<&2, String>:
  match details:
    case Details{_, _, _, background, player_image, _}:
      Panel.render(geo, audio, mouse, regions, now, player_image, background)

def body_rows(+dashboard: Maybe<&2, Dashboard.DashboardView>, +content: Nat, +columns: Layout.Columns, +selected: Nat, +first: Nat, +items: List<&2, Catalog.Entry>, heading: String, +overflow: String, +menu: Menu.Snapshot, playing: Maybe<&2, Music.TrackId>, +details: Details, +width: Nat, +now: Nat) -> List<&2, String>:
  match dashboard:
    case Some{dash}:
      Dashboard.render(dash, width, content, now)
    case None{}:
      content_rows(content, columns, selected, first, items, heading, overflow, menu, playing, details)

def normal(layout: Layout.Frame, view: ViewModel.View, search_bg: String, geo: Panel.Geometry, mouse: Mouse.State, regions: List<&2, Mouse.Region>, +status: String, +now: Nat, +details: Details) -> List<&2, String>:
  match layout view:
    case Layout.Frame{+width, _, +columns, Layout.Rows{top, content, _}} ViewModel.View{header, heading, +items, +selected, +first, +notice, audio, +menu, playing, +dashboard, _}:
      +top_layout = top_columns(width)
      +message = message_for(menu, notice, status)
      +overflow = message_overflow(top_layout, message)
      +heading_line = heading_notice(heading, message, status)
      List.concat(&2, String, [
        List.take(&2, String, [top_segments(top_layout, header, message, search_bg)], top),
        body_rows(dashboard, content, columns, selected, first, items, heading_line, overflow, menu, playing, details, width, now),
        player_rows(details, geo, audio, mouse, regions, now)])

def small(height: Nat, +width: Nat) -> List<&2, String>:
  match height:
    case 0n:
      []
    case 1n+left:
      Frame.fit(width, "Resize (q quits)") <> List.replicate(String, left, Frame.fit(width, ""))

def render_rows(usable: Bool, width: Nat, height: Nat, layout: Layout.Frame, view: ViewModel.View, search_bg: String, geo: Panel.Geometry, mouse: Mouse.State, regions: List<&2, Mouse.Region>, status: String, now: Nat, details: Details) -> List<&2, String>:
  match usable:
    case True{}:
      normal(layout, view, search_bg, geo, mouse, regions, status, now, details)
    case False{}:
      small(height, width)

def render(+size: Layout.Viewport, view: ViewModel.View, search_bg: String, geo: Panel.Geometry, mouse: Mouse.State, regions: List<&2, Mouse.Region>, status: String, now: Nat, details: Details) -> Frame.Painted:
  match size:
    case Layout.Viewport{+width, height, bottom_gap}:
      rows = render_rows(Layout.usable(size), width, height, Layout.frame(size), view, search_bg, geo, mouse, regions, status, now, details)
      Frame.Painted{size, List.append(&2, String, rows, List.replicate(String, bottom_gap, Frame.fit(width, "")))}
