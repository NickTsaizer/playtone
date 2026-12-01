import Base
import ../src/color.bend as Color
import ../src/terminal.bend as Terminal

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}:
      IO.pure(Unit, Unit{})
    case False{}:
      IO.die(Unit, 1, label)

def escape(rest: String) -> String:
  SCon{Char.from_u32(27), rest}

def fixture_path(fixtures: String) -> String:
  "PATH=" ++ fixtures ++ ":/usr/bin:/bin"

def launch(+fixtures: String, config: String, binary: String, options: List<String>, stdin: String) -> IO(U32 & (String & String)):
  IO.try(U32 & (String & String), Process.run("/usr/bin/env", fixture_path(fixtures) <> ("XDG_DATA_HOME=" ++ fixtures) <> ("ALSA_CONFIG_PATH=" ++ config) <> binary <> options, stdin, 8192, 5000))

def plain(result: U32 & (String & String)) -> IO(Unit):
  (status, (+out, err)) = result
  do IO<Unit>:
    expect(U32.is_eq(status, 0) && String.is_empty(err), "plain CLI did not exit cleanly on EOF")
    expect(String.contains(out, "Playtone / engine prototype"), "plain CLI has no preview")
    expect(String.contains(out, "Commands: search QUERY, play TRACK_ID, stop, play, help, quit."), "help command not rendered")
    expect(String.contains(out, "Unknown command."), "malformed command not rejected")
    expect(Bool.not(String.contains(out, escape(""))), "plain CLI emitted an escape sequence")

def redirected(result: U32 & (String & String)) -> IO(Unit):
  (status, (+out, err)) = result
  do IO<Unit>:
    expect(U32.is_eq(status, 0) && String.is_empty(err), "CLI failed instead of showing solid colors without a palette")
    expect(String.contains(out, "Over terminal red (slot 1)"), "red matrix missing")
    expect(String.contains(out, "Over terminal green (slot 2)"), "green matrix missing")
    expect(String.contains(out, "Over terminal default background"), "default background matrix missing")
    expect(String.contains(out, "0%  10% 20% 30% 40% 50% 60% 70% 80% 90% 100%"), "transparency labels missing or out of order")
    expect(String.contains(out, "4 Blue             " ++ escape("[44m    ") ++ escape("[49m -- ")), "unavailable RGB changed solid ANSI blue")
    expect(String.contains(out, "15 Bright white"), "matrix omitted the last ANSI color")
    expect(String.contains(out, escape("[41m    ") ++ escape("[49m\n")), "red matrix does not end in ANSI red")
    expect(String.contains(out, escape("[42m    ") ++ escape("[49m\n")), "green matrix does not end in ANSI green")
    expect(String.contains(out, escape("[49m    ") ++ escape("[49m\n")), "default matrix does not end in terminal default background")
    expect(Bool.not(String.contains(out, escape("]4;"))) && Bool.not(String.contains(out, escape("]11;"))), "CLI sent a color query to redirected output")
    expect(Bool.not(String.contains(out, escape("[48;2;"))), "CLI invented a blend without a palette")

def tie(result: Maybe<&2, String>) -> IO(Unit):
  match result:
    case Some{code}:
      expect(String.eq(code, escape("[40m")), "palette tie must choose the lowest slot")
    case None{}:
      IO.die(Unit, 1, "palette tie produced no color")

def matrix_blends() -> IO(Unit):
  do IO<Unit>:
    +palette : Color.Palette = [None{}, Some{Color.RGB{160, 100, 50}}, Some{Color.RGB{0, 200, 20}}, None{}, Some{Color.RGB{50, 161, 190}}]
    +default_bg : Maybe<&2, Color.Rgb> = Some{Color.RGB{10, 20, 30}}
    +out : String = Terminal.splash(Terminal.Truecolor{}, palette, default_bg)
    expect(String.contains(out, escape("[48;2;105;131;120m    ")), "red matrix is missing the 50% blue blend")
    expect(String.contains(out, escape("[48;2;25;181;105m    ")), "green matrix is missing the 50% blue blend")
    expect(String.contains(out, escape("[48;2;30;91;110m    ")), "default matrix is missing the 50% blue blend")
    expect(String.contains(out, escape("[48;2;72;149;162m    ")), "20% transparency must retain 80% of the foreground")
    partial : String = Terminal.matrix("Default", Terminal.Truecolor{}, palette, Color.Default{None{}})
    expect(Bool.not(String.contains(partial, escape("[48;2;"))), "missing default RGB must leave only the endpoints")

