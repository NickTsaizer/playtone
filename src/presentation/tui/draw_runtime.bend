import Base
import ../../cover_loader.bend as CoverLoader
import ../../cover_state.bend as Covers
import ./render_types.bend as Render
import ./draw_prepare.bend as Prepare
import ./draw_present.bend as Present

def draw_plan(plan: Render.Plan) -> IO(Render.DrawResult):
  match plan:
    case Render.Plan{Render.CoverRequest{state, resized, detail, cover, now}, prepared}:
      do IO<Render.DrawResult>:
        update : Covers.Update <- CoverLoader.update(state, resized, detail, cover, now)
        Present.render(prepared, update)

def draw(input: Render.Input) -> IO(Render.DrawResult):
  draw_plan(Prepare.prepare(input))
