import Base

type Phase is Data:
  Idle{}
  Loading{}
  Prepared{}
  Playing{}
  Paused{}
  Failed{message: String}

type State is Data:
  State{generation: Nat, phase: Phase}

type Report is Data:
  Opened{}
  Loaded{}
  Fault{message: String}
  Ended{}
  Cancelled{}
  Progress{frames: U32, buffered: U32}
  FillProgress{frames: U32}
  Warning{message: String}

def end_report(started: Bool) -> Report:
  match started:
    case False{}:
      Fault{"Decoder produced no audio."}
    case True{}:
      Ended{}

type Settings is Data:
  Settings{paused: Bool, volume: U32}

type Repeat is Data:
  Off{}
  All{}
  One{}

def cycle_repeat(mode: Repeat) -> Repeat:
  match mode:
    case Off{}:
      All{}
    case All{}:
      One{}
    case _:
      Off{}

def cycle_repeat_one_only(mode: Repeat) -> Repeat:
  match mode:
    case One{}:
      Off{}
    case _:
      One{}

def repeat_active(mode: Repeat) -> Bool:
  match mode:
    case Off{}:
      False{}
    case _:
      True{}

type ShuffleMode is Data:
  ShuffleOff{}
  Shuffle{}
  Smart{}

def cycle_shuffle(mode: ShuffleMode) -> ShuffleMode:
  match mode:
    case ShuffleOff{}:
      Shuffle{}
    case Shuffle{}:
      Smart{}
    case _:
      ShuffleOff{}

def shuffle_active(mode: ShuffleMode) -> Bool:
  match mode:
    case ShuffleOff{}:
      False{}
    case _:
      True{}

type Port is Data:
  Port{cancel: Chan(Unit), settings: Maybe<&2, Chan(Settings)>, reports: Chan(Report)}

def cancelled(signal: Poll<&1, &1, Maybe<&1, Unit>, Unit>) -> Bool:
  match signal:
    case Ready{_}:
      True{}
    case Wait{_}:
      False{}

type ReportTarget is Data:
  Current{}
  StoppedWorker{}
  Stale{}

type PlaybackEvent is Data:
  Load{}
  Stop{}
  Pause{}
  Resume{}
  Reported{generation: Nat, report: Report}

def terminal_report(report: Report) -> Bool:
  match report:
    case Opened{}:
      False{}
    case Loaded{}:
      False{}
    case Progress{_, _}:
      False{}
    case FillProgress{_}:
      False{}
    case Warning{_}:
      False{}
    case _:
      True{}

def target(same: Bool, previous: Bool, phase: Phase, terminal: Bool) -> ReportTarget:
  match same previous phase terminal:
    case True{} _ _ _:
      Current{}
    case False{} True{} Idle{} True{}:
      StoppedWorker{}
    case _ _ _ _:
      Stale{}

def report_target(state: State, +received: Nat, report: Report) -> ReportTarget:
  match state:
    case State{+generation, phase}:
      target(Nat.is_eq(generation, received), Nat.is_eq(generation, 1n+received), phase, terminal_report(report))

def apply_report(phase: Phase, report: Report) -> Phase:
  match phase report:
    case _ Cancelled{}:
      Idle{}
    case Loading{} Opened{}:
      Prepared{}
    case Loading{} Loaded{}:
      Playing{}
    case Prepared{} Loaded{}:
      Playing{}
    case Loading{} Fault{message}:
      Failed{message}
    case Prepared{} Fault{message}:
      Failed{message}
    case Playing{} Fault{message}:
      Failed{message}
    case Paused{} Fault{message}:
      Failed{message}
    case Playing{} Progress{_, _}:
      Playing{}
    case Paused{} Progress{_, _}:
      Paused{}
    case Loading{} Ended{}:
      Idle{}
    case Prepared{} Ended{}:
      Idle{}
    case Playing{} Ended{}:
      Idle{}
    case Paused{} Ended{}:
      Idle{}
    case unchanged _:
      unchanged

def accept_report(same: Bool, state: State, report: Report) -> State:
  match same state:
    case True{} State{generation, phase}:
      State{generation, apply_report(phase, report)}
    case False{} unchanged:
      unchanged

def pause(phase: Phase) -> Phase:
  match phase:
    case Playing{}:
      Paused{}
    case unchanged:
      unchanged

def resume(phase: Phase) -> Phase:
  match phase:
    case Paused{}:
      Playing{}
    case unchanged:
      unchanged

def step(state: State, event: PlaybackEvent) -> State:
  match state event:
    case State{generation, _} Load{}:
      State{1n+generation, Loading{}}
    case State{generation, _} Stop{}:
      State{1n+generation, Idle{}}
    case State{generation, phase} Pause{}:
      State{generation, pause(phase)}
    case State{generation, phase} Resume{}:
      State{generation, resume(phase)}
    case State{+generation, phase} Reported{received, report}:
      accept_report(Nat.is_eq(generation, received), State{generation, phase}, report)
