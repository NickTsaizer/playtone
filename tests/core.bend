import Base
import ../src/color.bend as Color
import ../src/palette.bend as Palette
import ../src/playback.bend as Playback

def expect(ok: Bool, name: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, name)

def rgb_is(actual: Color.Rgb, expected: Color.Rgb) -> Bool:
  match actual expected:
    case Color.RGB{r0, g0, b0} Color.RGB{r1, g1, b1}:
      U32.is_eq(r0, r1) && U32.is_eq(g0, g1) && U32.is_eq(b0, b1)

def colors_are(actual: Maybe<&2, Color.Color>, expected: Maybe<&2, Color.Color>) -> Bool:
  match actual expected:
    case Some{Color.Indexed{a}} Some{Color.Indexed{b}}:
      U32.is_eq(a, b)
    case Some{Color.Default{Some{x}}} Some{Color.Default{Some{y}}}:
      rgb_is(x, y)
    case Some{Color.Default{None{}}} Some{Color.Default{None{}}}:
      True{}
    case Some{Color.Mixed{x}} Some{Color.Mixed{y}}:
      rgb_is(x, y)
    case None{} None{}:
      True{}
    case _ _:
      False{}

def blend_at(amount: Maybe<&2, Color.Opacity>, palette: Color.Palette, lower: Color.Color, upper: Color.Color, label: String, expected: Color.Color) -> IO(Unit):
  match amount:
    case Some{value}:
      expect(colors_are(Color.blend(value, palette, lower, upper), Some{expected}), label)
    case None{}:
      IO.die(Unit, 1, label ++ ": valid opacity rejected")

def dim(lower: Maybe<&2, Color.Color>, black: Color.Color) -> Maybe<&2, Color.Color>:
  do Maybe<&2, Color.Color>:
    mixed : Color.Color <- lower
    Color.blend(Color.Partial{50}, [], mixed, black)

def rejected(value: Maybe<&2, Color.Opacity>) -> Bool:
  match value:
    case None{}:
      True{}
    case Some{_}:
      False{}

def colors() -> IO(Unit):
  do IO<Unit>:
    +black : Color.Color = Color.Default{Some{Color.RGB{0, 0, 0}}}
    +default_bg : Color.Color = Color.Default{None{}}
    +blue : Color.Color = Color.Indexed{4}
    +red : Color.Color = Color.Indexed{1}
    +saturated_red : Color.Color = Color.Mixed{Color.RGB{255, 0, 0}}
    +palette : Color.Palette = [None{}, Some{Color.RGB{160, 100, 50}}, None{}, None{}, Some{Color.RGB{50, 161, 190}}]
    blend_at(Color.opacity(0), [], default_bg, blue, "clear keeps unknown default", default_bg)
    blend_at(Color.opacity(100), [], black, blue, "opaque keeps ANSI slot even without RGB", blue)
    blend_at(Color.opacity(80), palette, red, blue, "20% transparent theme blue over theme red", Color.Mixed{Color.RGB{72, 149, 162}})
    expect(colors_are(Color.blend(Color.Partial{80}, [], red, blue), None{}), "missing palette must not invent ANSI RGB")
    expect(colors_are(Color.blend(Color.Partial{80}, palette, default_bg, blue), None{}), "unknown default background must not invent RGB")
    blend_at(Color.opacity(50), [], black, saturated_red, "half values round up", Color.Mixed{Color.RGB{128, 0, 0}})
    blend_at(Color.opacity(1), [], black, saturated_red, "minimum partial opacity", Color.Mixed{Color.RGB{3, 0, 0}})
    blend_at(Color.opacity(99), [], black, saturated_red, "maximum partial opacity", Color.Mixed{Color.RGB{252, 0, 0}})
    mixed : Maybe<&2, Color.Color> = Color.blend(Color.Partial{80}, palette, red, blue)
    expect(colors_are(dim(mixed, black), Some{Color.Mixed{Color.RGB{36, 75, 81}}}), "third layer reads composed background")
    expect(rejected(Color.opacity(101)), "opacity 101 must fail")
    expect(rejected(Color.opacity(4294967295)), "maximum U32 opacity must fail")

def reply_is(actual: Maybe<&2, Palette.Reply>, expected: Maybe<&2, Palette.Reply>) -> Bool:
  match actual expected:
    case Some{Palette.Report{a, x}} Some{Palette.Report{b, y}}:
      U32.is_eq(a, b) && rgb_is(x, y)
    case Some{Palette.DefaultReport{x}} Some{Palette.DefaultReport{y}}:
      rgb_is(x, y)
    case None{} None{}:
      True{}
    case _ _:
      False{}

def feed_text(text: String, capture: Palette.Capture) -> Palette.Capture:
  match text:
    case SNil{}:
      capture
    case SCon{head, tail}:
      feed_text(tail, Palette.feed_byte(Char.to_u32(head), capture))

def capture_is(capture: Palette.Capture) -> Bool:
  match capture:
    case Palette.Captured{Palette.Ground{}, [Palette.Report{1, red}, Palette.Report{4, blue}], typed, False{}}:
      rgb_is(red, Color.RGB{160, 100, 50}) && rgb_is(blue, Color.RGB{50, 161, 190}) && String.eq(String.reverse(typed), "help\n")
    case _:
      False{}

