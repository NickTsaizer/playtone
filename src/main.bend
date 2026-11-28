import Base
import ./audio.bend as Sink
import ./catalog.bend as Catalog
import ./catalog_io.bend as CatalogIO
import ./decoder.bend as Decoder
import ./errors.bend as Errors
import ./music_player.bend as MusicPlayer
import ./played_cache.bend as Cache
import ./playback.bend as Playback
import ./safe_text.bend as Text
import ./terminal.bend as Terminal
import ./terminal_io.bend as TerminalIO
import ./tone.bend as Tone
import ./tty_probe.bend as Probe
import ./tui.bend as Tui
import ./ytmusic.bend as Music

type Source is Data:
  TestTone{}
  MusicTrack{id: Music.TrackId}
  LocalFile{path: String}

type Inbox is Data:
  Play{source: Source}
  BadTrack{}
  SearchQuery{query: String}
  SearchReport{generation: Nat, result: Catalog.Search}
  Stop{}
  Help{}
  Quit{}
  Unknown{}
  InputFault{code: U32, cause: String}
  AudioReport{generation: Nat, title: String, report: Playback.Report}

type Screen is Type:
  Live{output: File, playback: Playback.State, cancel: Maybe<&2, Chan(Unit)>}
  Exited{}

type Loop is Type:
  Loop{screen: Screen, lookup: Catalog.Lookup}

def publish(bus: Chan(Inbox), event: Inbox) -> IO(Unit):
  do IO<Unit>:
    Result<&1, &1, Inbox, Unit> <- Chan.send(Inbox, bus, event)
    return Unit{}

def music_command(id: Maybe<&2, Music.TrackId>) -> Inbox:
  match id:
    case Some{value}:
      Play{MusicTrack{value}}
    case None{}:
      BadTrack{}

def catalog_command(stop: Bool, search: Bool, command: String) -> Inbox:
  match stop search:
    case True{} _:
      Stop{}
    case _ True{}:
      SearchQuery{String.trim(String.drop(command, 7n))}
    case _ _:
      Unknown{}

def classify_command(play: Bool, help: Bool, quit: Bool, track: Bool, +command: String) -> Inbox:
  match play help quit track:
    case True{} _ _ _:
      Play{TestTone{}}
    case _ True{} _ _:
      Help{}
    case _ _ True{} _:
      Quit{}
    case _ _ _ True{}:
      music_command(Music.track_id(String.trim(String.drop(command, 5n))))
    case _ _ _ _:
      catalog_command(String.eq(command, "stop"), String.starts_with(command, "search "), command)

def classify_line(ended: Bool, complete: Bool, +command: String) -> Inbox:
  match ended complete:
    case True{} _:
      Quit{}
    case False{} False{}:
      InputFault{2, "Input line is too long or was not terminated with a newline."}
    case False{} True{}:
      classify_command(String.eq(command, "play"), String.eq(command, "help"), String.eq(command, "quit"), String.starts_with(command, "play "), command)

def read_event(result: Result<&1, &1, U32 & String, String>) -> Inbox:
  match result:
    case Fail{(code, cause)}:
      InputFault{code, cause}
    case Done{+text}:
      classify_line(String.is_empty(text), String.ends_with(text, "\n"), String.trim(text))

def keep_reading(event: Inbox) -> Bool:
  match event:
    case Quit{}:
      False{}
    case InputFault{_, _}:
      False{}
    case _:
      True{}

def input_next(sent: Result<&1, &1, Inbox, Unit>, reading: Bool, file: File) -> IO(Maybe<File>):
  match sent reading:
    case Done{_} True{}:
      IO.pure(Maybe<File>, Some{file})
    case _ _:
      do IO<Maybe<File>>:
        File.close(file)
        return None{}

def input_publish(pair: File & Result<&1, &1, U32 & String, String>, bus: Chan(Inbox)) -> IO(Maybe<File>):
  (file, result) = pair
  +event = read_event(result)
  do IO<Maybe<File>>:
    sent : Result<&1, &1, Inbox, Unit> <- Chan.send(Inbox, bus, event)
    input_next(sent, keep_reading(event), file)

