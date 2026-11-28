import Base
import ./catalog.bend as Catalog
import ./keys.bend as Keys
import ./selection.bend as Selection

def leading(entry: Catalog.Entry) -> Nat:
  match entry:
    case Catalog.Song{_}:
      0n
    case _:
      1n

def height(entry: Catalog.Entry) -> Nat:
  Nat.add(1n, Nat.mul(2n, leading(entry)))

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
