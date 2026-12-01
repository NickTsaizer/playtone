import Base
import ./app_menu.bend as App
import ./cover_state.bend as Artwork
import ./catalog.bend as Catalog
import ./color.bend as Color
import ./graphics.bend as Graphics
import ./keys.bend as Keys
import ./layout.bend as Layout
import ./mouse.bend as Mouse
import ./palette.bend as Palette
import ./terminal.bend as Terminal
import ./tty_probe.bend as Probe

type Backgrounds is Data:
  Backgrounds{black: Maybe<&2, Color.Rgb>, default_bg: Maybe<&2, Color.Rgb>}

type Display is Data:
  Display{backgrounds: Backgrounds, mouse: Mouse.State, pointer_supported: Bool, sent: Mouse.Shape, artwork: Artwork.State, app_menu: App.Menu}

type InputQueue is Type:
  InputQueue{file: File, ready: List<&2, Keys.Key>}

type Lease is Type:
  Lease{device: String, saved: String, input: InputQueue, output: File, display: Display}

type Input is Type:
  Input{lease: Lease, step: Keys.Step}
  InputFailure{lease: Lease, code: U32, cause: String}

def read_terminal(file: File) -> IO(File & Result<&1, &1, U32 & String, List<&2, U32>>):
  import "./tty_read.c"

def queued(device: String, saved: String, input: File, output: File, display: Display, batch: Keys.Batch) -> Input:
  match batch:
    case Keys.Batch{state, event <> rest}:
      Input{Lease{device, saved, InputQueue{input, rest}, output, display}, Keys.Step{state, Some{event}}}
    case Keys.Batch{state, Nil{}}:
      Input{Lease{device, saved, InputQueue{input, []}, output, display}, Keys.Step{state, None{}}}

def decoded(data: File & Result<&1, &1, U32 & String, List<&2, U32>>, device: String, saved: String, output: File, display: Display, state: Keys.State) -> Input:
  match data:
    case (input, Done{Nil{}}):
      Input{Lease{device, saved, InputQueue{input, []}, output, display}, Keys.idle(state)}
    case (input, Done{bytes}):
      queued(device, saved, input, output, display, Keys.batch(state, bytes))
    case (input, Fail{(code, cause)}):
      InputFailure{Lease{device, saved, InputQueue{input, []}, output, display}, code, cause}

def read(lease: Lease, state: Keys.State) -> IO(Input):
  match lease:
    case Lease{device, saved, InputQueue{input, Nil{}}, output, display}:
      do IO<Input>:
        data : File & Result<&1, &1, U32 & String, List<&2, U32>> <- read_terminal(input)
        return decoded(data, device, saved, output, display, state)
    case Lease{device, saved, InputQueue{input, events}, output, display}:
      IO.pure(Input, queued(device, saved, input, output, display, Keys.Batch{state, events}))

def initial_display(art: Artwork.State) -> Display:
  Display{Backgrounds{None{}, None{}}, Mouse.init(), False{}, Mouse.Default{}, art, App.Closed{}}

def with_mouse(display: Display, mouse: Mouse.State) -> Display:
  match display:
    case Display{backgrounds, _, supported, sent, art, app}:
      Display{backgrounds, mouse, supported, sent, art, app}

def set_mouse(lease: Lease, mouse: Mouse.State) -> Lease:
  match lease:
    case Lease{device, saved, input, output, display}:
      Lease{device, saved, input, output, with_mouse(display, mouse)}

def app_menu(display: Display) -> App.Menu:
  match display:
    case Display{_, _, _, _, _, app}:
      app

def set_app_menu_with_status(lease: Lease, +app: App.Menu) -> Bool & Lease:
  match lease:
    case Lease{device, saved, input, output, Display{backgrounds, Mouse.State{point, _, _}, supported, sent, art, previous}}:
      +repaint = App.context_closes(previous, app)
      (repaint, Lease{device, saved, input, output, Display{backgrounds, Mouse.State{point, None{}, None{}}, supported, sent, art, app}})

def set_app_menu(lease: Lease, app: App.Menu) -> Lease:
  match lease:
    case Lease{device, saved, input, output, Display{backgrounds, Mouse.State{point, _, _}, supported, sent, art, _}}:
      Lease{device, saved, input, output, Display{backgrounds, Mouse.State{point, None{}, None{}}, supported, sent, art, app}}

def fit_size(display: Display, size: Layout.Viewport) -> Layout.Viewport:
  match display:
    case Display{_, _, _, _, art, _}:
      Layout.guard_sixel(size, Artwork.sixel_only(art))

