import Base
import ../src/application/audio_ports.bend as Ports
import ../src/application/cache_ports.bend as CachePorts
import ../src/listened.bend as Listened
import ../src/music_player.bend as MusicPlayer
import ../src/playback.bend as Playback
import ../src/ytmusic.bend as Music

def url() -> String:
  "test://injected-audio"

def agent() -> String:
  "Injected resolver"

def fake_resolve(id: Music.TrackId, cancel: Chan(Unit)) -> IO(Ports.Resolution()):
  match id:
    case Music.TrackId{value}:
      IO.pure(Ports.Resolution(), Bool.pick(Ports.Resolution(), String.eq(value, "LMNOPQRSTUV"),
        Fail{"Unexpected resolution: a hit must not use the resolver."}, Done{Music.Source{url(), agent(), 0}}))

def qualify(valid: Bool, +port: Playback.Port) -> IO(Playback.Report):
  match valid:
    case True{}:
      do IO<Playback.Report>:
        Ports.publish(port, Playback.Loaded{})
        Ports.publish(port, Playback.Progress{Listened.limit(), Listened.limit()})
        return Playback.Ended{}
    case False{}:
      IO.pure(Playback.Report, Playback.Fault{"Injected ports received unexpected decoder input or settings."})

def fake_decode(input: Ports.Input, settings: Playback.Settings, port: Playback.Port) -> IO(Playback.Report):
  match input settings:
    case Ports.Local{path, 7} Playback.Settings{False{}, 45}:
      qualify(String.eq(path, "/virtual/cache.wav"), port)
    case Ports.Remote{source, header, 7} Playback.Settings{False{}, 45}:
      qualify(String.eq(source, url()) && String.eq(header, agent()), port)
    case _ _:
      qualify(False{}, port)

def found(+id: String) -> CachePorts.Reply():
  Bool.pick(CachePorts.Reply(), String.eq(id, "ABCDEFGHIJK"), Done{CachePorts.Miss{}},
    Bool.pick(CachePorts.Reply(), String.eq(id, "LMNOPQRSTUV"), Done{CachePorts.Hit{"/virtual/cache.wav"}},
      Bool.pick(CachePorts.Reply(), String.eq(id, "OPQRSTUVWXY"), Fail{CachePorts.Unavailable{"no directory"}},
        Fail{CachePorts.StorageFailed{"corrupt entry"}})))

def unexpected() -> IO(CachePorts.Reply()):
  IO.die(CachePorts.Reply(), 1, "Unexpected repository command or payload.")

def selected_record(miss: Bool, hit: Bool, corrupt: Bool) -> IO(CachePorts.Reply()):
  match miss hit corrupt:
    case True{} _ _:
      IO.pure(CachePorts.Reply(), Done{CachePorts.DidRecord{}})
    case _ True{} _:
      IO.pure(CachePorts.Reply(), Fail{CachePorts.StorageFailed{"hit history refresh"}})
    case _ _ True{}:
      IO.pure(CachePorts.Reply(), Fail{CachePorts.StorageFailed{"could not record"}})
    case _ _ _:
      unexpected()

def record(valid: Bool, +id: String) -> IO(CachePorts.Reply()):
  match valid:
    case False{}:
      unexpected()
    case True{}:
      selected_record(String.eq(id, "ABCDEFGHIJK"), String.eq(id, "LMNOPQRSTUV"), String.eq(id, "ZABCDEFGHIJ"))

def fill(valid: Bool, normal: Bool, corrupt: Bool) -> IO(CachePorts.Reply()):
  match valid normal corrupt:
    case True{} True{} _:
      IO.pure(CachePorts.Reply(), Fail{CachePorts.StorageFailed{"injected fill failure"}})
    case True{} _ True{}:
      IO.pure(CachePorts.Reply(), Done{CachePorts.DidFill{}})
    case _ _ _:
      unexpected()

def fake_cache(command: CachePorts.Command) -> IO(CachePorts.Reply()):
  match command:
    case CachePorts.Find{Music.TrackId{id}}:
      IO.pure(CachePorts.Reply(), found(id))
    case CachePorts.Record{Music.Track{Music.TrackId{id}, title, artist, None{}, None{}, None{}}}:
      record(String.eq(title, "Port test") && String.eq(artist, "Test artist"), id)
    case CachePorts.Fill{Music.Track{Music.TrackId{+id}, title, artist, None{}, None{}, None{}}, Music.Source{source, header, 0}}:
      fill(String.eq(title, "Port test") && String.eq(artist, "Test artist") && String.eq(source, url()) && String.eq(header, agent()), String.eq(id, "ABCDEFGHIJK"), String.eq(id, "ZABCDEFGHIJ"))
    case CachePorts.Buffered{Music.TrackId{id}}:
      IO.pure(CachePorts.Reply(), Bool.pick(CachePorts.Reply(), String.eq(id, "ABCDEFGHIJK"), Done{CachePorts.BufferedFrames{480000}}, Fail{CachePorts.StorageFailed{"corrupt entry"}}))
    case _:
      unexpected()

