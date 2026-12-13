import Base
import ./catalog.bend as Catalog
import ./queue.bend as Queue
import ./library.bend as Library
import ./recommendations.bend as Recs
import ./ytmusic.bend as Music

type Source is Data:
  Source{request: Catalog.Request, tokens: List<&2, String>, attempts: Nat}

type Stream is Data:
  Stream{ready: List<&2, Source>, blocked: List<&2, Music.TrackId>, seen: List<&2, Music.TrackId>, stalled: List<&2, Source>, notice: String}

def sources(items: List<&2, Catalog.Request>) -> List<&2, Source>:
  match items:
    case Nil{}:
      []
    case request <> rest:
      Source{request, [], 0n} <> sources(rest)

def includes(items: List<&2, Music.TrackId>, +id: Music.TrackId) -> Bool:
  match items:
    case Nil{}:
      False{}
    case value <> rest:
      Library.same_id(value, id) || includes(rest, id)

def novel_one(skip: Bool, track: Music.Track) -> List<&2, Music.Track>:
  match skip:
    case True{}:
      []
    case False{}:
      [track]

def seen_after(skip: Bool, id: Music.TrackId, seen: List<&2, Music.TrackId>) -> List<&2, Music.TrackId>:
  match skip:
    case True{}:
      seen
    case False{}:
      id <> seen

def novel(items: List<&2, Music.Track>, +blocked: List<&2, Music.TrackId>, +seen: List<&2, Music.TrackId>) -> List<&2, Music.Track>:
  match items:
    case Nil{}:
      []
    case +track <> +rest:
      +id = Library.track_id(track)
      +skip = includes(blocked, id) || includes(seen, id)
      List.append(&2, Music.Track, novel_one(skip, track), novel(rest, blocked, seen_after(skip, id, seen)))

def remember(+items: List<&2, Music.Track>, seen: List<&2, Music.TrackId>) -> List<&2, Music.TrackId>:
  List.take(&2, Music.TrackId, List.append(&2, Music.TrackId, List.reverse(&2, Music.TrackId, Recs.track_ids(items)), seen), 512n)

def waiting(queue: Queue.Queue) -> Nat:
  match queue:
    case Queue.Queue{items, current}:
      Nat.sub(List.length(&2, Queue.QueueEntry, items), 1n+current)

def trimmed(queue: Queue.Queue) -> Queue.Queue:
  match queue:
    case Queue.Queue{items, +current}:
      +prune = Nat.sub(current, 16n)
      Queue.Queue{List.drop(&2, Queue.QueueEntry, items, prune), Nat.sub(current, prune)}

def room(queue: Queue.Queue) -> Nat:
  Nat.sub(64n, Queue.count(queue))

def append(queue: Queue.Queue, batch: U32, count: Nat) -> Queue.Queue:
  match queue:
    case Queue.Queue{+items, current}:
      added = Queue.queue_entries(count, batch, 0, U32.from_nat(List.length(&2, Queue.QueueEntry, items)))
      Queue.Queue{List.append(&2, Queue.QueueEntry, items, added), current}

def token_seen(tokens: List<&2, String>, +token: String) -> Bool:
  match tokens:
    case Nil{}:
      False{}
    case head <> tail:
      String.eq(head, token) || token_seen(tail, token)

def seed(request: Catalog.Request) -> Music.TrackId:
  match request:
    case Catalog.StartRadio{id}:
      id
    case Catalog.ContinueRadio{id, _}:
      id
    case _:
      Music.TrackId{""}

def failed_retry(allowed: Bool, request: Catalog.Request, tokens: List<&2, String>, attempts: Nat, ready: List<&2, Source>, blocked: List<&2, Music.TrackId>, seen: List<&2, Music.TrackId>, stalled: List<&2, Source>, cause: String) -> Stream:
  match allowed:
    case True{}:
      Stream{List.append(&2, Source, ready, [Source{request, tokens, 1n+attempts}]), blocked, seen, stalled, cause}
    case False{}:
      Stream{ready, blocked, seen, Source{request, tokens, 0n} <> stalled, cause}

def failed(source: Source, stream: Stream, +cause: String) -> Stream:
  match source stream:
    case Source{+request, +tokens, +attempts} Stream{+ready, +blocked, +seen, +stalled, _}:
      failed_retry(Nat.is_lt(attempts, 1n), request, tokens, attempts, ready, blocked, seen, stalled, cause)

def retry(stream: Stream) -> Stream:
  match stream:
    case Stream{ready, blocked, seen, stalled, _}:
      Stream{List.append(&2, Source, ready, stalled), blocked, seen, [], ""}

def enqueue_next_source(stop_after_empty: Bool, +token: String, request: Catalog.Request, tokens: List<&2, String>, attempts: Nat, ready: List<&2, Source>, blocked: List<&2, Music.TrackId>, seen: List<&2, Music.TrackId>, stalled: List<&2, Source>, notice: String) -> Stream:
  match stop_after_empty:
    case True{}:
      Stream{ready, blocked, seen, stalled, "Radio returned no new tracks after three pages."}
    case False{}:
      +cursor : Source = Source{Catalog.ContinueRadio{seed(request), Catalog.Continuation{token}}, List.take(&2, String, token <> tokens, 16n), attempts}
      Stream{List.append(&2, Source, ready, [cursor]), blocked, seen, stalled, notice}

def next_source_token(repeated: Bool, empty_after_limit: Bool, token: String, request: Catalog.Request, tokens: List<&2, String>, attempts: Nat, ready: List<&2, Source>, blocked: List<&2, Music.TrackId>, seen: List<&2, Music.TrackId>, stalled: List<&2, Source>, notice: String) -> Stream:
  match repeated:
    case True{}:
      Stream{ready, blocked, seen, stalled, "YouTube Music repeated a radio continuation."}
    case False{}:
      enqueue_next_source(empty_after_limit, token, request, tokens, attempts, ready, blocked, seen, stalled, notice)

def next_source(next: Maybe<&2, Catalog.Continuation>, source: Source, stream: Stream, +empty: Bool) -> Stream:
  match next source stream:
    case None{} _ _:
      stream
    case Some{Catalog.Continuation{+token}} Source{request, +tokens, +attempts} Stream{+ready, +blocked, +seen, +stalled, +notice}:
      next_source_token(token_seen(tokens, token), empty && Nat.is_le(2n, attempts), token, request, tokens, attempts, ready, blocked, seen, stalled, notice)

def accept(source: Source, stream: Stream, result: Catalog.Search) -> Stream & List<&2, Music.Track>:
  match source stream result:
    case source_value Stream{ready, +blocked, +seen, stalled, notice} Catalog.PlaylistRows{items, next, _, _, _}:
      +tracks = List.take(&2, Music.Track, novel(Catalog.songs(items), blocked, seen), 32n)
      (next_source(next, source_value, Stream{ready, blocked, remember(tracks, seen), stalled, notice}, Nat.is_eq(List.length(&2, Music.Track, tracks), 0n)), tracks)
    case source_value stream_value Catalog.SearchFailed{cause}:
      (failed(source_value, stream_value, cause), [])
    case source_value stream_value _:
      (failed(source_value, stream_value, "Unexpected radio response."), [])
