import Base
import ../src/app_menu.bend as App
import ../src/color.bend as Color
import ../src/frame.bend as Frame
import ../src/graphics.bend as Graphics
import ../src/palette.bend as Palette
import ../src/terminal.bend as Terminal

# Drive the public binary through a PTY. The log is a synchronization surface,
# not a replay: each input waits for the current screen before proceeding.
type Setup is Data:
  Setup{binary: String, fixtures: String, fifo: String, log: String, tty: String, data: String}

type Workflow is Data:
  NormalRun{}
  AppMenuRun{}
  ImportAgainRun{}
  OversizedPlaylistRun{}
  PagingRun{}
  PlaylistCopyRun{}
  ColorRun{}
  KittyCoverRun{}
  SixelCoverRun{}
  EndedCoverRun{}
  RetryFaultRun{}
  RestartRun{}
  InterruptRun{}
  PlaybackRun{}
  LyricsRun{kitty: Bool}
  CancelOpenRun{}
  MouseRun{}
  MotionRun{}
  CacheExactRun{}
  CacheSeedRun{}
  CacheSkipRun{}
  CacheOfflineRun{has_cover: Bool}
  CacheRecoverRun{}
  PlaylistRecoverRun{}
  CacheQuitRun{}
  SinkFailureRun{}
  LeaseFailureRun{}

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, label)

def write_result(pair: File & Result<&1, &1, U32 & String, Unit>) -> IO(File):
  match pair:
    case (file, Done{_}):
      IO.pure(File, file)
    case (file, Fail{(code, cause)}):
      do IO<File>:
        File.close(file)
        IO.die(File, code, cause)

def send(file: File, input: String) -> IO(File):
  do IO<File>:
    pair : File & Result<&1, &1, U32 & String, Unit> <- File.write(file, input)
    write_result(pair)

def checked_read(pair: File & Result<&1, &1, U32 & String, String>) -> IO(String):
  match pair:
    case (file, result):
      do IO<String>:
        File.close(file)
        IO.try(String, IO.pure(Result<&1, &1, U32 & String, String>, result))

def read_if(opened: Result<&1, &1, U32 & String, File>) -> IO(String):
  match opened:
    case Done{file}:
      do IO<String>:
        data : File & Result<&1, &1, U32 & String, String> <- File.read(file, 262144)
        checked_read(data)
    case Fail{(2, _)}:
      IO.pure(String, "")
    case Fail{(code, cause)}:
      IO.die(String, code, cause)

def snapshot(path: String) -> IO(String):
  do IO<String>:
    opened : Result<&1, &1, U32 & String, File> <- File.open(path, "r")
    read_if(opened)

def pause_if_missing(found: Bool) -> IO(Bool):
  match found:
    case True{}:
      IO.pure(Bool, True{})
    case False{}:
      do IO<Bool>:
        IO.sleep(15)
        return False{}

def wait_log(fuel: Nat, seen: Bool, +path: String, +marker: String, +offset: Nat) -> IO(Unit):
  match fuel seen:
    case _ True{}:
      IO.pure(Unit, Unit{})
    case 0n False{}:
      do IO<Unit>:
        log : String <- snapshot(path)
        IO.die(Unit, 1, "PTY log did not contain " ++ marker ++ ": " ++ String.drop(log, 128n))
    case 1n+left False{}:
      do IO<Unit>:
        text : String <- snapshot(path)
        found : Bool <- pause_if_missing(String.contains(String.drop(text, offset), marker))
        wait_log(left, found, path, marker, offset)

def await(path: String, marker: String) -> IO(Unit):
  wait_log(150n, False{}, path, marker, 0n)

def send_and_wait(file: File, +log: String, input: String, marker: String) -> IO(File):
  do IO<File>:
    before : String <- snapshot(log)
    sent : File <- send(file, input)
    wait_log(150n, False{}, log, marker, String.length(before))
    return sent

def sink_config(workflow: Workflow) -> String:
  match workflow:
    case SinkFailureRun{}:
      "/dev/null"
    case _:
      "tests/fixtures/alsa-null.conf"

def second_open_gate(workflow: Workflow, +data: String) -> String:
  match workflow:
    case CacheSkipRun{}:
      data ++ ".fill-gate"
    case CacheQuitRun{}:
      data ++ ".fill-gate"
    case MouseRun{}:
      data ++ ".seek-gate"
    case CancelOpenRun{}:
      data ++ ".seek-gate"
    case _:
      ""

def media_input(workflow: Workflow, +data: String) -> String:
  match workflow:
    case CacheOfflineRun{_}:
      ""
    case CacheRecoverRun{}:
      ""
    case _:
      data ++ ".wav"

def cover_input(workflow: Workflow, log: String, data: String) -> String:
  match workflow:
    case CacheOfflineRun{_}:
      log ++ ".offline"
    case _:
      data

def lookup_mode(workflow: Workflow) -> String:
  match workflow:
    case CacheRecoverRun{}:
      "recover"
    case PlaylistRecoverRun{}:
      "recover"
    case _:
      "miss"

def resolve_mode(workflow: Workflow) -> String:
  match workflow:
    case EndedCoverRun{}:
      "recover"
    case RetryFaultRun{}:
      "fail"
    case _:
      ""

def open_pty(setup: Setup, config: String, +workflow: Workflow, joined: Chan(U32 & (String & String))) -> IO(Unit):
  match setup:
    case Setup{binary, fixtures, fifo, +log, tty, +data}:
      do IO<Unit>:
        result : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/env",
          ["PATH=" ++ fixtures ++ ":/usr/bin:/bin", "SHELL=/bin/sh", "PLAYTONE_TEST_BINARY=" ++ binary, "PLAYTONE_TEST_FIFO=" ++ fifo, "PLAYTONE_TEST_LOG=" ++ log, "PLAYTONE_TEST_TTY=" ++ tty, "PLAYTONE_TEST_IPV6=no", "PLAYTONE_TEST_CURL_LOG=" ++ log ++ ".curl", "HOME=" ++ data ++ ".home", "XDG_DATA_HOME=" ++ data, "XDG_CACHE_HOME=" ++ data ++ ".cache", "XDG_STATE_HOME=" ++ data ++ ".state", "PLAYTONE_TEST_SECOND_OPEN_GATE=" ++ second_open_gate(workflow, data), "PLAYTONE_TEST_PAGE_GATE=" ++ data ++ ".page-gate", "PLAYTONE_TEST_WAV=" ++ media_input(workflow, data), "PLAYTONE_TEST_COVER=" ++ cover_input(workflow, log, data), "PLAYTONE_TEST_COVER_LOOKUP=" ++ lookup_mode(workflow), "PLAYTONE_TEST_RESOLVE=" ++ resolve_mode(workflow), "PLAYTONE_TEST_RESOLVE_LOG=" ++ data ++ ".resolve-log", "ALSA_CONFIG_PATH=" ++ config,
          "/bin/sh", "-c", "exec script -qef -O \"$PLAYTONE_TEST_LOG\" -c 'stty rows 35 cols 106 || exit 92; tty > \"$PLAYTONE_TEST_TTY\" || exit 93; before=$(stty -g) || exit 94; \"$PLAYTONE_TEST_BINARY\"; status=$?; after=$(stty -g) || exit 95; [ \"$before\" = \"$after\" ] || exit 96; printf \"TERMIOS_RESTORED\\n\"; exit \"$status\"' < \"$PLAYTONE_TEST_FIFO\""], "", 262144, 30000))
        Result<&1, &1, U32 & (String & String), Unit> <- Chan.send(U32 & (String & String), joined, result)
        return Unit{}

def status(result: Poll<&1, &1, Maybe<&1, U32 & (String & String)>, Unit>, expected: U32) -> IO(Unit):
  match result:
    case Ready{Some{(+code, (+out, err))}}:
      do IO<Unit>:
        expect(U32.is_eq(code, expected), "Wrong fullscreen exit status: " ++ U32.show(code) ++ " " ++ err)
        expect(String.contains(out, Terminal.csi("?1006h") ++ Terminal.csi("?1003h")), "Fullscreen did not enable SGR mouse reports.")
        expect(String.contains(out, Terminal.csi("?1003l") ++ Terminal.csi("?1006l") ++ Terminal.csi("0m") ++ Terminal.csi("?25h") ++ Terminal.csi("?1049l")), "Fullscreen did not restore mouse reporting, cursor, and original screen.")
        expect(String.contains(out, "TERMIOS_RESTORED"), "Terminal settings did not match before and after.")
        expect(Bool.not(String.contains(out, "Playing: ") || String.contains(out, "Paused: ") || String.contains(out, "Loading: ") || String.contains(out, "Stopping: ") || String.contains(out, "Stopped: ")), "Routine playback status appeared in the message area.")
    case _:
      IO.die(Unit, 1, "Fullscreen did not exit before the test deadline.")

def resize_reply(result: U32 & (String & String)) -> IO(Unit):
  (code, (_, error)) = result
  expect(U32.is_eq(code, 0), "Could not resize test PTY: " ++ error)

def stty_size(tty: String, rows: String, cols: String) -> IO(Unit):
  do IO<Unit>:
    resized : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/stty", ["-F", String.trim(tty), "rows", rows, "cols", cols], "", 1024, 1500))
    resize_reply(resized)

def save_library(input: File, +log: String) -> IO(File):
  do IO<File>:
    liked : File <- send_and_wait(input, log, "l", "Favorites updated.")
    created : File <- send_and_wait(liked, log, "\tnMix\r", "Playlist created.")
    highlighted : File <- send_and_wait(created, log, Terminal.csi("B"), "|✶ Favorites")
    added : File <- send_and_wait(highlighted, log, "\ta", "Track saved to playlist.")
    opened : File <- send_and_wait(added, log, "\t\r", " Mix  ")
    await(log, "|≅ Mix")
    send_and_wait(opened, log, Terminal.csi("D"), Terminal.csi("37m") ++ "tui-fixture")

def erase(count: Nat) -> String:
  String.repeat(SCon{Char.from_u32(127), ""}, count)

def styled_fixture_track(icon: String, title: String, album: String) -> String:
  " " ++ icon ++ " " ++ Frame.fit(17n, title) ++ " Fixture Artist " ++ album ++ "      3:05 " ++ Terminal.csi("0m")

def fixture_track(icon: String, title: String) -> String:
  styled_fixture_track(icon, title, Frame.fit(12n, "Fixture LP"))

def fixture_grey_track(title: String) -> String:
  styled_fixture_track("◎", title, Terminal.csi("90m") ++ Frame.fit(12n, "Fixture LP") ++ Terminal.csi("37m"))

def fixture_favorite_track(icon: String, title: String) -> String:
  " " ++ icon ++ " " ++ title ++ " " ++ Terminal.csi("93m") ++ "✶" ++ Terminal.csi("32m") ++ String.repeat(" ", 4n) ++ " Fixture Artist " ++ Frame.fit(12n, "Fixture LP") ++ "      3:05 " ++ Terminal.csi("0m")

def mouse_click(column: String, row: String) -> String:
  +params = "<0;" ++ column ++ ";" ++ row
  Terminal.csi(params ++ "M") ++ Terminal.csi(params ++ "m")

def mouse_right_click(column: String, row: String) -> String:
  Terminal.csi("<2;" ++ column ++ ";" ++ row ++ "M")

def empty_lane(row: Nat, library: String, style: String) -> String:
  Frame.position(row) ++ Frame.fit(19n, library) ++ Terminal.csi("0m") ++ style ++ String.repeat(" ", 59n) ++ Terminal.csi("0m")

def empty_favorites_lane(row: Nat, style: String) -> String:
  Frame.position(row) ++ Terminal.csi("93m") ++ Frame.fit(19n, "|✶ Favorites") ++ Terminal.csi("0m") ++ style ++ String.repeat(" ", 59n) ++ Terminal.csi("0m")

