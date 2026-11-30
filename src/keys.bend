import Base
import ./graphics.bend as Graphics
import ./mouse.bend as Mouse
import ./palette.bend as Palette
import ./safe_text.bend as Text

type Key is Data:
  Character{value: Char}
  Up{}
  Down{}
  Left{}
  Right{}
  PageUp{}
  PageDown{}
  Home{}
  End{}
  Enter{}
  Tab{}
  Erase{}
  Escape{}
  Interrupt{}
  ContextMenu{}
  Pointer{event: Mouse.PointerEvent}
  PaletteReply{reply: Palette.Reply}
  GraphicsReply{reply: Graphics.Reply}

type State is Data:
  Ground{}
  Escaped{}
  Csi{reversed: List<&2, U32>, remaining: Nat}
  Ss3{}
  LegacyMouse{remaining: Nat}
  Osc{state: Palette.OscState}
  Apc{reversed: List<&2, U32>, remaining: Nat, escaped: Bool}
  Utf8{remaining: Nat, code: U32, minimum: U32}

type Step is Data:
  Step{state: State, event: Maybe<&2, Key>}

def emit(event: Key) -> Step:
  Step{Ground{}, Some{event}}

def ignore() -> Step:
  Step{Ground{}, None{}}

def between(+value: U32, low: U32, high: U32) -> Bool:
  U32.is_le(low, value) && U32.is_le(value, high)

def print_if(valid: Bool, code: U32) -> Step:
  match valid:
    case True{}:
      emit(Character{Char.from_u32(code)})
    case False{}:
      ignore()

def finish_utf8(+code: U32, minimum: U32) -> Step:
  print_if(between(code, minimum, 1114111) && Bool.not(between(code, 55296, 57343)) && Text.printable_code(code), code)

def next_utf8(continuation: Bool, remaining: Nat, code: U32, minimum: U32) -> Step:
  match continuation remaining:
    case True{} 1n:
      finish_utf8(code, minimum)
    case True{} 1n+next:
      Step{Utf8{next, code, minimum}, None{}}
    case _ _:
      ignore()

def first_character(two: Bool, three: Bool, four: Bool, +byte: U32) -> Step:
  match two three four:
    case True{} _ _:
      Step{Utf8{1n, (byte - 192 : U32), 128}, None{}}
    case _ True{} _:
      Step{Utf8{2n, (byte - 224 : U32), 2048}, None{}}
    case _ _ True{}:
      Step{Utf8{3n, (byte - 240 : U32), 65536}, None{}}
    case _ _ _:
      print_if(between(byte, 32, 126), byte)

def in_ground(byte: U32) -> Step:
  match byte:
    case 9:
      emit(Tab{})
    case 10:
      emit(Enter{})
    case 13:
      emit(Enter{})
    case 8:
      emit(Erase{})
    case 127:
      emit(Erase{})
    case 27:
      Step{Escaped{}, None{}}
    case +value:
      first_character(between(value, 194, 223), between(value, 224, 239), between(value, 240, 244), value)

def after_escape(byte: U32) -> Step:
  match byte:
    case 91:
      Step{Csi{[], 96n}, None{}}
    case 79:
      Step{Ss3{}, None{}}
    case 93:
      Step{Osc{Palette.begin_osc()}, None{}}
    case 95:
      Step{Apc{[], 17n, False{}}, None{}}
    case _:
      ignore()

def parameter_text(reversed: List<&2, U32>, accum: String) -> String:
  match reversed:
    case Nil{}:
      accum
    case head <> rest:
      parameter_text(rest, SCon{Char.from_u32(head), accum})

def mouse_button(valid: Bool, final: U32, code: U32, point: Mouse.Point) -> Step:
  match valid final code:
    case True{} 77 0:
      emit(Pointer{Mouse.PointerDown{point}})
    case True{} 77 2:
      emit(Pointer{Mouse.RightClick{point}})
    case True{} 109 0:
      emit(Pointer{Mouse.Release{point}})
    case True{} 77 32:
      emit(Pointer{Mouse.Drag{point}})
    case True{} 77 35:
      emit(Pointer{Mouse.Hover{point}})
    case True{} 77 64:
      emit(Pointer{Mouse.Wheel{False{}, point}})
    case True{} 77 65:
      emit(Pointer{Mouse.Wheel{True{}, point}})
    case _ _ _:
      ignore()

def mouse_values(button: Maybe<&2, U32>, column: Maybe<&2, Nat>, row: Maybe<&2, Nat>, final: U32) -> Step:
  match button column row:
    case Some{+code} Some{+x} Some{+y}:
      +base = (code - (code % 32) + (code % 4) : U32)
      mouse_button(Nat.is_lt(0n, x) && Nat.is_lt(0n, y), final, base, Mouse.Point{x, y})
    case _ _ _:
      ignore()

def mouse_fields(fields: List<&2, String>, final: U32) -> Step:
  match fields:
    case SCon{'<', button} <> x <> y <> Nil{}:
      mouse_values(U32.read(button), Nat.read(x), Nat.read(y), final)
    case _:
      ignore()

def keyboard_sequence(fields: List<&2, String>) -> Step:
  match fields:
    case "46" <> "5" <> Nil{}:
      emit(ContextMenu{})
    case _:
      ignore()

