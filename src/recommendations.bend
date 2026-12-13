import Base
import ./catalog.bend as Catalog
import ./queue.bend as Queue
import ./library.bend as Library
import ./track_group.bend as Groups
import ./ytmusic.bend as Music

def keep_unique(duplicate: Bool, track: Music.Track, tail: List<&2, Music.Track>) -> List<&2, Music.Track>:
  match duplicate:
    case True{}:
      tail
    case False{}:
      track <> tail

def unique_right(items: List<&2, Music.Track>) -> List<&2, Music.Track>:
  match items:
    case Nil{}:
      []
    case +track <> +rest:
      +tail = unique_right(rest)
      keep_unique(Library.has_track(tail, Library.track_id(track)), track, tail)

def unique(items: List<&2, Music.Track>) -> List<&2, Music.Track>:
  List.reverse(&2, Music.Track, unique_right(List.reverse(&2, Music.Track, items)))

def exclude_tracks(excluded: List<&2, Music.Track>, items: List<&2, Music.Track>) -> List<&2, Music.Track>:
  match excluded:
    case Nil{}:
      items
    case +track <> +rest:
      exclude_tracks(rest, Library.erase(items, Library.track_id(track)))

def without_group(items: List<&2, Music.Track>, group: Groups.TrackGroup) -> List<&2, Music.Track>:
  match group:
    case Groups.TrackGroup{excluded, _, _}:
      exclude_tracks(excluded, items)

def unique_group(group: Groups.TrackGroup) -> Groups.TrackGroup:
  match group:
    case Groups.TrackGroup{tracks, title, origin}:
      Groups.TrackGroup{unique(tracks), title, origin}

def track_ids(items: List<&2, Music.Track>) -> List<&2, Music.TrackId>:
  match items:
    case Nil{}:
      []
    case track <> rest:
      Library.track_id(track) <> track_ids(rest)

def seed_tracks(group: Groups.TrackGroup, limit: Nat) -> List<&2, Music.Track>:
  Groups.seeds(unique_group(group), Nat.min(limit, 5n))

def seed_requests(items: List<&2, Music.Track>) -> List<&2, Catalog.Request>:
  match items:
    case Nil{}:
      []
    case Music.Track{Music.TrackId{id}, _, _, _, _, _} <> rest:
      Catalog.StartRadio{Music.TrackId{id}} <> seed_requests(rest)

def requests_for(group: Groups.TrackGroup, limit: Nat) -> List<&2, Catalog.Request>:
  seed_requests(seed_tracks(group, limit))

def interleave_loop(fuel: Nat, sources: List<&2, List<&2, Music.Track>>, next_sources: List<&2, List<&2, Music.Track>>, output: List<&2, Music.Track>) -> List<&2, Music.Track>:
  match fuel:
    case 0n:
      List.reverse(&2, Music.Track, output)
    case 1n+left:
      match sources:
        case Nil{}:
          interleave_loop(left, List.reverse(&2, List<&2, Music.Track>, next_sources), [], output)
        case Nil{} <> +rest:
          interleave_loop(fuel, rest, Nil{} <> next_sources, output)
        case (track <> +tail) <> +rest:
          interleave_loop(fuel, rest, tail <> next_sources, track <> output)

def source_tracks(sources: List<&2, List<&2, Music.Track>>) -> Nat:
  match sources:
    case Nil{}:
      0n
    case page <> rest:
      Nat.add(List.length(&2, Music.Track, page), source_tracks(rest))

def interleave(+sources: List<&2, List<&2, Music.Track>>) -> List<&2, Music.Track>:
  +fuel = Nat.add(1n, Nat.mul(2n, source_tracks(sources)))
  interleave_loop(fuel, sources, [], [])

def radio_candidates(group: Groups.TrackGroup, source_pages: List<&2, List<&2, Music.Track>>) -> List<&2, Music.Track>:
  unique(without_group(interleave(source_pages), group))

