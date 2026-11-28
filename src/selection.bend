import Base
import ./keys.bend as Keys

def requested_index(key: Keys.Key, +index: Nat, visible: Nat, count: Nat) -> Nat:
  match key:
    case Keys.Up{}:
      Nat.sub(index, 1n)
    case Keys.Down{}:
      1n+index
    case Keys.PageUp{}:
      Nat.sub(index, visible)
    case Keys.PageDown{}:
      Nat.add(index, visible)
    case Keys.Home{}:
      0n
    case Keys.End{}:
      count
    case _:
      index

def toward_end(key: Keys.Key) -> Bool:
  match key:
    case Keys.Down{}:
      True{}
    case Keys.PageDown{}:
      True{}
    case Keys.End{}:
      True{}
    case _:
      False{}

def moves(+key: Keys.Key) -> Bool:
  match key:
    case Keys.Up{}:
      True{}
    case Keys.PageUp{}:
      True{}
    case Keys.Home{}:
      True{}
    case _:
      toward_end(key)

def clamp(count: Nat, index: Nat) -> Nat:
  match count:
    case 0n:
      0n
    case 1n+last:
      Nat.min(last, index)

def clamp_first(count: Nat, visible: Nat, first: Nat) -> Nat:
  Nat.min(first, Nat.sub(count, visible))

def wheel_rows() -> Nat:
  3n

def scroll(down: Bool, +first: Nat, count: Nat, visible: Nat) -> Nat:
  clamp_first(count, visible, Bool.pick(Nat, down, Nat.add(first, wheel_rows()), Nat.sub(first, wheel_rows())))

def offset_from(above: Bool, below: Bool, visible: Nat, index: Nat, first: Nat) -> Nat:
  match above below:
    case True{} _:
      index
    case False{} True{}:
      Nat.sub(1n+index, visible)
    case _ _:
      first

def offset(+visible: Nat, +index: Nat, +first: Nat) -> Nat:
  match visible:
    case 0n:
      index
    case 1n+rest:
      offset_from(Nat.is_lt(index, first), Nat.is_le(Nat.add(first, 1n+rest), index), 1n+rest, index, first)