def bad_line(result: U32 & (String & String)) -> IO(Unit):
  (status, (out, err)) = result
  do IO<Unit>:
    expect(U32.is_eq(status, 2) && String.contains(err, "Terminal input:"), "unterminated command was not rejected")
    expect(Bool.not(String.contains(out, "Sound:")), "unterminated command started playback")

def bad_option(result: U32 & (String & String)) -> IO(Unit):
  (status, (out, err)) = result
  expect(U32.is_eq(status, 2) && String.is_empty(out) && String.contains(err, "Usage: playtone"), "unknown option did not report usage")

def help(result: U32 & (String & String)) -> IO(Unit):
  (status, (+out, err)) = result
  expect(U32.is_eq(status, 0) && String.is_empty(err) && String.contains(out, "With no arguments, open fullscreen.") && Bool.not(String.contains(out, "--tui")), "Help did not describe the fullscreen default.")

def tui_redirected(result: U32 & (String & String)) -> IO(Unit):
  (status, (out, err)) = result
  expect(U32.is_eq(status, 1) && String.is_empty(out) && String.contains(err, "Fullscreen needs a shared foreground terminal"), "Fullscreen changed a redirected stream or accepted it as a terminal.")

def tone(result: U32 & (String & String)) -> IO(Unit):
  (status, (out, err)) = result
  do IO<Unit>:
    expect(U32.is_eq(status, 0) && String.is_empty(err), "test tone failed on the ALSA null sink")
    expect(String.eq(out, "Sound: loading test tone.\nSound: playing test tone.\nSound: finished.\n"), "test tone did not load, play, and finish")

def bad_audio(result: U32 & (String & String)) -> IO(Unit):
  (status, (out, err)) = result
  do IO<Unit>:
    expect(U32.is_eq(status, 1) && String.contains(err, "Audio.open: no audio output"), "audio open failure was not reported")
    expect(Bool.not(String.contains(out, "Sound: playing")), "failed audio startup claimed to play")

def fixture_status(result: U32 & (String & String)) -> IO(Unit):
  (code, (_, err)) = result
  expect(U32.is_eq(code, 0) && String.is_empty(err), "Could not generate local WAV fixture with FFmpeg.")

def make_audio(path: String) -> IO(Unit):
  do IO<Unit>:
    r : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("ffmpeg", ["-nostdin", "-hide_banner", "-loglevel", "error", "-y", "-f", "lavfi", "-i", "sine=frequency=523.25:duration=0.3", "-c:a", "pcm_s16le", path], "", 8192, 5000))
    fixture_status(r)

def local_audio(result: U32 & (String & String)) -> IO(Unit):
  (code, (+out, err)) = result
  expect(U32.is_eq(code, 0) && String.is_empty(err) && String.eq(out, "Sound: loading local audio.\nSound: playing local audio.\nSound: finished.\n"), "Native decoder and sink did not complete local playback.")

def invalid_track(result: U32 & (String & String)) -> IO(Unit):
  (code, (+out, err)) = result
  expect(U32.is_eq(code, 2) && String.is_empty(out) && String.contains(err, "11-character"), "Invalid track ID was not rejected before launching playback.")

def missing_audio(result: U32 & (String & String)) -> IO(Unit):
  (code, (+out, err)) = result
  expect(U32.is_eq(code, 1) && String.eq(out, "Sound: loading local audio.\n") && String.contains(err, "FFmpeg could not open the audio:"), "Decoder failure was not reported before playing.")

def run_search(fixtures: String, binary: String, query: String, ipv6: String) -> IO(U32 & (String & String)):
  IO.try(U32 & (String & String), Process.run("/usr/bin/env", [fixture_path(fixtures), "PLAYTONE_TEST_IPV6=" ++ ipv6, binary, "--search", query], "", 8192, 5000))

