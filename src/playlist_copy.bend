import Base
import ./catalog.bend as Catalog
import ./application/catalog_ports.bend as Ports
import ./history.bend as History
import ./ytmusic.bend as Music

type Scan is Data:
  More{next: Catalog.Continuation, tracks: List<&2, Music.Track>, family: Catalog.AddressFamily}
  Complete{tracks: List<&2, Music.Track>, family: Catalog.AddressFamily}
  Rejected{cause: String, family: Catalog.AddressFamily}

type Load is Data:
  Loaded{family: Catalog.AddressFamily, tracks: List<&2, Music.Track>}
  Failed{family: Catalog.AddressFamily, cause: String}

def next_page(repeated: Bool, fits: Bool, next: Maybe<&2, Catalog.Continuation>, tracks: List<&2, Music.Track>, family: Catalog.AddressFamily) -> Scan:
  match repeated fits next:
    case True{} _ _:
      Rejected{"YouTube Music repeated a playlist continuation.", family}
    case False{} False{} _:
      Rejected{"Playlist exceeds the import scan limit.", family}
    case False{} True{} Some{token}:
      More{token, tracks, family}
    case False{} True{} None{}:
      Complete{List.reverse(&2, Music.Track, tracks), family}

def page_result(result: Catalog.Search, seen: List<&2, String>, tracks: List<&2, Music.Track>, family: Catalog.AddressFamily) -> Scan:
  match result:
    case Catalog.PlaylistRows{rows, +next, _, _, _}:
      +all = List.append(&2, Music.Track, List.reverse(&2, Music.Track, Catalog.songs(rows)), tracks)
      next_page(History.repeated(next, seen), Nat.is_le(List.length(&2, Music.Track, all), 4096n), next, all, family)
    case Catalog.SearchFailed{cause}:
      Rejected{cause, family}
    case _:
      Rejected{"Unexpected playlist response.", family}

def page(+result: Catalog.Search, seen: List<&2, String>, tracks: List<&2, Music.Track>, family: Catalog.AddressFamily) -> Scan:
  +actual = Catalog.effective_family(family, result)
  page_result(result, seen, tracks, actual)

def collect(~fetch: Ports.Fetch(), remaining: Nat, state: Scan, seen: List<&2, String>) -> IO(Load):
  match remaining state:
    case _ Complete{tracks, family}:
      IO.pure(Load, Loaded{family, tracks})
    case _ Rejected{cause, family}:
      IO.pure(Load, Failed{family, cause})
    case 0n More{_, _, family}:
      IO.pure(Load, Failed{family, "Playlist exceeds the import page limit."})
    case 1n+left More{Catalog.Continuation{+token}, tracks, +family}:
      do IO<Load>:
        batch : Catalog.Search <- fetch(Ports.Page{Catalog.ContinuePlaylist{Catalog.Continuation{token}}}, family)
        +used : List<&2, String> = token <> seen
        collect(~fetch, left, page(batch, used, tracks, family), used)

def load(~fetch: Ports.Fetch(), id: Catalog.PlaylistId, +family: Catalog.AddressFamily) -> IO(Load):
  do IO<Load>:
    first : Catalog.Search <- fetch(Ports.Page{Catalog.BrowsePlaylist{id, ""}}, family)
    collect(~fetch, 63n, page(first, [], [], family), [])