def keyboard(lease: Lease) -> Lease:
  match lease:
    case Lease{device, saved, input, output, Display{backgrounds, mouse, supported, sent, art, app}}:
      Lease{device, saved, input, output, Display{backgrounds, Mouse.clear_clicks(mouse), supported, sent, art, app}}

def pop_pointer(shape: Mouse.Shape) -> String:
  match shape:
    case Mouse.Default{}:
      ""
    case _:
      Palette.sequence("22;<")

def push_pointer(shape: Mouse.Shape) -> String:
  match shape:
    case Mouse.Default{}:
      ""
    case Mouse.Hand{}:
      Palette.sequence("22;>pointer")

def pointer_change(+display: Display, regions: List<&2, Mouse.Region>) -> +Sigma<String, _ => Display>:
  match display:
    case Display{backgrounds, +mouse, +supported, +sent, art, app}:
      +next = Bool.pick(Mouse.Shape, supported, Mouse.pointer(mouse, regions), Mouse.Default{})
      +text = Bool.pick(String, Mouse.same_shape(sent, next), "", pop_pointer(sent) ++ push_pointer(next))
      (text, Display{backgrounds, mouse, supported, next, art, app})

def update_backgrounds(reply: Palette.Reply, backgrounds: Backgrounds) -> Backgrounds:
  match reply backgrounds:
    case Palette.Report{0, black} Backgrounds{_, default_bg}:
      Backgrounds{Some{black}, default_bg}
    case Palette.DefaultReport{default_bg} Backgrounds{black, _}:
      Backgrounds{black, Some{default_bg}}
    case _ current:
      current

def record_reply(lease: Lease, reply: Palette.Reply) -> Lease:
  match lease reply:
    case Lease{device, saved, input, output, Display{backgrounds, mouse, _, sent, art, app}} Palette.PointerReport{supported}:
      Lease{device, saved, input, output, Display{backgrounds, mouse, supported, sent, art, app}}
    case Lease{device, saved, input, output, Display{backgrounds, mouse, supported, sent, art, app}} other:
      Lease{device, saved, input, output, Display{update_backgrounds(other, backgrounds), mouse, supported, sent, art, app}}

def record_graphics(lease: Lease, reply: Graphics.Reply) -> Lease:
  match lease:
    case Lease{device, saved, input, output, Display{backgrounds, mouse, supported, sent, art, app}}:
      Lease{device, saved, input, output, Display{backgrounds, mouse, supported, sent, Artwork.observe(art, reply), app}}

def size_parsed(size: Maybe<&2, Layout.Viewport>) -> Result<&2, &2, String, Layout.Viewport>:
  match size:
    case Some{viewport}:
      Done{viewport}
    case None{}:
      Fail{"stty returned an invalid terminal size."}

def size_reply(result: Probe.ProcessResult) -> Result<&2, &2, String, Layout.Viewport>:
  match result:
    case Probe.ProcessResult{0, text, _}:
      size_parsed(Layout.stty_viewport(text))
    case Probe.ProcessResult{_, _, cause}:
      Fail{"Could not read terminal size: " ++ cause}

def size(device: String) -> IO(Result<&2, &2, String, Layout.Viewport>):
  do IO<Result<&2, &2, String, Layout.Viewport>>:
    result : Probe.ProcessResult <- Probe.stty(device, ["size"])
    return size_reply(result)

def enter_screen() -> String:
  Terminal.csi("?1049h") ++ Terminal.csi("?25l") ++ Terminal.csi("?1006h") ++ Terminal.csi("?1003h") ++ Terminal.csi(">1u") ++ Palette.queries(1n, 0) ++ Palette.sequence("11;?") ++ Palette.sequence("22;?pointer") ++ Graphics.probe()

def leave_screen(shape: Mouse.Shape) -> String:
  pop_pointer(shape) ++ Terminal.csi("<u") ++ Terminal.csi("?1003l") ++ Terminal.csi("?1006l") ++ Terminal.csi("0m") ++ Terminal.csi("?25h") ++ Terminal.csi("?1049l")

def restore_failure(restored: Probe.ProcessResult, cause: String) -> String:
  match restored:
    case Probe.ProcessResult{0, _, _}:
      cause
    case Probe.ProcessResult{_, _, detail}:
      cause ++ "; could not restore terminal settings: " ++ detail

def finish_restore(restored: Probe.ProcessResult) -> Result<&2, &2, String, Unit>:
  match restored:
    case Probe.ProcessResult{0, _, _}:
      Done{Unit{}}
    case Probe.ProcessResult{_, _, detail}:
      Fail{"Could not restore terminal settings: " ++ detail}

