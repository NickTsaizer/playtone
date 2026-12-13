import Base
import ../src/queue.bend as Queue

def expect(condition: Bool, message: String) -> IO(Unit):
  match condition:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def same_nat(actual: Nat, wanted: Nat) -> IO(Unit):
  expect(Nat.is_eq(actual, wanted), "Nat mismatch.")

def verify_neighbours() -> IO(Unit):
  do IO<Unit>:
    same_nat(Queue.step_target(1n, 3n, True{}, 0), 2n)
    same_nat(Queue.step_target(2n, 3n, True{}, 0), 2n)
    same_nat(Queue.step_target(1n, 3n, False{}, 0), 0n)
    same_nat(Queue.step_target(1n, 3n, False{}, 3000), 1n)
    same_nat(Queue.step_target(0n, 1n, True{}, 0), 0n)

def check_create(queue: Queue.Queue) -> IO(Unit):
  match queue:
    case Queue.Queue{[Queue.QueueEntry{Queue.TrackKey{7, 0}, 0}, Queue.QueueEntry{Queue.TrackKey{7, 1}, 1}], index}:
      same_nat(index, 1n)
    case _:
      IO.die(Unit, 1, "Captured queue lost or reordered songs.")

def verify_create() -> IO(Unit):
  check_create(Queue.create(7, 2n, 1n))

def check_current_track(key: Maybe<&2, Queue.TrackKey>, row: U32) -> IO(Unit):
  match key:
    case Some{Queue.TrackKey{7, actual}}:
      expect(U32.is_eq(actual, row), "Navigation changed the current track key.")
    case _:
      IO.die(Unit, 1, "Navigation lost the current track key.")

def verify_advance_wrap() -> IO(Unit):
  do IO<Unit>:
    +middle : Queue.Queue = Queue.create(7, 5n, 2n)
    check_current_track(Queue.current_key(Queue.advance_wrap(middle)), 3)
    +last : Queue.Queue = Queue.create(7, 5n, 4n)
    check_current_track(Queue.current_key(Queue.advance_wrap(last)), 0)
    +single : Queue.Queue = Queue.create(7, 1n, 0n)
    check_current_track(Queue.current_key(Queue.advance_wrap(single)), 0)
    +empty : Queue.Queue = Queue.Queue{[], 0n}
    expect(Bool.not(Maybe.is_some(&2, Queue.TrackKey, Queue.current_key(Queue.advance_wrap(empty)))), "Wrapping an empty queue invented a track.")

def epoch_collect_go(+fuel: Nat, +count: Nat, +acc: List<&2, Nat>, picked: Maybe<&2, +Sigma<Nat, _ => Queue.Epoch>>) -> List<&2, Nat>:
  match fuel:
    case 0n:
      acc
    case 1n+left:
      match picked:
        case Some{pair}:
          match pair:
            case (value, next_epoch):
              epoch_collect_go(left, count, value <> acc, Queue.pick_next_valid(next_epoch, count))
        case None{}:
          acc

def epoch_values(seed: U32, +count: Nat) -> List<&2, Nat>:
  +epoch = Queue.epoch_avoiding(seed, count, 0n, True{})
  epoch_collect_go(1n+count, count, [], Queue.pick_next_valid(epoch, count))

def identity5_of(values: List<&2, Nat>) -> Bool:
  match values:
    case 0n <> 1n <> 2n <> 3n <> 4n <> Nil{}:
      True{}
    case _:
      False{}

def identity5(values: List<&2, Nat>) -> Bool:
  identity5_of(List.sort(Nat, Nat.is_le, values))

def first_value_of(picked: Maybe<&2, +Sigma<Nat, _ => Queue.Epoch>>) -> Maybe<&2, Nat>:
  match picked:
    case Some{pair}:
      match pair:
        case (value, _):
          Some{value}
    case None{}:
      None{}

def first_value(epoch: Queue.Epoch, count: Nat) -> Maybe<&2, Nat>:
  first_value_of(Queue.pick_next_valid(epoch, count))

def same_maybe_nat(actual: Maybe<&2, Nat>, wanted: Nat) -> Bool:
  match actual:
    case Some{value}:
      Nat.is_eq(value, wanted)
    case None{}:
      False{}

def maybe_nat_not(actual: Maybe<&2, Nat>, bad: Nat) -> Bool:
  match actual:
    case Some{value}:
      Bool.not(Nat.is_eq(value, bad))
    case None{}:
      False{}

def verify_epoch() -> IO(Unit):
  do IO<Unit>:
    expect(identity5(epoch_values(123456, 5n)), "Epoch visit order must cover every position once.")
    expect(identity5(epoch_values(987654321, 5n)), "A second seed must also cover every position once.")
    same_nat(Queue.find_prime(5n), 5n)
    same_nat(Queue.find_prime(6n), 7n)
    expect(same_maybe_nat(first_value(Queue.epoch_avoiding(42, 1n, 0n, True{}), 1n), 0n), "A single-track epoch must pick position zero.")
    expect(maybe_nat_not(first_value(Queue.epoch_avoiding(123456, 5n, 2n, False{}), 5n), 2n), "A fresh epoch must avoid repeating the last position.")

def remaining_is(values: List<&2, Nat>) -> Bool:
  match values:
    case 0n <> 2n <> 4n <> Nil{}:
      True{}
    case _:
      False{}

def is_none_nat(actual: Maybe<&2, Nat>) -> Bool:
  match actual:
    case Some{_}:
      False{}
    case None{}:
      True{}

def verify_remaining() -> IO(Unit):
  do IO<Unit>:
    expect(remaining_is(Queue.ascending_remaining(5n, [1n, 3n])), "Remaining positions must stay ascending without played ones.")
    expect(same_maybe_nat(Queue.next_unplayed_after([0n, 1n], 0n, 5n), 2n), "Next unplayed after the head must be position two.")
    expect(is_none_nat(Queue.next_unplayed_after([0n, 1n, 2n, 3n, 4n], 2n, 5n)), "Next unplayed must stay empty when everything is played.")

def main() -> IO(Unit):
  do IO<Unit>:
    verify_neighbours()
    verify_create()
    verify_advance_wrap()
    verify_epoch()
    verify_remaining()
    IO.print("Playback queue tests passed.")
