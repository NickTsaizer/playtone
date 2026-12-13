import Base
import ../src/application/playback_policy.bend as Policy
import ../src/playback.bend as Playback
import ../src/queue.bend as Queue
import ../src/ytmusic.bend as Music

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, label)

def track_a() -> Music.Track:
  Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "One", "Alpha", None{}, None{}, None{}}

def track_b() -> Music.Track:
  Music.Track{Music.TrackId{"LMNOPQRSTUVWXYZ"}, "Two", "Beta", None{}, None{}, None{}}

def outcome_is_queue(outcome: Maybe<&2, Policy.Outcome>) -> Bool:
  match outcome:
    case Some{Policy.Outcome{Policy.QueuePick{_}, _, _, _, _, _}}:
      True{}
    case _:
      False{}

def outcome_queue_index(outcome: Maybe<&2, Policy.Outcome>) -> Maybe<&2, Nat>:
  match outcome:
    case Some{Policy.Outcome{Policy.QueuePick{index}, _, _, _, _, _}}:
      Some{index}
    case _:
      None{}

def outcome_is_injected(outcome: Maybe<&2, Policy.Outcome>, +wanted: String) -> Bool:
  match outcome:
    case Some{Policy.Outcome{Policy.InjectedPick{Music.TrackId{id}}, _, _, _, _, _}}:
      String.eq(id, wanted)
    case _:
      False{}

def outcome_pool_head(outcome: Maybe<&2, Policy.Outcome>) -> Bool:
  match outcome:
    case Some{Policy.Outcome{_, _, _, _, pool, _}}:
      match pool:
        case Music.Track{Music.TrackId{id}, _, _, _, _, _} <> _:
          String.eq(id, "LMNOPQRSTUVWXYZ")
        case _:
          False{}
    case _:
      False{}

def index_ok(index: Maybe<&2, Nat>, +wanted: Nat) -> Bool:
  match index:
    case Some{value}:
      Nat.is_eq(value, wanted)
    case None{}:
      False{}

def index_avoids(index: Maybe<&2, Nat>, +bad: Nat, +count: Nat) -> Bool:
  match index:
    case Some{+value}:
      Bool.not(Nat.is_eq(value, bad)) && Nat.is_lt(value, count)
    case None{}:
      False{}

def is_none(outcome: Maybe<&2, Policy.Outcome>) -> Bool:
  match outcome:
    case Some{_}:
      False{}
    case None{}:
      True{}

def previous_step_ok(step: Maybe<&2, +Sigma<Policy.Played, _ => List<&2, Policy.Played>>>) -> Bool:
  match step:
    case Some{pair}:
      match pair:
        case (Policy.InjectedPlayed{Music.Track{Music.TrackId{id}, _, _, _, _, _}, _, _}, [Policy.QueuePlayed{0n, _, _}, Policy.InjectedPlayed{_, _, _}]):
          String.eq(id, "ABCDEFGHIJK")
        case _:
          False{}
    case None{}:
      False{}

def previous_none(step: Maybe<&2, +Sigma<Policy.Played, _ => List<&2, Policy.Played>>>) -> Bool:
  match step:
    case Some{_}:
      False{}
    case None{}:
      True{}

def verify_off() -> IO(Unit):
  do IO<Unit>:
    +epoch : Queue.Epoch = Queue.empty_epoch()
    expect(index_ok(outcome_queue_index(Policy.pick_next(Playback.ShuffleOff{}, Playback.Off{}, 3n, 0n, [], epoch, 7, [], [], False{})), 1n), "Sequential mode must advance to the next position.")
    expect(is_none(Policy.pick_next(Playback.ShuffleOff{}, Playback.Off{}, 3n, 2n, [Policy.QueuePlayed{0n, epoch, 0}, Policy.QueuePlayed{1n, epoch, 0}, Policy.QueuePlayed{2n, epoch, 0}], epoch, 7, [], [], False{})), "Sequential mode without Repeat must stop at the end.")
    expect(index_ok(outcome_queue_index(Policy.pick_next(Playback.ShuffleOff{}, Playback.All{}, 3n, 2n, [], epoch, 7, [], [], False{})), 0n), "Repeat All must wrap sequential playback.")

def verify_shuffle() -> IO(Unit):
  do IO<Unit>:
    +epoch : Queue.Epoch = Queue.empty_epoch()
    +played : List<&2, Policy.Played> = [Policy.QueuePlayed{2n, epoch, 0}]
    expect(index_avoids(outcome_queue_index(Policy.pick_next(Playback.Shuffle{}, Playback.Off{}, 5n, 2n, played, epoch, 123456, [], [], False{})), 2n, 5n), "Shuffle must avoid the just-played position within the epoch.")

def verify_smart() -> IO(Unit):
  do IO<Unit>:
    +epoch : Queue.Epoch = Queue.empty_epoch()
    +pool : List<&2, Music.Track> = [track_a(), track_b()]
    +injected : Maybe<&2, Policy.Outcome> = Policy.pick_next(Playback.Smart{}, Playback.Off{}, 5n, 0n, [], epoch, 10, [], pool, False{})
    expect(outcome_is_injected(injected, "ABCDEFGHIJK"), "Smart Shuffle must inject the pool head when the coin says inject.")
    expect(outcome_pool_head(injected), "Injection must consume only the pool head.")
    expect(outcome_is_queue(Policy.pick_next(Playback.Smart{}, Playback.Off{}, 5n, 0n, [], epoch, 8, [], pool, True{})), "Smart Shuffle must never inject twice in a row.")
    expect(outcome_is_queue(Policy.pick_next(Playback.Smart{}, Playback.Off{}, 5n, 0n, [], epoch, 8, [], [], False{})), "Smart Shuffle with an empty pool must fall back to the queue.")

def verify_previous() -> IO(Unit):
  do IO<Unit>:
    +epoch : Queue.Epoch = Queue.empty_epoch()
    +played : List<&2, Policy.Played> = [Policy.QueuePlayed{0n, epoch, 0}, Policy.InjectedPlayed{track_a(), epoch, 0}, Policy.QueuePlayed{1n, epoch, 0}]
    expect(previous_step_ok(Policy.previous_step(played)), "Previous must return the injected track before the current entry.")
    expect(previous_none(Policy.previous_step([])), "Previous on an empty history must be empty.")

def main() -> IO(Unit):
  do IO<Unit>:
    verify_off()
    verify_shuffle()
    verify_smart()
    verify_previous()
    IO.print("Playback policy tests passed.")
