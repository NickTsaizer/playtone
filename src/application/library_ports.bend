import Base
import ../library.bend as Library

type Commit is Data:
  Saved{data: Library.Library, warning: String}
  SaveFailed{cause: String}

def Load() -> Type:
  String -> IO(Result<&2, &2, String, Library.Library>)

# Apply the command to the latest committed snapshot under the repository lock.
def Update() -> Type:
  String -> Library.Command -> IO(Commit)
