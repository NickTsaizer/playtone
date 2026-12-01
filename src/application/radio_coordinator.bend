import Base
import ../catalog.bend as Catalog
import ../controls.bend as Controls
import ../history.bend as History
import ../track_group.bend as Groups
import ../radio_queue.bend as RadioQueue
import ../radio_service.bend as RadioService
import ../ytmusic.bend as Music

type Reply is Data:
  Reply{result: Catalog.Search}

type State is Data:
  State{sources: List<&2, Catalog.RadioSource>, blocked: List<&2, Music.TrackId>, seen: List<&2, Music.TrackId>, family: Maybe<&2, Catalog.AddressFamily>, reply: Maybe<&2, Chan(Reply)>, failed: Bool, notice: String}

type Handle is Data:
  Handle{state: Chan(State)}

type Update is Data:
  NoUpdate{}
  Candidates{tracks: List<&2, Music.Track>}

def state_from_content(content: History.Content, +family: Maybe<&2, Catalog.AddressFamily>) -> Maybe<&2, State>:
  match content:
    case History.Found{_, _, _, notice, History.More{_, _, _, +sources, +blocked, +seen}}:
      Bool.pick(Maybe<&2, State>, History.radio_has_next(sources),
        Some{State{sources, blocked, seen, family, None{}, False{}, notice}}, None{})
    case History.Found{_, _, _, notice, History.Fetching{_, _, _, +sources, +blocked, +seen}}:
      Bool.pick(Maybe<&2, State>, History.radio_has_next(sources),
        Some{State{sources, blocked, seen, family, None{}, False{}, notice}}, None{})
    case History.Found{_, _, _, notice, History.PageFailed{_, _, _, +sources, +blocked, +seen}}:
      Bool.pick(Maybe<&2, State>, History.radio_has_next(sources),
        Some{State{sources, blocked, seen, family, None{}, False{}, notice}}, None{})
    case _:
      None{}

def state_of(page: History.Page, +family: Maybe<&2, Catalog.AddressFamily>) -> Maybe<&2, State>:
  match page:
    case History.Page{_, content}:
      state_from_content(content, family)

def store_state(found: Maybe<&2, State>) -> IO(Maybe<&2, Handle>):
  match found:
    case Some{+state}:
      do IO<Maybe<&2, Handle>>:
        +bus : Chan(State) <- Chan.new(State, 1)
        Result<&1, &1, State, Unit> <- Chan.send(State, bus, state)
        return Some{Handle{bus}}
    case None{}:
      IO.pure(Maybe<&2, Handle>, None{})

def fetch_recommendation(mode: Nat, +group: Groups.TrackGroup, artist_id: String, title: String, +address: Catalog.AddressFamily) -> IO(Catalog.Search):
  RadioService.fetch_recommendation(mode, group, artist_id, title, address)

def fetch_continuation(sources: List<&2, Catalog.RadioSource>, blocked: List<&2, Music.TrackId>, address: Catalog.AddressFamily) -> IO(Catalog.Search):
  RadioService.fetch_radio_continuation(sources, blocked, address)

def search_family(found: Maybe<&2, Catalog.AddressFamily>) -> IO(Catalog.AddressFamily):
  match found:
    case Some{family}:
      IO.pure(Catalog.AddressFamily, family)
    case None{}:
      IO.pure(Catalog.AddressFamily, Catalog.Ipv4{})

def refill_job(sources: List<&2, Catalog.RadioSource>, blocked: List<&2, Music.TrackId>, address: Catalog.AddressFamily, replies: Chan(Reply)) -> IO(Unit):
  do IO<Unit>:
    result : Catalog.Search <- fetch_continuation(sources, blocked, address)
    Result<&1, &1, Reply, Unit> <- Chan.send(Reply, replies, Reply{result})
    return Unit{}

def has_next(state: State) -> Bool:
  match state:
    case State{sources, _, _, _, _, _, _}:
      History.radio_has_next(sources)

def refill(ready: Bool, state: State) -> IO(State):
  match ready state:
    case True{} State{+sources, +blocked, +seen, +family, None{}, False{}, +notice}:
      do IO<State>:
        +address : Catalog.AddressFamily <- search_family(family)
        +replies : Chan(Reply) <- Chan.new(Reply, 1)
        IO.spawn(Unit, refill_job(sources, blocked, address, replies))
        return State{sources, blocked, seen, Some{address}, Some{replies}, False{}, notice}
    case _ State{sources, blocked, seen, family, reply, failed, notice}:
      IO.pure(State, State{sources, blocked, seen, family, reply, failed, notice})

def apply_result(result: Catalog.Search, state: State) -> State & Update:
  match result state:
    case Catalog.PlaylistRows{items, _, notice, +sources, +blocked} State{_, _, +seen, +family, _, _, _}:
      +tracks = RadioQueue.novel(Controls.songs(items), blocked, seen)
      +next_seen = RadioQueue.remember(tracks, seen)
      (State{sources, blocked, next_seen, family, None{}, False{}, notice}, Candidates{tracks})
    case Catalog.SearchFailed{cause} State{+sources, +blocked, +seen, +family, _, _, _}:
      (State{sources, blocked, seen, family, None{}, True{}, cause}, NoUpdate{})
    case _ unchanged:
      (state, NoUpdate{})

def receive_reply(result: Poll<&1, &1, Maybe<&1, Reply>, Unit>, state: State) -> State & Update:
  match result:
    case Ready{Some{Reply{+answer}}}:
      apply_result(answer, state)
    case _:
      (state, NoUpdate{})

def poll_state(state: State) -> IO(State & Update):
  match state:
    case State{_, _, _, _, Some{+replies}, _, _}:
      do IO<State & Update>:
        result : Poll<&1, &1, Maybe<&1, Reply>, Unit> <- Chan.try_recv(Reply, replies, 0)
        return receive_reply(result, state)
    case _:
      IO.pure(State & Update, (state, NoUpdate{}))

def store_polled(pair: State & Update, bus: Chan(State), handle: Handle, waiting: Nat) -> IO(Handle & Update):
  match pair:
    case (+updated, event):
      do IO<Handle & Update>:
        next : State <- refill(Nat.is_le(waiting, 6n) && has_next(updated), updated)
        Result<&1, &1, State, Unit> <- Chan.send(State, bus, next)
        return (handle, event)

def receive_state(found: Maybe<State>, bus: Chan(State), handle: Handle, waiting: Nat) -> IO(Handle & Update):
  match found:
    case Some{state}:
      do IO<Handle & Update>:
        pair : State & Update <- poll_state(state)
        store_polled(pair, bus, handle, waiting)
    case None{}:
      IO.pure(Handle & Update, (handle, NoUpdate{}))

def poll(handle: Handle, waiting: Nat) -> IO(Handle & Update):
  match handle:
    case Handle{+bus}:
      do IO<Handle & Update>:
        found : Maybe<State> <- Chan.recv(State, bus)
        receive_state(found, bus, handle, waiting)
