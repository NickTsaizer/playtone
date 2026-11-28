import Base
import ./color.bend as Color

type Mode is Data:
  Plain{}
  Ansi{}
  Truecolor{}

def channel_distance(+a: U32, +b: U32) -> U32:
  # The square is the same for either sign, including under U32 wraparound.
  +d = (a - b : U32)
  (d * d : U32)

def distance(a: Color.Rgb, b: Color.Rgb) -> U32:
  match a b:
    case Color.RGB{r0, g0, b0} Color.RGB{r1, g1, b1}:
      (channel_distance(r0, r1) + channel_distance(g0, g1) + channel_distance(b0, b1) : U32)

def choose(closer: Bool, best: U32 & U32, candidate: U32 & U32) -> U32 & U32:
  match closer:
    case True{}:
      candidate
    case False{}:
      best

def compare(+best_slot: U32, +best_distance: U32, +slot: U32, +score: U32) -> U32 & U32:
  choose(U32.is_lt(score, best_distance), (best_slot, best_distance), (slot, score))

def nearest(palette: Color.Palette, +rgb: Color.Rgb, +slot: U32, best: U32 & U32) -> Maybe<&2, U32>:
  match palette:
    case Nil{}:
      (index, _) = best
      Some{index}
    case None{} <> _:
      None{}
    case Some{color} <> rest:
      (index, score) = best
      nearest(rest, rgb, (slot + 1 : U32), compare(index, score, slot, distance(rgb, color)))

def csi(body: String) -> String:
  SCon{Char.from_u32(27), "[" ++ body}

def bg_index_code(+slot: U32, bright: Bool) -> U32:
  match bright:
    case True{}:
      (92 + slot : U32)
    case False{}:
      (40 + slot : U32)

def bg_index(+slot: U32) -> String:
  csi(U32.show(bg_index_code(slot, U32.is_ge(slot, 8))) ++ "m")

def bg_rgb(rgb: Color.Rgb) -> String:
  match rgb:
    case Color.RGB{r, g, b}:
      csi("48;2;" ++ U32.show(r) ++ ";" ++ U32.show(g) ++ ";" ++ U32.show(b) ++ "m")

def quantized(palette: Color.Palette, rgb: Color.Rgb, complete: Bool) -> Maybe<&2, String>:
  match complete:
    case False{}:
      None{}
    case True{}:
      do Maybe<&2, String>:
        slot : U32 <- nearest(palette, rgb, 0, (0, 4294967295))
        return bg_index(slot)

def background(mode: Mode, color: Color.Color, +palette: Color.Palette) -> Maybe<&2, String>:
  match mode color:
    case Plain{} _:
      Some{""}
    case _ Color.Default{_}:
      Some{csi("49m")}
    case _ Color.Indexed{slot}:
      Some{bg_index(slot)}
    case Ansi{} Color.Mixed{rgb}:
      quantized(palette, rgb, Nat.is_eq(List.length(&2, Maybe<&2, Color.Rgb>, palette), 16n))
    case Truecolor{} Color.Mixed{rgb}:
      Some{bg_rgb(rgb)}

def color_names() -> List<&2, String>:
  ["Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White",
   "Bright black", "Bright red", "Bright green", "Bright yellow", "Bright blue", "Bright magenta", "Bright cyan", "Bright white"]

def transparencies() -> List<&2, U32>:
  [0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100]

def pad_right(+text: String, width: Nat) -> String:
  text ++ String.repeat(" ", (width - String.length(text) : Nat))

def headings(percentages: List<&2, U32>) -> String:
  match percentages:
    case Nil{}:
      "\n"
    case value <> rest:
      pad_right(U32.show(value) ++ "%", 4n) ++ headings(rest)

def swatch(code: Maybe<&2, String>) -> String:
  match code:
    case Some{value}:
      value ++ "    "
    case None{}:
      csi("49m") ++ " -- "

def blended_background(mode: Mode, +palette: Color.Palette, lower: Color.Color, upper: Color.Color, transparency: U32) -> Maybe<&2, String>:
  do Maybe<&2, String>:
    opacity : Color.Opacity <- Color.opacity((100 - transparency : U32))
    mixed : Color.Color <- Color.blend(opacity, palette, lower, upper)
    background(mode, mixed, palette)

def gradient(percentages: List<&2, U32>, +mode: Mode, +palette: Color.Palette, +lower: Color.Color, +upper: Color.Color) -> String:
  match percentages:
    case Nil{}:
      csi("49m") ++ "\n"
    case value <> rest:
      swatch(blended_background(mode, palette, lower, upper, value)) ++ gradient(rest, mode, palette, lower, upper)

def rows(names: List<&2, String>, +slot: U32, +mode: Mode, +palette: Color.Palette, +lower: Color.Color) -> String:
  match names:
    case Nil{}:
      ""
    case name <> rest:
      pad_right(U32.show(slot) ++ " " ++ name, 19n) ++
        gradient(transparencies(), mode, palette, lower, Color.Indexed{slot}) ++
        rows(rest, (slot + 1 : U32), mode, palette, lower)

def matrix(title: String, mode: Mode, palette: Color.Palette, lower: Color.Color) -> String:
  "\n" ++ title ++ "\n" ++ pad_right("ANSI color", 19n) ++ headings(transparencies()) ++ rows(color_names(), 0, mode, palette, lower)

def matrices(+mode: Mode, +palette: Color.Palette, default_bg: Maybe<&2, Color.Rgb>) -> String:
  match mode:
    case Plain{}:
      ""
    case _:
      "\nTransparency: 0% = solid color; 100% = background.\n" ++
        matrix("Over terminal red (slot 1)", mode, palette, Color.Indexed{1}) ++
        matrix("Over terminal green (slot 2)", mode, palette, Color.Indexed{2}) ++
        matrix("Over terminal default background", mode, palette, Color.Default{default_bg}) ++
        "\n-- = blend unavailable (terminal colors not reported).\n"

def splash(mode: Mode, palette: Color.Palette, default_bg: Maybe<&2, Color.Rgb>) -> String:
  "\nPlaytone / engine prototype\n" ++ matrices(mode, palette, default_bg) ++
    "Type play, help, or quit, then Enter.\n"

def checked_open(result: Result<&1, &1, U32 & String, File>, stream: String) -> IO(File):
  match result:
    case Done{file}:
      IO.pure(File, file)
    case Fail{(code, cause)}:
      IO.die(File, code, "Terminal " ++ stream ++ ": " ++ cause)

def open_stream(path: String, mode: String, stream: String) -> IO(File):
  do IO<File>:
    result : Result<&1, &1, U32 & String, File> <- File.open(path, mode)
    checked_open(result, stream)

def checked_write(result: File & Result<&1, &1, U32 & String, Unit>) -> IO(File):
  match result:
    case (file, Done{_}):
      IO.pure(File, file)
    case (file, Fail{(code, cause)}):
      do IO<File>:
        File.close(file)
        IO.die(File, code, "Terminal output: " ++ cause)

def write(file: File, text: String) -> IO(File):
  do IO<File>:
    result : File & Result<&1, &1, U32 & String, Unit> <- File.write(file, text)
    checked_write(result)
