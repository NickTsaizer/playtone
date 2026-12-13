import Base
import ./artwork.bend as Artwork
import ./controls.bend as Controls
import ./frame.bend as Frame
import ./layout.bend as Layout
import ./mouse.bend as Mouse
import ./playback.bend as Playback
import ./terminal.bend as Terminal
import ./ytmusic.bend as Music

type Face is Data:
  ShowPlay{}
  ShowPause{}
  ShowLoading{}

type Bar is Data:
  Bar{track: Maybe<&2, Music.TrackId>, title: String, artist: String, artwork: Maybe<&2, String>, album: Maybe<&2, String>, generation: Nat, liked: Bool, seekable: Bool, elapsed: U32, buffered: U32, total: Maybe<&2, U32>, volume: U32, face: Face, repeat: Playback.Repeat, shuffle: Playback.ShuffleMode, radio: Bool, lyrics_on: Bool}

type Geometry is Data:
  Geometry{width: Nat, cover: Nat, like: Mouse.Span, previous: Mouse.Span, toggle: Mouse.Span, next: Mouse.Span, volume: Mouse.Span, seek: Mouse.Span, clock: Nat}

def previous_icon() -> String:
  "⏮"

def spinner(frame: Nat) -> String:
  match frame:
    case 0n:
      "◜"
    case 1n:
      "◝"
    case 2n:
      "◞"
    case _:
      "◟"

def play_icon(face: Face, now: Nat) -> String:
  match face:
    case ShowPlay{}:
      "▶"
    case ShowPause{}:
      "⏸"
    case ShowLoading{}:
      spinner(Nat.mod(Nat.div(now, 125n), 4n))

def play_width() -> Nat:
  3n

def next_icon() -> String:
  "⏭"

def transport_gap() -> Nat:
  2n

def shuffle_glyph(mode: Playback.ShuffleMode) -> String:
  match mode:
    case Playback.Smart{}:
      "⇄✦"
    case _:
      "⇄"

def lyrics_glyph() -> String:
  "𝐓"

def repeat_and_lyrics() -> String:
  "↻ " ++ lyrics_glyph() ++ " "

def options(mode: Playback.ShuffleMode) -> String:
  shuffle_glyph(mode) ++ " " ++ repeat_and_lyrics()

def options_for(mode: Playback.ShuffleMode, +radio: Bool) -> String:
  match radio:
    case True{}:
      repeat_and_lyrics()
    case False{}:
      options(mode)

def volume_icon() -> String:
  "𜸯 "

def geometry(layout: Layout.Frame, bar: Bar) -> Geometry:
  match layout bar:
    case Layout.Frame{+width, +height, _, _} Bar{+track, _, _, _, _, _, _, _, elapsed, _, total, _, _, _, mode, radio, _}:
      +cover = Bool.pick(Nat, Nat.is_le(56n, width) && Nat.is_le(9n, height), 10n, 0n)
      +controls = Nat.sub(height, 3n)
      +prev_width = Frame.width(previous_icon())
      +play_width = play_width()
      +next_width = Frame.width(next_icon())
      +gap = transport_gap()
      +group = Nat.add(Nat.mul(2n, gap), Nat.add(prev_width, Nat.add(play_width, next_width)))
      +prev = Nat.add(1n, Nat.div(Nat.sub(width, group), 2n))
      +play = Nat.add(Nat.add(prev, prev_width), gap)
      +next = Nat.add(Nat.add(play, play_width), gap)

      +volume_target = Nat.min(8n, Nat.div(width, 6n))
      +active_after_options = Nat.add(Nat.add(next, next_width), Frame.width(options_for(mode, radio) ++ volume_icon()))
      +idle_after_options = Nat.add(cover, Nat.add(1n, Frame.width(volume_icon())))
      +after_options = Bool.pick(Nat, Maybe.is_some(&2, Music.TrackId, track), active_after_options, idle_after_options)
      +volume = Nat.max(Nat.sub(width, volume_target), after_options)
      +volume_width = Nat.sub(width, volume)

      +clock = Nat.max(String.length(Controls.clock(Some{elapsed})), String.length(Controls.clock(total)))
      +seek_width = Nat.sub(Nat.sub(width, cover), Nat.add(4n, Nat.mul(clock, 2n)))
      Geometry{width, cover, Mouse.Span{2n+cover, controls, 1n}, Mouse.Span{prev, controls, prev_width}, Mouse.Span{play, controls, play_width},
        Mouse.Span{next, controls, next_width}, Mouse.Span{volume, controls, volume_width}, Mouse.Span{Nat.add(Nat.add(clock, 3n), cover), Nat.sub(height, 1n), seek_width}, clock}