def shuffled_tracks(items: List<&2, Music.Track>, seed: U32) -> List<&2, Music.Track>:
  Queue.shuffled_values(~Music.Track, unique(items), seed)

def tag_smart_shuffle(+original: List<&2, Music.Track>, items: List<&2, Music.Track>) -> List<&2, +Sigma<Music.Track, _ => Bool>>:
  match items:
    case Nil{}:
      []
    case +track <> +rest:
      +is_recommendation = Bool.not(Library.has_track(original, Library.track_id(track)))
      (track, is_recommendation) <> tag_smart_shuffle(original, rest)

def smart_shuffle(+group: Groups.TrackGroup, suggestions: List<&2, Music.Track>, +seed: U32) -> List<&2, +Sigma<Music.Track, _ => Bool>>:
  +original = unique(Groups.tracks(unique_group(group)))
  +eligible = shuffled_tracks(unique(without_group(suggestions, unique_group(group))), Queue.random_next(seed))
  +recommendations = List.take(&2, Music.Track, eligible, Nat.min(List.length(&2, Music.Track, original), List.length(&2, Music.Track, eligible)))
  +combined = List.append(&2, Music.Track, original, recommendations)
  +mixed = shuffled_tracks(combined, Queue.random_next(Queue.random_next(seed)))
  tag_smart_shuffle(original, mixed)

def queue_item_tracks(items: List<&2, +Sigma<Music.Track, _ => Bool>>) -> List<&2, Music.Track>:
  match items:
    case Nil{}:
      []
    case (track, _) <> rest:
      track <> queue_item_tracks(rest)

def recommendation_count(items: List<&2, +Sigma<Music.Track, _ => Bool>>) -> Nat:
  match items:
    case Nil{}:
      0n
    case (_, True{}) <> rest:
      1n+recommendation_count(rest)
    case _ <> rest:
      recommendation_count(rest)

def original_count(items: List<&2, +Sigma<Music.Track, _ => Bool>>) -> Nat:
  match items:
    case Nil{}:
      0n
    case (_, False{}) <> rest:
      1n+original_count(rest)
    case _ <> rest:
      original_count(rest)

type CloudWord is Data:
  CloudWord{name: String, weight: Nat}

def head_eq(+words: List<&2, CloudWord>, +name: String) -> Bool:
  match words:
    case Nil{}:
      False{}
    case CloudWord{+word, _} <> _:
      String.eq(word, name)

def cloud_add.go(+words: List<&2, CloudWord>, +name: String, +same: Bool) -> List<&2, CloudWord>:
  match words:
    case Nil{}:
      [CloudWord{name, 1n}]
    case CloudWord{+word, +weight} <> rest:
      match same:
        case True{}:
          CloudWord{word, 1n+weight} <> rest
        case False{}:
          CloudWord{word, weight} <> cloud_add.go(rest, name, head_eq(rest, name))

def cloud_add(+words: List<&2, CloudWord>, +name: String) -> List<&2, CloudWord>:
  cloud_add.go(words, name, head_eq(words, name))

def head_skip(+items: List<&2, Music.Track>) -> Bool:
  match items:
    case Nil{}:
      True{}
    case Music.Track{_, _, +artist, _, _, _} <> _:
      String.is_empty(artist)

def cloud_from.go(+items: List<&2, Music.Track>, +words: List<&2, CloudWord>, +skip: Bool) -> List<&2, CloudWord>:
  match items:
    case Nil{}:
      words
    case Music.Track{_, _, +artist, _, _, _} <> rest:
      match skip:
        case True{}:
          cloud_from.go(rest, words, head_skip(rest))
        case False{}:
          cloud_from.go(rest, cloud_add(words, artist), head_skip(rest))

def cloud_from(+items: List<&2, Music.Track>, +words: List<&2, CloudWord>) -> List<&2, CloudWord>:
  cloud_from.go(items, words, head_skip(items))

def artist_cloud(+items: List<&2, Music.Track>, +cap: Nat) -> List<&2, CloudWord>:
  List.take(&2, CloudWord, cloud_from(items, []), cap)