def prefix_line(prefix: String, result: Result<&1, &1, U32 & String, String>) -> Result<&1, &1, U32 & String, String>:
  match result:
    case Done{line}:
      Done{prefix ++ line}
    case Fail{error}:
      Fail{error}

def input_prefixed(pair: File & Result<&1, &1, U32 & String, String>, prefix: String, bus: Chan(Inbox)) -> IO(Maybe<File>):
  (file, result) = pair
  input_publish((file, prefix_line(prefix, result)), bus)

def input_read(file: File, prefix: String, bus: Chan(Inbox)) -> IO(Maybe<File>):
  do IO<Maybe<File>>:
    pair : File & Result<&1, &1, U32 & String, String> <- File.read_line(file, 1024)
    input_prefixed(pair, prefix, bus)

def input_line(file: File, prefix: String, rest: List<&2, String>, bus: Chan(Inbox)) -> IO(Maybe<File>):
  match rest:
    case Nil{}:
      input_read(file, prefix, bus)
    case _:
      input_publish((file, Done{prefix ++ "\n"}), bus)

def input_loop(fuel: Nat, input: Maybe<File>, lines: List<&2, String>, +bus: Chan(Inbox)) -> IO(Unit):
  match fuel input lines:
    case _ None{} _:
      IO.pure(Unit, Unit{})
    case 0n Some{file} _:
      do IO<Unit>:
        File.close(file)
        publish(bus, InputFault{2, "Prototype input limit reached."})
    case 1n+next Some{file} Nil{}:
      do IO<Unit>:
        input : Maybe<File> <- input_read(file, "", bus)
        input_loop(next, input, [], bus)
    case 1n+next Some{file} prefix <> +rest:
      do IO<Unit>:
        input : Maybe<File> <- input_line(file, prefix, rest, bus)
        input_loop(next, input, rest, bus)

def open_tone(result: Result<&1, &1, U32 & String, Audio>, +generation: Nat, cancel: Chan(Unit), +bus: Chan(Inbox)) -> IO(Unit):
  match result:
    case Fail{(_, +cause)}:
      do IO<Unit>:
        Errors.write_error_log("test tone", cause)
        publish(bus, AudioReport{generation, "test tone", Playback.Fault{cause}})
    case Done{audio}:
      do IO<Unit>:
        publish(bus, AudioReport{generation, "test tone", Playback.Loaded{}})
        +report : Playback.Report <- Tone.play(audio, cancel)
        Errors.playback_fault("test tone", report)
        publish(bus, AudioReport{generation, "test tone", report})

def run_tone(generation: Nat, cancel: Chan(Unit), bus: Chan(Inbox)) -> IO(Unit):
  do IO<Unit>:
    result : Result<&1, &1, U32 & String, Audio> <- Audio.open(Sink.rate())
    open_tone(result, generation, cancel, bus)

def source_title(source: Source) -> String:
  match source:
    case TestTone{}:
      "test tone"
    case MusicTrack{_}:
      "YouTube Music track"
    case LocalFile{_}:
      "local audio"

def stream(source: Source, cancel: Chan(Unit), reports: Chan(Playback.Report)) -> IO(Playback.Report):
  match source:
    case MusicTrack{id}:
      MusicPlayer.play_id(id, Playback.Port{cancel, None{}, reports})
    case LocalFile{path}:
      do IO<Playback.Report>:
        +report : Playback.Report <- Decoder.play(Decoder.Local{path, 0}, Playback.Settings{False{}, 100}, Playback.Port{cancel, None{}, reports})
        Errors.playback_fault("local audio", report)
        return report
    case TestTone{}:
      IO.pure(Playback.Report, Playback.Fault{"Test tone has no media decoder."})

def stream_reports(source: Source, cancel: Chan(Unit), +reports: Chan(Playback.Report)) -> IO(Unit):
  do IO<Unit>:
    final : Playback.Report <- stream(source, cancel, reports)
    Result<&1, &1, Playback.Report, Unit> <- Chan.send(Playback.Report, reports, final)
    Chan.close(Playback.Report, reports)

