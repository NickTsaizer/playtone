import Base
import ./catalog.bend as Catalog
import ./application/catalog_ports.bend as Ports
import ./recommendations.bend as Recommendations
import ./track_group.bend as Groups
import ./ytmusic.bend as Music

type Batch is Type:
  Batch{pages: List<&2, List<&2, Music.Track>>, successes: Nat, failures: Nat, sources: List<&2, Catalog.RadioSource>}

def entry_tracks(items: List<&2, Catalog.Entry>) -> List<&2, Music.Track>:
  match items:
    case Nil{}:
      []
    case Catalog.Song{track} <> rest:
      track <> entry_tracks(rest)
    case _ <> rest:
      entry_tracks(rest)

def track_entries(items: List<&2, Music.Track>) -> List<&2, Catalog.Entry>:
  match items:
    case Nil{}:
      []
    case track <> rest:
      Catalog.Song{track} <> track_entries(rest)

def radio_page_tracks(result: Catalog.Search) -> List<&2, Music.Track>:
  match result:
    case Catalog.PlaylistRows{items, _, _, _, _}:
      entry_tracks(items)
    case Catalog.Rows{items}:
      entry_tracks(items)
    case Catalog.RowsOverIpv4{items}:
      entry_tracks(items)
    case _:
      []

def radio_seen_token(seen: List<&2, String>, +token: String) -> Bool:
  match seen:
    case Nil{}:
      False{}
    case value <> rest:
      String.eq(value, token) || radio_seen_token(rest, token)

def radio_next(+next: Maybe<&2, Catalog.Continuation>, +seen: List<&2, String>) -> Maybe<&2, Catalog.Continuation>:
  match next:
    case Some{Catalog.Continuation{+token}}:
      Bool.pick(Maybe<&2, Catalog.Continuation>, radio_seen_token(seen, token), None{}, next)
    case None{}:
      None{}

def radio_batch_append(seed: Music.TrackId, result: Catalog.Search, tail: Batch) -> Batch:
  match result tail:
    case Catalog.PlaylistRows{items, next, _, _, _} Batch{pages, successes, failures, sources}:
      Batch{entry_tracks(items) <> pages, 1n+successes, failures,
        Catalog.RadioSource{seed, next, []} <> sources}
    case Catalog.Rows{items} Batch{pages, successes, failures, sources}:
      Batch{entry_tracks(items) <> pages, 1n+successes, failures,
        Catalog.RadioSource{seed, None{}, []} <> sources}
    case Catalog.RowsOverIpv4{items} Batch{pages, successes, failures, sources}:
      Batch{entry_tracks(items) <> pages, 1n+successes, failures,
        Catalog.RadioSource{seed, None{}, []} <> sources}
    case _ Batch{pages, successes, failures, sources}:
      Batch{pages, successes, 1n+failures, Catalog.RadioSource{seed, None{}, []} <> sources}

def radio_pages(~fetch: Ports.Fetch(), seeds: List<&2, Music.Track>, +address: Catalog.AddressFamily) -> IO(Batch):
  match seeds:
    case Nil{}:
      IO.pure(Batch, Batch{[], 0n, 0n, []})
    case Music.Track{Music.TrackId{+id}, _, _, _, _, _} <> rest:
      do IO<Batch>:
        result : Catalog.Search <- fetch(Ports.Page{Catalog.StartRadio{Music.TrackId{id}}}, address)
        tail : Batch <- radio_pages(~fetch, rest, address)
        return radio_batch_append(Music.TrackId{id}, result, tail)

def radio_continue_source(result: Catalog.Search, +source: Catalog.RadioSource) -> Catalog.RadioSource:
  match result:
    case Catalog.PlaylistRows{_, +next, _, _, _}:
      match source:
        case Catalog.RadioSource{seed, Some{Catalog.Continuation{+token}}, seen}:
          +used : List<&2, String> = token <> seen
          Catalog.RadioSource{seed, radio_next(next, used), used}
        case _:
          source
    case Catalog.Rows{_}:
      match source:
        case Catalog.RadioSource{seed, _, seen}:
          Catalog.RadioSource{seed, None{}, seen}
    case Catalog.RowsOverIpv4{_}:
      match source:
        case Catalog.RadioSource{seed, _, seen}:
          Catalog.RadioSource{seed, None{}, seen}
    case _:
      source

def radio_continue_append(+result: Catalog.Search, +source: Catalog.RadioSource, tail: Batch) -> Batch:
  match result tail:
    case Catalog.PlaylistRows{items, _, _, _, _} Batch{pages, successes, failures, sources}:
      Batch{entry_tracks(items) <> pages, 1n+successes, failures,
        radio_continue_source(result, source) <> sources}
    case Catalog.Rows{items} Batch{pages, successes, failures, sources}:
      Batch{entry_tracks(items) <> pages, 1n+successes, failures,
        radio_continue_source(result, source) <> sources}
    case Catalog.RowsOverIpv4{items} Batch{pages, successes, failures, sources}:
      Batch{entry_tracks(items) <> pages, 1n+successes, failures,
        radio_continue_source(result, source) <> sources}
    case _ Batch{pages, successes, failures, sources}:
      Batch{pages, successes, 1n+failures, source <> sources}

