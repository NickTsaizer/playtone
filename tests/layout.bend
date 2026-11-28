import Base
import ../src/layout.bend as Layout

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, label)

def exact_width(columns: Layout.Columns, expected: Nat) -> Bool:
  match columns:
    case Layout.Columns{left, center, right}:
      Nat.is_eq(Nat.add(left, Nat.add(center, right)), expected)

def exact_height(rows: Layout.Rows, expected: Nat) -> Bool:
  match rows:
    case Layout.Rows{top, center, bottom}:
      Nat.is_eq(Nat.add(top, Nat.add(center, bottom)), expected)

def width_sweep(count: Nat, +cols: Nat) -> Bool:
  match count:
    case 0n:
      True{}
    case 1n+next:
      exact_width(Layout.panes(Layout.width_mode(cols), cols), cols) && width_sweep(next, 1n+cols)

def height_sweep(count: Nat, +height: Nat) -> Bool:
  match count:
    case 0n:
      True{}
    case 1n+next:
      exact_height(Layout.rows(height), height) && height_sweep(next, 1n+height)

def reference(frame: Layout.Frame) -> IO(Unit):
  match frame:
    case Layout.Frame{106n, 35n, Layout.Columns{19n, 59n, 28n}, Layout.Rows{1n, 29n, 5n}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Reference viewport lost its shape.")

def main() -> IO(Unit):
  do IO<Unit>:
    expect(width_sweep(513n, 0n), "Panes do not tile every supported width.")
    expect(height_sweep(257n, 0n), "Rows do not tile every supported height.")
    reference(Layout.frame(Layout.viewport(106n, 35n)))
    IO.print("Layout contract tests passed.")
