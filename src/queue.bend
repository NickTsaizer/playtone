import Base

type TrackKey is Data:
  TrackKey{batch: U32, row: U32}

type QueueEntry is Data:
  QueueEntry{key: TrackKey, original: U32}

type Queue is Data:
  Queue{items: List<&2, QueueEntry>, current: Nat}

type Step is Data:
  Step{queue: Queue, unchanged: Bool, restart: Bool}

def queue_entries(+count: Nat, +batch: U32, +row: U32, +original: U32) -> List<&2, QueueEntry>:
  match count:
    case 0n:
      []
    case 1n+rest:
      QueueEntry{TrackKey{batch, row}, original} <> queue_entries(rest, batch, U32.inc(row), U32.inc(original))

def create(batch: U32, count: Nat, index: Nat) -> Queue:
  Queue{queue_entries(count, batch, 0, 0), index}

def entry_key(found: Maybe<&2, QueueEntry>) -> Maybe<&2, TrackKey>:
  match found:
    case Some{QueueEntry{key, _}}:
      Some{key}
    case None{}:
      None{}

def current_key(queue: Queue) -> Maybe<&2, TrackKey>:
  match queue:
    case Queue{items, current}:
      entry_key(List.get(&2, QueueEntry, items, current))

def count(queue: Queue) -> Nat:
  match queue:
    case Queue{items, _}:
      List.length(&2, QueueEntry, items)

def add_batch(seen: Bool, batch: U32, rest: List<&2, U32>) -> List<&2, U32>:
  match seen:
    case True{}:
      rest
    case False{}:
      batch <> rest

def collect_batches(items: List<&2, QueueEntry>, +batches: List<&2, U32>) -> List<&2, U32>:
  match items:
    case Nil{}:
      batches
    case QueueEntry{TrackKey{+batch, _}, _} <> rest:
      collect_batches(rest, add_batch(List.contains(~U32, ~U32.is_eq, batches, batch), batch, batches))

def batches(queue: Queue) -> List<&2, U32>:
  match queue:
    case Queue{items, _}:
      collect_batches(items, [])

def first_batch(queue: Queue) -> U32:
  match queue:
    case Queue{items, _}:
      match items:
        case Nil{}:
          0
        case QueueEntry{TrackKey{batch, _}, _} <> _:
          batch

def random_next(+seed: U32) -> U32:
  +start = Bool.pick(U32, U32.is_zero(seed), 1831565813, seed)
  +a = U32.xor(start, U32.shln(start, 13n))
  +b = U32.xor(a, U32.shrn(a, 17n))
  U32.xor(b, U32.shln(b, 5n))

def fill_array(~A: Data, values: List<&2, A>, +index: U32, array: Array<A>) -> Array<A>:
  match values:
    case Nil{}:
      array
    case value <> rest:
      fill_array(~A, rest, U32.inc(index), Array.set(A, array, index, value))

def shuffle_array.read_target(~A: Data, r: Array<A> & A, a: A, last: Nat, target: Nat) -> Array<A>:
  match r:
    case (array, b):
      array = Array.set(A, array, U32.from_nat(last), b)
      Array.set(A, array, U32.from_nat(target), a)

def shuffle_array.read_last(~A: Data, r: Array<A> & A, last: Nat, +target: Nat) -> Array<A>:
  match r:
    case (array, a):
      shuffle_array.read_target(~A, Array.get(A, array, U32.from_nat(target)), a, last, target)

def shuffle_array.swap(~A: Data, array: Array<A>, +last: Nat, target: Nat) -> Array<A>:
  shuffle_array.read_last(~A, Array.get(A, array, U32.from_nat(last)), last, target)

def shuffle_array(~A: Data, +steps: Nat, array: Array<A>, seed: U32) -> Array<A>:
  match steps:
    case 0n:
      array
    case 1n+p:
      +next = random_next(seed)
      +target = U32.to_nat(U32.mod(next, U32.from_nat(Nat.add(steps, 1n))))
      array = shuffle_array.swap(~A, array, steps, target)
      shuffle_array(~A, p, array, next)

def promote_values(~A: Data, values: List<&1, A>) -> List<&2, A>:
  match values:
    case Nil{}:
      []
    case +value <> rest:
      value <> promote_values(~A, rest)

def shuffled_values(~A: Data, +values: List<&2, A>, seed: U32) -> List<&2, A>:
  match values:
    case +first <> _ <> _:
      +steps = Nat.sub(List.length(&2, A, values), 1n)
      +depth = Nat.add(U32.log2(U32.from_nat(steps)), 1n)
      array = fill_array(~A, values, 0, Array.new(A, depth, first))
      List.take(&2, A, promote_values(~A, Array.to_list(A, shuffle_array(~A, steps, array, seed))), 1n+steps)
    case _:
      values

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

