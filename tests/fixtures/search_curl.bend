import Base

# This executable stands in for curl in the offline CLI tests.
def fail(code: U32, message: String) -> IO(Unit):
  IO.die(Unit, code, message)

def eof() -> IO(Unit):
  fail(35, "curl: (35) TLS connect error: unexpected eof while reading")

def succeed() -> IO(Unit):
  IO.print("{\"contents\":{\"tabbedSearchResultsRenderer\":{\"tabs\":[]}}}")

def empty_catalog_response() -> IO(Unit):
  IO.print("{\"contents\":{\"tabbedSearchResultsRenderer\":{\"tabs\":[{\"tabRenderer\":{\"content\":{\"sectionListRenderer\":{\"contents\":[{\"itemSectionRenderer\":{\"contents\":[{\"messageRenderer\":{\"text\":{\"runs\":[{\"text\":\"No results\"}]}}}]}}]}}}}]}}}")

def respond_ipv4(fails: Bool, closed: Bool, direct: Bool, retry: Bool, busy: Bool, denied: Bool, empty_fallback: Bool) -> IO(Unit):
  match fails closed direct retry busy denied empty_fallback:
    case True{} _ _ _ _ _ _:
      fail(28, "curl: (28) IPv4 connection timed out")
    case _ True{} _ _ _ _ _:
      eof()
    case _ _ True{} _ _ _ _:
      succeed()
    case _ _ _ True{} _ _ _:
      succeed()
    case _ _ _ _ True{} _ _:
      fail(22, "curl: (22) The requested URL returned error: 503\nplaytone-http:503")
    case _ _ _ _ _ True{} _:
      fail(22, "curl: (22) The requested URL returned error: 403\nplaytone-http:403")
    case _ _ _ _ _ _ True{}:
      IO.print("{\"contents\":{\"tabbedSearchResultsRenderer\":{\"tabs\":[{\"tabRenderer\":{\"content\":{\"sectionListRenderer\":{\"contents\":[{\"musicShelfRenderer\":{\"contents\":[{\"musicResponsiveListItemRenderer\":{\"playlistItemData\":{\"videoId\":\"ABCDEFGHIJK\"},\"flexColumns\":[{\"musicResponsiveListItemFlexColumnRenderer\":{\"text\":{\"runs\":[{\"text\":\"IPv4 Fallback Song\"}]}}},{\"musicResponsiveListItemFlexColumnRenderer\":{\"text\":{\"runs\":[{\"text\":\"Fixture Artist\"}]}}}]}}]}}]}}}}]}}}")
    case _ _ _ _ _ _ _:
      fail(99, "Unexpected IPv4 search.")

def respond_ipv6(direct: Bool, retry: Bool, fails: Bool, bad_cert: Bool, empty_fallback: Bool) -> IO(Unit):
  match direct retry fails bad_cert empty_fallback:
    case True{} _ _ _ _:
      succeed()
    case _ True{} _ _ _:
      eof()
    case _ _ True{} _ _:
      eof()
    case _ _ _ True{} _:
      fail(60, "curl: (60) SSL certificate problem")
    case _ _ _ _ True{}:
      empty_catalog_response()
    case _ _ _ _ _:
      fail(99, "Unexpected IPv6 search.")

def cover_url(id: String) -> String:
  match id:
    case "ABCDEFGHIJK":
      "https://yt3.googleusercontent.com/playtone-test-first=w120-h120-l90-rj"
    case "LMNOPQRSTUV":
      "https://i.ytimg.com/playtone-test/second.png"
    case _:
      ""

def cover_field(url: String) -> String:
  match url:
    case "":
      ""
    case other:
      "\"thumbnail\":{\"musicThumbnailRenderer\":{\"thumbnail\":{\"thumbnails\":[{\"url\":\"" ++ other ++ "\"}]}}},"

