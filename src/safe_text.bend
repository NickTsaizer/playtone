import Base

def printable_code(+code: U32) -> Bool:
  U32.is_ge(code, 32) && (U32.is_lt(code, 127) || U32.is_ge(code, 160))

def has_no_controls(s: String) -> Bool:
  match s:
    case SNil{}:
      True{}
    case SCon{c, rest}:
      printable_code(Char.to_u32(c)) && has_no_controls(rest)

def safe_character(allowed: Bool, c: Char) -> Char:
  match allowed:
    case True{}:
      c
    case False{}:
      ' '

def sanitize(s: String) -> String:
  match s:
    case SNil{}:
      SNil{}
    case SCon{+c, rest}:
      SCon{safe_character(printable_code(Char.to_u32(c)), c), sanitize(rest)}
