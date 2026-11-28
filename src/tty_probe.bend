import Base
import ./errors.bend as Errors
import ./color.bend as Color
import ./palette.bend as Palette
import ./terminal.bend as Terminal

type Probe is Type:
  Probed{input: File, output: File, palette: Color.Palette, default_bg: Maybe<&2, Color.Rgb>, typed: String}

type ProcessResult is Type:
  ProcessResult{status: U32, output: String, error: String}

type ReadState is Type:
  Reading{file: File, capture: Palette.Capture}
  Finished{file: File, capture: Palette.Capture}
  ReadFailed{file: File, code: U32, cause: String}

def command_result(result: Result<&1, &1, U32 & String, U32 & (String & String)>) -> ProcessResult:
  match result:
    case Done{(status, (out, err))}:
      ProcessResult{status, out, err}
    case Fail{(status, cause)}:
      ProcessResult{status, "", cause}

def command(program: String, args: List<String>) -> IO(ProcessResult):
  do IO<ProcessResult>:
    result : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run(program, args, "", 4096, 500)
    return command_result(result)

def stty(device: String, args: List<String>) -> IO(ProcessResult):
  command("/usr/bin/stty", "-F" <> device <> args)

def valid_session(tty: String, group: String, foreground: String) -> Bool:
  Bool.not(String.eq(tty, "0")) && String.eq(group, foreground)

def foreground(fields: List<&2, String>) -> Bool:
  match fields:
    case _ <> _ <> group <> _ <> tty <> fg <> _:
      valid_session(tty, group, fg)
    case _:
      False{}

def session_tail(parts: List<&2, String>) -> Bool:
  match parts:
    case tail <> _:
      foreground(String.split(String.trim(tail), ' '))
    case Nil{}:
      False{}

def input_path(active: Bool, pid: Maybe<&2, U32>) -> Maybe<&2, String>:
  match active pid:
    case True{} Some{number}:
      Some{"/proc/" ++ U32.show(number) ++ "/fd/"}
    case _ _:
      None{}

def fd_prefix(fields: List<&2, String>, active: Bool) -> Maybe<&2, String>:
  match fields:
    case pid <> _:
      input_path(active, U32.read(pid))
    case Nil{}:
      None{}

def proc_stat(result: Result<&1, &1, U32 & String, String>) -> Maybe<&2, String>:
  match result:
    case Done{+line}:
      fd_prefix(String.split(line, ' '), session_tail(List.reverse(&2, String, String.split(line, ')'))))
    case Fail{_}:
      None{}

def read_session(pair: File & Result<&1, &1, U32 & String, String>) -> IO(Maybe<&2, String>):
  (file, result) = pair
  do IO<Maybe<&2, String>>:
    File.close(file)
    return proc_stat(result)

def session(opened: Result<&1, &1, U32 & String, File>) -> IO(Maybe<&2, String>):
  match opened:
    case Done{file}:
      do IO<Maybe<&2, String>>:
        pair : File & Result<&1, &1, U32 & String, String> <- File.read_line(file, 4096)
        read_session(pair)
    case Fail{_}:
      IO.pure(Maybe<&2, String>, None{})

def same_device(paths: List<&2, String>) -> Bool:
  match paths:
    case input <> output <> Nil{}:
      String.eq(input, output)
    case _:
      False{}

def device_if_same(same: Bool, device: String) -> Maybe<&2, String>:
  match same:
    case True{}:
      Some{device}
    case False{}:
      None{}

def terminal_paths(result: ProcessResult, device: String) -> Maybe<&2, String>:
  match result:
    case ProcessResult{0, paths, _}:
      device_if_same(same_device(String.lines(String.trim_end(paths))), device)
    case _:
      None{}

def device(prefix: Maybe<&2, String>) -> IO(Maybe<&2, String>):
  match prefix:
    case None{}:
      IO.pure(Maybe<&2, String>, None{})
    case Some{+path}:
      do IO<Maybe<&2, String>>:
        found : ProcessResult <- command("/usr/bin/readlink", [path ++ "0", path ++ "1"])
        return terminal_paths(found, path ++ "0")

def read_byte(pair: File & Result<&1, &1, U32 & String, List<&2, U32>>, capture: Palette.Capture) -> ReadState:
  match pair:
    case (file, Done{byte <> _}):
      Reading{file, Palette.feed_byte(byte, capture)}
    case (file, Done{Nil{}}):
      Finished{file, capture}
    case (file, Fail{(code, cause)}):
      ReadFailed{file, code, cause}

def should_read(capture: Palette.Capture, before_deadline: Bool) -> Bool:
  match capture:
    case Palette.Captured{_, _, _, interrupted}:
      Bool.not(interrupted) && before_deadline

