import Base
import ./catalog_ports.bend as Ports
import ../catalog.bend as Catalog
import ../library.bend as Library
import ../queue.bend as Queue
import ../radio_queue.bend as RadioQueue
import ../radio_service.bend as RadioService
import ../track_group.bend as Groups
import ../ytmusic.bend as Music

type Buffer is Data:
  Buffer{seed: Music.TrackId, tracks: List<&2, Music.Track>, next: Maybe<&2, Catalog.Continuation>, seen_tokens: List<&2, String>, fetched: Bool, dead: Bool}

type FetchJob is Data:
  FetchJob{index: Nat, result: Catalog.Search}

type State is Data:
  State{buffers: List<&2, Buffer>, blocked: List<&2, Music.TrackId>, seen: List<&2, Music.TrackId>, base: List<&2, Music.Track>, family: Maybe<&2, Catalog.AddressFamily>, reply: Maybe<&2, Chan(FetchJob)>, rotation: Queue.Epoch, seed_stream: U32, last_finish: Nat}

type Handle is Data:
  Handle{state: Chan(State)}

type Update is Data:
  NoUpdate{}
  Candidate{track: Music.Track}
  Exhausted{cause: String}

type SampleResult is Data:
  Got{track: Music.Track, buffers: List<&2, Buffer>, rotation: Queue.Epoch}
  NeedFetch{index: Nat}
  ExhaustedAll{}

def fetch_due(+now: Nat, +last_finish: Nat) -> Bool:
  Nat.is_eq(last_finish, 0n) || Nat.is_le(Nat.add(last_finish, 1500n), now)

def fill_buffer.next(+current: Maybe<&2, Catalog.Continuation>, +next: Maybe<&2, Catalog.Continuation>, +tokens: List<&2, String>) -> +Sigma<Maybe<&2, Catalog.Continuation>, _ => List<&2, String>>:
  match current:
    case Some{Catalog.Continuation{token}}:
      +used : List<&2, String> = token <> tokens
      (RadioService.radio_next(next, used), used)
    case None{}:
      (RadioService.radio_next(next, tokens), tokens)

def fill_buffer.page(+pair: +Sigma<Maybe<&2, Catalog.Continuation>, _ => List<&2, String>>, +seed: Music.TrackId, +existing: List<&2, Music.Track>, +tracks: List<&2, Music.Track>, +seen: List<&2, Music.TrackId>) -> +Sigma<Buffer, _ => List<&2, Music.TrackId>>:
  match pair:
    case (next_page, used):
      (Buffer{seed, List.append(&2, Music.Track, existing, tracks), next_page, used, True{}, False{}}, RadioQueue.remember(tracks, seen))

def fill_buffer(+buffer: Buffer, +result: Catalog.Search, +blocked: List<&2, Music.TrackId>, +seen: List<&2, Music.TrackId>) -> +Sigma<Buffer, _ => List<&2, Music.TrackId>>:
  match buffer result:
    case Buffer{+seed, +existing, +current, +tokens, _, _} Catalog.PlaylistRows{items, +next, _, _, _}:
      +tracks = RadioQueue.novel(Catalog.songs(items), blocked, seen)
      fill_buffer.page(fill_buffer.next(current, next, tokens), seed, existing, tracks, seen)
    case Buffer{+seed, +existing, _, +tokens, _, _} Catalog.Rows{items}:
      +tracks = RadioQueue.novel(Catalog.songs(items), blocked, seen)
      (Buffer{seed, List.append(&2, Music.Track, existing, tracks), None{}, tokens, True{}, False{}}, RadioQueue.remember(tracks, seen))
    case Buffer{+seed, +existing, _, +tokens, _, _} Catalog.RowsOverIpv4{items}:
      +tracks = RadioQueue.novel(Catalog.songs(items), blocked, seen)
      (Buffer{seed, List.append(&2, Music.Track, existing, tracks), None{}, tokens, True{}, False{}}, RadioQueue.remember(tracks, seen))
    case Buffer{+seed, +existing, +current, +tokens, _, _} _:
      (Buffer{seed, existing, current, tokens, True{}, True{}}, seen)

def buffer_exhausted(+buffer: Buffer) -> Bool:
  match buffer:
    case Buffer{_, +tracks, +next, _, +fetched, +dead}:
      dead || (fetched && Bool.not(Maybe.is_some(&2, Catalog.Continuation, next)) && List.is_empty(&2, Music.Track, tracks))

