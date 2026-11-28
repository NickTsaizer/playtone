import Base
import ../src/errors.bend as Errors

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, label)

def read_text(pair: File & Result<&1, &1, U32 & String, String>) -> IO(String):
  (file, result) = pair
  do IO<String>:
    File.close(file)
    IO.try(String, IO.pure(Result<&1, &1, U32 & String, String>, result))

def snapshot(path: String) -> IO(String):
  do IO<String>:
    file : File <- IO.try(File, File.open(path, "r"))
    result : File & Result<&1, &1, U32 & String, String> <- File.read(file, 16384)
    read_text(result)

def command_result(result: U32 & (String & String)) -> IO(String):
  (code, (out, cause)) = result
  do IO<String>:
    expect(U32.is_eq(code, 0), cause)
    return String.trim(out)

def command(bin: String, args: List<String>) -> IO(String):
  do IO<String>:
    result : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run(bin, args, "", 4096, 2000))
    command_result(result)

def append(remaining: Nat, +writer: String) -> IO(Unit):
  match remaining:
    case 0n:
      IO.pure(Unit, Unit{})
    case 1n+left:
      do IO<Unit>:
        Errors.write_error_log(writer, "Complete concurrent entry.")
        append(left, writer)

def check_records(+text: String) -> IO(Unit):
  do IO<Unit>:
    expect(Nat.is_eq(List.length(&2, String, String.lines(String.trim_end(text))), 33n), "Concurrent records were dropped, split, or overwritten.")
    expect(String.contains(text, "fixture: причи́на at [redacted] | Full second line | [redacted]"), "Diagnostic was clipped, not redacted, or lost its second line.")
    expect(Bool.not(String.contains(text, "private-secret") || String.contains(text, SCon{Char.from_u32(27), ""})), "Log contains a credential or terminal escape.")
    expect(String.contains(text, "writer a: Complete concurrent entry.") && String.contains(text, "writer b: Complete concurrent entry.") && String.contains(text, "writer c: Complete concurrent entry.") && String.contains(text, "writer d: Complete concurrent entry."), "A writer did not append its records.")

def run(+dir: String) -> IO(Unit):
  do IO<Unit>:
    +path : String = dir ++ "/playtone/errors.log"
    Errors.write_error_log("fixture", "причи́на at https://fixture.googlevideo.com/audio?sig=private-secret\nFull second line\nAuthorization: Bearer private-secret" ++ SCon{Char.from_u32(27), ""})
    a : Chan(Unit) <- IO.fork(Unit, append(8n, "writer a"))
    b : Chan(Unit) <- IO.fork(Unit, append(8n, "writer b"))
    c : Chan(Unit) <- IO.fork(Unit, append(8n, "writer c"))
    append(8n, "writer d")
    IO.join(Unit, a)
    IO.join(Unit, b)
    IO.join(Unit, c)
    text : String <- snapshot(path)
    check_records(text)
    mode : String <- command("/usr/bin/stat", ["-c", "%a", "--", path])
    expect(String.eq(mode, "600"), "Error log permissions are not private.")

    String <- command("/usr/bin/truncate", ["-s", "1048576", "--", path])
    Errors.write_error_log("rotate", "Newest record stays in errors.log.")
    +current : String <- snapshot(path)
    expect(String.contains(current, "rotate: Newest record stays in errors.log.") && Nat.is_eq(List.length(&2, String, String.lines(String.trim_end(current))), 1n), "Rotation did not start a new log.")
    previous : String <- command("/usr/bin/stat", ["-c", "%s:%a", "--", path ++ ".1"])
    expect(String.eq(previous, "1048576:600"), "Rotation did not retain one private log of the expected size.")
    IO.print("Error log tests passed: concurrent append, UTF-8, redaction, private permissions, and rotation.")

def main() -> IO(Unit):
  do IO<Unit>:
    dir : String <- IO.try(String, IO.get_env("XDG_STATE_HOME"))
    run(dir)
