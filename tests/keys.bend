import Base
import ../src/keys.bend as Keys
import ../src/color.bend as Color
import ../src/graphics.bend as Graphics
import ../src/mouse.bend as Mouse
import ../src/palette.bend as Palette
import ../src/terminal.bend as Terminal

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, label)

def collect(bytes: List<&2, U32>, step: Keys.Step) -> List<&2, Keys.Key>:
  match bytes step:
    case Nil{} Keys.Step{_, None{}}:
      []
    case Nil{} Keys.Step{_, Some{event}}:
      [event]
    case value <> rest Keys.Step{state, None{}}:
      collect(rest, Keys.feed(state, value))
    case value <> rest Keys.Step{state, Some{event}}:
      event <> collect(rest, Keys.feed(state, value))

def decode(bytes: List<&2, U32>) -> List<&2, Keys.Key>:
  collect(bytes, Keys.Step{Keys.Ground{}, None{}})

def arrows(events: List<&2, Keys.Key>) -> IO(Unit):
  match events:
    case Keys.Up{} <> Keys.Down{} <> Keys.Right{} <> Keys.Left{} <> Nil{}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Arrow escape sequences did not yield four distinct actions.")

def text(events: List<&2, Keys.Key>) -> IO(Unit):
  match events:
    case Keys.Character{first} <> Keys.Character{second} <> Keys.Enter{} <> Nil{}:
      expect(Char.is_eq(first, 'ü') && Char.is_eq(second, '🎵'), "UTF-8 lost input characters.")
    case _:
      IO.die(Unit, 1, "UTF-8 did not produce exactly two characters followed by Enter.")

def discarded(events: List<&2, Keys.Key>) -> IO(Unit):
  match events:
    case Keys.Character{c} <> Nil{}:
      expect(Char.is_eq(c, 'x'), "Unrecognized sequence swallowed following text.")
    case _:
      IO.die(Unit, 1, "A malformed key sequence leaked input.")

def palette_events(events: List<&2, Keys.Key>) -> IO(Unit):
  match events:
    case Keys.Character{'/'} <> Keys.PaletteReply{Palette.Report{0, Color.RGB{0, 4, 8}}} <> Keys.Character{'x'} <> Keys.PaletteReply{Palette.DefaultReport{Color.RGB{32, 64, 96}}} <> Keys.Left{} <> Nil{}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "OSC replies did not stay separate from adjacent printable input and arrow keys.")

def bytes(text: String) -> List<&2, U32>:
  match text:
    case SNil{}:
      []
    case SCon{head, rest}:
      Char.to_u32(head) <> bytes(rest)

def wheel(events: List<&2, Keys.Key>) -> IO(Unit):
  match events:
    case Keys.Pointer{Mouse.Wheel{False{}, Mouse.Point{20n, 31n}}} <> Keys.Pointer{Mouse.Wheel{True{}, Mouse.Point{512n, 256n}}} <> Keys.Down{} <> Nil{}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Mouse wheel reports did not remain distinct from arrow keys.")

def pointer(events: List<&2, Keys.Key>) -> IO(Unit):
  match events:
    case Keys.Pointer{Mouse.Hover{Mouse.Point{2n, 31n}}} <> Keys.Pointer{Mouse.PointerDown{Mouse.Point{2n, 31n}}} <> Keys.Pointer{Mouse.Drag{Mouse.Point{3n, 31n}}} <> Keys.Pointer{Mouse.Release{Mouse.Point{3n, 31n}}} <> Keys.PaletteReply{Palette.PointerReport{True{}}} <> Keys.Enter{} <> Nil{}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "SGR hover, down, drag, release, or pointer reply decoded incorrectly.")

def context_inputs(events: List<&2, Keys.Key>) -> IO(Unit):
  match events:
    case Keys.Pointer{Mouse.RightClick{Mouse.Point{20n, 31n}}} <> Keys.ContextMenu{} <> Nil{}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Right-click or Ctrl+. did not decode as a context-menu input.")

def graphics_events(events: List<&2, Keys.Key>) -> IO(Unit):
  match events:
    case Keys.GraphicsReply{Graphics.KittySupported{}} <> Keys.GraphicsReply{Graphics.SixelSupported{}} <> Keys.GraphicsReply{Graphics.SixelPalette{16}} <> Keys.GraphicsReply{Graphics.CellPixels{11n, 23n}} <> Keys.Left{} <> Nil{}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Graphics replies were not decoded separately from keys.")

