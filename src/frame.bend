import Base
import ./layout.bend as Layout
import ./safe_text.bend as Text
import ./terminal.bend as Terminal
import ./unicode_width.bend as Width

type Painted is Data:
  Painted{size: Layout.Viewport, rows: List<&2, String>}

def blocked(+code: U32) -> Bool:
  Bool.not(Text.printable_code(code)) || U32.is_eq(code, 1564) || Width.between(code, 8206, 8207) ||
    Width.between(code, 8232, 8238) || Width.between(code, 8294, 8303)

def extension(+code: U32) -> Bool:
  U32.is_ge(code, 160) && Width.zero(code) && Bool.not(blocked(code))

def regional(code: U32) -> Bool:
  Width.between(code, 127462, 127487)

def emoji_base(+code: U32) -> Bool:
  (Width.between(code, 9728, 10175) || Width.between(code, 126976, 129791)) &&
    (Width.wide(code) || Width.emoji_presentation(code))

type Glyph is Data:
  NoGlyph{}
  Skip{rest: String}
  Single{value: String, rest: String}
  Double{value: String, rest: String}

type Suffix is Data:
  Boundary{rest: String}
  Extend{reversed: String, base: U32, wide: Bool, rest: String}

def mark(attached: Bool, wider: Bool, base: U32, c: Char, rest: String) -> Suffix:
  match attached:
    case True{}:
      Extend{SCon{c, ""}, base, wider, rest}
    case False{}:
      Boundary{SCon{c, rest}}

def extend_mark(flag: Bool, +base: U32, +c: Char, rest: String) -> Suffix:
  match flag:
    case True{}:
      Extend{SCon{c, ""}, 0, True{}, rest}
    case False{}:
      +code = Char.to_u32(c)
      mark(extension(code), U32.is_eq(code, 65039) && Width.emoji_presentation(base), base, c, rest)

def extend_pair(joined: Bool, flag: Bool, base: U32, +c: Char, +next: Char, rest: String) -> Suffix:
  match joined:
    case True{}:
      Extend{SCon{next, SCon{c, ""}}, Char.to_u32(next), True{}, rest}
    case False{}:
      extend_mark(flag, base, c, SCon{next, rest})

def suffix(+base: U32, +text: String) -> Suffix:
  match text:
    case SCon{+c, SCon{+next, rest}}:
      +code = Char.to_u32(c)
      +following = Char.to_u32(next)
      extend_pair(U32.is_eq(code, 8205) && emoji_base(base) && emoji_base(following), regional(base) && regional(code), base, c, next, rest)
    case SCon{+c, SNil{}}:
      extend_mark(regional(base) && regional(Char.to_u32(c)), base, c, "")
    case SNil{}:
      Boundary{SNil{}}

def completed(wide: Bool, value: String, rest: String) -> Glyph:
  match wide:
    case True{}:
      Double{value, rest}
    case False{}:
      Single{value, rest}

def collect(fuel: Nat, part: Suffix, +wide: Bool, reversed: String) -> Glyph:
  match fuel part:
    case _ Boundary{rest}:
      completed(wide, String.reverse(reversed), rest)
    case 1n+left Extend{head, base, bigger, rest}:
      collect(left, suffix(base, rest), wide || bigger, head ++ reversed)
    case 0n Extend{head, _, bigger, rest}:
      completed(wide || bigger, String.reverse(head ++ reversed), rest)

def glyph(control: Bool, zero: Bool, fuel: Nat, +code: U32, c: Char, +rest: String) -> Glyph:
  match control zero:
    case True{} _:
      Single{" ", rest}
    case _ True{}:
      Skip{rest}
    case _ _:
      collect(fuel, suffix(code, rest), Width.wide(code), SCon{c, ""})

def first(fuel: Nat, text: String) -> Glyph:
  match text:
    case SNil{}:
      NoGlyph{}
    case SCon{+c, rest}:
      +code = Char.to_u32(c)
      glyph(blocked(code), extension(code), fuel, code, c, rest)

