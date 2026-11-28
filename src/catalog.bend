import Base
import ./duration.bend as Duration
import ./json.bend as Json
import ./network_retry.bend as Retry
import ./safe_text.bend as Text
import ./ytmusic.bend as Music

type ArtistId is Data:
  ArtistId{value: String}

type PlaylistId is Data:
  PlaylistId{value: String}

type Entry is Data:
  Song{track: Music.Track}
  Artist{id: ArtistId, title: String, description: String}
  Playlist{id: PlaylistId, title: String, description: String}

type Continuation is Data:
  Continuation{token: String}

type Request is Data:
  SearchSongs{query: String}
  SearchArtists{query: String}
  SearchPlaylists{query: String}
  BrowseArtist{id: ArtistId}
  BrowsePlaylist{id: PlaylistId}
  ContinuePlaylist{next: Continuation}

type Action is Data:
  NoAction{}
  PlaySong{track: Music.Track}
  OpenPage{title: String, request: Request}

type Search is Data:
  Rows{items: List<&2, Entry>}
  RowsOverIpv4{items: List<&2, Entry>}
  PlaylistRows{items: List<&2, Entry>, next: Maybe<&2, Continuation>, notice: String}
  SearchFailed{message: String}

type AddressFamily is Data:
  Ipv6{}
  Ipv4{}

type Lookup is Data:
  IdleSearch{generation: Nat}
  PendingSearch{generation: Nat}

def activate(entry: Maybe<&2, Entry>) -> Action:
  match entry:
    case None{}:
      NoAction{}
    case Some{Song{track}}:
      PlaySong{track}
    case Some{Artist{id, title, _}}:
      OpenPage{title, BrowseArtist{id}}
    case Some{Playlist{id, title, _}}:
      OpenPage{title, BrowsePlaylist{id}}

def claim(lookup: Lookup) -> Maybe<&2, Nat>:
  match lookup:
    case IdleSearch{generation}:
      Some{1n+generation}
    case PendingSearch{_}:
      None{}

def current(same: Bool, result: Search) -> Maybe<&2, Search>:
  match same:
    case True{}:
      Some{result}
    case False{}:
      None{}

def accept_search(generation: Nat, received: Nat, result: Search) -> Maybe<&2, Search>:
  current(Nat.is_eq(generation, received), result)

def receive(lookup: Lookup, received: Nat, result: Search) -> Maybe<&2, Search>:
  match lookup:
    case PendingSearch{generation}:
      accept_search(generation, received, result)
    case IdleSearch{_}:
      None{}

def artist_id_if(valid: Bool, value: String) -> Maybe<&2, ArtistId>:
  match valid:
    case True{}:
      Some{ArtistId{value}}
    case False{}:
      None{}

def artist_id(+value: String) -> Maybe<&2, ArtistId>:
  artist_id_if(String.starts_with(value, "UC") && Nat.is_eq(String.length(value), 24n) && Music.valid_chars(value), value)

def playlist_id_if(valid: Bool, value: String) -> Maybe<&2, PlaylistId>:
  match valid:
    case True{}:
      Some{PlaylistId{value}}
    case False{}:
      None{}

def playlist_id(+value: String) -> Maybe<&2, PlaylistId>:
  playlist_id_if(String.starts_with(value, "VL") && Nat.is_le(4n, String.length(value)) && Nat.is_le(String.length(value), 120n) && Music.valid_chars(value), value)

def sections(tab: Json.Value) -> List<&2, Json.Value>:
  Json.items(Json.path(["tabRenderer", "content", "sectionListRenderer", "contents"], tab))

def shelf(section: Json.Value) -> List<&2, Json.Value>:
  Json.items(Json.path(["musicShelfRenderer", "contents"], section))

def renderer(item: Json.Value) -> Json.Value:
  Json.field(item, "musicResponsiveListItemRenderer")

def column(item: Json.Value) -> List<&2, Json.Value>:
  Json.items(Json.path(["musicResponsiveListItemFlexColumnRenderer", "text", "runs"], item))

def run_text(item: Json.Value) -> String:
  Json.text(Json.field(item, "text"))