def batch_order(batch: Keys.Batch) -> IO(Unit):
  match batch:
    case Keys.Batch{Keys.Ground{}, Keys.Pointer{Mouse.Hover{Mouse.Point{3n, 6n}}} <> Keys.Pointer{Mouse.PointerDown{Mouse.Point{3n, 6n}}} <> Keys.Pointer{Mouse.Drag{Mouse.Point{4n, 6n}}} <> Keys.Pointer{Mouse.Drag{Mouse.Point{5n, 6n}}} <> Keys.Pointer{Mouse.Release{Mouse.Point{5n, 6n}}} <> Keys.Pointer{Mouse.Hover{Mouse.Point{6n, 6n}}} <> Keys.Down{} <> Keys.Pointer{Mouse.Hover{Mouse.Point{7n, 6n}}} <> Keys.Pointer{Mouse.Wheel{True{}, Mouse.Point{7n, 6n}}} <> Keys.Pointer{Mouse.Hover{Mouse.Point{8n, 6n}}} <> Nil{}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Batch failed to merge only adjacent hover reports in order.")

def split_hover_end(second: Keys.Batch) -> IO(Unit):
  match second:
    case Keys.Batch{Keys.Ground{}, Keys.Pointer{Mouse.Hover{Mouse.Point{40n, 7n}}} <> Nil{}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Mouse report split between reads lost its state.")

def split_hover(first: Keys.Batch) -> IO(Unit):
  match first:
    case Keys.Batch{state, Keys.Character{'x'} <> Nil{}}:
      split_hover_end(Keys.batch(state, bytes(";7M")))
    case _:
      IO.die(Unit, 1, "Partial mouse report produced an event too early.")

def main() -> IO(Unit):
  do IO<Unit>:
    arrows(decode([27, 91, 65, 27, 91, 66, 27, 79, 67, 27, 79, 68]))
    text(decode([195, 188, 240, 159, 142, 181, 13]))
    discarded(decode([27, 91, 49, 59, 50, 126, 192, 128, 237, 160, 128, 120]))
    +first : List<&2, U32> = bytes("/" ++ Palette.sequence("4;0;rgb:00/04/08") ++ "x")
    +last : List<&2, U32> = List.append(&2, U32, bytes("11;rgb:20/40/60"), [7, 27, 91, 68])
    palette_events(decode(List.append(&2, U32, first, 27 <> 93 <> last)))
    discarded(decode(bytes(Palette.sequence("11;rgb:bad") ++ Palette.sequence(String.repeat("a", 100n)) ++ "x")))
    wheel(decode(bytes(Terminal.csi("<64;20;31M") ++ Terminal.csi("<69;512;256M") ++ Terminal.csi("B"))))
    pointer(decode(bytes(Terminal.csi("<35;2;31M") ++ Terminal.csi("<4;2;31M") ++ Terminal.csi("<48;3;31M") ++ Terminal.csi("<0;3;31m") ++ Palette.sequence("22;1") ++ "\r")))
    context_inputs(decode(bytes(Terminal.csi("<2;20;31M") ++ Terminal.csi("46;5u"))))
    discarded(decode(bytes(Terminal.csi("<65;20;31m") ++ Terminal.csi("<65;0;2M") ++ Terminal.csi("<66;1;2M") ++ Terminal.csi("<65;;2M") ++ Palette.sequence("22;2") ++ Palette.sequence("22;1,0") ++ Terminal.csi("Mabc") ++ "x")))
    graphics_events(decode(bytes(Graphics.kitty("i=31;OK") ++ Terminal.csi("?63;1;2;3;4;6;9;15;17;22;28c") ++ Terminal.csi("?1;0;16S") ++ Terminal.csi("6;23;11t") ++ Terminal.csi("D"))))
    discarded(decode(bytes(Graphics.kitty("i=32;OK") ++ Graphics.kitty("i=31;failure " ++ String.repeat("x", 120n)) ++ Terminal.csi("?4;14;24c") ++ Terminal.csi("?63;;4c") ++ Terminal.csi("6;0;11t") ++ Terminal.csi("6;100;11t") ++ Terminal.csi("?1;0;0S") ++ "x")))
    batch_order(Keys.batch(Keys.Ground{}, bytes(Terminal.csi("<35;2;6M") ++ Terminal.csi("<35;3;6M") ++ Terminal.csi("<0;3;6M") ++ Terminal.csi("<32;4;6M") ++ Terminal.csi("<32;5;6M") ++ Terminal.csi("<0;5;6m") ++ Terminal.csi("<35;6;6M") ++ Terminal.csi("B") ++ Terminal.csi("<35;7;6M") ++ Terminal.csi("<65;7;6M") ++ Terminal.csi("<35;8;6M"))))
    split_hover(Keys.batch(Keys.Ground{}, bytes("x" ++ Terminal.csi("<35;40"))))
    IO.print("Terminal input tests passed.")
