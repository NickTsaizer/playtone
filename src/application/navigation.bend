import Base
import ../history.bend as History
import ../catalog.bend as Catalog
import ../library.bend as Library
import ../queue.bend as Queue
import ../ytmusic.bend as Music
import ../selection.bend as Selection

type Intent is Data:
  Back{}
  Forward{}
  Select{movement: Selection.Move}

def current_page(trail: History.Trail, db: Library.Library) -> History.Page:
  History.materialize(History.current(trail), db)

def queue_from_projection(projection: List<&2, Music.Track> & Nat) -> Queue.Queue:
  match projection:
    case (tracks, selected):
      Queue.create(tracks, selected)

def queue_of(page: History.Page) -> Queue.Queue:
  match page:
    case History.Page{_, History.Found{items, index, _, _, _}}:
      queue_from_projection(Catalog.songs_and_index(index, items))
    case _:
      Queue.Queue{[], 0n}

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
