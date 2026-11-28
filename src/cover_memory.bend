import Base
import ./artwork.bend as Art

def spec_of(cover: Art.CachedCover) -> Art.Spec:
  match cover:
    case Art.CachedCover{spec, _}:
      spec

def keep_prefix(head: Art.CachedCover, result: Maybe<&2, +Sigma<Art.CachedCover, _ => Art.Cache()>>) -> Maybe<&2, +Sigma<Art.CachedCover, _ => Art.Cache()>>:
  match result:
    case None{}:
      None{}
    case Some{(found, rest)}:
      Some{(found, head <> rest)}

# The list is ordered from most to least recently used. Remove only the
# matching entry; misses leave the original list untouched.
def take_cover(+spec: Art.Spec, cache: Art.Cache()) -> Maybe<&2, +Sigma<Art.CachedCover, _ => Art.Cache()>>:
  match cache:
    case Nil{}:
      None{}
    case +head <> +rest:
      Bool.pick(Maybe<&2, +Sigma<Art.CachedCover, _ => Art.Cache()>>, Art.same_spec(spec, spec_of(head)), Some{(head, rest)}, keep_prefix(head, take_cover(spec, rest)))

def touch(found: Maybe<&2, +Sigma<Art.CachedCover, _ => Art.Cache()>>, cache: Art.Cache()) -> +Sigma<Maybe<&2, Art.CachedCover>, _ => Art.Cache()>:
  match found:
    case Some{(+cover, rest)}:
      (Some{cover}, cover <> rest)
    case None{}:
      (None{}, cache)

def use(+cache: Art.Cache(), wanted: Maybe<&2, Art.Spec>) -> +Sigma<Maybe<&2, Art.CachedCover>, _ => Art.Cache()>:
  match wanted:
    case None{}:
      (None{}, cache)
    case Some{spec}:
      touch(take_cover(spec, cache), cache)

def trim(cache: Art.Cache(), count: Nat, +budget: U32) -> Art.Cache():
  match cache count:
    case Art.CachedCover{spec, (+bytes, pixels)} <> rest 1n+left:
      Bool.pick(Art.Cache(), U32.is_le(bytes, budget), Art.CachedCover{spec, (bytes, pixels)} <> trim(rest, left, U32.sub(budget, bytes)), [])
    case _ _:
      []

def budget() -> U32:
  6291456

def admit(fits: Bool, +cache: Art.Cache(), spec: Art.Spec, data: Art.Encoded()) -> Art.Cache():
  match fits:
    case True{}:
      # One worker produces covers only on a miss, so this key is not resident.
      trim(Art.CachedCover{spec, data} <> cache, 16n, budget())
    case False{}:
      cache

def remember(cache: Art.Cache(), spec: Art.Spec, +data: Art.Encoded()) -> Art.Cache():
  (bytes, _) = data
  admit(U32.is_le(bytes, budget()), cache, spec, data)