def forward(fuel: Nat, report: Maybe<Playback.Report>, +reports: Chan(Playback.Report), +generation: Nat, +title: String, +bus: Chan(Inbox)) -> IO(Unit):
  match fuel report:
    case 1n+next Some{Playback.Loaded{}}:
      do IO<Unit>:
        publish(bus, AudioReport{generation, title, Playback.Loaded{}})
        item : Maybe<Playback.Report> <- Chan.recv(Playback.Report, reports)
        forward(next, item, reports, generation, title, bus)
    case 1n+next Some{Playback.Opened{}}:
      do IO<Unit>:
        item : Maybe<Playback.Report> <- Chan.recv(Playback.Report, reports)
        forward(next, item, reports, generation, title, bus)
    case 1n+next Some{Playback.Progress{_}}:
      do IO<Unit>:
        item : Maybe<Playback.Report> <- Chan.recv(Playback.Report, reports)
        forward(next, item, reports, generation, title, bus)
    case 1n+next Some{Playback.Warning{cause}}:
      do IO<Unit>:
        IO.print_err(Text.sanitize(cause))
        item : Maybe<Playback.Report> <- Chan.recv(Playback.Report, reports)
        forward(next, item, reports, generation, title, bus)
    case _ Some{result}:
      publish(bus, AudioReport{generation, title, result})
    case _ None{}:
      IO.pure(Unit, Unit{})

def run_source(+source: Source, generation: Nat, cancel: Chan(Unit), bus: Chan(Inbox)) -> IO(Unit):
  match source:
    case TestTone{}:
      run_tone(generation, cancel, bus)
    case media:
      do IO<Unit>:
        +reports : Chan(Playback.Report) <- Chan.new(Playback.Report, 2)
        IO.spawn(Unit, stream_reports(media, cancel, reports))
        first : Maybe<Playback.Report> <- Chan.recv(Playback.Report, reports)
        forward(30000n, first, reports, generation, source_title(media), bus)

def close_cancel(cancel: Maybe<&2, Chan(Unit)>) -> IO(Unit):
  match cancel:
    case Some{signal}:
      Chan.close(Unit, signal)
    case None{}:
      IO.pure(Unit, Unit{})

def close_session(output: File, cancel: Maybe<&2, Chan(Unit)>, bus: Chan(Inbox)) -> IO(Unit):
  do IO<Unit>:
    close_cancel(cancel)
    Chan.close(Inbox, bus)
    File.close(output)

def status(output: File, state: Playback.State, cancel: Maybe<&2, Chan(Unit)>, text: String) -> IO(Screen):
  do IO<Screen>:
    file : File <- TerminalIO.write(output, text)
    return Live{file, state, cancel}

def start_source(state: Playback.State, +source: Source, output: File, bus: Chan(Inbox)) -> IO(Screen):
  match state:
    case Playback.State{+generation, phase}:
      do IO<Screen>:
        file : File <- TerminalIO.write(output, "Sound: loading " ++ source_title(source) ++ ".\n")
        +cancel : Chan(Unit) <- Chan.new(Unit, 1)
        IO.spawn(Unit, run_source(source, generation, cancel, bus))
        return Live{file, Playback.State{generation, phase}, Some{cancel}}

def on_play(state: Playback.State, cancel: Maybe<&2, Chan(Unit)>, source: Source, output: File, bus: Chan(Inbox)) -> IO(Screen):
  match cancel:
    case Some{signal}:
      status(output, state, Some{signal}, "Sound: playback is already active.\n")
    case None{}:
      start_source(Playback.step(state, Playback.Load{}), source, output, bus)

def after_finish(once: Bool, failure: Maybe<&2, String>, state: Playback.State, output: File, bus: Chan(Inbox)) -> IO(Screen):
  match once failure:
    case True{} Some{cause}:
      do IO<Screen>:
        close_session(output, None{}, bus)
        IO.die(Screen, 1, "Sound: " ++ Text.sanitize(cause))
    case True{} None{}:
      do IO<Screen>:
        file : File <- TerminalIO.write(output, "Sound: finished.\n")
        close_session(file, None{}, bus)
        return Exited{}
    case False{} Some{cause}:
      status(output, state, None{}, "Sound: " ++ Text.sanitize(cause) ++ "\n")
    case False{} None{}:
      status(output, state, None{}, "Sound: finished.\n")