def search_and_resize(input: File, +log: String, tty: String) -> IO(File):
  do IO<File>:
    +black : String = Terminal.bg_index(0)
    await(log, Frame.position(1n) ++ black ++ " ≡ playtone" ++ String.repeat(" ", 19n) ++ Terminal.csi("90m") ++ "≪")
    await(log, black ++ "  " ++ Terminal.csi("90m") ++ "⌕ search...")
    startup : String <- snapshot(log)
    expect(String.contains(startup, Terminal.csi("39m") ++ black ++ String.repeat(" ", 36n) ++ Terminal.csi("0m")), "The startup message area was not empty.")
    search : File <- send_and_wait(input, log, "/tui-fixture\r", "ID: UCabcdefghijklmnopqrstuv")
    +selected : String = Terminal.bg_index(6) ++ Terminal.csi("30m") ++ Terminal.csi("1m")
    +normal : String = black ++ Terminal.csi("37m")
    await(log, Frame.position(3n) ++ Terminal.csi("93m") ++ Frame.fit(19n, "|✶ Favorites") ++ Terminal.csi("0m"))
    await(log, Frame.position(30n) ++ Frame.fit(19n, " ⟳ History") ++ Terminal.csi("0m"))
    await(log, empty_favorites_lane(3n, selected))
    await(log, Frame.position(4n) ++ Frame.fit(19n, "") ++ Terminal.csi("0m") ++ selected ++ " ♟ Fixture Artist")
    await(log, empty_lane(5n, "", selected))
    await(log, Frame.position(9n) ++ String.repeat(" ", 19n) ++ Terminal.csi("0m") ++ normal ++ " ≅ Fixture Playlist")
    await(log, normal ++ fixture_grey_track("First Song"))
    +before_song : String <- snapshot(log)
    song : File <- send_and_wait(search, log, Terminal.csi("B"), selected ++ fixture_track("◎", "First Song"))
    wait_log(150n, False{}, log, empty_favorites_lane(3n, normal), String.length(before_song))
    wait_log(150n, False{}, log, empty_lane(5n, "", normal), String.length(before_song))
    highlighted : File <- send_and_wait(song, log, mouse_click("78", "3"), selected ++ " ♟ Fixture Artist")
    cue : File <- send_and_wait(highlighted, log, Terminal.csi("B"), "ID: ABCDEFGHIJK")
    artist : File <- send_and_wait(cue, log, mouse_click("20", "5") ++ mouse_click("78", "3"), "ID: ZYXWVUTSRQP")
    await(log, selected ++ fixture_track("◎", "лето 界"))
    +everything : String = selected ++ "  → Everything from "
    more : File <- send_and_wait(artist, log, Terminal.csi("B"), everything)
    artist_songs : File <- send_and_wait(more, log, "\r", "ID: ARTISTS0001")
    await(log, "Artist Next Song")
    artist_again : File <- send_and_wait(artist_songs, log, Terminal.csi("D"), everything)
    search_again : File <- send_and_wait(artist_again, log, Terminal.csi("D"), "ID: UCabcdefghijklmnopqrstuv")
    playlist : File <- send_and_wait(search_again, log, Terminal.csi("F"), "ID: VLPLexample")
    await(log, empty_lane(8n, "", selected))
    await(log, Frame.position(9n) ++ String.repeat(" ", 19n) ++ Terminal.csi("0m") ++ selected ++ " ≅ Fixture Playlist")
    await(log, empty_lane(10n, "", selected))
    playlist_song : File <- send_and_wait(playlist, log, mouse_click("30", "10") ++ mouse_click("30", "9"), "ID: PLTRACK1234")
    playlist_end : File <- send_and_wait(playlist_song, log, Terminal.csi("F"), "ID: PLEND000101")
    from_playlist : File <- send_and_wait(playlist_end, log, Terminal.csi("D"), "ID: VLPLexample")
    next : File <- send_and_wait(from_playlist, log, Terminal.csi("A"), "ID: LMNOPQRSTUV")
    await(log, "Duration: 3:05")

    +clear : String = "/" ++ erase(String.length("tui-fixture"))
    empty : File <- send_and_wait(next, log, clear ++ "direct-ipv4\r", "No results.")
    back : File <- send_and_wait(empty, log, Terminal.csi("D"), "ID: LMNOPQRSTUV")
    forward : File <- send_and_wait(back, log, Terminal.csi("C"), "No results.")
    again : File <- send_and_wait(forward, log, Terminal.csi("D"), "ID: LMNOPQRSTUV")
    reopened : File <- send_and_wait(again, log, "/", "tui-fixture_")
    draft : File <- send_and_wait(reopened, log, erase(1n) ++ "черновик", "tui-fixturчерновик_")
    cancel : File <- send_and_wait(draft, log, SCon{Char.from_u32(27), ""}, Terminal.csi("37m") ++ "tui-fixture ")
    saved : File <- save_library(cancel, log)
    branch : File <- send_and_wait(saved, log, clear ++ "ipv4-eof\r", "Artists: YouTube Music search failed")
    frame : String <- snapshot(log)
    +nav_search : String = "≪ " ++ Terminal.csi("90m") ++ "≫" ++ Terminal.csi("39m") ++ "  " ++ black ++ "  " ++ Terminal.csi("90m") ++ "⌕ " ++ Terminal.csi("37m") ++ "ipv4-eof"
    expect(String.contains(frame, " ≡ playtone" ++ String.repeat(" ", 19n) ++ nav_search), "New branch kept Forward available or moved the centered search field.")
    trace : String <- snapshot(log ++ ".curl")
    expect(Nat.is_eq(List.length(&2, String, String.lines(String.trim_end(trace))), 28n), "Back or Forward reran a catalog request, or retries exceeded their cap.")

    back_clicked : File <- send_and_wait(branch, log, mouse_click("31", "1"), "ID: LMNOPQRSTUV")
    forward_clicked : File <- send_and_wait(back_clicked, log, mouse_click("33", "1"), "Artists: YouTube Music search failed")
    search_clicked : File <- send_and_wait(forward_clicked, log, mouse_click("50", "1"), Terminal.csi("37m") ++ "ipv4-eof_")
    outside_clicked : File <- send_and_wait(search_clicked, log, mouse_click("80", "12"), "ipv4-eof")
    await(log, nav_search)
    focused : File <- send_and_wait(outside_clicked, log, "\t", "|≅ Mix")
    keyboard_menu : File <- send_and_wait(focused, log, Terminal.csi("46;5u"), "Rename")
    +keyboard_popup : String <- snapshot(log)
    expect(String.contains(keyboard_popup, "Delete") &&
      (String.contains(keyboard_popup, "Add to Favorites") || String.contains(keyboard_popup, "Remove from Favorites")),
      "Ctrl+. did not show the playlist actions allowed by its current Favorites membership.")
    dismissed : File <- send_and_wait(keyboard_menu, log, SCon{Char.from_u32(27), ""}, "Artists: YouTube Music search failed")
    mouse_menu : File <- send_and_wait(dismissed, log, mouse_right_click("6", "5"), "Rename")
    +mouse_popup : String <- snapshot(log)
    expect(String.contains(mouse_popup, "Delete") &&
      (String.contains(mouse_popup, "Add to Favorites") || String.contains(mouse_popup, "Remove from Favorites")),
      "Right-click did not show the playlist actions allowed by its current Favorites membership.")
    closed_menu : File <- send_and_wait(mouse_menu, log, SCon{Char.from_u32(27), ""}, "|≅ Mix")

    path : String <- snapshot(tty)
    stty_size(path, "15", "51")
    await(log, Frame.position(11n) ++ Terminal.csi("30m") ++ String.repeat("▔", 51n))
    await(log, Frame.position(1n) ++ black ++ " ≡ playtone" ++ String.repeat(" ", 18n) ++ nav_search ++ "     " ++ Terminal.csi("39m") ++ black ++ Terminal.csi("0m"))
    await(log, Frame.position(2n) ++ normal ++ " Artists: YouTube Music search failed")
    await(log, Frame.position(10n) ++ Frame.fit(51n, " ⟳ History"))
    send_and_wait(closed_menu, log, mouse_click("6", "3") ++ mouse_click("6", "3"), "Second Song")

def restart_library(input: File, +log: String, data: String) -> IO(File):
  do IO<File>:
    liked : File <- send_and_wait(input, log, "\t\r", "ID: LMNOPQRSTUV")
    renamed : File <- send_and_wait(liked, log, "\t" ++ Terminal.csi("B") ++ "r" ++ String.repeat(SCon{Char.from_u32(127), ""}, 3n) ++ "Road\r", "|✶ Favorites")
    opened : File <- send_and_wait(renamed, log, mouse_click("6", "5"), " Road  ")
    await(log, "|≅ Road")
    removed : File <- send_and_wait(opened, log, "x", "Track removed.")
    confirmed : File <- send_and_wait(removed, log, "\td", "Yes, I'm sure")
    cancelled : File <- send_and_wait(confirmed, log, SCon{Char.from_u32(27), ""}, "|≅ Road")
    old_menu : File <- send_and_wait(cancelled, log, mouse_right_click("6", "5"), "Delete")
    +before_confirmation : String <- snapshot(log)
    delete_menu : File <- send_and_wait(old_menu, log, Terminal.csi("B") ++ "\r", "Yes, I'm sure")
    +popup : String <- snapshot(log)
    +confirmation_delta : String = String.drop(popup, String.length(before_confirmation))
    expect(String.contains(confirmation_delta, Terminal.csi("2J") ++ Terminal.csi("1;1H")) && String.contains(confirmation_delta, "Yes, I'm sure"), "Opening delete confirmation did not clear and replace the original context menu.")
    deleted : File <- send_and_wait(delete_menu, log, mouse_click("8", "8"), "Playlist deleted.")
    +saved : String <- snapshot(data ++ "/playtone/library.json")
    expect(Bool.not(String.contains(saved, "\"Road\"")), "Confirming playlist deletion did not persist the removal.")
    back : File <- send_and_wait(deleted, log, Terminal.csi("D"), "ID: LMNOPQRSTUV")
    send_and_wait(back, log, Terminal.csi("C"), "Playlist no longer exists.")

def first_song(input: File, +log: String) -> IO(File):
  do IO<File>:
    before : String <- snapshot(log)
    search : File <- send(input, "/tui-fixture\r")
    wait_log(600n, False{}, log, "ID: UCabcdefghijklmnopqrstuv", String.length(before))
    before_row : String <- snapshot(log)
    selected : File <- send(search, Terminal.csi("B"))
    wait_log(600n, False{}, log, "ID: ABCDEFGHIJK", String.length(before_row))
    return selected

def motion_burst(input: File, +log: String) -> IO(File):
  do IO<File>:
    selected : File <- first_song(input, log)
    hovered : File <- send_and_wait(selected, log, Palette.sequence("22;1") ++ Terminal.csi("<35;40;6M"), Palette.sequence("22;>pointer"))
    +hover : String = String.repeat(Terminal.csi("<35;40;6M") ++ Terminal.csi("<35;43;7M"), 600n)
    +before : String <- snapshot(log)
    +start : Nat <- IO.now()
    sent : File <- send(hovered, hover ++ mouse_click("40", "7") ++ Terminal.csi("A") ++ Terminal.csi("<35;106;1M"))
    +at : Nat = String.length(before)
    wait_log(150n, False{}, log, "ID: LMNOPQRSTUV", at)
    wait_log(150n, False{}, log, "ID: ABCDEFGHIJK", at)
    wait_log(150n, False{}, log, Palette.sequence("22;<"), at)
    end : Nat <- IO.now()
    IO.print("Processed 1200 hover reports followed by click, Up, and pointer exit in " ++ Nat.show(Nat.sub(end, start)) ++ " ms.")
    send(sent, "q")

def seconds_of(token: List<&2, String>) -> Maybe<&2, U32>:
  match token:
    case "0" <> second <> Nil{}:
      U32.read(second)
    case _:
      None{}

def clock_at(+part: String, +prefix: String) -> Maybe<&2, U32>:
  Bool.pick(Maybe<&2, U32>, String.starts_with(part, prefix), seconds_of(String.split(String.take(String.drop(part, String.length(prefix)), 4n), ':')), None{})

def covered_playhead(parts: List<&2, String>) -> Maybe<&2, U32>:
  match parts:
    case "[40m" <> _ <> padded <> _:
      clock_at(padded, "[0m ")
    case first <> _:
      clock_at(first, "[10C ")
    case Nil{}:
      None{}

def latest(earlier: Maybe<&2, U32>, next: Maybe<&2, U32>) -> Maybe<&2, U32>:
  match next:
    case Some{seconds}:
      Some{seconds}
    case None{}:
      earlier

def playhead(+frame: String, rest: List<&2, String>) -> Maybe<&2, U32>:
  match frame:
    case "[34;1H":
      covered_playhead(rest)
    case "[33;1H":
      covered_playhead(rest)
    case _:
      latest(clock_at(frame, "[34;1H "), clock_at(frame, "[33;1H "))

def last_playhead(frames: List<&2, String>, previous: Maybe<&2, U32>) -> Maybe<&2, U32>:
  match frames:
    case Nil{}:
      previous
    case frame <> +rest:
      last_playhead(rest, latest(previous, playhead(frame, rest)))

def verify_seek(before: Maybe<&2, U32>, after: Maybe<&2, U32>) -> IO(Unit):
  match before after:
    case Some{previous} Some{current}:
      expect(U32.is_eq(U32.add(previous, 5), current), "Seek did not advance the paused playhead by five seconds.")
    case _ _:
      IO.die(Unit, 1, "Seek did not render both playheads.")