def title_runs(runs: List<&2, Json.Value>) -> String:
  match runs:
    case Nil{}:
      ""
    case run <> tail:
      run_text(run) ++ title_runs(tail)

def separator(text: String) -> Bool:
  String.eq(String.trim(text), "•")

def credit_runs(runs: List<&2, Json.Value>, +credit: String, active: Bool) -> String:
  match runs active:
    case run <> tail True{}:
      +text = run_text(run)
      +more = Bool.not(separator(text))
      credit_runs(tail, Bool.pick(String, more, credit ++ text, credit), more)
    case _ _:
      String.trim(credit)

def artwork_url(+url: String) -> Bool:
  Music.visible(url, 33) && (String.starts_with(url, "https://yt3.googleusercontent.com/") || String.starts_with(url, "https://lh3.googleusercontent.com/") || String.starts_with(url, "https://i.ytimg.com/"))

def small_cover_dimension(parsed: Maybe<&2, U32>) -> Bool:
  match parsed:
    case Some{+size}:
      U32.is_lt(0, size) && U32.is_lt(size, 1024)
    case None{}:
      False{}

def sized_cover_variant(+root: String, flags: List<&2, String>, +original: String) -> String:
  match flags:
    case +width <> +height <> "l90" <> "rj" <> Nil{}:
      +path = Bool.not(String.contains(root, "?") || String.contains(root, "#"))
      +known = path && String.starts_with(width, "w") && String.starts_with(height, "h")
      +small = small_cover_dimension(U32.read(String.drop(width, 1n))) && small_cover_dimension(U32.read(String.drop(height, 1n)))
      Bool.pick(String, known && small, root ++ "=w1024-h1024-l90-rj", original)
    case _:
      original

def cover_variant(parts: List<&2, String>, +original: String) -> String:
  match parts:
    case root <> flags <> Nil{}:
      sized_cover_variant(root, String.split(flags, '-'), original)
    case _:
      original

def higher_resolution(known_host: Bool, +url: String) -> String:
  match known_host:
    case True{}:
      cover_variant(String.split(url, '='), url)
    case False{}:
      url

def approved_artwork(valid: Bool, +url: String, previous: Maybe<&2, String>) -> Maybe<&2, String>:
  match valid:
    case True{}:
      Some{higher_resolution(String.starts_with(url, "https://yt3.googleusercontent.com/"), url)}
    case False{}:
      previous

def artwork(items: List<&2, Json.Value>, previous: Maybe<&2, String>) -> Maybe<&2, String>:
  match items:
    case Nil{}:
      previous
    case item <> tail:
      +url = Json.text(Json.field(item, "url"))
      artwork(tail, approved_artwork(artwork_url(url), url, previous))

def browse_endpoint(item: Json.Value) -> Json.Value:
  Json.path(["navigationEndpoint", "browseEndpoint"], item)

def browse_id(endpoint: Json.Value) -> String:
  Json.text(Json.field(endpoint, "browseId"))

def page_type(endpoint: Json.Value) -> String:
  Json.text(Json.path(["browseEndpointContextSupportedConfigs", "browseEndpointContextMusicConfig", "pageType"], endpoint))

def album_run(+run: Json.Value) -> Maybe<&2, String>:
  +title = run_text(run)
  Bool.pick(Maybe<&2, String>, String.starts_with(browse_id(browse_endpoint(run)), "MPREb_") && Bool.not(String.is_empty(title)), Some{title}, None{})

def album_runs(runs: List<&2, Json.Value>) -> Maybe<&2, String>:
  match runs:
    case Nil{}:
      None{}
    case head <> rest:
      Maybe.or(&2, String, album_run(head), album_runs(rest))

def album_columns(columns: List<&2, Json.Value>) -> Maybe<&2, String>:
  match columns:
    case Nil{}:
      None{}
    case head <> rest:
      Maybe.or(&2, String, album_runs(column(head)), album_columns(rest))

def fixed_duration(columns: List<&2, Json.Value>) -> Maybe<&2, U32>:
  match columns:
    case Nil{}:
      None{}
    case head <> rest:
      duration = Duration.parse(title_runs(Json.items(Json.path(["musicResponsiveListItemFixedColumnRenderer", "text", "runs"], head))))
      Maybe.or(&2, U32, duration, fixed_duration(rest))

