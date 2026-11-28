import Base
import ./color.bend as Color

type Reply is Data:
  Report{slot: U32, rgb: Color.Rgb}
  DefaultReport{rgb: Color.Rgb}
  PointerReport{supported: Bool}

type OscState is Data:
  Payload{reversed: String, remaining: Nat}
  EscapeInOsc{reversed: String, remaining: Nat}

type OscStep is Data:
  More{state: OscState}
  End{reply: Maybe<&2, Reply>}

type Frame is Data:
  Ground{}
  SeenEscape{}
  Osc{state: OscState}

type Capture is Data:
  Captured{frame: Frame, reports: List<&2, Reply>, typed: String, interrupted: Bool}

def nibble(+code: U32, decimal: Bool, hex_letter: Bool) -> Maybe<&2, U32>:
  match decimal hex_letter:
    case True{} _:
      Some{(code - 48 : U32)}
    case False{} True{}:
      Some{(code - 87 : U32)}
    case False{} False{}:
      None{}

def digit(c: Char) -> Maybe<&2, U32>:
  +code = Char.to_u32(Char.to_lower(c))
  nibble(code, U32.is_ge(code, 48) && U32.is_le(code, 57), U32.is_ge(code, 97) && U32.is_le(code, 102))

def hex(left: Nat, text: String, value: U32, +max: U32) -> Maybe<&2, U32>:
  match left text:
    case _ SNil{}:
      Some{((255 * value + max / 2) / max : U32)}
    case 0n _:
      None{}
    case 1n+rest SCon{head, tail}:
      do Maybe<&2, U32>:
        n : U32 <- digit(head)
        hex(rest, tail, (16 * value + n : U32), (16 * max + 15 : U32))

def channel(text: String) -> Maybe<&2, U32>:
  match text:
    case SNil{}:
      None{}
    case SCon{head, tail}:
      do Maybe<&2, U32>:
        n : U32 <- digit(head)
        hex(3n, tail, n, 15)

def rgb(components: List<&2, String>) -> Maybe<&2, Color.Rgb>:
  match components:
    case red <> green <> blue <> Nil{}:
      do Maybe<&2, Color.Rgb>:
        r : U32 <- channel(red)
        g : U32 <- channel(green)
        b : U32 <- channel(blue)
        return Color.RGB{r, g, b}
    case _:
      None{}

def parse_rgb(color: String) -> Maybe<&2, Color.Rgb>:
  match color:
    case SCon{Chr{114}, SCon{Chr{103}, SCon{Chr{98}, SCon{Chr{58}, rest}}}}:
      rgb(String.split(rest, '/'))
    case _:
      None{}

def indexed_reply(valid: Bool, slot: U32, color: String) -> Maybe<&2, Reply>:
  match valid:
    case True{}:
      do Maybe<&2, Reply>:
        value : Color.Rgb <- parse_rgb(color)
        return Report{slot, value}
    case False{}:
      None{}

def parse_slot(+slot: U32, color: String) -> Maybe<&2, Reply>:
  indexed_reply(U32.is_lt(slot, 16), slot, color)

def shape_flag(text: String) -> Maybe<&2, Bool>:
  match text:
    case "0":
      Some{False{}}
    case "1":
      Some{True{}}
    case _:
      None{}

def fields(parts: List<&2, String>) -> Maybe<&2, Reply>:
  match parts:
    case SCon{Chr{52}, SNil{}} <> index <> color <> Nil{}:
      do Maybe<&2, Reply>:
        slot : U32 <- U32.read(index)
        parse_slot(slot, color)
    case SCon{Chr{49}, SCon{Chr{49}, SNil{}}} <> color <> Nil{}:
      do Maybe<&2, Reply>:
        value : Color.Rgb <- parse_rgb(color)
        return DefaultReport{value}
    case SCon{Chr{50}, SCon{Chr{50}, SNil{}}} <> flag <> Nil{}:
      do Maybe<&2, Reply>:
        supported : Bool <- shape_flag(flag)
        return PointerReport{supported}
    case _:
      None{}

