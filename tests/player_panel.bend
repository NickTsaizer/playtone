import Base
import ../src/artwork.bend as Artwork
import ../src/controls.bend as Controls
import ../src/queue.bend as Queue
import ../src/library.bend as Library
import ../src/playback.bend as Playback
import ../src/tui.bend as Tui
import ../src/application/playback_coordinator.bend as TuiPlayback
import ../src/presentation/tui/view_model.bend as TuiView
import ../src/frame.bend as Frame
import ../src/layout.bend as Layout
import ../src/mouse.bend as Mouse
import ../src/player_panel.bend as Panel
import ../src/terminal.bend as Terminal
import ../src/ytmusic.bend as Music

def expect(ok: Bool, message: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def has_cover(box: Artwork.Box) -> Bool:
  match box:
    case Artwork.Box{_, source, _}:
      Maybe.is_some(&2, Artwork.Source, source)

def fixture() -> Panel.Bar:
  Panel.Bar{Some{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "На закате", "Author", None{}, Some{"Album"}, Some{205}}}, 7n, False{}, True{}, 12000, Some{205000}, 75, Panel.ShowPause{}}

def without_sgr(parts: List<&2, String>) -> String:
  match parts:
    case Nil{}:
      ""
    case style <> rest:
      String.join(List.drop(&2, String, String.split(style, 'm'), 1n), "m") ++ without_sgr(rest)

def strip_parts(parts: List<&2, String>) -> String:
  match parts:
    case prefix <> rest:
      prefix ++ without_sgr(rest)
    case _:
      ""

def plain(row: String) -> String:
  strip_parts(String.split(row, Char.from_u32(27)))

def five_rows(rows: List<&2, String>, +width: Nat) -> Bool:
  match rows:
    case edge <> main <> spacer <> time <> bottom <> Nil{}:
      String.eq(plain(edge), String.repeat("▔", width)) && Nat.is_eq(Frame.width(plain(main)), width) &&
        Nat.is_eq(Frame.width(plain(spacer)), width) && Nat.is_eq(Frame.width(plain(time)), width) && String.eq(plain(bottom), Frame.fit(width, ""))
    case _:
      False{}

def width_sweep(count: Nat, +width: Nat) -> Bool:
  match count:
    case 0n:
      True{}
    case 1n+left:
      +bar = fixture()
      +geo = Panel.geometry(Layout.frame(Layout.viewport(width, 35n)), bar)
      five_rows(Panel.render(geo, bar, Mouse.init(), [], 0n, False{}, Terminal.bg_index(0)), width) && width_sweep(left, 1n+width)

def border(rows: List<&2, String>) -> String:
  Maybe.default(&2, String, List.get(&2, String, rows, 0n), "")

def verify_cover_border() -> IO(Unit):
  do IO<Unit>:
    +bar : Panel.Bar = fixture()
    +layout : Layout.Frame = Layout.frame(Layout.viewport(106n, 35n))
    +geo : Panel.Geometry = Panel.geometry(layout, bar)
    +bg : String = Terminal.csi("48;2;17;34;51m")
    +expected : String = bg ++ Frame.separator(10n) ++ Frame.separator(96n)
    expect(String.eq(border(Panel.render(geo, bar, Mouse.init(), [], 0n, False{}, bg)), expected), "Cover placeholder left the separator row unfilled or tinted the rest of the border.")
    expect(String.eq(border(Panel.render(geo, bar, Mouse.init(), [], 0n, True{}, bg)), Frame.separator(106n)), "Loaded cover changed the full-width separator.")

    +idle : Panel.Bar = Panel.Bar{None{}, 0n, False{}, False{}, 0, None{}, 75, Panel.ShowPlay{}}
    +rows : List<&2, String> = Panel.render(Panel.geometry(layout, idle), idle, Mouse.init(), [], 0n, False{}, bg)
    expect(String.eq(border(rows), expected), "Idle footer lost the placeholder border.")
    +middle : String = Maybe.default(&2, String, List.get(&2, String, rows, 2n), "")
    expect(String.starts_with(middle, Artwork.placeholder(True{}, 10n, bg)), "Idle footer lost the centered placeholder.")
    +main : String = Maybe.default(&2, String, List.get(&2, String, rows, 1n), "")
    +time : String = Maybe.default(&2, String, List.get(&2, String, rows, 3n), "")
    expect(String.contains(plain(main), "No track playing"), "Idle player did not show its empty-state label.")
    expect(Bool.not(String.contains(plain(main), "⏮") || String.contains(plain(main), "▶") || String.contains(plain(main), "⏭")), "Idle player still rendered transport controls.")
    expect(Bool.not(String.contains(main, "⇄ ↻")), "Idle player still rendered shuffle and repeat controls.")
    expect(String.contains(plain(time), " --:-- ") && String.ends_with(plain(time), " --:-- "), "Idle player did not show --:-- at both ends of the timeline.")
    expect(Bool.not(has_cover(Panel.cover_box(Panel.geometry(Layout.frame(Layout.viewport(106n, 35n)), idle), idle))), "Footer without a track tried to load a cover.")