def on_report(state: Playback.State, title: String, output: File, cancel: Maybe<&2, Chan(Unit)>, once: Bool, bus: Chan(Inbox)) -> IO(Screen):
  match state:
    case Playback.State{generation, Playback.Failed{+cause}}:
      do IO<Screen>:
        close_cancel(cancel)
        after_finish(once, Some{cause}, Playback.State{generation, Playback.Failed{cause}}, output, bus)
    case Playback.State{generation, Playback.Idle{}}:
      do IO<Screen>:
        close_cancel(cancel)
        after_finish(once, None{}, Playback.State{generation, Playback.Idle{}}, output, bus)
    case Playback.State{generation, Playback.Playing{}}:
      status(output, Playback.State{generation, Playback.Playing{}}, cancel, "Sound: playing " ++ title ++ ".\n")
    case unchanged:
      IO.pure(Screen, Live{output, unchanged, cancel})

def on_stop(state: Playback.State, cancel: Maybe<&2, Chan(Unit)>, output: File) -> IO(Screen):
  match state cancel:
    case Playback.State{generation, Playback.Idle{}} pending:
      status(output, Playback.State{generation, Playback.Idle{}}, pending, "Sound: nothing to stop.\n")
    case current Some{+signal}:
      do IO<Screen>:
        Chan.close(Unit, signal)
        status(output, Playback.step(current, Playback.Stop{}), Some{signal}, "Sound: stopping.\n")
    case current None{}:
      status(output, current, None{}, "Sound: nothing to stop.\n")

def route_audio(target: Playback.ReportTarget, state: Playback.State, received: Nat, title: String, report: Playback.Report, output: File, cancel: Maybe<&2, Chan(Unit)>, once: Bool, bus: Chan(Inbox)) -> IO(Screen):
  match target cancel:
    case Playback.Current{} active:
      on_report(Playback.step(state, Playback.Reported{received, report}), title, output, active, once, bus)
    case Playback.StoppedWorker{} Some{_}:
      status(output, state, None{}, "Sound: stopped.\n")
    case _ active:
      IO.pure(Screen, Live{output, state, active})

def handle(event: Maybe<Inbox>, +state: Playback.State, output: File, cancel: Maybe<&2, Chan(Unit)>, once: Bool, bus: Chan(Inbox)) -> IO(Screen):
  match event:
    case Some{Play{source}}:
      on_play(state, cancel, source, output, bus)
    case Some{BadTrack{}}:
      status(output, state, cancel, "Sound: expected an 11-character YouTube Music track ID.\n")
    case Some{Stop{}}:
      on_stop(state, cancel, output)
    case Some{Help{}}:
      status(output, state, cancel, "Commands: search QUERY, play TRACK_ID, stop, play, help, quit.\n")
    case Some{Unknown{}}:
      status(output, state, cancel, "Unknown command. Type help.\n")
    case Some{AudioReport{+generation, title, +report}}:
      route_audio(Playback.report_target(state, generation, report), state, generation, title, report, output, cancel, once, bus)
    case Some{InputFault{code, cause}}:
      do IO<Screen>:
        close_session(output, cancel, bus)
        Errors.die(Screen, "line input", code, "Terminal input: " ++ cause)
    case _:
      do IO<Screen>:
        close_session(output, cancel, bus)
        return Exited{}

def cover_text(cover: Maybe<&2, String>) -> String:
  match cover:
    case Some{url}:
      "\n  Cover: " ++ Text.sanitize(url)
    case None{}:
      ""

def track_line(track: Music.Track) -> String:
  match track:
    case Music.Track{Music.TrackId{id}, title, artist, cover, _, _}:
      id ++ "  " ++ Text.sanitize(String.take(title, 160n)) ++ " / " ++ Text.sanitize(String.take(artist, 160n)) ++ cover_text(cover) ++ "\n"

def track_lines(items: List<&2, Catalog.Entry>) -> String:
  match items:
    case Nil{}:
      ""
    case Catalog.Song{track} <> tail:
      track_line(track) ++ track_lines(tail)
    case _ <> tail:
      track_lines(tail)

