import Base

def count() -> Nat:
  5n

def delay_step() -> U32:
  80

def http_retry(+status: U32) -> Bool:
  U32.is_eq(status, 408) || U32.is_eq(status, 429) || U32.is_eq(status, 500) ||
    U32.is_eq(status, 502) || U32.is_eq(status, 503) || U32.is_eq(status, 504)
