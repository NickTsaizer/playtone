import Base
import ../keys.bend as Keys
import ../selection.bend as Selection
import ../application/navigation.bend as Navigation

def selection_move(key: Keys.Key) -> Maybe<&2, Selection.Move>:
  match key:
    case Keys.Up{}:
      Some{Selection.Previous{}}
    case Keys.Down{}:
      Some{Selection.Next{}}
    case Keys.PageUp{}:
      Some{Selection.PreviousPage{}}
    case Keys.PageDown{}:
      Some{Selection.NextPage{}}
    case Keys.Home{}:
      Some{Selection.First{}}
    case Keys.End{}:
      Some{Selection.Last{}}
    case _:
      None{}

def movement_intent(found: Maybe<&2, Selection.Move>) -> Maybe<&2, Navigation.Intent>:
  match found:
    case Some{movement}:
      Some{Navigation.Select{movement}}
    case None{}:
      None{}

def navigation_intent(key: Keys.Key) -> Maybe<&2, Navigation.Intent>:
  match key:
    case Keys.Left{}:
      Some{Navigation.Back{}}
    case Keys.Right{}:
      Some{Navigation.Forward{}}
    case _:
      movement_intent(selection_move(key))
