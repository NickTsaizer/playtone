import Base
import ../library.bend as Library
import ../playback.bend as Playback
import ../queue.bend as Queue
import ../ytmusic.bend as Music

type Played is Data:
  QueuePlayed{index: Nat, epoch_after: Queue.Epoch, seed_after: U32}
  InjectedPlayed{track: Music.Track, epoch_after: Queue.Epoch, seed_after: U32}

type Pick is Data:
  QueuePick{index: Nat}
  InjectedPick{track: Music.TrackId}

type PendingPick is Data:
  PendingPick{pick: Pick, epoch_before: Queue.Epoch, seed_before: U32, order_before: List<&2, Nat>, injected_before: Bool, pool_before: List<&2, Music.Track>}

type Outcome is Data:
  Outcome{pick: Pick, epoch: Queue.Epoch, seed: U32, order: List<&2, Nat>, pool: List<&2, Music.Track>, last_injected: Bool}

def played_indices(+played: List<&2, Played>) -> List<&2, Nat>:
  match played:
    case Nil{}:
      []
    case QueuePlayed{index, _, _} <> rest:
      index <> played_indices(rest)
    case InjectedPlayed{_, _, _} <> rest:
      played_indices(rest)

def last_queue_from(+played: List<&2, Played>, +found: Maybe<&2, Nat>) -> Maybe<&2, Nat>:
  match played:
    case Nil{}:
      found
    case QueuePlayed{index, _, _} <> rest:
      last_queue_from(rest, Some{index})
    case InjectedPlayed{_, _, _} <> rest:
      last_queue_from(rest, found)

def last_queue_index(+played: List<&2, Played>) -> Maybe<&2, Nat>:
  last_queue_from(played, None{})

def order_all_fresh.go(+order: List<&2, Nat>, +played_indices_list: List<&2, Nat>, +count: Nat, +stale: Bool) -> Bool:
  match order:
    case Nil{}:
      True{}
    case +value <> rest:
      match stale:
        case True{}:
          False{}
        case False{}:
          order_all_fresh.go(rest, played_indices_list, count, Nat.is_le(count, value) || Queue.nat_in(played_indices_list, value))

def order_all_fresh(+order: List<&2, Nat>, +played_indices_list: List<&2, Nat>, +count: Nat) -> Bool:
  match order:
    case Nil{}:
      True{}
    case +value <> rest:
      order_all_fresh.go(rest, played_indices_list, count, Nat.is_le(count, value) || Queue.nat_in(played_indices_list, value))

def match_last_position(+order: List<&2, Nat>, +last: Maybe<&2, Nat>) -> Maybe<&2, Nat>:
  match last:
    case Some{value}:
      Queue.position_of(order, value, 0n)
    case None{}:
      None{}

def avoid_position.found(+found: Maybe<&2, Nat>) -> +Sigma<Nat, _ => Bool>:
  match found:
    case Some{position}:
      (position, True{})
    case None{}:
      (0n, False{})

def avoid_position(+order: List<&2, Nat>, +last: Maybe<&2, Nat>) -> +Sigma<Nat, _ => Bool>:
  avoid_position.found(match_last_position(order, last))

def fresh_epoch.pair(+seed: U32, +order: List<&2, Nat>, +avoid: +Sigma<Nat, _ => Bool>) -> Queue.Epoch:
  match avoid:
    case (position, any):
      Queue.epoch_avoiding(seed, List.length(&2, Nat, order), position, any)

def fresh_epoch(+seed: U32, +order: List<&2, Nat>, +last: Maybe<&2, Nat>) -> Queue.Epoch:
  fresh_epoch.pair(seed, order, avoid_position(order, last))

def pick_in_order.value(+found_index: Maybe<&2, Nat>, +epoch: Queue.Epoch) -> Maybe<&2, +Sigma<Nat, _ => Queue.Epoch>>:
  match found_index:
    case Some{value}:
      Some{(value, epoch)}
    case None{}:
      None{}

def pick_in_order.found(+found: Maybe<&2, +Sigma<Nat, _ => Queue.Epoch>>, +order: List<&2, Nat>) -> Maybe<&2, +Sigma<Nat, _ => Queue.Epoch>>:
  match found:
    case Some{(position, next_epoch)}:
      pick_in_order.value(List.get(&2, Nat, order, position), next_epoch)
    case None{}:
      None{}

def pick_in_order(+epoch: Queue.Epoch, +order: List<&2, Nat>) -> Maybe<&2, +Sigma<Nat, _ => Queue.Epoch>>:
  pick_in_order.found(Queue.pick_next_valid(epoch, List.length(&2, Nat, order)), order)

def queue_outcome(+index: Nat, +epoch: Queue.Epoch, +seed: U32, +order: List<&2, Nat>, +pool: List<&2, Music.Track>, +last_injected: Bool) -> Outcome:
  Outcome{QueuePick{index}, epoch, seed, order, pool, last_injected}

