import Base
import ../src/application/library_ports.bend as Ports
import ../src/infrastructure/library_repository.bend as Store
import ../src/infrastructure/storage_io.bend as Storage
import ../src/library.bend as Library
import ../src/ytmusic.bend as Music

def require_command(result: Result<&2, &2, String, String>) -> IO(Unit):
  match result:
    case Done{_}:
      IO.pure(Unit, Unit{})
    case Fail{error}:
      IO.die(Unit, 1, error)

def verify_saved(result: Ports.Commit) -> IO(Unit):
  match result:
    case Ports.Saved{_, ""}:
      IO.pure(Unit, Unit{})
    case Ports.Saved{_, warning}:
      IO.die(Unit, 1, warning)
    case Ports.SaveFailed{cause}:
      IO.die(Unit, 1, cause)

def expect_failed(result: Ports.Commit) -> IO(Unit):
  match result:
    case Ports.SaveFailed{_}:
      IO.pure(Unit, Unit{})
    case Ports.Saved{_, _}:
      IO.die(Unit, 1, "A failed library mutation claimed to save.")

def verify_reload(result: Result<&2, &2, String, Library.Library>) -> IO(Unit):
  match result:
    case Done{Library.Library{2, Nil{}, Nil{}, Library.Playlist{1, "Mixtape", Nil{}} <> Nil{}}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Restart did not load the previous committed library.")

def expect_rename_failure(result: Result<&2, &2, String, Unit>) -> IO(Unit):
  match result:
    case Fail{+cause}:
      require_command(Bool.pick(Result<&2, &2, String, String>, String.starts_with(cause, "Could not replace library:"), Done{""}, Fail{cause}))
    case Done{_}:
      IO.die(Unit, 1, "Save unexpectedly replaced a directory.")

def checked_write(pair: File & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (f, result) = pair
  do IO<Unit>:
    File.close(f)
    IO.try(Unit, IO.pure(Result<&1, &1, U32 & String, Unit>, result))

def write_file(name: String, text: String) -> IO(Unit):
  do IO<Unit>:
    file : File <- IO.try(File, File.open(name, "x"))
    result : File & Result<&1, &1, U32 & String, Unit> <- File.write(file, text)
    checked_write(result)

def expect_exact(pair: File & Result<&1, &1, U32 & String, String>, +wanted: String) -> IO(Unit):
  (file, result) = pair
  do IO<Unit>:
    File.close(file)
    actual : String <- IO.try(String, IO.pure(Result<&1, &1, U32 & String, String>, result))
    require_command(Bool.pick(Result<&2, &2, String, String>, String.eq(actual, wanted), Done{""}, Fail{"A rejected save changed the old file."}))

def verify_file(path: String, contents: String) -> IO(Unit):
  do IO<Unit>:
    file : File <- IO.try(File, File.open(path, "r"))
    read : File & Result<&1, &1, U32 & String, String> <- File.read(file, 2048)
    expect_exact(read, contents)

def suite(+scratch: String) -> IO(Unit):
  do IO<Unit>:
    +normal : String = scratch ++ "/normal"
    saved : Ports.Commit <- Store.update(normal, Library.CreatePlaylist{"Mixtape"})
    verify_saved(saved)
    reloaded : Result<&2, &2, String, Library.Library> <- Store.load(normal)
    verify_reload(reloaded)

    +lock : String = normal ++ "/.library-lock"
    made : Result<&2, &2, String, String> <- Storage.command("/usr/bin/mkdir", ["--", lock])
    require_command(made)
    rejected : Ports.Commit <- Store.update(normal, Library.RenamePlaylist{1, "Changed"})
    expect_failed(rejected)
    previous : Result<&2, &2, String, Library.Library> <- Store.load(normal)
    verify_reload(previous)
    removed : Result<&2, &2, String, String> <- Storage.command("/usr/bin/rmdir", ["--", lock])
    require_command(removed)

    +invalid : Music.Track = Music.Track{Music.TrackId{"bad-id"}, "Broken", "", None{}, None{}, None{}}
    rejected_import : Ports.Commit <- Store.update(normal, Library.ImportPlaylists{[Library.ImportedPlaylist{"Must not persist", []}, Library.ImportedFavorites{[invalid]}]})
    expect_failed(rejected_import)
    verify_file(Store.file_name(normal), Store.encode(Library.Library{2, [], [], [Library.Playlist{1, "Mixtape", []}]}))
    after_import : Result<&2, &2, String, Library.Library> <- Store.load(normal)
    verify_reload(after_import)

    +corrupt : String = scratch ++ "/corrupt"
    made_corrupt : Result<&2, &2, String, String> <- Storage.command("/usr/bin/mkdir", ["--", corrupt])
    require_command(made_corrupt)
    write_file(Store.file_name(corrupt), "keep this bad file\n")
    rejected_corrupt : Ports.Commit <- Store.update(corrupt, Library.CreatePlaylist{"Should not write"})
    expect_failed(rejected_corrupt)
    verify_file(Store.file_name(corrupt), "keep this bad file\n")

    +wrong_type : String = scratch ++ "/directory-target"
    +target : String = Store.file_name(wrong_type)
    made_target : Result<&2, &2, String, String> <- Storage.command("/usr/bin/mkdir", ["-p", "--", target])
    require_command(made_target)
    write_file(target ++ "/sentinel", "preserve\n")
    failed_rename : Result<&2, &2, String, Unit> <- Store.persist(wrong_type, Library.empty())
    expect_rename_failure(failed_rename)
    verify_file(target ++ "/sentinel", "preserve\n")
    IO.print("Library storage integration tests passed.")

def args(values: List<String>) -> IO(Unit):
  match values:
    case _ <> scratch <> Nil{}:
      suite(scratch)
    case _:
      IO.die(Unit, 2, "Pass an empty absolute scratch directory.")

def main() -> IO(Unit):
  do IO<Unit>:
    values : List<String> <- IO.args()
    args(values)