def keep_radio_source(seed: Music.TrackId, seen: List<&2, String>, tail: Batch) -> Batch:
  match tail:
    case Batch{pages, successes, failures, sources}:
      Batch{pages, successes, failures, Catalog.RadioSource{seed, None{}, seen} <> sources}

def continue_radio_sources(~fetch: Ports.Fetch(), sources: List<&2, Catalog.RadioSource>, +address: Catalog.AddressFamily) -> IO(Batch):
  match sources:
    case Nil{}:
      IO.pure(Batch, Batch{[], 0n, 0n, []})
    case Catalog.RadioSource{seed, None{}, seen} <> rest:
      do IO<Batch>:
        tail : Batch <- continue_radio_sources(~fetch, rest, address)
        return keep_radio_source(seed, seen, tail)
    case Catalog.RadioSource{+seed, Some{+next}, seen} <> rest:
      do IO<Batch>:
        result : Catalog.Search <- fetch(Ports.Page{Catalog.ContinueRadio{seed, next}}, address)
        tail : Batch <- continue_radio_sources(~fetch, rest, address)
        return radio_continue_append(result, Catalog.RadioSource{seed, Some{next}, seen}, tail)

def radio_notice(failures: Nat) -> String:
  Bool.pick(String, Nat.is_eq(failures, 0n), "", "Some radio sources could not be loaded.")

def group_radio_search(+group: Groups.TrackGroup, batch: Batch) -> Catalog.Search:
  match batch:
    case Batch{pages, successes, failures, sources}:
      +tracks = Recommendations.radio_candidates(group, pages)
      +blocked = Recommendations.track_ids(Groups.tracks(group))
      +notice = radio_notice(failures)
      Bool.pick(Catalog.Search, Nat.is_eq(successes, 0n),
        Catalog.SearchFailed{"YouTube Music did not return any usable radio source."},
        Catalog.PlaylistRows{track_entries(tracks), None{}, notice, sources, blocked})

def smart_shuffle_search(+group: Groups.TrackGroup, batch: Batch, title: String, seed: U32) -> Catalog.Search:
  match batch:
    case Batch{pages, successes, failures, _}:
      +tracks = Recommendations.radio_candidates(group, pages)
      +mixed = Recommendations.smart_shuffle(group, tracks, seed)
      +notice = radio_notice(failures)
      Bool.pick(Catalog.Search, Nat.is_eq(successes, 0n),
        Catalog.SearchFailed{"YouTube Music did not return any usable radio source."},
        Catalog.PlaylistRows{track_entries(Recommendations.queue_item_tracks(mixed)), None{}, notice, [], []})

def fetch_group_radio(~fetch: Ports.Fetch(), +group: Groups.TrackGroup, address: Catalog.AddressFamily) -> IO(Catalog.Search):
  +seeds = Recommendations.seed_tracks(group, 5n)
  do IO<Catalog.Search>:
    batch : Batch <- radio_pages(~fetch, seeds, address)
    return group_radio_search(group, batch)

def fetch_smart_shuffle(~fetch: Ports.Fetch(), +group: Groups.TrackGroup, address: Catalog.AddressFamily, title: String) -> IO(Catalog.Search):
  +seeds = Recommendations.seed_tracks(group, 5n)
  do IO<Catalog.Search>:
    batch : Batch <- radio_pages(~fetch, seeds, address)
    now : Nat <- IO.now()
    return smart_shuffle_search(group, batch, title, U32.from_nat(now))

def artist_radio_search(~fetch: Ports.Fetch(), result: Catalog.Search, address: Catalog.AddressFamily, title: String) -> IO(Catalog.Search):
  +tracks = radio_page_tracks(result)
  +group = Groups.artist_top_tracks(title, tracks)
  fetch_group_radio(~fetch, group, address)

def radio_continue_search(blocked: List<&2, Music.TrackId>, batch: Batch) -> Catalog.Search:
  match batch:
    case Batch{pages, successes, failures, sources}:
      +tracks = Recommendations.unique(Recommendations.interleave(pages))
      +notice = radio_notice(failures)
      Bool.pick(Catalog.Search, Nat.is_eq(successes, 0n),
        Catalog.SearchFailed{"YouTube Music did not return any usable radio source."},
        Catalog.PlaylistRows{track_entries(tracks), None{}, notice, sources, blocked})

def fetch_recommendation(~fetch: Ports.Fetch(), mode: Nat, +group: Groups.TrackGroup, artist_id: String, title: String, +address: Catalog.AddressFamily) -> IO(Catalog.Search):
  match mode:
    case 2n:
      do IO<Catalog.Search>:
        artist : Catalog.Search <- fetch(Ports.Page{Catalog.BrowseArtist{Catalog.ArtistId{artist_id}}}, address)
        artist_radio_search(~fetch, artist, address, title)
    case 1n:
      fetch_smart_shuffle(~fetch, group, address, title)
    case _:
      fetch_group_radio(~fetch, group, address)

def fetch_radio_continuation(~fetch: Ports.Fetch(), sources: List<&2, Catalog.RadioSource>, blocked: List<&2, Music.TrackId>, address: Catalog.AddressFamily) -> IO(Catalog.Search):
  do IO<Catalog.Search>:
    batch : Batch <- continue_radio_sources(~fetch, sources, address)
    return radio_continue_search(blocked, batch)