def search_success(result: U32 & (String & String), expected: String) -> IO(Unit):
  (code, (+out, err)) = result
  expect(U32.is_eq(code, 0) && String.is_empty(err) && String.eq(String.trim_end(out), expected), "Search result or IPv4 retry notice did not match.")

def search_error(result: U32 & (String & String), expected: String) -> IO(Unit):
  (code, (+out, err)) = result
  expect(U32.is_eq(code, 1) && String.is_empty(out) && String.eq(String.trim_end(err), expected), "Search did not preserve its transport failure (or retried when it should not).")

def search_empty_ipv6_fallback(result: U32 & (String & String)) -> IO(Unit):
  (code, (+out, err)) = result
  do IO<Unit>:
    expect(U32.is_eq(code, 0) && String.is_empty(err), "An empty IPv6 response was not retried successfully over IPv4.")
    expect(String.contains(out, "Search: IPv4 fallback used."), "Empty IPv6 response did not expose the IPv4 fallback notice.")
    expect(String.contains(out, "ABCDEFGHIJK  IPv4 Fallback Song / Fixture Artist"), "The tracks returned by IPv4 were not shown after the empty IPv6 response.")

def http_attempts(pair: File & Result<&1, &1, U32 & String, String>, expected: Nat) -> IO(Unit):
  (file, result) = pair
  do IO<Unit>:
    File.close(file)
    trace : String <- IO.try(String, IO.pure(Result<&1, &1, U32 & String, String>, result))
    expect(Nat.is_eq(List.length(&2, String, String.lines(String.trim_end(trace))), expected), "Unexpected retry count for an HTTP error.")

def search_http(+fixtures: String, +binary: String) -> IO(Unit):
  do IO<Unit>:
    +path : String = binary ++ ".http-attempts"
    empty : File <- IO.try(File, File.open(path, "w"))
    File.close(empty)
    +setting : String = "PLAYTONE_TEST_CURL_LOG=" ++ path
    busy : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/env", [fixture_path(fixtures), "PLAYTONE_TEST_IPV6=no", setting, binary, "--search", "http-busy"], "", 8192, 5000))
    search_error(busy, "Search: YouTube Music search failed (curl exit 22): curl: (22) The requested URL returned error: 503")
    busy_file : File <- IO.try(File, File.open(path, "r"))
    busy_lines : File & Result<&1, &1, U32 & String, String> <- File.read(busy_file, 8192)
    http_attempts(busy_lines, 6n)
    denied : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/env", [fixture_path(fixtures), "PLAYTONE_TEST_IPV6=no", setting, binary, "--search", "http-denied"], "", 8192, 5000))
    search_error(denied, "Search: YouTube Music search failed (curl exit 22): curl: (22) The requested URL returned error: 403")
    file : File <- IO.try(File, File.open(path, "r"))
    lines : File & Result<&1, &1, U32 & String, String> <- File.read(file, 8192)
    http_attempts(lines, 7n)

def search_suite(+binaries: String, +binary: String) -> IO(Unit):
  do IO<Unit>:
    direct : U32 & (String & String) <- run_search(binaries, binary, "direct-ok", "yes")
    search_success(direct, "Search: IPv4 fallback used.\nSearch: no songs found.")
    empty_ipv6 : U32 & (String & String) <- run_search(binaries, binary, "empty-ipv6", "yes")
    search_empty_ipv6_fallback(empty_ipv6)
    no_ipv6 : U32 & (String & String) <- run_search(binaries, binary, "direct-ipv4", "no")
    search_success(no_ipv6, "Search: no songs found.")
    empty_probe : U32 & (String & String) <- run_search(binaries, binary, "direct-ipv4", "empty")
    search_success(empty_probe, "Search: no songs found.")
    recovered : U32 & (String & String) <- run_search(binaries, binary, "retry-ok", "yes")
    search_success(recovered, "Search: IPv4 fallback used.\nSearch: no songs found.")
    +eof : String = "Search: YouTube Music search failed (curl exit 35): curl: (35) TLS connect error: unexpected eof while reading"
    failed : U32 & (String & String) <- run_search(binaries, binary, "retry-fails", "yes")
    search_error(failed, eof ++ "; IPv4 retry failed: YouTube Music search failed (curl exit 28): curl: (28) IPv4 connection timed out")
    ipv4 : U32 & (String & String) <- run_search(binaries, binary, "ipv4-eof", "no")
    search_error(ipv4, eof)
    tls : U32 & (String & String) <- run_search(binaries, binary, "bad-certificate", "yes")
    search_error(tls, "Search: YouTube Music search failed (curl exit 60): curl: (60) SSL certificate problem")
    search_http(binaries, binary)

