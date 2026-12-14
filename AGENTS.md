# Playtone

> **Status: work in progress.** The interface and behavior may change without notice. This is not a stable release.

Playtone is a terminal audio player written in Bend2. The Linux prototype searches YouTube Music, shows cover links, and plays selected tracks through its native audio engine. YouTube Music access is unofficial and can break or be blocked. There is no `mpv`, browser handoff, or browser sign-in. This is not yet v1. See [the design](docs/design.md) and the [v1 contract](docs/v1.md).

## Build and verify

Use [Bend 2.0.41](https://github.com/bendlang/bend/releases/tag/v2.0.41), Make, Clang, `pkg-config`, and development packages for ALSA and FFmpeg (`libavformat` 61.7.100 or later, `libavcodec`, `libavutil`, `libswresample`, and `libswscale`). Cover rendering also links `libcurl`, `libsixel`, and `zlib`. Word-synced lyrics use libyaml (`yaml-0.1` in `pkg-config`). Run `make` from the project root to build `build/playtone`. Use `make BEND=/path/to/bend` if your Bend 2.0.41 binary is not on `PATH`. Do not set `JSC_maxPerThreadStackUsage` for the commands below: on Bend 2.0.41 it makes `PROOF.bend --verdict` overflow its stack. Run the verdict with a larger thread stack instead: `(ulimit -s 65536; bend PROOF.bend --verdict)`. Under memory pressure on this machine it can still overflow; then limit cores as well: `(ulimit -s 65536; taskset -c 0-3 bend PROOF.bend --verdict)`.

YouTube Music needs `curl` and `yt-dlp` on `PATH`. Playtone decodes audio in-process using the system FFmpeg libraries. It does not launch the `ffmpeg` command or pass PCM through a socket. The tests need the `ffmpeg` command to generate fixture files. Run these commands from the project root:

```sh
(ulimit -s 65536; bend PROOF.bend --verdict)
bend tests/core.bend
bend tests/audio.bend
bend tests/music.bend
bend tests/layout.bend
bend tests/keys.bend
bend tests/frame.bend
bend tests/artwork.bend
bend tests/queue.bend
bend tests/catalog.bend
bend tests/library.bend
bend tests/favorite_artists.bend
bend tests/library_menu.bend
bend tests/controls.bend
bend tests/lyrics.bend
bend tests/player_panel.bend
bend tests/dashboard.bend
bend tests/playback_policy.bend
build=$(mktemp -d)
make BUILD="$build" "$build/playtone" "$build/playtone-fixture" "$build/decoder-tests" "$build/cache-tests" "$build/error-log-tests" "$build/tui-lease" "$build/lyrics-provider-tests"
XDG_STATE_HOME="$(mktemp -d)" "$build/lyrics-provider-tests"
bend tests/history.bend -o "$build/history-tests" && "$build/history-tests"
bend tests/navigation.bend -o "$build/navigation-tests" && "$build/navigation-tests"
bend tests/session_queue.bend -o "$build/session-queue-tests" && "$build/session-queue-tests"
XDG_STATE_HOME=$(mktemp -d) "$build/error-log-tests"
bend tests/cli.bend -o "$build/playtone-cli-tests"
mkdir "$build/fixtures"
bend tests/fixtures/search_curl.bend -o "$build/fixtures/curl"
make BUILD="$build" catalog-port-tests "$build/catalog-provider-tests"
PATH="$build/fixtures:$PATH" XDG_STATE_HOME="$build/test-state" "$build/catalog-provider-tests"
"$build/playtone-cli-tests" "$build/playtone" "$build/fixtures"
bend tests/library_ports.bend
bend tests/library_io.bend -o "$build/playtone-library-tests"
"$build/playtone-library-tests" "$(mktemp -d)"
bend tests/library_service.bend -o "$build/playtone-library-service-tests"
"$build/playtone-library-service-tests" "$(mktemp -d)"
bend tests/tui_cli.bend -o "$build/playtone-tui-tests"
mkdir "$build/tui-fixtures"
bend tests/fixtures/search_curl.bend -o "$build/tui-fixtures/curl"
bend tests/fixtures/media.bend -o "$build/tui-fixtures/yt-dlp"
cp "$build/tui-lease" "$build/tui-fixtures/lease"
"$build/playtone-tui-tests" "$build/playtone-fixture" "$build/tui-fixtures" "$(mktemp -d)"
```

`LAWS.bend` states pure invariants across artwork selection, color blending, playback generations, audio refill and listened-time thresholds, catalog parsing and activation, library membership and favorite-artist ordering, navigation history, duration parsing, layout breakpoints, Unicode cell widths, terminal text and palette parsing, input decoding and mouse routing, result-row and pointer-region selection, graphics capability replies, Drift import parsing, artwork scheduling, retry policy, app-menu state, shuffle epoch visiting, recommendation sampler cooldown and head picks, music cloud counting, dashboard geometry and weights, one-only repeat cycling for streaming radio, and hash-selected dashboard orbit dots. `PROOF.bend` checks those laws. Network, filesystem, terminal-device, decoder, and audio-device effects remain covered by integration tests. Other tests check the library and device boundaries. The CLI tests use a local WAV, ALSA's null sink, and a curl fixture for search transport errors. They do not play sound on your speakers or use the network. The null sink does not measure real-time playback stability. The fullscreen tests use util-linux `script` to run Playtone on a PTY. They check typed search and browse, single-click Library opening, single-click result selection, double-click result playback and navigation, history without requerying, persistent library edits, resize, keyboard and mouse playback controls, and terminal restoration after quit, Ctrl-C, and an audio-open failure. The app menu tests cover keyboard and mouse input, import failures, a repeat import after restart, and clean quit from the menu. A separate PTY run checks restoration when the terminal lease ends with an error. The test binary maps fixture URLs to local audio and cover files at link time. It uses the same decoding and playback code with ALSA's null sink. The cover tests exercise Kitty and Sixel replies, disk reuse after a selection change, stale results, missing and invalid images, resize, and cleanup. They also check that changing the selected item does not redraw or remove the playing track’s cover. A burst test sends 1,200 hover reports and checks that the following click, keyboard input, and pointer update still take effect.

On Linux with a running PipeWire session and the ALSA PipeWire module, run the paced stream test below. It captures the frames sent through ALSA's file plugin. It does not verify hardware drain or hardware underruns.

```sh
bend tests/audio_stream.bend -o "$build/playtone-stream-tests"
"$build/playtone-stream-tests" "$build/playtone" "$(mktemp -d)"
```

The decoder tests use a loopback HTTP fixture only for media input. They check bounded stereo reads, exact local seek, reconnect from the first missing byte with identical samples, recovery after five HTTP 503 responses, explicit failure when reconnects cannot restore the stream, and safe reporting of HTTP 403 without showing the signed URL. They also check the startup timeout and cancel a remote open while the server is holding its response. The test linker redirects the fixture URL; the production binary has no override for HTTPS or TLS checks.

```sh
"$build/decoder-tests" "$(mktemp -d)"
scratch=$(mktemp -d)
XDG_CACHE_HOME="$scratch" XDG_STATE_HOME="$scratch/state" \
  PLAYTONE_TEST_WAV="$scratch/signal.wav" PLAYTONE_TEST_SECOND_OPEN_GATE="$scratch/fill-gate" \
  "$build/cache-tests" "$build/playtone" "$scratch"
make BUILD="$build" audio-engine-tests audio-port-tests
```

The cache tests compare cached audio sample for sample, replay without `yt-dlp`, and check timestamp refresh and startup cleanup. They also check that storage failures are not reported as misses. While a fixture holds a fill open, the tests read and record history, reject a duplicate fill, and verify that shutdown cancels the fill and removes its temporary file before returning. The fullscreen tests also check that exactly ten seconds does not count as played, a fill can finish after skipping, and quitting during a fill keeps the history entry but not the unfinished audio. They compare the saved cover and embedded cover with the downloaded image bytes. They check that selecting a song, including one in Favorites without saved artwork, saves its art before playback. Reopening History offline shows saved art without a download. Missing, corrupt, or oversized embedded images leave audio playable.

The stalled-sink reproducer uses a temporary ALSA config, the null sink, and a FIFO. It demonstrates a [known issue](#known-issues) and is not a release gate. It does not use PipeWire or a physical device. It fails on Bend 2.0.40: the probe reaches `Audio.close` with the ring stalled and does not exit before the five-second watchdog kills it. A fixture failure has a different error and status.

```sh
bend tests/audio_stall.bend -o "$build/playtone-stall-tests"
"$build/playtone-stall-tests" "$(mktemp -d)"
```

## Run the fullscreen prototype

Run `"$build/playtone"` with no arguments to open fullscreen in the terminal's alternate screen. Press `/` to edit a search, Enter to submit it, and Escape to leave the editor. Use Up, Down, Page Up, Page Down, Home, and End to select a row. On supported terminals, the mouse wheel scrolls the list under the pointer without moving the selection. In results, `◎` marks a track, `▶` marks the current track during an active playback session, `♟` marks an artist, and `≅` marks a playlist. The active track row is green unless selected. The selected row is bold. Track rows show title, artist, album, and length in separate columns. Album names are grey on ordinary rows. Missing album and length values stay blank. Artist and playlist results have three lines: the label with one line of padding above and below. The selection highlights all three lines. Enter plays a track or opens an artist or playlist. Artist pages show top songs. Playlist pages load tracks in batches. Scroll down or move the selection near the end to load more. If loading fails, move toward the end again to retry. Left and Right go Back and Forward, restoring the results and selection. The top bar shows `≪ ≫` next to search and dims unavailable directions. Search sits in the center, with messages on the right. Below 56 columns, search moves to the right edge and messages appear below the header. Press Tab to switch focus between results and Library. In Library, click a playlist or artist once, or press Enter to open it. The `|` marker stays on the currently open Library entry rather than following the navigation highlight. Favorites has one blank row above and below it, and the marker touches the entry icon without padding. Use `n`, `r`, or `d` to create, rename, or delete a custom playlist. The Library menu shows `✶ Favorites`, individual favorited artists (`♟`), and custom playlists; `⟳ History` stays at the bottom. In results, a single click selects a row; double-click within 350 ms on the same item to play a track or open an artist, playlist, or History. Custom playlists use the same `≅` icon in Library and results. In results, `l` toggles Favorites for a track or artist. On a search-result playlist, `l` fetches every track page and saves a new local playlist. If its name is taken, Playtone tries `_1`, `_2`, and so on. A failed page or a copy that exceeds Library limits leaves the Library unchanged. Press `a` to add the selected track to the highlighted custom playlist, or `x` to remove it from the open local playlist.

Click `≡ playtone` at the upper left or press `M` to open the app menu. Hover or use Up and Down to select an item. Click an item or press Enter to activate it. Escape or a click outside closes the menu. **Import playlists** reads `~/.config/drift/playlists.json` without changing it. Drift's **Liked Songs** goes into **Favorites**. Custom playlists with the same name merge without replacing existing tracks or adding duplicate IDs. **Quit** exits Playtone and restores the terminal.

At 88 columns or more, the right pane shows the selected item. On a tall enough screen, its cover fills the entire column starting directly below the top bar. The image is center-cropped to fit rather than stretched. Playtone prefers Kitty graphics, then Sixel. If graphics or cell size are not reported, the item has no cover, or the image fails to load, a box with a centered grey `◎` occupies the same space. It blends ANSI black and the terminal’s default background in equal parts, or uses ANSI black if either color is unknown. Metadata stays in place while artwork loads. Sixel uses up to 128 colors when the terminal reports its capacity and 16 if it does not. Playtone drops the encoded image after sending it to the terminal. It removes the old image from the terminal when it is no longer shown. Revisiting a cover renders it from the saved original. Playtone requests 1024×1024 for recognized YouTube Music cover URLs and saves the original download by track ID. Both panes use the saved image. If a playlist track has no usable saved image or cover URL, selecting it looks up its album art without starting playback. Selecting a track in History only checks disk; playback can look up missing art in the background. A lookup accepts only album art for the same track ID. Finding no match leaves the placeholder. Playtone does not substitute a video thumbnail.

The player panel shows the current track beside `◎`, a centered transport row, and sliders for seek and volume. At 56 columns or more and with enough vertical space, the left side of the five-row footer holds the displayed track’s cover. The cover stays with the title and artist when playback pauses, stops, or ends. The placeholder fills that space when there is no displayed track or no available cover. The cover starts one eighth of a cell below the top edge, rounded to the nearest pixel, to leave the separator visible without extending past the footer. Sixel leaves a blank row below the footer to prevent terminal scrolling. The footer cover follows the track shown in the player rather than the list selection and uses the same crop, placeholder, and disk cache as the right pane. Click the `✶` cell to toggle Favorites for the current track. The star is red for a favorite, grey on hover, and hidden otherwise. Click previous, play/pause, or next to control playback. All three cells of the play/pause button are clickable when a track is selected. The green button turns grey on hover and spins while playback loads. Errors still appear as messages. Click or drag either slider. Volume changes during the drag. For tracks with a known duration, seek previews the new position during a drag and applies it on release. The playhead stays at the requested position while audio loads. Click `⇄` or press `S` to cycle Shuffle through off, Shuffle, and Smart Shuffle for the captured queue. Shuffle plays the remaining tracks in a pseudo-random visiting order computed on the fly; turning it off restores sequential playback. Smart Shuffle plays the same shuffled queue and sometimes inserts a recommended track sampled in the background from the queue's artists. Recommendations are fetched one at a time with a cooldown between requests, and Smart Shuffle falls back to the queue alone when none are available. Shuffle is green (`⇄`), Smart Shuffle is cyan (`⇄✦`), and both are grey while off. Click `↻` or press `R` to cycle Repeat through off, repeat-all, and repeat-one: repeat-all wraps to the first queued track at natural end, and repeat-one restarts the current track. Repeat does not change manual Next at the end of the queue. Both icons are green while their mode is active and grey while it is off. The context menu's Group Radio streams recommendations sampled from a group's tracks into a growing queue and shows an art dashboard with the artists heard so far instead of the track list. The dashboard center is a static `●` marker, not a spinner, and its orbit dots are selected per position by a deterministic hash (with slight radial jitter), so the rings stay irregular instead of forming regular dotted ellipses; the dashboard shows only heard artist names, with no sampling diagnostics. While a Group Radio stream is active, the footer hides the Shuffle button and its click target, Repeat cycles only between off and repeat-one (repeat-all is skipped, and if it was on, the next toggle normalizes it to repeat-one), and pressing `S` ends the stream with Shuffle off and returns to the finite captured queue. Playtone uses the `pointer` cursor over clickable rows, buttons, and sliders, including during slider drags, only when the terminal reports `OSC 22` support. Without it, mouse input and hover styling still work in terminals that support SGR mouse reports.

Click `𝐓` beside Repeat to show the current track's lyrics from [LRCLIB](https://lrclib.net/). In a wide terminal, lyrics take over the right pane, replacing both the selected cover and metadata. The footer cover stays in place, and the text follows the player, not the selection. When LRCLIB provides word timings, the current word is bright green. Line-synced and plain lyrics still display without word highlighting. Click `𝐓` again to restore the right pane.

Press Space to pause or resume, `[` or `]` for previous or next, `,` or `.` to seek by five seconds, `-` or `+` to change volume, and `m` to mute or restore volume. The time display estimates position from the software ring; it does not measure what the device has played. When a track ends naturally, the player starts the next track from the captured queue. It does not advance on stop or mid-playback failure, or wrap after the last track; a track that fails to load before it starts is skipped for the next track. Press `s` to stop playback and `q` outside the editor or Ctrl-C to exit.

## History and offline replay

Back and Forward restore rows, selection, scroll position, and pagination without refetching completed pages. Playtone keeps only the active navigation page in memory. It stores inactive pages and queued track metadata in anonymous files under `/var/tmp`, which must support Linux `O_TMPFILE`. There are no named session files to clean up at startup. The operating system reclaims the files when Playtone closes them, including on exit or a crash. These files are separate from the offline cache and Library.

Open **⟳ History** from Library to see qualifying YouTube Music tracks, newest first. Playtone counts a track after more than 10 seconds of audio have left its software ring. Pausing or jumping forward does not add listening time; already queued audio can still count. This is an estimate, not a measurement of sound at your speakers.

Playtone starts preparing a decoded copy in the background when playback loads, unless the track is already cached. The lighter part of the seek bar shows how much audio has downloaded ahead of the playhead. That download can start before the track qualifies for History, and completing it does not create a history entry. Playtone can also prepare the next queued track in advance. You can seek, skip, or stop while a copy finishes. Quitting cancels unfinished copies without removing qualifying history entries. Complete copies replay without contacting YouTube. An unfinished entry can still play by streaming. Reopen History to refresh the list.

Playtone uses `$XDG_CACHE_HOME/playtone`, or `$HOME/.cache/playtone` if the variable is unset or empty. It stores 48 kHz stereo PCM16 WAV files (about 11.5 MB per minute). Each file stores the track ID and available title, artist, album, and duration. A qualifying play also sets or updates the history timestamp. Playtone stores validated catalog cover bytes in `<track-id>.art` and uses those same bytes when embedding a cover in a new WAV. Older embedded covers still work when no catalog cover is saved and a catalog image cannot be downloaded. Displaying a recovered cover does not rewrite existing WAVs. Missing or invalid covers do not prevent audio from being cached. Startup removes entries older than seven days, keeping their saved covers while the track is still in History. Clearing the cache also clears History, not Favorites or custom playlists.

## Run the line prototype

```sh
"$build/playtone" --truecolor
```

Type `search QUERY` and press Enter. Copy a result's track ID into `play TRACK_ID`. Use `stop` to stop the track, or `quit` to exit. `play` with no track ID plays the generated test tone. `help` lists the commands.

Playtone probes IPv6 with a two-second YouTube Music search POST. It uses IPv4 if the probe cannot find a track. A catalog request can also retry over IPv4 after an eligible IPv6 transport error or a valid but empty IPv6 page. Catalog requests and artwork downloads can retry transient failures up to five times. Audio URL lookup makes up to three attempts per song (the first try plus two retries), shared by playback start and prefetch verification. FFmpeg has 12 seconds to open a remote stream and decode the first audio block after URL lookup. Skipping or stopping interrupts that open. After startup, FFmpeg can still reconnect to interrupted seekable audio at the missing byte with the existing retry policy. URL lookup has its own retry budget, so total loading can take longer than 12 seconds. A refused or expired audio URL is reported without exposing the signed URL.

`--ansi` uses only the 16 ANSI colors. `--plain` runs the line interface without escape sequences. `--tone` plays the test tone once on the default audio device and exits. `--search QUERY`, `--play-id TRACK_ID`, and `--play-file FILE` run once and exit.

The preview shows three matrices: all 16 ANSI colors over terminal red, terminal green, and the terminal's default background. Each row goes from 0% transparency (solid ANSI color) to 100% (only the background), in 10% steps. Use truecolor mode to see the RGB blends. ANSI mode shows the nearest of the 16 palette colors, so neighboring steps can look the same.

Playtone reads the palette with `OSC 4` and the default background with `OSC 11`. It does not change either or use a palette file. A dash marks a blend that needs colors the terminal or multiplexer did not report. Solid endpoints still render.

The Linux probe needs `/proc` and GNU Coreutils (`stty` and `readlink`). It runs only on a foreground terminal when input and output share that terminal. It briefly disables line editing and echo while reading replies, then restores the saved settings before normal input. The prototype also works with ordinary file or pipe redirection, without probing. Bend's file effects reopen `/dev/stdin` and `/dev/stdout` on Linux, so socket-backed standard streams are not supported. Confirmed device drain and underrun reports remain release blockers. See [the sink limits](docs/v1.md#player-and-release-checks).

## Error log

Playtone records failures in `$XDG_STATE_HOME/playtone/errors.log`, or `~/.local/state/playtone/errors.log` if `XDG_STATE_HOME` is unset, empty, or relative. Entries have UTC timestamps and a subsystem. Failed `yt-dlp` attempts include the track ID, exit status, and stderr up to the entry limit, even when the terminal only shows the first line. Playtone never logs resolver stdout or raw FFmpeg output. It removes URLs and recognized credential fields from logged messages.

Entries are limited to 8 KiB. Playtone keeps one previous log as `errors.log.1` when the current file reaches 1 MiB. Both files are private to the current user. If the log cannot be written, the original error is still reported normally. Normal stops and missing optional data do not create entries.

## Known issues

**Stop, quit, or track replacement can hang if an ALSA write never returns.** Bend 2.0.40's `Audio.close` waits for the audio worker without a timeout. We reproduced this with ALSA's file plugin writing to an unread FIFO, not during normal playback on the tested setup. The frequency on other setups is unknown. This shutdown issue is deferred; the reproducer remains available under [Build and verify](#build-and-verify).
