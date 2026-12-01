import Base
import ../history.bend as History
import ../keys.bend as Keys
import ../library.bend as Library
import ../controls.bend as Controls
import ../ytmusic.bend as Music

def current_page(trail: History.Trail, db: Library.Library) -> History.Page:
  History.materialize(History.current(trail), db)

def queue_of(page: History.Page) -> Controls.Queue:
  match page:
    case History.Page{_, History.Found{items, index, _, _, _}}:
      Controls.capture(items, index)
    case _:
      Controls.Queue{[], 0n}

def navigate(movement: Bool, key: Keys.Key, trail: History.Trail, visible: Nat, db: Library.Library) -> History.Trail:
  match movement key:
    case _ Keys.Left{}:
      History.back(trail)
    case _ Keys.Right{}:
      History.forward(trail)
    case True{} other:
      History.position(trail, db, History.SelectRow{other}, visible)
    case _ _:
      trail

def open_local(trail: History.Trail, target: Maybe<&2, Library.Target>) -> History.Trail:
  match target:
    case Some{value}:
      History.push(trail, History.Page{History.LocalPage{value}, History.LocalRows{0n, 0n}})
    case None{}:
      trail

def active_local(location: History.Location) -> Maybe<&2, Library.Target>:
  match location:
    case History.LocalPage{target}:
      Some{target}
    case _:
      None{}