def tail_duration(runs: List<&2, Json.Value>, separated: Bool) -> Maybe<&2, U32>:
  match runs separated:
    case last <> Nil{} True{}:
      Duration.parse(run_text(last))
    case head <> rest _:
      tail_duration(rest, separator(run_text(head)))
    case _ _:
      None{}

def identified(id: Maybe<&2, Music.TrackId>, empty_title: Bool, title: String, artist: String, cover: Maybe<&2, String>, album: Maybe<&2, String>, duration: Maybe<&2, U32>) -> Maybe<&2, Entry>:
  match id empty_title:
    case Some{value} False{}:
      Some{Song{Music.Track{value, title, artist, cover, album, duration}}}
    case _ _:
      None{}

def track_columns(list: List<&2, Json.Value>, id: Maybe<&2, Music.TrackId>, cover: Maybe<&2, String>, duration: Maybe<&2, U32>) -> Maybe<&2, Entry>:
  match list:
    case first <> +second <> rest:
      +title = String.trim(title_runs(column(first)))
      +subtitle = column(second)
      identified(id, String.is_empty(title), title, credit_runs(subtitle, "", True{}), cover, album_columns(second <> rest), Maybe.or(&2, U32, duration, tail_duration(subtitle, False{})))
    case _:
      None{}

def track(+item: Json.Value) -> Maybe<&2, Entry>:
  track_columns(Json.items(Json.field(item, "flexColumns")), Music.track_id(Json.text(Json.path(["playlistItemData", "videoId"], item))), artwork(Json.items(Json.path(["thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"], item)), None{}), fixed_duration(Json.items(Json.field(item, "fixedColumns"))))

def entity_entry(request: Request, kind: String, empty: Bool, id: String, title: String, description: String) -> Maybe<&2, Entry>:
  match request kind empty:
    case SearchArtists{_} "MUSIC_PAGE_TYPE_ARTIST" False{}:
      do Maybe<&2, Entry>:
        key : ArtistId <- artist_id(id)
        return Artist{key, title, description}
    case SearchPlaylists{_} "MUSIC_PAGE_TYPE_PLAYLIST" False{}:
      do Maybe<&2, Entry>:
        key : PlaylistId <- playlist_id(id)
        return Playlist{key, title, description}
    case _ _ _:
      None{}

def entity_columns(columns: List<&2, Json.Value>, request: Request, +endpoint: Json.Value) -> Maybe<&2, Entry>:
  match columns:
    case name <> subtitle <> _:
      +title = String.trim(title_runs(column(name)))
      entity_entry(request, page_type(endpoint), String.is_empty(title), browse_id(endpoint), title, title_runs(column(subtitle)))
    case _:
      None{}

def entry(request: Request, +item: Json.Value) -> Maybe<&2, Entry>:
  match request:
    case SearchSongs{_}:
      track(item)
    case BrowseArtist{_}:
      track(item)
    case BrowsePlaylist{_}:
      track(item)
    case ContinuePlaylist{_}:
      track(item)
    case +other:
      entity_columns(Json.items(Json.field(item, "flexColumns")), other, browse_endpoint(item))

def prepend(row: Maybe<&2, Entry>, tail: List<&2, Entry>) -> List<&2, Entry>:
  match row:
    case Some{item}:
      item <> tail
    case None{}:
      tail

def from_shelf(items: List<&2, Json.Value>, +request: Request) -> List<&2, Entry>:
  match items:
    case Nil{}:
      []
    case item <> tail:
      prepend(entry(request, renderer(item)), from_shelf(tail, request))

def from_sections(items: List<&2, Json.Value>, +request: Request) -> List<&2, Entry>:
  match items:
    case Nil{}:
      []
    case section <> tail:
      List.append(&2, Entry, from_shelf(shelf(section), request), from_sections(tail, request))

def from_tabs(tabs: List<&2, Json.Value>, +request: Request) -> List<&2, Entry>:
  match tabs:
    case Nil{}:
      []
    case tab <> tail:
      List.append(&2, Entry, from_sections(sections(tab), request), from_tabs(tail, request))

