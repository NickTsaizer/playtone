import Base
import ../src/catalog.bend as Catalog
import ../src/json.bend as Json
import ../src/safe_text.bend as Text
import ../src/ytmusic.bend as Music

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, label)

def track(result: Maybe<&2, Music.TrackId>) -> IO(Unit):
  match result:
    case Some{id}:
      expect(String.eq(Music.watch_url(id), "https://music.youtube.com/watch?v=AZaz09_--Q0"), "Watch URL changed track ID.")
    case None{}:
      IO.die(Unit, 1, "Valid track ID was rejected.")

def invalid(result: Maybe<&2, Music.TrackId>) -> IO(Unit):
  match result:
    case None{}:
      IO.pure(Unit, Unit{})
    case Some{_}:
      IO.die(Unit, 1, "Invalid track ID was accepted.")

def source_ok(result: Result<&2, &2, String, Music.Source>) -> IO(Unit):
  match result:
    case Done{Music.Source{url, agent, 0}}:
      expect(String.eq(url, "https://r1.googlevideo.com/videoplayback?expire=1") && String.eq(agent, "test agent"), "Resolver did not preserve a valid HTTPS audio source.")
    case _:
      IO.die(Unit, 1, "Resolver rejected valid metadata.")

def source_invalid(result: Result<&2, &2, String, Music.Source>) -> IO(Unit):
  match result:
    case Fail{_}:
      IO.pure(Unit, Unit{})
    case Done{_}:
      IO.die(Unit, 1, "Resolver accepted invalid stream metadata.")

def json_invalid(result: Maybe<&2, Json.Value>) -> IO(Unit):
  match result:
    case None{}:
      IO.pure(Unit, Unit{})
    case Some{_}:
      IO.die(Unit, 1, "Malformed JSON was accepted.")

def song_fixture() -> String:
  "{\"contents\":{\"tabbedSearchResultsRenderer\":{\"tabs\":[{\"tabRenderer\":{\"content\":{\"sectionListRenderer\":{\"contents\":[{\"musicShelfRenderer\":{\"contents\":[" ++
  "{\"musicResponsiveListItemRenderer\":{\"playlistItemData\":{\"videoId\":\"AZaz09_--Q0\"},\"flexColumns\":[{\"musicResponsiveListItemFlexColumnRenderer\":{\"text\":{\"runs\":[{\"text\":\"Demo \\uD83D\\uDE80\"}]}}},{\"musicResponsiveListItemFlexColumnRenderer\":{\"text\":{\"runs\":[{\"text\":\"Artist\"},{\"text\":\" • \"},{\"text\":\"Album\"}]}}}],\"thumbnail\":{\"musicThumbnailRenderer\":{\"thumbnail\":{\"thumbnails\":[{\"url\":\"https://i.ytimg.com/cover.jpg\",\"width\":120},{\"url\":\"http://elsewhere.test/x\",\"width\":300}]}}}}}" ++
  "]}}]}}}}]}}}"

def search_fixture(result: Catalog.Search) -> IO(Unit):
  match result:
    case Catalog.Rows{Catalog.Song{Music.Track{Music.TrackId{id}, title, artist, Some{cover}, _, _}} <> Nil{}}:
      do IO<Unit>:
        expect(String.eq(id, "AZaz09_--Q0"), "Search changed selected track ID.")
        expect(String.eq(title, "Demo 🚀"), "JSON Unicode surrogate pair was not decoded.")
        expect(String.eq(artist, "Artist"), "Search included album name in artist credit.")
        expect(String.eq(cover, "https://i.ytimg.com/cover.jpg"), "Unapproved thumbnail replaced approved cover.")
    case Catalog.SearchFailed{cause}:
      IO.die(Unit, 1, "Search fixture: " ++ cause)
    case _:
      IO.die(Unit, 1, "Search did not yield one song with cover metadata.")

def main() -> IO(Unit):
  do IO<Unit>:
    track(Music.track_id("AZaz09_--Q0"))
    invalid(Music.track_id(""))
    invalid(Music.track_id("AZaz09\n--Q0"))
    invalid(Music.track_id("AZaz09_--Q0&"))
    source_ok(Music.source_lines(["https://r1.googlevideo.com/videoplayback?expire=1", "test agent", "0"]))
    source_invalid(Music.source_lines(["https://attacker.test/r1.googlevideo.com/videoplayback", "test agent", "0"]))
    source_invalid(Music.source_lines(["https://r1@r2.googlevideo.com/videoplayback", "test agent", "0"]))
    source_invalid(Music.source_lines(["https://r1.googlevideo.com/videoplayback", "bad\ragent", "0"]))
    source_invalid(Music.source_lines(["https://r1.googlevideo.com/videoplayback", "test agent", "invalid"]))
    json_invalid(Json.parse("[01]"))
    json_invalid(Json.parse("[1e]"))
    json_invalid(Json.parse("{\"x\":1,}"))
    json_invalid(Json.parse("\"\\uD800\""))
    search_fixture(Catalog.parse(Catalog.SearchSongs{"demo"}, song_fixture()))
    expect(String.eq(Text.sanitize("x\ny"), "x y"), "Provider text broke terminal line framing.")
    IO.print("Music tests passed.")
