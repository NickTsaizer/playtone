import Base
import ./catalog.bend as Catalog
import ./layout.bend as Layout
import ./library_menu.bend as Menu
import ./mouse.bend as Mouse
import ./result_rows.bend as Rows
import ./tui_view.bend as View
import ./presentation/tui/view_model.bend as ViewModel

def result_index(lane: Rows.Lane) -> Nat:
  match lane:
    case Rows.Label{index, _}:
      index
    case Rows.Padding{index}:
      index

def result_regions(lanes: List<&2, Rows.Lane>, +items: List<&2, Catalog.Entry>, +x: Nat, +y: Nat, +width: Nat) -> List<&2, Mouse.Region>:
  match lanes:
    case Nil{}:
      []
    case lane <> rest:
      +index = result_index(lane)
      +tail = result_regions(rest, items, x, 1n+y, width)
      Bool.pick(List<&2, Mouse.Region>, Rows.selectable_at(items, index),
        Mouse.Region{Mouse.ResultRow{index}, Mouse.Span{x, y, width}, Mouse.Button{}} <> tail, tail)

def menu_region(index: Maybe<&2, Nat>, span: Mouse.Span, tail: List<&2, Mouse.Region>) -> List<&2, Mouse.Region>:
  match index:
    case Some{row}:
      Mouse.Region{Mouse.LibraryRow{row}, span, Mouse.Button{}} <> tail
    case None{}:
      tail

def menu_regions(rows: Nat, +row: Nat, +last: Nat, +y: Nat, +width: Nat, +menu: Menu.Snapshot) -> List<&2, Mouse.Region>:
  match rows width:
    case 0n _:
      []
    case _ 0n:
      []
    case 1n+rest _:
      menu_region(Menu.index_on_row(row, last, menu), Mouse.Span{1n, y, width}, menu_regions(rest, 1n+row, last, 1n+y, width, menu))

def row_regions(compact_menu: Bool, spills: Bool, +left: Nat, +center: Nat, +top: Nat, +content: Nat, +menu: Menu.Snapshot, lanes: List<&2, Rows.Lane>, +items: List<&2, Catalog.Entry>) -> List<&2, Mouse.Region>:
  match compact_menu spills:
    case True{} True{}:
      menu_regions(Nat.sub(content, 1n), 1n, Nat.sub(content, 1n), 2n+top, center, menu)
    case True{} False{}:
      menu_regions(content, 0n, Nat.sub(content, 1n), 1n+top, center, menu)
    case False{} _:
      List.append(&2, Mouse.Region, menu_regions(content, 0n, Nat.sub(content, 1n), 1n+top, left, menu), result_regions(lanes, items, 1n+left, 2n+top, center))

def regions(layout: Layout.Frame, view: ViewModel.View, status: String) -> List<&2, Mouse.Region>:
  match layout view:
    case Layout.Frame{+width, _, Layout.Columns{+left, center, _}, Layout.Rows{top, +content, _}} ViewModel.View{header, _, +items, _, first, notice, _, +menu, _, _, _}:
      spills = Bool.not(String.is_empty(View.message_overflow(View.top_columns(width), View.message_for(menu, notice, status))))
      List.append(&2, Mouse.Region, View.header_regions(width, header),
        row_regions(View.narrow_menu(left, menu), spills, left, center, top, content, menu, Rows.visible(items, first, Nat.sub(content, 1n)), items))