def response_state(reply: Mouse.Response) -> Mouse.State:
  match reply:
    case Mouse.Response{state, _}:
      state

def commits_end(reply: Mouse.Response) -> Bool:
  match reply:
    case Mouse.Response{Mouse.State{_, None{}, _}, Mouse.Slide{Mouse.Seek{7n}, 83n, 84n, True{}}}:
      True{}
    case _:
      False{}

def preview_start(reply: Mouse.Response) -> Bool:
  match reply:
    case Mouse.Response{_, Mouse.Slide{Mouse.Seek{7n}, 0n, 84n, False{}}}:
      True{}
    case _:
      False{}

def no_action(reply: Mouse.Response) -> Bool:
  match reply:
    case Mouse.Response{_, Mouse.NoneTaken{}}:
      True{}
    case _:
      False{}

def click_like(reply: Mouse.Response) -> Bool:
  match reply:
    case Mouse.Response{_, Mouse.Click{Mouse.Like{7n}}}:
      True{}
    case _:
      False{}

def no_hit(regions: List<&2, Mouse.Region>, col: Nat) -> Bool:
  Bool.not(Maybe.is_some(&2, Mouse.Region, Mouse.hit(regions, Mouse.Point{col, 32n})))

def is_cover(slot: Artwork.Slot, width: Nat) -> Bool:
  match slot:
    case Artwork.Slot{31n, 1n, cols, 5n, True{}}:
      Nat.is_eq(cols, width)
    case _:
      False{}

def assert_not_double(rank: +Sigma<Bool, _ => Mouse.State>, label: String) -> IO(Unit):
  (double, _) = rank
  expect(Bool.not(double), label)

def verify_second_click(rank: +Sigma<Bool, _ => Mouse.State>) -> IO(Unit):
  (double, state) = rank
  do IO<Unit>:
    expect(double, "Second click did not activate within the double-click window.")
    assert_not_double(Mouse.rank_click(state, Mouse.ResultRow{0n}, 352n), "Third click activated the row again.")

def verify_click_window(rank: +Sigma<Bool, _ => Mouse.State>) -> IO(Unit):
  (double, +state) = rank
  do IO<Unit>:
    expect(Bool.not(double), "First click activated instead of selecting.")
    assert_not_double(Mouse.rank_click(state, Mouse.LibraryRow{0n}, 2n), "Click in another pane activated the item.")
    assert_not_double(Mouse.rank_click(state, Mouse.ResultRow{1n}, 2n), "Click on a different row activated the item.")
    assert_not_double(Mouse.rank_click(state, Mouse.ResultRow{0n}, 352n), "Expired click activated the item.")
    verify_second_click(Mouse.rank_click(state, Mouse.ResultRow{0n}, 351n))

def shuffle_hit(regions: List<&2, Mouse.Region>, span: Mouse.Span) -> Bool:
  match span:
    case Mouse.Span{column, row, _}:
      Mouse.is_target(Mouse.hit(regions, Mouse.Point{column, row}), Mouse.Shuffle{})

