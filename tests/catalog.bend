import Base
import ../src/catalog.bend as Catalog
import ../src/duration.bend as Duration
import ../src/frame.bend as Frame
import ../src/terminal.bend as Terminal
import ../src/tui_view.bend as View
import ../src/ytmusic.bend as Music

def expect(ok: Bool, cause: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, cause)

def row(columns: String, tail: String) -> String:
  "{\"musicResponsiveListItemRenderer\":{\"flexColumns\":[" ++ columns ++ "]" ++ tail ++ "}}"

def flex(runs: String) -> String:
  "{\"musicResponsiveListItemFlexColumnRenderer\":{\"text\":{\"runs\":[" ++ runs ++ "]}}}"

def title() -> String:
  flex("{\"text\":\"Title\"}")

def song(credit: String, other: String) -> String:
  row(title() ++ "," ++ flex(credit), ",\"playlistItemData\":{\"videoId\":\"ABCDEFGHIJK\"}" ++ other)

def tab(sections: String) -> String:
  "{\"tabRenderer\":{\"content\":{\"sectionListRenderer\":{\"contents\":[" ++ sections ++ "]}}}}"

def shelf(key: String, row: String) -> String:
  "{\"" ++ key ++ "\":{\"contents\":[" ++ row ++ "]}}"

def search(row: String) -> String:
  "{\"contents\":{\"tabbedSearchResultsRenderer\":{\"tabs\":[" ++ tab(shelf("musicShelfRenderer", row)) ++ "]}}}"

def entity(id: String, kind: String) -> String:
  row(title() ++ "," ++ flex("{\"text\":\"Description\"}"), ",\"navigationEndpoint\":{\"browseEndpoint\":{\"browseId\":\"" ++ id ++ "\",\"browseEndpointContextSupportedConfigs\":{\"browseEndpointContextMusicConfig\":{\"pageType\":\"MUSIC_PAGE_TYPE_" ++ kind ++ "\"}}}},\"thumbnail\":{\"musicThumbnailRenderer\":{\"thumbnail\":{\"thumbnails\":[{\"url\":\"https://yt3.googleusercontent.com/entity=w120-h120-l90-rj\"}]}}}")

def playlist_browse(row: String) -> String:
  "{\"contents\":{\"twoColumnBrowseResultsRenderer\":{\"secondaryContents\":{\"sectionListRenderer\":{\"contents\":[" ++ shelf("musicPlaylistShelfRenderer", row) ++ "]}}}}}"

def single_column_playlist(rows: String) -> String:
  "{\"contents\":{\"singleColumnBrowseResultsRenderer\":{\"tabs\":[" ++ tab("{\"otherRenderer\":{}}," ++ shelf("musicPlaylistShelfRenderer", rows)) ++ "]}}}"

def continuation_reply(rows: String) -> String:
  "{\"onResponseReceivedActions\":[{\"differentAction\":{}},{\"appendContinuationItemsAction\":{\"continuationItems\":[" ++ rows ++ "]}}]}"

def artist_browse(row: String) -> String:
  "{\"contents\":{\"singleColumnBrowseResultsRenderer\":{\"tabs\":[" ++ tab("{\"musicShelfRenderer\":{\"title\":{\"runs\":[{\"text\":\"Top songs\"}]},\"contents\":[" ++ row ++ "]}}") ++ "]}}}"


def verify_song(result: Catalog.Search, seconds: U32) -> IO(Unit):
  match result:
    case Catalog.Rows{Catalog.Song{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "Title", "Artist", None{}, _, Some{actual}}} <> Nil{}}:
      expect(U32.is_eq(actual, seconds), "Parsed incorrect track duration.")
    case Catalog.PlaylistRows{Catalog.Song{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "Title", "Artist", None{}, _, Some{actual}}} <> Nil{}, None{}, "", [], []}:
      expect(U32.is_eq(actual, seconds), "Parsed incorrect playlist track duration.")
    case Catalog.Rows{Catalog.Playlist{_, _, _, _} <> Catalog.Song{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "Title", "Artist", None{}, _, Some{actual}}} <> Nil{}}:
      expect(U32.is_eq(actual, seconds), "Parsed incorrect artist top-song duration.")
    case _:
      IO.die(Unit, 1, "Provider track or duration missing.")

