import Base
import ./terminal.bend as Terminal

type Reply is Data:
  KittySupported{}
  SixelSupported{}
  SixelPalette{colors: U32}
  CellPixels{width: Nat, height: Nat}

# Accept only complete, bounded replies. APC text is never keyboard input.
def kitty_reply(text: String) -> Maybe<&2, Reply>:
  Bool.pick(Maybe<&2, Reply>, String.eq(text, "Gi=31;OK"), Some{KittySupported{}}, None{})

def feature_flags(items: List<&2, String>, +sixel: Bool, +valid: Bool) -> Maybe<&2, Reply>:
  match items:
    case Nil{}:
      Bool.pick(Maybe<&2, Reply>, valid && sixel, Some{SixelSupported{}}, None{})
    case +item <> rest:
      feature_flags(rest, sixel || String.eq(item, "4"), valid && Maybe.is_some(&2, Nat, Nat.read(item)))

def device_reply(fields: List<&2, String>) -> Maybe<&2, Reply>:
  match fields:
    case SCon{'?', level} <> flags:
      feature_flags(flags, False{}, Maybe.is_some(&2, Nat, Nat.read(level)))
    case _:
      None{}

def valid_pixels(+n: Nat) -> Bool:
  Nat.is_lt(0n, n) && Nat.is_le(n, 64n)

def cell_reply(fields: List<&2, String>) -> Maybe<&2, Reply>:
  match fields:
    case "6" <> h <> w <> Nil{}:
      do Maybe<&2, Reply>:
        +width : Nat <- Nat.read(w)
        +height : Nat <- Nat.read(h)
        Bool.pick(Maybe<&2, Reply>, valid_pixels(width) && valid_pixels(height), Some{CellPixels{width, height}}, None{})
    case _:
      None{}

def sixel_palette(fields: List<&2, String>) -> Maybe<&2, Reply>:
  match fields:
    case "?1" <> "0" <> count <> Nil{}:
      do Maybe<&2, Reply>:
        +colors : U32 <- U32.read(count)
        Bool.pick(Maybe<&2, Reply>, U32.is_ge(colors, 2), Some{SixelPalette{U32.min(colors, 128)}}, None{})
    case _:
      None{}

def kitty(command: String) -> String:
  "\u{1B}_G" ++ command ++ "\u{1B}\\"

def probe() -> String:
  kitty("i=31,s=1,v=1,a=q,t=d,f=24;AAAA") ++ Terminal.csi("c") ++ Terminal.csi("?1;1;0S")

def query_cell() -> String:
  Terminal.csi("16t")

def delete_kitty(id: U32) -> String:
  kitty("a=d,d=I,q=2,i=" ++ U32.show(id) ++ ";")

def cursor(row: Nat, column: Nat) -> String:
  Terminal.csi(Nat.show(row) ++ ";" ++ Nat.show(column) ++ "H")