def log_playhead(log: String) -> Maybe<&2, U32>:
  last_playhead(String.split(log, Char.from_u32(27)), None{})

def wait_playhead(fuel: Nat, reached: Bool, +log: String, +at: Nat, +seconds: U32) -> IO(Unit):
  match fuel reached:
    case _ True{}:
      IO.pure(Unit, Unit{})
    case 0n False{}:
      IO.die(Unit, 1, "Playback did not reach " ++ U32.show(seconds) ++ " seconds.")
    case 1n+left False{}:
      do IO<Unit>:
        text : String <- snapshot(log)
        now : U32 = Maybe.default(&2, U32, log_playhead(String.drop(text, at)), 0)
        ready : Bool <- pause_if_missing(U32.is_ge(now, seconds))
        wait_playhead(left, ready, log, at, seconds)

def button_mark(style: String, glyph: String) -> String:
  Terminal.csi(style) ++ " " ++ glyph ++ " " ++ Terminal.csi("0m")

def face_mark(glyph: String) -> String:
  button_mark("32;7m", glyph)

def hover_mark(glyph: String) -> String:
  button_mark("90;7m", glyph)

def send_playing(input: File, +log: String, command: String, title: String) -> IO(File):
  do IO<File>:
    before : String <- snapshot(log)
    +at : Nat = String.length(before)
    sent : File <- send(input, command)
    wait_log(600n, False{}, log, title ++ " ∙ Fixture Artist", at)
    wait_log(600n, False{}, log, face_mark("⏸"), at)
    return sent

def browse_while_playing(input: File, +log: String) -> IO(File):
  do IO<File>:
    results : File <- send_and_wait(input, log, "/" ++ erase(String.length("direct-ipv4")) ++ "tui-fixture\r", "ID: UCabcdefghijklmnopqrstuv")
    playlist : File <- send_and_wait(results, log, mouse_click("30", "9") ++ mouse_click("30", "9"), "ID: PLTRACK1234")
    playing : File <- send_playing(playlist, log, "\r", "Playlist Song")
    artist_results : File <- send_and_wait(playing, log, "/" ++ erase(String.length("tui-fixture")) ++ "tui-fixture\r", "ID: UCabcdefghijklmnopqrstuv")
    artist : File <- send_and_wait(artist_results, log, "\r", "ID: ZYXWVUTSRQP")
    more : File <- send_and_wait(artist, log, Terminal.csi("B"), "→ Everything from")
    songs : File <- send_and_wait(more, log, "\r", "ID: ARTISTS0001")
    shuffled : File <- send_and_wait(songs, log, "S", Terminal.csi("32m") ++ "⇄")
    smart : File <- send_and_wait(shuffled, log, "S", Terminal.csi("36m") ++ "⇄✦")
    ordered : File <- send_and_wait(smart, log, "S", Terminal.csi("90m") ++ "⇄")
    repeated : File <- send_and_wait(ordered, log, "R", Terminal.csi("32m") ++ "↻")
    cleared : File <- send_and_wait(repeated, log, "RR", Terminal.csi("90m") ++ "↻")
    next : File <- send_playing(cleared, log, "]", "Middle Song")
    send(next, "q")

def playback(input: File, +log: String) -> IO(File):
  do IO<File>:
    selected : File <- first_song(input, log)
    playing : File <- send_playing(selected, log, "\r", "First Song")
    paused : File <- send_and_wait(playing, log, " ", face_mark("▶"))
    +reduced : String = Terminal.csi("32m") ++ "━━━━━" ++ Terminal.csi("39m") ++ Terminal.csi("30m") ++ "╶──" ++ Terminal.csi("39m") ++ " "
    quieter : File <- send_and_wait(paused, log, "-", reduced)
    muted : File <- send_and_wait(quieter, log, "m", Terminal.csi("30m") ++ "────────" ++ Terminal.csi("39m") ++ " ")
    restored : File <- send_and_wait(muted, log, "m", reduced)
    before : String <- snapshot(log)
    sought : File <- send_and_wait(restored, log, ".", face_mark("▶"))
    after : String <- snapshot(log)
    verify_seek(log_playhead(before), log_playhead(after))
    resumed : File <- send_and_wait(sought, log, " ", face_mark("⏸"))
    browsing : File <- send_and_wait(resumed, log, "/" ++ erase(String.length("tui-fixture")) ++ "direct-ipv4\r", "No results.")
    next : File <- send_playing(browsing, log, "]", "Second Song")
    previous : File <- send_playing(next, log, "[", "First Song")
    stopped : File <- send_and_wait(previous, log, "s", face_mark("▶"))
    browse_while_playing(stopped, log)

def early_buffered(parts: List<&2, String>, +seconds: Maybe<&2, U32>) -> Bool:
  match parts:
    case Nil{}:
      False{}
    case +part <> +rest:
      ((String.starts_with(part, "[90m╶") || String.starts_with(part, "[90m─")) && U32.is_lt(Maybe.default(&2, U32, seconds, 10), 10)) || early_buffered(rest, latest(seconds, playhead(part, rest)))

def wait_early_buffered(fuel: Nat, seen: Bool, +log: String) -> IO(Unit):
  match fuel seen:
    case _ True{}:
      IO.pure(Unit, Unit{})
    case 0n False{}:
      IO.die(Unit, 1, "The seek bar did not show downloaded audio before ten seconds of playback.")
    case 1n+left False{}:
      do IO<Unit>:
        text : String <- snapshot(log)
        found : Bool <- pause_if_missing(early_buffered(String.split(text, Char.from_u32(27)), None{}))
        wait_early_buffered(left, found, log)

def same_playhead(second: Maybe<&2, U32>, target: U32) -> Bool:
  match second:
    case Some{observed}:
      U32.is_eq(observed, target)
    case None{}:
      True{}

def holds_playhead(frames: List<&2, String>, +target: U32) -> Bool:
  match frames:
    case Nil{}:
      True{}
    case frame <> +rest:
      same_playhead(playhead(frame, rest), target) && holds_playhead(rest, target)

def release_gate(path: String) -> IO(Unit):
  do IO<Unit>:
    gate : File <- IO.try(File, File.open(path, "w"))
    File.close(gate)

def wait_spinner(+log: String, +at: Nat) -> IO(Unit):
  do IO<Unit>:
    wait_log(150n, False{}, log, face_mark("◜"), at)
    wait_log(150n, False{}, log, face_mark("◝"), at)
    wait_log(150n, False{}, log, face_mark("◞"), at)
    wait_log(150n, False{}, log, face_mark("◟"), at)

def footer_text(row: Nat) -> String:
  Frame.position(row) ++ Terminal.bg_index(0) ++ Terminal.csi("90m") ++ String.repeat(" ", 10n) ++ Terminal.csi("0m")

def mouse_panel(input: File, +log: String, data: String) -> IO(File):
  do IO<File>:
    results : File <- send_and_wait(input, log, "/tui-fixture\r", "ID: UCabcdefghijklmnopqrstuv")
    selected : File <- send_and_wait(results, log, mouse_click("40", "7"), "ID: LMNOPQRSTUV")
    single : String <- snapshot(log)
    expect(Bool.not(String.contains(single, "Second Song ∙ Fixture Artist")), "Single click started playback.")
    playing : File <- send_playing(selected, log, mouse_click("40", "6") ++ mouse_click("40", "6"), "First Song")
    +selected_style : String = Terminal.bg_index(6) ++ Terminal.csi("30m") ++ Terminal.csi("1m")
    +green : String = Terminal.bg_index(0) ++ Terminal.csi("32m")
    +active_row : String = fixture_track("▶", "First Song")
    await(log, selected_style ++ active_row)
    unselected : File <- send_and_wait(playing, log, Terminal.csi("B"), green ++ active_row)
    reselected : File <- send_and_wait(unselected, log, Terminal.csi("A"), selected_style ++ active_row)
    capture : String <- snapshot(log)
    expect(Bool.not(String.contains(capture, Palette.sequence("22;>pointer"))), "An unanswered OSC 22 query changed the pointer shape.")
    queried : File <- send(reselected, Palette.sequence("22;1"))
    hovered : File <- send_and_wait(queried, log, Terminal.csi("<35;52;32M"), hover_mark("⏸"))
    await(log, Palette.sequence("22;>pointer"))
    paused : File <- send_and_wait(hovered, log, mouse_click("52", "32"), hover_mark("▶"))
    +clock : String = footer_text(34n)
    left_button : File <- send_and_wait(paused, log, Terminal.csi("<35;51;32M"), Palette.sequence("22;<"))
    hovered_seek : File <- send_and_wait(left_button, log, Terminal.csi("<35;21;34M"), Palette.sequence("22;>pointer"))
    before : String <- snapshot(log)
    +at : Nat = String.length(before)
    clicked : File <- send_and_wait(hovered_seek, log, mouse_click("19", "34"), clock ++ " 0:04 ")
    wait_spinner(log, at)
    +held : String <- snapshot(log)
    expect(holds_playhead(String.split(String.drop(held, at), Char.from_u32(27)), 4), "Seek playhead moved back during loading.")
    expect(U32.is_eq(Maybe.default(&2, U32, log_playhead(held), 0), 4), "Click did not move the playhead before the decoder opened.")
    release_gate(data ++ ".seek-gate")
    wait_log(150n, False{}, log, face_mark("▶"), String.length(held))
    settled : String <- snapshot(log)
    expect(U32.is_eq(Maybe.default(&2, U32, log_playhead(settled), 0), 4), "Decoder handoff changed the paused playhead.")
    +preview : String = clock ++ " 0:06 " ++ Terminal.csi("32m") ++ "━━━" ++ Terminal.csi("39m") ++ Terminal.csi("30m") ++ "╶"
    dragged : File <- send_and_wait(clicked, log, Terminal.csi("<0;17;34M") ++ Terminal.csi("<32;20;35M"), preview)
    sought : File <- send_and_wait(dragged, log, Terminal.csi("<0;20;35m"), face_mark("▶"))
    playing_again : File <- send_and_wait(sought, log, mouse_click("54", "32"), hover_mark("⏸"))
    volume : File <- send_and_wait(playing_again, log, Terminal.csi("<0;98;32M"), "𜸯 " ++ Terminal.csi("30m") ++ "────────" ++ Terminal.csi("39m") ++ " ")
    louder : File <- send_and_wait(volume, log, Terminal.csi("<32;106;33M"), Terminal.csi("32m") ++ "━━━━━━━━" ++ Terminal.csi("39m") ++ " ")
    released : File <- send_and_wait(louder, log, Terminal.csi("<0;106;33m"), Palette.sequence("22;<"))
    star : File <- send_and_wait(released, log, Terminal.csi("<35;12;32M"), Terminal.csi("90m") ++ "✶")
    liked : File <- send_and_wait(star, log, mouse_click("12", "32"), "Favorites updated.")
    out : File <- send_and_wait(liked, log, Terminal.csi("<35;11;32M"), Terminal.csi("31m") ++ "✶")
    unliked : File <- send_and_wait(out, log, mouse_click("12", "32") ++ Terminal.csi("<35;11;32M"), footer_text(32n) ++ "  ◎")
    next : File <- send_playing(unliked, log, mouse_click("57", "32"), "Second Song")
    # Unliking First Song must not make the next queue entry appear favorited.
    await(log, green ++ fixture_track("▶", "Second Song"))
    previous : File <- send_playing(next, log, mouse_click("49", "32"), "First Song")
    stopped : File <- send_and_wait(previous, log, "s", selected_style ++ fixture_track("◎", "First Song"))
    list_keyboard_menu : File <- send_and_wait(stopped, log, Terminal.csi("46;5u"), "Add to Favorites")
    list_keyboard_closed : File <- send_and_wait(list_keyboard_menu, log, SCon{Char.from_u32(27), ""}, "Results")
    list_mouse_menu : File <- send_and_wait(list_keyboard_closed, log, mouse_right_click("40", "6"), "Add to Favorites")
    list_mouse_closed : File <- send_and_wait(list_mouse_menu, log, SCon{Char.from_u32(27), ""}, "First Song")
    +placeholder : String = mouse_click("93", "32") ++ mouse_click("95", "32")
    captured : File <- send_and_wait(list_mouse_closed, log, placeholder ++ Terminal.csi("<0;98;32M"), Palette.sequence("22;>pointer"))
    send(captured, "q")

def sink_failure(input: File, +log: String) -> IO(File):
  do IO<File>:
    selected : File <- first_song(input, log)
    failed : File <- send_and_wait(selected, log, "\r", "Playback error: Audio.open: no audio output")
    send(failed, "q")

