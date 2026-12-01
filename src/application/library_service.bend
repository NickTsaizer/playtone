import Base
import ../drift_import.bend as Drift
import ../library.bend as Library
import ../library_store.bend as Store

type Commit is Data:
  Saved{data: Library.Library, warning: String}
  SaveFailed{cause: String}

type Import is Data:
  Imported{commit: Commit}
  ImportRejected{cause: String}

def from_commit(result: Store.Commit) -> Commit:
  match result:
    case Store.Saved{data, warning}:
      Saved{data, warning}
    case Store.SaveFailed{cause}:
      SaveFailed{cause}

def directory() -> IO(Result<&2, &2, String, String>):
  Store.directory()

def load(path: String) -> IO(Result<&2, &2, String, Library.Library>):
  Store.load(path)

def update(path: String, command: Library.Command) -> IO(Commit):
  do IO<Commit>:
    result : Store.Commit <- Store.update(path, command)
    return from_commit(result)

def import_command(result: Result<&2, &2, String, Library.Command>, path: String) -> IO(Import):
  match result:
    case Done{command}:
      do IO<Import>:
        committed : Commit <- update(path, command)
        return Imported{committed}
    case Fail{cause}:
      IO.pure(Import, ImportRejected{cause})

def import_drift(path: String) -> IO(Import):
  do IO<Import>:
    parsed : Result<&2, &2, String, Library.Command> <- Drift.read()
    answer : Import <- import_command(parsed, path)
    return answer
