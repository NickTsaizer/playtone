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
  Artist{id: ArtistId, title: String, description: String, cover: Maybe<&2, String>}
  Playlist{id: PlaylistId, title: String, description: String, cover: Maybe<&2, String>}

def songs(items: List<&2, Entry>) -> List<&2, Music.Track>:
  match items:
    case Nil{}:
      []
    case Song{track} <> rest:
      track <> songs(rest)
    case _ <> rest:
      songs(rest)

def songs_before(index: Nat, items: List<&2, Entry>) -> Nat:
  match index items:
    case 1n+left Song{_} <> rest:
      1n+songs_before(left, rest)
    case 1n+left _ <> rest:
      songs_before(left, rest)
    case _ _:
      0n

def prepend_song(track: Music.Track, tail: List<&2, Music.Track> & Nat) -> List<&2, Music.Track> & Nat:
  match tail:
    case (tracks, index):
      (track <> tracks, index)

def songs_and_index.remaining(remaining: Nat, +selected: Nat, items: List<&2, Entry>) -> List<&2, Music.Track> & Nat:
  match remaining items:
    case 0n Nil{}:
      ([], selected)
    case 0n Song{track} <> +rest:
      prepend_song(track, songs_and_index.remaining(0n, selected, rest))
    case 0n _ <> +rest:
      songs_and_index.remaining(0n, selected, rest)
    case 1n+left Nil{}:
      ([], selected)
    case 1n+left Song{track} <> +rest:
      prepend_song(track, songs_and_index.remaining(left, 1n+selected, rest))
    case 1n+left _ <> +rest:
      songs_and_index.remaining(left, selected, rest)

def songs_and_index(index: Nat, items: List<&2, Entry>) -> List<&2, Music.Track> & Nat:
  songs_and_index.remaining(index, 0n, items)

type Continuation is Data:
  Continuation{token: String}

type RadioSource is Data:
  RadioSource{seed: Music.TrackId, next: Maybe<&2, Continuation>, seen: List<&2, String>}

type Request is Data:
  SearchSongs{query: String}
  SearchArtists{query: String}
  SearchPlaylists{query: String}
  BrowseArtist{id: ArtistId}
  BrowsePlaylist{id: PlaylistId, params: String}
  ContinuePlaylist{next: Continuation}
  StartRadio{seed: Music.TrackId}
  ContinueRadio{seed: Music.TrackId, next: Continuation}

type Action is Data:
  NoAction{}
  PlaySong{track: Music.Track}
  OpenPage{title: String, request: Request}

type Search is Data:
  Rows{items: List<&2, Entry>}
  RowsOverIpv4{items: List<&2, Entry>}
  PlaylistRows{items: List<&2, Entry>, next: Maybe<&2, Continuation>, notice: String, sources: List<&2, RadioSource>, blocked: List<&2, Music.TrackId>}
  SearchFailed{message: String}

type AddressFamily is Data:
  Ipv6{}
  Ipv4{}

type Lookup is Data:
  IdleSearch{generation: Nat}
  PendingSearch{generation: Nat}

def activate_playlist(+id: String, +params: String, +title: String) -> Action:
  Bool.pick(Action, String.starts_with(id, "H:"), NoAction{},
    Bool.pick(Action, String.starts_with(id, "P:"),
      OpenPage{title, BrowsePlaylist{PlaylistId{String.drop(id, 2n)}, params}},
      Bool.pick(Action, String.starts_with(id, "A:") || String.starts_with(id, "B:"),
        OpenPage{title, BrowsePlaylist{PlaylistId{String.drop(id, 2n)}, params}},
        OpenPage{title, BrowsePlaylist{PlaylistId{id}, ""}})))

def activate(entry: Maybe<&2, Entry>) -> Action:
  match entry:
    case None{}:
      NoAction{}
    case Some{Song{track}}:
      PlaySong{track}
    case Some{Artist{id, title, description, _}}:
      Bool.pick(Action, String.starts_with(description, "@profile@\n"), NoAction{}, OpenPage{"", BrowseArtist{id}})
    case Some{Playlist{PlaylistId{id}, title, description, _}}:
      activate_playlist(id, description, title)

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
  Music.visible(url, 33) && (String.starts_with(url, "https://yt3.googleusercontent.com/") || String.starts_with(url, "https://yt3.ggpht.com/") || String.starts_with(url, "https://lh3.googleusercontent.com/") || String.starts_with(url, "https://i.ytimg.com/"))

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
      Some{higher_resolution(String.starts_with(url, "https://yt3.googleusercontent.com/") || String.starts_with(url, "https://yt3.ggpht.com/"), url)}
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

def radio_track(+item: Json.Value) -> Maybe<&2, Entry>:
  +renderer = Json.field(item, "playlistPanelVideoRenderer")
  +title = String.trim(title_runs(Json.items(Json.path(["title", "runs"], renderer))))
  +artist = credit_runs(Json.items(Json.path(["longBylineText", "runs"], renderer)), "", True{})
  +cover = artwork(Json.items(Json.path(["thumbnail", "thumbnails"], renderer)), None{})
  +duration = Duration.parse(title_runs(Json.items(Json.path(["lengthText", "runs"], renderer))))
  identified(Music.track_id(Json.text(Json.field(renderer, "videoId"))), String.is_empty(title), title, artist, cover, None{}, duration)