def verify_mouse() -> IO(Unit):
  do IO<Unit>:
    +bar : Panel.Bar = fixture()
    +size : Layout.Viewport = Layout.viewport(106n, 35n)
    +geo : Panel.Geometry = Panel.geometry(Layout.frame(size), bar)
    expect(is_cover(Panel.cover_slot(geo), 10n), "Active cover did not occupy five rows on the left of the footer.")
    expect(is_cover(Panel.cover_slot(Panel.geometry(Layout.frame(Layout.viewport(55n, 35n)), bar)), 0n), "Compact footer reserved cover cells.")
    +background : String = Terminal.bg_index(0)
    +regions : List<&2, Mouse.Region> = Panel.regions_for(True{}, True{}, geo, bar)
    expect(String.contains(Panel.controls(geo, bar, None{}, 0n), Terminal.csi("90m") ++ "⇄ ↻ " ++ Terminal.csi("0m") ++ "𜸯 " ++ Terminal.csi("32m")), "Volume icon did not use the default foreground after the grey options.")
    expect(Mouse.is_target(Mouse.hit(regions, Mouse.Point{52n, 32n}), Mouse.Toggle{}) && Mouse.is_target(Mouse.hit(regions, Mouse.Point{53n, 32n}), Mouse.Toggle{}) && Mouse.is_target(Mouse.hit(regions, Mouse.Point{54n, 32n}), Mouse.Toggle{}), "Play/pause did not cover all three rendered cells.")
    expect(Mouse.is_target(Mouse.hit(regions, Mouse.Point{49n, 32n}), Mouse.Previous{}) && Mouse.is_target(Mouse.hit(regions, Mouse.Point{57n, 32n}), Mouse.Next{}), "Previous and next did not move with the extra spacing.")
    expect(no_hit(regions, 50n) && no_hit(regions, 51n) && no_hit(regions, 55n) && no_hit(regions, 56n), "Transport gaps were clickable.")
    +hover : Maybe<&2, Mouse.Region> = Mouse.hit(regions, Mouse.Point{52n, 32n})
    expect(String.contains(plain(Panel.controls(geo, bar, hover, 0n)), "⏮   ⏸   ⏭"), "Transport buttons did not render two outer spaces beside play/pause.")
    expect(String.contains(Panel.controls(geo, bar, hover, 0n), Terminal.csi("90;7m") ++ " ⏸ " ++ Terminal.csi("0m")), "Hover over button padding did not turn all three cells grey.")
    +idle : Frame.Painted = Frame.Painted{size, Panel.render(geo, bar, Mouse.init(), regions, 0n, False{}, background)}
    +seek_hover : Mouse.State = response_state(Mouse.route(Mouse.Hover{Mouse.Point{22n, 34n}}, Mouse.init(), regions))
    +volume_hover : Mouse.State = response_state(Mouse.route(Mouse.Hover{Mouse.Point{100n, 32n}}, seek_hover, regions))
    expect(String.is_empty(Frame.paint(Some{idle}, Frame.Painted{size, Panel.render(geo, bar, seek_hover, regions, 0n, False{}, background)})), "Hover changed the seek slider line.")
    expect(String.is_empty(Frame.paint(Some{idle}, Frame.Painted{size, Panel.render(geo, bar, volume_hover, regions, 0n, False{}, background)})), "Hover changed the volume slider line.")
    expect(Mouse.same_shape(Mouse.pointer(seek_hover, regions), Mouse.Hand{}) && Mouse.same_shape(Mouse.pointer(volume_hover, regions), Mouse.Hand{}), "Slider hover did not request the pointer shape.")
    expect(shuffle_hit(regions, Panel.shuffle_span(geo)), "Shuffle control was not clickable.")
    expect(Bool.not(Maybe.is_some(&2, Mouse.Region, Mouse.hit(regions, Mouse.Point{94n, 32n}))), "Repeat placeholder was clickable.")
    +pressed : Mouse.Response = Mouse.route(Mouse.PointerDown{Mouse.Point{17n, 34n}}, Mouse.init(), regions)
    expect(preview_start(pressed), "Seek press did not start a preview at the first slider cell.")
    +capture : Mouse.State = response_state(pressed)
    dragging : Mouse.State = response_state(Mouse.route(Mouse.Drag{Mouse.Point{106n, 35n}}, capture, regions))
    expect(Mouse.same_shape(Mouse.pointer(dragging, regions), Mouse.Hand{}), "Captured slider drag did not keep the pointer shape outside the row.")
    expect(commits_end(Mouse.route(Mouse.Release{Mouse.Point{106n, 35n}}, capture, regions)), "Release outside the slider did not commit the clamped endpoint.")
    expect(no_action(Mouse.route(Mouse.Release{Mouse.Point{100n, 34n}}, Mouse.reconcile(capture, []), [])), "Removed slider kept its capture.")
    +like : Mouse.State = response_state(Mouse.route(Mouse.PointerDown{Mouse.Point{12n, 32n}}, Mouse.init(), regions))
    expect(click_like(Mouse.route(Mouse.Release{Mouse.Point{12n, 32n}}, like, regions)), "Favorites star did not click on release.")
    expect(no_action(Mouse.route(Mouse.Release{Mouse.Point{13n, 32n}}, like, regions)), "Release outside the star toggled Favorites.")
    expect(no_action(Mouse.route(Mouse.Release{Mouse.Point{12n, 32n}}, Mouse.init(), regions)), "Release without press toggled Favorites.")

def verify_stopped_cover() -> IO(Unit):
  do IO<Unit>:
    +track : Music.Track = Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "На закате", "Author", None{}, None{}, None{}}
    +stopped : TuiPlayback.Sound = TuiPlayback.Sound{Playback.State{8n, Playback.Idle{}}, None{}, TuiPlayback.TrackView{Some{track}, 0, 12000, None{}, None{}, ""}, Queue.Queue{[Queue.QueueEntry{track, 0, False{}}], 0n}, None{}, TuiPlayback.SoundPrefs{Playback.Settings{False{}, 75}, 75}, None{}}
    expect(Bool.not(Maybe.is_some(&2, Music.TrackId, TuiView.active_track(stopped))), "Stopped track still showed as playing in results.")
    +bar : Panel.Bar = TuiView.sound_bar(stopped, Library.empty())
    expect(has_cover(Panel.cover_box(Panel.geometry(Layout.frame(Layout.viewport(106n, 35n)), bar), bar)), "Stopped track kept its title but lost its cover.")