def advance_wrap_at(past: Bool, items: List<&2, QueueEntry>, current: Nat) -> Queue:
  match past:
    case True{}:
      Queue{items, 0n}
    case False{}:
      Queue{items, 1n+current}

def advance_wrap(queue: Queue) -> Queue:
  match queue:
    case Queue{+items, +current}:
      advance_wrap_at(Nat.is_le(List.length(&2, QueueEntry, items), 1n+current), items, current)

type Epoch is Data:
  Epoch{a: U32, b: U32, prime: Nat, x: Nat}

def prime_code(+divides: Bool, +over: Bool) -> Nat:
  match divides:
    case True{}:
      match over:
        case True{}:
          1n
        case False{}:
          2n
    case False{}:
      match over:
        case True{}:
          1n
        case False{}:
          0n

def prime_next_code(+candidate: Nat, +divisor: Nat) -> Nat:
  prime_code(Nat.is_eq(Nat.mod(candidate, divisor), 0n), Nat.is_lt(candidate, Nat.mul(divisor, divisor)))

def prime_trial(+fuel: Nat, +divisor: Nat, +candidate: Nat, +code: Nat) -> Bool:
  match fuel:
    case 0n:
      True{}
    case 1n+left:
      match code:
        case 0n:
          prime_trial(left, 1n+divisor, candidate, prime_next_code(candidate, 1n+divisor))
        case 1n:
          True{}
        case _:
          False{}

def is_prime.check(+tiny: Bool, +number: Nat) -> Bool:
  match tiny:
    case True{}:
      False{}
    case False{}:
      prime_trial(1n+number, 2n, number, prime_next_code(number, 2n))

def is_prime(+number: Nat) -> Bool:
  is_prime.check(Nat.is_le(number, 1n), number)

def find_prime_from(+fuel: Nat, +candidate: Nat, +prime: Bool) -> Nat:
  match fuel:
    case 0n:
      candidate
    case 1n+left:
      match prime:
        case True{}:
          candidate
        case False{}:
          find_prime_from(left, 1n+candidate, is_prime(1n+candidate))

def find_prime(+count: Nat) -> Nat:
  +start = Nat.max(count, 2n)
  find_prime_from(Nat.add(count, 16n), start, is_prime(start))

def empty_epoch() -> Epoch:
  Epoch{1, 0, 2n, 0n}

def epoch_params(+seed: U32, +count: Nat) -> Epoch:
  +prime = find_prime(count)
  +modulus = U32.from_nat(Nat.sub(prime, 1n))
  +a = U32.inc(U32.mod(random_next(seed), modulus))
  +b = U32.mod(random_next(random_next(seed)), U32.from_nat(prime))
  Epoch{a, b, prime, 0n}

def epoch_value(+a: U32, +b: U32, +prime: Nat, +x: Nat) -> Nat:
  Nat.mod(Nat.add(Nat.mul(U32.to_nat(a), x), U32.to_nat(b)), prime)

def pick_valid_from(+fuel: Nat, +a: U32, +b: U32, +prime: Nat, +x: Nat, +count: Nat, +inside: Bool, +valid: Bool) -> Maybe<&2, +Sigma<Nat, _ => Epoch>>:
  match fuel:
    case 0n:
      None{}
    case 1n+left:
      match inside:
        case False{}:
          None{}
        case True{}:
          match valid:
            case True{}:
              Some{(epoch_value(a, b, prime, x), Epoch{a, b, prime, 1n+x})}
            case False{}:
              pick_valid_from(left, a, b, prime, 1n+x, count, Nat.is_lt(1n+x, prime), Nat.is_lt(epoch_value(a, b, prime, 1n+x), count))

def pick_next_valid(+epoch: Epoch, +count: Nat) -> Maybe<&2, +Sigma<Nat, _ => Epoch>>:
  match epoch:
    case Epoch{+a, +b, +prime, +x}:
      pick_valid_from(1n+prime, a, b, prime, x, count, Nat.is_lt(x, prime), Nat.is_lt(epoch_value(a, b, prime, x), count))

def first_pick_valid.found(+found: Maybe<&2, +Sigma<Nat, _ => Epoch>>) -> Maybe<&2, Nat>:
  match found:
    case Some{(value, _)}:
      Some{value}
    case None{}:
      None{}

def first_pick_valid(+epoch: Epoch, +count: Nat) -> Maybe<&2, Nat>:
  first_pick_valid.found(pick_next_valid(epoch, count))