def entity_entry(request: Request, kind: String, empty: Bool, id: String, title: String, description: String, cover: Maybe<&2, String>) -> Maybe<&2, Entry>:
  match request kind empty:
    case SearchArtists{_} "MUSIC_PAGE_TYPE_ARTIST" False{}:
      do Maybe<&2, Entry>:
        key : ArtistId <- artist_id(id)
        return Artist{key, title, description, cover}
    case SearchPlaylists{_} "MUSIC_PAGE_TYPE_PLAYLIST" False{}:
      do Maybe<&2, Entry>:
        key : PlaylistId <- playlist_id(id)
        return Playlist{key, title, description, cover}
    case _ _ _:
      None{}

def entity_columns(columns: List<&2, Json.Value>, request: Request, +endpoint: Json.Value, cover: Maybe<&2, String>) -> Maybe<&2, Entry>:
  match columns:
    case name <> subtitle <> _:
      +title = String.trim(title_runs(column(name)))
      entity_entry(request, page_type(endpoint), String.is_empty(title), browse_id(endpoint), title, title_runs(column(subtitle)), cover)
    case _:
      None{}

def entry(request: Request, +item: Json.Value) -> Maybe<&2, Entry>:
  match request:
    case SearchSongs{_}:
      track(item)
    case BrowseArtist{_}:
      track(item)
    case BrowsePlaylist{_, _}:
      track(item)
    case ContinuePlaylist{_}:
      track(item)
    case StartRadio{_}:
      radio_track(item)
    case ContinueRadio{_, _}:
      radio_track(item)
    case +other:
      entity_columns(Json.items(Json.field(item, "flexColumns")), other, browse_endpoint(item), artwork(Json.items(Json.path(["thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"], item)), None{}))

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

def from_radio(items: List<&2, Json.Value>, +request: Request) -> List<&2, Entry>:
  match items:
    case Nil{}:
      []
    case item <> tail:
      prepend(entry(request, item), from_radio(tail, request))

def radio_token_rows(rows: List<&2, Json.Value>) -> String:
  match rows:
    case Nil{}:
      ""
    case +first <> _:
      +radio = Json.text(Json.path(["nextRadioContinuationData", "continuation"], first))
      +fallback = Json.text(Json.path(["nextContinuationData", "continuation"], first))
      Bool.pick(String, String.is_empty(radio), fallback, radio)

def radio_token_from(data: Json.Value) -> String:
  radio_token_rows(Json.items(Json.field(data, "continuations")))

def valid_radio_token(+token: String) -> Bool:
  Bool.not(String.is_empty(token)) && Nat.is_le(String.length(token), 4096n) && Music.visible(token, 33)

def radio_continuation(data: Json.Value) -> Maybe<&2, Continuation>:
  +token = radio_token_from(data)
  Bool.pick(Maybe<&2, Continuation>, valid_radio_token(token), Some{Continuation{token}}, None{})

def radio_rows(items: List<&2, Entry>, data: Json.Value) -> Search:
  PlaylistRows{items, radio_continuation(data), "", [], []}

def radio_start_tabs(tabs: List<&2, Json.Value>, body: Json.Value, request: Request) -> Search:
  match tabs:
    case first <> _:
      +items = Json.items(Json.path(["tabRenderer", "content", "musicQueueRenderer", "content", "playlistPanelRenderer", "contents"], first))
      radio_rows(from_radio(items, request), body)
    case Nil{}:
      SearchFailed{"YouTube Music radio response did not contain a playlist panel."}

def radio_start(+body: Json.Value, request: Request) -> Search:
  radio_start_tabs(Json.items(Json.path(["contents", "singleColumnMusicWatchNextResultsRenderer", "tabbedRenderer", "watchNextTabbedResultsRenderer", "tabs"], body)), body, request)

def radio_continue(body: Json.Value, request: Request) -> Search:
  +panel = Json.path(["continuationContents", "playlistPanelContinuation"], body)
  +items = Json.items(Json.field(panel, "contents"))
  radio_rows(from_radio(items, request), panel)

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

def two_row(item: Json.Value) -> Json.Value:
  Json.field(item, "musicTwoRowItemRenderer")

def card_title(item: Json.Value) -> String:
  title_runs(Json.items(Json.path(["title", "runs"], two_row(item))))

def card_subtitle(item: Json.Value) -> String:
  title_runs(Json.items(Json.path(["subtitle", "runs"], two_row(item))))

def card_cover(item: Json.Value) -> Maybe<&2, String>:
  artwork(Json.items(Json.path(["thumbnailRenderer", "musicThumbnailRenderer", "thumbnail", "thumbnails"], two_row(item))), None{})

def card_endpoint(item: Json.Value) -> Json.Value:
  Json.path(["navigationEndpoint", "browseEndpoint"], two_row(item))

def card_watch_id(item: Json.Value) -> String:
  Json.text(Json.path(["navigationEndpoint", "watchEndpoint", "videoId"], two_row(item)))

