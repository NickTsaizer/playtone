import Base
import ../library.bend as Library
import ./library_ports.bend as Ports

type Opened is Data:
  Opened{directory: String, data: Library.Library}

type Import is Data:
  Imported{commit: Ports.Commit}
  ImportRejected{cause: String}

def opened(result: Result<&2, &2, String, Library.Library>, directory: String) -> Result<&2, &2, String, Opened>:
  match result:
    case Done{db}:
      Done{Opened{directory, db}}
    case Fail{cause}:
      Fail{"Library: " ++ cause}

def open(~load: Ports.Load(), directory: Result<&2, &2, String, String>) -> IO(Result<&2, &2, String, Opened>):
  match directory:
    case Done{+path}:
      do IO<Result<&2, &2, String, Opened>>:
        result : Result<&2, &2, String, Library.Library> <- load(path)
        return opened(result, path)
    case Fail{cause}:
      IO.pure(Result<&2, &2, String, Opened>, Fail{cause})

def import_drift(~update: Ports.Update(), parsed: Result<&2, &2, String, Library.Command>, path: String) -> IO(Import):
  match parsed:
    case Done{command}:
      do IO<Import>:
        committed : Ports.Commit <- update(path, command)
        return Imported{committed}
    case Fail{cause}:
      IO.pure(Import, ImportRejected{cause})
