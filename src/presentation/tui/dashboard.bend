import Base
import ../../frame.bend as Frame
import ../../player_panel.bend as Panel
import ../../recommendations.bend as Recs
import ../../terminal.bend as Terminal

type DashboardView is Data:
  DashboardView{title: String, cloud: List<&2, Recs.CloudWord>, now_title: String, now_artist: String, progress: Nat}

def depth_for(+fuel: Nat, +number: Nat, +tiny: Bool) -> Nat:
  match fuel:
    case 0n:
      0n
    case 1n+left:
      match tiny:
        case True{}:
          0n
        case False{}:
          1n+depth_for(left, Nat.div(1n+number, 2n), Nat.is_le(Nat.div(1n+number, 2n), 1n))

def depth_of(+number: Nat) -> Nat:
  depth_for(64n, number, Nat.is_le(number, 1n))

def blank_grid(+width: Nat, +height: Nat) -> Array<String>:
  Array.new(String, depth_of(Nat.mul(width, height)), " ")

def put_cell(+inside: Bool, grid: Array<String>, +index: U32, +value: String) -> Array<String>:
  match inside:
    case True{}:
      Array.set(String, grid, index, value)
    case False{}:
      grid

def cell_index(+width: Nat, +row: Nat, +col: Nat) -> U32:
  U32.from_nat(Nat.add(Nat.mul(row, width), col))

def put_at(grid: Array<String>, +width: Nat, +height: Nat, +row: Nat, +col: Nat, +value: String) -> Array<String>:
  put_cell(Nat.is_lt(col, width) && Nat.is_lt(row, height), grid, cell_index(width, row, col), value)

def place_text.go(+fuel: Nat, grid: Array<String>, +width: Nat, +height: Nat, +row: Nat, +col: Nat, +text: String, +style: String) -> Array<String>:
  match fuel:
    case 0n:
      grid
    case 1n+left:
      match text:
        case SNil{}:
          grid
        case SCon{char, rest}:
          place_text.go(left, put_at(grid, width, height, row, col, style ++ SCon{char, ""} ++ Terminal.csi("0m")), width, height, row, 1n+col, rest, style)

def place_text(grid: Array<String>, +width: Nat, +height: Nat, +row: Nat, +col: Nat, +text: String, +style: String) -> Array<String>:
  place_text.go(1n+String.length(text), grid, width, height, row, col, text, style)

def abs_cos(+step: Nat) -> Nat:
  match step:
    case 0n:
      1000n
    case 1n:
      966n
    case 2n:
      866n
    case 3n:
      707n
    case 4n:
      500n
    case _:
      259n

def abs_sin(+step: Nat) -> Nat:
  match step:
    case 0n:
      0n
    case 1n:
      259n
    case 2n:
      500n
    case 3n:
      707n
    case 4n:
      866n
    case _:
      966n

def q_neg_x(+quadrant: Nat) -> Bool:
  match quadrant:
    case 1n:
      True{}
    case 2n:
      True{}
    case _:
      False{}

def q_neg_y(+quadrant: Nat) -> Bool:
  match quadrant:
    case 2n:
      True{}
    case 3n:
      True{}
    case _:
      False{}

def axis_point.take(+neg: Bool, +delta: Nat, +center: Nat) -> Nat:
  match neg:
    case True{}:
      Nat.sub(center, delta)
    case False{}:
      Nat.add(center, delta)

def axis_point(+center: Nat, +radius: Nat, +off: Nat, +neg: Bool) -> Nat:
  +delta = Nat.min(Nat.div(Nat.mul(off, radius), 1000n), center)
  axis_point.take(neg, delta, center)

def ring_point(+width: Nat, +height: Nat, +k: Nat, +scale: Nat) -> +Sigma<Nat, _ => Nat>:
  +quadrant = Nat.div(k, 6n)
  +step = Nat.mod(k, 6n)
  +cx = Nat.div(width, 2n)
  +cy = Nat.div(height, 2n)
  +rx = Nat.div(Nat.mul(Nat.div(Nat.mul(width, 2n), 5n), scale), 100n)
  +ry = Nat.div(Nat.mul(Nat.div(Nat.mul(height, 2n), 5n), scale), 100n)
  +px = axis_point(cx, rx, abs_cos(step), q_neg_x(quadrant))
  +py = axis_point(cy, ry, abs_sin(step), q_neg_y(quadrant))
  (Nat.min(px, Nat.sub(width, 1n)), Nat.min(py, Nat.sub(height, 1n)))