def without_log(+binary: String, +sink: String, +wav: String) -> IO(Unit):
  do IO<Unit>:
    +state : String = "XDG_STATE_HOME=" ++ wav
    +audio : String = "ALSA_CONFIG_PATH=" ++ sink
    success : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/env", [state, audio, binary, "--play-file", wav], "", 8192, 5000))
    local_audio(success)
    failure : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("/usr/bin/env", [state, audio, binary, "--play-file", wav ++ "/not-a-file"], "", 8192, 5000))
    missing_audio(failure)

def suite(+binary: String, +fixtures: String) -> IO(Unit):
  do IO<Unit>:
    +sink : String = "tests/fixtures/alsa-null.conf"
    p : U32 & (String & String) <- launch(fixtures, sink, binary, ["--plain"], "help\n" ++ escape("[0m\n"))
    plain(p)
    a : U32 & (String & String) <- launch(fixtures, sink, binary, ["--ansi"], "quit\n")
    redirected(a)
    t : U32 & (String & String) <- launch(fixtures, sink, binary, ["--truecolor"], "quit\n")
    redirected(t)
    matrix_blends()
    tie(Terminal.background(Terminal.Ansi{}, Color.Mixed{Color.RGB{64, 0, 0}}, Some{Color.RGB{0, 0, 0}} <> Some{Color.RGB{128, 0, 0}} <> List.replicate(Maybe<&2, Color.Rgb>, 14n, Some{Color.RGB{255, 255, 255}})))
    l : U32 & (String & String) <- launch(fixtures, sink, binary, ["--plain"], "play")
    bad_line(l)
    o : U32 & (String & String) <- launch(fixtures, sink, binary, ["--bad-option"], "")
    bad_option(o)
    r : U32 & (String & String) <- launch(fixtures, sink, binary, [], "")
    tui_redirected(r)
    obsolete : U32 & (String & String) <- launch(fixtures, sink, binary, ["--tui"], "")
    bad_option(obsolete)
    usage : U32 & (String & String) <- launch(fixtures, sink, binary, ["--help"], "")
    help(usage)
    s : U32 & (String & String) <- launch(fixtures, sink, binary, ["--tone"], "")
    tone(s)
    f : U32 & (String & String) <- launch(fixtures, "/dev/null", binary, ["--tone"], "")
    bad_audio(f)
    +wav : String = binary ++ ".fixture.wav"
    make_audio(wav)
    local : U32 & (String & String) <- launch(fixtures, sink, binary, ["--play-file", wav], "")
    local_audio(local)
    invalid : U32 & (String & String) <- launch(fixtures, sink, binary, ["--play-id", "short"], "")
    invalid_track(invalid)
    missing : U32 & (String & String) <- launch(fixtures, sink, binary, ["--play-file", wav ++ "/not-a-file"], "")
    missing_audio(missing)
    without_log(binary, sink, wav)
    search_suite(fixtures, binary)
    IO.print("CLI integration tests passed.")

def args(values: List<String>) -> IO(Unit):
  match values:
    case _ <> binary <> fixtures <> Nil{}:
      suite(binary, fixtures)
    case _:
      IO.die(Unit, 2, "Pass the Playtone executable and the directory containing the curl fixture.")

def main() -> IO(Unit):
  do IO<Unit>:
    values : List<String> <- IO.args()
    args(values)