def ended(report: Playback.Report) -> IO(Unit):
  match report:
    case Playback.Ended{}:
      IO.pure(Unit, Unit{})
    case Playback.Fault{cause}:
      IO.die(Unit, 1, cause)
    case _:
      IO.die(Unit, 1, "Injected playback did not end normally.")

def same_warnings(actual: List<&2, String>, expected: List<&2, String>) -> Bool:
  match actual expected:
    case Nil{} Nil{}:
      True{}
    case value <> rest wanted <> remaining:
      String.eq(value, wanted) && same_warnings(rest, remaining)
    case _ _:
      False{}

def verdict(passed: Bool, actual: List<&2, String>) -> IO(Unit):
  match passed:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, "Missing progress or wrong cache warnings: " ++ String.join(actual, "; "))

def observation_wait(heard: U32, warnings: List<&2, String>, expected: List<&2, String>) -> U32:
  Bool.pick(U32, U32.is_eq(heard, Listened.limit()) && same_warnings(warnings, expected), 0, 1000)

def observe(fuel: Nat, +events: Chan(Playback.Report), received: Poll<&1, &1, Maybe<&1, Playback.Report>, Unit>, +heard: U32, +warnings: List<&2, String>, +expected: List<&2, String>) -> IO(Unit):
  match fuel received:
    case 1n+left Ready{Some{Playback.Warning{cause}}}:
      do IO<Unit>:
        +actual : List<&2, String> = cause <> warnings
        next : Poll<&1, &1, Maybe<&1, Playback.Report>, Unit> <- Chan.try_recv(Playback.Report, events, observation_wait(heard, actual, expected))
        observe(left, events, next, heard, actual, expected)
    case 1n+left Ready{Some{Playback.Loaded{}}}:
      do IO<Unit>:
        next : Poll<&1, &1, Maybe<&1, Playback.Report>, Unit> <- Chan.try_recv(Playback.Report, events, 1000)
        observe(left, events, next, heard, warnings, expected)
    case 1n+left Ready{Some{Playback.FillProgress{_}}}:
      do IO<Unit>:
        next : Poll<&1, &1, Maybe<&1, Playback.Report>, Unit> <- Chan.try_recv(Playback.Report, events, observation_wait(heard, warnings, expected))
        observe(left, events, next, heard, warnings, expected)
    case 1n+left Ready{Some{Playback.Progress{+frames, _}}}:
      do IO<Unit>:
        next : Poll<&1, &1, Maybe<&1, Playback.Report>, Unit> <- Chan.try_recv(Playback.Report, events, observation_wait(frames, warnings, expected))
        observe(left, events, next, frames, warnings, expected)
    case _ _:
      verdict(U32.is_eq(heard, Listened.limit()) && same_warnings(warnings, expected), warnings)

def run(id: String, +expected: List<&2, String>) -> IO(Unit):
  do IO<Unit>:
    carry : Chan(U32) <- MusicPlayer.counter()
    cancel : Chan(Unit) <- Chan.new(Unit, 1)
    +events : Chan(Playback.Report) <- Chan.new(Playback.Report, 8)
    report : Playback.Report <- MusicPlayer.play(
      ~fake_resolve,
      ~fake_decode,
      ~fake_cache,
      Music.Track{Music.TrackId{id}, "Port test", "Test artist", None{}, None{}, None{}},
      7,
      Playback.Settings{False{}, 45},
      carry,
      Playback.Port{cancel, None{}, events}
    )
    ended(report)
    first : Poll<&1, &1, Maybe<&1, Playback.Report>, Unit> <- Chan.try_recv(Playback.Report, events, 1000)
    observe(8n, events, first, 0, [], expected)
    Chan.close(Playback.Report, events)

def main() -> IO(Unit):
  do IO<Unit>:
    run("ABCDEFGHIJK", ["Played cache: injected fill failure"])
    run("LMNOPQRSTUV", ["Played cache: hit history refresh"])
    run("OPQRSTUVWXY", ["Played cache: no directory"])
    run("ZABCDEFGHIJ", ["Played cache: could not record", "Played cache: corrupt entry"])
    IO.print("Injected playback ports passed: hit, miss, record, asynchronous fill, and explicit cache failures.")