def card_album_with_prefix(+prefix: String, +item: Json.Value) -> Maybe<&2, Entry>:
  +endpoint = card_endpoint(item)
  +id = browse_id(endpoint)
  +title = card_title(item)
  Bool.pick(Maybe<&2, Entry>, String.starts_with(id, "MPREb_") && Bool.not(String.is_empty(title)),
    Some{Playlist{PlaylistId{prefix ++ id}, title ++ " • " ++ card_subtitle(item), Json.text(Json.field(endpoint, "params")), card_cover(item)}}, None{})

def card_album(+item: Json.Value) -> Maybe<&2, Entry>:
  card_album_with_prefix("A:", item)

def card_single(+item: Json.Value) -> Maybe<&2, Entry>:
  card_album_with_prefix("S:", item)

def card_video(+item: Json.Value) -> Maybe<&2, Entry>:
  do Maybe<&2, Entry>:
    id : Music.TrackId <- Music.track_id(card_watch_id(item))
    title : String = card_title(item)
    track : Music.Track = Music.Track{id, title, card_subtitle(item), card_cover(item), None{}, None{}}
    return Song{track}

def card_artist(+item: Json.Value) -> Maybe<&2, Entry>:
  do Maybe<&2, Entry>:
    endpoint : Json.Value = card_endpoint(item)
    id : ArtistId <- artist_id(browse_id(endpoint))
    title : String = card_title(item)
    return Artist{id, title, card_subtitle(item), card_cover(item)}

def card_playlist(+item: Json.Value) -> Maybe<&2, Entry>:
  do Maybe<&2, Entry>:
    endpoint : Json.Value = card_endpoint(item)
    id : PlaylistId <- playlist_id(browse_id(endpoint))
    title : String = card_title(item)
    return Playlist{id, title, card_subtitle(item), card_cover(item)}

def card_entry(section: String, item: Json.Value) -> Maybe<&2, Entry>:
  match section:
    case "Albums":
      card_album(item)
    case "Singles & EPs":
      card_album(item)
    case "Videos":
      card_video(item)
    case "Live performances":
      card_video(item)
    case "Fans might also like":
      card_artist(item)
    case "Featured on":
      card_playlist(item)
    case value:
      Bool.pick(Maybe<&2, Entry>, String.starts_with(value, "Playlists by "), card_playlist(item), None{})

def card_rows(entry: Maybe<&2, Entry>) -> List<&2, Entry>:
  prepend(entry, [])

def card_at_value(section: String, found: Maybe<&2, Json.Value>) -> List<&2, Entry>:
  match found:
    case Some{item}:
      card_rows(card_entry(section, item))
    case None{}:
      []

def card_at(section: String, +items: List<&2, Json.Value>, index: Nat) -> List<&2, Entry>:
  card_at_value(section, List.get(&2, Json.Value, items, index))

def album_card_value(found: Maybe<&2, Json.Value>) -> List<&2, Entry>:
  match found:
    case Some{item}:
      card_rows(card_album(item))
    case None{}:
      []

def album_card_at(+items: List<&2, Json.Value>, index: Nat) -> List<&2, Entry>:
  album_card_value(List.get(&2, Json.Value, items, index))

def album_card_entries(+items: List<&2, Json.Value>) -> List<&2, Entry>:
  List.concat(&2, Entry, [
    album_card_at(items, 0n), album_card_at(items, 1n),
    album_card_at(items, 2n), album_card_at(items, 3n),
    album_card_at(items, 4n), album_card_at(items, 5n),
    album_card_at(items, 6n), album_card_at(items, 7n),
    album_card_at(items, 8n), album_card_at(items, 9n)
  ])

def single_card_value(found: Maybe<&2, Json.Value>) -> List<&2, Entry>:
  match found:
    case Some{item}:
      card_rows(card_single(item))
    case None{}:
      []

def single_card_at(+items: List<&2, Json.Value>, index: Nat) -> List<&2, Entry>:
  single_card_value(List.get(&2, Json.Value, items, index))

def single_card_entries(+items: List<&2, Json.Value>) -> List<&2, Entry>:
  List.concat(&2, Entry, [
    single_card_at(items, 0n), single_card_at(items, 1n),
    single_card_at(items, 2n), single_card_at(items, 3n),
    single_card_at(items, 4n), single_card_at(items, 5n),
    single_card_at(items, 6n), single_card_at(items, 7n),
    single_card_at(items, 8n), single_card_at(items, 9n)
  ])

def card_entries(+section: String, +items: List<&2, Json.Value>) -> List<&2, Entry>:
  List.concat(&2, Entry, [
    card_at(section, items, 0n), card_at(section, items, 1n),
    card_at(section, items, 2n), card_at(section, items, 3n),
    card_at(section, items, 4n), card_at(section, items, 5n),
    card_at(section, items, 6n), card_at(section, items, 7n),
    card_at(section, items, 8n), card_at(section, items, 9n)
  ])

def video_card_value(found: Maybe<&2, Json.Value>) -> List<&2, Entry>:
  match found:
    case Some{item}:
      card_rows(card_video(item))
    case None{}:
      []

def video_card_at(+items: List<&2, Json.Value>, index: Nat) -> List<&2, Entry>:
  video_card_value(List.get(&2, Json.Value, items, index))

