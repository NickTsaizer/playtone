import Base
import ../../app_menu.bend as App
import ../../artwork.bend as Artwork
import ../../catalog.bend as Catalog
import ../../cover_state.bend as Covers
import ../../frame.bend as Frame
import ../../layout.bend as Layout
import ../../list_pointer.bend as Lists
import ../../mouse.bend as Mouse
import ../../player_panel.bend as Panel
import ../../tty_session.bend as Tty
import ./render_types.bend as Render
import ./view_model.bend as ViewModel

def regions_for(allowed: Bool, app: App.Menu, layout: Layout.Frame, view: ViewModel.View, geo: Panel.Geometry, bar: Panel.Bar, status: String) -> List<&2, Mouse.Region>:
  match allowed app:
    case False{} _:
      []
    case True{} App.Closed{}:
      App.button() <> List.append(&2, Mouse.Region, Panel.regions_for(True{}, True{}, geo, bar), Lists.regions(layout, view, status))
    case True{} _:
      App.regions(app)

def app_of(lease: Tty.Lease) -> App.Menu:
  match lease:
    case Tty.Lease{_, _, _, _, Tty.Display{_, _, _, _, _, app}}:
      app

def art_of(lease: Tty.Lease) -> Covers.State:
  match lease:
    case Tty.Lease{_, _, _, _, Tty.Display{_, _, _, _, art, _}}:
      art

def old_mouse_of(lease: Tty.Lease) -> Mouse.State:
  match lease:
    case Tty.Lease{_, _, _, _, Tty.Display{_, mouse, _, _, _, _}}:
      mouse

def detail_box(lyrics: Bool, place: Artwork.Slot, item: Maybe<&2, Catalog.Entry>, lookup: Bool) -> Artwork.Box:
  match lyrics:
    case True{}:
      Artwork.Box{place, None{}, ""}
    case False{}:
      ViewModel.artwork_box(place, item, lookup)

def prepare(input: Render.Input) -> Render.Plan:
  match input:
    case Render.Input{Tty.Lease{device, saved, input, output, Tty.Display{backgrounds, old_mouse, pointer_supported, sent, +art, +app}}, +size, +painted, +view, +bar, +notice, detail_lookup, pointer_allowed, +now}:
      +layout : Layout.Frame = Layout.frame(size)
      +geo : Panel.Geometry = Panel.geometry(layout, bar)
      +regions : List<&2, Mouse.Region> = regions_for(pointer_allowed, app, layout, view, geo, bar, notice)
      +mouse : Mouse.State = Mouse.reconcile(old_mouse, regions)
      +place : Artwork.Slot = Artwork.slot(layout)
      +detail : Artwork.Box = detail_box(ViewModel.lyrics_enabled(ViewModel.view_lyrics(view)), place, ViewModel.selected_entry(view), detail_lookup)
      +cover : Artwork.Box = Panel.cover_box(geo, bar)
      +display : Tty.Display = Tty.Display{backgrounds, mouse, pointer_supported, sent, art, app}
      +request : Render.CoverRequest = Render.CoverRequest{art, Bool.not(Frame.same_viewport(painted, size)), detail, cover, now}
      lease : Tty.Lease = Tty.Lease{device, saved, input, output, display}
      prepared : Render.Prepared = Render.Prepared{lease, size, painted, view, notice, place, geo, regions, now}
      Render.Plan{request, prepared}
