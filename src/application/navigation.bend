import Base
import ../history.bend as History
import ../catalog.bend as Catalog
import ../library.bend as Library
import ../ytmusic.bend as Music
import ../selection.bend as Selection

type Intent is Data:
  Back{}
  Forward{}
  Select{movement: Selection.Move}

def current_page(trail: History.Trail, db: Library.Library) -> History.Page:
  History.materialize(History.current(trail), db)

def playback_rows(page: History.Page) -> List<&2, Music.Track> & Nat:
  match page:
    case History.Page{_, History.Found{items, index, _, _, _}}:
      Catalog.songs_and_index(index, items)
    case _:
      ([], 0n)

def toward_end(intent: Maybe<&2, Intent>) -> Bool:
  match intent:
    case Some{Select{movement}}:
      Selection.toward_end(movement)
    case _:
      False{}

def local_page(target: Library.Target) -> History.Page:
  History.Page{History.LocalPage{target}, History.LocalRows{0n, 0n}}

def active_local(location: History.Location) -> Maybe<&2, Library.Target>:
  match location:
    case History.LocalPage{target}:
      Some{target}
    case _:
      None{}