def video_card_entries(+items: List<&2, Json.Value>) -> List<&2, Entry>:
  List.concat(&2, Entry, [
    video_card_at(items, 0n), video_card_at(items, 1n),
    video_card_at(items, 2n), video_card_at(items, 3n),
    video_card_at(items, 4n)
  ])

def artist_card_value(found: Maybe<&2, Json.Value>) -> List<&2, Entry>:
  match found:
    case Some{item}:
      card_rows(card_artist(item))
    case None{}:
      []

def artist_card_at(+items: List<&2, Json.Value>, index: Nat) -> List<&2, Entry>:
  artist_card_value(List.get(&2, Json.Value, items, index))

def artist_card_entries(+items: List<&2, Json.Value>) -> List<&2, Entry>:
  List.concat(&2, Entry, [
    artist_card_at(items, 0n), artist_card_at(items, 1n),
    artist_card_at(items, 2n), artist_card_at(items, 3n),
    artist_card_at(items, 4n)
  ])

def playlist_card_value(found: Maybe<&2, Json.Value>) -> List<&2, Entry>:
  match found:
    case Some{item}:
      card_rows(card_playlist(item))
    case None{}:
      []

def playlist_card_at(+items: List<&2, Json.Value>, index: Nat) -> List<&2, Entry>:
  playlist_card_value(List.get(&2, Json.Value, items, index))

def playlist_card_entries(+items: List<&2, Json.Value>) -> List<&2, Entry>:
  List.concat(&2, Entry, [
    playlist_card_at(items, 0n), playlist_card_at(items, 1n),
    playlist_card_at(items, 2n), playlist_card_at(items, 3n),
    playlist_card_at(items, 4n)
  ])

def artist_section_cards(title: String, +items: List<&2, Json.Value>) -> List<&2, Entry>:
  match title:
    case "Albums":
      album_card_entries(items)
    case "Singles & EPs":
      single_card_entries(items)
    case "Videos":
      video_card_entries(items)
    case "Live performances":
      video_card_entries(items)
    case "Fans might also like":
      artist_card_entries(items)
    case "Featured on":
      playlist_card_entries(items)
    case _:
      playlist_card_entries(items)

def valid_catalog_id(+id: String) -> Bool:
  (String.starts_with(id, "MPREb_") || String.starts_with(id, "MPAD")) &&
    Nat.is_le(4n, String.length(id)) && Nat.is_le(String.length(id), 120n) && Music.valid_chars(id)

def valid_catalog_params(+params: String) -> Bool:
  String.is_empty(params) || (Nat.is_le(String.length(params), 2048n) && Music.visible(params, 33))

def browse_more_id(playlist: Maybe<&2, PlaylistId>, +id: String, +params: String, +title: String) -> Maybe<&2, Entry>:
  match playlist:
    case Some{PlaylistId{value}}:
      Some{Playlist{PlaylistId{"P:" ++ value}, title, params, None{}}}
    case None{}:
      Bool.pick(Maybe<&2, Entry>, valid_catalog_id(id) && valid_catalog_params(params),
        Some{Playlist{PlaylistId{"B:" ++ id}, title, params, None{}}}, None{})

def browse_more(+endpoint: Json.Value, title: String) -> Maybe<&2, Entry>:
  +id = browse_id(endpoint)
  +params = Json.text(Json.field(endpoint, "params"))
  browse_more_id(playlist_id(id), id, params, title)

def top_songs_more(+section: Json.Value, +artist: String) -> Maybe<&2, Entry>:
  +endpoint = Json.path(["musicShelfRenderer", "bottomEndpoint", "browseEndpoint"], section)
  browse_more(endpoint, "Everything from " ++ artist)

def carousel_more(+carousel: Json.Value, section: String) -> Maybe<&2, Entry>:
  +endpoint = Json.path(["header", "musicCarouselShelfBasicHeaderRenderer", "moreContentButton", "buttonRenderer", "navigationEndpoint", "browseEndpoint"], carousel)
  browse_more(endpoint, "More " ++ section)

def artist_carousel(+section: Json.Value) -> List<&2, Entry>:
  +carousel = Json.field(section, "musicCarouselShelfRenderer")
  +title = title_runs(Json.items(Json.path(["header", "musicCarouselShelfBasicHeaderRenderer", "title", "runs"], carousel)))
  +cards = artist_section_cards(title, Json.items(Json.field(carousel, "contents")))
  +hidden = String.eq(title, "Videos")
  +more = Bool.pick(List<&2, Entry>, String.eq(title, "Singles & EPs"), [], prepend(carousel_more(carousel, title), []))
  Bool.pick(List<&2, Entry>, Bool.not(String.is_empty(title)) && Bool.not(hidden),
    List.append(&2, Entry, Playlist{PlaylistId{"H:"}, title, "", None{}} <> cards, more), [])

def artist_section_named(title: String, +section: Json.Value, request: Request, +artist: String) -> List<&2, Entry>:
  match title:
    case "Top songs":
      List.append(&2, Entry, Playlist{PlaylistId{"H:"}, title, "", None{}} <> from_shelf(shelf(section), request), prepend(top_songs_more(section, artist), []))
    case _:
      artist_carousel(section)