def verify_album(result: Catalog.Search) -> IO(Unit):
  match result:
    case Catalog.Rows{Catalog.Song{Music.Track{_, _, _, _, Some{"Album"}, _}} <> Nil{}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Album link did not produce album metadata.")

def verify_cover(result: Catalog.Search, expected: String) -> IO(Unit):
  match result:
    case Catalog.Rows{Catalog.Song{Music.Track{_, _, _, url, _, _}} <> Nil{}}:
      expect(String.eq(Maybe.default(&2, String, url, ""), expected), "Cover URL was not resized or preserved as expected.")
    case _:
      IO.die(Unit, 1, "Track with cover fixture did not parse.")

def check_cover(url: String, expected: String) -> IO(Unit):
  cover = ",\"thumbnail\":{\"musicThumbnailRenderer\":{\"thumbnail\":{\"thumbnails\":[{\"url\":\"" ++ url ++ "\"}]}}}"
  verify_cover(Catalog.parse(Catalog.SearchSongs{"test"}, search(song("{\"text\":\"Artist\"}", cover))), expected)

def artist_key_value(id: Catalog.ArtistId) -> String:
  match id:
    case Catalog.ArtistId{value}:
      value

def verify_artist_entry(entry: Catalog.Entry) -> IO(Unit):
  match entry:
    case Catalog.Artist{id, title, description, cover}:
      do IO<Unit>:
        expect(String.eq(artist_key_value(id), "UCabcdefghijklmnopqrstuv"), "Artist ID was parsed incorrectly.")
        expect(String.eq(title, "Title"), "Artist title was parsed incorrectly.")
        expect(String.eq(description, "Description"), "Artist description was parsed incorrectly.")
        expect(String.eq(Maybe.default(&2, String, cover, ""), "https://yt3.googleusercontent.com/entity=w1024-h1024-l90-rj"), "Artist cover was parsed incorrectly.")
    case _:
      IO.die(Unit, 1, "Valid artist did not produce an artist entry.")

def verify_artist_rows(items: List<&2, Catalog.Entry>) -> IO(Unit):
  match items:
    case entry <> Nil{}:
      verify_artist_entry(entry)
    case _:
      IO.die(Unit, 1, "Valid artist did not produce one artist entry.")

def verify_artist(result: Catalog.Search) -> IO(Unit):
  match result:
    case Catalog.Rows{items}:
      verify_artist_rows(items)
    case _:
      IO.die(Unit, 1, "Valid artist did not produce a catalog page.")

def playlist_key_value(id: Catalog.PlaylistId) -> String:
  match id:
    case Catalog.PlaylistId{value}:
      value

def verify_playlist_entry(entry: Catalog.Entry) -> IO(Unit):
  match entry:
    case Catalog.Playlist{id, title, description, cover}:
      do IO<Unit>:
        expect(String.eq(playlist_key_value(id), "VLPLexample"), "Playlist ID was parsed incorrectly.")
        expect(String.eq(title, "Title"), "Playlist title was parsed incorrectly.")
        expect(String.eq(description, "Description"), "Playlist description was parsed incorrectly.")
        expect(String.eq(Maybe.default(&2, String, cover, ""), "https://yt3.googleusercontent.com/entity=w1024-h1024-l90-rj"), "Playlist cover was parsed incorrectly.")
    case _:
      IO.die(Unit, 1, "Valid playlist did not produce a playlist entry.")

def verify_playlist_rows(items: List<&2, Catalog.Entry>) -> IO(Unit):
  match items:
    case entry <> Nil{}:
      verify_playlist_entry(entry)
    case _:
      IO.die(Unit, 1, "Valid playlist did not produce one playlist entry.")

def verify_playlist(result: Catalog.Search) -> IO(Unit):
  match result:
    case Catalog.Rows{items}:
      verify_playlist_rows(items)
    case _:
      IO.die(Unit, 1, "Valid playlist did not produce a catalog page.")


def empty(result: Catalog.Search) -> IO(Unit):
  match result:
    case Catalog.Rows{Nil{}}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Wrong page type or ID was accepted.")

def rejected(result: Catalog.Search) -> IO(Unit):
  match result:
    case Catalog.SearchFailed{_}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Unknown provider shape was silently treated as an empty list.")

def is_ipv4(family: Catalog.AddressFamily) -> Bool:
  match family:
    case Catalog.Ipv4{}:
      True{}
    case _:
      False{}

def probe_policy() -> IO(Unit):
  do IO<Unit>:
    expect(is_ipv4(Catalog.probe_family(Done{(0, ("{\"contents\":{}}", ""))})), "An empty IPv6 API response must select IPv4.")
    expect(Bool.not(is_ipv4(Catalog.probe_family(Done{(0, ("musicResponsiveListItemRenderer", ""))}))), "A usable IPv6 API response must remain on IPv6.")
    expect(is_ipv4(Catalog.effective_family(Catalog.Ipv6{}, Catalog.SearchFailed{"IPv6 error; IPv4 retry failed: IPv4 error"})), "A completed IPv4 fallback was not remembered after failure.")
    expect(is_ipv4(Catalog.effective_family(Catalog.Ipv6{}, Catalog.RowsOverIpv4{[]})), "A successful IPv4 fallback was not remembered.")
    expect(is_ipv4(Catalog.effective_family(Catalog.Ipv6{}, Catalog.PlaylistRows{[], None{}, "Retried over IPv4.", [], []})), "A playlist IPv4 fallback was not remembered.")



def continued(result: Catalog.Search) -> IO(Unit):
  match result:
    case Catalog.PlaylistRows{Catalog.Song{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, _, _, _, _, _}} <> Nil{}, Some{Catalog.Continuation{"next-token"}}, "", [], []}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Playlist batch lost its track or next cursor.")

