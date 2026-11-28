import Base

def number(ok: Bool, text: String) -> Maybe<&2, U32>:
  match ok:
    case True{}:
      U32.read(text)
    case False{}:
      None{}

def segment(+text: String, max_digits: Nat) -> Maybe<&2, U32>:
  number(Nat.is_le(String.length(text), max_digits), text)

def seconds_if(valid: Bool, value: U32) -> Maybe<&2, U32>:
  match valid:
    case True{}:
      Some{value}
    case False{}:
      None{}

def clock_field(+text: String) -> Maybe<&2, U32>:
  do Maybe<&2, U32>:
    +n : U32 <- number(Nat.is_eq(String.length(text), 2n), text)
    seconds_if(U32.is_lt(n, 60), n)

def fields(parts: List<&2, String>) -> Maybe<&2, U32>:
  match parts:
    case minutes <> seconds <> Nil{}:
      do Maybe<&2, U32>:
        m : U32 <- segment(minutes, 5n)
        s : U32 <- clock_field(seconds)
        return (60 * m + s : U32)
    case hours <> minutes <> seconds <> Nil{}:
      do Maybe<&2, U32>:
        h : U32 <- segment(hours, 3n)
        m : U32 <- clock_field(minutes)
        s : U32 <- clock_field(seconds)
        return (3600 * h + 60 * m + s : U32)
    case _:
      None{}

def parse(text: String) -> Maybe<&2, U32>:
  fields(String.split(String.trim(text), ':'))

def pad(single_digit: Bool, value: String) -> String:
  match single_digit:
    case True{}:
      "0" ++ value
    case False{}:
      value

def two(+n: U32) -> String:
  pad(U32.is_lt(n, 10), U32.show(n))

def format_parts(hours: U32, minutes: U32, seconds: U32) -> String:
  match hours:
    case 0:
      U32.show(minutes) ++ ":" ++ two(seconds)
    case h:
      U32.show(h) ++ ":" ++ two(minutes) ++ ":" ++ two(seconds)

def format(+seconds: U32) -> String:
  format_parts((seconds / 3600 : U32), ((seconds / 60) % 60 : U32), (seconds % 60 : U32))