def size_read(pair: File & Result<&1, &1, U32 & String, U32>) -> IO(Maybe<&2, U32>):
  (file, result) = pair
  do IO<Maybe<&2, U32>>:
    File.close(file)
    size : U32 <- IO.pass(U32, result)
    return Some{size}

def try_file(result: Result<&1, &1, U32 & String, File>) -> IO(Maybe<&2, U32>):
  match result:
    case Done{file}:
      do IO<Maybe<&2, U32>>:
        size : File & Result<&1, &1, U32 & String, U32> <- File.size(file)
        size_read(size)
    case Fail{(2, _)}:
      IO.pure(Maybe<&2, U32>, None{})
    case Fail{(code, cause)}:
      IO.die(Maybe<&2, U32>, code, cause)

def bytes_at(path: String) -> IO(Maybe<&2, U32>):
  do IO<Maybe<&2, U32>>:
    result : Result<&1, &1, U32 & String, File> <- File.open(path, "r")
    try_file(result)

def at_least(size: Maybe<&2, U32>, threshold: U32) -> Bool:
  match size:
    case None{}:
      False{}
    case Some{bytes}:
      U32.is_ge(bytes, threshold)

def await_file(fuel: Nat, seen: Bool, +path: String, +threshold: U32) -> IO(Unit):
  match fuel seen:
    case _ True{}:
      IO.pure(Unit, Unit{})
    case 0n False{}:
      IO.die(Unit, 1, "Fixture file was not ready: " ++ path)
    case 1n+left False{}:
      do IO<Unit>:
        size : Maybe<&2, U32> <- bytes_at(path)
        found : Bool <- pause_if_missing(at_least(size, threshold))
        await_file(left, found, path, threshold)

def cache_file(data: String, suffix: String) -> String:
  data ++ ".cache/playtone/ABCDEFGHIJK" ++ suffix

def cancel_open(input: File, +log: String, data: String) -> IO(File):
  do IO<File>:
    selected : File <- first_song(input, log)
    playing : File <- send_playing(selected, log, "\r", "First Song")
    paused : File <- send_and_wait(playing, log, " ", face_mark("▶"))
    seeking : File <- send(paused, ".")
    await_file(150n, False{}, data ++ ".seek-gate.waiting", 1)
    next : File <- send_playing(seeking, log, "]", "Second Song")
    send(next, "q")

def start_cache(selected: File, +log: String, data: String) -> IO(File):
  do IO<File>:
    playing : File <- send_playing(selected, log, "\r", "First Song")
    before : String <- snapshot(log)
    await_file(550n, False{}, cache_file(data, ".part"), 0)
    wait_log(1800n, False{}, log, "0:11", String.length(before))
    return playing

def skip_during_fill(input: File, +log: String, +data: String) -> IO(File):
  do IO<File>:
    ready : File <- send(input, Graphics.kitty("i=31;OK") ++ Terminal.csi("6;20;10t"))
    selected : File <- first_song(ready, log)
    await_file(150n, False{}, cache_file(data, ".art"), 8)
    wav : Maybe<&2, U32> <- bytes_at(cache_file(data, ".wav"))
    expect(Bool.not(at_least(wav, 0)), "Cover was not saved independently of playback.")
    playing : File <- start_cache(selected, log, data)
    next : File <- send_playing(playing, log, "]", "Second Song")
    +recorded : Maybe<&2, U32> <- bytes_at(cache_file(data, ".wav"))
    expect(at_least(recorded, 1) && Bool.not(at_least(recorded, 100000)), "First Song was not in history while its fill was held.")

    recent : File <- send_and_wait(next, log, mouse_click("6", "30") ++ mouse_click("6", "30"), " History  ")

    gate : File <- IO.try(File, File.open(data ++ ".fill-gate", "w"))
    File.close(gate)
    await_file(150n, False{}, cache_file(data, ".wav"), 100000)
    send(recent, "q")

def header_colors(input: File, +log: String) -> IO(File):
  do IO<File>:
    +black : String = Terminal.bg_index(0)
    +placeholder : String = "  " ++ Terminal.csi("90m") ++ "⌕ search..."
    +draft : String = "  " ++ Terminal.csi("90m") ++ "⌕ " ++ Terminal.csi("37m")
    await(log, Palette.queries(1n, 0) ++ Palette.sequence("11;?"))
    await(log, black ++ placeholder)
    waiting : File <- send_and_wait(input, log, Palette.sequence("4;1;rgb:ff/00/00") ++ Palette.sequence("11;rgb:20/40/60") ++ "/x", black ++ draft ++ "x_")
    +half : String = Terminal.bg_rgb(Color.RGB{17, 34, 51})
    colored : File <- send_and_wait(waiting, log, Palette.sequence("4;0;rgb:02/04/06") ++ "y", half ++ draft ++ "xy_")
    canceled : File <- send_and_wait(colored, log, SCon{Char.from_u32(27), ""}, half ++ placeholder)
    send(canceled, "q")

def oversized_playlist(input: File, +log: String) -> IO(File):
  do IO<File>:
    result : File <- send_and_wait(input, log, "/tui-oversized\r", "ID: VLPLoversized")
    denied : File <- send_and_wait(result, log, "\r", "YouTube Music browse response exceeded the 8388608-byte limit.")
    back : File <- send_and_wait(denied, log, Terminal.csi("D"), "ID: VLPLoversized")
    send(back, "q")

def curl_count(log: String, count: Nat, label: String) -> IO(Unit):
  do IO<Unit>:
    +trace : String <- snapshot(log ++ ".curl")
    +lines : Nat = Bool.pick(Nat, String.is_empty(trace), 0n, List.length(&2, String, String.lines(String.trim_end(trace))))
    expect(Nat.is_eq(lines, count), label)

def paged_playlist(input: File, +log: String, data: String) -> IO(File):
  do IO<File>:
    result : File <- send_and_wait(input, log, "/tui-paging\r", "ID: VLPLpaged")
    playlist : File <- send_and_wait(result, log, "\r", "ID: PLSTART0001")
    await(log, fixture_grey_track("Second Loaded Track"))
    curl_count(log, 5n, "Opening a short playlist did not fetch exactly enough batches to fill the window.")

    +down : String = Terminal.csi("<65;40;10M")
    +normal : String = Terminal.bg_index(0) ++ Terminal.csi("37m")
    scrolled : File <- send_and_wait(playlist, log, Terminal.csi("<65;40;1M") ++ Terminal.csi("<65;105;10M") ++ down,
      Frame.position(3n) ++ Terminal.csi("93m") ++ Frame.fit(19n, "|✶ Favorites") ++ Terminal.csi("0m") ++ normal ++ fixture_grey_track("Wheel Anchor"))
    await(log, Frame.position(5n) ++ Frame.fit(19n, " ≅ Mix") ++ Terminal.csi("0m"))
    curl_count(log, 5n, "Scrolling away from the end fetched another batch.")
    selected : File <- send_and_wait(scrolled, log, Terminal.csi("B"), "ID: PLFILL00002")
    rejected : File <- send_and_wait(selected, log, down ++ down, "Scroll down to retry: YouTube Music browse failed")
    curl_count(log, 6n, "Scrolling near the end did not request exactly one continuation.")

    gate : File <- IO.try(File, File.open(data ++ ".page-gate", "w"))
    File.close(gate)
    loaded : File <- send_and_wait(rejected, log, Terminal.csi("F"), Terminal.csi("39m") ++ Terminal.bg_index(0) ++ String.repeat(" ", 36n) ++ Terminal.csi("0m"))
    appended : File <- send_and_wait(loaded, log, Terminal.csi("B"), "ID: PLNEXT00039")
    back : File <- send_and_wait(appended, log, Terminal.csi("D"), "ID: VLPLpaged")
    restored : File <- send_and_wait(back, log, Terminal.csi("C"), "ID: PLNEXT00039")
    curl_count(log, 7n, "Retry or Forward lost the loaded playlist, or started an extra request.")
    send(restored, "q")

def cover_header(kitty: Bool, +size: String, columns: String, rows: String) -> String:
  Bool.pick(String, kitty, "_Ga=T,f=24,o=z,s=" ++ size ++ ",v=" ++ size ++ ",c=" ++ columns ++ ",r=" ++ rows ++ ",C=1,q=2,i=", "P0;1q\"1;1;" ++ size ++ ";" ++ size)

def cover_image(kitty: Bool) -> String:
  "\u{1B}" ++ cover_header(kitty, "280", "28", "14")

def kitty_footer() -> String:
  "_Ga=T,f=24,o=z,s=100,v=97,Y=3,C=1,q=2,i="

def footer_image(kitty: Bool) -> String:
  Bool.pick(String, kitty, Graphics.cursor(31n, 1n) ++ "\u{1B}" ++ kitty_footer(), Graphics.cursor(30n, 1n) ++ "\u{1B}P0;1q\"1;1;100;100")

def sixel_bits(char: Char) -> U32:
  +code = Char.to_u32(char)
  Bool.pick(U32, U32.is_ge(code, 63) && U32.is_le(code, 126), U32.sub(code, 63), 0)

def first_band(text: String, found: Bool) -> Bool:
  match text:
    case SCon{'-', _}:
      found
    case SCon{char, rest}:
      +bits = sixel_bits(char)
      U32.is_eq((bits % 8 : U32), 0) && first_band(rest, found || U32.is_eq((bits / 8 % 2 : U32), 1))
    case SNil{}:
      False{}

def sixel_inset_ok(parts: List<&2, String>, +marker: String) -> Bool:
  match parts:
    case +part <> rest:
      Bool.pick(Bool, String.starts_with(part, marker), first_band(String.drop(part, String.length(marker)), False{}), sixel_inset_ok(rest, marker))
    case Nil{}:
      False{}

def check_sixel_inset(log: String) -> IO(Unit):
  marker = String.drop(footer_image(False{}), 1n+String.length(Graphics.cursor(30n, 1n)))
  expect(sixel_inset_ok(String.split(log, Char.from_u32(27)), marker), "Sixel footer did not leave the first three pixels clear and start on pixel four.")

def find_id(parts: List<&2, String>, +header: String) -> String:
  match parts:
    case +part <> rest:
      Bool.pick(String, String.starts_with(part, header), Maybe.default(&2, String, List.get(&2, String, String.split(String.drop(part, String.length(header)), ','), 0n), ""), find_id(rest, header))
    case Nil{}:
      ""

def erase_footer(kitty: Bool, log: String) -> IO(String):
  match kitty:
    case True{}:
      +parts = String.split(log, Char.from_u32(27))
      +playing = find_id(parts, kitty_footer())
      +detail = find_id(parts, cover_header(True{}, "280", "28", "14"))
      do IO<String>:
        expect(Bool.not(String.is_empty(playing) || String.is_empty(detail) || String.eq(playing, detail)), "Playing and selected covers shared a Kitty image ID.")
        return Graphics.kitty("a=d,d=I,q=2,i=" ++ playing ++ ";")
    case False{}:
      do IO<String>:
        check_sixel_inset(log)
        return Graphics.cursor(30n, 1n) ++ Terminal.csi("10X")

def erase_cover(kitty: Bool) -> String:
  Bool.pick(String, kitty, "\u{1B}_Ga=d,d=I,q=2,i=", Graphics.cursor(2n, 79n) ++ Terminal.csi("28X"))

def cover_placeholder(background: String) -> String:
  background ++ Terminal.csi("90m") ++ String.repeat(" ", 13n) ++ "◎"

def footer_placeholder_border(row: Nat, background: String) -> String:
  Frame.position(row) ++ background ++ Frame.separator(10n) ++ Frame.separator(96n)

def unchanged_footer(+log: String, before: String, kitty: Bool, erase: String, label: String) -> IO(Unit):
  do IO<Unit>:
    after : String <- snapshot(log)
    +delta : String = String.drop(after, String.length(before))
    expect(Bool.not(String.contains(delta, erase) || String.contains(delta, footer_image(kitty))), label)

def lyrics_after_switch(parts: List<&2, String>, +switched: Bool) -> Bool:
  match parts:
    case Nil{}:
      switched
    case +part <> rest:
      Bool.not(switched && String.contains(part, "Karaoke")) && lyrics_after_switch(rest, switched || String.contains(part, "Second Song ∙ Fixture Artist"))