def rebuilt_pick.found(+found: Maybe<&2, +Sigma<Nat, _ => Queue.Epoch>>, +seed: U32, +order: List<&2, Nat>, +pool: List<&2, Music.Track>) -> Maybe<&2, Outcome>:
  match found:
    case Some{(index, next_epoch)}:
      Some{queue_outcome(index, next_epoch, Queue.random_next(seed), order, pool, False{})}
    case None{}:
      None{}

def rebuilt_pick(+seed: U32, +order: List<&2, Nat>, +last: Maybe<&2, Nat>, +pool: List<&2, Music.Track>) -> Maybe<&2, Outcome>:
  +epoch = fresh_epoch(seed, order, last)
  rebuilt_pick.found(pick_in_order(epoch, order), seed, order, pool)

def shuffle_pick_empty.pick(+has_remaining: Bool, +remaining: List<&2, Nat>, +count: Nat, +seed: U32, +repeat_all: Bool, +pool: List<&2, Music.Track>, +last: Maybe<&2, Nat>) -> Maybe<&2, Outcome>:
  match has_remaining:
    case True{}:
      rebuilt_pick(seed, remaining, last, pool)
    case False{}:
      match repeat_all:
        case True{}:
          rebuilt_pick(seed, Queue.ascending_remaining(count, []), last, pool)
        case False{}:
          None{}

def shuffle_pick_empty(+count: Nat, +played: List<&2, Played>, +seed: U32, +repeat_all: Bool, +pool: List<&2, Music.Track>, +last: Maybe<&2, Nat>) -> Maybe<&2, Outcome>:
  +remaining = Queue.ascending_remaining(count, played_indices(played))
  shuffle_pick_empty.pick(Bool.not(List.is_empty(&2, Nat, remaining)), remaining, count, seed, repeat_all, pool, last)

def shuffle_pick.found(+found: Maybe<&2, +Sigma<Nat, _ => Queue.Epoch>>, +count: Nat, +played: List<&2, Played>, +seed: U32, +order: List<&2, Nat>, +repeat_all: Bool, +pool: List<&2, Music.Track>) -> Maybe<&2, Outcome>:
  match found:
    case Some{(index, next_epoch)}:
      Some{queue_outcome(index, next_epoch, seed, order, pool, False{})}
    case None{}:
      shuffle_pick_empty(count, played, seed, repeat_all, pool, last_queue_index(played))

def shuffle_pick.go(+empty_order: Bool, +count: Nat, +played: List<&2, Played>, +epoch: Queue.Epoch, +seed: U32, +order: List<&2, Nat>, +repeat_all: Bool, +pool: List<&2, Music.Track>) -> Maybe<&2, Outcome>:
  match empty_order:
    case True{}:
      shuffle_pick_empty(count, played, seed, repeat_all, pool, last_queue_index(played))
    case False{}:
      shuffle_pick.found(pick_in_order(epoch, order), count, played, seed, order, repeat_all, pool)

def shuffle_pick(+count: Nat, +played: List<&2, Played>, +epoch: Queue.Epoch, +seed: U32, +order: List<&2, Nat>, +repeat_all: Bool, +pool: List<&2, Music.Track>) -> Maybe<&2, Outcome>:
  shuffle_pick.go(List.is_empty(&2, Nat, order), count, played, epoch, seed, order, repeat_all, pool)

def wrap_target.at(+past: Bool, +current: Nat) -> Nat:
  match past:
    case True{}:
      0n
    case False{}:
      1n+current

def wrap_target(+current: Nat, +count: Nat) -> Nat:
  wrap_target.at(Nat.is_le(count, 1n+current), current)

def off_pick.found(+found: Maybe<&2, Nat>, +epoch: Queue.Epoch, +seed: U32, +order: List<&2, Nat>, +pool: List<&2, Music.Track>) -> Maybe<&2, Outcome>:
  match found:
    case Some{index}:
      Some{queue_outcome(index, epoch, seed, order, pool, False{})}
    case None{}:
      None{}

def off_pick(+count: Nat, +current: Nat, +played: List<&2, Played>, +epoch: Queue.Epoch, +seed: U32, +order: List<&2, Nat>, +pool: List<&2, Music.Track>, +repeat_all: Bool) -> Maybe<&2, Outcome>:
  match repeat_all:
    case True{}:
      Some{Outcome{QueuePick{wrap_target(current, count)}, epoch, seed, order, pool, False{}}}
    case False{}:
      off_pick.found(Queue.next_unplayed_after(played_indices(played), 1n+current, count), epoch, seed, order, pool)

def queue_available(+count: Nat, +played: List<&2, Played>, +order: List<&2, Nat>, +repeat_all: Bool) -> Bool:
  +remaining = Queue.ascending_remaining(count, played_indices(played))
  repeat_all || Bool.not(List.is_empty(&2, Nat, order)) || Bool.not(List.is_empty(&2, Nat, remaining))

def with_seed(+found: Maybe<&2, Outcome>, +seed: U32) -> Maybe<&2, Outcome>:
  match found:
    case Some{Outcome{pick, epoch, _, order, pool, last_injected}}:
      Some{Outcome{pick, epoch, seed, order, pool, last_injected}}
    case None{}:
      None{}

