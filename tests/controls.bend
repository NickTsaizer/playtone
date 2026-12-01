import Base
import ../src/controls.bend as Controls
import ../src/catalog.bend as Catalog
import ../src/ytmusic.bend as Music

def expect(condition: Bool, message: String) -> IO(Unit):
  match condition:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def same(+actual: String, +wanted: String) -> IO(Unit):
  expect(String.eq(actual, wanted), "Expected \"" ++ wanted ++ "\" but got \"" ++ actual ++ "\".")

def same_u32(+actual: U32, +wanted: U32) -> IO(Unit):
  expect(U32.is_eq(actual, wanted), "Expected " ++ U32.show(wanted) ++ " but got " ++ U32.show(actual) ++ ".")

def same_nat(actual: Nat, wanted: Nat) -> IO(Unit):
  expect(Nat.is_eq(actual, wanted), "Nat mismatch.")

def verify_volume() -> IO(Unit):
  do IO<Unit>:
    same_u32(Controls.level(120), 100)
    same_u32(Controls.louder(98), 100)
    same_u32(Controls.quieter(0), 0)
    same_u32(Controls.quieter(2), 0)
    expect(Bool.not(Controls.audible(0)), "Volume 0 must be silent.")
    expect(Controls.audible(5), "Volume 5 must be audible.")

def verify_scaling() -> IO(Unit):
  do IO<Unit>:
    same_nat(List.length(&2, F32, Controls.apply_volume(0, [(0.5 : F32), (0.25 : F32)])), 2n)
    same_nat(List.length(&2, F32, Controls.apply_volume(0, [(0.5 : F32)])), 1n)
    same_nat(List.length(&2, F32, Controls.apply_volume(100, [])), 0n)

def scaled_at(samples: List<&2, F32>) -> F32:
  match samples:
    case head <> _:
      head
    case Nil{}:
      (0.0 : F32)

def verify_gain() -> IO(Unit):
  do IO<Unit>:
    expect(F32.is_eq(scaled_at(Controls.apply_volume(50, [(1.0 : F32)])), (0.5 : F32)), "Half volume did not halve the sample.")
    expect(F32.is_eq(scaled_at(Controls.apply_volume(100, [(0.25 : F32)])), (0.25 : F32)), "Full volume changed the sample.")
    expect(F32.is_eq(scaled_at(Controls.apply_volume(0, [(0.25 : F32)])), (0.0 : F32)), "Muted volume did not silence the sample.")

def verify_bar() -> IO(Unit):
  do IO<Unit>:
    same_u32(Controls.filled(512, 2000000000, Some{4000000000}), 256)
    same_u32(Controls.slider_value(0n, 8n, 100), 0)
    same_u32(Controls.slider_value(3n, 8n, 100), 43)
    same_u32(Controls.slider_value(7n, 8n, 100), 100)
    same_u32(Controls.slider_value(99n, 8n, 100), 100)
    same_u32(Controls.slider_value(1n, 1n, 100), 0)
    same_u32(Controls.seek_slider(93n, 94n, Some{4000000000}), 3999999999)

def verify_clock() -> IO(Unit):
  do IO<Unit>:
    same(Controls.clock(None{}), "--:--")
    same(Controls.clock(Some{65000}), "1:05")
    same(Controls.clock(Some{0}), "0:00")
    same(Controls.clock(Some{3600000}), "1:00:00")

def verify_elapsed() -> IO(Unit):
  do IO<Unit>:
    same_u32(Controls.frames_ms(48000), 1000)
    same_u32(Controls.frames_ms(172800000), 3600000)
    same_u32(Controls.seek(True{}, 1200, Some{6100}), 6099)
    same_u32(Controls.seek(False{}, 1200, None{}), 0)
    same_u32(Controls.elapsed(5000, 48000), 6000)
    same_u32(Controls.within(Some{30000}, 41000), 30000)
    same_u32(Controls.within(None{}, 41000), 41000)

def verify_neighbours() -> IO(Unit):
  do IO<Unit>:
    same_nat(Controls.step_target(1n, 3n, True{}, 0), 2n)
    same_nat(Controls.step_target(2n, 3n, True{}, 0), 2n)
    same_nat(Controls.step_target(1n, 3n, False{}, 0), 0n)
    same_nat(Controls.step_target(1n, 3n, False{}, 3000), 1n)
    same_nat(Controls.step_target(0n, 1n, True{}, 0), 0n)

def check_capture(queue: Controls.Queue) -> IO(Unit):
  match queue:
    case Controls.Queue{[Controls.QueueEntry{Music.Track{Music.TrackId{first}, _, _, _, _, _}, _, _}, Controls.QueueEntry{Music.Track{Music.TrackId{second}, _, _, _, _, _}, _, _}], index}:
      do IO<Unit>:
        same(first, "ABCDEFGHIJK")
        same(second, "LMNOPQRSTUV")
        same_nat(index, 1n)
    case _:
      IO.die(Unit, 1, "Captured queue lost or reordered songs.")

