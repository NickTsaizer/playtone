import Base
import ./catalog.bend as Catalog
import ./duration.bend as Duration
import ./ytmusic.bend as Music

type Queue is Data:
  Queue{items: List<&2, Music.Track>, current: Nat}

def songs(items: List<&2, Catalog.Entry>) -> List<&2, Music.Track>:
  match items:
    case Nil{}:
      []
    case Catalog.Song{track} <> rest:
      track <> songs(rest)
    case _ <> rest:
      songs(rest)

def songs_before(index: Nat, items: List<&2, Catalog.Entry>) -> Nat:
  match index items:
    case 1n+left Catalog.Song{_} <> rest:
      1n+songs_before(left, rest)
    case 1n+left _ <> rest:
      songs_before(left, rest)
    case _ _:
      0n

def capture(+items: List<&2, Catalog.Entry>, index: Nat) -> Queue:
  Queue{songs(items), songs_before(index, items)}

# Pure transport policy: volume, playhead, slider ranges, and neighbour choice.
# The UI renders these values; the audio worker applies them.

def volume_max() -> U32:
  100

def volume_step() -> U32:
  5

def level(value: U32) -> U32:
  U32.min(volume_max(), value)

def louder(value: U32) -> U32:
  level(U32.add(level(value), volume_step()))

def quieter_from(small: Bool, value: U32) -> U32:
  match small:
    case True{}:
      0
    case False{}:
      U32.sub(value, volume_step())

def quieter(+value: U32) -> U32:
  quieter_from(U32.is_lt(level(value), volume_step()), level(value))

def audible(value: U32) -> Bool:
  U32.is_lt(0, level(value))

def gain_percent(value: U32) -> F32:
  (U32.to_f32(level(value)) / 100.0 : F32)

def scale_all(+gain: F32, samples: List<&2, F32>) -> List<&2, F32>:
  match samples:
    case Nil{}:
      []
    case head <> rest:
      (gain * head : F32) <> scale_all(gain, rest)

def silence(samples: List<&2, F32>) -> List<&2, F32>:
  match samples:
    case Nil{}:
      []
    case _ <> rest:
      (0.0 : F32) <> silence(rest)

def volume_apply(value: U32, samples: List<&2, F32>) -> List<&2, F32>:
  match value:
    case 0:
      silence(samples)
    case 100:
      samples
    case other:
      scale_all(gain_percent(other), samples)

def apply_volume(value: U32, samples: List<&2, F32>) -> List<&2, F32>:
  volume_apply(level(value), samples)

def frames_ms(frames: U32) -> U32:
  (frames / 48 : U32)

def elapsed(start: U32, frames: U32) -> U32:
  U32.add(start, frames_ms(frames))

def within(total: Maybe<&2, U32>, position: U32) -> U32:
  match total:
    case Some{limit}:
      U32.min(limit, position)
    case None{}:
      position

# Accumulate the fraction one cell at a time without overflowing U32.
def fraction_cells(width: Nat, +position: U32, +gap: U32, +remainder: U32, done: U32) -> U32:
  match width:
    case 0n:
      done
    case 1n+left:
      +carry = U32.is_ge(remainder, gap)
      +next = Bool.pick(U32, carry, U32.sub(remainder, gap), U32.add(remainder, position))
      fraction_cells(left, position, gap, next, U32.add(done, Bool.to_u32(carry)))

def cells(width: U32, +position: U32, +total: U32) -> U32:
  match total:
    case 0:
      0
    case _:
      +part = U32.min(position, total)
      fraction_cells(U32.to_nat(width), part, U32.sub(total, part), 0, 0)

def filled(+width: U32, position: U32, total: Maybe<&2, U32>) -> U32:
  match total:
    case None{}:
      0
    case Some{+limit}:
      cells(width, position, limit)

def slider_value(cell: Nat, width: Nat, limit: U32) -> U32:
  +last = Nat.sub(width, 1n)
  U32.from_nat(Nat.div(Nat.add(Nat.mul(Nat.min(cell, last), U32.to_nat(limit)), Nat.div(last, 2n)), Nat.max(last, 1n)))

def clock(+value: Maybe<&2, U32>) -> String:
  match value:
    case Some{milliseconds}:
      Duration.format((milliseconds / 1000 : U32))
    case None{}:
      "--:--"

def seek_end(total: Maybe<&2, U32>) -> U32:
  match total:
    case Some{+limit}:
      U32.sub(limit, U32.min(limit, 1))
    case None{}:
      4294967295

def seek_slider(cell: Nat, width: Nat, total: Maybe<&2, U32>) -> U32:
  slider_value(cell, width, seek_end(total))

def seek(forward: Bool, +position: U32, total: Maybe<&2, U32>) -> U32:
  match forward:
    case True{}:
      U32.min(seek_end(total), U32.add(U32.min(position, 4294962295), 5000))
    case False{}:
      U32.sub(position, U32.min(position, 5000))

def restart(elapsed_ms: U32) -> Bool:
  U32.is_le(3000, elapsed_ms)

def neighbour(index: Nat, count: Nat, forward: Bool) -> Nat:
  match forward:
    case True{}:
      Nat.min(Nat.sub(count, 1n), Nat.add(index, 1n))
    case False{}:
      Nat.sub(index, 1n)

def derive(rewind: Bool, forward: Bool, index: Nat, count: Nat) -> Nat:
  match rewind forward:
    case True{} False{}:
      index
    case _ _:
      neighbour(index, count, forward)

def step_target(index: Nat, count: Nat, forward: Bool, elapsed_ms: U32) -> Nat:
  derive(restart(elapsed_ms), forward, index, count)
