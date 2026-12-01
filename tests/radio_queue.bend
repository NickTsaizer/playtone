import Base
import ../src/radio_queue.bend as RadioQueue
import ../src/controls.bend as Controls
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

def queue_current(queue: Controls.Queue) -> Maybe<&2, Music.Track>:
  Controls.queue_current(queue)

def current_id(queue: Controls.Queue) -> String:
  match queue:
    case Controls.Queue{Controls.QueueEntry{Music.Track{Music.TrackId{id}, _, _, _, _, _}, _, _} <> _, _}:
      id
    case _:
      ""

def verify_queue_shape(queue: Controls.Queue) -> IO(Unit):
  match queue:
    case Controls.Queue{items, current}:
      do IO<Unit>:
        expect(Nat.is_eq(current, 0n), "Radio refill moved the current queue cursor.")
        expect(Nat.is_eq(List.length(&2, Controls.QueueEntry, items), 4n), "Radio refill lost an existing or newly fetched track.")

def verify_extended(+queue: Controls.Queue) -> IO(Unit):
  do IO<Unit>:
    verify_queue_shape(queue)
    expect(Nat.is_eq(RadioQueue.waiting(queue), 3n), "Radio refill calculated the remaining queue incorrectly.")
    expect(String.eq(current_id(queue), "AAAAAAAAAAA"), "Radio refill changed the currently selected track.")

def verify_append() -> IO(Unit):
  +first : Music.Track = track("AAAAAAAAAAA")
  +second : Music.Track = track("BBBBBBBBBBB")
  +third : Music.Track = track("CCCCCCCCCCC")
  +fourth : Music.Track = track("DDDDDDDDDDD")
  +queue : Controls.Queue = Controls.Queue{
    [Controls.QueueEntry{first, 0, False{}}, Controls.QueueEntry{second, 1, False{}}], 0n}
  verify_extended(RadioQueue.append(queue, [third, fourth]))

def main() -> IO(Unit):
  do IO<Unit>:
    verify_novel()
    verify_append()
    IO.print("Radio queue tests passed.")