def epoch_retry.found(+first: Maybe<&2, Nat>, +count: Nat, +avoid_position: Nat, +avoid_any: Bool) -> Bool:
  match first:
    case Some{got}:
      avoid_any && Nat.is_eq(got, avoid_position) && Nat.is_lt(1n, count)
    case None{}:
      False{}

def epoch_retry(+epoch: Epoch, +count: Nat, +avoid_position: Nat, +avoid_any: Bool) -> Bool:
  epoch_retry.found(first_pick_valid(epoch, count), count, avoid_position, avoid_any)

def epoch_avoiding.go(+fuel: Nat, +seed: U32, +count: Nat, +avoid_position: Nat, +avoid_any: Bool, +epoch: Epoch, +retry: Bool) -> Epoch:
  match fuel:
    case 0n:
      epoch
    case 1n+left:
      match retry:
        case True{}:
          +next_seed = random_next(seed)
          +next_epoch = epoch_params(next_seed, count)
          epoch_avoiding.go(left, next_seed, count, avoid_position, avoid_any, next_epoch, epoch_retry(next_epoch, count, avoid_position, avoid_any))
        case False{}:
          epoch

def epoch_avoiding(+seed: U32, +count: Nat, +avoid_position: Nat, +avoid_any: Bool) -> Epoch:
  +epoch = epoch_params(seed, count)
  epoch_avoiding.go(16n, seed, count, avoid_position, avoid_any, epoch, epoch_retry(epoch, count, avoid_position, avoid_any))

def nat_in(+values: List<&2, Nat>, +target: Nat) -> Bool:
  List.contains(~Nat, ~Nat.is_eq, values, target)

def remaining_from(+fuel: Nat, +count: Nat, +played: List<&2, Nat>, +index: Nat, +done: Bool, +skip: Bool) -> List<&2, Nat>:
  match fuel:
    case 0n:
      []
    case 1n+left:
      match done:
        case True{}:
          []
        case False{}:
          match skip:
            case True{}:
              remaining_from(left, count, played, 1n+index, Nat.is_le(count, 1n+index), nat_in(played, 1n+index))
            case False{}:
              index <> remaining_from(left, count, played, 1n+index, Nat.is_le(count, 1n+index), nat_in(played, 1n+index))

def ascending_remaining(+count: Nat, +played: List<&2, Nat>) -> List<&2, Nat>:
  remaining_from(1n+count, count, played, 0n, Nat.is_le(count, 0n), nat_in(played, 0n))

def unplayed_from(+fuel: Nat, +played: List<&2, Nat>, +index: Nat, +count: Nat, +done: Bool, +skip: Bool) -> Maybe<&2, Nat>:
  match fuel:
    case 0n:
      None{}
    case 1n+left:
      match done:
        case True{}:
          None{}
        case False{}:
          match skip:
            case True{}:
              unplayed_from(left, played, 1n+index, count, Nat.is_le(count, 1n+index), nat_in(played, 1n+index))
            case False{}:
              Some{index}

def unplayed_from_start(+played: List<&2, Nat>, +index: Nat, +count: Nat) -> Maybe<&2, Nat>:
  unplayed_from(1n+count, played, index, count, Nat.is_le(count, index), nat_in(played, index))

def next_unplayed_after.found(+found: Maybe<&2, Nat>, +start: Nat, +count: Nat, +played: List<&2, Nat>) -> Maybe<&2, Nat>:
  match found:
    case Some{value}:
      Some{value}
    case None{}:
      unplayed_from_start(played, 0n, start)

def next_unplayed_after(+played: List<&2, Nat>, +start: Nat, +count: Nat) -> Maybe<&2, Nat>:
  next_unplayed_after.found(unplayed_from_start(played, start, count), start, count, played)

def head_same(+values: List<&2, Nat>, +target: Nat) -> Bool:
  match values:
    case Nil{}:
      False{}
    case value <> _:
      Nat.is_eq(value, target)

def position_of.step(+fuel: Nat, +same: Bool, +values: List<&2, Nat>, +target: Nat, +index: Nat) -> Maybe<&2, Nat>:
  match fuel:
    case 0n:
      None{}
    case 1n+left:
      match same:
        case True{}:
          Some{index}
        case False{}:
          match values:
            case Nil{}:
              None{}
            case _ <> rest:
              position_of.step(left, head_same(rest, target), rest, target, 1n+index)

def position_of(+values: List<&2, Nat>, +target: Nat, +index: Nat) -> Maybe<&2, Nat>:
  position_of.step(1n+List.length(&2, Nat, values), head_same(values, target), values, target, index)
