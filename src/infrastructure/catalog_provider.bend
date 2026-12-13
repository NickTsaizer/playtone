import Base
import ../application/catalog_ports.bend as Ports
import ../catalog.bend as Catalog
import ../errors.bend as Errors
import ../network_retry.bend as Retry
import ../ytmusic.bend as Music

type CurlReply is Data:
  Received{status: U32, body: String, error: String}
  RunFailed{code: U32, cause: String}

def curl_reply(result: Result<&1, &1, U32 & String, U32 & (String & String)>) -> CurlReply:
  match result:
    case Done{(status, (body, error))}:
      Received{status, body, error}
    case Fail{(code, cause)}:
      RunFailed{code, cause}

def curl(family: Catalog.AddressFamily, +request: Catalog.Request, version: String) -> IO(CurlReply):
  do IO<CurlReply>:
    result : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("curl", Catalog.search_args(family, request), Catalog.request_body(request, version), Catalog.capture_limit(request), 11000)
    return curl_reply(result)

def http_status(marker: Maybe<&2, String>) -> U32:
  match marker:
    case Some{+line}:
      Bool.pick(U32, String.starts_with(line, "playtone-http:"), Maybe.default(&2, U32, U32.read(String.drop(line, 14n)), 0), 0)
    case None{}:
      0

def request_retry(result: CurlReply) -> Bool:
  match result:
    case Received{22, _, error}:
      Retry.http_retry(http_status(List.last(&2, String, String.lines(String.trim_end(error)))))
    case Received{status, _, error}:
      Catalog.transport_retry(status, error)
    case RunFailed{110, _}:
      True{}
    case _:
      False{}

def capture_failure(code: U32, cause: String, +request: Catalog.Request) -> Catalog.Search:
  match code:
    case 27:
      # On Linux, Process.run returns EFBIG when combined output exceeds its limit.
      Catalog.SearchFailed{"YouTube Music " ++ Catalog.endpoint(request) ++ " response exceeded the " ++ U32.show(Catalog.capture_limit(request)) ++ "-byte limit."}
    case _:
      Catalog.SearchFailed{"Could not run curl: " ++ cause}

def reply(result: CurlReply, +request: Catalog.Request) -> Catalog.Search:
  match result:
    case Received{0, out, _}:
      Catalog.parse(request, out)
    case Received{status, _, err}:
      Catalog.SearchFailed{"YouTube Music " ++ Catalog.endpoint(request) ++ " failed (curl exit " ++ U32.show(status) ++ "): " ++ Music.first_line(String.lines(String.trim(err)))}
    case RunFailed{code, cause}:
      capture_failure(code, cause, request)

def switched(result: CurlReply, family: Catalog.AddressFamily) -> Bool:
  match result family:
    case Received{status, _, error} _:
      Catalog.retry_ipv4(family, status, error)
    case RunFailed{110, _} Catalog.Ipv6{}:
      True{}
    case _ _:
      False{}

def primary_error(result: Catalog.Search, fallback: Bool, previous: Maybe<&2, String>) -> Maybe<&2, String>:
  match result fallback:
    case Catalog.SearchFailed{cause} True{}:
      Some{cause}
    case _ _:
      previous

def report_attempt(primary: Maybe<&2, String>, result: Catalog.Search) -> Catalog.Search:
  match primary:
    case Some{cause}:
      Catalog.retried(result, cause)
    case None{}:
      result

def attempts(remaining: Nat, retry: Bool, +result: CurlReply, +pause: U32, +request: Catalog.Request, +family: Catalog.AddressFamily, +version: String, +primary: Maybe<&2, String>) -> IO(Catalog.Search):
  match remaining retry:
    case 1n+left True{}:
      do IO<Catalog.Search>:
        +fallback : Bool = switched(result, family)
        +address : Catalog.AddressFamily = Bool.pick(Catalog.AddressFamily, fallback, Catalog.Ipv4{}, family)
        prior : Maybe<&2, String> = primary_error(reply(result, request), fallback, primary)
        IO.sleep(pause)
        +next : CurlReply <- curl(address, request, version)
        attempts(left, request_retry(next), next, (pause + Retry.delay_step() : U32), request, address, version, prior)
    case _ _:
      IO.pure(Catalog.Search, report_attempt(primary, reply(result, request)))

