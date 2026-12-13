import Base
import ../src/frame.bend as Frame
import ../src/recommendations.bend as Recs
import ../src/presentation/tui/dashboard.bend as Dash
import ../src/terminal.bend as Terminal

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, label)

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

def joined_plain(rows: List<&2, String>) -> String:
  match rows:
    case Nil{}:
      ""
    case row <> rest:
      plain(row) ++ "\n" ++ joined_plain(rest)

def joined_raw(rows: List<&2, String>) -> String:
  match rows:
    case Nil{}:
      ""
    case row <> rest:
      row ++ "\n" ++ joined_raw(rest)

def dot_count(text: String) -> Nat:
  Nat.sub(List.length(&2, String, String.split(text, '·')), 1n)

def rows_all_width(rows: List<&2, String>, +width: Nat) -> Bool:
  match rows:
    case Nil{}:
      True{}
    case row <> rest:
      Nat.is_eq(Frame.width(plain(row)), width) && rows_all_width(rest, width)

def view() -> Dash.DashboardView:
  Dash.DashboardView{"Evening Mix", [Recs.CloudWord{"Alpha", 3n}, Recs.CloudWord{"Beta", 1n}, Recs.CloudWord{"Gamma Long Artist Name", 2n}, Recs.CloudWord{"Delta", 1n}, Recs.CloudWord{"Epsilon", 2n}], "Now Song", "Now Artist", 50n}

def verify_width(+rows: List<&2, String>, +width: Nat) -> IO(Unit):
  do IO<Unit>:
    expect(rows_all_width(rows, width), "Dashboard rows must tile the viewport width exactly.")
    +text : String = joined_plain(rows)
    expect(String.contains(text, "RADIO —"), "Dashboard lost its header.")
    expect(String.contains(text, "Evening Mix"), "Dashboard lost the stream title.")
    expect(String.contains(text, "Now Song") && String.contains(text, "Now Artist"), "Dashboard lost the now-playing line.")
    expect(String.contains(text, "Alpha") && String.contains(text, "Beta"), "Dashboard lost cloud words.")
    expect(Bool.not(String.contains(text, "BASE")), "Dashboard leaked diagnostic BASE text.")
    expect(Bool.not(String.contains(text, "seed")), "Dashboard leaked diagnostic seed text.")
    expect(Bool.not(String.contains(text, "buffer")), "Dashboard leaked diagnostic buffer text.")
    expect(Bool.not(String.contains(text, "POOL")), "Dashboard leaked diagnostic pool text.")

def verify_wide() -> IO(Unit):
  do IO<Unit>:
    +rows120 : List<&2, String> = Dash.render(view(), 120n, 24n, 0n)
    verify_width(rows120, 120n)
    expect(String.contains(joined_plain(rows120), "Gamma Long Artist Name"), "Wide dashboard clipped a cloud word that fits.")
    expect(String.contains(joined_plain(rows120), "● Now Song"), "Dashboard center lost its static dot marker.")
    expect(Bool.not(String.contains(joined_plain(rows120), "◜") || String.contains(joined_plain(rows120), "◝") || String.contains(joined_plain(rows120), "◞") || String.contains(joined_plain(rows120), "◟")), "Dashboard center still spins a loading glyph.")
    expect(Nat.is_lt(0n, dot_count(joined_raw(rows120))) && Nat.is_lt(dot_count(joined_raw(rows120)), 24n), "Dashboard orbits must stay sparse with gaps.")
    expect(String.contains(joined_raw(rows120), Terminal.csi("36m")), "Wide dashboard lost the cyan progress ring.")
    expect(String.contains(joined_raw(rows120), Terminal.csi("90m")), "Wide dashboard lost the dim cloud or outer ring.")

def verify_narrow() -> IO(Unit):
  do IO<Unit>:
    verify_width(Dash.render(view(), 80n, 20n, 0n), 80n)
    +rows40 : List<&2, String> = Dash.render(view(), 40n, 20n, 0n)
    verify_width(rows40, 40n)
    expect(String.contains(joined_plain(rows40), "Epsilon"), "Narrow dashboard lost a stacked cloud word.")

def main() -> IO(Unit):
  do IO<Unit>:
    verify_wide()
    verify_narrow()
    IO.print("Dashboard tests passed.")