def parse(payload: String) -> Maybe<&2, Reply>:
  fields(String.split(payload, ';'))

def begin_osc() -> OscState:
  Payload{"", 64n}

def osc_payload(remaining: Nat, reversed: String, byte: U32) -> OscStep:
  match remaining:
    case 0n:
      More{Payload{"", 0n}}
    case 1n+left:
      More{Payload{SCon{Char.from_u32(byte), reversed}, left}}

def feed_osc(state: OscState, byte: U32) -> OscStep:
  match state byte:
    case Payload{reversed, _} 7:
      End{parse(String.reverse(reversed))}
    case Payload{reversed, remaining} 27:
      More{EscapeInOsc{reversed, remaining}}
    case Payload{reversed, remaining} b:
      osc_payload(remaining, reversed, b)
    case EscapeInOsc{reversed, _} 92:
      End{parse(String.reverse(reversed))}
    case EscapeInOsc{_, _} 93:
      More{begin_osc()}
    case EscapeInOsc{_, _} _:
      End{None{}}

def push(reply: Maybe<&2, Reply>, reports: List<&2, Reply>) -> List<&2, Reply>:
  match reply:
    case Some{value}:
      value <> reports
    case None{}:
      reports

def begin() -> Capture:
  Captured{Ground{}, [], "", False{}}

def capture_osc(step: OscStep, reports: List<&2, Reply>, typed: String, interrupted: Bool) -> Capture:
  match step:
    case More{state}:
      Captured{Osc{state}, reports, typed, interrupted}
    case End{reply}:
      Captured{Ground{}, push(reply, reports), typed, interrupted}

def feed_byte(byte: U32, capture: Capture) -> Capture:
  match byte capture:
    case 3 Captured{frame, reports, typed, _}:
      Captured{frame, reports, typed, True{}}
    case 27 Captured{Ground{}, reports, typed, interrupted}:
      Captured{SeenEscape{}, reports, typed, interrupted}
    case b Captured{Ground{}, reports, typed, interrupted}:
      Captured{Ground{}, reports, SCon{Char.from_u32(b), typed}, interrupted}
    case 93 Captured{SeenEscape{}, reports, typed, interrupted}:
      Captured{Osc{begin_osc()}, reports, typed, interrupted}
    case 27 Captured{SeenEscape{}, reports, typed, interrupted}:
      Captured{SeenEscape{}, reports, typed, interrupted}
    case b Captured{SeenEscape{}, reports, typed, interrupted}:
      Captured{Ground{}, reports, SCon{Char.from_u32(b), typed}, interrupted}
    case b Captured{Osc{state}, reports, typed, interrupted}:
      capture_osc(feed_osc(state, b), reports, typed, interrupted)

def keep(same: Bool, value: Color.Rgb, other: Maybe<&2, Color.Rgb>) -> Maybe<&2, Color.Rgb>:
  match same:
    case True{}:
      Some{value}
    case False{}:
      other

def find(reports: List<&2, Reply>, +slot: U32) -> Maybe<&2, Color.Rgb>:
  match reports:
    case Nil{}:
      None{}
    case Report{index, value} <> rest:
      keep(U32.is_eq(index, slot), value, find(rest, slot))
    case _ <> rest:
      find(rest, slot)

def default_background(reports: List<&2, Reply>) -> Maybe<&2, Color.Rgb>:
  match reports:
    case Nil{}:
      None{}
    case DefaultReport{value} <> _:
      Some{value}
    case _ <> rest:
      default_background(rest)

def slots(left: Nat, +index: U32, +reports: List<&2, Reply>) -> Color.Palette:
  match left:
    case 0n:
      []
    case 1n+rest:
      find(reports, index) <> slots(rest, (index + 1 : U32), reports)

def sequence(body: String) -> String:
  SCon{Char.from_u32(27), "]" ++ body ++ SCon{Char.from_u32(27), "\\"}}

def queries(left: Nat, +slot: U32) -> String:
  match left:
    case 0n:
      ""
    case 1n+rest:
      sequence("4;" ++ U32.show(slot) ++ ";?") ++ queries(rest, (slot + 1 : U32))