def artist_section(+section: Json.Value, +request: Request, +artist: String) -> List<&2, Entry>:
  artist_section_named(title_runs(Json.items(Json.path(["musicShelfRenderer", "title", "runs"], section))), section, request, artist)

def artist_sections(sections: List<&2, Json.Value>, +request: Request, +artist: String) -> List<&2, Entry>:
  match sections:
    case Nil{}:
      []
    case section <> rest:
      List.append(&2, Entry, artist_section(section, request, artist), artist_sections(rest, request, artist))

def artist_name(header: Json.Value) -> String:
  title_runs(Json.items(Json.path(["musicImmersiveHeaderRenderer", "title", "runs"], header)))

def artist_profile(+header: Json.Value, +request: Request) -> Maybe<&2, Entry>:
  match request:
    case BrowseArtist{ArtistId{id}}:
      +renderer = Json.field(header, "musicImmersiveHeaderRenderer")
      +title = artist_name(header)
      +audience = title_runs(Json.items(Json.path(["monthlyListenerCount", "runs"], renderer)))
      +subscribers = title_runs(Json.items(Json.path(["subscriptionButton", "subscribeButtonRenderer", "subscriberCountText", "runs"], renderer)))
      +description = title_runs(Json.items(Json.path(["description", "runs"], renderer)))
      +cover = artwork(Json.items(Json.path(["thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"], renderer)), None{})
      Bool.pick(Maybe<&2, Entry>, Bool.not(String.is_empty(title)),
        Some{Artist{ArtistId{id}, title, "@profile@\n" ++ audience ++ " • " ++ subscribers ++ "\n" ++ description, cover}}, None{})
    case _:
      None{}

def artist_catalog_tabs(tabs: List<&2, Json.Value>, +body: Json.Value, +request: Request) -> Search:
  match tabs:
    case first <> _:
      +header = Json.field(body, "header")
      +profile = artist_profile(header, request)
      +name = artist_name(header)
      +entries = artist_sections(sections(first), request, name)
      Rows{prepend(profile, entries)}
    case Nil{}:
      Rows{[]}

def artist_catalog_value(value: Json.Value, +body: Json.Value, +request: Request) -> Search:
  match value:
    case Json.Array{tabs}:
      artist_catalog_tabs(tabs, body, request)
    case _:
      SearchFailed{"YouTube Music response did not contain an artist page."}

def artist_catalog(+body: Json.Value, +request: Request) -> Search:
  artist_catalog_value(Json.path(["contents", "singleColumnBrowseResultsRenderer", "tabs"], body), body, request)

def grid_items(value: Json.Value) -> Maybe<&2, List<&2, Json.Value>>:
  match value:
    case Json.Array{items}:
      Some{items}
    case _:
      None{}

def first_grid(sections: List<&2, Json.Value>) -> Maybe<&2, List<&2, Json.Value>>:
  match sections:
    case first <> _:
      grid_items(Json.path(["gridRenderer", "items"], first))
    case Nil{}:
      None{}

def catalog_grid_tabs(tabs: List<&2, Json.Value>) -> Maybe<&2, List<&2, Json.Value>>:
  match tabs:
    case first <> _:
      first_grid(Json.items(Json.path(["tabRenderer", "content", "sectionListRenderer", "contents"], first)))
    case Nil{}:
      None{}

def catalog_grid(body: Json.Value) -> Maybe<&2, List<&2, Json.Value>>:
  catalog_grid_tabs(Json.items(Json.path(["contents", "singleColumnBrowseResultsRenderer", "tabs"], body)))


def grid_albums(items: List<&2, Json.Value>) -> List<&2, Entry>:
  match items:
    case Nil{}:
      []
    case item <> rest:
      prepend(card_album(item), grid_albums(rest))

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
      PlaylistRows{items, Some{Continuation{token}}, "", [], []}
    case False{}:
      SearchFailed{"YouTube Music returned an invalid playlist continuation."}

def playlist_marker(marker: Json.Value, items: List<&2, Entry>) -> Search:
  match marker:
    case Json.Object{fields}:
      +endpoint = Json.field(Json.Object{fields}, "continuationEndpoint")
      +token = continuation_token(Json.text(Json.path(["continuationCommand", "token"], endpoint)), endpoint)
      make_playlist(valid_token(token), items, token)
    case _:
      PlaylistRows{items, None{}, "", [], []}

def playlist_page(last: Maybe<&2, Json.Value>, items: List<&2, Entry>) -> Search:
  match last:
    case Some{row}:
      playlist_marker(Json.field(row, "continuationItemRenderer"), items)
    case None{}:
      PlaylistRows{items, None{}, "", [], []}

def playlist_catalog(rows: Maybe<&2, List<&2, Json.Value>>, request: Request) -> Search:
  match rows:
    case Some{+items}:
      playlist_page(List.last(&2, Json.Value, items), from_shelf(items, request))
    case None{}:
      SearchFailed{"YouTube Music response did not contain a supported playlist page."}

def browse_catalog_grid(grid: Maybe<&2, List<&2, Json.Value>>, +body: Json.Value, +request: Request) -> Search:
  match grid:
    case Some{items}:
      Rows{grid_albums(items)}
    case None{}:
      playlist_catalog(playlist_sections(Json.items(Json.path(["contents", "twoColumnBrowseResultsRenderer", "secondaryContents", "sectionListRenderer", "contents"], body)), ["musicShelfRenderer", "contents"]), request)

