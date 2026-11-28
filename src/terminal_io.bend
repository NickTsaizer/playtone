import Base
import ./errors.bend as Errors

def checked_open(result: Result<&1, &1, U32 & String, File>, stream: String) -> IO(File):
  match result:
    case Done{file}:
      IO.pure(File, file)
    case Fail{(code, cause)}:
      Errors.die(File, "terminal open", code, "Terminal " ++ stream ++ ": " ++ cause)

def open_stream(path: String, mode: String, stream: String) -> IO(File):
  do IO<File>:
    result : Result<&1, &1, U32 & String, File> <- File.open(path, mode)
    checked_open(result, stream)

def checked_write(result: File & Result<&1, &1, U32 & String, Unit>) -> IO(File):
  match result:
    case (file, Done{_}):
      IO.pure(File, file)
    case (file, Fail{(code, cause)}):
      do IO<File>:
        File.close(file)
        Errors.die(File, "terminal write", code, "Terminal output: " ++ cause)

def write(file: File, text: String) -> IO(File):
  do IO<File>:
    result : File & Result<&1, &1, U32 & String, Unit> <- File.write(file, text)
    checked_write(result)