def lyrics_panel(input: File, +kitty: Bool, +log: String) -> IO(File):
  do IO<File>:
    await(log, Graphics.probe())
    +reply : String = Bool.pick(String, kitty, Graphics.kitty("i=31;OK"), "") ++ Terminal.csi("?64;1;4;22c") ++ Terminal.csi("?1;0;16S") ++ Terminal.csi("6;20;10t")
    ready : File <- send(input, reply)
    selected : File <- first_song(ready, log)
    +image : String = Graphics.cursor(2n, 79n) ++ cover_image(kitty)
    await(log, image)
    playing : File <- send_playing(selected, log, "\r", "First Song")
    wait_early_buffered(150n, False{}, log)
    await(log, footer_image(kitty))
    wait_playhead(150n, False{}, log, 0n, 2)
    paused : File <- send_and_wait(playing, log, " ", face_mark("▶"))
    +paused_log : String <- snapshot(log)
    +seek_row : String = Bool.pick(String, kitty, "34", "33")
    rewound : File <- send_and_wait(paused, log, mouse_click("17", seek_row), " 0:00 ")
    wait_log(150n, False{}, log, face_mark("▶"), String.length(paused_log))
    +before : String <- snapshot(log)
    +remove_player : String <- erase_footer(kitty, before)
    +toggle : String = mouse_click("94", Bool.pick(String, kitty, "32", "31"))
    lyrics : File <- send_and_wait(rewound, log, toggle, Terminal.csi("92m") ++ "Karaoke ")
    +initial : String <- snapshot(log)
    +delta : String = String.drop(initial, String.length(before))
    expect(String.contains(delta, erase_cover(kitty)) && Bool.not(String.contains(delta, image) || String.contains(delta, "Ignored legacy verse")), "Lyrics did not replace the selected cover and use the word-synced text.")
    unchanged_footer(log, before, kitty, remove_player, "Opening lyrics changed the player cover.")
    restored : File <- send_and_wait(lyrics, log, toggle, image)
    unchanged_footer(log, initial, kitty, remove_player, "Closing lyrics changed the player cover.")

    again : File <- send_and_wait(restored, log, toggle, Terminal.csi("92m") ++ "Karaoke ")
    +selected_before : String <- snapshot(log)
    selected_second : String = Terminal.bg_index(6) ++ Terminal.csi("30m") ++ Terminal.csi("1m") ++ fixture_track("◎", "Second Song")
    second : File <- send_and_wait(again, log, Terminal.csi("B"), selected_second)
    sought : File <- send_and_wait(second, log, mouse_click("19", seek_row), Terminal.csi("92m") ++ "spotlight")
    +synced : String <- snapshot(log)
    expect(Bool.not(String.contains(String.drop(synced, String.length(selected_before)), "ID: LMNOPQRSTUV")), "Changing selection restored metadata over the playing song's lyrics.")
    next : File <- send_and_wait(sought, log, "]", "Second fixture verse")
    updated : String <- snapshot(log)
    changed : String = String.drop(updated, String.length(synced))
    expect(lyrics_after_switch(String.split(changed, Char.from_u32(27)), False{}), "Lyrics did not follow the playing track after Next.")
    metadata : File <- send_and_wait(next, log, toggle, "ID: LMNOPQRSTUV")
    send(metadata, "q")

def cover_panel(input: File, +kitty: Bool, +log: String, tty: String, +data: String) -> IO(File):
  do IO<File>:
    +at : String = Graphics.cursor(2n, 79n)
    +image : String = at ++ cover_image(kitty)
    +pixels : String = Terminal.csi("6;20;10t")
    await(log, Graphics.probe())
    +reply : String = Bool.pick(String, kitty, Graphics.kitty("i=31;OK"), "") ++ Terminal.csi("?64;1;4;22c") ++ Terminal.csi("?1;0;16S") ++ pixels
    +colors : String = Palette.sequence("4;0;rgb:02/04/06") ++ Palette.sequence("11;rgb:20/40/60")
    +placeholder : String = cover_placeholder(Terminal.bg_rgb(Color.RGB{17, 34, 51}))
    ready : File <- send(input, reply ++ colors)
    selected : File <- first_song(ready, log)
    await(log, placeholder ++ String.repeat(" ", 14n))
    await_file(150n, False{}, data ++ ".cover-start", 0)

    second : File <- send_and_wait(selected, log, Terminal.csi("B"), "ID: LMNOPQRSTUV")
    release_gate(data ++ ".cover-go")
    await_file(150n, False{}, data ++ ".cover-second", 0)
    +stale : String <- snapshot(log)
    expect(Bool.not(String.contains(stale, image) || String.contains(stale, "This is not an image.")), "A stale or invalid cover was drawn for the second selection.")
    first : File <- send_and_wait(second, log, Terminal.csi("A"), "ID: ABCDEFGHIJK")
    +waiting : String <- snapshot(log)
    expect(Bool.not(String.contains(String.drop(waiting, String.length(stale)), image)), "Revisiting the first track reused stale encoded pixels while another load was active.")
    release_gate(data ++ ".cover-second-go")
    wait_log(150n, False{}, log, image, String.length(waiting))
    +loaded : String <- snapshot(log)
    expect(Bool.not(String.contains(loaded, " Selection")), "Right pane still drew a Selection heading.")
    expect(Bool.not(kitty && String.contains(loaded, "\u{1B}P0;1q")), "Sixel won over Kitty graphics.")

    library : File <- send_and_wait(first, log, "\t", "|✶ Favorites")
    +unrelated : String <- snapshot(log)
    expect(Bool.not(String.contains(String.drop(unrelated, String.length(loaded)), image)), "A text-only update retransmitted the cover.")
    cleared : File <- send_and_wait(library, log, "\t" ++ Terminal.csi("B"), erase_cover(kitty))
    restored : File <- send_and_wait(cleared, log, Terminal.csi("A"), image)

    +path : String <- snapshot(tty)
    +before : String <- snapshot(log)
    stty_size(path, "15", "51")
    wait_log(150n, False{}, log, Graphics.query_cell() ++ Terminal.csi("2J"), String.length(before))
    +narrow : String <- snapshot(log)
    expect(Bool.not(String.contains(String.drop(narrow, String.length(before)), image)), "A narrow viewport retained the cover.")
    stty_size(path, "35", "106")
    wait_log(150n, False{}, log, Graphics.query_cell() ++ Terminal.csi("2J"), String.length(narrow))
    wide : File <- send_and_wait(restored, log, pixels, image)
    +fetches : Maybe<&2, U32> <- bytes_at(data ++ ".cover-start")
    expect(at_least(fetches, 1) && Bool.not(at_least(fetches, 2)), "Revisiting a cached cover downloaded it again.")
    playing : File <- send_playing(wide, log, "\r", "First Song")
    await(log, footer_image(kitty))
    await(log, Frame.position(Bool.pick(Nat, kitty, 31n, 30n)) ++ Frame.separator(106n))
    +both : String <- snapshot(log)
    +remove_player : String <- erase_footer(kitty, both)
    other : File <- send_and_wait(playing, log, Terminal.csi("B"), erase_cover(kitty))
    unchanged_footer(log, both, kitty, remove_player, "Changing the selected track changed the playing cover.")
    back : File <- send_and_wait(other, log, Terminal.csi("A"), image)

    before_pause : String <- snapshot(log)
    paused : File <- send_and_wait(back, log, " ", face_mark("▶"))
    unchanged_footer(log, before_pause, kitty, remove_player, "Pausing removed or retransmitted the player cover.")
    resumed : File <- send_and_wait(paused, log, " ", face_mark("⏸"))
    before_stop : String <- snapshot(log)
    stopped : File <- send_and_wait(resumed, log, "s", face_mark("▶"))
    unchanged_footer(log, before_stop, kitty, remove_player, "Stopping removed or retransmitted the displayed track's cover.")
    send_and_wait(stopped, log, "q", remove_player)

def ended_cover(input: File, +log: String) -> IO(File):
  do IO<File>:
    ready : File <- send(input, Graphics.kitty("i=31;OK") ++ Terminal.csi("6;20;10t"))
    selected : File <- first_song(ready, log)
    await(log, Graphics.cursor(2n, 79n) ++ cover_image(True{}))
    liked : File <- send_and_wait(selected, log, "l", "Favorites updated.")
    +before_next : String <- snapshot(log)
    playing : File <- send_playing(liked, log, "\r", "First Song")
    await(log, footer_image(True{}))

    wait_log(450n, False{}, log, "Second Song ∙ Fixture Artist", String.length(before_next))
    +second_seen : String <- snapshot(log)
    wait_log(150n, False{}, log, face_mark("⏸"), String.length(second_seen))
    +before_end : String <- snapshot(log)
    wait_log(450n, False{}, log, face_mark("▶"), String.length(before_end))
    ended : String <- snapshot(log)
    expect(Bool.not(String.contains(String.drop(ended, String.length(before_end)), "First Song ∙ Fixture Artist")), "Queue wrapped after its last track.")

    favorites : File <- send_and_wait(playing, log, "\t\r", "Favorites  ")
    +before_last : String <- snapshot(log)
    last : File <- send_playing(favorites, log, "\r", "First Song")
    wait_log(150n, False{}, log, footer_image(True{}), String.length(before_last))
    +before : String <- snapshot(log)
    +erase : String <- erase_footer(True{}, before)
    wait_log(300n, False{}, log, face_mark("▶"), String.length(before))
    unchanged_footer(log, before, True{}, erase, "Natural playback end removed or retransmitted the displayed track's cover.")
    send_and_wait(last, log, "q", erase)

def wait_playing(fuel: Nat, advanced: Bool, +log: String) -> IO(Unit):
  match fuel advanced:
    case _ True{}:
      IO.pure(Unit, Unit{})
    case 0n False{}:
      IO.die(Unit, 1, "Offline playhead never advanced.")
    case 1n+left False{}:
      do IO<Unit>:
        text : String <- snapshot(log)
        seconds : U32 = Maybe.default(&2, U32, log_playhead(text), 0)
        found : Bool <- pause_if_missing(U32.is_gt(seconds, 0))
        wait_playing(left, found, log)

def await_lookup(needed: Bool, log: String) -> IO(Unit):
  match needed:
    case True{}:
      await(log ++ ".curl", "/youtubei/v1/search?prettyPrint=false|")
    case False{}:
      IO.pure(Unit, Unit{})

def offline_cache(input: File, +log: String, +has_cover: Bool, +recover: Bool) -> IO(File):
  do IO<File>:
    ready : File <- send(input, Graphics.kitty("i=31;OK") ++ Terminal.csi("6;20;10t"))
    recent : File <- send_and_wait(ready, log, mouse_click("6", "30"), "ID: ABCDEFGHIJK")
    await(log, "|⟳ History")
    await(log, "Fixture LP")
    await(log, "Duration: 3:05")
    +detail : String = Graphics.cursor(2n, 79n) ++ cover_image(True{})
    await(log, Bool.pick(String, has_cover && Bool.not(recover), detail, cover_placeholder(Terminal.bg_index(0))))
    curl_count(log, 0n, "Selecting History tried to look up cover art before playback.")
    playing : File <- send_playing(recent, log, "\r", "First Song")
    await(log, Bool.pick(String, has_cover, footer_image(True{}), footer_placeholder_border(31n, Terminal.bg_index(0))))
    await(log, Bool.pick(String, has_cover, detail, cover_placeholder(Terminal.bg_index(0))))
    await_lookup(recover || Bool.not(has_cover), log)
    wait_playing(150n, False{}, log)
    send(playing, "q")

def playlist_cover(input: File, +log: String, +data: String) -> IO(File):
  do IO<File>:
    selected : File <- first_song(input, log)
    saved : File <- send_and_wait(selected, log, "l", "Favorites updated.")
    opened : File <- send_and_wait(saved, log, "\t\r", " Favorites  ")
    ready : File <- send(opened, Graphics.kitty("i=31;OK") ++ Terminal.csi("6;20;10t"))
    await(log, cover_placeholder(Terminal.bg_index(0)))
    await_file(150n, False{}, data ++ ".cover-start", 1)
    curl_count(log, 4n, "Selecting a track in Favorites did not look up its missing artwork exactly once.")
    release_gate(data ++ ".cover-go")
    await(log, Graphics.cursor(2n, 79n) ++ cover_image(True{}))
    await_file(150n, False{}, data ++ ".cache/playtone/ABCDEFGHIJK.art", 1)
    playing : File <- send_playing(ready, log, "\r", "First Song")
    await(log, footer_image(True{}))
    curl_count(log, 4n, "Playing from Favorites repeated the cover lookup instead of using disk.")
    fetches : Maybe<&2, U32> <- bytes_at(data ++ ".cover-start")
    expect(Bool.not(at_least(fetches, 2)), "Playing from Favorites downloaded the selected cover again.")
    send(playing, "q")

def drift_source(data: String) -> String:
  data ++ ".home/.config/drift/playlists.json"

def drift_folder(data: String) -> String:
  data ++ ".home/.config/drift"

def fixture_copy(data: String) -> IO(Unit):
  do IO<Unit>:
    result : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/cp", ["--", "tests/fixtures/drift_playlists.json", drift_source(data)], "", 1024, 1500))
    resize_reply(result)

