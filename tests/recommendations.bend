import ../src/catalog.bend as Catalog
import ../src/library.bend as Library
import ../src/recommendations.bend as Recommendations
import ../src/track_group.bend as Groups
import ../src/ytmusic.bend as Music

def track(id: String, title: String, artist: String) -> Music.Track:
  Music.Track{Music.TrackId{id}, title, artist, None{}, None{}, None{}}

def ids(items: List<&2, Music.Track>) -> String:
  match items:
    case Music.Track{Music.TrackId{id}, _, _, _, _, _} <> rest:
      id ++ "," ++ ids(rest)
    case Nil{}:
      ""

def expect(ok: Bool, message: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def expect_count(actual: Nat, wanted: Nat, message: String) -> IO(Unit):
  expect(Nat.is_eq(actual, wanted), message)

def verify_unique() -> IO(Unit):
  do IO<Unit>:
    +items : List<&2, Music.Track> = [track("AAAAAAAAAAA", "A", "Artist A"), track("BBBBBBBBBBB", "B", "Artist B"), track("AAAAAAAAAAA", "A duplicate", "Artist A")]
    expect(String.eq(ids(Recommendations.unique(items)), "AAAAAAAAAAA,BBBBBBBBBBB,"), "Stable unique filtering did not preserve the first occurrence of each track ID.")
    +excluded : Groups.TrackGroup = Groups.make([track("AAAAAAAAAAA", "A", "Artist A")], None{}, Groups.ManualSelection{})
    expect(String.eq(ids(Recommendations.without_group(items, excluded)), "BBBBBBBBBBB,"), "TrackGroup exclusion changed the order or removed the wrong track.")

def verify_interleave() -> IO(Unit):
  do IO<Unit>:
    +a : List<&2, Music.Track> = [track("AAAAAAAAAAA", "A1", "A"), track("BBBBBBBBBBB", "A2", "A")]
    +b : List<&2, Music.Track> = [track("CCCCCCCCCCC", "B1", "B"), track("DDDDDDDDDDD", "B2", "B")]
    +c : List<&2, Music.Track> = [track("EEEEEEEEEEE", "C1", "C")]
    +sources : List<&2, List<&2, Music.Track>> = [a, b, c]
    expect(String.eq(ids(Recommendations.interleave(sources)), "AAAAAAAAAAA,CCCCCCCCCCC,EEEEEEEEEEE,BBBBBBBBBBB,DDDDDDDDDDD,"), "Source merge did not use round-robin order while preserving per-source order.")

def verify_group_radio_candidates() -> IO(Unit):
  do IO<Unit>:
    +group : Groups.TrackGroup = Groups.make([track("AAAAAAAAAAA", "A", "Artist A"), track("BBBBBBBBBBB", "B", "Artist B")], Some{"Local mix"}, Groups.LibraryPlaylist{})
    +first : List<&2, Music.Track> = [track("AAAAAAAAAAA", "A", "Artist A"), track("CCCCCCCCCCC", "C", "Artist C"), track("DDDDDDDDDDD", "D", "Artist D")]
    +second : List<&2, Music.Track> = [track("BBBBBBBBBBB", "B", "Artist B"), track("DDDDDDDDDDD", "D duplicate", "Artist D"), track("EEEEEEEEEEE", "E", "Artist E")]
    +pages : List<&2, List<&2, Music.Track>> = [first, second]
    expect(String.eq(ids(Recommendations.radio_candidates(group, pages)), "CCCCCCCCCCC,DDDDDDDDDDD,EEEEEEEEEEE,"), "Group Radio did not exclude source tracks and globally deduplicate merged candidates.")

def verify_requests_and_seeds() -> IO(Unit):
  do IO<Unit>:
    +group : Groups.TrackGroup = Groups.make([
      track("AAAAAAAAAAA", "A", "Artist A"),
      track("BBBBBBBBBBB", "B", "Artist B"),
      track("AAAAAAAAAAA", "A duplicate", "Artist A"),
      track("CCCCCCCCCCC", "C", "Artist C"),
      track("DDDDDDDDDDD", "D", "Artist D"),
      track("EEEEEEEEEEE", "E", "Artist E"),
      track("FFFFFFFFFFF", "F", "Artist F")], None{}, Groups.Favorites{})
    +seeds : List<&2, Music.Track> = Recommendations.seed_tracks(group, 10n)
    expect_count(List.length(&2, Music.Track, seeds), 5n, "The seed count was not clamped to the configured maximum.")
    expect_count(List.length(&2, Catalog.Request, Recommendations.requests_for(group, 3n)), 3n, "Group Radio did not create one request per selected unique seed.")

def source_pattern(+original: List<&2, Music.Track>, items: List<&2, Music.Track>) -> String:
  match items:
    case Nil{}:
      ""
    case +item <> +rest:
      Bool.pick(String, Library.has_track(original, Library.track_id(item)), "O", "R") ++ source_pattern(original, rest)

def has_adjacent_source(+original: List<&2, Music.Track>, items: List<&2, +Sigma<Music.Track, _ => Bool>>) -> Bool:
  +pattern = source_pattern(original, Recommendations.queue_item_tracks(items))
  String.contains(pattern, "OO") || String.contains(pattern, "RR")

def verify_smart_shuffle() -> IO(Unit):
  do IO<Unit>:
    +group : Groups.TrackGroup = Groups.make([
      track("AAAAAAAAAAA", "A", "Artist A"),
      track("BBBBBBBBBBB", "B", "Artist B"),
      track("CCCCCCCCCCC", "C", "Artist C"),
      track("DDDDDDDDDDD", "D", "Artist D"),
      track("AAAAAAAAAAA", "A duplicate", "Artist A")], Some{"Saved playlist"}, Groups.LibraryPlaylist{})
    +few_suggestions : List<&2, Music.Track> = [
      track("AAAAAAAAAAA", "A", "Artist A"),
      track("EEEEEEEEEEE", "E", "Artist E"),
      track("FFFFFFFFFFF", "F", "Artist F"),
      track("EEEEEEEEEEE", "E duplicate", "Artist E")]
    +few_mixed : List<&2, +Sigma<Music.Track, _ => Bool>> = Recommendations.smart_shuffle(group, few_suggestions, 123456)
    +few_tracks : List<&2, Music.Track> = Recommendations.queue_item_tracks(few_mixed)
    expect_count(Recommendations.original_count(few_mixed), 4n, "Smart Shuffle did not preserve each original track exactly once.")
    expect_count(Recommendations.recommendation_count(few_mixed), 2n, "Smart Shuffle did not filter source duplicates and recommendation duplicates.")
    expect_count(List.length(&2, Music.Track, Recommendations.unique(few_tracks)), 6n, "Smart Shuffle output contains duplicate track IDs.")
    expect_count(List.length(&2, Music.Track, few_tracks), 6n, "Smart Shuffle output count is incorrect.")
    +suggestions : List<&2, Music.Track> = [
      track("AAAAAAAAAAA", "A", "Artist A"),
      track("EEEEEEEEEEE", "E", "Artist E"),
      track("FFFFFFFFFFF", "F", "Artist F"),
      track("GGGGGGGGGGG", "G", "Artist G"),
      track("HHHHHHHHHHH", "H", "Artist H"),
      track("EEEEEEEEEEE", "E duplicate", "Artist E")]
    +mixed : List<&2, +Sigma<Music.Track, _ => Bool>> = Recommendations.smart_shuffle(group, suggestions, 123456)
    +tracks : List<&2, Music.Track> = Recommendations.queue_item_tracks(mixed)
    +other_seed : List<&2, +Sigma<Music.Track, _ => Bool>> = Recommendations.smart_shuffle(group, suggestions, 654321)
    +other_tracks : List<&2, Music.Track> = Recommendations.queue_item_tracks(other_seed)
    expect_count(Recommendations.original_count(mixed), 4n, "Smart Shuffle did not preserve every original track.")
    expect_count(Recommendations.recommendation_count(mixed), 4n, "Smart Shuffle did not use up to 50% recommendations when enough were available.")
    expect_count(List.length(&2, Music.Track, Recommendations.unique(tracks)), 8n, "Smart Shuffle output contains duplicate track IDs.")
    expect_count(List.length(&2, Music.Track, tracks), 8n, "Smart Shuffle did not cap recommendations to half the resulting queue.")
    expect(has_adjacent_source(Groups.tracks(group), mixed), "Smart Shuffle still uses a fixed alternating insertion pattern instead of shuffling the combined queue.")
    expect(Bool.not(String.eq(ids(tracks), ids(other_tracks))), "Smart Shuffle ignored its random seed for the final queue order.")


def main() -> IO(Unit):
  do IO<Unit>:
    verify_unique()
    verify_interleave()
    verify_group_radio_candidates()
    verify_requests_and_seeds()
    verify_smart_shuffle()
    IO.print("Recommendation tests passed.")