def songs_text(items: List<&2, Catalog.Entry>) -> String:
  match items:
    case Nil{}:
      "Search: no songs found.\n"
    case other:
      track_lines(other)

def search_lines(result: Catalog.Search) -> String:
  match result:
    case Catalog.SearchFailed{message}:
      "Search: " ++ Text.sanitize(message) ++ "\n"
    case Catalog.RowsOverIpv4{tracks}:
      "Search: IPv6 connection failed; retried over IPv4.\n" ++ songs_text(tracks)
    case Catalog.Rows{tracks}:
      songs_text(tracks)
    case Catalog.PlaylistRows{_, _, _}:
      "Search: unexpected playlist response.\n"

def run_search(query: String, generation: Nat, family: Catalog.AddressFamily, bus: Chan(Inbox)) -> IO(Unit):
  do IO<Unit>:
    result : Catalog.Search <- CatalogIO.search(query, family)
    publish(bus, SearchReport{generation, result})

def present_search(result: Maybe<&2, Catalog.Search>, lookup: Catalog.Lookup, received: Nat, state: Playback.State, output: File, cancel: Maybe<&2, Chan(Unit)>) -> IO(Loop):
  match result:
    case Some{value}:
      do IO<Loop>:
        view : Screen <- status(output, state, cancel, search_lines(value))
        return Loop{view, Catalog.IdleSearch{received}}
    case None{}:
      IO.pure(Loop, Loop{Live{output, state, cancel}, lookup})

def launch_search(ticket: Maybe<&2, Nat>, lookup: Catalog.Lookup, query: String, state: Playback.State, output: File, cancel: Maybe<&2, Chan(Unit)>, family: Catalog.AddressFamily, bus: Chan(Inbox)) -> IO(Loop):
  match ticket:
    case Some{+generation}:
      do IO<Loop>:
        view : Screen <- status(output, state, cancel, "Search: looking up songs.\n")
        IO.spawn(Unit, run_search(query, generation, family, bus))
        return Loop{view, Catalog.PendingSearch{generation}}
    case None{}:
      do IO<Loop>:
        view : Screen <- status(output, state, cancel, "Search: a lookup is already running.\n")
        return Loop{view, lookup}

def dispatch(event: Maybe<Inbox>, +lookup: Catalog.Lookup, state: Playback.State, output: File, cancel: Maybe<&2, Chan(Unit)>, once: Bool, family: Catalog.AddressFamily, bus: Chan(Inbox)) -> IO(Loop):
  match event:
    case Some{SearchQuery{query}}:
      launch_search(Catalog.claim(lookup), lookup, query, state, output, cancel, family, bus)
    case Some{SearchReport{+received, result}}:
      present_search(Catalog.receive(lookup, received, result), lookup, received, state, output, cancel)
    case other:
      do IO<Loop>:
        view : Screen <- handle(other, state, output, cancel, once, bus)
        return Loop{view, lookup}

def session_loop(fuel: Nat, loop: Loop, +once: Bool, +family: Catalog.AddressFamily, +bus: Chan(Inbox)) -> IO(Unit):
  match fuel loop:
    case _ Loop{Exited{}, _}:
      IO.pure(Unit, Unit{})
    case 0n Loop{Live{output, _, cancel}, _}:
      do IO<Unit>:
        close_session(output, cancel, bus)
        Errors.die(Unit, "line session", 2, "Prototype event limit reached.")
    case 1n+next Loop{Live{output, state, cancel}, lookup}:
      do IO<Unit>:
        event : Maybe<Inbox> <- Chan.recv(Inbox, bus)
        view : Loop <- dispatch(event, lookup, state, output, cancel, once, family, bus)
        session_loop(next, view, once, family, bus)

def start_interactive(result: Probe.Probe, mode: Terminal.Mode, bus: Chan(Inbox)) -> IO(Screen):
  match result:
    case Probe.Probed{input, output, palette, default_bg, typed}:
      do IO<Screen>:
        file : File <- TerminalIO.write(output, Terminal.splash(mode, palette, default_bg))
        IO.spawn(Unit, input_loop(4096n, Some{input}, String.lines(typed), bus))
        return Live{file, Playback.State{0n, Playback.Idle{}}, None{}}