def song_with_art(id: String, title: String, url: String) -> String:
  "{\"musicResponsiveListItemRenderer\":{" ++ cover_field(url) ++ "\"playlistItemData\":{\"videoId\":\"" ++ id ++ "\"},\"flexColumns\":[{\"musicResponsiveListItemFlexColumnRenderer\":{\"text\":{\"runs\":[{\"text\":\"" ++ title ++ "\"}]}}},{\"musicResponsiveListItemFlexColumnRenderer\":{\"text\":{\"runs\":[{\"text\":\"Fixture Artist\"},{\"text\":\" • \"},{\"text\":\"Fixture LP\",\"navigationEndpoint\":{\"browseEndpoint\":{\"browseId\":\"MPREb_fixture\"}}},{\"text\":\" • \"},{\"text\":\"3:05\"}]}}}]}}"

def tui_song(+id: String, title: String) -> String:
  song_with_art(id, title, cover_url(id))

def entity_row(id: String, title: String, kind: String) -> String:
  "{\"musicResponsiveListItemRenderer\":{\"flexColumns\":[{\"musicResponsiveListItemFlexColumnRenderer\":{\"text\":{\"runs\":[{\"text\":\"" ++ title ++ "\"}]}}},{\"musicResponsiveListItemFlexColumnRenderer\":{\"text\":{\"runs\":[{\"text\":\"Description\"}]}}}],\"navigationEndpoint\":{\"browseEndpoint\":{\"browseId\":\"" ++ id ++ "\",\"browseEndpointContextSupportedConfigs\":{\"browseEndpointContextMusicConfig\":{\"pageType\":\"MUSIC_PAGE_TYPE_" ++ kind ++ "\"}}}}}}"

def tab_rows(items: String) -> String:
  "{\"tabRenderer\":{\"content\":{\"sectionListRenderer\":{\"contents\":[{\"musicShelfRenderer\":{\"contents\":[" ++ items ++ "]}}]}}}}"

def artist_tab_rows(items: String) -> String:
  "{\"tabRenderer\":{\"content\":{\"sectionListRenderer\":{\"contents\":[{\"musicShelfRenderer\":{\"title\":{\"runs\":[{\"text\":\"Top songs\"}]},\"contents\":[" ++ items ++ "],\"bottomEndpoint\":{\"browseEndpoint\":{\"browseId\":\"VLOLAK5uy_artist_fixture\",\"params\":\"ggMCCAI%3D\"}}}}]}}}}"

def tui_rows(items: String) -> IO(Unit):
  IO.print("{\"contents\":{\"tabbedSearchResultsRenderer\":{\"tabs\":[" ++ tab_rows(items) ++ "]}}}")

def tui_results(songs: Bool, artists: Bool, playlists: Bool, fixture: String) -> IO(Unit):
  match songs artists playlists fixture:
    case True{} False{} False{} "tui-fixture":
      tui_rows(tui_song("ABCDEFGHIJK", "First Song") ++ "," ++ tui_song("LMNOPQRSTUV", "Second Song"))
    case False{} True{} False{} "tui-fixture":
      tui_rows(entity_row("UCabcdefghijklmnopqrstuv", "Fixture Artist", "ARTIST"))
    case False{} False{} True{} "tui-fixture":
      tui_rows(entity_row("VLPLexample", "Fixture Playlist", "PLAYLIST"))
    case False{} False{} True{} "tui-oversized":
      tui_rows(entity_row("VLPLoversized", "Oversized Playlist", "PLAYLIST"))
    case False{} False{} True{} "tui-paging":
      tui_rows(entity_row("VLPLpaged", "Paged Playlist", "PLAYLIST"))
    case True{} False{} False{} _:
      succeed()
    case False{} True{} False{} _:
      succeed()
    case _ _ _ _:
      fail(99, "Expected one supported search filter.")

def fixture_query(standard: Bool, oversized: Bool, paged: Bool) -> String:
  match standard oversized paged:
    case True{} _ _:
      "tui-fixture"
    case _ True{} _:
      "tui-oversized"
    case _ _ True{}:
      "tui-paging"
    case _ _ _:
      ""

def emit_rows(count: Nat, +row: String) -> IO(Unit):
  match count:
    case 0n:
      IO.pure(Unit, Unit{})
    case 1n+left:
      do IO<Unit>:
        IO.print(row)
        emit_rows(left, row)

