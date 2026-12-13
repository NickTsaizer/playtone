import Base

type Value is Data:
  Object{fields: List<&2, Field>}
  Array{items: List<&2, Value>}
  JsonText{text: String}
  Number{unsigned: Maybe<&2, U32>}
  Boolean{}
  Scalar{}

type Field is Data:
  Field{key: String, value: Value}

type Character is Data:
  NextChar{value: Char, rest: String}
  EndQuote{rest: String}
  InvalidChar{}

type Quoted is Data:
  Quoted{text: String, rest: String}
  BadString{}

type Frame is Data:
  Member{key: String, previous: List<&2, Field>}
  Element{previous: List<&2, Value>}

type Job is Data:
  ReadValue{rest: String, stack: List<&2, Frame>}
  ReadKey{rest: String, fields: List<&2, Field>, stack: List<&2, Frame>}
  ReadResult{value: Value, rest: String, stack: List<&2, Frame>}
  BadJson{}

type Digits is Data:
  Digit{rest: String}
  DigitEnd{rest: String}

def in_range(+value: U32, lo: U32, hi: U32) -> Bool:
  U32.is_ge(value, lo) && U32.is_le(value, hi)

def hex_digit(decimal: Bool, upper: Bool, lower: Bool, x: U32) -> U32:
  match decimal upper lower:
    case True{} _ _:
      (x - 48 : U32)
    case _ True{} _:
      (x - 55 : U32)
    case _ _ True{}:
      (x - 87 : U32)
    case _ _ _:
      16

def hex_code(+x: U32) -> U32:
  hex_digit(in_range(x, 48, 57), in_range(x, 65, 70), in_range(x, 97, 102), x)

def hex(c: Char) -> U32:
  hex_code(Char.to_u32(c))

def hex_if(valid: Bool, value: U32) -> Maybe<&2, U32>:
  match valid:
    case True{}:
      Some{value}
    case False{}:
      None{}

def hex_value(+a: U32, +b: U32, +c: U32, +d: U32) -> Maybe<&2, U32>:
  hex_if(U32.is_le(a, 15) && U32.is_le(b, 15) && U32.is_le(c, 15) && U32.is_le(d, 15), (4096 * a + 256 * b + 16 * c + d : U32))

def accept_char(valid: Bool, c: Char, rest: String) -> Character:
  match valid:
    case True{}:
      NextChar{c, rest}
    case False{}:
      InvalidChar{}

def low_surrogate(low: Maybe<&2, U32>, high: U32, rest: String) -> Character:
  match low:
    case Some{+value}:
      accept_char(in_range(value, 56320, 57343), Char.from_u32((65536 + 1024 * (high - 55296) + value - 56320 : U32)), rest)
    case None{}:
      InvalidChar{}

def surrogate(s: String, high: U32) -> Character:
  match s:
    case SCon{'\\', SCon{'u', SCon{a, SCon{b, SCon{c, SCon{d, rest}}}}}}:
      low_surrogate(hex_value(hex(a), hex(b), hex(c), hex(d)), high, rest)
    case _:
      InvalidChar{}

def unicode_kind(single: Bool, high: Bool, value: U32, rest: String) -> Character:
  match single high:
    case True{} _:
      NextChar{Char.from_u32(value), rest}
    case False{} True{}:
      surrogate(rest, value)
    case _ _:
      InvalidChar{}

def unicode(code: Maybe<&2, U32>, rest: String) -> Character:
  match code:
    case Some{+value}:
      unicode_kind(Bool.not(in_range(value, 55296, 57343)), in_range(value, 55296, 56319), value, rest)
    case None{}:
      InvalidChar{}

def escape(c: Char, rest: String) -> Character:
  match c:
    case '"':
      NextChar{'"', rest}
    case '\\':
      NextChar{'\\', rest}
    case '/':
      NextChar{'/', rest}
    case 'b':
      NextChar{Char.from_u32(8), rest}
    case 'f':
      NextChar{Char.from_u32(12), rest}
    case 'n':
      NextChar{'\n', rest}
    case 'r':
      NextChar{'\r', rest}
    case 't':
      NextChar{'\t', rest}
    case _:
      InvalidChar{}

def next_char(s: String) -> Character:
  match s:
    case SCon{'"', rest}:
      EndQuote{rest}
    case SCon{'\\', SCon{'u', SCon{a, SCon{b, SCon{c, SCon{d, rest}}}}}}:
      unicode(hex_value(hex(a), hex(b), hex(c), hex(d)), rest)
    case SCon{'\\', SCon{c, rest}}:
      escape(c, rest)
    case SCon{'\\', SNil{}}:
      InvalidChar{}
    case SCon{+c, rest}:
      accept_char(U32.is_ge(Char.to_u32(c), 32), c, rest)
    case SNil{}:
      InvalidChar{}