def ring_slot.k(+any: Bool, +index: Nat, +count: Nat) -> Nat:
  match any:
    case True{}:
      Nat.min(23n, Nat.div(Nat.mul(index, 24n), count))
    case False{}:
      0n

def ring_slot.go(+zero_width: Bool, +width: Nat, +height: Nat, +k: Nat) -> +Sigma<Nat, _ => Nat>:
  match zero_width:
    case True{}:
      (0n, 0n)
    case False{}:
      ring_point(width, height, k, 100n)

def ring_slot(+width: Nat, +height: Nat, +index: Nat, +count: Nat) -> +Sigma<Nat, _ => Nat>:
  ring_slot.go(Nat.is_eq(width, 0n), width, height, ring_slot.k(Nat.is_lt(0n, count), index, count))

def ring_style(+inner: Bool, +lit: Bool) -> String:
  match inner:
    case True{}:
      match lit:
        case True{}:
          Terminal.csi("36m")
        case False{}:
          Terminal.csi("90m")
    case False{}:
      Terminal.csi("90m")

def styled_dot(+style: String) -> String:
  style ++ "·" ++ Terminal.csi("0m")

def place_ring_point(grid: Array<String>, +width: Nat, +height: Nat, +point: +Sigma<Nat, _ => Nat>, +value: String) -> Array<String>:
  match point:
    case (x, y):
      put_at(grid, width, height, y, x, value)

def orbit_mix(+inner: Bool, +k: Nat) -> U32:
  +salt = Bool.pick(U32, inner, 2246822519, 3266489917)
  +seed = U32.add(U32.mul(U32.from_nat(1n+k), 2654435761), salt)
  +a = U32.xor(seed, U32.shln(seed, 13n))
  +b = U32.xor(a, U32.shrn(a, 17n))
  U32.xor(b, U32.shln(b, 5n))

def orbit_roll(+mix: U32) -> Nat:
  U32.to_nat(U32.mod(mix, 1000))

def ring_drawn(+inner: Bool, +roll: Nat) -> Bool:
  match inner:
    case True{}:
      Nat.is_lt(roll, 430n)
    case False{}:
      Nat.is_lt(roll, 320n)

def orbit_scale(+scale: Nat, +mix: U32) -> Nat:
  Nat.sub(Nat.add(scale, U32.to_nat(U32.mod(U32.shrn(mix, 7n), 11))), 5n)

def ring_point_maybe(+drawn: Bool, grid: Array<String>, +width: Nat, +height: Nat, +k: Nat, +scale: Nat, +style: String) -> Array<String>:
  match drawn:
    case True{}:
      place_ring_point(grid, width, height, ring_point(width, height, k, scale), styled_dot(style))
    case False{}:
      grid

def place_ring_from(+fuel: Nat, grid: Array<String>, +width: Nat, +height: Nat, +progress: Nat, +scale: Nat, +inner: Bool, +k: Nat) -> Array<String>:
  match fuel:
    case 0n:
      grid
    case 1n+left:
      +lit = Nat.is_le(Nat.mul(k, 1000n), Nat.mul(progress, 24n))
      +mix = orbit_mix(inner, k)
      next = ring_point_maybe(ring_drawn(inner, orbit_roll(mix)), grid, width, height, k, orbit_scale(scale, mix), ring_style(inner, lit))
      place_ring_from(left, next, width, height, progress, scale, inner, 1n+k)

def place_ring(grid: Array<String>, +width: Nat, +height: Nat, +progress: Nat, +inner: Bool) -> Array<String>:
  +scale = Bool.pick(Nat, inner, 55n, 100n)
  place_ring_from(24n, grid, width, height, progress, scale, inner, 0n)

def cloud_style(+weight: Nat) -> String:
  match weight:
    case 1n:
      Terminal.csi("90m")
    case 2n:
      Terminal.csi("36m")
    case _:
      Terminal.csi("1;36m")

def clamp_start(+fits: Bool, +width: Nat, +text_width: Nat, +point: Nat) -> Nat:
  match fits:
    case True{}:
      Nat.min(point, Nat.sub(width, text_width))
    case False{}:
      point