def retry_empty(retry: Bool, +request: Catalog.Request, +version: String, result: Catalog.Search) -> IO(Catalog.Search):
  match retry:
    case True{}:
      do IO<Catalog.Search>:
        +next : CurlReply <- curl(Catalog.Ipv4{}, request, version)
        attempts(Retry.count(), request_retry(next), next, Retry.delay_step(), request, Catalog.Ipv4{}, version, Some{"IPv6 returned an empty catalog response."})
    case False{}:
      IO.pure(Catalog.Search, result)

def page(+request: Catalog.Request, +family: Catalog.AddressFamily, +version: String) -> IO(Catalog.Search):
  do IO<Catalog.Search>:
    +result : CurlReply <- curl(family, request, version)
    +answer : Catalog.Search <- attempts(Retry.count(), request_retry(result), result, Retry.delay_step(), request, family, version, None{})
    retry_empty(Catalog.needs_ipv4_retry(family, answer), request, version, answer)

def single_release(+request: Catalog.Request, +family: Catalog.AddressFamily, +version: String) -> IO(Catalog.Search):
  do IO<Catalog.Search>:
    +result : CurlReply <- curl(family, request, version)
    attempts(2n, request_retry(result), result, Retry.delay_step(), request, family, version, None{})

def client_version() -> IO(Result<&1, &1, U32 & String, U32 & (String & String)>):
  Process.run("date", ["-u", "+1.%Y%m%d.01.00"], "", 512, 500)

def probe_with_version(clock: Result<&1, &1, U32 & String, U32 & (String & String)>) -> IO(Catalog.AddressFamily):
  match clock:
    case Done{(0, (version, _))}:
      do IO<Catalog.AddressFamily>:
        result : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("curl", Catalog.probe_args(), Catalog.request_body(Catalog.SearchSongs{"music"}, String.trim(version)), 1000000, 2500)
        return Catalog.probe_family(result)
    case _:
      IO.pure(Catalog.AddressFamily, Catalog.Ipv4{})

def probe_ipv6() -> IO(Catalog.AddressFamily):
  do IO<Catalog.AddressFamily>:
    clock : Result<&1, &1, U32 & String, U32 & (String & String)> <- client_version()
    probe_with_version(clock)

def single_request(found: Maybe<&2, Catalog.Request>, family: Catalog.AddressFamily, version: String) -> IO(Maybe<&2, Chan(Catalog.Search)>):
  match found:
    case Some{request}:
      do IO<Maybe<&2, Chan(Catalog.Search)>>:
        job : Chan(Catalog.Search) <- IO.fork(Catalog.Search, single_release(request, family, version))
        return Some{job}
    case None{}:
      IO.pure(Maybe<&2, Chan(Catalog.Search)>, None{})

def single_jobs(requests: List<&2, Maybe<&2, Catalog.Request>>, +family: Catalog.AddressFamily, +version: String) -> IO(List<&2, Maybe<&2, Chan(Catalog.Search)>>):
  match requests:
    case Nil{}:
      IO.pure(List<&2, Maybe<&2, Chan(Catalog.Search)>>, [])
    case request <> rest:
      do IO<List<&2, Maybe<&2, Chan(Catalog.Search)>>>:
        job : Maybe<&2, Chan(Catalog.Search)> <- single_request(request, family, version)
        tail : List<&2, Maybe<&2, Chan(Catalog.Search)>> <- single_jobs(rest, family, version)
        return job <> tail

def resolve_single_jobs(items: List<&2, Catalog.Entry>, jobs: List<&2, Maybe<&2, Chan(Catalog.Search)>>, +artist: String) -> IO(List<&2, Catalog.Entry>):
  match items jobs:
    case Nil{} Nil{}:
      IO.pure(List<&2, Catalog.Entry>, [])
    case _ <> rest Some{job} <> tail:
      do IO<List<&2, Catalog.Entry>>:
        result : Catalog.Search <- IO.join(Catalog.Search, job)
        remaining : List<&2, Catalog.Entry> <- resolve_single_jobs(rest, tail, artist)
        return List.append(&2, Catalog.Entry, Catalog.single_result(result, artist), remaining)
    case +entry <> rest None{} <> tail:
      do IO<List<&2, Catalog.Entry>>:
        remaining : List<&2, Catalog.Entry> <- resolve_single_jobs(rest, tail, artist)
        return Catalog.preserve_non_single(Catalog.single_release(entry), entry, remaining)
    case _ _:
      IO.pure(List<&2, Catalog.Entry>, [])

