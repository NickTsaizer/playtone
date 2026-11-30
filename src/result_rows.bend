import Base
import ./catalog.bend as Catalog
import ./keys.bend as Keys
import ./selection.bend as Selection

def page_playlist(+id: String) -> Bool:
  String.starts_with(id, "H:") || String.starts_with(id, "A:") ||
    String.starts_with(id, "P:") || String.starts_with(id, "B:")

def heading(entry: Catalog.Entry) -> Bool:
  match entry:
    case Catalog.Playlist{Catalog.PlaylistId{id}, _, _, _}:
      String.starts_with(id, "H:")
    case _:
      False{}

def selectable(entry: Catalog.Entry) -> Bool:
  Bool.not(heading(entry))

def entry_at(items: List<&2, Catalog.Entry>, index: Nat) -> Maybe<&2, Catalog.Entry>:
  List.get(&2, Catalog.Entry, items, index)

def selectable_found(found: Maybe<&2, Catalog.Entry>) -> Bool:
  match found:
    case Some{entry}:
      selectable(entry)
    case None{}:
      False{}

def selectable_at(items: List<&2, Catalog.Entry>, index: Nat) -> Bool:
  selectable_found(entry_at(items, index))

def find_selectable_forward(items: List<&2, Catalog.Entry>, +index: Nat) -> Maybe<&2, Nat>:
  match items:
    case entry <> rest:
      Bool.pick(Maybe<&2, Nat>, selectable(entry), Some{index}, find_selectable_forward(rest, 1n+index))
    case Nil{}:
      None{}

def find_selectable_backward(items: List<&2, Catalog.Entry>, +index: Nat) -> Maybe<&2, Nat>:
  match items:
    case entry <> rest:
      Bool.pick(Maybe<&2, Nat>, selectable(entry), Some{index}, find_selectable_backward(rest, Nat.sub(index, 1n)))
    case Nil{}:
      None{}

def choose_default(found: Maybe<&2, Nat>, index: Nat) -> Nat:
  match found:
    case Some{value}:
      value
    case None{}:
      index

def choose_forward(found: Maybe<&2, Nat>, +items: List<&2, Catalog.Entry>, +index: Nat) -> Nat:
  match found:
    case Some{value}:
      value
    case None{}:
      choose_default(find_selectable_backward(List.reverse(&2, Catalog.Entry, List.take(&2, Catalog.Entry, items, index)), Nat.sub(index, 1n)), index)

def choose_backward(found: Maybe<&2, Nat>, +items: List<&2, Catalog.Entry>, +index: Nat) -> Nat:
  match found:
    case Some{value}:
      value
    case None{}:
      choose_default(find_selectable_forward(List.drop(&2, Catalog.Entry, items, 1n+index), 1n+index), index)

def selectable_index(forward: Bool, +items: List<&2, Catalog.Entry>, +index: Nat) -> Nat:
  match forward:
    case True{}:
      choose_forward(find_selectable_forward(List.drop(&2, Catalog.Entry, items, index), index), items, index)
    case False{}:
      choose_backward(find_selectable_backward(List.reverse(&2, Catalog.Entry, List.take(&2, Catalog.Entry, items, 1n+index)), index), items, index)

def forward_key(key: Keys.Key) -> Bool:
  match key:
    case Keys.Up{}:
      False{}
    case Keys.PageUp{}:
      False{}
    case Keys.Home{}:
      False{}
    case _:
      True{}

def leading(entry: Catalog.Entry) -> Nat:
  match entry:
    case Catalog.Song{_}:
      0n
    case Catalog.Playlist{Catalog.PlaylistId{+id}, _, _, _}:
      Bool.pick(Nat, String.starts_with(id, "H:"), 1n, Bool.pick(Nat, page_playlist(id), 0n, 1n))
    case _:
      1n

def height(+entry: Catalog.Entry) -> Nat:
  Bool.pick(Nat, heading(entry), 2n, Nat.add(1n, Nat.mul(2n, leading(entry))))