def quoted(fuel: Nat, cursor: Character, acc: String) -> Quoted:
  match fuel cursor:
    case _ EndQuote{rest}:
      Quoted{String.reverse(acc), rest}
    case 1n+next NextChar{c, rest}:
      quoted(next, next_char(rest), SCon{c, acc})
    case _ _:
      BadString{}

def digit(c: Char) -> Bool:
  in_range(Char.to_u32(c), 48, 57)

def classify_digit(valid: Bool, c: Char, rest: String) -> Digits:
  match valid:
    case True{}:
      Digit{rest}
    case False{}:
      DigitEnd{SCon{c, rest}}

def next_digit(s: String) -> Digits:
  match s:
    case SCon{+c, rest}:
      classify_digit(digit(c), c, rest)
    case SNil{}:
      DigitEnd{SNil{}}

def digits(fuel: Nat, cursor: Digits) -> Maybe<&2, String>:
  match fuel cursor:
    case _ DigitEnd{rest}:
      Some{rest}
    case 1n+next Digit{rest}:
      digits(next, next_digit(rest))
    case 0n Digit{_}:
      None{}

def require_digit(cursor: Digits) -> Maybe<&2, String>:
  match cursor:
    case Digit{rest}:
      digits(255n, next_digit(rest))
    case DigitEnd{_}:
      None{}

def one_digit(s: String) -> Maybe<&2, String>:
  require_digit(next_digit(s))

def exponent_digits(s: String) -> Maybe<&2, String>:
  match s:
    case SCon{'+', rest}:
      one_digit(rest)
    case SCon{'-', rest}:
      one_digit(rest)
    case other:
      one_digit(other)

def exponent(s: String) -> Maybe<&2, String>:
  match s:
    case SCon{'e', rest}:
      exponent_digits(rest)
    case SCon{'E', rest}:
      exponent_digits(rest)
    case other:
      Some{other}

def exponent_if(s: Maybe<&2, String>) -> Maybe<&2, String>:
  match s:
    case Some{rest}:
      exponent(rest)
    case None{}:
      None{}

def fraction(s: Maybe<&2, String>) -> Maybe<&2, String>:
  match s:
    case Some{SCon{'.', rest}}:
      exponent_if(one_digit(rest))
    case Some{rest}:
      exponent(rest)
    case None{}:
      None{}

def integer(s: String) -> Maybe<&2, String>:
  match s:
    case SCon{'0', rest}:
      Some{rest}
    case other:
      one_digit(other)

def unsigned_number(fuel: Nat, s: String, +reversed: String) -> Maybe<&2, U32>:
  match fuel s:
    case _ SCon{'.', _}:
      None{}
    case _ SCon{'e', _}:
      None{}
    case _ SCon{'E', _}:
      None{}
    case 1n+left SCon{+c, rest}:
      Bool.pick(Maybe<&2, U32>, digit(c), unsigned_number(left, rest, SCon{c, reversed}), U32.read(String.reverse(reversed)))
    case 0n SCon{c, _}:
      Bool.pick(Maybe<&2, U32>, digit(c), None{}, U32.read(String.reverse(reversed)))
    case _ SNil{}:
      U32.read(String.reverse(reversed))

def number(s: Maybe<&2, String>, unsigned: Maybe<&2, U32>, stack: List<&2, Frame>) -> Job:
  match s:
    case Some{rest}:
      ReadResult{Number{unsigned}, rest, stack}
    case None{}:
      BadJson{}

def literal_if(valid: Bool, rest: String, stack: List<&2, Frame>, item: Value) -> Job:
  match valid:
    case True{}:
      ReadResult{item, rest, stack}
    case False{}:
      BadJson{}

def literal(+s: String, +what: String, stack: List<&2, Frame>, item: Value) -> Job:
  literal_if(String.starts_with(s, what), String.drop(s, String.length(what)), stack, item)

def text_value(q: Quoted, stack: List<&2, Frame>) -> Job:
  match q:
    case Quoted{value, rest}:
      ReadResult{JsonText{value}, rest, stack}
    case BadString{}:
      BadJson{}

def object_first(s: String, stack: List<&2, Frame>) -> Job:
  match s:
    case SCon{'}', rest}:
      ReadResult{Object{[]}, rest, stack}
    case other:
      ReadKey{other, [], stack}

def array_first(s: String, stack: List<&2, Frame>) -> Job:
  match s:
    case SCon{']', rest}:
      ReadResult{Array{[]}, rest, stack}
    case other:
      ReadValue{other, Element{[]} <> stack}

def value(s: String, stack: List<&2, Frame>) -> Job:
  match s:
    case SCon{'"', rest}:
      text_value(quoted(65536n, next_char(rest), ""), stack)
    case SCon{'{', rest}:
      object_first(String.trim_start(rest), stack)
    case SCon{'[', rest}:
      array_first(String.trim_start(rest), stack)
    case SCon{'t', rest}:
      literal(rest, "rue", stack, Boolean{})
    case SCon{'f', rest}:
      literal(rest, "alse", stack, Boolean{})
    case SCon{'n', rest}:
      literal(rest, "ull", stack, Scalar{})
    case SCon{'-', rest}:
      number(fraction(integer(rest)), None{}, stack)
    case +other:
      number(fraction(integer(other)), unsigned_number(10n, other, ""), stack)