def expand_artist_singles(result: Catalog.Search, family: Catalog.AddressFamily, version: String) -> IO(Catalog.Search):
  match result:
    case Catalog.Rows{+items}:
      do IO<Catalog.Search>:
        jobs : List<&2, Maybe<&2, Chan(Catalog.Search)>> <- single_jobs(Catalog.single_requests(items), family, version)
        expanded : List<&2, Catalog.Entry> <- resolve_single_jobs(items, jobs, Catalog.artist_profile_name(items))
        return Catalog.Rows{expanded}
    case Catalog.RowsOverIpv4{+items}:
      do IO<Catalog.Search>:
        jobs : List<&2, Maybe<&2, Chan(Catalog.Search)>> <- single_jobs(Catalog.single_requests(items), family, version)
        expanded : List<&2, Catalog.Entry> <- resolve_single_jobs(items, jobs, Catalog.artist_profile_name(items))
        return Catalog.RowsOverIpv4{expanded}
    case other:
      IO.pure(Catalog.Search, other)

def versioned_page(request: Catalog.Request, +family: Catalog.AddressFamily, +version: String) -> IO(Catalog.Search):
  match request:
    case Catalog.BrowseArtist{_}:
      do IO<Catalog.Search>:
        result : Catalog.Search <- page(request, family, version)
        expand_artist_singles(result, family, version)
    case _:
      page(request, family, version)

def parallel_search(+query: String, +family: Catalog.AddressFamily, +version: String) -> IO(Catalog.Search):
  do IO<Catalog.Search>:
    artist_job : Chan(Catalog.Search) <- IO.fork(Catalog.Search, page(Catalog.SearchArtists{query}, family, version))
    playlist_job : Chan(Catalog.Search) <- IO.fork(Catalog.Search, page(Catalog.SearchPlaylists{query}, family, version))
    songs : Catalog.Search <- page(Catalog.SearchSongs{query}, family, version)
    artists : Catalog.Search <- IO.join(Catalog.Search, artist_job)
    playlists : Catalog.Search <- IO.join(Catalog.Search, playlist_job)
    return Catalog.combine(Catalog.category(artists, "Artists"), Catalog.combine(Catalog.category(songs, "Songs"), Catalog.category(playlists, "Playlists")))

def with_version(clock: Result<&1, &1, U32 & String, U32 & (String & String)>, request: Ports.Request, family: Catalog.AddressFamily) -> IO(Catalog.Search):
  match clock request:
    case Done{(0, (version, _))} Ports.Page{page_request}:
      versioned_page(page_request, family, String.trim(version))
    case Done{(0, (version, _))} Ports.SearchAll{query}:
      parallel_search(query, family, String.trim(version))
    case _ _:
      IO.pure(Catalog.Search, Catalog.SearchFailed{"Could not read the date for the YouTube Music client version."})

def logged(area: String, result: Catalog.Search) -> IO(Catalog.Search):
  match result:
    case Catalog.SearchFailed{+cause}:
      do IO<Catalog.Search>:
        Errors.write_error_log(area, cause)
        return Catalog.SearchFailed{cause}
    case found:
      IO.pure(Catalog.Search, found)

def validated(valid: Bool, request: Ports.Request, family: Catalog.AddressFamily, area: String) -> IO(Catalog.Search):
  match valid:
    case True{}:
      do IO<Catalog.Search>:
        clock : Result<&1, &1, U32 & String, U32 & (String & String)> <- client_version()
        result : Catalog.Search <- with_version(clock, request, family)
        logged(area, result)
    case False{}:
      logged(area, Catalog.invalid_query())

def fetch(request: Ports.Request, family: Catalog.AddressFamily) -> IO(Catalog.Search):
  match request:
    case Ports.Page{+page_request}:
      validated(Catalog.valid_request(page_request), request, family, "catalog " ++ Catalog.endpoint(page_request))
    case Ports.SearchAll{+query}:
      validated(Catalog.valid_query(query), request, family, "catalog search")