def playlist_begin() -> String:
  "{\"contents\":{\"twoColumnBrowseResultsRenderer\":{\"secondaryContents\":{\"sectionListRenderer\":{\"contents\":[{\"musicPlaylistShelfRenderer\":{\"contents\":["

def playlist_end() -> String:
  "]}}]}}}}}"

def marker(token: String) -> String:
  "{\"continuationItemRenderer\":{\"continuationEndpoint\":{\"continuationCommand\":{\"token\":\"" ++ token ++ "\"}}}}"

def large_playlist(middle: Nat) -> IO(Unit):
  do IO<Unit>:
    +row : String = "{\"fixtureMetadata\":\"" ++ String.repeat("x", 16384n) ++ "\"," ++ String.drop(tui_song("PLMIDDLE123", "Middle Song"), 1n) ++ ","
    IO.print(playlist_begin())
    IO.print(tui_song("PLTRACK1234", "Playlist Song") ++ ",")
    emit_rows(middle, row)
    IO.print(tui_song("PLEND000100", "Track 100") ++ "," ++ tui_song("PLEND000101", "Track 101") ++ playlist_end())

def browse_results(artist: Bool, playlist: Bool, oversized: Bool, paged: Bool) -> IO(Unit):
  match artist playlist oversized paged:
    case True{} False{} False{} False{}:
      IO.print("{\"contents\":{\"singleColumnBrowseResultsRenderer\":{\"tabs\":[" ++ artist_tab_rows(tui_song("ZYXWVUTSRQP", "лето 界")) ++ "]}}}")
    case False{} True{} False{} False{}:
      large_playlist(98n)
    case False{} False{} True{} False{}:
      large_playlist(520n)
    case False{} False{} False{} True{}:
      IO.print(playlist_begin() ++ tui_song("PLSTART0001", "First Loaded Track") ++ "," ++ marker("fill-window") ++ playlist_end())
    case _ _ _ _:
      fail(99, "Unknown browse ID.")

def append_begin() -> String:
  "{\"onResponseReceivedActions\":[{\"appendContinuationItemsAction\":{\"continuationItems\":["

def append_end() -> String:
  "]}}]}"

def artist_songs(params_ok: Bool) -> IO(Unit):
  match params_ok:
    case True{}:
      IO.print("{\"contents\":{\"singleColumnBrowseResultsRenderer\":{\"tabs\":[{\"tabRenderer\":{\"content\":{\"sectionListRenderer\":{\"contents\":[{\"musicPlaylistShelfRenderer\":{\"contents\":[" ++ tui_song("ARTISTS0001", "Artist First Song") ++ "," ++ marker("artist-songs-next") ++ "]}}]}}}}]}}}")
    case False{}:
      fail(99, "Artist songs request lost its browse parameters.")

def fill_window() -> IO(Unit):
  do IO<Unit>:
    IO.print(append_begin() ++ tui_song("PLFILL00002", "Second Loaded Track") ++ "," ++ tui_song("PLFILL00003", "Third Loaded Track") ++ "," ++ tui_song("PLFILL00004", "Wheel Anchor") ++ ",")
    emit_rows(33n, tui_song("PLMIDDLE123", "Middle Song") ++ ",")
    IO.print(tui_song("PLFILL00038", "End of Loaded Tracks") ++ "," ++ marker("next-window") ++ append_end())

def retry_page(opened: Result<&1, &1, U32 & String, File>) -> IO(Unit):
  match opened:
    case Done{file}:
      do IO<Unit>:
        File.close(file)
        IO.print(append_begin() ++ tui_song("PLNEXT00039", "Appended Track") ++ append_end())
    case Fail{(2, _)}:
      fail(22, "Fixture rejected first continuation.")
    case Fail{(_, cause)}:
      fail(99, cause)

def browse_reply(first: Bool, next: Bool, +request: String) -> IO(Unit):
  match first next:
    case True{} False{}:
      fill_window()
    case False{} True{}:
      do IO<Unit>:
        path : String <- IO.try(String, IO.get_env("PLAYTONE_TEST_PAGE_GATE"))
        gate : Result<&1, &1, U32 & String, File> <- File.open(path, "r")
        retry_page(gate)
    case _ _:
      browse_results(String.contains(request, "\"browseId\":\"UCabcdefghijklmnopqrstuv\""), String.contains(request, "\"browseId\":\"VLPLexample\""), String.contains(request, "\"browseId\":\"VLPLoversized\""), String.contains(request, "\"browseId\":\"VLPLpaged\""))