def sample_if(read: Bool, file: File, capture: Palette.Capture) -> IO(ReadState):
  match read:
    case False{}:
      IO.pure(ReadState, Finished{file, capture})
    case True{}:
      do IO<ReadState>:
        pair : File & Result<&1, &1, U32 & String, List<&2, U32>> <- File.read_bytes(file, 1)
        return read_byte(pair, capture)

def sample(file: File, +capture: Palette.Capture, deadline: Nat, now: Nat) -> IO(ReadState):
  sample_if(should_read(capture, Nat.is_lt(now, deadline)), file, capture)

def collect(fuel: Nat, state: ReadState, +deadline: Nat) -> IO(ReadState):
  match fuel state:
    case 1n+rest Reading{file, capture}:
      do IO<ReadState>:
        now : Nat <- IO.now()
        next : ReadState <- sample(file, capture, deadline, now)
        collect(rest, next, deadline)
    case _ result:
      IO.pure(ReadState, result)

def probe_failure(code: U32, cause: String) -> IO(Probe):
  match code:
    case 130:
      IO.die(Probe, 130, cause)
    case error:
      Errors.die(Probe, "palette probe", error, cause)

def abort(input: File, output: File, code: U32, cause: String) -> IO(Probe):
  do IO<Probe>:
    File.close(input)
    File.close(output)
    probe_failure(code, cause)

def captured(capture: Palette.Capture, input: File, output: File) -> IO(Probe):
  match capture:
    case Palette.Captured{_, _, _, True{}}:
      abort(input, output, 130, "Terminal palette probe interrupted.")
    case Palette.Captured{_, +reports, typed, False{}}:
      IO.pure(Probe, Probed{input, output, Palette.slots(16n, 0, reports), Palette.default_background(reports), String.reverse(typed)})

def finish(result: ReadState, output: File) -> IO(Probe):
  match result:
    case Reading{input, capture}:
      captured(capture, input, output)
    case Finished{input, capture}:
      captured(capture, input, output)
    case ReadFailed{input, code, cause}:
      abort(input, output, code, "Terminal palette probe: " ++ cause)

def restore_result(restored: ProcessResult, result: ReadState, output: File) -> IO(Probe):
  match restored:
    case ProcessResult{0, _, _}:
      finish(result, output)
    case ProcessResult{code, _, cause}:
      Errors.die(Probe, "palette cleanup", code, "Could not restore terminal settings: " ++ cause)

def restore(device: String, saved: String, state: ReadState, output: File) -> IO(Probe):
  do IO<Probe>:
    result : ProcessResult <- stty(device, [saved])
    restore_result(result, state, output)

def query_result(written: File & Result<&1, &1, U32 & String, Unit>, device: String, saved: String, input: File) -> IO(Probe):
  match written:
    case (output, Done{_}):
      do IO<Probe>:
        now : Nat <- IO.now()
        result : ReadState <- collect(1024n, Reading{input, Palette.begin()}, (now + 200n : Nat))
        restore(device, saved, result, output)
    case (output, Fail{(code, cause)}):
      restore(device, saved, ReadFailed{input, code, cause}, output)

def after_probe(device: String, saved: String, input: File, output: File, set: ProcessResult) -> IO(Probe):
  match set:
    case ProcessResult{0, _, _}:
      do IO<Probe>:
        written : File & Result<&1, &1, U32 & String, Unit> <- File.write(output, Palette.queries(16n, 0) ++ Palette.sequence("11;?"))
        query_result(written, device, saved, input)
    case _:
      restore(device, saved, Finished{input, Palette.begin()}, output)

def configure(result: ProcessResult, +device: String, input: File, output: File) -> IO(Probe):
  match result:
    case ProcessResult{0, saved, _}:
      do IO<Probe>:
        set : ProcessResult <- stty(device, ["-icanon", "-echo", "-echonl", "-isig", "min", "0", "time", "1"])
        after_probe(device, String.trim(saved), input, output, set)
    case _:
      IO.pure(Probe, Probed{input, output, [], None{}, ""})

def detect(found: Maybe<&2, String>, input: File, output: File) -> IO(Probe):
  match found:
    case None{}:
      IO.pure(Probe, Probed{input, output, [], None{}, ""})
    case Some{+tty}:
      do IO<Probe>:
        saved : ProcessResult <- stty(tty, ["-g"])
        configure(saved, tty, input, output)

def foreground_device() -> IO(Maybe<&2, String>):
  do IO<Maybe<&2, String>>:
    opened : Result<&1, &1, U32 & String, File> <- File.open("/proc/self/stat", "r")
    prefix : Maybe<&2, String> <- session(opened)
    device(prefix)

def run(mode: Terminal.Mode, input: File, output: File) -> IO(Probe):
  match mode:
    case Terminal.Plain{}:
      IO.pure(Probe, Probed{input, output, [], None{}, ""})
    case _:
      do IO<Probe>:
        found : Maybe<&2, String> <- foreground_device()
        detect(found, input, output)
