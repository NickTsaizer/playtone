import Base
import ./artwork.bend as Art
import ./catalog.bend as Catalog
import ./graphics.bend as Graphics

type Job is Data:
  Idle{}
  Waiting{spec: Art.Spec, after: Nat, lookup: String}
  Loading{spec: Art.Spec}
  Settled{spec: Art.Spec}

def keep_or_wait(same: Bool, job: Job, wanted: Art.Spec, now: Nat, lookup: String) -> Job:
  Bool.pick(Job, same, job, Waiting{wanted, Nat.add(now, 150n), lookup})

def stage(+job: Job, wanted: Maybe<&2, Art.Spec>, now: Nat, +lookup: String) -> Job:
  match job wanted:
    case Loading{_} _:
      job
    case Settled{+have} Some{+want}:
      keep_or_wait(Art.same_spec(have, want), job, want, now, lookup)
    case Waiting{+have, _, _} Some{+want}:
      keep_or_wait(Art.same_spec(have, want), job, want, now, lookup)
    case _ Some{want}:
      Waiting{want, Nat.add(now, 150n), lookup}
    case _ None{}:
      Idle{}

type Surface is Data:
  Surface{job: Job, shown: Maybe<&2, Art.Placed>}

# A successful player load can make artwork available after the sidebar missed it.
def refresh_detail(+detail: Surface, player: Maybe<&2, Art.Rendered>) -> Surface:
  match detail player:
    case Surface{Settled{Art.Spec{Art.Source{selected, ""}, _, _, _, _, _, _, _}}, None{}} Some{Art.Rendered{Art.Spec{Art.Source{played, _}, _, _, _, _, _, _, _}, _}}:
      Bool.pick(Surface, String.eq(selected, played), Surface{Idle{}, None{}}, detail)
    case _ _:
      detail

def Surfaces() -> Data:
  List<&2, Surface>

type State is Data:
  # Store the detail and player surfaces in this order. The list keeps both out
  # of the terminal loop's argument registers on Bend 2.0.40.
  State{family: Catalog.AddressFamily, probe: Art.Probe, surfaces: Surfaces(), id: U32, bus: Chan(Maybe<&2, String>)}

type Update is Data:
  Update{state: State, detail_visible: Bool, player_visible: Bool, before: String, after: String}

def open(family: Catalog.AddressFamily) -> IO(State):
  do IO<State>:
    now : Nat <- IO.now()
    bus : Chan(Maybe<&2, String>) <- Chan.new(Maybe<&2, String>, 1)
    id : U32 = (1000 + (U32.from_nat(now) % 4000000000) : U32)
    return State{family, Art.Probe{False{}, False{}, 16, None{}}, [], id, bus}

def observe(state: State, reply: Graphics.Reply) -> State:
  match state:
    case State{family, probe, surfaces, id, bus}:
      State{family, Art.record(probe, reply), surfaces, id, bus}

def sixel_only(state: State) -> Bool:
  match state:
    case State{_, Art.Probe{False{}, True{}, _, _}, _, _, _}:
      True{}
    case _:
      False{}

def erase_placements(surfaces: Surfaces(), +resized: Bool) -> String:
  match surfaces:
    case Surface{_, shown} <> rest:
      Art.remove(shown, resized) ++ erase_placements(rest, resized)
    case Nil{}:
      ""

def clear_placements(surfaces: Surfaces()) -> Surfaces():
  match surfaces:
    case Surface{Loading{spec}, _} <> rest:
      Surface{Loading{spec}, None{}} <> clear_placements(rest)
    case _ <> rest:
      Surface{Idle{}, None{}} <> clear_placements(rest)
    case Nil{}:
      []

def close(state: State) -> IO(String):
  match state:
    case State{_, _, surfaces, _, bus}:
      do IO<String>:
        Chan.close(Maybe<&2, String>, bus)
        return erase_placements(surfaces, False{})
