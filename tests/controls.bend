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
    case Controls.Queue{[Music.Track{Music.TrackId{first}, _, _, _, _, _}, Music.Track{Music.TrackId{second}, _, _, _, _, _}], index}:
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
    IO.print("Playback control tests passed.")