def start(source: Maybe<&2, Source>, +mode: Terminal.Mode, output: File, +bus: Chan(Inbox)) -> IO(Screen):
  match source:
    case Some{value}:
      on_play(Playback.State{0n, Playback.Idle{}}, None{}, value, output, bus)
    case None{}:
      do IO<Screen>:
        input : File <- TerminalIO.open_stream("/dev/stdin", "r", "input")
        result : Probe.Probe <- Probe.run(mode, input, output)
        start_interactive(result, mode, bus)

def one_shot(source: Maybe<&2, Source>) -> Bool:
  match source:
    case Some{_}:
      True{}
    case None{}:
      False{}

def startup_family(once: Bool) -> IO(Catalog.AddressFamily):
  match once:
    case True{}:
      IO.pure(Catalog.AddressFamily, Catalog.Ipv4{})
    case False{}:
      Catalog.probe_ipv6()

def run(+source: Maybe<&2, Source>, mode: Terminal.Mode) -> IO(Unit):
  do IO<Unit>:
    output : File <- TerminalIO.open_stream("/dev/stdout", "a", "output")
    +bus : Chan(Inbox) <- Chan.new(Inbox, 16)
    +once : Bool = one_shot(source)
    family : Catalog.AddressFamily <- startup_family(once)
    screen : Screen <- start(source, mode, output, bus)
    session_loop(16384n, Loop{screen, Catalog.IdleSearch{0n}}, once, family, bus)

def usage() -> String:
  "Usage: playtone [--plain | --ansi | --truecolor | --tone | --play-id TRACK_ID | --play-file FILE | --search QUERY | --help]\nWith no arguments, open fullscreen."

def invalid_options() -> IO(Unit):
  do IO<Unit>:
    Errors.write_error_log("arguments", "Invalid command-line arguments.")
    IO.die(Unit, 2, usage())

def run_option(arg: String) -> IO(Unit):
  match arg:
    case "--tone":
      run(Some{TestTone{}}, Terminal.Plain{})
    case "--ansi":
      run(None{}, Terminal.Ansi{})
    case "--truecolor":
      run(None{}, Terminal.Truecolor{})
    case "--plain":
      run(None{}, Terminal.Plain{})
    case "--help":
      IO.print(usage())
    case _:
      invalid_options()

def play_id(id: Maybe<&2, Music.TrackId>) -> IO(Unit):
  match id:
    case Some{value}:
      run(Some{MusicTrack{value}}, Terminal.Plain{})
    case None{}:
      Errors.die(Unit, "arguments", 2, "Expected an 11-character YouTube Music track ID.")

def print_search(result: Catalog.Search) -> IO(Unit):
  match result:
    case Catalog.SearchFailed{cause}:
      IO.die(Unit, 1, "Search: " ++ Text.sanitize(cause))
    case songs:
      IO.print(search_lines(songs))

def search_once(query: String) -> IO(Unit):
  do IO<Unit>:
    family : Catalog.AddressFamily <- Catalog.probe_ipv6()
    result : Catalog.Search <- CatalogIO.search(String.trim(query), family)
    print_search(result)

def with_argument(id: Bool, file: Bool, search: Bool, value: String) -> IO(Unit):
  match id file search:
    case True{} _ _:
      play_id(Music.track_id(value))
    case _ True{} _:
      run(Some{LocalFile{value}}, Terminal.Plain{})
    case _ _ True{}:
      search_once(value)
    case _ _ _:
      invalid_options()

def options(args: List<String>) -> IO(Unit):
  match args:
    case _ <> Nil{}:
      Tui.run()
    case _ <> arg <> Nil{}:
      run_option(arg)
    case _ <> +arg <> value <> Nil{}:
      with_argument(String.eq(arg, "--play-id"), String.eq(arg, "--play-file"), String.eq(arg, "--search"), value)
    case _:
      invalid_options()

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    Cache.prepare()
    options(args)
    Decoder.stop_fills()