def needs_fetch(+buffer: Buffer) -> Bool:
  match buffer:
    case Buffer{_, +tracks, +next, _, +fetched, +dead}:
      Bool.not(dead) && List.is_empty(&2, Music.Track, tracks) && (Bool.not(fetched) || Maybe.is_some(&2, Catalog.Continuation, next))

def empty_buffer(+track: Music.Track) -> Buffer:
  Buffer{Library.track_id(track), [], None{}, [], False{}, False{}}

def buffers_for(+tracks: List<&2, Music.Track>) -> List<&2, Buffer>:
  match tracks:
    case Nil{}:
      []
    case track <> rest:
      empty_buffer(track) <> buffers_for(rest)

def take_head.step(+pair: +Sigma<List<&2, Buffer>, _ => Maybe<&2, Music.Track>>, +head: Buffer) -> +Sigma<List<&2, Buffer>, _ => Maybe<&2, Music.Track>>:
  match pair:
    case (tail, found):
      (head <> tail, found)

def take_head.at(+seed: Music.TrackId, +tracks: List<&2, Music.Track>, +next: Maybe<&2, Catalog.Continuation>, +tokens: List<&2, String>, +fetched: Bool, +dead: Bool, +rest: List<&2, Buffer>) -> +Sigma<List<&2, Buffer>, _ => Maybe<&2, Music.Track>>:
  match tracks:
    case Nil{}:
      (Buffer{seed, tracks, next, tokens, fetched, dead} <> rest, None{})
    case track <> tail:
      (Buffer{seed, tail, next, tokens, fetched, dead} <> rest, Some{track})

def take_head.go(+buffers: List<&2, Buffer>, +index: Nat, +zero: Bool) -> +Sigma<List<&2, Buffer>, _ => Maybe<&2, Music.Track>>:
  match buffers:
    case Nil{}:
      ([], None{})
    case Buffer{+seed, +tracks, +next, +tokens, +fetched, +dead} <> rest:
      match zero:
        case True{}:
          take_head.at(seed, tracks, next, tokens, fetched, dead, rest)
        case False{}:
          take_head.step(take_head.go(rest, Nat.sub(index, 1n), Nat.is_eq(Nat.sub(index, 1n), 0n)), Buffer{seed, tracks, next, tokens, fetched, dead})

def take_head(+buffers: List<&2, Buffer>, +index: Nat) -> +Sigma<List<&2, Buffer>, _ => Maybe<&2, Music.Track>>:
  take_head.go(buffers, index, Nat.is_eq(index, 0n))

def replace_buffer.go(+buffers: List<&2, Buffer>, +index: Nat, +zero: Bool, +buffer: Buffer) -> List<&2, Buffer>:
  match buffers:
    case Nil{}:
      []
    case head <> rest:
      match zero:
        case True{}:
          buffer <> rest
        case False{}:
          head <> replace_buffer.go(rest, Nat.sub(index, 1n), Nat.is_eq(Nat.sub(index, 1n), 0n), buffer)

def replace_buffer(+buffers: List<&2, Buffer>, +index: Nat, +buffer: Buffer) -> List<&2, Buffer>:
  replace_buffer.go(buffers, index, Nat.is_eq(index, 0n), buffer)

def buffer_found_of(+buffers: List<&2, Buffer>, +found: Maybe<&2, +Sigma<Nat, _ => Queue.Epoch>>) -> Maybe<&2, Buffer>:
  match found:
    case Some{(position, _)}:
      List.get(&2, Buffer, buffers, position)
    case None{}:
      None{}

def exhausted_of(+found_buffer: Maybe<&2, Buffer>) -> Bool:
  match found_buffer:
    case Some{buffer}:
      buffer_exhausted(buffer)
    case None{}:
      True{}

def needs_of(+found_buffer: Maybe<&2, Buffer>) -> Bool:
  match found_buffer:
    case Some{buffer}:
      needs_fetch(buffer)
    case None{}:
      False{}

def taken_of(+buffers: List<&2, Buffer>, +found: Maybe<&2, +Sigma<Nat, _ => Queue.Epoch>>) -> +Sigma<List<&2, Buffer>, _ => Maybe<&2, Music.Track>>:
  match found:
    case Some{(position, _)}:
      take_head(buffers, position)
    case None{}:
      (buffers, None{})

def match_taken_buffers(+taken: +Sigma<List<&2, Buffer>, _ => Maybe<&2, Music.Track>>) -> List<&2, Buffer>:
  match taken:
    case (buffers, _):
      buffers

