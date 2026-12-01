import Base
import ./catalog.bend as Catalog
import ./duration.bend as Duration
import ./ytmusic.bend as Music

type QueueEntry is Data:
  QueueEntry{track: Music.Track, original: U32, shuffled: Bool}

type Queue is Data:
  Queue{items: List<&2, QueueEntry>, current: Nat}

type Step is Data:
  Step{queue: Queue, unchanged: Bool, restart: Bool}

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

def queue_entries(tracks: List<&2, Music.Track>, +index: U32) -> List<&2, QueueEntry>:
  match tracks:
    case Nil{}:
      []
    case track <> rest:
      QueueEntry{track, index, False{}} <> queue_entries(rest, U32.inc(index))

def capture(+items: List<&2, Catalog.Entry>, index: Nat) -> Queue:
  Queue{queue_entries(songs(items), 0), songs_before(index, items)}

def queue_track_from(found: Maybe<&2, QueueEntry>) -> Maybe<&2, Music.Track>:
  match found:
    case Some{QueueEntry{track, _, _}}:
      Some{track}
    case None{}:
      None{}

def queue_track(queue: Queue, index: Nat) -> Maybe<&2, Music.Track>:
  match queue:
    case Queue{items, _}:
      queue_track_from(List.get(&2, QueueEntry, items, index))

def queue_current(+queue: Queue) -> Maybe<&2, Music.Track>:
  match queue:
    case Queue{_, current}:
      queue_track(queue, current)

def queue_shuffled(queue: Queue) -> Bool:
  match queue:
    case Queue{items, _}:
      match items:
        case Nil{}:
          False{}
        case QueueEntry{_, _, shuffled} <> _:
          shuffled

def random_next(+seed: U32) -> U32:
  +start = Bool.pick(U32, U32.is_zero(seed), 1831565813, seed)
  +a = U32.xor(start, U32.shln(start, 13n))
  +b = U32.xor(a, U32.shrn(a, 17n))
  U32.xor(b, U32.shln(b, 5n))

def empty_entry() -> QueueEntry:
  QueueEntry{Music.Track{Music.TrackId{""}, "", "", None{}, None{}, None{}}, 0, False{}}

def fill_entry_array(values: List<&2, QueueEntry>, +index: U32, array: Array<QueueEntry>) -> Array<QueueEntry>:
  match values:
    case Nil{}:
      array
    case value <> rest:
      fill_entry_array(rest, U32.inc(index), Array.set(QueueEntry, array, index, value))

def shuffle_entry_array.read_target(r: Array<QueueEntry> & QueueEntry, a: QueueEntry, last: Nat, target: Nat) -> Array<QueueEntry>:
  match r:
    case (array, b):
      array = Array.set(QueueEntry, array, U32.from_nat(last), b)
      Array.set(QueueEntry, array, U32.from_nat(target), a)

def shuffle_entry_array.read_last(r: Array<QueueEntry> & QueueEntry, last: Nat, +target: Nat) -> Array<QueueEntry>:
  match r:
    case (array, a):
      shuffle_entry_array.read_target(Array.get(QueueEntry, array, U32.from_nat(target)), a, last, target)

def shuffle_entry_array.swap(array: Array<QueueEntry>, +last: Nat, target: Nat) -> Array<QueueEntry>:
  shuffle_entry_array.read_last(Array.get(QueueEntry, array, U32.from_nat(last)), last, target)

def shuffle_entry_array(+steps: Nat, array: Array<QueueEntry>, seed: U32) -> Array<QueueEntry>:
  match steps:
    case 0n:
      array
    case 1n+p:
      +next = random_next(seed)
      +target = U32.to_nat(U32.mod(next, U32.from_nat(Nat.add(steps, 1n))))
      array = shuffle_entry_array.swap(array, steps, target)
      shuffle_entry_array(p, array, next)

def promote_entries(values: List<&1, QueueEntry>) -> List<&2, QueueEntry>:
  match values:
    case Nil{}:
      []
    case +value <> rest:
      value <> promote_entries(rest)

def shuffled_entries.sized(+values: List<&2, QueueEntry>, +count: Nat, seed: U32) -> List<&2, QueueEntry>:
  match count:
    case 0n:
      []
    case 1n:
      values
    case _:
      +depth = Nat.add(U32.log2(U32.from_nat(Nat.sub(count, 1n))), 1n)
      array = fill_entry_array(values, 0, Array.new(QueueEntry, depth, empty_entry()))
      List.take(&2, QueueEntry, promote_entries(Array.to_list(QueueEntry, shuffle_entry_array(Nat.sub(count, 1n), array, seed))), count)

def shuffled_entries(+values: List<&2, QueueEntry>, seed: U32) -> List<&2, QueueEntry>:
  shuffled_entries.sized(values, List.length(&2, QueueEntry, values), seed)

def set_shuffle_mode(values: List<&2, QueueEntry>, +shuffled: Bool) -> List<&2, QueueEntry>:
  match values:
    case Nil{}:
      []
    case QueueEntry{track, original, _} <> rest:
      QueueEntry{track, original, shuffled} <> set_shuffle_mode(rest, shuffled)

def entry_before(a: QueueEntry, b: QueueEntry) -> Bool:
  match a b:
    case QueueEntry{_, first, _} QueueEntry{_, second, _}:
      U32.is_le(first, second)

def toggle_shuffle.on(+items: List<&2, QueueEntry>, +current: Nat, seed: U32) -> List<&2, QueueEntry>:
  +split = Nat.add(current, 1n)
  +prefix = set_shuffle_mode(List.take(&2, QueueEntry, items, split), True{})
  +tail = set_shuffle_mode(List.drop(&2, QueueEntry, items, split), True{})
  List.append(&2, QueueEntry, prefix, shuffled_entries(tail, seed))

def toggle_shuffle.off(+items: List<&2, QueueEntry>, +current: Nat) -> List<&2, QueueEntry>:
  +split = Nat.add(current, 1n)
  +prefix = set_shuffle_mode(List.take(&2, QueueEntry, items, split), False{})
  +tail = set_shuffle_mode(List.drop(&2, QueueEntry, items, split), False{})
  List.append(&2, QueueEntry, prefix, List.sort(QueueEntry, entry_before, tail))

def toggle_shuffle.state(items: List<&2, QueueEntry>, +current: Nat, seed: U32) -> List<&2, QueueEntry>:
  match items:
    case Nil{}:
      []
    case QueueEntry{_, _, True{}} <> _:
      toggle_shuffle.off(items, current)
    case QueueEntry{_, _, False{}} <> _:
      toggle_shuffle.on(items, current, seed)

def toggle_shuffle(queue: Queue, seed: U32) -> Queue:
  match queue:
    case Queue{items, +current}:
      Queue{toggle_shuffle.state(items, current, seed), current}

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

def step_queue(queue: Queue, +forward: Bool, +position: U32) -> Step:
  match queue:
    case Queue{+items, +current}:
      +target = step_target(current, List.length(&2, QueueEntry, items), forward, position)
      Step{Queue{items, target}, Nat.is_eq(target, current), Bool.not(forward) && restart(position)}

def advance_queue(queue: Queue) -> Queue:
  match queue:
    case Queue{items, current}:
      Queue{items, 1n+current}
