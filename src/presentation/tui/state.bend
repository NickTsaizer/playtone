import Base
import ../../history.bend as History
import ../../layout.bend as Layout
import ../../frame.bend as Frame
import ../../keys.bend as Keys
import ../../library_menu.bend as Menu
import ../../tty_session.bend as Tty
import ../../application/playback_coordinator.bend as PlaybackCoordinator
import ../../application/catalog_service.bend as CatalogService

type Browser is Data:
  Browser{trail: History.Trail, draft: Maybe<&2, String>, editor_notice: String, menu: Menu.Menu}

type Session is Type:
  Session{lease: Tty.Lease, +size: Layout.Viewport, resize_at: Nat, painted: Maybe<&2, Frame.Painted>, keys: Keys.State, browser: Browser, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound}

type Outcome is Type:
  Continue{session: Session}
  ExitTui{lease: Tty.Lease, lookup: CatalogService.State, sound: PlaybackCoordinator.Sound, code: U32, cause: String}