def menu_highlight(label: String) -> String:
  Terminal.csi("2G") ++ Terminal.bg_index(6) ++ Terminal.csi("30;1m") ++ label

def context_rendering() -> IO(Unit):
  items : List<&2, App.ContextItem> = [
    App.ContextItem{"One", App.RenamePlaylist{}},
    App.ContextItem{"Two", App.RenamePlaylist{}},
    App.ContextItem{"Three", App.RenamePlaylist{}}
  ]
  +rendered = App.render(App.Context{items, 1n, 3n, 4n, 8n, 106n})
  +plain_first = Terminal.csi("4;3H") ++ Terminal.bg_index(8) ++ Terminal.csi("37m") ++ Frame.fit(8n, " One ") ++ Terminal.csi("0m")
  +selected_middle = Terminal.csi("5;3H") ++ Terminal.bg_index(6) ++ Terminal.csi("30;1m") ++ Frame.fit(8n, " Two ") ++ Terminal.csi("0m")
  +plain_last = Terminal.csi("6;3H") ++ Terminal.bg_index(8) ++ Terminal.csi("37m") ++ Frame.fit(8n, " Three ") ++ Terminal.csi("0m")
  do IO<Unit>:
    expect(String.contains(rendered, plain_first), "Context menu incorrectly highlighted an item above the selection.")
    expect(String.contains(rendered, selected_middle), "Context menu did not highlight exactly the selected item.")
    expect(String.contains(rendered, plain_last), "Context menu incorrectly highlighted items below the selection.")
    return Unit{}

def menu_workflow(pipe: File, +log: String, tty: String, +data: String) -> IO(File):
  do IO<File>:
    context_rendering()
    +restored : String = Frame.position(3n) ++ Terminal.csi("93m") ++ Frame.fit(19n, "|✶ Favorites") ++ Terminal.csi("0m") ++ Terminal.bg_index(0)
    await(log, Frame.position(1n) ++ Terminal.bg_index(0) ++ " ≡ playtone")
    clicked : File <- send_and_wait(pipe, log, mouse_click("1", "1") ++ mouse_click("11", "1"), menu_highlight(" Import playlists"))
    shown : String <- snapshot(log)
    expect(Bool.not(String.contains(shown, menu_highlight("≡ playtone"))), "Opening the menu highlighted the title.")
    dismissed : File <- send_and_wait(clicked, log, mouse_click("1", "2"), restored)
    opened : File <- send_and_wait(dismissed, log, "M", menu_highlight(" Import playlists"))
    quit_hover : File <- send_and_wait(opened, log, Terminal.csi("<35;5;3M"), menu_highlight(" Quit"))
    import_hover : File <- send_and_wait(quit_hover, log, Terminal.csi("<35;5;2M"), menu_highlight(" Import playlists"))
    hover_out : File <- send(import_hover, Terminal.csi("<35;50;5M"))
    +after_hover : String <- snapshot(log)
    expect(String.contains(after_hover, menu_highlight(" Import playlists")), "Moving the pointer outside closed the app menu.")
    outside_down : File <- send(hover_out, Terminal.csi("<0;50;5M"))
    +after_down : String <- snapshot(log)
    expect(String.contains(after_down, menu_highlight(" Import playlists")), "Pressing outside the menu closed it before the click completed.")
    outside_click : File <- send_and_wait(outside_down, log, Terminal.csi("<0;50;5m"), restored)
    reopened : File <- send_and_wait(outside_click, log, "M", menu_highlight(" Import playlists"))
    down : File <- send_and_wait(reopened, log, Terminal.csi("B"), menu_highlight(" Quit"))
    up : File <- send_and_wait(down, log, Terminal.csi("A"), menu_highlight(" Import playlists"))
    closed : File <- send_and_wait(up, log, SCon{Char.from_u32(27), ""}, restored)
    missing : File <- send_and_wait(closed, log, mouse_click("2", "1") ++ mouse_click("13", "2"), "Could not read Drift playlists.json:")

    made : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/mkdir", ["-p", "--", drift_folder(data)], "", 1024, 1500))
    resize_reply(made)
    file : File <- IO.try(File, File.open(drift_source(data), "w"))
    bad : File <- send(file, "{\"playlists\":[]}")
    File.close(bad)
    invalid : File <- send_and_wait(missing, log, "M\r", "Drift playlists.json has invalid playlist data.")
    extended : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/truncate", ["-s", "2097153", "--", drift_source(data)], "", 1024, 1500))
    resize_reply(extended)
    oversized : File <- send_and_wait(invalid, log, "M\r", "Drift playlists.json exceeds 2 MiB.")
    fixture_copy(data)

    +tty_path : String <- snapshot(tty)
    stty_size(tty_path, "8", "28")
    await(log, Frame.position(4n) ++ Terminal.csi("30m") ++ String.repeat("▔", 28n))
    compact : File <- send_and_wait(oversized, log, mouse_click("2", "1"), menu_highlight(" Import playlists"))
    saved : File <- send_and_wait(compact, log, mouse_click("19", "2"), "Drift playlists imported.")
    stty_size(tty_path, "35", "106")
    await(log, "≅ Road Mix")
    favorites : File <- send_and_wait(saved, log, "\t\r", "ID: ABCDEFGHIJK")
    await(log, "Duration: 2:42")
    road : File <- send_and_wait(favorites, log, "\t" ++ Terminal.csi("B") ++ "\r", "ID: LMNOPQRSTUV")
    await(log, "Duration: 3:05")
    last : File <- send_and_wait(road, log, Terminal.csi("B"), "ID: ZYXWVUTSRQP")
    quitting : File <- send_and_wait(last, log, mouse_click("7", "1"), menu_highlight(" Import playlists"))
    chosen : File <- send_and_wait(quitting, log, Terminal.csi("<35;5;3M"), menu_highlight(" Quit"))
    send(chosen, mouse_click("5", "3"))

def import_again(pipe: File, +log: String) -> IO(File):
  do IO<File>:
    await(log, "≅ Road Mix")
    imported : File <- send_and_wait(pipe, log, "M\r", "Drift playlists imported.")
    selected : File <- send_and_wait(imported, log, "M" ++ Terminal.csi("<35;5;3M"), menu_highlight(" Quit"))
    send(selected, "\r")

def copy_playlist(pipe: File, +log: String, +data: String) -> IO(File):
  do IO<File>:
    results : File <- send_and_wait(pipe, log, "/tui-paging\r", "ID: VLPLpaged")
    rejected : File <- send_and_wait(results, log, "l", "Could not save playlist:")
    missing : Maybe<&2, U32> <- bytes_at(data ++ "/playtone/library.json")
    expect(U32.is_eq(Maybe.default(&2, U32, missing, 0), 0), "A failed continuation saved a partial playlist.")
    release_gate(data ++ ".page-gate")
    first : File <- send_and_wait(rejected, log, "l", "Playlist saved to Library.")
    second : File <- send_and_wait(first, log, "l", "Playlist saved to Library.")
    third : File <- send_and_wait(second, log, "l", "Playlist saved to Library.")
    +stored : String <- snapshot(data ++ "/playtone/library.json")
    expect(String.contains(stored, "\"Paged Playlist\"") && String.contains(stored, "\"Paged Playlist_1\"") && String.contains(stored, "\"Paged Playlist_2\""), "Playlist copies did not get distinct suffixed names.")
    opened : File <- send_and_wait(third, log, "\t" ++ Terminal.csi("B") ++ "\r", "ID: PLSTART0001")
    last : File <- send_and_wait(opened, log, Terminal.csi("F"), "ID: PLNEXT00039")
    send(last, "q")

def exercise(workflow: Workflow, pipe: File, +log: String, tty: String, +data: String) -> IO(File):
  match workflow:
    case PlaylistCopyRun{}:
      copy_playlist(pipe, log, data)
    case AppMenuRun{}:
      menu_workflow(pipe, log, tty, data)
    case ImportAgainRun{}:
      import_again(pipe, log)
    case OversizedPlaylistRun{}:
      oversized_playlist(pipe, log)
    case PagingRun{}:
      paged_playlist(pipe, log, data)
    case ColorRun{}:
      header_colors(pipe, log)
    case KittyCoverRun{}:
      cover_panel(pipe, True{}, log, tty, data)
    case SixelCoverRun{}:
      cover_panel(pipe, False{}, log, tty, data)
    case EndedCoverRun{}:
      ended_cover(pipe, log)
    case RetryFaultRun{}:
      do IO<File>:
        selected : File <- first_song(pipe, log)
        advanced : File <- send_and_wait(selected, log, "\r", "Second Song ∙ Fixture Artist")
        failed : File <- send_and_wait(advanced, log, "", "Playback error: yt-dlp")
        attempts : String <- snapshot(data ++ ".resolve-log")
        expect(Nat.is_eq(String.length(attempts), 6n), "Audio lookup did not stop after three attempts per track.")
        +errors : String <- snapshot(data ++ ".state/playtone/errors.log")
        expect(String.contains(errors, "yt-dlp track ABCDEFGHIJK: yt-dlp could not resolve audio (exit 1)") && String.contains(errors, "yt-dlp track LMNOPQRSTUV: yt-dlp could not resolve audio (exit 1)") && String.contains(errors, "Fixture diagnostic beyond the terminal notice."), "Fullscreen resolver failures lost a track ID or multiline stderr.")
        expect(Nat.is_eq(List.length(&2, String, String.lines(String.trim_end(errors))), 6n), "Resolver attempts were logged more or less than once per attempt.")
        expect(Bool.not(String.contains(errors, "private-fixture")), "The error log retained a signed URL, cookie, or resolver stdout.")
        text : String <- snapshot(log)
        expect(String.contains(text, "Second Song ∙ Fixture Artist"), "Playback failure did not advance the queue.")
        send(failed, "q")
    case InterruptRun{}:
      send(pipe, SCon{Char.from_u32(3), ""})
    case PlaybackRun{}:
      playback(pipe, log)
    case LyricsRun{kitty}:
      lyrics_panel(pipe, kitty, log)
    case CancelOpenRun{}:
      cancel_open(pipe, log, data)
    case MouseRun{}:
      mouse_panel(pipe, log, data)
    case MotionRun{}:
      motion_burst(pipe, log)
    case CacheExactRun{}:
      do IO<File>:
        selected : File <- first_song(pipe, log)
        playing : File <- send_playing(selected, log, "\r", "First Song")
        before : String <- snapshot(log)
        wait_log(700n, False{}, log, face_mark("▶"), String.length(before))
        send(playing, "q")
    case CacheSeedRun{}:
      do IO<File>:
        selected : File <- first_song(pipe, log)
        playing : File <- send_playing(selected, log, "\r", "First Song")
        before : String <- snapshot(log)
        wait_playhead(1800n, False{}, log, String.length(before), 11)
        send(playing, "q")
    case CacheSkipRun{}:
      skip_during_fill(pipe, log, data)
    case CacheOfflineRun{has_cover}:
      offline_cache(pipe, log, has_cover, False{})
    case CacheRecoverRun{}:
      offline_cache(pipe, log, True{}, True{})
    case PlaylistRecoverRun{}:
      playlist_cover(pipe, log, data)
    case CacheQuitRun{}:
      do IO<File>:
        selected : File <- first_song(pipe, log)
        playing : File <- start_cache(selected, log, data)
        send(playing, "q")
    case SinkFailureRun{}:
      sink_failure(pipe, log)
    case LeaseFailureRun{}:
      send(pipe, "x")
    case NormalRun{}:
      do IO<File>:
        next : File <- search_and_resize(pipe, log, tty)
        send(next, "q")
    case RestartRun{}:
      do IO<File>:
        next : File <- restart_library(pipe, log, data)
        send(next, "q")

def exit_code(workflow: Workflow) -> U32:
  match workflow:
    case InterruptRun{}:
      130
    case LeaseFailureRun{}:
      2
    case _:
      0

def initial_screen(workflow: Workflow) -> String:
  match workflow:
    case LeaseFailureRun{}:
      "size=106x35"
    case _:
      footer_placeholder_border(31n, Terminal.bg_index(0))

def match_stamp(pair: File & Result<&1, &1, U32 & String, List<&2, U32>>) -> IO(Unit):
  match pair:
    case (file, Done{0 <> 0 <> 0 <> 0 <> 0 <> 0 <> 0 <> 0 <> Nil{}}):
      File.close(file)
    case (file, _):
      do IO<Unit>:
        File.close(file)
        IO.die(Unit, 1, "An unqualified play was added to Recently Played or has an invalid cache header.")

