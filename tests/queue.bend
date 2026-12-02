import Base
import ../src/queue.bend as Queue
import ../src/ytmusic.bend as Music

def expect(condition: Bool, message: String) -> IO(Unit):
  match condition:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def same(+actual: String, +wanted: String) -> IO(Unit):
  expect(String.eq(actual, wanted), "Expected \"" ++ wanted ++ "\" but got \"" ++ actual ++ "\".")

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
    case Queue.Queue{[Queue.QueueEntry{Music.Track{Music.TrackId{first}, _, _, _, _, _}, _, _}, Queue.QueueEntry{Music.Track{Music.TrackId{second}, _, _, _, _, _}, _, _}], index}:
      do IO<Unit>:
        same(first, "ABCDEFGHIJK")
        same(second, "LMNOPQRSTUV")
        same_nat(index, 1n)
    case _:
      IO.die(Unit, 1, "Captured queue lost or reordered songs.")

def verify_create() -> IO(Unit):
  +first : Music.Track = Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "First", "", None{}, None{}, None{}}
  +second : Music.Track = Music.Track{Music.TrackId{"LMNOPQRSTUV"}, "Second", "", None{}, None{}, None{}}
  check_create(Queue.create([first, second], 1n))

def identity_order(order: List<&2, U32>) -> Bool:
  match order:
    case 0 <> 1 <> 2 <> 3 <> 4 <> Nil{}:
      True{}
    case _:
      False{}

def check_current_track(track: Maybe<&2, Music.Track>) -> IO(Unit):
  match track:
    case Some{Music.Track{Music.TrackId{id}, _, _, _, _, _}}:
      same(id, "LMNOPQRSTUV")
    case None{}:
      IO.die(Unit, 1, "Shuffle lost the current track.")

def entry_indices(items: List<&2, Queue.QueueEntry>) -> List<&2, U32>:
  match items:
    case Nil{}:
      []
    case Queue.QueueEntry{_, original, _} <> rest:
      original <> entry_indices(rest)

def entries_mode(items: List<&2, Queue.QueueEntry>, expected: Bool) -> Bool:
  match items:
    case Nil{}:
      True{}
    case Queue.QueueEntry{_, _, True{}} <> rest:
      match expected:
        case True{}:
          entries_mode(rest, expected)
        case False{}:
          False{}
    case Queue.QueueEntry{_, _, False{}} <> rest:
      match expected:
        case True{}:
          False{}
        case False{}:
          entries_mode(rest, expected)

def verify_shuffle_state(+queue: Queue.Queue) -> IO(Unit):
  match queue:
    case Queue.Queue{+items, current}:
      do IO<Unit>:
        same_nat(current, 1n)
        expect(entries_mode(items, True{}), "Shuffle did not mark the queue as shuffled.")
        expect(identity_order(List.sort(U32, U32.is_le, entry_indices(items))), "Shuffle changed, duplicated, or lost queue indices.")
        check_current_track(Queue.queue_current(queue))
    case _:
      IO.die(Unit, 1, "Shuffle did not enter the enabled state.")

def verify_unshuffled_state(queue: Queue.Queue) -> IO(Unit):
  match queue:
    case Queue.Queue{+items, current}:
      do IO<Unit>:
        same_nat(current, 1n)
        expect(entries_mode(items, False{}), "Shuffle did not clear the queue's shuffled state.")
        expect(identity_order(entry_indices(items)), "Disabling Shuffle did not restore the original pending order.")
    case _:
      IO.die(Unit, 1, "Shuffle did not enter the disabled state.")

def verify_shuffle() -> IO(Unit):
  do IO<Unit>:
    +queue : Queue.Queue = Queue.create([
      Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "One", "", None{}, None{}, None{}},
      Music.Track{Music.TrackId{"LMNOPQRSTUV"}, "Two", "", None{}, None{}, None{}},
      Music.Track{Music.TrackId{"12345678901"}, "Three", "", None{}, None{}, None{}},
      Music.Track{Music.TrackId{"23456789012"}, "Four", "", None{}, None{}, None{}},
      Music.Track{Music.TrackId{"34567890123"}, "Five", "", None{}, None{}, None{}}], 1n)
    +shuffled : Queue.Queue = Queue.toggle_shuffle(queue, 123456)
    verify_shuffle_state(shuffled)
    verify_unshuffled_state(Queue.toggle_shuffle(shuffled, 654321))

def verify_shuffle_edges() -> IO(Unit):
  do IO<Unit>:
    +empty : Queue.Queue = Queue.Queue{[], 0n}
    +empty_shuffled : Queue.Queue = Queue.toggle_shuffle(empty, 17)
    expect(Bool.not(Queue.queue_shuffled(empty_shuffled)), "An empty queue must not enable Shuffle.")
    +single : Queue.Queue = Queue.create([Music.Track{Music.TrackId{"LMNOPQRSTUV"}, "Only", "", None{}, None{}, None{}}], 0n)
    +single_shuffled : Queue.Queue = Queue.toggle_shuffle(single, 23)
    expect(Queue.queue_shuffled(single_shuffled), "A single-track queue should retain the Shuffle state.")
    check_current_track(Queue.queue_current(single_shuffled))
    +single_restored : Queue.Queue = Queue.toggle_shuffle(single_shuffled, 29)
    expect(Bool.not(Queue.queue_shuffled(single_restored)), "A single-track queue should disable Shuffle cleanly.")
    check_current_track(Queue.queue_current(single_restored))

def main() -> IO(Unit):
  do IO<Unit>:
    verify_neighbours()
    verify_create()
    verify_shuffle()
    verify_shuffle_edges()
    IO.print("Playback queue tests passed.")