def cell_replaceable(+cell: String) -> Bool:
  String.eq(cell, " ") || String.contains(cell, "·")

def keep_cell.go(grid: Array<String>, +index: U32, +value: String, +replaceable: Bool) -> Array<String>:
  match replaceable:
    case True{}:
      Array.set(String, grid, index, value)
    case False{}:
      grid

def put_cell_keep(+inside: Bool, pair: Sigma<Array<String>, _ => String>, +index: U32, +value: String) -> Array<String>:
  match inside:
    case True{}:
      match pair:
        case (grid, cell):
          keep_cell.go(grid, index, value, cell_replaceable(cell))
    case False{}:
      match pair:
        case (grid, _):
          grid

def put_at_keep(pair: Sigma<Array<String>, _ => String>, +width: Nat, +height: Nat, +row: Nat, +col: Nat, +value: String) -> Array<String>:
  put_cell_keep(Nat.is_lt(col, width) && Nat.is_lt(row, height), pair, cell_index(width, row, col), value)

def place_text_keep.go(+fuel: Nat, grid: Array<String>, +width: Nat, +height: Nat, +row: Nat, +col: Nat, +text: String, +style: String) -> Array<String>:
  match fuel:
    case 0n:
      grid
    case 1n+left:
      match text:
        case SNil{}:
          grid
        case SCon{char, rest}:
          place_text_keep.go(left, put_at_keep(Array.get(String, grid, cell_index(width, row, col)), width, height, row, col, style ++ SCon{char, ""} ++ Terminal.csi("0m")), width, height, row, 1n+col, rest, style)

def place_text_keep(grid: Array<String>, +width: Nat, +height: Nat, +row: Nat, +col: Nat, +text: String, +style: String) -> Array<String>:
  place_text_keep.go(1n+String.length(text), grid, width, height, row, col, text, style)

def place_cloud_at(grid: Array<String>, +width: Nat, +height: Nat, +x: Nat, +y: Nat, +text: String, +style: String) -> Array<String>:
  +text_width = Frame.width(text)
  place_text_keep(grid, width, height, y, clamp_start(Nat.is_le(text_width, width), width, text_width, x), text, style)

def place_cloud_word(grid: Array<String>, +width: Nat, +height: Nat, +point: +Sigma<Nat, _ => Nat>, +text: String, +style: String) -> Array<String>:
  match point:
    case (x, y):
      place_cloud_at(grid, width, height, x, y, text, style)

def place_cloud_from(+fuel: Nat, grid: Array<String>, +width: Nat, +height: Nat, +words: List<&2, Recs.CloudWord>, +index: Nat, +count: Nat) -> Array<String>:
  match fuel:
    case 0n:
      grid
    case 1n+left:
      match words:
        case Nil{}:
          grid
        case Recs.CloudWord{text, weight} <> rest:
          place_cloud_from(left, place_cloud_word(grid, width, height, ring_slot(width, height, index, count), text, cloud_style(weight)), width, height, rest, 1n+index, count)

def place_cloud(grid: Array<String>, +width: Nat, +height: Nat, +words: List<&2, Recs.CloudWord>) -> Array<String>:
  +count = List.length(&2, Recs.CloudWord, words)
  place_cloud_from(1n+count, grid, width, height, List.reverse(&2, Recs.CloudWord, words), 0n, count)

def centered_start.take(+inside: Bool, +width: Nat, +text_width: Nat) -> Nat:
  match inside:
    case True{}:
      Nat.div(Nat.sub(width, text_width), 2n)
    case False{}:
      0n

def centered_start(+width: Nat, +text_width: Nat) -> Nat:
  centered_start.take(Nat.is_le(text_width, width), width, text_width)

def place_now_at(grid: Array<String>, +width: Nat, +height: Nat, +view: DashboardView, +now: Nat, +center_row: Nat) -> Array<String>:
  match view:
    case DashboardView{_, _, +now_title, +now_artist, _}:
      +title_line = "● " ++ now_title
      +artist_line = now_artist
      titled = place_text(grid, width, height, center_row, centered_start(width, Frame.width(title_line)), title_line, Terminal.csi("1m"))
      place_text(titled, width, height, 1n+center_row, centered_start(width, Frame.width(artist_line)), artist_line, Terminal.csi("90m"))