def main() -> IO(Unit):
  do IO<Unit>:
    +credit : String = "{\"text\":\"Artist\"},{\"text\":\" • \"},{\"text\":\"Album\",\"navigationEndpoint\":{\"browseEndpoint\":{\"browseId\":\"MPREb_fixture\"}}},{\"text\":\" • \"},{\"text\":\"9:04\"}"
    +fixed : String = ",\"fixedColumns\":[{\"musicResponsiveListItemFixedColumnRenderer\":{\"text\":{\"runs\":[{\"text\":\"3:05\"}]}}}]"
    +artist : Catalog.Request = Catalog.BrowseArtist{Catalog.ArtistId{"UCabcdefghijklmnopqrstuv"}}
    +playlist : Catalog.Request = Catalog.BrowsePlaylist{Catalog.PlaylistId{"VLPLexample"}, ""}
    verify_song(Catalog.parse(Catalog.SearchSongs{"test"}, search(song(credit, ""))), 544)
    verify_album(Catalog.parse(Catalog.SearchSongs{"test"}, search(song(credit, ""))))
    +root : String = "https://yt3.googleusercontent.com/art"
    check_cover(root ++ "=w120-h120-l90-rj", root ++ "=w1024-h1024-l90-rj")
    check_cover("https://yt3.ggpht.com/art=w120-h120-l90-rj", "https://yt3.ggpht.com/art=w1024-h1024-l90-rj")
    check_cover(root ++ "=w1200-h1200-l90-rj", root ++ "=w1200-h1200-l90-rj")
    check_cover(root ++ "=w0-h120-l90-rj", root ++ "=w0-h120-l90-rj")
    check_cover(root ++ "=wbad-h120-l90-rj", root ++ "=wbad-h120-l90-rj")
    check_cover(root ++ "=w120-h120-l90-rj?token=123", root ++ "=w120-h120-l90-rj?token=123")
    check_cover(root ++ "?size=w120-h120-l90-rj", root ++ "?size=w120-h120-l90-rj")
    +video : String = "https://i.ytimg.com/vi/ABCDEFGHIJK/hqdefault.jpg"
    check_cover(video, video)
    check_cover("https://yt3.googleusercontent.com.example/art=w120-h120-l90-rj", "")
    verify_song(Catalog.parse(artist, artist_browse(song(credit, fixed))), 185)
    verify_song(Catalog.parse(playlist, playlist_browse(song(credit, fixed))), 185)
    rejected(Catalog.parse(playlist, "{\"contents\":{}}"))
    +marker : String = "{\"continuationItemRenderer\":{\"continuationEndpoint\":{\"continuationCommand\":{\"token\":\"next-token\"}}}}"
    +nested : String = "{\"continuationItemRenderer\":{\"continuationEndpoint\":{\"commandExecutorCommand\":{\"commands\":[{}, {\"continuationCommand\":{\"request\":\"CONTINUATION_REQUEST_TYPE_BROWSE\",\"token\":\"next-token\"}}]}}}}"
    +next : Catalog.Request = Catalog.ContinuePlaylist{Catalog.Continuation{"first-token"}}
    continued(Catalog.parse(playlist, playlist_browse(song(credit, fixed) ++ "," ++ marker)))
    +artist_songs : Catalog.Request = Catalog.BrowsePlaylist{Catalog.PlaylistId{"VLOLAK5uy_artist_fixture"}, "ggMCCAI%3D"}
    continued(Catalog.parse(artist_songs, single_column_playlist(song(credit, fixed) ++ "," ++ marker)))
    rejected(Catalog.parse(artist_songs, single_column_playlist("{\"continuationItemRenderer\":{}}")))
    continued(Catalog.parse(next, continuation_reply(song(credit, fixed) ++ "," ++ nested)))
    verify_song(Catalog.parse(next, continuation_reply(song(credit, fixed))), 185)
    rejected(Catalog.parse(next, "{\"onResponseReceivedActions\":[]}"))
    rejected(Catalog.parse(next, continuation_reply("{\"continuationItemRenderer\":{}}")))

    verify_artist(Catalog.parse(Catalog.SearchArtists{"test"}, search(entity("UCabcdefghijklmnopqrstuv", "ARTIST"))))
    verify_playlist(Catalog.parse(Catalog.SearchPlaylists{"test"}, search(entity("VLPLexample", "PLAYLIST"))))
    empty(Catalog.parse(Catalog.SearchArtists{"test"}, search(entity("VLPLexample", "ARTIST"))))
    empty(Catalog.parse(Catalog.SearchPlaylists{"test"}, search(entity("VLPLexample", "ALBUM"))))
    expect(Catalog.needs_ipv4_retry(Catalog.Ipv6{}, Catalog.Rows{[]}), "An empty IPv6 search result did not request an IPv4 retry.")
    expect(Bool.not(Catalog.needs_ipv4_retry(Catalog.Ipv4{}, Catalog.Rows{[]})), "An empty IPv4 result retried the same family.")
    expect(Bool.not(Catalog.needs_ipv4_retry(Catalog.Ipv6{}, Catalog.RowsOverIpv4{[]})), "A completed IPv4 retry was repeated.")
    expect(Bool.not(Catalog.needs_ipv4_retry(Catalog.Ipv6{}, Catalog.Rows{[Catalog.Song{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "Title", "Artist", None{}, None{}, None{}}}]})), "A non-empty IPv6 result requested an unnecessary retry.")
    probe_policy()
    expect(String.eq(Duration.format(3723), "1:02:03"), "Hour duration was reformatted incorrectly.")
    +track : Catalog.Entry = Catalog.Song{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "лето界", "A", None{}, Some{"LP"}, Some{185}}}
    +prefix : String = " лето " ++ " " ++ "A  " ++ " "
    +length : String = "      3:05 "
    +columns : String = prefix ++ "LP  " ++ length
    expect(String.eq(View.entry_cells(28n, track, False{}, True{}, []), " ◎" ++ columns), "Selected track columns lost padding or cell alignment.")
    expect(String.eq(View.entry_cells(28n, track, False{}, False{}, []), " ◎" ++ prefix ++ Terminal.csi("90m") ++ "LP  " ++ Terminal.csi("37m") ++ length), "Album did not use grey or leaked color into the duration.")
    expect(String.eq(View.entry_cells(28n, track, View.entry_is_playing(track, Some{Music.TrackId{"ABCDEFGHIJK"}}), False{}, []), " ▶" ++ columns), "Active track marker or uniform text color changed.")
    expect(Bool.not(View.entry_is_playing(track, Some{Music.TrackId{"LMNOPQRSTUV"}})), "An unrelated track gained the active marker.")
    expect(String.eq(View.entry_cells(8n, Catalog.Playlist{Catalog.PlaylistId{"VLPLexample"}, "List", "", None{}}, False{}, False{}, []), " ≅ List "), "Playlist icon was missing.")
    +long : String = View.track_cells(28n, False{}, False{}, True{}, "Title", "Artist", None{}, Some{4294967295}, True{})
    expect(Nat.is_eq(Frame.width(long), 28n) && String.ends_with(long, "1193046:28:15 "), "A long clock overflowed its row or showed a different time.")
    +unknown : String = View.track_cells(28n, False{}, False{}, True{}, "лето界", "A", None{}, None{}, True{})
    expect(String.eq(unknown, " ◎ лето  A" ++ String.repeat(" ", 18n)), "Unknown album or duration shifted the other columns.")
    IO.print("Typed catalog tests passed.")