def lookup_result(matches: Bool) -> IO(Unit):
  +other = song_with_art("LMNOPQRSTUV", "First Song", "https://yt3.googleusercontent.com/playtone-test-wrong.png")
  +video = song_with_art("ABCDEFGHIJK", "First Song", "https://i.ytimg.com/playtone-test/second.png")
  +original = tui_song("ABCDEFGHIJK", "First Song")
  tui_rows(other ++ "," ++ video ++ Bool.pick(String, matches, "," ++ original, ""))

def ipv6_probe_reply(mode: Result<&1, &1, U32 & String, String>) -> IO(Unit):
  match mode:
    case Done{"yes"}:
      tui_rows(tui_song("ABCDEFGHIJK", "IPv6 Probe Song"))
    case Done{"empty"}:
      empty_catalog_response()
    case _:
      fail(7, "curl: (7) IPv6 destination unreachable")

def ipv6_probe() -> IO(Unit):
  do IO<Unit>:
    mode : Result<&1, &1, U32 & String, String> <- IO.get_env("PLAYTONE_TEST_IPV6")
    ipv6_probe_reply(mode)

def browse_fallback(ipv4: Bool) -> IO(Unit):
  match ipv4:
    case True{}:
      IO.print(playlist_begin() ++ tui_song("PLTRACK1234", "IPv4 Browse Song") ++ "," ++ marker("after-browse") ++ playlist_end())
    case False{}:
      IO.print(playlist_begin() ++ playlist_end())

def radio_fallback(ipv4: Bool, seed: Bool) -> IO(Unit):
  match ipv4 seed:
    case False{} True{}:
      IO.print("{\"continuationContents\":{\"playlistPanelContinuation\":{\"contents\":[]}}}")
    case True{} True{}:
      IO.print("{\"continuationContents\":{\"playlistPanelContinuation\":{\"contents\":[{\"playlistPanelVideoRenderer\":{\"videoId\":\"LMNOPQRSTUV\",\"title\":{\"runs\":[{\"text\":\"IPv4 Radio Song\"}]}}}],\"continuations\":[{\"nextRadioContinuationData\":{\"continuation\":\"radio-next\"}}]}}}")
    case _ _:
      fail(99, "Radio changed the seed or its playlist ID.")

def respond(valid: Bool, browse: Bool, fixture: String, ipv4: Bool, +request: String) -> IO(Unit):
  match valid browse fixture ipv4:
    case True{} False{} "music" False{}:
      ipv6_probe()
    case True{} False{} "cover-lookup" _:
      do IO<Unit>:
        mode : String <- IO.try(String, IO.get_env("PLAYTONE_TEST_COVER_LOOKUP"))
        lookup_result(String.eq(mode, "recover") && String.contains(request, "EgWKAQIIA"))
    case True{} True{} "browse-fallback" _:
      browse_fallback(ipv4)
    case True{} True{} "artist-songs" _:
      artist_songs(String.contains(request, "\"params\":\"ggMCCAI%3D\""))
    case True{} True{} "artist-songs-next" _:
      IO.print(append_begin() ++ tui_song("ARTISTS0002", "Artist Next Song") ++ append_end())
    case True{} True{} _ _:
      browse_reply(String.contains(request, "\"continuation\":\"fill-window\""), String.contains(request, "\"continuation\":\"next-window\""), request)
    case True{} False{} "empty-ipv6-fails" True{}:
      fail(22, "curl: (22) The requested URL returned error: 403\nplaytone-http:403")
    case True{} False{} "empty-ipv6-fails" False{}:
      empty_catalog_response()
    case True{} False{} "" True{}:
      respond_ipv4(String.contains(request, "\"query\":\"retry-fails\""), String.contains(request, "\"query\":\"ipv4-eof\""), (String.contains(request, "\"query\":\"direct-ipv4\"") || String.contains(request, "\"query\":\"direct-ok\"")), String.contains(request, "\"query\":\"retry-ok\""), String.contains(request, "\"query\":\"http-busy\""), String.contains(request, "\"query\":\"http-denied\""), String.contains(request, "\"query\":\"empty-ipv6\""))
    case True{} False{} "" False{}:
      respond_ipv6(String.contains(request, "\"query\":\"direct-ok\""), String.contains(request, "\"query\":\"retry-ok\""), String.contains(request, "\"query\":\"retry-fails\""), String.contains(request, "\"query\":\"bad-certificate\""), String.contains(request, "\"query\":\"empty-ipv6\""))
    case True{} False{} query _:
      tui_results(String.contains(request, "EgWKAQIIA"), String.contains(request, "EgWKAQIgA"), String.contains(request, "EgWKAQIoA"), query)
    case False{} _ _ _:
      fail(99, "Curl options changed URL, input, or TLS verification.")

