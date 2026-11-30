import Base
import ./catalog.bend as Catalog
import ./catalog_io.bend as CatalogIO
import ./controls.bend as Controls
import ./history.bend as History
import ./ytmusic.bend as Music

type Scan is Data:
  More{next: Catalog.Continuation, tracks: List<&2, Music.Track>}
  Complete{tracks: List<&2, Music.Track>}
  Rejected{cause: String}

def next_page(repeated: Bool, fits: Bool, next: Maybe<&2, Catalog.Continuation>, tracks: List<&2, Music.Track>) -> Scan:
  match repeated fits next:
    case True{} _ _:
      Rejected{"YouTube Music repeated a playlist continuation."}
    case False{} False{} _:
      Rejected{"Playlist exceeds the import scan limit."}
    case False{} True{} Some{token}:
      More{token, tracks}
    case False{} True{} None{}:
      Complete{List.reverse(&2, Music.Track, tracks)}

def page(result: Catalog.Search, seen: List<&2, String>, tracks: List<&2, Music.Track>) -> Scan:
  match result:
    case Catalog.PlaylistRows{rows, +next, _}:
      +all = List.append(&2, Music.Track, List.reverse(&2, Music.Track, Controls.songs(rows)), tracks)
      next_page(History.repeated(next, seen), Nat.is_le(List.length(&2, Music.Track, all), 4096n), next, all)
    case Catalog.SearchFailed{cause}:
      Rejected{cause}
    case _:
      Rejected{"Unexpected playlist response."}

def collect(remaining: Nat, state: Scan, +family: Catalog.AddressFamily, seen: List<&2, String>) -> IO(Result<&2, &2, String, List<&2, Music.Track>>):
  match remaining state:
    case _ Complete{tracks}:
      IO.pure(Result<&2, &2, String, List<&2, Music.Track>>, Done{tracks})
    case _ Rejected{cause}:
      IO.pure(Result<&2, &2, String, List<&2, Music.Track>>, Fail{cause})
    case 0n More{_, _}:
      IO.pure(Result<&2, &2, String, List<&2, Music.Track>>, Fail{"Playlist exceeds the import page limit."})
    case 1n+left More{Catalog.Continuation{+token}, tracks}:
      do IO<Result<&2, &2, String, List<&2, Music.Track>>>:
        batch : Catalog.Search <- CatalogIO.load(Catalog.ContinuePlaylist{Catalog.Continuation{token}}, family)
        +used : List<&2, String> = token <> seen
        collect(left, page(batch, used, tracks), family, used)

def load(id: Catalog.PlaylistId, +family: Catalog.AddressFamily) -> IO(Result<&2, &2, String, List<&2, Music.Track>>):
  do IO<Result<&2, &2, String, List<&2, Music.Track>>>:
    first : Catalog.Search <- CatalogIO.load(Catalog.BrowsePlaylist{id, ""}, family)
    collect(63n, page(first, [], []), family, [])
