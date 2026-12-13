import Base
import ../src/artwork.bend as Artwork
import ../src/library_menu.bend as Menu
import ../src/color.bend as Color
import ../src/frame.bend as Frame
import ../src/layout.bend as Layout
import ../src/lyrics.bend as Lyrics
import ../src/terminal.bend as Terminal
import ../src/selection.bend as Selection
import ../src/tui_view.bend as View
import ../src/presentation/tui/view_model.bend as ViewModel

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, label)

def main() -> IO(Unit):
  do IO<Unit>:
    expect(String.eq(Frame.fit(4n, "AB界Z"), "AB界"), "Clipping lost a complete wide character.")
    expect(String.eq(Frame.fit(5n, "a\nb"), "a b  "), "A row contains an input control.")
    expect(String.eq(Frame.fit(4n, "лето!"), "лето"), "Cyrillic text was lost or clipped by bytes.")
    expect(String.eq(Frame.fit(9n, "café φ ש한"), "café φ ש "), "Mixed-width text clipped the wrong character.")
    expect(String.eq(Frame.fit(1n, "éx"), "é"), "A combining mark was dropped at the last cell.")
    expect(String.eq(Frame.fit(1n, "́x"), "x"), "An orphan mark escaped the start of a field.")
    expect(String.eq(Frame.fit(4n, "a👩‍💻z!"), "a👩‍💻z"), "A joined emoji did not stay together.")
    expect(String.eq(Frame.fit(2n, "a👩‍💻z"), "a "), "Clipping split a joined emoji.")
    expect(String.eq(Frame.fit(3n, "🇺🇦!x"), "🇺🇦!"), "A flag pair did not fit in two cells.")
    expect(String.eq(Frame.fit(2n, "❤️!"), "❤️"), "Emoji presentation did not reserve two cells.")
    expect(String.eq(Frame.fit(5n, "a" ++ SCon{Char.from_u32(8238), "b"}), "a b  "), "Bidirectional formatting control entered the row.")
    +previous : Frame.Painted = Frame.Painted{Layout.viewport(2n, 2n), ["AB", "CD"]}
    expect(String.eq(Frame.paint(Some{previous}, previous), ""), "Frame cache repainted unchanged content.")
    expect(String.eq(Frame.paint(Some{previous}, Frame.Painted{Layout.viewport(1n, 1n), ["A"]}), Terminal.csi("2J") ++ Frame.position(1n) ++ "A"), "Resize reused stale frame contents.")
    expect(Nat.is_eq(Selection.clamp(3n, 99n), 2n), "Selection escaped the last row.")
    expect(Nat.is_eq(Selection.offset(3n, 1n, 4n), 1n), "Moving up did not recover the first visible item.")
    +header : ViewModel.Header = ViewModel.Header{True{}, False{}, None{}, ""}
    +black : String = Terminal.bg_index(0)
    +half : String = View.dim_background(Some{Color.RGB{2, 4, 6}}, Some{Color.RGB{32, 64, 96}})
    expect(String.eq(Artwork.placeholder(True{}, 5n, half), Terminal.bg_rgb(Color.RGB{17, 34, 51}) ++ Terminal.csi("90m") ++ "  ◎  " ++ Terminal.csi("0m")), "Cover placeholder did not use the shared blend and a visible centered icon.")
    +bar : String = View.top_row(106n, header, "Ready 界", half)
    expect(String.starts_with(bar, black ++ " ≡ playtone" ++ String.repeat(" ", 19n) ++ "≪ " ++ Terminal.csi("90m") ++ "≫" ++ Terminal.csi("39m") ++ "  " ++ half), "History arrows lost the two-cell margin or disabled Forward styling.")
    expect(String.contains(bar, Terminal.bg_rgb(Color.RGB{17, 34, 51}) ++ "  " ++ Terminal.csi("90m") ++ "⌕ search..." ++ String.repeat(" ", 22n) ++ Terminal.csi("39m") ++ black), "Centered placeholder lost its blended background, grey text, padding, or return to black.")
    expect(String.ends_with(bar, String.repeat(" ", 27n) ++ "Ready 界 " ++ Terminal.csi("0m")), "Top bar message was not right aligned or styling leaked past the row.")
    expect(String.eq(View.row_style(False{}, False{}), black ++ Terminal.csi("37m")), "Unselected rows did not use ANSI black.")
    +compact : String = View.top_row(28n, ViewModel.Header{False{}, True{}, Some{"привет интерфейс"}, ""}, "Hidden", View.dim_background(None{}, None{}))
    expect(String.starts_with(compact, black ++ " ≡ playtone" ++ Terminal.csi("90m") ++ "≪" ++ Terminal.csi("39m") ++ " ≫  " ++ black), "Compact history arrows lost their margin beside the search field.")
    expect(String.ends_with(compact, black ++ "  " ++ Terminal.csi("90m") ++ "⌕ " ++ Terminal.csi("37m") ++ "рфейс_  " ++ Terminal.csi("39m") ++ black ++ Terminal.csi("0m")), "Compact search lost its right alignment, padding, or visible cursor.")
    expect(Bool.not(String.contains(compact, "Hidden")) && String.eq(View.message_overflow(View.top_columns(28n), "Hidden"), "Hidden"), "Compact notice did not move out of the header.")
    +menu : Menu.Snapshot = Menu.Snapshot{["Favorites", "Mix", "Road", "History"], [], 0n, False{}, 3n, 1n, 1n, "", None{}}
    expect(String.eq(View.menu_row(0n, 1n, 19n, menu), Frame.fit(19n, "|≅ Mix") ++ Terminal.csi("0m")), "Compact library menu did not preserve its scroll offset or flush marker.")
    expect(String.eq(View.menu_row(1n, 1n, 19n, menu), Frame.fit(19n, " ⟳ History") ++ Terminal.csi("0m")), "History was not pinned to the last row.")

    +spaced : Menu.Snapshot = Menu.Snapshot{["Favorites", "Mix", "Road", "History"], [], 0n, False{}, 3n, 0n, 0n, "", None{}}
    expect(String.eq(View.menu_row(0n, 5n, 19n, spaced), Frame.fit(19n, "") ++ Terminal.csi("0m")), "Favorites did not have a top margin.")
    expect(String.eq(View.menu_row(1n, 5n, 19n, spaced), Terminal.csi("93m") ++ Frame.fit(19n, "|✶ Favorites") ++ Terminal.csi("0m")), "Favorites marker retained padding or shifted from its button.")
    expect(String.eq(View.menu_row(2n, 5n, 19n, spaced), Frame.fit(19n, "") ++ Terminal.csi("0m")), "Favorites did not have a bottom margin.")
    expect(String.eq(View.menu_row(3n, 5n, 19n, spaced), Frame.fit(19n, " ≅ Mix") ++ Terminal.csi("0m")), "Custom playlists did not follow the Favorites spacing.")
    expect(String.eq(View.menu_row(4n, 5n, 19n, spaced), Frame.fit(19n, " ≅ Road") ++ Terminal.csi("0m")), "Custom playlist rows were not aligned after the margin.")
    expect(String.eq(View.menu_row(5n, 5n, 19n, spaced), Frame.fit(19n, " ⟳ History") ++ Terminal.csi("0m")), "History shifted from the bottom after adding Favorites margins.")

    +short : Menu.Snapshot = Menu.Snapshot{["Favorites", "Mix", "Road", "History"], [], 0n, False{}, 2n, 0n, 0n, "", None{}}
    expect(String.eq(View.menu_row(0n, 3n, 19n, short), Terminal.csi("93m") ++ Frame.fit(19n, "|✶ Favorites") ++ Terminal.csi("0m")), "Short Library layout wasted a row above Favorites.")
    +active : Menu.Snapshot = Menu.Snapshot{["Favorites", "Mix", "Road", "History"], [], 0n, True{}, 1n, 1n, 0n, "", None{}}
    expect(String.eq(View.menu_row(1n, 3n, 19n, active), Terminal.csi("36m") ++ Frame.fit(19n, "|≅ Mix") ++ Terminal.csi("0m")), "The selected library item was not cyan.")
    expect(String.eq(View.menu_row(1n, 3n, 19n, short), Frame.fit(19n, " ≅ Mix") ++ Terminal.csi("0m")), "Short Library layout hid the first playlist.")
    expect(String.eq(View.menu_row(2n, 3n, 19n, short), Frame.fit(19n, " ≅ Road") ++ Terminal.csi("0m")), "Short Library layout hid the second playlist.")
    expect(String.eq(View.menu_row(3n, 3n, 19n, short), Frame.fit(19n, " ⟳ History") ++ Terminal.csi("0m")), "Short Library layout moved History.")
    +words : List<&2, Lyrics.TimedWord> = [Lyrics.TimedWord{100, 250, "a "}, Lyrics.TimedWord{300, 450, "界"}, Lyrics.TimedWord{450, 900, "!"}]
    +lines : List<&2, Lyrics.LineText> = [Lyrics.WordText{words}, Lyrics.LineText{"Next line"}]
    +now : View.Details = View.Details{None{}, 14n, True{}, black, True{}, ViewModel.LyricsView{lines, 0n, 300}}
    +reset : String = Terminal.csi("0m")
    +green : String = Terminal.csi("92m")
    expect(String.eq(View.detail_row(5n, 0n, now), " a " ++ reset ++ green ++ "界" ++ reset), "Lyrics did not replace the cover at the top or clip the active word in terminal cells.")
    expect(String.eq(View.detail_row(4n, 0n, now), " a " ++ reset ++ green ++ " " ++ reset), "Highlighting split a wide character at the pane boundary.")
    expect(String.eq(View.detail_row(10n, 1n, now), Terminal.csi("90m") ++ " Next line" ++ reset), "An inactive line was not rendered in grey.")
    expect(String.eq(View.detail_row(6n, 0n, View.Details{None{}, 14n, False{}, black, False{}, ViewModel.LyricsView{lines, 0n, 250}}), " a 界!" ++ reset), "A word stayed highlighted in the gap after its end.")
    IO.print("Frame and selection tests passed.")