def no_play_stamp(opened: Result<&1, &1, U32 & String, File>) -> IO(Unit):
  match opened:
    case Fail{(2, _)}:
      IO.pure(Unit, Unit{})
    case Fail{(code, cause)}:
      IO.die(Unit, code, cause)
    case Done{file}:
      do IO<Unit>:
        pair : File & Result<&1, &1, U32 & String, List<&2, U32>> <- File.read_at(file, 44, 8)
        match_stamp(pair)

def not_played(data: String) -> IO(Unit):
  do IO<Unit>:
    entry : Result<&1, &1, U32 & String, File> <- File.open(cache_file(data, ".wav"), "r")
    no_play_stamp(entry)

def after_exit(workflow: Workflow, +data: String) -> IO(Unit):
  match workflow:
    case NormalRun{}:
      do IO<Unit>:
        attempt : Maybe<&2, U32> <- bytes_at(data ++ ".cover-start")
        expect(Bool.not(Maybe.is_some(&2, U32, attempt)), "An unanswered graphics probe started a cover download.")
    case CacheExactRun{}:
      not_played(data)
    case PlaybackRun{}:
      not_played(data)
    case CacheQuitRun{}:
      do IO<Unit>:
        partial : Maybe<&2, U32> <- bytes_at(cache_file(data, ".part"))
        expect(Bool.not(at_least(partial, 0)), "Quit left an active cache fill.")
        +saved : Maybe<&2, U32> <- bytes_at(cache_file(data, ".wav"))
        expect(at_least(saved, 1) && Bool.not(at_least(saved, 100000)), "Quit discarded Recently Played or exposed incomplete PCM.")
    case _:
      IO.pure(Unit, Unit{})

def pointer_cleanup(workflow: Workflow, log: String) -> IO(Unit):
  match workflow:
    case MouseRun{}:
      do IO<Unit>:
        output : String <- snapshot(log)
        expect(String.contains(output, Palette.sequence("22;<") ++ Terminal.csi("<u") ++ Terminal.csi("?1003l")), "Quit during drag did not restore keyboard and pointer protocols before disabling mouse reports.")
    case _:
      IO.pure(Unit, Unit{})

def test(+setup: Setup, +workflow: Workflow) -> IO(Unit):
  match setup:
    case Setup{_, _, +fifo, +log, tty, +data}:
      do IO<Unit>:
        mk : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/mkfifo", [fifo], "", 1024, 1500))
        resize_reply(mk)

        pipe : File <- IO.try(File, File.open(fifo, "r+"))
        +joined : Chan(U32 & (String & String)) <- Chan.new(U32 & (String & String), 1)
        IO.spawn(Unit, open_pty(setup, sink_config(workflow), workflow, joined))
        await(log, initial_screen(workflow))

        sent : File <- exercise(workflow, pipe, log, tty, data)
        result : Poll<&1, &1, Maybe<&1, U32 & (String & String)>, Unit> <- Chan.try_recv(U32 & (String & String), joined, 35000)
        File.close(sent)
        status(result, exit_code(workflow))
        pointer_cleanup(workflow, log)
        after_exit(workflow, data)

def close_bytes(pair: File & Result<&1, &1, U32 & String, List<&2, U32>>) -> IO(List<&2, U32>):
  (file, result) = pair
  do IO<List<&2, U32>>:
    File.close(file)
    IO.pass(List<&2, U32>, result)

def read_bytes(path: String, offset: U32, length: U32) -> IO(List<&2, U32>):
  do IO<List<&2, U32>>:
    file : File <- IO.try(File, File.open(path, "r"))
    pair : File & Result<&1, &1, U32 & String, List<&2, U32>> <- File.read_at(file, offset, length)
    close_bytes(pair)

def little_endian(bytes: List<&2, U32>) -> U32:
  match bytes:
    case Nil{}:
      0
    case low <> rest:
      (low + 256 * little_endian(rest) : U32)

def same_bytes(a: List<&2, U32>, b: List<&2, U32>) -> Bool:
  match a b:
    case Nil{} Nil{}:
      True{}
    case x <> rest y <> tail:
      U32.is_eq(x, y) && same_bytes(rest, tail)
    case _ _:
      False{}

def cover_offset(wav: String) -> IO(U32):
  do IO<U32>:
    audio : List<&2, U32> <- read_bytes(wav, 2108, 4)
    return U32.add(2112, little_endian(audio))

def assert_art_bytes(+data: String) -> IO(Unit):
  do IO<Unit>:
    +expected : List<&2, U32> <- read_bytes(data ++ ".cover.png", 0, 4096)
    +actual : List<&2, U32> <- read_bytes(cache_file(data, ".art"), 0, 4096)
    expect(same_bytes(actual, expected), "Displayed cover's original bytes were not saved on disk.")

def assert_cover_bytes(+data: String) -> IO(Unit):
  do IO<Unit>:
    +wav : String = cache_file(data, ".wav")
    +end : U32 <- cover_offset(wav)
    +tag : List<&2, U32> <- read_bytes(wav, end, 4)
    size : List<&2, U32> <- read_bytes(wav, U32.add(end, 4), 4)
    +length : U32 = little_endian(size)
    expect(same_bytes(tag, [112, 99, 111, 118]), "Published WAV did not contain the pcov chunk.")
    expect(U32.is_gt(length, 8) && U32.is_lt(length, 4096), "Published cover length did not match the small fixture.")
    +expected : List<&2, U32> <- read_bytes(data ++ ".cover.png", 0, 4096)
    +actual : List<&2, U32> <- read_bytes(wav, U32.add(end, 8), length)
    expect(U32.is_eq(length, U32.from_nat(List.length(&2, U32, expected))) && same_bytes(actual, expected), "Cached cover did not preserve the original PNG bytes.")

def damage_cover(+wav: String) -> IO(Unit):
  do IO<Unit>:
    end : U32 <- cover_offset(wav)
    file : File <- IO.try(File, File.open(wav, "r+"))
    pair : File & Result<&1, &1, U32 & String, Unit> <- File.write_at(file, U32.add(end, 8), [0])
    saved : File <- write_result(pair)
    File.close(saved)

def le32(+value: U32) -> List<&2, U32>:
  [(value % 256 : U32), ((value / 256) % 256 : U32), ((value / 65536) % 256 : U32), (value / 16777216 : U32)]

def strip_cover(+wav: String) -> IO(U32):
  do IO<U32>:
    +end : U32 <- cover_offset(wav)
    file : File <- IO.try(File, File.open(wav, "r+"))
    header : File & Result<&1, &1, U32 & String, Unit> <- File.write_at(file, 4, le32(U32.sub(end, 8)))
    saved : File <- write_result(header)
    File.close(saved)
    result : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/truncate", ["-s", U32.show(end), "--", wav], "", 1024, 1500))
    resize_reply(result)
    return end

def oversize_cover(+wav: String) -> IO(Unit):
  do IO<Unit>:
    +end : U32 <- cover_offset(wav)
    +size : U32 = 2097154
    file : File <- IO.try(File, File.open(wav, "r+"))
    extended : File & Result<&1, &1, U32 & String, Unit> <- File.write_at(file, (end + size + 7 : U32), [0])
    padded : File <- write_result(extended)
    resized : File & Result<&1, &1, U32 & String, Unit> <- File.write_at(padded, U32.add(end, 4), List.append(&2, U32, le32(size), [137]))
    updated : File <- write_result(resized)
    header : File & Result<&1, &1, U32 & String, Unit> <- File.write_at(updated, 4, le32(U32.add(end, size)))
    saved : File <- write_result(header)
    File.close(saved)

def replay_cached(+binary: String, +fixtures: String, +base: String, data: String, +has_cover: Bool) -> IO(Unit):
  do IO<Unit>:
    +log : String = base ++ ".log"
    test(Setup{binary, fixtures, base ++ ".fifo", log, base ++ ".tty", data}, CacheOfflineRun{has_cover})
    curl_count(log, Bool.pick(Nat, has_cover, 0n, 1n), "Replay retried an artwork lookup or queried the catalog despite having saved art.")
    unexpected : Maybe<&2, U32> <- bytes_at(log ++ ".offline.unexpected-cover")
    catalog : Maybe<&2, U32> <- bytes_at(log ++ ".offline.cover-start")
    video : Maybe<&2, U32> <- bytes_at(log ++ ".offline.cover-second")
    expect(Bool.not(at_least(unexpected, 0) || at_least(catalog, 0) || at_least(video, 0)), "Offline replay downloaded art or accepted a nonmatching cover.")
    +output : String <- snapshot(log)
    expect(Bool.pick(Bool, has_cover, True{}, Bool.not(String.contains(output, cover_image(True{})))), "A corrupt or oversized cover rendered an image.")

def make_audio(path: String, seconds: String) -> IO(Unit):
  do IO<Unit>:
    result : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/ffmpeg", ["-nostdin", "-loglevel", "error", "-f", "lavfi", "-i", "sine=frequency=523.25:duration=" ++ seconds, "-c:a", "pcm_s16le", path], "", 8192, 4000))
    resize_reply(result)

def save_cover(path: String, filter: String) -> IO(Unit):
  do IO<Unit>:
    result : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/ffmpeg", ["-nostdin", "-loglevel", "error", "-y", "-f", "lavfi", "-i", filter, "-frames:v", "1", "-threads", "1", path], "", 8192, 4000))
    resize_reply(result)

def invalid_cover(path: String) -> IO(Unit):
  do IO<Unit>:
    file : File <- IO.try(File, File.open(path, "w"))
    data : File <- send(file, "This is not an image.")
    File.close(data)

def make_cover(+base: String) -> IO(Unit):
  do IO<Unit>:
    save_cover(base ++ ".cover.png", "color=red:s=80x40,drawbox=x=0:y=0:w=20:h=40:color=blue:t=fill,drawbox=x=60:y=0:w=20:h=40:color=blue:t=fill")
    invalid_cover(base ++ ".cover-bad")

def kitty_data(fields: List<&2, String>) -> String:
  match fields:
    case _ <> data <> Nil{}:
      data
    case _:
      ""

def kitty_pixels(frames: List<&2, String>) -> String:
  match frames:
    case Nil{}:
      ""
    case +packet <> rest:
      # These solid fixtures send the complete image in one Kitty packet.
      Bool.pick(String, String.starts_with(packet, cover_header(True{}, "280", "28", "14")), kitty_data(String.split(packet, ';')), kitty_pixels(rest))

def first_kitty_image(log: String) -> IO(String):
  do IO<String>:
    output : String <- snapshot(log)
    +payload : String = kitty_pixels(String.split(output, Char.from_u32(27)))
    expect(Bool.not(String.is_empty(payload)), "No Kitty cover payload to compare.")
    return payload

def recover_old_cover(+binary: String, +fixtures: String, +scratch: String, +data: String) -> IO(Unit):
  do IO<Unit>:
    +before : U32 <- strip_cover(cache_file(data, ".wav"))
    replay_cached(binary, fixtures, scratch ++ "/missing-cover", data, False{})

    save_cover(data ++ ".cover.png", "color=green:s=512x512")
    +online : String = scratch ++ "/recover-cover"
    test(Setup{binary, fixtures, online ++ ".fifo", online ++ ".log", online ++ ".tty", data}, CacheRecoverRun{})
    curl_count(online ++ ".log", 1n, "History did not make exactly one song lookup for missing artwork.")
    assert_art_bytes(data)
    +rendered : String <- first_kitty_image(online ++ ".log")
    +offline : String = scratch ++ "/recovered-offline"
    replay_cached(binary, fixtures, offline, data, True{})
    retained : String <- first_kitty_image(offline ++ ".log")
    expect(String.eq(retained, rendered), "Reopening History offline changed the original cover.")
    size : Maybe<&2, U32> <- bytes_at(cache_file(data, ".wav"))
    expect(U32.is_eq(Maybe.default(&2, U32, size, 0), before), "Cover recovery rewrote the older WAV.")

def check_saved_covers(+binary: String, +fixtures: String, +scratch: String, +data: String) -> IO(Unit):
  do IO<Unit>:
    assert_art_bytes(data)
    assert_cover_bytes(data)
    +seed : String = scratch ++ "/history-seed"
    test(Setup{binary, fixtures, seed ++ ".fifo", seed ++ ".log", seed ++ ".tty", data}, CacheSeedRun{})
    attempts : Maybe<&2, U32> <- bytes_at(data ++ ".cover-start")
    expect(U32.is_eq(Maybe.default(&2, U32, attempts, 0), 1), "WAV fill downloaded a cover the display had already saved.")
    replay_cached(binary, fixtures, scratch ++ "/offline", data, True{})

    moved : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/mv", ["--", cache_file(data, ".art"), scratch ++ "/old-art.png"], "", 1024, 1500))
    resize_reply(moved)
    replay_cached(binary, fixtures, scratch ++ "/embedded", data, True{})
    +saved : String = cache_file(data, ".wav")
    damage_cover(saved)
    replay_cached(binary, fixtures, scratch ++ "/corrupt", data, False{})
    oversize_cover(saved)
    replay_cached(binary, fixtures, scratch ++ "/oversize-cover", data, False{})
    recover_old_cover(binary, fixtures, scratch, data)