def cap(request: Request) -> Nat:
  match request:
    case SearchArtists{_}:
      3n
    case SearchPlaylists{_}:
      5n
    case _:
      20n

def catalog(tabs: Json.Value, +request: Request) -> Search:
  match tabs:
    case Json.Array{items}:
      Rows{List.take(&2, Entry, from_tabs(items, request), cap(request))}
    case _:
      SearchFailed{"YouTube Music response did not contain a supported catalog page."}

def playlist_shelf(data: Json.Value) -> Maybe<&2, List<&2, Json.Value>>:
  match data:
    case Json.Array{items}:
      Some{items}
    case _:
      None{}

def playlist_sections(items: List<&2, Json.Value>, +path: List<&2, String>) -> Maybe<&2, List<&2, Json.Value>>:
  match items:
    case Nil{}:
      None{}
    case section <> rest:
      Maybe.or(&2, List<&2, Json.Value>, playlist_shelf(Json.path(path, section)), playlist_sections(rest, path))

def valid_token(+token: String) -> Bool:
  Bool.not(String.is_empty(token)) && Nat.is_le(String.length(token), 4096n) && Music.visible(token, 33)

def browse_command(kind: String, command: Json.Value) -> Maybe<&2, String>:
  match kind:
    case "CONTINUATION_REQUEST_TYPE_BROWSE":
      Some{Json.text(Json.field(command, "token"))}
    case _:
      None{}

def browse_commands(commands: List<&2, Json.Value>) -> Maybe<&2, String>:
  match commands:
    case Nil{}:
      None{}
    case item <> rest:
      +command = Json.field(item, "continuationCommand")
      Maybe.or(&2, String, browse_command(Json.text(Json.field(command, "request")), command), browse_commands(rest))

def continuation_token(direct: String, endpoint: Json.Value) -> String:
  match direct:
    case "":
      Maybe.default(&2, String, browse_commands(Json.items(Json.path(["commandExecutorCommand", "commands"], endpoint))), "")
    case token:
      token

def make_playlist(valid: Bool, items: List<&2, Entry>, token: String) -> Search:
  match valid:
    case True{}:
      PlaylistRows{items, Some{Continuation{token}}, ""}
    case False{}:
      SearchFailed{"YouTube Music returned an invalid playlist continuation."}

def playlist_marker(marker: Json.Value, items: List<&2, Entry>) -> Search:
  match marker:
    case Json.Object{fields}:
      +endpoint = Json.field(Json.Object{fields}, "continuationEndpoint")
      +token = continuation_token(Json.text(Json.path(["continuationCommand", "token"], endpoint)), endpoint)
      make_playlist(valid_token(token), items, token)
    case _:
      PlaylistRows{items, None{}, ""}

def playlist_page(last: Maybe<&2, Json.Value>, items: List<&2, Entry>) -> Search:
  match last:
    case Some{row}:
      playlist_marker(Json.field(row, "continuationItemRenderer"), items)
    case None{}:
      PlaylistRows{items, None{}, ""}

def playlist_catalog(rows: Maybe<&2, List<&2, Json.Value>>, request: Request) -> Search:
  match rows:
    case Some{+items}:
      playlist_page(List.last(&2, Json.Value, items), from_shelf(items, request))
    case None{}:
      SearchFailed{"YouTube Music response did not contain a supported playlist page."}

def parsed(+request: Request, body: Json.Value) -> Search:
  match request:
    case BrowseArtist{_}:
      catalog(Json.path(["contents", "singleColumnBrowseResultsRenderer", "tabs"], body), request)
    case BrowsePlaylist{_}:
      playlist_catalog(playlist_sections(Json.items(Json.path(["contents", "twoColumnBrowseResultsRenderer", "secondaryContents", "sectionListRenderer", "contents"], body)), ["musicPlaylistShelfRenderer", "contents"]), request)
    case ContinuePlaylist{_}:
      playlist_catalog(playlist_sections(Json.items(Json.field(body, "onResponseReceivedActions")), ["appendContinuationItemsAction", "continuationItems"]), request)
    case _:
      catalog(Json.path(["contents", "tabbedSearchResultsRenderer", "tabs"], body), request)