def browse_catalog(+body: Json.Value, +request: Request) -> Search:
  browse_catalog_grid(catalog_grid(body), body, request)

def playlist_page_body(+id: String, +body: Json.Value, +request: Request) -> Search:
  Bool.pick(Search, String.starts_with(id, "MPREb_") || String.starts_with(id, "MPAD"),
    browse_catalog(body, request),
    playlist_catalog(playlist_sections(Json.items(Json.path(["contents", "twoColumnBrowseResultsRenderer", "secondaryContents", "sectionListRenderer", "contents"], body)), ["musicPlaylistShelfRenderer", "contents"]), request))

def parsed(+request: Request, body: Json.Value) -> Search:
  match request:
    case BrowseArtist{_}:
      artist_catalog(body, request)
    case BrowsePlaylist{PlaylistId{id}, _}:
      playlist_page_body(id, body, request)
    case ContinuePlaylist{_}:
      playlist_catalog(playlist_sections(Json.items(Json.field(body, "onResponseReceivedActions")), ["appendContinuationItemsAction", "continuationItems"]), request)
    case StartRadio{_}:
      radio_start(body, request)
    case ContinueRadio{_, _}:
      radio_continue(body, request)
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

def probe_args() -> List<String>:
  ["--disable", "--ipv6", "--silent", "--show-error", "--fail", "--connect-timeout", "1", "--max-time", "2", "--header", "Content-Type: application/json", "--header", "Origin: " ++ origin(), "--header", "Referer: " ++ origin() ++ "/", "--header", "Cookie: SOCS=CAI", "--data-binary", "@-", origin() ++ "/youtubei/v1/search?prettyPrint=false"]

def probe_family(result: Result<&1, &1, U32 & String, U32 & (String & String)>) -> AddressFamily:
  match result:
    case Done{(0, (body, _))}:
      Bool.pick(AddressFamily, String.contains(body, "musicResponsiveListItemRenderer"), Ipv6{}, Ipv4{})
    case _:
      Ipv4{}

def endpoint(request: Request) -> String:
  match request:
    case BrowseArtist{_}:
      "browse"
    case BrowsePlaylist{_, _}:
      "browse"
    case ContinuePlaylist{_}:
      "browse"
    case StartRadio{_}:
      "next"
    case ContinueRadio{_, _}:
      "next"
    case _:
      "search"

def radio_query_args(request: Request) -> List<String>:
  match request:
    case ContinueRadio{_, Continuation{+token}}:
      ["--url-query", "ctoken=" ++ token, "--url-query", "continuation=" ++ token]
    case _:
      []

def request_args(+request: Request) -> List<String>:
  List.append(&1, String, ["--silent", "--show-error", "--fail", "--write-out", "%{stderr}playtone-http:%{http_code}", "--max-time", "10", "--header", "Content-Type: application/json", "--header", "Origin: " ++ origin(), "--header", "Referer: " ++ origin() ++ "/", "--header", "Cookie: SOCS=CAI"], List.append(&1, String, radio_query_args(request), ["--data-binary", "@-", origin() ++ "/youtubei/v1/" ++ endpoint(request) ++ "?prettyPrint=false"]))

def search_args(family: AddressFamily, request: Request) -> List<String>:
  match family:
    case Ipv6{}:
      "--disable" <> "--ipv6" <> request_args(request)
    case Ipv4{}:
      "--disable" <> "--ipv4" <> request_args(request)

def filtered(query: String, filter: String) -> String:
  ",\"query\":" ++ Json.quote(query) ++ ",\"params\":\"EgWKAQ" ++ filter ++ "AWoMEA4QChADEAQQCRAF\""

def radio_field(+seed: Music.TrackId) -> String:
  match seed:
    case Music.TrackId{id}:
      ",\"videoId\":" ++ Json.quote(id) ++
        ",\"playlistId\":" ++ Json.quote("RDAMVM" ++ id) ++
        ",\"params\":\"wAEB\",\"enablePersistentPlaylistPanel\":true,\"isAudioOnly\":true,\"tunerSettingValue\":\"AUTOMIX_SETTING_NORMAL\",\"watchEndpointMusicSupportedConfigs\":{\"watchEndpointMusicConfig\":{\"musicVideoType\":\"MUSIC_VIDEO_TYPE_ATV\"}}"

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
    case BrowsePlaylist{PlaylistId{id}, +params}:
      ",\"browseId\":" ++ Json.quote(id) ++
        Bool.pick(String, String.is_empty(params), "", ",\"params\":" ++ Json.quote(params))
    case ContinuePlaylist{Continuation{token}}:
      ",\"continuation\":" ++ Json.quote(token)
    case StartRadio{seed}:
      radio_field(seed)
    case ContinueRadio{seed, _}:
      radio_field(seed)

def request_body(request: Request, version: String) -> String:
  "{\"context\":{\"client\":{\"clientName\":\"WEB_REMIX\",\"clientVersion\":" ++ Json.quote(version) ++ ",\"hl\":\"en\",\"gl\":\"US\"}}" ++ request_field(request) ++ "}"