def shuffle_span(geo: Geometry, +mode: Playback.ShuffleMode) -> Mouse.Span:
  match geo:
    case Geometry{_, _, _, _, _, _, Mouse.Span{volume, row, _}, _, _}:
      Mouse.Span{Nat.sub(volume, Frame.width(options(mode) ++ volume_icon())), row, Frame.width(shuffle_glyph(mode))}

def repeat_span(geo: Geometry) -> Mouse.Span:
  match geo:
    case Geometry{_, _, _, _, _, _, Mouse.Span{volume, row, _}, _, _}:
      Mouse.Span{Nat.sub(volume, Frame.width(repeat_and_lyrics() ++ volume_icon())), row, Frame.width("↻")}

def lyrics_span(geo: Geometry) -> Mouse.Span:
  match geo:
    case Geometry{_, _, _, _, _, _, Mouse.Span{volume, row, _}, _, _}:
      Mouse.Span{Nat.sub(volume, Frame.width(lyrics_glyph() ++ " " ++ volume_icon())), row, Frame.width(lyrics_glyph())}

def cover_slot(geo: Geometry) -> Artwork.Slot:
  match geo:
    case Geometry{_, cols, Mouse.Span{_, controls, _}, _, _, _, _, _, _}:
      Artwork.Slot{Nat.sub(controls, 1n), 1n, cols, 5n, True{}}

def cover_box(geo: Geometry, bar: Bar) -> Artwork.Box:
  match bar:
    case Bar{Some{Music.TrackId{id}}, _, _, Some{url}, _, _, _, _, _, _, _, _, _, _, _, _, _}:
      Artwork.Box{cover_slot(geo), Some{Artwork.Source{id, url}}, ""}
    case Bar{Some{Music.TrackId{id}}, title, artist, None{}, _, _, _, _, _, _, _, _, _, _, _, _, _}:
      Artwork.Box{cover_slot(geo), Some{Artwork.Source{id, ""}}, title ++ " " ++ artist}
    case _:
      Artwork.Box{cover_slot(geo), None{}, ""}

def shuffle_region(+radio: Bool, span: Mouse.Span) -> List<&2, Mouse.Region>:
  match radio:
    case True{}:
      []
    case False{}:
      [Mouse.Region{Mouse.Shuffle{}, span, Mouse.Button{}}]

def regions_for(usable: Bool, allowed: Bool, +geo: Geometry, bar: Bar) -> List<&2, Mouse.Region>:
  match usable allowed geo bar:
    case True{} True{} Geometry{_, _, like, previous, toggle, next, volume, seek, _} Bar{+track, _, _, _, _, +generation, _, seekable, _, _, _, _, _, _, mode, radio, _}:
      transport : List<&2, Mouse.Region> = List.append(&2, Mouse.Region, [Mouse.Region{Mouse.Like{generation}, like, Mouse.Button{}}, Mouse.Region{Mouse.Previous{}, previous, Mouse.Button{}},
        Mouse.Region{Mouse.Toggle{}, toggle, Mouse.Button{}}, Mouse.Region{Mouse.Next{}, next, Mouse.Button{}}, Mouse.Region{Mouse.Repeat{}, repeat_span(geo), Mouse.Button{}}, Mouse.Region{Mouse.Lyrics{}, lyrics_span(geo), Mouse.Button{}}], shuffle_region(radio, shuffle_span(geo, mode)))
      sliders : List<&2, Mouse.Region> = Mouse.Region{Mouse.Volume{}, volume, Mouse.Slider{}} <> Bool.pick(List<&2, Mouse.Region>, seekable, [Mouse.Region{Mouse.Seek{generation}, seek, Mouse.Slider{}}], [])
      List.append(&2, Mouse.Region, Bool.pick(List<&2, Mouse.Region>, Maybe.is_some(&2, Music.TrackId, track), transport, []), sliders)
    case _ _ _ _:
      []

def slider_segment(style: String, text: String) -> String:
  match text:
    case "":
      ""
    case run:
      Terminal.csi(style) ++ run ++ Terminal.csi("39m")