def sample_loop(+fuel: Nat, +done: Bool, +found: Maybe<&2, +Sigma<Nat, _ => Queue.Epoch>>, +buffers: List<&2, Buffer>, +rotation: Queue.Epoch, +count: Nat, +visited: Nat, +buffer_found: Maybe<&2, Buffer>, +exhausted: Bool, +needs: Bool, +taken: +Sigma<List<&2, Buffer>, _ => Maybe<&2, Music.Track>>) -> SampleResult:
  match fuel:
    case 0n:
      ExhaustedAll{}
    case 1n+left:
      match done:
        case True{}:
          ExhaustedAll{}
        case False{}:
          match found:
            case None{}:
              ExhaustedAll{}
            case Some{(position, next_rotation)}:
              match buffer_found:
                case None{}:
                  ExhaustedAll{}
                case Some{_}:
                  match exhausted:
                    case True{}:
                      +next_found = Queue.pick_next_valid(next_rotation, count)
                      +next_buffer = buffer_found_of(buffers, next_found)
                      sample_loop(left, Nat.is_le(count, 1n+visited), next_found, buffers, next_rotation, count, 1n+visited, next_buffer, exhausted_of(next_buffer), needs_of(next_buffer), taken_of(buffers, next_found))
                    case False{}:
                      match needs:
                        case True{}:
                          NeedFetch{position}
                        case False{}:
                          match taken:
                            case (_, Some{track}):
                              Got{track, match_taken_buffers(taken), next_rotation}
                            case _:
                              ExhaustedAll{}

def try_sample(+buffers: List<&2, Buffer>, +rotation: Queue.Epoch) -> SampleResult:
  match rotation:
    case Queue.Epoch{_, _, prime, _}:
      +count = List.length(&2, Buffer, buffers)
      +found = Queue.pick_next_valid(rotation, count)
      +buffer_found = buffer_found_of(buffers, found)
      sample_loop(Nat.add(Nat.add(1n, count), prime), Nat.is_eq(count, 0n), found, buffers, rotation, count, 0n, buffer_found, exhausted_of(buffer_found), needs_of(buffer_found), taken_of(buffers, found))

def fetch_request(+buffer: Buffer) -> Catalog.Request:
  match buffer:
    case Buffer{+seed, _, Some{next}, _, _, _}:
      Catalog.ContinueRadio{seed, next}
    case Buffer{seed, _, None{}, _, _, _}:
      Catalog.StartRadio{seed}

def search_family(+found: Maybe<&2, Catalog.AddressFamily>) -> IO(Catalog.AddressFamily):
  match found:
    case Some{family}:
      IO.pure(Catalog.AddressFamily, family)
    case None{}:
      IO.pure(Catalog.AddressFamily, Catalog.Ipv4{})

def fetch_job(~fetch: Ports.Fetch(), +request: Catalog.Request, +address: Catalog.AddressFamily, +replies: Chan(FetchJob), +index: Nat) -> IO(Unit):
  do IO<Unit>:
    result : Catalog.Search <- fetch(Ports.Page{request}, address)
    Result<&1, &1, FetchJob, Unit> <- Chan.send(FetchJob, replies, FetchJob{index, result})
    return Unit{}

def spawn_fetch(~fetch: Ports.Fetch(), +family: Maybe<&2, Catalog.AddressFamily>, +buffer: Buffer, +index: Nat) -> IO(Sigma<Chan(FetchJob), _ => Maybe<&2, Catalog.AddressFamily>>):
  do IO<Sigma<Chan(FetchJob), _ => Maybe<&2, Catalog.AddressFamily>>>:
    +address : Catalog.AddressFamily <- search_family(family)
    +replies : Chan(FetchJob) <- Chan.new(FetchJob, 1)
    IO.spawn(Unit, fetch_job(~fetch, fetch_request(buffer), address, replies, index))
    return (replies, Some{address})

def apply_reply.filled(+pair: +Sigma<Buffer, _ => List<&2, Music.TrackId>>, +buffers: List<&2, Buffer>, +blocked: List<&2, Music.TrackId>, +base: List<&2, Music.Track>, +family: Maybe<&2, Catalog.AddressFamily>, +rotation: Queue.Epoch, +seed_stream: U32, +index: Nat, +now: Nat) -> State:
  match pair:
    case (buffer, seen):
      State{replace_buffer(buffers, index, buffer), blocked, seen, base, family, None{}, rotation, seed_stream, now}