def show_leave(result: File & Result<&1, &1, U32 & String, Unit>, restored: Probe.ProcessResult) -> IO(Result<&2, &2, String, Unit>):
  match result:
    case (output, Done{_}):
      do IO<Result<&2, &2, String, Unit>>:
        File.close(output)
        return finish_restore(restored)
    case (output, Fail{(_, cause)}):
      do IO<Result<&2, &2, String, Unit>>:
        File.close(output)
        return Fail{restore_failure(restored, "Could not leave fullscreen: " ++ cause)}

def release(lease: Lease) -> IO(Result<&2, &2, String, Unit>):
  match lease:
    case Lease{device, saved, InputQueue{input, _}, output, Display{_, _, _, shape, art, _}}:
      do IO<Result<&2, &2, String, Unit>>:
        erase : String <- Artwork.close(art)
        File.close(input)
        restored : Probe.ProcessResult <- Probe.stty(device, [saved])
        left : File & Result<&1, &1, U32 & String, Unit> <- File.write(output, erase ++ leave_screen(shape))
        show_leave(left, restored)

def open_failure(input: File, output: File, cause: String) -> IO(Result<&2, &1, String, Lease>):
  do IO<Result<&2, &1, String, Lease>>:
    File.close(input)
    File.close(output)
    return Fail{cause}

def entry_error(cleaned: Result<&2, &2, String, Unit>, cause: String) -> Result<&2, &1, String, Lease>:
  match cleaned:
    case Done{_}:
      Fail{"Could not enter fullscreen: " ++ cause}
    case Fail{detail}:
      Fail{"Could not enter fullscreen: " ++ cause ++ "; " ++ detail}

def entered(reply: File & Result<&1, &1, U32 & String, Unit>, device: String, saved: String, input: File, art: Artwork.State) -> IO(Result<&2, &1, String, Lease>):
  match reply:
    case (output, Done{_}):
      IO.pure(Result<&2, &1, String, Lease>, Done{Lease{device, saved, InputQueue{input, []}, output, initial_display(art)}})
    case (output, Fail{(_, cause)}):
      do IO<Result<&2, &1, String, Lease>>:
        cleaned : Result<&2, &2, String, Unit> <- release(Lease{device, saved, InputQueue{input, []}, output, initial_display(art)})
        return entry_error(cleaned, cause)

def configured(result: Probe.ProcessResult, +device: String, +saved: String, input: File, output: File, family: Catalog.AddressFamily) -> IO(Result<&2, &1, String, Lease>):
  match result:
    case Probe.ProcessResult{0, _, _}:
      do IO<Result<&2, &1, String, Lease>>:
        art : Artwork.State <- Artwork.open(family)
        written : File & Result<&1, &1, U32 & String, Unit> <- File.write(output, enter_screen())
        entered(written, device, saved, input, art)
    case Probe.ProcessResult{_, _, cause}:
      do IO<Result<&2, &1, String, Lease>>:
        restored : Probe.ProcessResult <- Probe.stty(device, [saved])
        open_failure(input, output, restore_failure(restored, "Could not set raw terminal mode: " ++ cause))

def settings(result: Probe.ProcessResult, +device: String, input: File, output: File, family: Catalog.AddressFamily) -> IO(Result<&2, &1, String, Lease>):
  match result:
    case Probe.ProcessResult{0, saved, _}:
      do IO<Result<&2, &1, String, Lease>>:
        raw : Probe.ProcessResult <- Probe.stty(device, ["raw", "-echo", "min", "0", "time", "1"])
        configured(raw, device, String.trim(saved), input, output, family)
    case Probe.ProcessResult{_, _, cause}:
      open_failure(input, output, "Could not save terminal settings: " ++ cause)

def detected(found: Maybe<&2, String>, input: File, output: File, family: Catalog.AddressFamily) -> IO(Result<&2, &1, String, Lease>):
  match found:
    case None{}:
      open_failure(input, output, "Fullscreen needs a shared foreground terminal for input and output.")
    case Some{+device}:
      do IO<Result<&2, &1, String, Lease>>:
        saved : Probe.ProcessResult <- Probe.stty(device, ["-g"])
        settings(saved, device, input, output, family)

def acquire(input: File, output: File, family: Catalog.AddressFamily) -> IO(Result<&2, &1, String, Lease>):
  do IO<Result<&2, &1, String, Lease>>:
    found : Maybe<&2, String> <- Probe.foreground_device()
    detected(found, input, output, family)