def routed(valid: Bool, radio: Bool, browse: Bool, ipv4: Bool, +request: String) -> IO(Unit):
  match valid radio:
    case True{} True{}:
      radio_fallback(ipv4, String.contains(request, "\"videoId\":\"ABCDEFGHIJK\"") && String.contains(request, "\"playlistId\":\"RDAMVMABCDEFGHIJK\""))
    case _ _:
      +kind = Bool.pick(String, String.contains(request, "\"query\":\"music\""), "music", fixture_query(String.contains(request, "\"query\":\"tui-fixture\""), String.contains(request, "\"query\":\"tui-oversized\""), String.contains(request, "\"query\":\"tui-paging\"")))
      +fixture = Bool.pick(String, String.contains(request, "\"browseId\":\"VLPLfallback\""), "browse-fallback",
        Bool.pick(String, String.contains(request, "\"browseId\":\"VLOLAK5uy_artist_fixture\""), "artist-songs",
          Bool.pick(String, String.contains(request, "\"continuation\":\"artist-songs-next\""), "artist-songs-next",
            Bool.pick(String, String.contains(request, "\"query\":\"empty-ipv6-fails\""), "empty-ipv6-fails",
              Bool.pick(String, String.contains(request, "\"query\":\"First Song Fixture Artist\""), "cover-lookup", kind)))))
      respond(valid, browse, fixture, ipv4, request)

def read_request(pair: File & Result<&1, &1, U32 & String, String>, valid: Bool, radio: Bool, browse: Bool, ipv4: Bool) -> IO(Unit):
  match pair:
    case (file, Done{+request}):
      do IO<Unit>:
        File.close(file)
        routed(valid, radio, browse, ipv4, request)
    case (file, Fail{(_, cause)}):
      do IO<Unit>:
        File.close(file)
        fail(99, cause)

def valid_args(+flags: String) -> Bool:
  (String.starts_with(flags, "|--ipv4|") || String.starts_with(flags, "|--ipv6|")) &&
    (String.ends_with(flags, "|--data-binary|@-|https://music.youtube.com/youtubei/v1/search?prettyPrint=false|") ||
      String.ends_with(flags, "|--data-binary|@-|https://music.youtube.com/youtubei/v1/browse?prettyPrint=false|") ||
      String.ends_with(flags, "|--url-query|ctoken=radio-fallback|--url-query|continuation=radio-fallback|--data-binary|@-|https://music.youtube.com/youtubei/v1/next?prettyPrint=false|")) &&
    Bool.not(String.contains(flags, "|--insecure|")) && Bool.not(String.contains(flags, "|-k|"))

def flags_text(args: List<String>) -> String:
  match args:
    case Nil{}:
      ""
    case flag <> rest:
      flag ++ "|" ++ flags_text(rest)

def available(mode: Result<&1, &1, U32 & String, String>) -> IO(Unit):
  match mode:
    case Done{"yes"}:
      IO.pure(Unit, Unit{})
    case _:
      fail(7, "curl: (7) IPv6 destination unreachable")

