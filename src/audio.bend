import Base

def rate() -> U32:
  48000

# Bend's runtime audio ring holds 4096 frames and silently drops writes past
# its room, so high_water must stay below 4096; see the paced stream test.
def high_water() -> U32:
  3840

def low_water() -> U32:
  2880

def poll_ms() -> U32:
  5

def refill_if(due: Bool, remaining: U32, queued: U32) -> U32:
  match due:
    case True{}:
      U32.min(remaining, (high_water() - queued : U32))
    case False{}:
      0

def refill_frames(remaining: U32, +queued: U32) -> U32:
  refill_if(U32.is_le(queued, low_water()), remaining, queued)
