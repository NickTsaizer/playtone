import Base
import ../application/cache_ports.bend as Ports
import ../audio.bend as Sink
import ../decoder.bend as Decoder
import ../json.bend as Json
import ../library.bend as Library
import ../listened.bend as Listened
import ../played_cache.bend as Cache
import ../ytmusic.bend as Music
import ./stored_track.bend as StoredTrack

def tracks() -> Data:
  Result<&2, &2, Ports.Failure, List<&2, Music.Track>>

def prepend(track: Maybe<&2, Music.Track>, rest: tracks()) -> tracks():
  match track rest:
    case Some{item} Done{items}:
      Done{item <> items}
    case Some{_} Fail{failure}:
      Fail{failure}
    case None{} _:
      Fail{Ports.StorageFailed{"Invalid Recently Played metadata."}}

def parse_row(line: String) -> Maybe<&2, Music.Track>:
  do Maybe<&2, Music.Track>:
    node : Json.Value <- Json.parse(line)
    StoredTrack.decode(node)

def parse_rows(lines: List<&2, String>) -> tracks():
  match lines:
    case Nil{}:
      Done{[]}
    case line <> rest:
      prepend(parse_row(line), parse_rows(rest))

def history(rows: tracks()) -> Ports.Reply():
  match rows:
    case Done{items}:
      Done{Ports.Played{items}}
    case Fail{failure}:
      Fail{failure}

def result(action: Decoder.CacheAction, native: Result<&1, &1, U32 & String, Decoder.CacheValue>) -> Ports.Reply():
  match action native:
    case _ Fail{(_, cause)}:
      Fail{Ports.StorageFailed{cause}}
    case Decoder.FindCached{_} Done{Decoder.CacheText{""}}:
      Done{Ports.Miss{}}
    case Decoder.FindCached{_} Done{Decoder.CacheText{path}}:
      Done{Ports.Hit{path}}
    case Decoder.SavePlayed{_, _} Done{Decoder.CacheText{_}}:
      Done{Ports.DidRecord{}}
    case Decoder.ScanCache{0} Done{Decoder.CacheText{""}}:
      Done{Ports.Played{[]}}
    case Decoder.ScanCache{0} Done{Decoder.CacheText{text}}:
      history(parse_rows(String.lines(String.trim_end(text))))
    case Decoder.ScanCache{_} Done{Decoder.CacheText{_}}:
      Done{Ports.Prepared{}}
    case Decoder.CacheProgress{_} Done{Decoder.CacheFrames{frames}}:
      Done{Ports.BufferedFrames{frames}}
    case Decoder.DecodeCached{_, _, _, _, _} Done{Decoder.CacheText{_}}:
      Done{Ports.DidFill{}}
    case Decoder.DecodeCached{_, _, _, _, _} Done{Decoder.CacheBusy{}}:
      Done{Ports.FillBusy{}}
    case Decoder.DecodeCached{_, _, _, _, _} Done{Decoder.CacheCancelled{}}:
      Done{Ports.FillCancelled{}}
    case _ _:
      Fail{Ports.StorageFailed{"Unexpected native cache result."}}

def disk(dir: String, +action: Decoder.CacheAction) -> IO(Ports.Reply()):
  do IO<Ports.Reply()>:
    native : Result<&1, &1, U32 & String, Decoder.CacheValue> <- Decoder.cache_disk(dir, Sink.rate(), action)
    return result(action, native)

def on_disk(dir: String, action: Decoder.CacheAction, made: Result<&2, &2, String, String>) -> IO(Ports.Reply()):
  match made:
    case Done{_}:
      disk(dir, action)
    case Fail{cause}:
      IO.pure(Ports.Reply(), Fail{Ports.StorageFailed{cause}})

def write_cache(+dir: String, action: Decoder.CacheAction) -> IO(Ports.Reply()):
  do IO<Ports.Reply()>:
    made : Result<&2, &2, String, String> <- Cache.ensure(dir)
    on_disk(dir, action, made)

def cover_of(+track: Music.Track) -> String:
  match track:
    case Music.Track{_, _, _, cover, _, _}:
      Maybe.default(&2, String, cover, "")

def at(root: Result<&2, &2, String, String>, command: Ports.Command) -> IO(Ports.Reply()):
  match root command:
    case Fail{cause} _:
      IO.pure(Ports.Reply(), Fail{Ports.Unavailable{cause}})
    case Done{dir} Ports.Find{Music.TrackId{id}}:
      disk(dir, Decoder.FindCached{id})
    case Done{dir} Ports.Record{Music.Track{Music.TrackId{+id}, title, artist, cover, album, duration}}:
      write_cache(dir, Decoder.SavePlayed{id, StoredTrack.encode(Library.clean_track(Music.Track{Music.TrackId{id}, title, artist, cover, album, duration}))})
    case Done{dir} Ports.Fill{Music.Track{Music.TrackId{+id}, title, artist, cover, album, duration}, Music.Source{url, agent, _}}:
      +track : Music.Track = Music.Track{Music.TrackId{id}, title, artist, cover, album, duration}
      write_cache(dir, Decoder.DecodeCached{id, url, agent, cover_of(track), StoredTrack.encode(Library.clean_track(track))})
    case Done{dir} Ports.Buffered{Music.TrackId{id}}:
      disk(dir, Decoder.CacheProgress{id})
    case Done{dir} Ports.Recent{}:
      disk(dir, Decoder.ScanCache{0})
    case Done{dir} Ports.Prepare{}:
      disk(dir, Decoder.ScanCache{Listened.retention()})
    case _ _:
      IO.pure(Ports.Reply(), Fail{Ports.StorageFailed{"Unexpected cache command for a directory."}})

def execute(command: Ports.Command) -> IO(Ports.Reply()):
  match command:
    case Ports.Shutdown{}:
      do IO<Ports.Reply()>:
        Decoder.stop_fills()
        return Done{Ports.Closed{}}
    case work:
      do IO<Ports.Reply()>:
        root : Result<&2, &2, String, String> <- Cache.directory()
        at(root, work)
