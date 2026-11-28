import Base
import ./catalog.bend as Catalog
import ./errors.bend as Errors

def logged(area: String, result: Catalog.Search) -> IO(Catalog.Search):
  match result:
    case Catalog.SearchFailed{+cause}:
      do IO<Catalog.Search>:
        Errors.write_error_log(area, cause)
        return Catalog.SearchFailed{cause}
    case found:
      IO.pure(Catalog.Search, found)

def load(+request: Catalog.Request, family: Catalog.AddressFamily) -> IO(Catalog.Search):
  do IO<Catalog.Search>:
    result : Catalog.Search <- Catalog.load_if(Catalog.valid_request(request), request, family)
    logged("catalog " ++ Catalog.endpoint(request), result)

def search(query: String, family: Catalog.AddressFamily) -> IO(Catalog.Search):
  load(Catalog.SearchSongs{query}, family)

def full_search(+query: String, family: Catalog.AddressFamily) -> IO(Catalog.Search):
  do IO<Catalog.Search>:
    result : Catalog.Search <- Catalog.full_if(Catalog.valid_query(query), query, family)
    logged("catalog search", result)

def recover_cover(id: String, query: String) -> IO(String):
  do IO<String>:
    family : Catalog.AddressFamily <- Catalog.probe_ipv6()
    found : Catalog.Search <- search(String.take(String.trim(query), Catalog.query_limit()), family)
    return Catalog.cover_result(found, id)
