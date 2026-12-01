import Base
import ../history.bend as History
import ../library.bend as Library
import ../controls.bend as Controls
import ../ytmusic.bend as Music
import ../selection.bend as Selection

type Intent is Data:
  Back{}
  Forward{}
  Select{movement: Selection.Move}

def current_page(trail: History.Trail, db: Library.Library) -> History.Page:
  History.materialize(History.current(trail), db)

def queue_of(page: History.Page) -> Controls.Queue:
  match page:
    case History.Page{_, History.Found{items, index, _, _, _}}:
      Controls.capture(items, index)
    case _:
      Controls.Queue{[], 0n}

def navigate(intent: Maybe<&2, Intent>, trail: History.Trail, visible: Nat, db: Library.Library) -> History.Trail:
  match intent:
    case Some{Back{}}:
      History.back(trail)
    case Some{Forward{}}:
      History.forward(trail)
    case Some{Select{movement}}:
      History.position(trail, db, History.SelectRow{movement}, visible)
    case None{}:
      trail

def toward_end(intent: Maybe<&2, Intent>) -> Bool:
  match intent:
    case Some{Select{movement}}:
      Selection.toward_end(movement)
    case _:
      False{}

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
