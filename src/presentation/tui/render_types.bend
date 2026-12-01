import Base
import ../../cover_state.bend as Covers
import ../../artwork.bend as Artwork
import ../../frame.bend as Frame
import ../../layout.bend as Layout
import ../../mouse.bend as Mouse
import ../../player_panel.bend as Panel
import ../../tty_session.bend as Tty
import ./view_model.bend as ViewModel

type Input is Type:
  Input{lease: Tty.Lease, size: Layout.Viewport, painted: Maybe<&2, Frame.Painted>, view: ViewModel.View, bar: Panel.Bar, notice: String, detail_lookup: Bool, pointer_allowed: Bool, now: Nat}

type CoverRequest is Data:
  CoverRequest{state: Covers.State, resized: Bool, detail: Artwork.Box, cover: Artwork.Box, now: Nat}

type Prepared is Type:
  Prepared{lease: Tty.Lease, size: Layout.Viewport, painted: Maybe<&2, Frame.Painted>, view: ViewModel.View, notice: String, place: Artwork.Slot, geo: Panel.Geometry, regions: List<&2, Mouse.Region>, now: Nat}

type Plan is Type:
  Plan{cover: CoverRequest, prepared: Prepared}

type DrawResult is Type:
  Drawn{lease: Tty.Lease, frame: Frame.Painted}
  Failed{lease: Tty.Lease, code: U32, cause: String}