def seek_slider(+width: Nat, value: U32, buffered: U32, +limit: Maybe<&2, U32>) -> String:
  +halves = Controls.filled(U32.from_nat(Nat.mul(width, 2n)), value, limit)
  +buffered_halves = Controls.filled(U32.from_nat(Nat.mul(width, 2n)), buffered, limit)
  +partial = U32.is_ne((halves % 2 : U32), 0)
  +heavy = String.repeat("━", U32.to_nat((halves / 2 : U32))) ++ Bool.pick(String, partial, "╸", "")

  +left = Nat.sub(width, String.length(heavy))
  +cap = Bool.pick(String, U32.is_ne(halves, 0) && Bool.not(partial) && Nat.is_lt(0n, left), "╶", "")
  +buffered_cells = Nat.min(left, Nat.sub(U32.to_nat((buffered_halves / 2 : U32)), String.length(heavy)))
  +light = cap ++ String.repeat("─", Nat.sub(left, String.length(cap)))
  +bright = String.take(light, buffered_cells)
  +rest = String.drop(light, buffered_cells)
  slider_segment("32m", heavy) ++ slider_segment("90m", bright) ++ slider_segment("30m", rest)

def slider(+width: Nat, +value: U32, limit: Maybe<&2, U32>) -> String:
  seek_slider(width, value, value, limit)

def preview(action: Mouse.Action, generation: Nat, elapsed: U32, +total: Maybe<&2, U32>) -> U32:
  match action:
    case Mouse.Slide{Mouse.Seek{ticket}, cell, width, _}:
      Bool.pick(U32, Nat.is_eq(generation, ticket), Controls.seek_slider(cell, width, total), elapsed)
    case _:
      elapsed

def tint(style: String, text: String) -> String:
  style ++ text ++ Terminal.csi("0m")

def option_mark(active: Bool, glyph: String) -> String:
  match active:
    case True{}:
      Terminal.csi("32m") ++ glyph ++ Terminal.csi("39m")
    case False{}:
      tint(Terminal.csi("90m"), glyph)

def shuffle_mark(mode: Playback.ShuffleMode) -> String:
  match mode:
    case Playback.ShuffleOff{}:
      tint(Terminal.csi("90m"), "⇄")
    case Playback.Shuffle{}:
      Terminal.csi("32m") ++ "⇄" ++ Terminal.csi("39m")
    case Playback.Smart{}:
      Terminal.csi("36m") ++ "⇄✦" ++ Terminal.csi("39m")

def options_mark(+radio: Bool, +mode: Playback.ShuffleMode, +rep: Playback.Repeat, +lyrics_on: Bool) -> String:
  match radio:
    case True{}:
      option_mark(Playback.repeat_active(rep), "↻") ++ " " ++ option_mark(lyrics_on, lyrics_glyph()) ++ " "
    case False{}:
      shuffle_mark(mode) ++ " " ++ option_mark(Playback.repeat_active(rep), "↻") ++ " " ++ option_mark(lyrics_on, lyrics_glyph()) ++ " "


def button(+hover: Maybe<&2, Mouse.Region>, target: Mouse.Target, width: Nat, glyph: String) -> String:
  tint(Bool.pick(String, Mouse.is_target(hover, target), Terminal.csi("90m"), ""), Frame.fit(width, glyph))

def favorite_icon() -> String:
  "✶"

def favorite(hover: Bool, liked: Bool) -> String:
  match hover liked:
    case True{} _:
      tint(Terminal.csi("90m"), favorite_icon())
    case False{} True{}:
      tint(Terminal.csi("31m"), favorite_icon())
    case _ _:
      " "

def metadata_fields(+room: Nat, +title: String, +author: String, +album: String) -> String:
  +title_author = title ++ author
  +show_author = Nat.is_le(Frame.width(title_author), room)
  +main = Bool.pick(String, show_author, title_author, title)
  +main_width = Nat.min(room, Frame.width(main))
  +remaining = Nat.sub(room, main_width)
  +show_album = show_author && Nat.is_le(Frame.width(album), remaining)
  tint(Terminal.csi("1m"), Frame.fit(main_width, main)) ++ tint(Terminal.csi("90;3m"), Frame.fit(remaining, Bool.pick(String, show_album, album, "")))