def parse_search(decoded: Maybe<&2, Json.Value>, request: Request) -> Search:
  match decoded:
    case Some{body}:
      parsed(request, body)
    case None{}:
      SearchFailed{"YouTube Music returned invalid JSON."}

def parse(request: Request, body: String) -> Search:
  parse_search(Json.parse(body), request)

def origin() -> String:
  "https://music.youtube.com"

def probe_family(result: Result<&1, &1, U32 & String, U32 & (String & String)>) -> AddressFamily:
  match result:
    case Done{(0, (_, _))}:
      Ipv6{}
    case _:
      Ipv4{}

def probe_ipv6() -> IO(AddressFamily):
  do IO<AddressFamily>:
    result : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("curl", ["--disable", "--ipv6", "--silent", "--show-error", "--head", "--max-time", "2", "--output", "/dev/null", origin() ++ "/"], "", 4096, 2500)
    return probe_family(result)

def endpoint(request: Request) -> String:
  match request:
    case BrowseArtist{_}:
      "browse"
    case BrowsePlaylist{_}:
      "browse"
    case ContinuePlaylist{_}:
      "browse"
    case _:
      "search"

def request_args(request: Request) -> List<String>:
  ["--silent", "--show-error", "--fail", "--write-out", "%{stderr}playtone-http:%{http_code}", "--max-time", "10", "--header", "Content-Type: application/json", "--header", "Origin: " ++ origin(), "--header", "Referer: " ++ origin() ++ "/", "--header", "Cookie: SOCS=CAI", "--data-binary", "@-", origin() ++ "/youtubei/v1/" ++ endpoint(request) ++ "?prettyPrint=false"]

def search_args(family: AddressFamily, request: Request) -> List<String>:
  match family:
    case Ipv6{}:
      "--disable" <> "--ipv6" <> request_args(request)
    case Ipv4{}:
      "--disable" <> "--ipv4" <> request_args(request)

def filtered(query: String, filter: String) -> String:
  ",\"query\":" ++ Json.quote(query) ++ ",\"params\":\"EgWKAQ" ++ filter ++ "AWoMEA4QChADEAQQCRAF\""

def request_field(request: Request) -> String:
  match request:
    case SearchSongs{query}:
      filtered(query, "II")
    case SearchArtists{query}:
      filtered(query, "Ig")
    case SearchPlaylists{query}:
      filtered(query, "Io")
    case BrowseArtist{ArtistId{id}}:
      ",\"browseId\":" ++ Json.quote(id)
    case BrowsePlaylist{PlaylistId{id}}:
      ",\"browseId\":" ++ Json.quote(id)
    case ContinuePlaylist{Continuation{token}}:
      ",\"continuation\":" ++ Json.quote(token)

def request_body(request: Request, version: String) -> String:
  "{\"context\":{\"client\":{\"clientName\":\"WEB_REMIX\",\"clientVersion\":" ++ Json.quote(version) ++ ",\"hl\":\"en\",\"gl\":\"US\"}}" ++ request_field(request) ++ "}"

def capture_limit(request: Request) -> U32:
  match request:
    case BrowsePlaylist{_}:
      8388608
    case ContinuePlaylist{_}:
      8388608
    case _:
      1000000

type CurlReply is Data:
  Received{status: U32, body: String, error: String}
  RunFailed{code: U32, cause: String}

def curl_reply(result: Result<&1, &1, U32 & String, U32 & (String & String)>) -> CurlReply:
  match result:
    case Done{(status, (body, error))}:
      Received{status, body, error}
    case Fail{(code, cause)}:
      RunFailed{code, cause}

def curl(family: AddressFamily, +request: Request, version: String) -> IO(CurlReply):
  do IO<CurlReply>:
    result : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("curl", search_args(family, request), request_body(request, version), capture_limit(request), 11000)
    return curl_reply(result)