def palette() -> IO(Unit):
  do IO<Unit>:
    expect(reply_is(Palette.parse("4;4;rgb:3232/A1A1/bebe"), Some{Palette.Report{4, Color.RGB{50, 161, 190}}}), "16-bit OSC 4 reply parsed incorrectly")
    expect(reply_is(Palette.parse("4;4;rgb:a/08/800"), Some{Palette.Report{4, Color.RGB{170, 8, 128}}}), "OSC 4 channel scaling failed")
    expect(reply_is(Palette.parse("4;16;rgb:32/a1/be"), None{}), "out-of-range slot accepted")
    expect(reply_is(Palette.parse("4;4;rgb:32323/a1/be"), None{}), "oversized channel accepted")
    expect(reply_is(Palette.parse("4;4;rgb:3g/a1/be"), None{}), "non-hex channel accepted")
    expect(reply_is(Palette.parse("4;4;rgb:32//be"), None{}), "missing channel accepted")
    expect(reply_is(Palette.parse("4;4;?"), None{}), "query accepted as a reply")
    expect(reply_is(Palette.parse("11;rgb:0a0a/1414/1e1e"), Some{Palette.DefaultReport{Color.RGB{10, 20, 30}}}), "OSC 11 default background parsed incorrectly")
    expect(reply_is(Palette.parse("11;?"), None{}), "OSC 11 query accepted as a reply")
    expect(reply_is(Palette.parse("11;rgb:00/zz/00"), None{}), "malformed default background accepted")
    text : String = Palette.sequence("4;4;rgb:3232/a1a1/bebe") ++ "help\n" ++ SCon{Chr{27}, "]4;1;rgb:a0/64/32"} ++ SCon{Chr{7}, ""}
    expect(capture_is(feed_text(text, Palette.begin())), "OSC 4 framing or type-ahead failed")

def phase_is(actual: Playback.Phase, expected: Playback.Phase) -> Bool:
  match actual expected:
    case Playback.Idle{} Playback.Idle{}:
      True{}
    case Playback.Loading{} Playback.Loading{}:
      True{}
    case Playback.Prepared{} Playback.Prepared{}:
      True{}
    case Playback.Playing{} Playback.Playing{}:
      True{}
    case Playback.Paused{} Playback.Paused{}:
      True{}
    case Playback.Failed{x} Playback.Failed{y}:
      String.eq(x, y)
    case _ _:
      False{}

def state_is(state: Playback.State, generation: Nat, phase: Playback.Phase) -> Bool:
  match state:
    case Playback.State{got, actual}:
      Nat.is_eq(got, generation) && phase_is(actual, phase)

def playback() -> IO(Unit):
  do IO<Unit>:
    +idle : Playback.State = Playback.State{0n, Playback.Idle{}}
    +loading : Playback.State = Playback.step(idle, Playback.Load{})
    expect(state_is(loading, 1n, Playback.Loading{}), "load enters new generation")
    +replacement : Playback.State = Playback.step(loading, Playback.Load{})
    expect(state_is(Playback.step(replacement, Playback.Reported{1n, Playback.Loaded{}}), 2n, Playback.Loading{}), "old load cannot start playback")
    expect(state_is(Playback.step(replacement, Playback.Reported{1n, Playback.Fault{"old error"}}), 2n, Playback.Loading{}), "old failure cannot replace current loading state")
    expect(state_is(Playback.step(replacement, Playback.Reported{1n, Playback.Opened{}}), 2n, Playback.Loading{}), "old sink cannot prepare current playback")
    +prepared : Playback.State = Playback.step(replacement, Playback.Reported{2n, Playback.Opened{}})
    expect(state_is(prepared, 2n, Playback.Prepared{}), "open decoder and sink prepare paused playback without submitting audio")
    expect(state_is(Playback.step(prepared, Playback.Reported{2n, Playback.Fault{"read failed"}}), 2n, Playback.Failed{"read failed"}), "read failure after opening preserves cause")
    +playing : Playback.State = Playback.step(prepared, Playback.Reported{2n, Playback.Loaded{}})
    expect(state_is(playing, 2n, Playback.Playing{}), "current load starts playback")
    expect(state_is(Playback.step(playing, Playback.Reported{1n, Playback.Ended{}}), 2n, Playback.Playing{}), "old end cannot stop current playback")
    +paused : Playback.State = Playback.step(playing, Playback.Pause{})
    expect(state_is(paused, 2n, Playback.Paused{}), "pause retains generation")
    expect(state_is(Playback.step(paused, Playback.Resume{}), 2n, Playback.Playing{}), "resume retains generation")
    expect(state_is(Playback.step(playing, Playback.Reported{2n, Playback.Ended{}}), 2n, Playback.Idle{}), "current end returns to idle")
    stopped : Playback.State = Playback.step(replacement, Playback.Stop{})
    expect(state_is(Playback.step(stopped, Playback.Reported{2n, Playback.Loaded{}}), 3n, Playback.Idle{}), "stop invalidates pending load")
    +failed : Playback.State = Playback.step(replacement, Playback.Reported{2n, Playback.Fault{"device unavailable"}})
    expect(state_is(failed, 2n, Playback.Failed{"device unavailable"}), "current failure preserves cause")
    expect(state_is(Playback.step(failed, Playback.Load{}), 3n, Playback.Loading{}), "new load recovers from failure")

def main() -> IO(Unit):
  do IO<Unit>:
    colors()
    palette()
    playback()
    IO.print("Core tests passed.")
