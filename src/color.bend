import Base

type Rgb is Data:
  RGB{r: U32, g: U32, b: U32}

type Color is Data:
  Indexed{slot: U32}
  Default{rgb: Maybe<&2, Rgb>}
  Mixed{rgb: Rgb}

def Palette() -> Data:
  List<&2, Maybe<&2, Rgb>>

type Opacity is Data:
  Clear{}
  Opaque{}
  Partial{percent: U32}

def opacity_between(percent: U32, valid: Bool) -> Maybe<&2, Opacity>:
  match valid:
    case True{}:
      Some{Partial{percent}}
    case False{}:
      None{}

def opacity(+percent: U32) -> Maybe<&2, Opacity>:
  match percent:
    case 0:
      Some{Clear{}}
    case 100:
      Some{Opaque{}}
    case p:
      opacity_between(p, U32.is_lt(p, 100))

def rgb(color: Color, palette: Palette) -> Maybe<&2, Rgb>:
  match color:
    case Indexed{slot}:
      do Maybe<&2, Rgb>:
        entry : Maybe<&2, Rgb> <- List.get(&2, Maybe<&2, Rgb>, palette, U32.to_nat(slot))
        entry
    case Default{value}:
      value
    case Mixed{value}:
      Some{value}

def blend_channel(lower: U32, upper: U32, under: U32, over: U32) -> U32:
  ((lower * under + upper * over + 50) / 100 : U32)

def blend_rgb(lower: Rgb, upper: Rgb, +under: U32, +over: U32) -> Rgb:
  match lower upper:
    case RGB{r0, g0, b0} RGB{r1, g1, b1}:
      RGB{blend_channel(r0, r1, under, over), blend_channel(g0, g1, under, over), blend_channel(b0, b1, under, over)}

def blend(amount: Opacity, palette: Palette, lower: Color, upper: Color) -> Maybe<&2, Color>:
  match amount:
    case Clear{}:
      Some{lower}
    case Opaque{}:
      Some{upper}
    case Partial{+over}:
      +slots = palette
      do Maybe<&2, Color>:
        under_rgb : Rgb <- rgb(lower, slots)
        over_rgb : Rgb <- rgb(upper, slots)
        return Mixed{blend_rgb(under_rgb, over_rgb, (100 - over : U32), over)}