def capture_limit(request: Request) -> U32:
  match request:
    case BrowsePlaylist{_, _}:
      8388608
    case ContinuePlaylist{_}:
      8388608
    case StartRadio{_}:
      8388608
    case ContinueRadio{_, _}:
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

def mark_ipv4(result: Search) -> Search:
  match result:
    case Rows{items}:
      RowsOverIpv4{items}
    case PlaylistRows{items, next, _, sources, blocked}:
      PlaylistRows{items, next, "Retried over IPv4.", sources, blocked}
    case unchanged:
      unchanged

def effective_family(family: AddressFamily, result: Search) -> AddressFamily:
  match result:
    case RowsOverIpv4{_}:
      Ipv4{}
    case PlaylistRows{_, _, notice, _, _}:
      Bool.pick(AddressFamily, String.eq(notice, "Retried over IPv4."), Ipv4{}, family)
    case SearchFailed{message}:
      Bool.pick(AddressFamily, String.contains(message, "; IPv4 retry failed:"), Ipv4{}, family)
    case _:
      family

def retried(result: Search, primary: String) -> Search:
  match result:
    case SearchFailed{secondary}:
      SearchFailed{primary ++ "; IPv4 retry failed: " ++ secondary}
    case successful:
      mark_ipv4(successful)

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

def needs_ipv4_retry(family: AddressFamily, result: Search) -> Bool:
  match family result:
    case Ipv6{} Rows{Nil{}}:
      True{}
    case Ipv6{} PlaylistRows{Nil{}, _, notice, _, _}:
      Bool.not(String.eq(notice, "Retried over IPv4."))
    case _ _:
      False{}

def retry_empty_ipv4(+request: Request, +version: String) -> IO(Search):
  do IO<Search>:
    +next : CurlReply <- curl(Ipv4{}, request, version)
    fallback : Search <- attempts(Retry.count(), request_retry(next), next, Retry.delay_step(), request, Ipv4{}, version, Some{"IPv6 returned an empty catalog response."})
    return retried(fallback, "IPv6 returned an empty catalog response.")

def retry_empty_response(family: AddressFamily, +request: Request, +version: String, result: Search) -> IO(Search):
  match family result:
    case Ipv6{} Rows{Nil{}}:
      retry_empty_ipv4(request, version)
    case Ipv6{} PlaylistRows{Nil{}, next, "Retried over IPv4.", sources, blocked}:
      IO.pure(Search, PlaylistRows{[], next, "Retried over IPv4.", sources, blocked})
    case Ipv6{} PlaylistRows{Nil{}, _, _, _, _}:
      retry_empty_ipv4(request, version)
    case _ unchanged:
      IO.pure(Search, unchanged)

def fetch(+request: Request, +family: AddressFamily, +version: String) -> IO(Search):
  do IO<Search>:
    +result : CurlReply <- curl(family, request, version)
    answer : Search <- attempts(Retry.count(), request_retry(result), result, Retry.delay_step(), request, family, version, None{})
    retry_empty_response(family, request, version, answer)

def fetch_single_release(+request: Request, +family: AddressFamily, +version: String) -> IO(Search):
  do IO<Search>:
    +result : CurlReply <- curl(family, request, version)
    attempts(2n, request_retry(result), result, Retry.delay_step(), request, family, version, None{})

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
    case StartRadio{Music.TrackId{+id}}:
      Nat.is_eq(String.length(id), 11n) && Music.valid_chars(id)
    case ContinueRadio{Music.TrackId{+id}, Continuation{+token}}:
      Nat.is_eq(String.length(id), 11n) && Music.valid_chars(id) && valid_radio_token(token)
    case _:
      True{}

def client_version() -> IO(Result<&1, &1, U32 & String, U32 & (String & String)>):
  Process.run("date", ["-u", "+1.%Y%m%d.01.00"], "", 512, 500)

def probe_with_version(clock: Result<&1, &1, U32 & String, U32 & (String & String)>) -> IO(AddressFamily):
  match clock:
    case Done{(0, (version, _))}:
      do IO<AddressFamily>:
        result : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("curl", probe_args(), request_body(SearchSongs{"music"}, String.trim(version)), 1000000, 2500)
        return probe_family(result)
    case _:
      IO.pure(AddressFamily, Ipv4{})

def probe_ipv6() -> IO(AddressFamily):
  do IO<AddressFamily>:
    clock : Result<&1, &1, U32 & String, U32 & (String & String)> <- client_version()
    probe_with_version(clock)

def bad_version() -> Search:
  SearchFailed{"Could not read the date for the YouTube Music client version."}

def single_request(found: Maybe<&2, Request>, +family: AddressFamily, +version: String) -> IO(Maybe<&2, Chan(Search)>):
  match found:
    case Some{request}:
      do IO<Maybe<&2, Chan(Search)>>:
        job : Chan(Search) <- IO.fork(Search, fetch_single_release(request, family, version))
        return Some{job}
    case None{}:
      IO.pure(Maybe<&2, Chan(Search)>, None{})

def release_request_if(valid: Bool, +id: String, +params: String) -> Maybe<&2, Request>:
  Bool.pick(Maybe<&2, Request>, valid, Some{BrowsePlaylist{PlaylistId{String.drop(id, 2n)}, params}}, None{})

