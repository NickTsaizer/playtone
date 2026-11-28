import Base

type Viewport is Data:
  Viewport{cols: Nat, height: Nat, bottom_gap: Nat}

type WidthMode is Data:
  Compact{}
  Medium{}
  Wide{}

type Columns is Data:
  Columns{library: Nat, list: Nat, details: Nat}

type Rows is Data:
  Rows{top: Nat, content: Nat, player: Nat}

type Frame is Data:
  Frame{width: Nat, height: Nat, columns: Columns, rows: Rows}

def viewport(cols: Nat, height: Nat) -> Viewport:
  Viewport{Nat.min(cols, 512n), Nat.min(height, 256n), 0n}

# Some Sixel terminals scroll if an image reaches the last screen row.
def guard_sixel(size: Viewport, sixel_only: Bool) -> Viewport:
  match size:
    case Viewport{+cols, +height, _}:
      keep_row = sixel_only && Nat.is_le(56n, cols) && Nat.is_le(9n, height)
      Viewport{cols, height, Bool.pick(Nat, keep_row, 1n, 0n)}

def size_fields(fields: List<&2, String>) -> Maybe<&2, Viewport>:
  match fields:
    case height <> width <> Nil{}:
      do Maybe<&2, Viewport>:
        rows : Nat <- Nat.read(height)
        cols : Nat <- Nat.read(width)
        return viewport(cols, rows)
    case _:
      None{}

def stty_viewport(text: String) -> Maybe<&2, Viewport>:
  size_fields(String.split(String.trim(text), ' '))

def width_class(compact: Bool, medium: Bool) -> WidthMode:
  match compact medium:
    case True{} _:
      Compact{}
    case False{} True{}:
      Medium{}
    case False{} False{}:
      Wide{}

def width_mode(+cols: Nat) -> WidthMode:
  width_class(Nat.is_lt(cols, 56n), Nat.is_lt(cols, 88n))

def wide_columns(cols: Nat, +library: Nat, +details: Nat) -> Columns:
  Columns{library, Nat.sub(cols, Nat.add(library, details)), details}

def panes(mode: WidthMode, +cols: Nat) -> Columns:
  match mode:
    case Compact{}:
      Columns{0n, cols, 0n}
    case Medium{}:
      Columns{16n, Nat.sub(cols, 16n), 0n}
    case Wide{}:
      wide_columns(cols, Nat.min(26n, Nat.div(Nat.mul(cols, 18n), 100n)), Nat.min(42n, Nat.div(Nat.mul(cols, 27n), 100n)))

def rows(height: Nat) -> Rows:
  match height:
    case 0n:
      Rows{0n, 0n, 0n}
    case 1n+rest:
      +remaining = rest
      Rows{1n, Nat.sub(remaining, 5n), Nat.min(remaining, 5n)}

def usable(size: Viewport) -> Bool:
  match size:
    case Viewport{cols, height, _}:
      Nat.is_le(28n, cols) && Nat.is_le(8n, height)

def frame(size: Viewport) -> Frame:
  match size:
    case Viewport{+cols, height, bottom_gap}:
      +used = Nat.sub(height, bottom_gap)
      Frame{cols, used, panes(width_mode(cols), cols), rows(used)}

def visible_rows(layout: Frame) -> Nat:
  match layout:
    case Frame{_, _, _, Rows{_, content, _}}:
      Nat.sub(content, 1n)

type Pane is Data:
  Outside{}
  ResultsPane{}
  LibraryPane{}

def pane_at(in_body: Bool, library: Bool, results: Bool) -> Pane:
  match in_body library results:
    case True{} True{} _:
      LibraryPane{}
    case True{} False{} True{}:
      ResultsPane{}
    case _ _ _:
      Outside{}

def library_in_list(left: Nat, focused: Bool) -> Bool:
  Nat.is_eq(left, 0n) && focused

def scroll_pane(layout: Frame, +x: Nat, +y: Nat, library_focused: Bool) -> Pane:
  match layout:
    case Frame{_, _, Columns{+left, center, _}, Rows{+top, body, _}}:
      +in_body = Nat.is_lt(top, y) && Nat.is_le(y, Nat.add(top, body)) && Nat.is_lt(0n, x)
      +in_list = Nat.is_le(x, Nat.add(left, center))
      pane_at(in_body, Nat.is_le(x, left) || (library_in_list(left, library_focused) && in_list), in_list)
