import Base
import ./audio.bend as Sink

def threshold() -> U32:
  U32.mul(Sink.rate(), 10)

def limit() -> U32:
  U32.add(threshold(), 1)

def total(+prior: U32, frames: U32) -> U32:
  U32.add(prior, U32.min(frames, U32.sub(limit(), prior)))

def qualifies(frames: U32) -> Bool:
  U32.is_lt(threshold(), frames)

def retention() -> U32:
  604800