def transport_retry(status: U32, +error: String) -> Bool:
  match status:
    case 5:
      True{}
    case 6:
      True{}
    case 7:
      True{}
    case 18:
      True{}
    case 28:
      True{}
    case 35:
      String.contains(error, "unexpected eof while reading") || String.contains(error, "Connection reset")
    case 52:
      True{}
    case 55:
      True{}
    case 56:
      True{}
    case 92:
      True{}
    case _:
      False{}

def retry_ipv4(family: AddressFamily, status: U32, error: String) -> Bool:
  match family:
    case Ipv6{}:
      transport_retry(status, error)
    case Ipv4{}:
      False{}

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
      transport_retry(status, error)
    case RunFailed{110, _}:
      True{}
    case _:
      False{}

def curl_error(request: Request, status: U32, err: String) -> String:
  "YouTube Music " ++ endpoint(request) ++ " failed (curl exit " ++ U32.show(status) ++ "): " ++ Music.first_line(String.lines(String.trim(err)))

def capture_failure(code: U32, cause: String, +request: Request) -> Search:
  match code:
    case 27:
      # On Linux, Process.run returns EFBIG when combined output exceeds its limit.
      SearchFailed{"YouTube Music " ++ endpoint(request) ++ " response exceeded the " ++ U32.show(capture_limit(request)) ++ "-byte limit."}
    case _:
      SearchFailed{"Could not run curl: " ++ cause}

def reply(result: CurlReply, +request: Request) -> Search:
  match result:
    case Received{0, out, _}:
      parse(request, out)
    case Received{status, _, err}:
      SearchFailed{curl_error(request, status, err)}
    case RunFailed{code, cause}:
      capture_failure(code, cause, request)

def retried(result: Search, primary: String) -> Search:
  match result:
    case Rows{items}:
      RowsOverIpv4{items}
    case PlaylistRows{items, next, _}:
      PlaylistRows{items, next, "Retried over IPv4."}
    case SearchFailed{secondary}:
      SearchFailed{primary ++ "; IPv4 retry failed: " ++ secondary}
    case already_noted:
      already_noted

def switched(result: CurlReply, family: AddressFamily) -> Bool:
  match result family:
    case Received{status, _, error} _:
      retry_ipv4(family, status, error)
    case RunFailed{110, _} Ipv6{}:
      True{}
    case _ _:
      False{}

def primary_error(result: Search, fallback: Bool, previous: Maybe<&2, String>) -> Maybe<&2, String>:
  match result fallback:
    case SearchFailed{cause} True{}:
      Some{cause}
    case _ _:
      previous

def report_attempt(primary: Maybe<&2, String>, result: Search) -> Search:
  match primary:
    case Some{cause}:
      retried(result, cause)
    case None{}:
      result

def attempts(remaining: Nat, retry: Bool, +result: CurlReply, +pause: U32, +request: Request, +family: AddressFamily, +version: String, +primary: Maybe<&2, String>) -> IO(Search):
  match remaining retry:
    case 1n+left True{}:
      do IO<Search>:
        +fallback : Bool = switched(result, family)
        +address : AddressFamily = Bool.pick(AddressFamily, fallback, Ipv4{}, family)
        prior : Maybe<&2, String> = primary_error(reply(result, request), fallback, primary)
        IO.sleep(pause)
        +next : CurlReply <- curl(address, request, version)
        attempts(left, request_retry(next), next, (pause + Retry.delay_step() : U32), request, address, version, prior)
    case _ _:
      IO.pure(Search, report_attempt(primary, reply(result, request)))

def fetch(+request: Request, +family: AddressFamily, +version: String) -> IO(Search):
  do IO<Search>:
    +result : CurlReply <- curl(family, request, version)
    attempts(Retry.count(), request_retry(result), result, Retry.delay_step(), request, family, version, None{})

def query_limit() -> Nat:
  200n

def valid_query(+query: String) -> Bool:
  Bool.not(String.is_empty(query)) && Nat.is_le(String.length(query), query_limit()) && Text.has_no_controls(query)

def invalid_query() -> Search:
  SearchFailed{"Search query must contain 1 to 200 characters and no control characters."}