def apply_reply.buffer(+found_buffer: Maybe<&2, Buffer>, +result: Catalog.Search, +buffers: List<&2, Buffer>, +blocked: List<&2, Music.TrackId>, +seen: List<&2, Music.TrackId>, +base: List<&2, Music.Track>, +family: Maybe<&2, Catalog.AddressFamily>, +rotation: Queue.Epoch, +seed_stream: U32, +index: Nat, +now: Nat) -> State:
  match found_buffer:
    case Some{buffer}:
      apply_reply.filled(fill_buffer(buffer, result, blocked, seen), buffers, blocked, base, family, rotation, seed_stream, index, now)
    case None{}:
      State{buffers, blocked, seen, base, family, None{}, rotation, seed_stream, now}

def apply_reply(+state: State, +job: FetchJob, +now: Nat) -> State:
  match state job:
    case State{+buffers, +blocked, +seen, +base, +family, Some{_}, +rotation, +seed_stream, _} FetchJob{index, result}:
      apply_reply.buffer(List.get(&2, Buffer, buffers, index), result, buffers, blocked, seen, base, family, rotation, seed_stream, index, now)
    case unchanged _:
      unchanged

def decide.spawned(pair: Sigma<Chan(FetchJob), _ => Maybe<&2, Catalog.AddressFamily>>, +now: Nat, +buffers: List<&2, Buffer>, +blocked: List<&2, Music.TrackId>, +seen: List<&2, Music.TrackId>, +base: List<&2, Music.Track>, +rotation: Queue.Epoch, +seed_stream: U32, +last_finish: Nat) -> State & Update:
  match pair:
    case (replies, family):
      (State{buffers, blocked, seen, base, family, Some{replies}, rotation, seed_stream, last_finish}, NoUpdate{})

def decide.fetch(~fetch: Ports.Fetch(), +now: Nat, +buffers: List<&2, Buffer>, +blocked: List<&2, Music.TrackId>, +seen: List<&2, Music.TrackId>, +base: List<&2, Music.Track>, +family: Maybe<&2, Catalog.AddressFamily>, +rotation: Queue.Epoch, +seed_stream: U32, +last_finish: Nat, +index: Nat, +found_buffer: Maybe<&2, Buffer>) -> IO(State & Update):
  match found_buffer:
    case Some{buffer}:
      do IO<State & Update>:
        pair : Sigma<Chan(FetchJob), _ => Maybe<&2, Catalog.AddressFamily>> <- spawn_fetch(~fetch, family, buffer, index)
        return decide.spawned(pair, now, buffers, blocked, seen, base, rotation, seed_stream, last_finish)
    case None{}:
      IO.pure(State & Update, (State{buffers, blocked, seen, base, family, None{}, rotation, seed_stream, last_finish}, NoUpdate{}))

def decide.sample(~fetch: Ports.Fetch(), +fuel: Nat, +result: SampleResult, +has_base: Bool, +now: Nat, +buffers: List<&2, Buffer>, +blocked: List<&2, Music.TrackId>, +seen: List<&2, Music.TrackId>, +base: List<&2, Music.Track>, +family: Maybe<&2, Catalog.AddressFamily>, +rotation: Queue.Epoch, +seed_stream: U32, +last_finish: Nat) -> IO(State & Update):
  match fuel:
    case 0n:
      IO.pure(State & Update, (State{buffers, blocked, seen, base, family, None{}, rotation, seed_stream, last_finish}, Exhausted{"Recommendation sources are exhausted."}))
    case 1n+left:
      match result:
        case Got{track, +got_buffers, +got_rotation}:
          IO.pure(State & Update, (State{got_buffers, blocked, seen, base, family, None{}, got_rotation, seed_stream, last_finish}, Candidate{track}))
        case NeedFetch{index}:
          decide.fetch(~fetch, now, buffers, blocked, seen, base, family, rotation, seed_stream, last_finish, index, List.get(&2, Buffer, buffers, index))
        case ExhaustedAll{}:
          match has_base:
            case True{}:
              +seed_buffers = buffers_for(Groups.seeds_limit(base, 5n))
              +seed_rotation = Queue.epoch_params(seed_stream, List.length(&2, Buffer, seed_buffers))
              decide.sample(~fetch, left, try_sample(seed_buffers, seed_rotation), has_base, now, seed_buffers, blocked, seen, base, family, seed_rotation, Queue.random_next(seed_stream), last_finish)
            case False{}:
              IO.pure(State & Update, (State{buffers, blocked, seen, base, family, None{}, rotation, seed_stream, last_finish}, Exhausted{"Recommendation sources are exhausted."}))

