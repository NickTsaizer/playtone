import ../src/catalog.bend as Catalog
import ../src/ytmusic.bend as Music

def radio_track(id: String, title: String, artist: String, duration: String) -> String:
  "{\"playlistPanelVideoRenderer\":{\"videoId\":\"" ++ id ++ "\",\"title\":{\"runs\":[{\"text\":\"" ++ title ++ "\"}]},\"longBylineText\":{\"runs\":[{\"text\":\"" ++ artist ++ "\"}]},\"thumbnail\":{\"thumbnails\":[{\"url\":\"https://yt3.googleusercontent.com/radio=w120-h120-l90-rj\"}]},\"lengthText\":{\"runs\":[{\"text\":\"" ++ duration ++ "\"}]}}}"

def initial(track: String) -> String:
  "{\"contents\":{\"singleColumnMusicWatchNextResultsRenderer\":{\"tabbedRenderer\":{\"watchNextTabbedResultsRenderer\":{\"tabs\":[{\"tabRenderer\":{\"content\":{\"musicQueueRenderer\":{\"content\":{\"playlistPanelRenderer\":{\"contents\":[" ++ track ++ "]}}}}}}]}}}},\"continuations\":[{\"nextRadioContinuationData\":{\"continuation\":\"radio-token-1\"}}]}"

def continued(track: String) -> String:
  "{\"continuationContents\":{\"playlistPanelContinuation\":{\"contents\":[" ++ track ++ "],\"continuations\":[{\"nextRadioContinuationData\":{\"continuation\":\"radio-token-2\"}}]}}}"

def expect(ok: Bool, message: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, message)

def check_initial(result: Catalog.Search) -> IO(Unit):
  match result:
    case Catalog.PlaylistRows{Catalog.Song{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "Track title", "Artist name", Some{_}, _, Some{185}}} <> Nil{}, Some{Catalog.Continuation{"radio-token-1"}}, "", [], []}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Initial Track Radio response was not normalized.")

def check_continued(result: Catalog.Search) -> IO(Unit):
  match result:
    case Catalog.PlaylistRows{Catalog.Song{Music.Track{Music.TrackId{"LMNOPQRSTUV"}, "Next title", "Next artist", _, _, Some{205}}} <> Nil{}, Some{Catalog.Continuation{"radio-token-2"}}, "", [], []}:
      IO.pure(Unit, Unit{})
    case _:
      IO.die(Unit, 1, "Radio continuation response was not normalized.")

def has_arg(items: List<String>, +target: String) -> Bool:
  match items:
    case item <> rest:
      String.eq(item, target) || has_arg(rest, target)
    case Nil{}:
      False{}

def main() -> IO(Unit):
  do IO<Unit>:
    +seed : Music.TrackId = Music.TrackId{"ABCDEFGHIJK"}
    +start : Catalog.Request = Catalog.StartRadio{seed}
    +continue : Catalog.Request = Catalog.ContinueRadio{seed, Catalog.Continuation{"radio-token-1"}}
    check_initial(Catalog.parse(start, initial(radio_track("ABCDEFGHIJK", "Track title", "Artist name", "3:05"))))
    check_continued(Catalog.parse(continue, continued(radio_track("LMNOPQRSTUV", "Next title", "Next artist", "3:25"))))
    expect(String.contains(Catalog.request_body(start, "1.20261130.01.00"), "\"playlistId\":\"RDAMVMABCDEFGHIJK\""), "Track Radio request did not include the seed-derived playlist ID.")
    expect(has_arg(Catalog.request_args(continue), "ctoken=radio-token-1"), "Radio continuation did not add the ctoken URL query.")
    expect(has_arg(Catalog.request_args(continue), "continuation=radio-token-1"), "Radio continuation did not add the continuation URL query.")
    IO.print("Track Radio catalog tests passed.")
