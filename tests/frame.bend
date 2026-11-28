import Base
import ../src/artwork.bend as Artwork
import ../src/library_menu.bend as Menu
import ../src/color.bend as Color
import ../src/frame.bend as Frame
import ../src/layout.bend as Layout
import ../src/terminal.bend as Terminal
import ../src/selection.bend as Selection
import ../src/tui_view.bend as View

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
    +header : View.Header = View.Header{True{}, False{}, None{}, ""}
    +black : String = Terminal.bg_index(0)
    +half : String = View.dim_background(Some{Color.RGB{2, 4, 6}}, Some{Color.RGB{32, 64, 96}})
    expect(String.eq(Artwork.placeholder(True{}, 5n, half), Terminal.bg_rgb(Color.RGB{17, 34, 51}) ++ Terminal.csi("90m") ++ "  ◎  " ++ Terminal.csi("0m")), "Cover placeholder did not use the shared blend and a visible centered icon.")
    +bar : String = View.top_row(106n, header, "Ready 界", half)
    expect(String.starts_with(bar, black ++ " playtone" ++ String.repeat(" ", 21n) ++ "≪ " ++ Terminal.csi("90m") ++ "≫" ++ Terminal.csi("39m") ++ "  " ++ half), "History arrows lost the two-cell margin or disabled Forward styling.")
    expect(String.contains(bar, Terminal.bg_rgb(Color.RGB{17, 34, 51}) ++ "  " ++ Terminal.csi("90m") ++ "⌕ search..." ++ String.repeat(" ", 22n) ++ Terminal.csi("39m") ++ black), "Centered placeholder lost its blended background, grey text, padding, or return to black.")
    expect(String.ends_with(bar, String.repeat(" ", 27n) ++ "Ready 界 " ++ Terminal.csi("0m")), "Top bar message was not right aligned or styling leaked past the row.")
    expect(String.eq(View.row_style(False{}, False{}), black ++ Terminal.csi("37m")), "Unselected rows did not use ANSI black.")
    +compact : String = View.top_row(28n, View.Header{False{}, True{}, Some{"привет интерфейс"}, ""}, "Hidden", View.dim_background(None{}, None{}))
    expect(String.starts_with(compact, black ++ " playtone " ++ Terminal.csi("90m") ++ "≪" ++ Terminal.csi("39m") ++ " ≫  " ++ black), "Compact history arrows lost their margin beside the search field.")
    expect(String.ends_with(compact, black ++ "  " ++ Terminal.csi("90m") ++ "⌕ " ++ Terminal.csi("37m") ++ "ерфейс_  " ++ Terminal.csi("39m") ++ black ++ Terminal.csi("0m")), "Compact search lost its right alignment, padding, or visible cursor.")
    expect(Bool.not(String.contains(compact, "Hidden")) && String.eq(View.message_overflow(View.top_columns(28n), "Hidden"), "Hidden"), "Compact notice did not move out of the header.")
    +menu : Menu.Snapshot = Menu.Snapshot{["Favorites", "Mix", "Road", "History"], False{}, 3n, 1n, ""}
    expect(String.eq(View.menu_row(0n, 1n, 19n, menu), Frame.fit(19n, "   [P] Mix") ++ Terminal.csi("0m")), "Menu scroll did not change the first visible playlist.")
    expect(String.eq(View.menu_row(1n, 1n, 19n, menu), Frame.fit(19n, " | ⟳ History") ++ Terminal.csi("0m")), "History was not pinned or lost the position marker.")
    IO.print("Frame and selection tests passed.")