def verify_capture() -> IO(Unit):
  check_capture(Controls.capture([
    Catalog.Artist{Catalog.ArtistId{"fixture"}, "Artist", "", None{}},
    Catalog.Song{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "First", "", None{}, None{}, None{}}},
    Catalog.Playlist{Catalog.PlaylistId{"fixture"}, "Playlist", "", None{}},
    Catalog.Song{Music.Track{Music.TrackId{"LMNOPQRSTUV"}, "Second", "", None{}, None{}, None{}}}], 3n))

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

def entry_indices(items: List<&2, Controls.QueueEntry>) -> List<&2, U32>:
  match items:
    case Nil{}:
      []
    case Controls.QueueEntry{_, original, _} <> rest:
      original <> entry_indices(rest)

def entries_mode(items: List<&2, Controls.QueueEntry>, expected: Bool) -> Bool:
  match items:
    case Nil{}:
      True{}
    case Controls.QueueEntry{_, _, True{}} <> rest:
      match expected:
        case True{}:
          entries_mode(rest, expected)
        case False{}:
          False{}
    case Controls.QueueEntry{_, _, False{}} <> rest:
      match expected:
        case True{}:
          False{}
        case False{}:
          entries_mode(rest, expected)

def verify_shuffle_state(+queue: Controls.Queue) -> IO(Unit):
  match queue:
    case Controls.Queue{+items, current}:
      do IO<Unit>:
        same_nat(current, 1n)
        expect(entries_mode(items, True{}), "Shuffle did not mark the queue as shuffled.")
        expect(identity_order(List.sort(U32, U32.is_le, entry_indices(items))), "Shuffle changed, duplicated, or lost queue indices.")
        check_current_track(Controls.queue_current(queue))
    case _:
      IO.die(Unit, 1, "Shuffle did not enter the enabled state.")

def verify_unshuffled_state(queue: Controls.Queue) -> IO(Unit):
  match queue:
    case Controls.Queue{+items, current}:
      do IO<Unit>:
        same_nat(current, 1n)
        expect(entries_mode(items, False{}), "Shuffle did not clear the queue's shuffled state.")
        expect(identity_order(entry_indices(items)), "Disabling Shuffle did not restore the original pending order.")
    case _:
      IO.die(Unit, 1, "Shuffle did not enter the disabled state.")

def verify_shuffle() -> IO(Unit):
  do IO<Unit>:
    +queue : Controls.Queue = Controls.capture([
      Catalog.Song{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "One", "", None{}, None{}, None{}}},
      Catalog.Song{Music.Track{Music.TrackId{"LMNOPQRSTUV"}, "Two", "", None{}, None{}, None{}}},
      Catalog.Song{Music.Track{Music.TrackId{"12345678901"}, "Three", "", None{}, None{}, None{}}},
      Catalog.Song{Music.Track{Music.TrackId{"23456789012"}, "Four", "", None{}, None{}, None{}}},
      Catalog.Song{Music.Track{Music.TrackId{"34567890123"}, "Five", "", None{}, None{}, None{}}}], 1n)
    +shuffled : Controls.Queue = Controls.toggle_shuffle(queue, 123456)
    verify_shuffle_state(shuffled)
    verify_unshuffled_state(Controls.toggle_shuffle(shuffled, 654321))

def verify_shuffle_edges() -> IO(Unit):
  do IO<Unit>:
    +empty : Controls.Queue = Controls.Queue{[], 0n}
    +empty_shuffled : Controls.Queue = Controls.toggle_shuffle(empty, 17)
    expect(Bool.not(Controls.queue_shuffled(empty_shuffled)), "An empty queue must not enable Shuffle.")
    +single : Controls.Queue = Controls.capture([Catalog.Song{Music.Track{Music.TrackId{"LMNOPQRSTUV"}, "Only", "", None{}, None{}, None{}}}], 0n)
    +single_shuffled : Controls.Queue = Controls.toggle_shuffle(single, 23)
    expect(Controls.queue_shuffled(single_shuffled), "A single-track queue should retain the Shuffle state.")
    check_current_track(Controls.queue_current(single_shuffled))
    +single_restored : Controls.Queue = Controls.toggle_shuffle(single_shuffled, 29)
    expect(Bool.not(Controls.queue_shuffled(single_restored)), "A single-track queue should disable Shuffle cleanly.")
    check_current_track(Controls.queue_current(single_restored))

def main() -> IO(Unit):
  do IO<Unit>:
    verify_volume()
    verify_scaling()
    verify_gain()
    verify_bar()
    verify_clock()
    verify_elapsed()
    verify_neighbours()
    verify_capture()
    verify_shuffle()
    verify_shuffle_edges()
    IO.print("Playback control tests passed.")