def fill(fuel: Nat, +space: Nat, token: Glyph) -> String:
  match fuel space token:
    case _ 0n _:
      ""
    case 0n _ _:
      String.repeat(" ", space)
    case _ _ NoGlyph{}:
      String.repeat(" ", space)
    case 1n+next _ Skip{rest}:
      +remaining = next
      fill(remaining, space, first(remaining, rest))
    case 1n+next 1n+left Single{value, rest}:
      +remaining = next
      value ++ fill(remaining, left, first(remaining, rest))
    case _ 1n Double{_, _}:
      " "
    case 1n+next 1n+1n+left Double{value, rest}:
      +remaining = next
      value ++ fill(remaining, left, first(remaining, rest))

def fit(space: Nat, +text: String) -> String:
  +fuel = String.length(text)
  fill(fuel, space, first(fuel, text))

def measure(fuel: Nat, token: Glyph, +cells: Nat) -> Nat:
  match fuel token:
    case 1n+left Skip{rest}:
      +remaining = left
      measure(remaining, first(remaining, rest), cells)
    case 1n+left Single{_, rest}:
      +remaining = left
      measure(remaining, first(remaining, rest), 1n+cells)
    case 1n+left Double{_, rest}:
      +remaining = left
      measure(remaining, first(remaining, rest), 1n+1n+cells)
    case _ _:
      cells

def width(+text: String) -> Nat:
  +fuel = String.length(text)
  measure(fuel, first(fuel, text), 0n)

def skip_cells(fuel: Nat, +skip: Nat, +text: String, token: Glyph) -> String:
  match fuel skip token:
    case _ 0n _:
      text
    case 1n+left _ Skip{+rest}:
      +remaining = left
      skip_cells(remaining, skip, rest, first(remaining, rest))
    case 1n+left 1n+next Single{_, +rest}:
      +remaining = left
      skip_cells(remaining, next, rest, first(remaining, rest))
    case 1n+left _ Double{_, +rest}:
      +remaining = left
      skip_cells(remaining, Nat.sub(skip, 2n), rest, first(remaining, rest))
    case _ _ _:
      ""

def fit_end(+space: Nat, +text: String) -> String:
  +fuel = String.length(text)
  fit(space, skip_cells(fuel, Nat.sub(width(text), space), text, first(fuel, text)))

def separator(width: Nat) -> String:
  Terminal.csi("30m") ++ String.repeat("▔", width) ++ Terminal.csi("0m")

def position(row: Nat) -> String:
  Terminal.csi(Nat.show(row) ++ ";1H")

def changed(same: Bool, row: Nat, text: String) -> String:
  match same:
    case True{}:
      ""
    case False{}:
      position(row) ++ text

def diff(+next: List<&2, String>, old: List<&2, String>, +row: Nat) -> String:
  match next old:
    case Nil{} _:
      ""
    case text <> rest Nil{}:
      position(row) ++ text ++ diff(rest, [], 1n+row)
    case +text <> rest before <> tail:
      changed(String.eq(before, text), row, text) ++ diff(rest, tail, 1n+row)

def diff_rows(row: Nat, old: List<&2, String>, next: List<&2, String>) -> String:
  diff(next, old, row)

def paint_rows(same_size: Bool, old: List<&2, String>, next: List<&2, String>) -> String:
  match same_size:
    case True{}:
      diff_rows(1n, old, next)
    case False{}:
      Terminal.csi("2J") ++ diff_rows(1n, [], next)

def same_viewport(old: Maybe<&2, Painted>, next: Layout.Viewport) -> Bool:
  match old next:
    case Some{Painted{Layout.Viewport{w0, h0, b0}, _}} Layout.Viewport{w1, h1, b1}:
      Nat.is_eq(w0, w1) && Nat.is_eq(h0, h1) && Nat.is_eq(b0, b1)
    case _ _:
      False{}

def paint(+old: Maybe<&2, Painted>, next: Painted) -> String:
  match old next:
    case Some{Painted{_, before}} Painted{size, rows}:
      paint_rows(same_viewport(old, size), before, rows)
    case None{} Painted{_, rows}:
      paint_rows(False{}, [], rows)