def decide.due(~fetch: Ports.Fetch(), +due: Bool, +now: Nat, +buffers: List<&2, Buffer>, +blocked: List<&2, Music.TrackId>, +seen: List<&2, Music.TrackId>, +base: List<&2, Music.Track>, +family: Maybe<&2, Catalog.AddressFamily>, +rotation: Queue.Epoch, +seed_stream: U32, +last_finish: Nat) -> IO(State & Update):
  match due:
    case True{}:
      decide.sample(~fetch, 2n, try_sample(buffers, rotation), Bool.not(List.is_empty(&2, Music.Track, base)), now, buffers, blocked, seen, base, family, rotation, seed_stream, last_finish)
    case False{}:
      IO.pure(State & Update, (State{buffers, blocked, seen, base, family, None{}, rotation, seed_stream, last_finish}, NoUpdate{}))

def decide.next(~fetch: Ports.Fetch(), +now: Nat, +state: State) -> IO(State & Update):
  match state:
    case State{+buffers, +blocked, +seen, +base, +family, None{}, +rotation, +seed_stream, +last_finish}:
      decide.due(~fetch, fetch_due(now, last_finish), now, buffers, blocked, seen, base, family, rotation, seed_stream, last_finish)
    case unchanged:
      IO.pure(State & Update, (unchanged, NoUpdate{}))

def decide(~fetch: Ports.Fetch(), +want: Bool, +now: Nat, +state: State) -> IO(State & Update):
  match want:
    case False{}:
      IO.pure(State & Update, (state, NoUpdate{}))
    case True{}:
      match state:
        case State{_, _, _, _, _, Some{_}, _, _, _}:
          IO.pure(State & Update, (state, NoUpdate{}))
        case _:
          decide.next(~fetch, now, state)

def poll_state.reply(~fetch: Ports.Fetch(), result: Poll<&1, &1, Maybe<&1, FetchJob>, Unit>, +want: Bool, +now: Nat, +state: State) -> IO(State & Update):
  match result:
    case Ready{Some{+job}}:
      decide(~fetch, want, now, apply_reply(state, job, now))
    case _:
      decide(~fetch, want, now, state)

def poll_state(~fetch: Ports.Fetch(), +want: Bool, +now: Nat, +state: State) -> IO(State & Update):
  match state:
    case State{+buffers, +blocked, +seen, +base, +family, Some{+replies}, +rotation, +seed_stream, +last_finish}:
      do IO<State & Update>:
        result : Poll<&1, &1, Maybe<&1, FetchJob>, Unit> <- Chan.try_recv(FetchJob, replies, 0)
        poll_state.reply(~fetch, result, want, now, State{buffers, blocked, seen, base, family, Some{replies}, rotation, seed_stream, last_finish})
    case _:
      decide(~fetch, want, now, state)

def store_polled(pair: State & Update, bus: Chan(State), +handle: Handle) -> IO(Handle & Update):
  match pair:
    case (+updated, event):
      do IO<Handle & Update>:
        Result<&1, &1, State, Unit> <- Chan.send(State, bus, updated)
        return (handle, event)

def receive_state(~fetch: Ports.Fetch(), +want: Bool, +now: Nat, found: Maybe<State>, bus: Chan(State), +handle: Handle) -> IO(Handle & Update):
  match found:
    case Some{state}:
      do IO<Handle & Update>:
        pair : State & Update <- poll_state(~fetch, want, now, state)
        store_polled(pair, bus, handle)
    case None{}:
      IO.pure(Handle & Update, (handle, NoUpdate{}))

def poll(~fetch: Ports.Fetch(), +handle: Handle, +want: Bool, +now: Nat) -> IO(Handle & Update):
  match handle:
    case Handle{+bus}:
      do IO<Handle & Update>:
        found : Maybe<State> <- Chan.recv(State, bus)
        receive_state(~fetch, want, now, found, bus, handle)

def store_state(+state: State) -> IO(Handle):
  do IO<Handle>:
    +bus : Chan(State) <- Chan.new(State, 1)
    Result<&1, &1, State, Unit> <- Chan.send(State, bus, state)
    return Handle{bus}

def start(+base: List<&2, Music.Track>, +blocked: List<&2, Music.TrackId>, +seed: U32) -> IO(Handle):
  +buffers = buffers_for(Groups.seeds_limit(base, 5n))
  store_state(State{buffers, blocked, [], base, None{}, None{}, Queue.epoch_params(seed, List.length(&2, Buffer, buffers)), Queue.random_next(seed), 0n})