def valid_request(request: Request) -> Bool:
  match request:
    case SearchSongs{query}:
      valid_query(query)
    case SearchArtists{query}:
      valid_query(query)
    case SearchPlaylists{query}:
      valid_query(query)
    case _:
      True{}

def client_version() -> IO(Result<&1, &1, U32 & String, U32 & (String & String)>):
  Process.run("date", ["-u", "+1.%Y%m%d.01.00"], "", 512, 500)

def bad_version() -> Search:
  SearchFailed{"Could not read the date for the YouTube Music client version."}

def with_version(clock: Result<&1, &1, U32 & String, U32 & (String & String)>, request: Request, family: AddressFamily) -> IO(Search):
  match clock:
    case Done{(0, (version, _))}:
      fetch(request, family, String.trim(version))
    case _:
      IO.pure(Search, bad_version())

def load_if(valid: Bool, request: Request, family: AddressFamily) -> IO(Search):
  match valid:
    case True{}:
      do IO<Search>:
        clock : Result<&1, &1, U32 & String, U32 & (String & String)> <- client_version()
        with_version(clock, request, family)
    case False{}:
      IO.pure(Search, invalid_query())

def album_cover_url(+url: String) -> Bool:
  artwork_url(url) && Bool.not(String.starts_with(url, "https://i.ytimg.com/"))

def track_cover(rows: List<&2, Entry>, +id: String) -> String:
  match rows:
    case Song{Music.Track{Music.TrackId{candidate}, _, _, Some{+url}, _, _}} <> rest:
      Bool.pick(String, String.eq(id, candidate) && album_cover_url(url), url, track_cover(rest, id))
    case _ <> rest:
      track_cover(rest, id)
    case Nil{}:
      ""

def cover_result(result: Search, id: String) -> String:
  match result:
    case Rows{items}:
      track_cover(items, id)
    case RowsOverIpv4{items}:
      track_cover(items, id)
    case _:
      ""

def category(result: Search, label: String) -> Search:
  match result:
    case SearchFailed{cause}:
      SearchFailed{label ++ ": " ++ cause}
    case ready:
      ready

def combine(first: Search, second: Search) -> Search:
  match first second:
    case SearchFailed{a} SearchFailed{b}:
      SearchFailed{a ++ "; " ++ b}
    case SearchFailed{a} _:
      SearchFailed{a}
    case _ SearchFailed{b}:
      SearchFailed{b}
    case Rows{a} Rows{b}:
      Rows{List.append(&2, Entry, a, b)}
    case RowsOverIpv4{a} Rows{b}:
      RowsOverIpv4{List.append(&2, Entry, a, b)}
    case Rows{a} RowsOverIpv4{b}:
      RowsOverIpv4{List.append(&2, Entry, a, b)}
    case RowsOverIpv4{a} RowsOverIpv4{b}:
      RowsOverIpv4{List.append(&2, Entry, a, b)}
    case _ _:
      SearchFailed{"Unexpected playlist response to search."}

def parallel_search(+query: String, +family: AddressFamily, +version: String) -> IO(Search):
  do IO<Search>:
    artist_job : Chan(Search) <- IO.fork(Search, fetch(SearchArtists{query}, family, version))
    playlist_job : Chan(Search) <- IO.fork(Search, fetch(SearchPlaylists{query}, family, version))
    songs : Search <- fetch(SearchSongs{query}, family, version)
    artists : Search <- IO.join(Search, artist_job)
    playlists : Search <- IO.join(Search, playlist_job)
    return combine(category(artists, "Artists"), combine(category(songs, "Songs"), category(playlists, "Playlists")))

def full_with_version(clock: Result<&1, &1, U32 & String, U32 & (String & String)>, query: String, family: AddressFamily) -> IO(Search):
  match clock:
    case Done{(0, (version, _))}:
      parallel_search(query, family, String.trim(version))
    case _:
      IO.pure(Search, bad_version())

def full_if(valid: Bool, query: String, family: AddressFamily) -> IO(Search):
  match valid:
    case True{}:
      do IO<Search>:
        clock : Result<&1, &1, U32 & String, U32 & (String & String)> <- client_version()
        full_with_version(clock, query, family)
    case False{}:
      IO.pure(Search, invalid_query())