def probe(valid: Bool) -> IO(Unit):
  match valid:
    case True{}:
      do IO<Unit>:
        mode : Result<&1, &1, U32 & String, String> <- IO.get_env("PLAYTONE_TEST_IPV6")
        available(mode)
    case False{}:
      fail(99, "Unexpected IPv6 probe flags.")

def run_flags(head: Bool, disable: Bool, +flags: String) -> IO(Unit):
  match head:
    case True{}:
      probe(disable && String.eq(flags, "|--ipv6|--silent|--show-error|--head|--max-time|2|--output|/dev/null|https://music.youtube.com/|"))
    case False{}:
      do IO<Unit>:
        stdin : File <- IO.try(File, File.open("/dev/stdin", "r"))
        pair : File & Result<&1, &1, U32 & String, String> <- File.read(stdin, 4096)
        read_request(pair, disable && valid_args(flags), String.ends_with(flags, "/next?prettyPrint=false|"), String.ends_with(flags, "/browse?prettyPrint=false|"), String.starts_with(flags, "|--ipv4|"))

def log_closed(pair: File & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (file, result) = pair
  do IO<Unit>:
    File.close(file)
    IO.try(Unit, IO.pure(Result<&1, &1, U32 & String, Unit>, result))

def record_file(file: File, flags: String) -> IO(Unit):
  do IO<Unit>:
    pair : File & Result<&1, &1, U32 & String, Unit> <- File.write(file, flags ++ "\n")
    log_closed(pair)

def record(path: Result<&1, &1, U32 & String, String>, flags: String) -> IO(Unit):
  match path:
    case Done{value}:
      do IO<Unit>:
        file : File <- IO.try(File, File.open(value, "a"))
        record_file(file, flags)
    case Fail{_}:
      IO.pure(Unit, Unit{})

def dispatch_path(skip_log: Bool, first: String, path: Result<&1, &1, U32 & String, String>, +flags: String) -> IO(Unit):
  match skip_log:
    case True{}:
      run_flags(String.contains(flags, "|--head|"), String.eq(first, "--disable"), flags)
    case False{}:
      do IO<Unit>:
        record(path, flags)
        run_flags(String.contains(flags, "|--head|"), String.eq(first, "--disable"), flags)

def dispatch(first: String, +flags: String) -> IO(Unit):
  do IO<Unit>:
    path : Result<&1, &1, U32 & String, String> <- IO.get_env("PLAYTONE_TEST_CURL_LOG")
    dispatch_path(String.contains(flags, "|--connect-timeout|"), first, path, flags)

def fixture_lyrics(first: Bool, second: Bool, flags: String) -> IO(Unit):
  match first second:
    case True{} _:
      IO.print("{\"hasWordSync\":true,\"lyricsfile\":\"version: '1.0'\\nlines:\\n- text: Karaoke spotlight\\n  start_ms: 0\\n  end_ms: 9000\\n  words:\\n  - {text: 'Karaoke ', start_ms: 0, end_ms: 2700}\\n  - {text: spotlight, start_ms: 3000, end_ms: 9000}\\n- {text: First fixture chorus, start_ms: 10200}\",\"syncedLyrics\":\"[00:00.00] Ignored legacy verse\",\"plainLyrics\":\"Unused first plain\"}")
    case _ True{}:
      IO.print("{\"syncedLyrics\":null,\"plainLyrics\":\"Second fixture verse\\nSecond fixture chorus\"}")
    case _ _:
      fail(99, "Unexpected LRCLIB lookup: " ++ flags)

def lyrics_url(name: String) -> String:
  "|-f|-A|playtone (https://lrclib.net/)|https://lrclib.net/api/get?track_name=" ++ name ++ "&artist_name=Fixture%20Artist&album_name=Fixture%20LP&duration=185|"

def dispatch_service(lyrics: Bool, first: String, +flags: String) -> IO(Unit):
  match lyrics:
    case True{}:
      fixture_lyrics(String.eq(flags, lyrics_url("First%20Song")), String.eq(flags, lyrics_url("Second%20Song")), flags)
    case False{}:
      dispatch(first, flags)

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> +first <> rest:
      dispatch_service(String.eq(first, "-s"), first, "|" ++ flags_text(rest))
    case _:
      fail(99, "Expected curl arguments.")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
