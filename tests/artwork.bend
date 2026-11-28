import Base
import ../src/artwork.bend as Art
import ../src/cover_memory.bend as Memory

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, label)

def spec(width: U32) -> Art.Spec:
  Art.Spec{Art.Source{"ABCDEFGHIJK", "https://i.ytimg.com/fixture.png"}, 1000, width, 280, 28n, 14n, 0, 0}

def filled(count: Nat) -> Art.Cache():
  match count:
    case 0n:
      []
    case 1n+left:
      +previous = left
      Memory.remember(filled(previous), spec(U32.from_nat(1n+previous)), (6, "pixels"))

def found(result: +Sigma<Maybe<&2, Art.CachedCover>, _ => Art.Cache()>) -> Bool:
  match result:
    case (Some{Art.CachedCover{_, (_, "pixels")}}, _):
      True{}
    case _:
      False{}

def hit(cache: Art.Cache(), key: Art.Spec) -> Bool:
  found(Memory.use(cache, Some{key}))

def touched(res: +Sigma<Maybe<&2, Art.CachedCover>, _ => Art.Cache()>) -> Art.Cache():
  (cover, cache) = res
  cache

def main() -> IO(Unit):
  do IO<Unit>:
    +full : Art.Cache() = filled(16n)
    expect(hit(full, spec(1)), "Cache did not retain 16 covers.")
    expect(Bool.not(hit(full, spec(17))), "Cache hit reused the wrong pixel geometry.")
    +reordered : Art.Cache() = touched(Memory.use(full, Some{spec(1)}))
    +added : Art.Cache() = Memory.remember(reordered, spec(17), (6, "pixels"))
    expect(hit(added, spec(1)) && hit(added, spec(17)) && Bool.not(hit(added, spec(2))), "Adding cover 17 did not evict the least recently used cover.")

    +one : Art.Cache() = Memory.remember([], spec(1), (4194304, "pixels"))
    +two : Art.Cache() = Memory.remember(one, spec(2), (2097152, "pixels"))
    expect(hit(two, spec(1)) && hit(two, spec(2)), "Cache did not retain payloads exactly at the byte budget.")
    +over : Art.Cache() = Memory.remember(two, spec(3), (1, "pixels"))
    expect(hit(over, spec(2)) && hit(over, spec(3)) && Bool.not(hit(over, spec(1))), "Cache did not drop the least recently used bytes to fit the budget.")
    +too_large : Art.Cache() = Memory.remember(two, spec(4), (6291457, "pixels"))
    expect(hit(too_large, spec(1)) && hit(too_large, spec(2)) && Bool.not(hit(too_large, spec(4))), "A cover larger than the budget displaced usable covers.")
    IO.print("Artwork cache tests passed.")