def total(items: List<&2, Catalog.Entry>) -> Nat:
  match items:
    case Nil{}:
      0n
    case entry <> rest:
      Nat.add(height(entry), total(rest))

type Span is Data:
  Span{start: Nat, padding: Nat}

def locate(items: List<&2, Catalog.Entry>, index: Nat, start: Nat) -> Span:
  match items index:
    case entry <> _ 0n:
      Span{start, leading(entry)}
    case entry <> rest 1n+next:
      locate(rest, next, Nat.add(start, height(entry)))
    case _ _:
      Span{0n, 0n}

def text_at(span: Span) -> Nat:
  match span:
    case Span{start, padding}:
      Nat.add(start, padding)

def text_row(items: List<&2, Catalog.Entry>, index: Nat) -> Nat:
  text_at(locate(items, index, 0n))

def reveal(+room: Nat, span: Span, first: Nat) -> Nat:
  match span:
    case Span{+start, +padding}:
      +label = Nat.add(start, padding)
      +whole = Nat.is_lt(Nat.mul(2n, padding), room)
      +top = Bool.pick(Nat, whole, start, label)
      +bottom = Bool.pick(Nat, whole, Nat.add(label, padding), label)
      Selection.offset(room, bottom, Selection.offset(room, top, first))

type Cursor is Data:
  Cursor{items: List<&2, Catalog.Entry>, index: Nat, within: Nat}

def can_skip(items: List<&2, Catalog.Entry>, row: Nat) -> Bool:
  match items:
    case entry <> _:
      Nat.is_le(height(entry), row)
    case Nil{}:
      False{}

def seek_from(items: List<&2, Catalog.Entry>, skip: Bool, row: Nat, index: Nat) -> Cursor:
  match items skip:
    case entry <> +rest True{}:
      +next = Nat.sub(row, height(entry))
      seek_from(rest, can_skip(rest, next), next, 1n+index)
    case current _:
      Cursor{current, index, row}

def seek(+items: List<&2, Catalog.Entry>, +row: Nat) -> Cursor:
  seek_from(items, can_skip(items, row), row, 0n)

def cursor_index(cursor: Cursor) -> Nat:
  match cursor:
    case Cursor{_, index, _}:
      index

def requested(key: Keys.Key, +items: List<&2, Catalog.Entry>, +index: Nat, +room: Nat, count: Nat) -> Nat:
  match key:
    case Keys.PageUp{}:
      Nat.min(Nat.sub(index, 1n), cursor_index(seek(items, Nat.sub(text_row(items, index), room))))
    case Keys.PageDown{}:
      Nat.max(1n+index, cursor_index(seek(items, Nat.add(text_row(items, index), room))))
    case _:
      Selection.requested_index(key, index, room, count)

type Lane is Data:
  Label{index: Nat, entry: Catalog.Entry}
  Padding{index: Nat}

def advance(within_entry: Bool, entry: Catalog.Entry, rest: List<&2, Catalog.Entry>, index: Nat, within: Nat) -> Cursor:
  match within_entry:
    case True{}:
      Cursor{entry <> rest, index, within}
    case False{}:
      Cursor{rest, 1n+index, 0n}

def slice(room: Nat, cursor: Cursor, +single_row: Bool) -> List<&2, Lane>:
  match room cursor:
    case 1n+left Cursor{+entry <> +rest, +index, +within}:
      +show = single_row || Nat.is_eq(within, leading(entry))
      +next : Nat = 1n+within
      Bool.pick(Lane, show, Label{index, entry}, Padding{index}) <>
        slice(left, advance(Nat.is_lt(next, height(entry)), entry, rest, index, next), single_row)
    case _ _:
      []

def visible(items: List<&2, Catalog.Entry>, first: Nat, +room: Nat) -> List<&2, Lane>:
  slice(room, seek(items, first), Nat.is_eq(room, 1n))
