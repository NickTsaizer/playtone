# Playtone

Playtone is a terminal audio player written in Bend2. The Linux prototype searches YouTube Music, shows cover links, and plays selected tracks through its native audio engine. YouTube Music access is unofficial and can break or be blocked. There is no `mpv`, browser handoff, or browser sign-in. This is not yet v1. See [the design](docs/design.md) and the [v1 contract](docs/v1.md).

## Build and verify

Use [Bend 2.0.40](https://github.com/bendlang/bend/releases/tag/v2.0.40), Make, Clang, `pkg-config`, and development packages for ALSA and FFmpeg (`libavformat` 61.7.100 or later, `libavcodec`, `libavutil`, `libswresample`, and `libswscale`). Cover rendering also links `libcurl`, `libsixel`, and `zlib`. Run `make` from the project root to build `build/playtone`. Use `make BEND=/path/to/bend` if your Bend 2.0.40 binary is not on `PATH`.

YouTube Music needs `curl` and `yt-dlp` on `PATH`. Playtone decodes audio in-process using the system FFmpeg libraries. It does not launch the `ffmpeg` command or pass PCM through a socket. The tests need the `ffmpeg` command to generate fixture files. Run these commands from the project root:

```sh
JSC_maxPerThreadStackUsage=6281456 bend PROOF.bend --verdict
bend tests/core.bend
bend tests/audio.bend
bend tests/music.bend
bend tests/layout.bend
bend tests/keys.bend
bend tests/frame.bend
bend tests/artwork.bend
bend tests/history.bend
JSC_maxPerThreadStackUsage=25165824 bend tests/catalog.bend
bend tests/library.bend
bend tests/favorite_artists.bend
bend tests/library_menu.bend
bend tests/controls.bend
bend tests/player_panel.bend
build=$(mktemp -d)
make BUILD="$build" "$build/playtone" "$build/playtone-fixture" "$build/decoder-tests" "$build/cache-tests" "$build/error-log-tests" "$build/tui-lease"
XDG_STATE_HOME=$(mktemp -d) "$build/error-log-tests"
bend tests/cli.bend -o "$build/playtone-cli-tests"
mkdir "$build/fixtures"
bend tests/fixtures/search_curl.bend -o "$build/fixtures/curl"
"$build/playtone-cli-tests" "$build/playtone" "$build/fixtures"
bend tests/library_io.bend -o "$build/playtone-library-tests"
"$build/playtone-library-tests" "$(mktemp -d)"
bend tests/tui_cli.bend -o "$build/playtone-tui-tests"
mkdir "$build/tui-fixtures"
bend tests/fixtures/search_curl.bend -o "$build/tui-fixtures/curl"
bend tests/fixtures/media.bend -o "$build/tui-fixtures/yt-dlp"
cp "$build/tui-lease" "$build/tui-fixtures/lease"
"$build/playtone-tui-tests" "$build/playtone-fixture" "$build/tui-fixtures" "$(mktemp -d)"
```

`LAWS.bend` states pure invariants across artwork selection, color blending, playback generations, audio refill and listened-time thresholds, catalog parsing and activation, library membership and favorite-artist ordering, navigation history, duration parsing, layout breakpoints, Unicode cell widths, terminal text and palette parsing, input decoding and mouse routing, result-row and pointer-region selection, graphics capability replies, Drift import parsing, artwork scheduling, retry policy, and app-menu state. `PROOF.bend` checks those laws. Network, filesystem, terminal-device, decoder, and audio-device effects remain covered by integration tests. Other tests check the library and device boundaries. The CLI tests use a local WAV, ALSA's null sink, and a curl fixture for search transport errors. They do not play sound on your speakers or use the network. The null sink does not measure real-time playback stability. The fullscreen tests use util-linux `script` to run Playtone on a PTY. They check typed search and browse, single-click Library opening, single-click result selection, double-click result playback and navigation, history without requerying, persistent library edits, resize, keyboard and mouse playback controls, and terminal restoration after quit, Ctrl-C, and an audio-open failure. The app menu tests cover keyboard and mouse input, import failures, a repeat import after restart, and clean quit from the menu. A separate PTY run checks restoration when the terminal lease ends with an error. The test binary maps fixture URLs to local audio and cover files at link time. It uses the same decoding and playback code with ALSA's null sink. The cover tests exercise Kitty and Sixel replies, disk reuse after a selection change, stale results, missing and invalid images, resize, and cleanup. They also check that changing the selected item does not redraw or remove the playing track’s cover. A burst test sends 1,200 hover reports and checks that the following click, keyboard input, and pointer update still take effect.

On Linux with a running PipeWire session and the ALSA PipeWire module, run the paced stream test below. It captures the frames sent through ALSA's file plugin. It does not verify hardware drain or hardware underruns.

```sh
bend tests/audio_stream.bend -o "$build/playtone-stream-tests"
"$build/playtone-stream-tests" "$build/playtone" "$(mktemp -d)"
```

The decoder tests use a loopback HTTP fixture only for media input. They check bounded stereo reads, exact local seek, reconnect from the first missing byte with identical samples, recovery after five HTTP 503 responses, explicit failure when reconnects cannot restore the stream, and safe reporting of HTTP 403 without showing the signed URL. The test linker redirects the fixture URL; the production binary has no override for HTTPS or TLS checks.

```sh
"$build/decoder-tests" "$(mktemp -d)"
"$build/cache-tests" "$build/playtone" "$(mktemp -d)"
```

The cache tests compare cached audio sample for sample, replay without `yt-dlp`, and check timestamp refresh and startup cleanup. The fullscreen tests also check that exactly ten seconds does not count as played, a fill can finish after skipping, and quitting during a fill keeps the history entry but not the unfinished audio. They compare the saved cover and embedded cover with the downloaded image bytes. They check that selecting a song, including one in Favorites without saved artwork, saves its art before playback. Reopening History offline shows saved art without a download. Missing, corrupt, or oversized embedded images leave audio playable.

The stalled-sink reproducer uses a temporary ALSA config, the null sink, and a FIFO. It demonstrates a [known issue](#known-issues) and is not a release gate. It does not use PipeWire or a physical device. It fails on Bend 2.0.40: the probe reaches `Audio.close` with the ring stalled and does not exit before the five-second watchdog kills it. A fixture failure has a different error and status.

```sh
bend tests/audio_stall.bend -o "$build/playtone-stall-tests"
"$build/playtone-stall-tests" "$(mktemp -d)"
```

## Run the fullscreen prototype

Run `"$build/playtone"` with no arguments to open fullscreen in the terminal's alternate screen. Press `/` to edit a search, Enter to submit it, and Escape to leave the editor. Use Up, Down, Page Up, Page Down, Home, and End to select a row. On supported terminals, the mouse wheel scrolls the list under the pointer without moving the selection. In results, `◎` marks a track, `▶` marks the current track during an active playback session, `♟` marks an artist, and `≅` marks a playlist. The active track row is green unless selected. The selected row is bold. Track rows show title, artist, album, and length in separate columns. Album names are grey on ordinary rows. Missing album and length values stay blank. Artist and playlist results have three lines: the label with one line of padding above and below. The selection highlights all three lines. Enter plays a track or opens an artist or playlist. Artist pages show top songs. Playlist pages load tracks in batches. Scroll down or move the selection near the end to load more. If loading fails, move toward the end again to retry. Left and Right go Back and Forward, restoring the results and selection. The top bar shows `≪ ≫` next to search and dims unavailable directions. Search sits in the center, with messages on the right. Below 56 columns, search moves to the right edge and messages appear below the header. Press Tab to switch focus between results and Library. In Library, click a playlist or artist once, or press Enter to open it. The `|` marker stays on the currently open Library entry rather than following the navigation highlight. Favorites has one blank row above and below it, and the marker touches the entry icon without padding. Use `n`, `r`, or `d` to create, rename, or delete a custom playlist. The Library menu shows `✶ Favorites`, individual favorited artists (`♟`), and custom playlists; `⟳ History` stays at the bottom. In results, a single click selects a row; double-click within 350 ms on the same item to play a track or open an artist, playlist, or History. Custom playlists use the same `≅` icon in Library and results. In results, `l` toggles Favorites for a track or artist. On a search-result playlist, `l` fetches every track page and saves a new local playlist. If its name is taken, Playtone tries `_1`, `_2`, and so on. A failed page or a copy that exceeds Library limits leaves the Library unchanged. Press `a` to add the selected track to the highlighted custom playlist, or `x` to remove it from the open local playlist.

Click `≡ playtone` at the upper left or press `M` to open the app menu. Hover or use Up and Down to select an item. Click an item or press Enter to activate it. Escape or a click outside closes the menu. **Import playlists** reads `~/.config/drift/playlists.json` without changing it. Drift's **Liked Songs** goes into **Favorites**. Custom playlists with the same name merge without replacing existing tracks or adding duplicate IDs. **Quit** exits Playtone and restores the terminal.

At 88 columns or more, the right pane shows the selected item. On a tall enough screen, its cover fills the entire column starting directly below the top bar. The image is center-cropped to fit rather than stretched. Playtone prefers Kitty graphics, then Sixel. If graphics or cell size are not reported, the item has no cover, or the image fails to load, a box with a centered grey `◎` occupies the same space. It blends ANSI black and the terminal’s default background in equal parts, or uses ANSI black if either color is unknown. Metadata stays in place while artwork loads. Sixel uses up to 128 colors when the terminal reports its capacity and 16 if it does not. Playtone drops the encoded image after sending it to the terminal. It removes the old image from the terminal when it is no longer shown. Revisiting a cover renders it from the saved original. Playtone requests 1024×1024 for recognized YouTube Music cover URLs and saves the original download by track ID. Both panes use the saved image. If a playlist track has no usable saved image or cover URL, selecting it looks up its album art without starting playback. Selecting a track in History only checks disk; playback can look up missing art in the background. A lookup accepts only album art for the same track ID. Finding no match leaves the placeholder. Playtone does not substitute a video thumbnail.

The player panel shows the current track beside `◎`, a centered transport row, and sliders for seek and volume. At 56 columns or more and with enough vertical space, the left side of the five-row footer holds the displayed track’s cover. The cover stays with the title and artist when playback pauses, stops, or ends. The placeholder fills that space when there is no displayed track or no available cover. The cover starts one eighth of a cell below the top edge, rounded to the nearest pixel, to leave the separator visible without extending past the footer. Sixel leaves a blank row below the footer to prevent terminal scrolling. The footer cover follows the track shown in the player rather than the list selection and uses the same crop, placeholder, and disk cache as the right pane. Click the `✶` cell to toggle Favorites for the current track. The star is red for a favorite, grey on hover, and hidden otherwise. Click previous, play/pause, or next to control playback. All three cells of the play/pause button are clickable when a track is selected. The green button turns grey on hover and spins while playback loads. Errors still appear as messages. Click or drag either slider. Volume changes during the drag. For tracks with a known duration, seek previews the new position during a drag and applies it on release. The playhead stays at the requested position while audio loads. Shuffle and repeat are grey placeholders and do nothing. Playtone uses the `pointer` cursor over clickable rows, buttons, and sliders, including during slider drags, only when the terminal reports `OSC 22` support. Without it, mouse input and hover styling still work in terminals that support SGR mouse reports.

Press Space to pause or resume, `[` or `]` for previous or next, `,` or `.` to seek by five seconds, `-` or `+` to change volume, and `m` to mute or restore volume. The time display estimates position from the software ring; it does not measure what the device has played. When a track ends naturally, the player starts the next track from the captured queue. It does not advance on stop or failure, or wrap after the last track. Press `s` to stop playback and `q` outside the editor or Ctrl-C to exit.

## History and offline replay

Open **⟳ History** from Library to see qualifying YouTube Music tracks, newest first. Playtone counts a track after more than 10 seconds of audio have left its software ring. Pausing or jumping forward does not add listening time; already queued audio can still count. This is an estimate, not a measurement of sound at your speakers.

When a track qualifies, Playtone records it immediately and starts preparing a complete decoded copy in the background if needed. That may download the start again. You can seek, skip, or stop while the copy finishes. Quitting can cancel an unfinished copy without removing its history entry. Complete copies replay without contacting YouTube. An unfinished entry can still play by streaming. Reopen History to refresh the list.

Playtone uses `$XDG_CACHE_HOME/playtone`, or `$HOME/.cache/playtone` if the variable is unset or empty. It stores 48 kHz stereo PCM16 WAV files (about 11.5 MB per minute). Each file stores the last qualifying play time and available track ID, title, artist, album, and duration. Playtone stores validated catalog cover bytes in `<track-id>.art` and uses those same bytes when embedding a cover in a new WAV. Older embedded covers still work when no catalog cover is saved and a catalog image cannot be downloaded. Displaying a recovered cover does not rewrite existing WAVs. Missing or invalid covers do not prevent audio from being cached. Startup removes entries older than seven days, keeping their saved covers while the track is still in History. Clearing the cache also clears History, not Favorites or custom playlists.

## Run the line prototype

```sh
"$build/playtone" --truecolor
```

Type `search QUERY` and press Enter. Copy a result's track ID into `play TRACK_ID`. Use `stop` to stop the track, or `quit` to exit. `play` with no track ID plays the generated test tone. `help` lists the commands.

Playtone checks IPv6 reachability to YouTube Music with a two-second timeout and uses IPv4 when that check fails. A catalog request that hits an IPv6 transport error switches to IPv4 within its retry budget. Catalog requests, artwork downloads, and audio URL lookup can retry transient failures up to five times. FFmpeg can retry a failed connection or reconnect to interrupted seekable audio at the missing byte. Retries are bounded but can make loading take longer. A refused or expired audio URL is reported without exposing the signed URL.

`--ansi` uses only the 16 ANSI colors. `--plain` runs the line interface without escape sequences. `--tone` plays the test tone once on the default audio device and exits. `--search QUERY`, `--play-id TRACK_ID`, and `--play-file FILE` run once and exit.

The preview shows three matrices: all 16 ANSI colors over terminal red, terminal green, and the terminal's default background. Each row goes from 0% transparency (solid ANSI color) to 100% (only the background), in 10% steps. Use truecolor mode to see the RGB blends. ANSI mode shows the nearest of the 16 palette colors, so neighboring steps can look the same.

Playtone reads the palette with `OSC 4` and the default background with `OSC 11`. It does not change either or use a palette file. A dash marks a blend that needs colors the terminal or multiplexer did not report. Solid endpoints still render.

The Linux probe needs `/proc` and GNU Coreutils (`stty` and `readlink`). It runs only on a foreground terminal when input and output share that terminal. It briefly disables line editing and echo while reading replies, then restores the saved settings before normal input. The prototype also works with ordinary file or pipe redirection, without probing. Bend's file effects reopen `/dev/stdin` and `/dev/stdout` on Linux, so socket-backed standard streams are not supported. Confirmed device drain and underrun reports remain release blockers. See [the sink limits](docs/v1.md#player-and-release-checks).

## Error log

Playtone records failures in `$XDG_STATE_HOME/playtone/errors.log`, or `~/.local/state/playtone/errors.log` if `XDG_STATE_HOME` is unset, empty, or relative. Entries have UTC timestamps and a subsystem. Failed `yt-dlp` attempts include the track ID, exit status, and stderr up to the entry limit, even when the terminal only shows the first line. Playtone never logs resolver stdout or raw FFmpeg output. It removes URLs and recognized credential fields from logged messages.

Entries are limited to 8 KiB. Playtone keeps one previous log as `errors.log.1` when the current file reaches 1 MiB. Both files are private to the current user. If the log cannot be written, the original error is still reported normally. Normal stops and missing optional data do not create entries.

## Known issues

**Stop, quit, or track replacement can hang if an ALSA write never returns.** Bend 2.0.40's `Audio.close` waits for the audio worker without a timeout. We reproduced this with ALSA's file plugin writing to an unread FIFO, not during normal playback on the tested setup. The frequency on other setups is unknown. This shutdown issue is deferred; the reproducer remains available under [Build and verify](#build-and-verify).