def cover_workflows(+binary: String, +fixtures: String, +scratch: String) -> IO(Unit):
  do IO<Unit>:
    make_cover(scratch ++ "/kitty")
    make_audio(scratch ++ "/kitty.wav", "600")
    test(Setup{binary, fixtures, scratch ++ "/kitty.fifo", scratch ++ "/kitty.log", scratch ++ "/kitty.tty", scratch ++ "/kitty"}, KittyCoverRun{})
    make_cover(scratch ++ "/sixel")
    make_audio(scratch ++ "/sixel.wav", "600")
    test(Setup{binary, fixtures, scratch ++ "/sixel.fifo", scratch ++ "/sixel.log", scratch ++ "/sixel.tty", scratch ++ "/sixel"}, SixelCoverRun{})
    +ended : String = scratch ++ "/ended-cover"
    make_cover(ended)
    make_audio(ended ++ ".wav", "2.5")
    release_gate(ended ++ ".cover-go")
    release_gate(ended ++ ".cover-second-go")
    test(Setup{binary, fixtures, ended ++ ".fifo", ended ++ ".log", ended ++ ".tty", ended}, EndedCoverRun{})
    attempts : Maybe<&2, U32> <- bytes_at(ended ++ ".cover-start")
    expect(U32.is_eq(Maybe.default(&2, U32, attempts, 0), 6), "Cover transfer did not recover after five transient failures.")
    +fault : String = scratch ++ "/retry-fault"
    test(Setup{binary, fixtures, fault ++ ".fifo", fault ++ ".log", fault ++ ".tty", fault}, RetryFaultRun{})

def app_menu_workflows(+binary: String, +fixtures: String, +scratch: String) -> IO(Unit):
  do IO<Unit>:
    +data : String = scratch ++ "/app-menu"
    test(Setup{binary, fixtures, data ++ ".fifo", data ++ ".log", data ++ ".tty", data}, AppMenuRun{})
    +file : String = data ++ "/playtone/library.json"
    +before : String <- snapshot(file)
    +fixture : String <- snapshot("tests/fixtures/drift_playlists.json")
    source : String <- snapshot(drift_source(data))
    expect(String.eq(source, fixture), "Import changed Drift's source file.")
    test(Setup{binary, fixtures, data ++ "-again.fifo", data ++ "-again.log", data ++ "-again.tty", data}, ImportAgainRun{})
    +after : String <- snapshot(file)
    expect(String.eq(before, after) && Bool.not(String.contains(after, "Duplicate title")), "Reimport changed stored memberships or metadata.")

def cancel_open_workflow(binary: String, fixtures: String, +data: String) -> IO(Unit):
  do IO<Unit>:
    make_audio(data ++ ".wav", "600")
    test(Setup{binary, fixtures, data ++ ".fifo", data ++ ".log", data ++ ".tty", data}, CancelOpenRun{})

def lyrics_case(+binary: String, fixtures: String, +data: String, kitty: Bool) -> IO(Unit):
  do IO<Unit>:
    make_audio(data ++ ".wav", "600")
    make_cover(data)
    release_gate(data ++ ".cover-go")
    release_gate(data ++ ".cover-second-go")
    test(Setup{binary, fixtures, data ++ ".fifo", data ++ ".log", data ++ ".tty", data}, LyricsRun{kitty})

def lyrics_workflow(+binary: String, +fixtures: String, +data: String) -> IO(Unit):
  do IO<Unit>:
    lyrics_case(binary, fixtures, data ++ "-kitty", True{})
    lyrics_case(binary, fixtures, data ++ "-sixel", False{})

def args(args: List<String>) -> IO(Unit):
  match args:
    case _ <> binary <> fixtures <> scratch <> "--lyrics" <> Nil{}:
      do IO<Unit>:
        lyrics_workflow(binary, fixtures, scratch ++ "/lyrics")
        IO.print("LRCLIB lyrics PTY integration test passed.")
    case _ <> binary <> fixtures <> +scratch <> "--library-click" <> Nil{}:
      do IO<Unit>:
        +data : String = scratch ++ "/data"
        test(Setup{binary, fixtures, scratch ++ "/normal.fifo", scratch ++ "/normal.log", scratch ++ "/normal.tty", data}, NormalRun{})
        test(Setup{binary, fixtures, scratch ++ "/restart.fifo", scratch ++ "/restart.log", scratch ++ "/restart.tty", data}, RestartRun{})
        IO.print("Library single-click PTY integration tests passed.")
    case _ <> binary <> fixtures <> +scratch <> "--audio-engine" <> Nil{}:
      do IO<Unit>:
        +play : String = scratch ++ "/playback"
        make_audio(play ++ ".wav", "600")
        test(Setup{binary, fixtures, play ++ ".fifo", play ++ ".log", play ++ ".tty", play}, PlaybackRun{})
        cancel_open_workflow(binary, fixtures, scratch ++ "/cancel-open")
        +sink : String = scratch ++ "/sink-failure"
        make_audio(sink ++ ".wav", "16")
        test(Setup{binary, fixtures, sink ++ ".fifo", sink ++ ".log", sink ++ ".tty", sink}, SinkFailureRun{})
        IO.print("AudioEngine playback PTY integration tests passed.")
    case _ <> binary <> fixtures <> scratch <> "--app-menu" <> Nil{}:
      app_menu_workflows(binary, fixtures, scratch)
    case _ <> binary <> fixtures <> +scratch <> "--playlist-copy" <> Nil{}:
      do IO<Unit>:
        +copy : String = scratch ++ "/copy"
        test(Setup{binary, fixtures, copy ++ ".fifo", copy ++ ".log", copy ++ ".tty", copy}, PlaylistCopyRun{})
        IO.print("Playlist copy PTY integration tests passed.")
    case _ <> binary <> fixtures <> +scratch <> "--paging-only" <> Nil{}:
      do IO<Unit>:
        +paging : String = scratch ++ "/paging"
        test(Setup{binary, fixtures, paging ++ ".fifo", paging ++ ".log", paging ++ ".tty", paging}, PagingRun{})
        IO.print("Playlist paging PTY integration tests passed.")
    case _ <> binary <> fixtures <> +scratch <> "--playlist-recover-only" <> Nil{}:
      do IO<Unit>:
        +data : String = scratch ++ "/playlist-art"
        make_audio(data ++ ".wav", "600")
        make_cover(data)
        test(Setup{binary, fixtures, data ++ ".fifo", data ++ ".log", data ++ ".tty", data}, PlaylistRecoverRun{})
        assert_art_bytes(data)
        IO.print("Playlist artwork recovery PTY integration test passed.")
    case _ <> binary <> fixtures <> +scratch <> "--mouse-panel" <> Nil{}:
      do IO<Unit>:
        +data : String = scratch ++ "/data"
        make_audio(data ++ ".wav", "600")
        test(Setup{binary, fixtures, scratch ++ "/mouse.fifo", scratch ++ "/mouse.log", scratch ++ "/mouse.tty", data}, MouseRun{})
        IO.print("Mouse panel PTY integration tests passed.")
    case _ <> binary <> fixtures <> +scratch <> "--motion" <> Nil{}:
      test(Setup{binary, fixtures, scratch ++ "/motion.fifo", scratch ++ "/motion.log", scratch ++ "/motion.tty", scratch ++ "/motion"}, MotionRun{})
    case _ <> binary <> fixtures <> +scratch <> "--cache-seed" <> Nil{}:
      do IO<Unit>:
        +data : String = scratch ++ "/data"
        make_audio(data ++ ".wav", "600")
        test(Setup{binary, fixtures, scratch ++ "/cache-seed.fifo", scratch ++ "/cache-seed.log", scratch ++ "/cache-seed.tty", data}, CacheSeedRun{})
        IO.print("Cache seed PTY integration test passed.")
    case _ <> binary <> fixtures <> scratch <> "--covers" <> Nil{}:
      do IO<Unit>:
        cover_workflows(binary, fixtures, scratch)
        IO.print("Fullscreen cover PTY integration tests passed.")
    case _ <> +binary <> +fixtures <> +scratch <> Nil{}:
      do IO<Unit>:
        +data : String = scratch ++ "/data"
        app_menu_workflows(binary, fixtures, scratch)
        +copy : String = scratch ++ "/copy"
        test(Setup{binary, fixtures, copy ++ ".fifo", copy ++ ".log", copy ++ ".tty", copy}, PlaylistCopyRun{})
        test(Setup{binary, fixtures, scratch ++ "/normal.fifo", scratch ++ "/normal.log", scratch ++ "/normal.tty", data}, NormalRun{})
        test(Setup{binary, fixtures, scratch ++ "/oversized.fifo", scratch ++ "/oversized.log", scratch ++ "/oversized.tty", data}, OversizedPlaylistRun{})
        test(Setup{binary, fixtures, scratch ++ "/paging.fifo", scratch ++ "/paging.log", scratch ++ "/paging.tty", data}, PagingRun{})
        test(Setup{binary, fixtures, scratch ++ "/colors.fifo", scratch ++ "/colors.log", scratch ++ "/colors.tty", data}, ColorRun{})
        cover_workflows(binary, fixtures, scratch)
        test(Setup{binary, fixtures, scratch ++ "/restart.fifo", scratch ++ "/restart.log", scratch ++ "/restart.tty", data}, RestartRun{})
        test(Setup{binary, fixtures, scratch ++ "/interrupt.fifo", scratch ++ "/interrupt.log", scratch ++ "/interrupt.tty", data}, InterruptRun{})
        make_audio(data ++ ".wav", "600")
        test(Setup{binary, fixtures, scratch ++ "/playback.fifo", scratch ++ "/playback.log", scratch ++ "/playback.tty", data}, PlaybackRun{})
        cancel_open_workflow(binary, fixtures, scratch ++ "/cancel-open")
        lyrics_workflow(binary, fixtures, scratch ++ "/lyrics")
        +mouse_data : String = scratch ++ "/mouse-data"
        make_audio(mouse_data ++ ".wav", "600")
        test(Setup{binary, fixtures, scratch ++ "/mouse.fifo", scratch ++ "/mouse.log", scratch ++ "/mouse.tty", mouse_data}, MouseRun{})
        test(Setup{binary, fixtures, scratch ++ "/motion.fifo", scratch ++ "/motion.log", scratch ++ "/motion.tty", data}, MotionRun{})
        test(Setup{binary, fixtures, scratch ++ "/sink-failure.fifo", scratch ++ "/sink-failure.log", scratch ++ "/sink-failure.tty", data}, SinkFailureRun{})
        test(Setup{fixtures ++ "/lease", fixtures, scratch ++ "/lease-failure.fifo", scratch ++ "/lease-failure.log", scratch ++ "/lease-failure.tty", data}, LeaseFailureRun{})
        make_audio(scratch ++ "/exact.wav", "10")
        test(Setup{binary, fixtures, scratch ++ "/exact.fifo", scratch ++ "/exact.log", scratch ++ "/exact.tty", scratch ++ "/exact"}, CacheExactRun{})
        +skip : String = scratch ++ "/skip"
        make_audio(skip ++ ".wav", "600")
        save_cover(skip ++ ".cover.png", "color=red:s=80x40")
        release_gate(skip ++ ".cover-go")
        release_gate(skip ++ ".cover-second-go")
        invalid_cover(skip ++ ".cover-bad")
        test(Setup{binary, fixtures, skip ++ ".fifo", skip ++ ".log", skip ++ ".tty", skip}, CacheSkipRun{})
        check_saved_covers(binary, fixtures, scratch, skip)
        +playlist : String = scratch ++ "/playlist-art"
        make_audio(playlist ++ ".wav", "600")
        make_cover(playlist)
        test(Setup{binary, fixtures, playlist ++ ".fifo", playlist ++ ".log", playlist ++ ".tty", playlist}, PlaylistRecoverRun{})
        assert_art_bytes(playlist)
        make_audio(scratch ++ "/close.wav", "600")
        test(Setup{binary, fixtures, scratch ++ "/close.fifo", scratch ++ "/close.log", scratch ++ "/close.tty", scratch ++ "/close"}, CacheQuitRun{})
        IO.print("Fullscreen PTY integration tests passed.")
    case _:
      IO.die(Unit, 2, "Pass the Playtone executable, curl fixture directory, and an empty scratch directory, all as absolute paths. Append --app-menu, --covers, or --motion to run only those tests.")

def main() -> IO(Unit):
  do IO<Unit>:
    values : List<String> <- IO.args()
    args(values)