def single_requests(items: List<&2, Entry>) -> List<&2, Maybe<&2, Request>>:
  match items:
    case Nil{}:
      []
    case Playlist{PlaylistId{+id}, _, +params, _} <> rest:
      release_request_if(String.starts_with(id, "S:") && valid_catalog_id(String.drop(id, 2n)) && valid_catalog_params(params), id, params) <> single_requests(rest)
    case _ <> rest:
      None{} <> single_requests(rest)

def single_jobs(requests: List<&2, Maybe<&2, Request>>, +family: AddressFamily, +version: String) -> IO(List<&2, Maybe<&2, Chan(Search)>>):
  match requests:
    case Nil{}:
      IO.pure(List<&2, Maybe<&2, Chan(Search)>>, [])
    case request <> rest:
      do IO<List<&2, Maybe<&2, Chan(Search)>>>:
        job : Maybe<&2, Chan(Search)> <- single_request(request, family, version)
        tail : List<&2, Maybe<&2, Chan(Search)>> <- single_jobs(rest, family, version)
        return job <> tail

def only_songs(items: List<&2, Entry>) -> List<&2, Entry>:
  match items:
    case Song{track} <> rest:
      Song{track} <> only_songs(rest)
    case _ <> rest:
      only_songs(rest)
    case Nil{}:
      []

def artist_profile_name(items: List<&2, Entry>) -> String:
  match items:
    case Artist{_, title, description, _} <> rest:
      Bool.pick(String, String.starts_with(description, "@profile@\n"), title, artist_profile_name(rest))
    case _ <> rest:
      artist_profile_name(rest)
    case Nil{}:
      ""

def attributed_songs(items: List<&2, Entry>, +default_artist: String) -> List<&2, Entry>:
  match items:
    case Song{Music.Track{+id, title, +artist, cover, album, duration}} <> rest:
      +credit = Bool.pick(String, String.is_empty(artist), default_artist, artist)
      Song{Music.Track{id, title, credit, cover, album, duration}} <> attributed_songs(rest, default_artist)
    case _ <> rest:
      attributed_songs(rest, default_artist)
    case Nil{}:
      []

def single_result(result: Search, +artist: String) -> List<&2, Entry>:
  match result:
    case Rows{items}:
      attributed_songs(only_songs(items), artist)
    case RowsOverIpv4{items}:
      attributed_songs(only_songs(items), artist)
    case PlaylistRows{items, _, _, _, _}:
      attributed_songs(only_songs(items), artist)
    case _:
      []

def single_release(entry: Entry) -> Bool:
  match entry:
    case Playlist{PlaylistId{id}, _, _, _}:
      String.starts_with(id, "S:")
    case _:
      False{}

def preserve_non_single(single: Bool, +entry: Entry, +remaining: List<&2, Entry>) -> List<&2, Entry>:
  match single:
    case True{}:
      remaining
    case False{}:
      entry <> remaining

def resolve_single_jobs(items: List<&2, Entry>, jobs: List<&2, Maybe<&2, Chan(Search)>>, +artist: String) -> IO(List<&2, Entry>):
  match items jobs:
    case Nil{} Nil{}:
      IO.pure(List<&2, Entry>, [])
    case +entry <> rest Some{job} <> tail:
      do IO<List<&2, Entry>>:
        result : Search <- IO.join(Search, job)
        remaining : List<&2, Entry> <- resolve_single_jobs(rest, tail, artist)
        return List.append(&2, Entry, single_result(result, artist), remaining)
    case +entry <> rest None{} <> tail:
      do IO<List<&2, Entry>>:
        remaining : List<&2, Entry> <- resolve_single_jobs(rest, tail, artist)
        return preserve_non_single(single_release(entry), entry, remaining)
    case _ _:
      IO.pure(List<&2, Entry>, [])

def expand_artist_singles(result: Search, family: AddressFamily, version: String) -> IO(Search):
  match result:
    case Rows{+items}:
      do IO<Search>:
        jobs : List<&2, Maybe<&2, Chan(Search)>> <- single_jobs(single_requests(items), family, version)
        expanded : List<&2, Entry> <- resolve_single_jobs(items, jobs, artist_profile_name(items))
        return Rows{expanded}
    case RowsOverIpv4{+items}:
      do IO<Search>:
        jobs : List<&2, Maybe<&2, Chan(Search)>> <- single_jobs(single_requests(items), family, version)
        expanded : List<&2, Entry> <- resolve_single_jobs(items, jobs, artist_profile_name(items))
        return RowsOverIpv4{expanded}
    case other:
      IO.pure(Search, other)

def load_versioned(request: Request, +family: AddressFamily, +version: String) -> IO(Search):
  match request:
    case BrowseArtist{_}:
      do IO<Search>:
        result : Search <- fetch(request, family, version)
        expanded : Search <- expand_artist_singles(result, family, version)
        return expanded
    case _:
      fetch(request, family, version)

def with_version(clock: Result<&1, &1, U32 & String, U32 & (String & String)>, request: Request, family: AddressFamily) -> IO(Search):
  match clock:
    case Done{(0, (version, _))}:
      load_versioned(request, family, String.trim(version))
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