def shows_pending(bar: Panel.Bar) -> Bool:
  match bar:
    case Panel.Bar{_, _, _, False{}, 42000, _, _, Panel.ShowLoading{}}:
      True{}
    case _:
      False{}

def verify_pending(bar: Panel.Bar) -> IO(Unit):
  match bar:
    case Panel.Bar{Some{+track}, _, _, _, _, total, _, _}:
      +queue : Queue.Queue = Queue.Queue{[Queue.QueueEntry{track, 0, False{}}], 0n}
      pending : Maybe<&2, TuiPlayback.PlayRequest> = Some{TuiPlayback.PlayRequest{track, queue, 42000, False{}, None{}}}
      current : TuiPlayback.TrackView = TuiPlayback.TrackView{Some{track}, 12000, 0, total, None{}, ""}
      +sound : TuiPlayback.Sound = TuiPlayback.Sound{Playback.State{8n, Playback.Idle{}}, None{}, current, queue, pending, TuiPlayback.SoundPrefs{Playback.Settings{False{}, 75}, 75}, None{}}
      do IO<Unit>:
        expect(shows_pending(TuiView.sound_bar(sound, Library.empty())) && String.is_empty(TuiView.sound_notice(sound)), "Pending seek reverted to the old playhead or showed a routine notice.")
        expect(Maybe.is_some(&2, Music.TrackId, TuiView.active_track(sound)), "Pending seek lost its active track marker.")
    case _:
      IO.die(Unit, 1, "Pending seek fixture has no track.")

def main() -> IO(Unit):
  do IO<Unit>:
    expect(width_sweep(485n, 28n), "Five player rows did not tile a supported viewport.")
    expect(Panel.face_shuffled(Panel.ShowPauseShuffle{}), "Shuffle-enabled playback face was not recognized.")
    expect(Bool.not(Panel.face_shuffled(Panel.ShowPause{})), "Normal playback face was marked as shuffled.")
    expect(String.eq(Panel.play_icon(Panel.ShowPauseShuffle{}, 0n), "⏸"), "Shuffle-enabled playback face changed the play icon.")
    +green : String = Terminal.csi("32m")
    +black : String = Terminal.csi("30m")
    +reset : String = Terminal.csi("39m")
    expect(String.eq(Panel.slider(10n, 45, Some{100}), green ++ "━━━━╸" ++ reset ++ black ++ "─────" ++ reset), "Heavy cap did not stay green.")
    expect(String.eq(Panel.slider(10n, 50, Some{100}), green ++ "━━━━━" ++ reset ++ black ++ "╶────" ++ reset), "Light cap did not stay black.")
    expect(String.eq(Panel.slider(4n, 0, Some{100}), black ++ "────" ++ reset), "Empty slider was not a black light line.")
    expect(String.is_empty(Panel.slider(0n, 50, Some{100})), "Zero-width slider emitted output.")
    expect(String.contains(Panel.metadata(40n, Some{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "Title", "Author", None{}, Some{"Album"}, None{}}}), Terminal.csi("90;3m") ++ " Album"), "Album did not use grey italics.")
    expect(String.eq(plain(Panel.metadata_fields(14n, "Title", " ∙ Author", " Album")), "Title ∙ Author"), "Album did not hide before author.")
    expect(String.eq(plain(Panel.metadata_fields(5n, "Title", " ∙ Author", " Album")), "Title"), "Author did not hide before title clipping.")
    expect(String.eq(plain(Panel.metadata_fields(4n, "На закате", " ∙ Author", " Album")), "На з"), "Title did not clip by cells.")
    +invert : String = Terminal.csi("32;7m")
    expect(String.eq(Panel.playback_button(3n, Panel.ShowPlay{}, False{}, 0n), invert ++ " ▶ " ++ Terminal.csi("0m")), "Play button did not invert all three cells.")
    +cycle : String = Panel.play_icon(Panel.ShowLoading{}, 0n) ++ Panel.play_icon(Panel.ShowLoading{}, 125n) ++ Panel.play_icon(Panel.ShowLoading{}, 250n) ++ Panel.play_icon(Panel.ShowLoading{}, 375n) ++ Panel.play_icon(Panel.ShowLoading{}, 500n)
    expect(String.eq(cycle, "◜◝◞◟◜"), "Loading animation did not loop in the expected order.")
    verify_pending(fixture())
    verify_mouse()
    verify_cover_border()
    verify_stopped_cover()
    verify_click_window(Mouse.rank_click(Mouse.init(), Mouse.ResultRow{0n}, 1n))
    IO.print("Player panel and mouse tests passed.")