def smart_coin.coin(+inject: Bool, +seed: U32, +drawn: U32, +count: Nat, +played: List<&2, Played>, +epoch: Queue.Epoch, +order: List<&2, Nat>, +pool: List<&2, Music.Track>, +repeat_all: Bool) -> Maybe<&2, Outcome>:
  match inject:
    case True{}:
      match pool:
        case track <> rest:
          Some{Outcome{InjectedPick{Library.track_id(track)}, epoch, Queue.random_next(drawn), order, rest, True{}}}
        case Nil{}:
          shuffle_pick(count, played, epoch, seed, order, repeat_all, pool)
    case False{}:
      with_seed(shuffle_pick(count, played, epoch, drawn, order, repeat_all, pool), drawn)

def smart_coin(+count: Nat, +played: List<&2, Played>, +epoch: Queue.Epoch, +seed: U32, +order: List<&2, Nat>, +pool: List<&2, Music.Track>, +repeat_all: Bool) -> Maybe<&2, Outcome>:
  +drawn = Queue.random_next(seed)
  smart_coin.coin(U32.is_le(U32.mod(seed, 5), 1), seed, drawn, count, played, epoch, order, pool, repeat_all)

def smart_pick.go(+skip_coin: Bool, +count: Nat, +played: List<&2, Played>, +epoch: Queue.Epoch, +seed: U32, +order: List<&2, Nat>, +pool: List<&2, Music.Track>, +repeat_all: Bool) -> Maybe<&2, Outcome>:
  match skip_coin:
    case True{}:
      shuffle_pick(count, played, epoch, seed, order, repeat_all, pool)
    case False{}:
      smart_coin(count, played, epoch, seed, order, pool, repeat_all)

def smart_pick(+count: Nat, +played: List<&2, Played>, +epoch: Queue.Epoch, +seed: U32, +order: List<&2, Nat>, +pool: List<&2, Music.Track>, +last_injected: Bool, +repeat_all: Bool) -> Maybe<&2, Outcome>:
  +available = queue_available(count, played, order, repeat_all)
  +skip_coin = last_injected || List.is_empty(&2, Music.Track, pool) || Bool.not(available)
  smart_pick.go(skip_coin, count, played, epoch, seed, order, pool, repeat_all)

def match_repeat_all(+repeat: Playback.Repeat) -> Bool:
  match repeat:
    case Playback.All{}:
      True{}
    case _:
      False{}

def pick_next.go(+empty: Bool, +mode: Playback.ShuffleMode, +repeat: Playback.Repeat, +count: Nat, +current: Nat, +played: List<&2, Played>, +epoch: Queue.Epoch, +seed: U32, +order: List<&2, Nat>, +pool: List<&2, Music.Track>, +last_injected: Bool) -> Maybe<&2, Outcome>:
  match empty:
    case True{}:
      None{}
    case False{}:
      match mode:
        case Playback.ShuffleOff{}:
          off_pick(count, current, played, epoch, seed, order, pool, match_repeat_all(repeat))
        case Playback.Shuffle{}:
          shuffle_pick(count, played, epoch, seed, order, match_repeat_all(repeat), pool)
        case Playback.Smart{}:
          smart_pick(count, played, epoch, seed, order, pool, last_injected, match_repeat_all(repeat))

def pick_next(+mode: Playback.ShuffleMode, +repeat: Playback.Repeat, +count: Nat, +current: Nat, +played: List<&2, Played>, +epoch: Queue.Epoch, +seed: U32, +order: List<&2, Nat>, +pool: List<&2, Music.Track>, +last_injected: Bool) -> Maybe<&2, Outcome>:
  pick_next.go(Nat.is_eq(count, 0n), mode, repeat, count, current, played, epoch, seed, order, pool, last_injected)

def drop_last(+played: List<&2, Played>) -> List<&2, Played>:
  match played:
    case Nil{}:
      []
    case head <> Nil{}:
      []
    case head <> tail:
      head <> drop_last(tail)

def last_from(+played: List<&2, Played>, +found: Maybe<&2, Played>) -> Maybe<&2, Played>:
  match played:
    case Nil{}:
      found
    case entry <> rest:
      last_from(rest, Some{entry})

def previous_step.found(+target: Maybe<&2, Played>, +popped: List<&2, Played>) -> Maybe<&2, +Sigma<Played, _ => List<&2, Played>>>:
  match target:
    case Some{entry}:
      Some{(entry, popped)}
    case None{}:
      None{}

def previous_step(+played: List<&2, Played>) -> Maybe<&2, +Sigma<Played, _ => List<&2, Played>>>:
  +popped = drop_last(played)
  previous_step.found(last_from(popped, None{}), popped)

def same_injected(+entry: Played, +track: Music.Track) -> Bool:
  match entry:
    case InjectedPlayed{heard, _, _}:
      Library.same_id(Library.track_id(heard), Library.track_id(track))
    case _:
      False{}