def graphics_reply(reply: Maybe<&2, Graphics.Reply>) -> Step:
  match reply:
    case Some{value}:
      emit(GraphicsReply{value})
    case None{}:
      ignore()

def sequence(reversed: List<&2, U32>, final: U32) -> Step:
  match reversed final:
    case Nil{} 65:
      emit(Up{})
    case Nil{} 66:
      emit(Down{})
    case Nil{} 67:
      emit(Right{})
    case Nil{} 68:
      emit(Left{})
    case Nil{} 72:
      emit(Home{})
    case Nil{} 70:
      emit(End{})
    case 53 <> Nil{} 126:
      emit(PageUp{})
    case 54 <> Nil{} 126:
      emit(PageDown{})
    case Nil{} 77:
      Step{LegacyMouse{3n}, None{}}
    case params 77:
      mouse_fields(String.split(parameter_text(params, ""), ';'), 77)
    case params 109:
      mouse_fields(String.split(parameter_text(params, ""), ';'), 109)
    case params 83:
      graphics_reply(Graphics.sixel_palette(String.split(parameter_text(params, ""), ';')))
    case params 99:
      graphics_reply(Graphics.device_reply(String.split(parameter_text(params, ""), ';')))
    case params 116:
      graphics_reply(Graphics.cell_reply(String.split(parameter_text(params, ""), ';')))
    case params 117:
      keyboard_sequence(String.split(parameter_text(params, ""), ';'))
    case _ _:
      ignore()

def csi(final: Bool, parameter: Bool, remaining: Nat, reversed: List<&2, U32>, byte: U32) -> Step:
  match final parameter remaining:
    case True{} _ _:
      sequence(reversed, byte)
    case _ True{} 1n+rest:
      Step{Csi{byte <> reversed, rest}, None{}}
    case _ True{} 0n:
      Step{Csi{[], 0n}, None{}}
    case _ _ _:
      ignore()

def csi_byte(reversed: List<&2, U32>, remaining: Nat, +byte: U32) -> Step:
  csi(between(byte, 64, 126), between(byte, 32, 63), remaining, reversed, byte)

def osc_step(step: Palette.OscStep) -> Step:
  match step:
    case Palette.More{state}:
      Step{Osc{state}, None{}}
    case Palette.End{Some{reply}}:
      emit(PaletteReply{reply})
    case Palette.End{None{}}:
      ignore()

def apc(escaped: Bool, byte: U32, remaining: Nat, reversed: List<&2, U32>) -> Step:
  match escaped byte remaining:
    case True{} 92 1n+_:
      graphics_reply(Graphics.kitty_reply(parameter_text(reversed, "")))
    case True{} 92 _:
      ignore()
    case _ 27 _:
      Step{Apc{reversed, remaining, True{}}, None{}}
    case False{} value 1n+left:
      Step{Apc{value <> reversed, left, False{}}, None{}}
    case _ _ _:
      Step{Apc{[], 0n, False{}}, None{}}

def normal(state: State, +byte: U32) -> Step:
  match state:
    case Ground{}:
      in_ground(byte)
    case Escaped{}:
      after_escape(byte)
    case Ss3{}:
      sequence([], byte)
    case Csi{_, 0n}:
      csi(False{}, between(byte, 32, 63), 0n, [], byte)
    case Csi{reversed, remaining}:
      csi_byte(reversed, remaining, byte)
    case LegacyMouse{1n+1n+left}:
      Step{LegacyMouse{1n+left}, None{}}
    case LegacyMouse{_}:
      ignore()
    case Osc{state}:
      osc_step(Palette.feed_osc(state, byte))
    case Apc{reversed, remaining, escaped}:
      apc(escaped, byte, remaining, reversed)
    case Utf8{remaining, code, minimum}:
      next_utf8(between(byte, 128, 191), remaining, (64 * code + byte - 128 : U32), minimum)

def feed(state: State, byte: U32) -> Step:
  match byte:
    case 3:
      emit(Interrupt{})
    case value:
      normal(state, value)

def idle(state: State) -> Step:
  match state:
    case Escaped{}:
      emit(Escape{})
    case _:
      ignore()

type Batch is Data:
  Batch{state: State, events: List<&2, Key>}

# Only consecutive hover reports can replace each other.
def append_event(+event: Key, +reversed: List<&2, Key>) -> List<&2, Key>:
  match event reversed:
    case Pointer{Mouse.Hover{_}} Pointer{Mouse.Hover{_}} <> rest:
      event <> rest
    case _ _:
      event <> reversed

def record_event(event: Maybe<&2, Key>, reversed: List<&2, Key>) -> List<&2, Key>:
  match event:
    case Some{key}:
      append_event(key, reversed)
    case None{}:
      reversed

def decode_batch(bytes: List<&2, U32>, step: Step, reversed: List<&2, Key>) -> Batch:
  match bytes step:
    case value <> rest Step{state, event}:
      decode_batch(rest, feed(state, value), record_event(event, reversed))
    case Nil{} Step{state, event}:
      Batch{state, List.reverse(&2, Key, record_event(event, reversed))}

def batch(state: State, bytes: List<&2, U32>) -> Batch:
  decode_batch(bytes, Step{state, None{}}, [])
