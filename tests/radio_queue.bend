import Base
import ../src/radio_queue.bend as RadioQueue
import ../src/queue.bend as Queue
import ../src/ytmusic.bend as Music


def track(+id: String) -> Music.Track:
  Music.Track{Music.TrackId{id}, id, "Artist", None{}, None{}, None{}}

def ids(items: List<&2, Music.Track>) -> String:
  match items:
    case Music.Track{Music.TrackId{id}, _, _, _, _, _} <> rest:
      id ++ "," ++ ids(rest)
    case Nil{}:
      ""

def expect(ok: Bool, message: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def verify_novel() -> IO(Unit):
  do IO<Unit>:
    +items : List<&2, Music.Track> = [track("AAAAAAAAAAA"), track("BBBBBBBBBBB"), track("BBBBBBBBBBB"), track("CCCCCCCCCCC"), track("DDDDDDDDDDD")]
    +blocked : List<&2, Music.TrackId> = [Music.TrackId{"AAAAAAAAAAA"}]
    +seen : List<&2, Music.TrackId> = [Music.TrackId{"CCCCCCCCCCC"}]
    +fresh : List<&2, Music.Track> = RadioQueue.novel(items, blocked, seen)
    expect(String.eq(ids(fresh), "BBBBBBBBBBB,DDDDDDDDDDD,"), "Radio page deduplication kept a seed, a previous item, or a duplicate.")
    +remembered : List<&2, Music.TrackId> = RadioQueue.remember(fresh, seen)
    expect(Nat.is_eq(List.length(&2, Music.TrackId, remembered), 3n), "Radio did not remember newly accepted tracks.")

def keeps_current(key: Maybe<&2, Queue.TrackKey>) -> Bool:
  match key:
    case Some{Queue.TrackKey{7, 0}}:
      True{}
    case _:
      False{}

def verify_queue_shape(queue: Queue.Queue) -> IO(Unit):
  match queue:
    case Queue.Queue{items, current}:
      do IO<Unit>:
        expect(Nat.is_eq(current, 0n), "Radio refill moved the current queue cursor.")
        expect(Nat.is_eq(List.length(&2, Queue.QueueEntry, items), 4n), "Radio refill lost an existing or newly fetched track.")

def verify_extended(+queue: Queue.Queue) -> IO(Unit):
  do IO<Unit>:
    verify_queue_shape(queue)
    expect(Nat.is_eq(RadioQueue.waiting(queue), 3n), "Radio refill calculated the remaining queue incorrectly.")
    expect(keeps_current(Queue.current_key(queue)), "Radio refill changed the currently selected track.")

def verify_append() -> IO(Unit):
  queue : Queue.Queue = Queue.create(7, 2n, 0n)
  verify_extended(RadioQueue.append(RadioQueue.trimmed(queue), 9, 2n))

def main() -> IO(Unit):
  do IO<Unit>:
    verify_novel()
    verify_append()
    IO.print("Radio queue tests passed.")
