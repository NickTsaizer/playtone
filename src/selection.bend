import Base

type Move is Data:
  Previous{}
  Next{}
  PreviousPage{}
  NextPage{}
  First{}
  Last{}

def requested_index(move: Move, +index: Nat, visible: Nat, count: Nat) -> Nat:
  match move:
    case Previous{}:
      Nat.sub(index, 1n)
    case Next{}:
      1n+index
    case PreviousPage{}:
      Nat.sub(index, visible)
    case NextPage{}:
      Nat.add(index, visible)
    case First{}:
      0n
    case Last{}:
      count

def toward_end(move: Move) -> Bool:
  match move:
    case Next{}:
      True{}
    case NextPage{}:
      True{}
    case Last{}:
      True{}
    case _:
      False{}

def forward(move: Move) -> Bool:
  match move:
    case Previous{}:
      False{}
    case PreviousPage{}:
      False{}
    case First{}:
      False{}
    case _:
      True{}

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
