import Base
import ../../src/keys.bend as Keys
import ../../src/layout.bend as Layout
import ../../src/terminal.bend as Terminal
import ../../src/tty_session.bend as Tty

type Read is Type:
  Read{file: File, step: Keys.Step}
  Unreadable{file: File, cause: String}

def decode(result: File & Result<&1, &1, U32 & String, List<&2, U32>>, state: Keys.State) -> Read:
  match result:
    case (file, Done{Nil{}}):
      Read{file, Keys.idle(state)}
    case (file, Done{byte <> _}):
      Read{file, Keys.feed(state, byte)}
    case (file, Fail{(_, cause)}):
      Unreadable{file, cause}

def finished(result: Result<&2, &2, String, Unit>, code: U32) -> IO(Unit):
  match result code:
    case Done{_} 0:
      IO.pure(Unit, Unit{})
    case Done{_} status:
      IO.die(Unit, status, "Terminal fixture stopped.")
    case Fail{cause} _:
      IO.die(Unit, 1, cause)

def close(lease: Tty.Lease, code: U32) -> IO(Unit):
  do IO<Unit>:
    result : Result<&2, &2, String, Unit> <- Tty.release(lease)
    finished(result, code)

def label(size: Result<&2, &2, String, Layout.Viewport>) -> String:
  match size:
    case Done{Layout.Viewport{width, height, _}}:
      "size=" ++ Nat.show(width) ++ "x" ++ Nat.show(height)
    case Fail{cause}:
      "size error: " ++ cause

def show_size(lease: Tty.Lease) -> IO(Tty.Lease):
  match lease:
    case Tty.Lease{+device, saved, input, output, backgrounds}:
      do IO<Tty.Lease>:
        size : Result<&2, &2, String, Layout.Viewport> <- Tty.size(device)
        screen : File <- Terminal.write(output, Terminal.csi("H") ++ label(size) ++ Terminal.csi("K"))
        return Tty.Lease{device, saved, input, screen, backgrounds}

def read(lease: Tty.Lease, state: Keys.State) -> IO(Read & (String & (String & (File & Tty.Display)))):
  match lease:
    case Tty.Lease{device, saved, input, output, backgrounds}:
      do IO<Read & (String & (String & (File & Tty.Display)))>:
        data : File & Result<&1, &1, U32 & String, List<&2, U32>> <- File.read_bytes(input, 1)
        return (decode(data, state), (device, (saved, (output, backgrounds))))

type Next is Type:
  WaitKey{lease: Tty.Lease, state: Keys.State}
  Finish{lease: Tty.Lease, code: U32}

def event(key: Maybe<&2, Keys.Key>, lease: Tty.Lease, state: Keys.State) -> IO(Next):
  match key:
    case Some{Keys.Interrupt{}}:
      IO.pure(Next, Finish{lease, 130})
    case Some{Keys.Character{'q'}}:
      IO.pure(Next, Finish{lease, 0})
    case Some{Keys.Character{'x'}}:
      IO.pure(Next, Finish{lease, 2})
    case Some{Keys.Character{'r'}}:
      do IO<Next>:
        updated : Tty.Lease <- show_size(lease)
        return WaitKey{updated, state}
    case _:
      IO.pure(Next, WaitKey{lease, state})

def step(result: Read & (String & (String & (File & Tty.Display)))) -> IO(Next):
  match result:
    case (Read{input, Keys.Step{state, key}}, (device, (saved, (output, backgrounds)))):
      event(key, Tty.Lease{device, saved, input, output, backgrounds}, state)
    case (Unreadable{input, _}, (device, (saved, (output, backgrounds)))):
      IO.pure(Next, Finish{Tty.Lease{device, saved, input, output, backgrounds}, 2})

def loop(fuel: Nat, next: Next) -> IO(Unit):
  match fuel next:
    case _ Finish{lease, code}:
      close(lease, code)
    case 0n WaitKey{lease, _}:
      close(lease, 2)
    case 1n+remaining WaitKey{lease, state}:
      do IO<Unit>:
        got : Read & (String & (String & (File & Tty.Display))) <- read(lease, state)
        updated : Next <- step(got)
        loop(remaining, updated)

def start(open: Result<&2, &1, String, Tty.Lease>) -> IO(Unit):
  match open:
    case Done{lease}:
      do IO<Unit>:
        drawn : Tty.Lease <- show_size(lease)
        loop(100n, WaitKey{drawn, Keys.Ground{}})
    case Fail{message}:
      IO.die(Unit, 1, message)

def main() -> IO(Unit):
  do IO<Unit>:
    input : File <- Terminal.open_stream("/dev/stdin", "r", "input")
    output : File <- Terminal.open_stream("/dev/stdout", "a", "output")
    lease : Result<&2, &1, String, Tty.Lease> <- Tty.acquire(input, output)
    start(lease)
