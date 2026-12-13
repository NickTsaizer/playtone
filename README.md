# Playtone

[![Release](https://img.shields.io/github/v/release/NickTsaizer/playtone?include_prereleases)](https://github.com/NickTsaizer/playtone/releases)
[![License: MIT](https://img.shields.io/github/license/NickTsaizer/playtone)](LICENSE)

> **Status: work in progress.** Playtone is under active development. The interface and behavior may change without notice, and this is not yet a stable v1 release.

Playtone is a terminal audio player for Linux, written in [Bend](https://github.com/bendlang/bend). It searches YouTube Music, shows cover art in the terminal, and plays tracks through its own audio engine built on the system FFmpeg libraries. There is no `mpv`, no browser handoff, and no browser sign-in. Audio decodes in process; Playtone does not launch the `ffmpeg` command or pass PCM through a socket.

YouTube Music access is unofficial. It can break or be blocked without notice.

![Library view with the Favorites playlist, a track playing, cover art in the side pane, and the player panel at the bottom](docs/images/library-now-playing.png)

*The library and a playing track. Favorites on the left, the track list in the middle, cover art and metadata on the right.*

![Artist page with top songs, albums, and singles, with artist details in the side pane](docs/images/artist-page.png)

*An artist page with top songs, albums, and singles & EPs.*

## Features

- Search YouTube Music and play tracks, artists, and playlists without leaving the terminal.
- Cover art in the terminal. Playtone prefers Kitty graphics, then Sixel, and caches covers on disk.
- A persistent library: Favorites, favorite artists, custom playlists, and listening history.
- Import playlists from Drift. **Liked Songs** becomes Favorites, and custom playlists merge by name.
- Offline playback. Played tracks are cached as WAV files and can replay without the network.
- Queue modes: sequential, Shuffle, Smart Shuffle with background recommendations, and Group Radio streaming from an artist group.
- Word-synced lyrics from [LRCLIB](https://lrclib.net/) when available, with line-synced and plain lyrics as fallback.
- Mouse and keyboard control, including click and double-click in lists, sliders for seek and volume, and an app menu.
- A line-oriented prototype mode for terminals and pipes without fullscreen graphics.

## Install

### Prebuilt binary

Download `playtone-linux-x86_64` from the [v0.1.0 release](https://github.com/NickTsaizer/playtone/releases/tag/v0.1.0), verify it against `SHA256SUMS`, and put it on your `PATH`:

```sh
chmod +x playtone-linux-x86_64
./playtone-linux-x86_64 --help
```

At runtime, Playtone needs:

- Linux with ALSA. A running PipeWire session with the ALSA PipeWire module works.
- FFmpeg libraries: `libavformat`, `libavcodec`, `libavutil`, `libswresample`, and `libswscale`.
- The ALSA library, `libcurl`, `libsixel`, `zlib`, and `libyaml`.
- `curl` and `yt-dlp` on `PATH` for YouTube Music search and audio URL resolution.

### Build from source

You need [Bend 2.0.40](https://github.com/bendlang/bend/releases/tag/v2.0.40), Make, Clang, and `pkg-config` with development packages for the libraries above (`libavformat` 61.7.100 or later, `curl`, `sixel`, `zlib`, `yaml-0.1`, and ALSA). The tests also need the `ffmpeg` command to generate fixture files.

```sh
make
```

This builds `build/playtone`. If your Bend binary is not on `PATH`, pass its path:

```sh
make BEND=/path/to/bend
```

## Run it

Run `build/playtone` with no arguments to open the fullscreen interface in the terminal's alternate screen.

Quick start:

1. Press `/` and type a search query, then Enter to search.
2. Use Up, Down, Page Up, Page Down, Home, and End to select a row. Enter plays a track or opens an artist or playlist.
3. Press Tab to switch between results and the Library. Click a playlist or artist in the Library, or press Enter, to open it.
4. Press Space to pause or resume. Press `q` or Ctrl-C to quit and restore the terminal.

Press `M`, or click `≡ playtone` in the upper left corner, to open the app menu. From there you can import Drift playlists or quit.

## Controls

| Key or click | Action |
| --- | --- |
| `/` | Edit a search; Enter submits, Escape leaves the editor |
| Up, Down, Page Up, Page Down, Home, End | Move the selection |
| Enter | Play a track, or open an artist, playlist, or History entry |
| Double-click a row | Play it and open its page |
| Tab | Switch between results and the Library |
| Space | Pause or resume |
| `[` and `]` | Previous and next track |
| `,` and `.` | Seek five seconds back or forward |
| `-` and `+` | Volume down and up |
| `m` | Mute or restore volume |
| `s` | Stop playback |
| `q` or Ctrl-C | Quit |
| `l` | Toggle Favorites in results; on a search-result playlist, save the whole playlist to the Library |
| `n`, `r`, `d` | In the Library: create, rename, or delete a custom playlist |
| `a` and `x` | Add the selected track to, or remove it from, the highlighted custom playlist |
| `M` or click `≡ playtone` | Open the app menu |
| `S` or click `⇄` | Cycle Shuffle: off, Shuffle, Smart Shuffle |
| Click `↻` or press `R` | Cycle Repeat: off, repeat-all, repeat-one |
| Click `𝐓` | Show or hide lyrics for the current track |

In the player panel, click the `✶` cell to toggle Favorites for the current track. Drag the seek and volume sliders directly.

## Library and playlists

The Library holds Favorites, your favorite artists, and custom playlists, with History at the bottom. In results, `◎` marks a track, `▶` marks the current track during playback, `♟` marks an artist, and `≅` marks a playlist. The active track row is green unless selected.

From the app menu, **Import playlists** reads `~/.config/drift/playlists.json` without changing it. Drift's **Liked Songs** goes into Favorites. Custom playlists with the same name merge without replacing existing tracks or adding duplicate IDs.

## Playback modes

Playback follows the queue Playtone captured when you started it. When a track ends naturally, the next queued track starts. Playtone does not advance on stop or mid-playback failure, and manual Next at the end of the queue does not wrap.

- **Shuffle** visits the remaining tracks in a pseudo-random order. Turning it off restores sequential playback.
- **Smart Shuffle** plays the same shuffled queue and sometimes inserts a recommended track sampled in the background from the queue's artists. Recommendations use a cooldown between requests, and Smart Shuffle falls back to the queue alone when none are available.
- **Group Radio**, from the context menu on an artist group, streams recommendations sampled from the group's tracks into a growing queue. While it runs, an art dashboard shows the artists heard so far instead of the track list. Press `S` to end the stream and return to the captured queue with Shuffle off.

Repeat-one applies to automatic advance at natural end. It does not change manual Next at the end of the queue.

## Lyrics

Click `𝐓` beside Repeat to show the current track's lyrics from [LRCLIB](https://lrclib.net/). In a wide terminal, lyrics take over the right pane. When LRCLIB provides word timings, the current word is highlighted. Line-synced and plain lyrics still display without word highlighting. Click `𝐓` again to restore the right pane.

## Offline cache and history

Playtone prepares a decoded copy of a track in the background during playback, unless the track is already cached, and can prepare the next queued track in advance. Complete copies replay without contacting YouTube. An unfinished entry can still play by streaming.

The cache lives in `$XDG_CACHE_HOME/playtone`, or `~/.cache/playtone` if the variable is unset or empty. Files are 48 kHz stereo PCM16 WAV (about 11.5 MB per minute) with the track ID and available title, artist, album, and duration. Covers are stored as `<track-id>.art` and embedded in new WAV files. Missing or invalid covers do not prevent audio from being cached. Startup removes cache entries older than seven days, keeping saved covers while the track is still in History. Clearing the cache also clears History, but not Favorites or custom playlists.

A track enters History after more than ten seconds of audio have left the software ring. Pausing or jumping forward does not add listening time. This is an estimate, not a measurement of sound at your speakers.

Inactive navigation pages and queued track metadata live in anonymous files under `/var/tmp`, which must support Linux `O_TMPFILE`. The operating system reclaims them when Playtone closes them, including on exit or a crash. There are no named session files to clean up at startup.

## Cover art

On wide terminals, the selected item's cover fills the right pane; the player panel keeps the current track's cover beside the transport controls. Playtone prefers Kitty graphics, then Sixel. If the terminal reports neither, shows no cover file, or fails to load one, a placeholder remains in place. Covers are requested at 1024×1024 for recognized YouTube Music cover URLs and reused from disk when possible, so selecting a different row does not redraw or remove the playing track's cover.

## Line mode and flags

Run the line-oriented prototype with:

```sh
"$build/playtone" --truecolor
```

Type `search QUERY` and press Enter. Copy a result's track ID into `play TRACK_ID`. Use `stop` to stop the track, or `quit` to exit. `play` with no track ID plays the generated test tone. `help` lists the commands.

Flags for one-shot and display modes:

- `--ansi` uses only the 16 ANSI colors. `--plain` runs the line interface without escape sequences.
- `--tone` plays the test tone once on the default audio device and exits.
- `--search QUERY`, `--play-id TRACK_ID`, and `--play-file FILE` run once and exit.

The line prototype probes IPv6 with a two-second YouTube Music search and falls back to IPv4 when needed. Catalog and artwork requests retry transient failures. A refused or expired audio URL is reported without exposing the signed URL.

## Error log

Playtone records failures in `$XDG_STATE_HOME/playtone/errors.log`, or `~/.local/state/playtone/errors.log` if `XDG_STATE_HOME` is unset, empty, or relative. Entries have UTC timestamps and a subsystem, are limited to 8 KiB, and rotate to `errors.log.1` at 1 MiB. Both files are private to the current user. Playtone never logs resolver stdout or raw FFmpeg output, and it removes URLs and recognized credential fields from logged messages. If the log cannot be written, the original error is still reported. Normal stops and missing optional data do not create entries.

## Known issues

**Stop, quit, or track replacement can hang if an ALSA write never returns.** Bend's `Audio.close` waits for the audio worker without a timeout. This was reproduced with ALSA's file plugin writing to an unread FIFO, not during normal playback on the tested setup. The frequency on other setups is unknown. The issue is deferred; a reproducer remains available under Development below.

## Development

`LAWS.bend` states pure invariants across the player — artwork selection, playback generations, catalog and library behavior, navigation, layout, terminal input, retry policy, shuffle and recommendation sampling, and more. `PROOF.bend` checks those laws. Network, filesystem, terminal-device, decoder, and audio-device effects are covered by the integration tests below.

Run these commands from the project root:

```sh
JSC_maxPerThreadStackUsage=6281456 bend PROOF.bend --verdict
bend tests/core.bend
bend tests/audio.bend
bend tests/music.bend
bend tests/layout.bend
bend tests/keys.bend
bend tests/frame.bend
bend tests/artwork.bend
bend tests/queue.bend
JSC_maxPerThreadStackUsage=25165824 bend tests/catalog.bend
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

On Linux with a running PipeWire session and the ALSA PipeWire module, run the paced stream test. It captures frames sent through ALSA's file plugin and does not verify hardware drain or hardware underruns:

```sh
bend tests/audio_stream.bend -o "$build/playtone-stream-tests"
"$build/playtone-stream-tests" "$build/playtone" "$(mktemp -d)"
```

The decoder tests use a loopback HTTP fixture only for media input. They check bounded stereo reads, exact local seek, reconnect from the first missing byte, recovery after repeated HTTP 503 responses, explicit failure when reconnects cannot restore the stream, and safe reporting of HTTP 403 without showing the signed URL:

```sh
"$build/decoder-tests" "$(mktemp -d)"
scratch=$(mktemp -d)
XDG_CACHE_HOME="$scratch" XDG_STATE_HOME="$scratch/state" \
  PLAYTONE_TEST_WAV="$scratch/signal.wav" PLAYTONE_TEST_SECOND_OPEN_GATE="$scratch/fill-gate" \
  "$build/cache-tests" "$build/playtone" "$scratch"
make BUILD="$build" audio-engine-tests audio-port-tests
```

The stalled-sink reproducer uses a temporary ALSA config, the null sink, and a FIFO. It is not a release gate:

```sh
bend tests/audio_stall.bend -o "$build/playtone-stall-tests"
"$build/playtone-stall-tests" "$(mktemp -d)"
```

The CLI tests use a local WAV, ALSA's null sink, and a curl fixture for search transport errors. They do not play sound on your speakers or use the network. The fullscreen tests use a pseudo-terminal to run Playtone and check search, browsing, playback controls, resize, and terminal restoration after quit, Ctrl-C, and an audio-open failure.

## Documentation

- [Design notes](docs/design.md)
- [v1 contract](docs/v1.md)
- [Architecture](architecture.md)

## License

Playtone is released under the [MIT License](LICENSE).