def metadata(room: Nat, title: String, +author: String, album: Maybe<&2, String>) -> String:
  +by = Bool.pick(String, String.is_empty(author), "", " ∙ " ++ author)
  +record = Maybe.default(&2, String, album, "")
  metadata_fields(room, title, by, Bool.pick(String, String.is_empty(record), "", " " ++ record))

def playback_button(width: Nat, face: Face, hovered: Bool, now: Nat) -> String:
  # Reverse the button color with the terminal's default background.
  style = Terminal.csi(Bool.pick(String, hovered, "90;7m", "32;7m"))
  tint(style, " " ++ Frame.fit(Nat.sub(width, 2n), play_icon(face, now)) ++ " ")

def controls(geo: Geometry, bar: Bar, +hover: Maybe<&2, Mouse.Region>, now: Nat) -> String:
  match geo bar:
    case Geometry{_, cover, _, Mouse.Span{prev, _, pw}, Mouse.Span{_, _, tw}, Mouse.Span{next, _, +nw}, Mouse.Span{vol, _, vw}, _, _}
         Bar{track, title, artist, _, album, generation, liked, _, _, _, _, level, +face, rep, +mode, +radio, lyrics_on}:
      match track:
        case None{}:
          +prefix = Nat.sub(Nat.sub(vol, cover), 3n)
          Frame.fit(prefix, " No track playing") ++ volume_icon() ++ slider(vw, level, Some{Controls.volume_max()}) ++ " "
        case Some{_}:
          +gap = Nat.sub(vol, Nat.add(Nat.add(next, nw), Frame.width(options_for(mode, radio) ++ volume_icon())))
          +space = String.repeat(" ", transport_gap())
          " " ++ favorite(Mouse.is_target(hover, Mouse.Like{generation}), liked) ++ "◎ " ++ metadata(Nat.sub(prev, 6n+cover), title, artist, album) ++ " " ++
            button(hover, Mouse.Previous{}, pw, previous_icon()) ++ space ++ playback_button(tw, face, Mouse.is_target(hover, Mouse.Toggle{}), now) ++ space ++
            button(hover, Mouse.Next{}, nw, next_icon()) ++ String.repeat(" ", gap) ++ options_mark(radio, mode, rep, lyrics_on) ++ volume_icon() ++
            slider(vw, level, Some{Controls.volume_max()}) ++ " "

def timeline(geo: Geometry, bar: Bar, mouse: Mouse.State) -> String:
  match geo bar:
    case Geometry{_, _, _, _, _, _, _, Mouse.Span{_, _, width}, +clock} Bar{track, _, _, _, _, gen, _, +active, +elapsed, buffered, +total, _, _, _, _, _, _}:
      +position = Bool.pick(U32, active, preview(Mouse.preview(mouse), gen, elapsed, total), elapsed)
      +shown_position = Bool.pick(String, Maybe.is_some(&2, Music.TrackId, track), Controls.clock(Some{position}), Controls.clock(None{}))
      " " ++ Frame.fit_end(clock, shown_position) ++ " " ++
        seek_slider(width, position, buffered, total) ++ " " ++ Frame.fit(clock, Controls.clock(total)) ++ " "

def cover_prefix(+width: Nat, visible: Bool, center: Bool, background: String) -> String:
  match width visible:
    case 0n _:
      ""
    case _ True{}:
      Terminal.csi(Nat.show(width) ++ "C")
    case _ False{}:
      Artwork.placeholder(center, width, background)

def cover_border(+width: Nat, +cover: Nat, visible: Bool, background: String) -> String:
  match cover visible:
    case 0n _:
      Frame.separator(width)
    case _ True{}:
      Frame.separator(width)
    case _ False{}:
      background ++ Frame.separator(cover) ++ Frame.separator(Nat.sub(width, cover))

def render(+geo: Geometry, +bar: Bar, +mouse: Mouse.State, regions: List<&2, Mouse.Region>, now: Nat, +visible: Bool, +background: String) -> List<&2, String>:
  match geo:
    case Geometry{width, +cover, _, _, _, _, _, _, _}:
      +hover = Mouse.hovered(mouse, regions)
      +text_width = Nat.sub(width, cover)
      +blank = Frame.fit(text_width, "")
      +edge = cover_prefix(cover, visible, False{}, background)
      +center = cover_prefix(cover, visible, True{}, background)
      [cover_border(width, cover, visible, background), edge ++ controls(geo, bar, hover, now),
        center ++ blank, edge ++ timeline(geo, bar, mouse), edge ++ blank]
