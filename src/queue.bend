import Base
import ./ytmusic.bend as Music

type QueueEntry is Data:
  QueueEntry{track: Music.Track, original: U32, shuffled: Bool}

type Queue is Data:
  Queue{items: List<&2, QueueEntry>, current: Nat}

type Step is Data:
  Step{queue: Queue, unchanged: Bool, restart: Bool}

def queue_entries(tracks: List<&2, Music.Track>, +index: U32) -> List<&2, QueueEntry>:
  match tracks:
    case Nil{}:
      []
    case track <> rest:
      QueueEntry{track, index, False{}} <> queue_entries(rest, U32.inc(index))

def create(tracks: List<&2, Music.Track>, index: Nat) -> Queue:
  Queue{queue_entries(tracks, 0), index}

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