def row_from(+fuel: Nat, got: Sigma<Array<String>, _ => String>, +width: Nat, +row: Nat, +col: Nat, +acc: String) -> Sigma<Array<String>, _ => String>:
  match fuel:
    case 0n:
      match got:
        case (grid, _):
          (grid, acc)
    case 1n+left:
      match got:
        case (grid, value):
          row_from(left, Array.get(String, grid, cell_index(width, row, 1n+col)), width, row, 1n+col, acc ++ value)

def row_string(grid: Array<String>, +width: Nat, +row: Nat) -> Sigma<Array<String>, _ => String>:
  row_from(width, Array.get(String, grid, cell_index(width, row, 0n)), width, row, 0n, "")

def rows_from_row.got(got: Sigma<Array<String>, _ => String>, +acc: List<&2, String>) -> Sigma<Array<String>, _ => List<&2, String>>:
  match got:
    case (grid, text):
      (grid, text <> acc)

def rows_from_row(grid: Array<String>, +acc: List<&2, String>, +width: Nat, +row: Nat) -> Sigma<Array<String>, _ => List<&2, String>>:
  rows_from_row.got(row_string(grid, width, row), acc)

def rows_from(+fuel: Nat, got: Sigma<Array<String>, _ => List<&2, String>>, +width: Nat, +row: Nat, +last: Nat, +done: Bool) -> List<&2, String>:
  match fuel:
    case 0n:
      match got:
        case (_, acc):
          acc
    case 1n+left:
      match got:
        case (grid, acc):
          match done:
            case True{}:
              acc
            case False{}:
              rows_from(left, rows_from_row(grid, acc, width, row), width, 1n+row, last, Nat.is_le(last, 1n+row))

def canvas_rows(grid: Array<String>, +width: Nat, +height: Nat) -> List<&2, String>:
  List.reverse(&2, String, rows_from(1n+height, (grid, []), width, 1n, height, Nat.is_le(height, 1n)))

def header_line(+title: String, +width: Nat) -> String:
  +shown = Frame.fit(width, " ◉ RADIO — " ++ title)
  Terminal.csi("1;36m") ++ shown ++ Terminal.csi("0m")

def wide_render(+view: DashboardView, +width: Nat, +height: Nat, +now: Nat) -> List<&2, String>:
  match view:
    case DashboardView{+title, +cloud, _, _, +progress}:
      gridded = place_now_at(place_cloud(place_ring(place_ring(blank_grid(width, height), width, height, progress, False{}), width, height, progress, True{}), width, height, cloud), width, height, view, now, Nat.div(height, 2n))
      header_line(title, width) <> canvas_rows(gridded, width, height)

def place_narrow_from(+fuel: Nat, grid: Array<String>, +width: Nat, +height: Nat, +words: List<&2, Recs.CloudWord>, +row: Nat) -> Array<String>:
  match fuel:
    case 0n:
      grid
    case 1n+left:
      match words:
        case Nil{}:
          grid
        case Recs.CloudWord{text, weight} <> rest:
          place_narrow_from(left, place_text(grid, width, height, row, centered_start(width, Frame.width(text)), text, cloud_style(weight)), width, height, rest, 1n+row)

def narrow_render(+view: DashboardView, +width: Nat, +height: Nat, +now: Nat) -> List<&2, String>:
  match view:
    case DashboardView{+title, +cloud, _, _, _}:
      gridded_once = place_now_at(blank_grid(width, height), width, height, view, now, 2n)
      gridded = place_narrow_from(1n+List.length(&2, Recs.CloudWord, cloud), gridded_once, width, height, cloud, 5n)
      header_line(title, width) <> canvas_rows(gridded, width, height)

def render.go(+wide: Bool, +view: DashboardView, +width: Nat, +height: Nat, +now: Nat) -> List<&2, String>:
  match wide:
    case True{}:
      wide_render(view, width, height, now)
    case False{}:
      narrow_render(view, width, height, now)

def render(+view: DashboardView, +width: Nat, +height: Nat, +now: Nat) -> List<&2, String>:
  match width:
    case 0n:
      List.replicate(String, height, "")
    case _:
      match height:
        case 0n:
          []
        case _:
          render.go(Nat.is_le(96n, width) && Nat.is_le(14n, height), view, width, height, now)
