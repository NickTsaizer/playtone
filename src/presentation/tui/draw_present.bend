import Base
import ../../app_menu.bend as App
import ../../artwork.bend as Artwork
import ../../cover_state.bend as Covers
import ../../frame.bend as Frame
import ../../layout.bend as Layout
import ../../mouse.bend as Mouse
import ../../player_panel.bend as Panel
import ../../terminal.bend as Terminal
import ../../tty_session.bend as Tty
import ../../tui_view.bend as View
import ./render_types.bend as Render
import ./view_model.bend as ViewModel

type RenderJob is Data:
  RenderJob{app: App.Menu, size: Layout.Viewport, view: ViewModel.View, background: String, geo: Panel.Geometry, mouse: Mouse.State, regions: List<&2, Mouse.Region>, notice: String, now: Nat, details: View.Details}

def paint_job(job: RenderJob) -> Frame.Painted:
  match job:
    case RenderJob{app, size, view, background, geo, mouse, regions, notice, now, details}:
      App.paint(app, View.render(size, view, background, geo, mouse, regions, notice, now, details))

def output_result(reply: File & Result<&1, &1, U32 & String, Unit>, frame: Frame.Painted, device: String, saved: String, input: Tty.InputQueue, display: Tty.Display) -> IO(Render.DrawResult):
  match reply:
    case (output, Done{_}):
      IO.pure(Render.DrawResult, Render.Drawn{Tty.Lease{device, saved, input, output, display}, frame})
    case (output, Fail{(code, cause)}):
      IO.pure(Render.DrawResult, Render.Failed{Tty.Lease{device, saved, input, output, display}, code, cause})

def write_frame(empty: Bool, text: String, +frame: Frame.Painted, lease: Tty.Lease) -> IO(Render.DrawResult):
  match empty lease:
    case True{} current:
      IO.pure(Render.DrawResult, Render.Drawn{current, frame})
    case False{} Tty.Lease{device, saved, input, output, display}:
      do IO<Render.DrawResult>:
        result : File & Result<&1, &1, U32 & String, Unit> <- File.write(output, text)
        output_result(result, frame, device, saved, input, display)

def finish_render(update: +Sigma<String, _ => Tty.Display>, +frame: Frame.Painted, painted: Maybe<&2, Frame.Painted>, erase: String, draw: String, lease: Tty.Lease) -> IO(Render.DrawResult):
  match update lease:
    case (pointer, display) Tty.Lease{device, saved, input, output, _}:
      +text = pointer ++ erase ++ Frame.paint(painted, frame) ++ draw
      current : Tty.Lease = Tty.Lease{device, saved, input, output, display}
      write_frame(String.is_empty(text), text, frame, current)

def render_prepared(prepared: Render.Prepared, update: Covers.Update) -> IO(Render.DrawResult):
  match prepared update:
    case Render.Prepared{Tty.Lease{device, saved, input, output, Tty.Display{Tty.Backgrounds{+black, +default_bg}, +mouse, supported, sent, _, +app}}, size, painted, +view, +notice, Artwork.Slot{row, column, cols, rows, under_border}, geo, +regions, now}
         Covers.Update{+next, image, player_image, erase, draw}:
      +display : Tty.Display = Tty.Display{Tty.Backgrounds{black, default_bg}, mouse, supported, sent, next, app}
      +background = View.dim_background(black, default_bg)
      job : RenderJob = RenderJob{app, size, view, background, geo, mouse, regions, notice, now, View.Details{ViewModel.selected_entry(view), rows, image, background, player_image, ViewModel.view_lyrics(view)}}
      frame : Frame.Painted = paint_job(job)
      lease : Tty.Lease = Tty.Lease{device, saved, input, output, display}
      finish_render(Tty.pointer_change(display, regions), frame, painted, erase, draw ++ App.render(app), lease)

def render(prepared: Render.Prepared, update: Covers.Update) -> IO(Render.DrawResult):
  render_prepared(prepared, update)