def colon(s: String, key: String, fields: List<&2, Field>, stack: List<&2, Frame>) -> Job:
  match s:
    case SCon{':', rest}:
      ReadValue{rest, Member{key, fields} <> stack}
    case _:
      BadJson{}

def key_colon(q: Quoted, fields: List<&2, Field>, stack: List<&2, Frame>) -> Job:
  match q:
    case Quoted{key, rest}:
      colon(String.trim_start(rest), key, fields, stack)
    case BadString{}:
      BadJson{}

def key(s: String, fields: List<&2, Field>, stack: List<&2, Frame>) -> Job:
  match s:
    case SCon{'"', rest}:
      key_colon(quoted(65536n, next_char(rest), ""), fields, stack)
    case _:
      BadJson{}

def member_end(s: String, fields: List<&2, Field>, stack: List<&2, Frame>) -> Job:
  match s:
    case SCon{'}', rest}:
      ReadResult{Object{List.reverse(&2, Field, fields)}, rest, stack}
    case SCon{',', rest}:
      ReadKey{rest, fields, stack}
    case _:
      BadJson{}

def element_end(s: String, items: List<&2, Value>, stack: List<&2, Frame>) -> Job:
  match s:
    case SCon{']', rest}:
      ReadResult{Array{List.reverse(&2, Value, items)}, rest, stack}
    case SCon{',', rest}:
      ReadValue{rest, Element{items} <> stack}
    case _:
      BadJson{}

def collect(stack: List<&2, Frame>, item: Value, rest: String) -> Job:
  match stack:
    case Nil{}:
      BadJson{}
    case Member{key, fields} <> parent:
      member_end(rest, Field{key, item} <> fields, parent)
    case Element{items} <> parent:
      element_end(rest, item <> items, parent)

def parse_loop(fuel: Nat, job: Job) -> Maybe<&2, Value>:
  match fuel job:
    case 1n+next ReadValue{rest, stack}:
      parse_loop(next, value(String.trim_start(rest), stack))
    case 1n+next ReadKey{rest, fields, stack}:
      parse_loop(next, key(String.trim_start(rest), fields, stack))
    case _ ReadResult{item, SNil{}, Nil{}}:
      Some{item}
    case 1n+next ReadResult{item, rest, parent <> stack}:
      parse_loop(next, collect(parent <> stack, item, String.trim_start(rest)))
    case _ _:
      None{}

def parse(s: String) -> Maybe<&2, Value>:
  parse_loop(1000000n, ReadValue{String.trim_end(s), []})

def field_if(equal: Bool, item: Value) -> Maybe<&2, Value>:
  match equal:
    case True{}:
      Some{item}
    case False{}:
      None{}

def find(fields: List<&2, Field>, found: Maybe<&2, Value>, +key: String) -> Value:
  match fields found:
    case _ Some{item}:
      item
    case Nil{} None{}:
      Scalar{}
    case Field{name, item} <> rest None{}:
      find(rest, field_if(String.eq(name, key), item), key)

def field(item: Value, key: String) -> Value:
  match item:
    case Object{fields}:
      find(fields, None{}, key)
    case _:
      Scalar{}

def path(keys: List<&2, String>, item: Value) -> Value:
  match keys:
    case Nil{}:
      item
    case key <> rest:
      path(rest, field(item, key))

def items(value: Value) -> List<&2, Value>:
  match value:
    case Array{list}:
      list
    case _:
      []

def text(value: Value) -> String:
  match value:
    case JsonText{s}:
      s
    case _:
      ""

def encode_hex_digit(+n: U32) -> Char:
  Char.from_u32(Bool.pick(U32, U32.is_lt(n, 10), U32.add(n, 48), U32.add(n, 87)))

def quoted_char(printable: Bool, exact: Bool, +c: Char, tail: String) -> String:
  match printable exact:
    case True{} _:
      SCon{c, tail}
    case False{} False{}:
      SCon{' ', tail}
    case False{} True{}:
      +code = Char.to_u32(c)
      "\\u00" ++ SCon{encode_hex_digit(U32.div(code, 16)), SCon{encode_hex_digit(U32.mod(code, 16)), tail}}

def quote_chars(s: String, +exact: Bool) -> String:
  match s:
    case SNil{}:
      "\""
    case SCon{'"', rest}:
      "\\\"" ++ quote_chars(rest, exact)
    case SCon{'\\', rest}:
      "\\\\" ++ quote_chars(rest, exact)
    case SCon{+c, rest}:
      quoted_char(U32.is_ge(Char.to_u32(c), 32), exact, c, quote_chars(rest, exact))

def quote(s: String) -> String:
  SCon{'"', quote_chars(s, False{})}

def quote_exact(s: String) -> String:
  SCon{'"', quote_chars(s, True{})}
