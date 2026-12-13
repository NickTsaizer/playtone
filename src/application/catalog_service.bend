import Base
import ../catalog.bend as Catalog
import ./catalog_ports.bend as Ports
import ../playlist_copy.bend as PlaylistCopy
import ../track_group.bend as Groups
import ../ytmusic.bend as Music
import ../radio_service.bend as RadioService

type Job is Data:
  SearchJob{query: String}
  BrowseJob{request: Catalog.Request}
  CopyJob{id: Catalog.PlaylistId, title: String}
  RecommendationJob{mode: Nat, group: Groups.TrackGroup, artist_id: String, title: String}
  RadioMoreJob{sources: List<&2, Catalog.RadioSource>, blocked: List<&2, Music.TrackId>}

type Reply is Data:
  CatalogResult{ticket: Nat, family: Catalog.AddressFamily, result: Catalog.Search}
  CopyResult{ticket: Nat, family: Catalog.AddressFamily, title: String, result: Result<&2, &2, String, List<&2, Music.Track>>}

type State is Data:
  State{family: Maybe<&2, Catalog.AddressFamily>, request: Catalog.Lookup, replies: Chan(Reply)}

def initial(family: Catalog.AddressFamily) -> IO(State):
  do IO<State>:
    +replies : Chan(Reply) <- Chan.new(Reply, 1)
    return State{Some{family}, Catalog.IdleSearch{0n}, replies}

def address_family(state: State) -> Maybe<&2, Catalog.AddressFamily>:
  match state:
    case State{+family, _, _}:
      family

def next_ticket(state: State) -> Maybe<&2, Nat>:
  match state:
    case State{_, request, _}:
      Catalog.claim(request)

def search_family(found: Maybe<&2, Catalog.AddressFamily>) -> IO(Catalog.AddressFamily):
  match found:
    case Some{family}:
      IO.pure(Catalog.AddressFamily, family)
    case None{}:
      IO.pure(Catalog.AddressFamily, Catalog.Ipv4{})

def copy_reply(ticket: Nat, title: String, result: PlaylistCopy.Load) -> Reply:
  match result:
    case PlaylistCopy.Loaded{family, tracks}:
      CopyResult{ticket, family, title, Done{tracks}}
    case PlaylistCopy.Failed{family, cause}:
      CopyResult{ticket, family, title, Fail{cause}}

def fetch_job(~fetch: Ports.Fetch(), job: Job, +address: Catalog.AddressFamily, ticket: Nat) -> IO(Reply):
  match job:
    case SearchJob{query}:
      do IO<Reply>:
        result : Catalog.Search <- fetch(Ports.SearchAll{query}, address)
        return CatalogResult{ticket, address, result}
    case BrowseJob{request}:
      do IO<Reply>:
        result : Catalog.Search <- fetch(Ports.Page{request}, address)
        return CatalogResult{ticket, address, result}
    case CopyJob{id, title}:
      do IO<Reply>:
        result : PlaylistCopy.Load <- PlaylistCopy.load(~fetch, id, address)
        return copy_reply(ticket, title, result)
    case RecommendationJob{mode, group, artist_id, title}:
      do IO<Reply>:
        result : Catalog.Search <- RadioService.fetch_recommendation(~fetch, mode, group, artist_id, title, address)
        return CatalogResult{ticket, address, result}
    case RadioMoreJob{sources, blocked}:
      do IO<Reply>:
        result : Catalog.Search <- RadioService.fetch_radio_continuation(~fetch, sources, blocked, address)
        return CatalogResult{ticket, address, result}

def search_job(~fetch: Ports.Fetch(), ticket: Nat, job: Job, family: Maybe<&2, Catalog.AddressFamily>, replies: Chan(Reply)) -> IO(Unit):
  do IO<Unit>:
    address : Catalog.AddressFamily <- search_family(family)
    reply : Reply <- fetch_job(~fetch, job, address, ticket)
    Result<&1, &1, Reply, Unit> <- Chan.send(Reply, replies, reply)
    return Unit{}

def start(~fetch: Ports.Fetch(), +ticket: Nat, job: Job, state: State) -> IO(State):
  match state:
    case State{+family, _, +replies}:
      do IO<State>:
        IO.spawn(Unit, search_job(~fetch, ticket, job, family, replies))
        return State{family, Catalog.PendingSearch{ticket}, replies}

def submit_with_ticket(~fetch: Ports.Fetch(), ticket: Maybe<&2, Nat>, job: Job, state: State) -> IO(State & Maybe<&2, Nat>):
  match ticket:
    case Some{+generation}:
      do IO<State & Maybe<&2, Nat>>:
        next : State <- start(~fetch, generation, job, state)
        return (next, Some{generation})
    case None{}:
      IO.pure(State & Maybe<&2, Nat>, (state, None{}))

def submit(~fetch: Ports.Fetch(), job: Job, +state: State) -> IO(State & Maybe<&2, Nat>):
  +ticket : Maybe<&2, Nat> = next_ticket(state)
  submit_with_ticket(~fetch, ticket, job, state)

def reply_ticket(reply: Reply) -> Nat:
  match reply:
    case CatalogResult{ticket, _, _}:
      ticket
    case CopyResult{ticket, _, _, _}:
      ticket

def reply_family(reply: Reply) -> Catalog.AddressFamily:
  match reply:
    case CatalogResult{_, family, result}:
      Catalog.effective_family(family, result)
    case CopyResult{_, family, _, _}:
      family

def accept_reply(same: Bool, +reply: Reply, state: State) -> State & Maybe<&2, Reply>:
  match same reply state:
    case True{} +found State{_, Catalog.PendingSearch{ticket}, +replies}:
      +family = reply_family(found)
      (State{Some{family}, Catalog.IdleSearch{ticket}, replies}, Some{found})
    case _ _ _:
      (state, None{})

def received(result: Poll<&1, &1, Maybe<&1, Reply>, Unit>, state: State) -> State & Maybe<&2, Reply>:
  match result state:
    case Ready{Some{+reply}} State{_, Catalog.PendingSearch{+expected}, _}:
      accept_reply(Nat.is_eq(reply_ticket(reply), expected), reply, state)
    case _ _:
      (state, None{})

def poll(state: State) -> IO(State & Maybe<&2, Reply>):
  match state:
    case State{+family, +request, +replies}:
      do IO<State & Maybe<&2, Reply>>:
        result : Poll<&1, &1, Maybe<&1, Reply>, Unit> <- Chan.try_recv(Reply, replies, 0)
        return received(result, State{family, request, replies})

def close(state: State) -> IO(Unit):
  match state:
    case State{_, _, replies}:
      Chan.close(Reply, replies)
