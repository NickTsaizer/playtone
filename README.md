# Playtone

[![Release](https://img.shields.io/github/v/release/NickTsaizer/playtone?include_prereleases)](https://github.com/NickTsaizer/playtone/releases)
[![License: MIT](https://img.shields.io/github/license/NickTsaizer/playtone)](LICENSE)

> **Work in progress.** Playtone is still being developed. Screens and behavior may change, and this is not a stable release yet.

Playtone is a full music player that runs in a terminal on Linux. Search YouTube Music, play songs, browse artists and playlists, keep your own library, and discover new music through recommendations and radio — all without leaving the terminal. It is meant to handle everyday listening on its own, with no browser-based streaming service needed day to day.

YouTube Music access is unofficial, so search and playback may break when YouTube changes things.

![Library view with the Favorites playlist, a track playing, cover art in the side pane, and the player panel at the bottom](docs/images/library-now-playing.png)


![Artist page with top songs, albums, and singles, with artist details in the side pane](docs/images/artist-page.png)

*An artist page: top songs, albums, and singles.*

## What it does

- Search and play tracks, artists, and playlists.
- Show cover pictures right in the terminal.
- Keep your own library: Favorites, favorite artists, your playlists, and playback history.
- Import your playlists from Drift.
- Play songs offline. Songs you have played before stay available without internet.
- Discover new music with recommendations. Smart Shuffle mixes songs you have not queued into your queue, based on the artists already in it.
- Start a radio from a song, an artist, or a playlist — or from your Favorites or History — and it keeps playing related music.
- Show lyrics on screen while a song plays.
- Work with keyboard, mouse, or both.
- Light on memory: it uses only about 150 MB while playing.

## Install

Download `playtone-linux-x86_64` from the [v0.1.0 release](https://github.com/NickTsaizer/playtone/releases/tag/v0.1.0), then:

```sh
chmod +x playtone-linux-x86_64
./playtone-linux-x86_64 --help
```

You need Linux with sound through PipeWire (or ALSA), an internet connection for search and first-time playback, and the programs `curl` and `yt-dlp` installed.

## Quick start

Run it with no arguments to open the player:

```sh
./playtone-linux-x86_64
```

1. Press `/`, type what you are looking for, and press Enter.
2. Pick a result with the arrow keys. Press Enter to play it, or open an artist or playlist.
3. Press Tab to switch to your Library.
4. Press Space to pause or resume, and `q` to quit.

Press `M` to open the menu. There you can import your Drift playlists or quit.

## Controls

| Key | What it does |
| --- | --- |
| `/` | Search (Enter to search, Escape to cancel) |
| Arrow keys, Page Up/Down, Home, End | Move in lists |
| Enter | Play a song, or open an artist, playlist, or History |
| Double-click | Play a row immediately |
| Tab | Switch between results and the Library |
| Space | Pause or resume |
| `[` and `]` | Previous or next song |
| `,` and `.` | Back or forward five seconds |
| `-` and `+` | Volume down or up |
| `m` | Mute or unmute |
| `s` | Stop playback |
| `q` or Ctrl-C | Quit |
| `l` | Mark as favorite (in results) |
| `n`, `r`, `d` | New, rename, or delete a playlist (in the Library) |
| `M` | Menu |
| `S` | Shuffle: off, Shuffle, Smart Shuffle |
| `R` | Repeat: off, repeat all, repeat one |
| `T` | Show or hide lyrics |

You can also click everything: rows, the play button, and the seek and volume sliders.

## Library

Your Library is on the left side of the screen: Favorites, your favorite artists, your own playlists, and History at the very bottom. Songs you listen to show up in History automatically.

Press `l` on a result to add it to Favorites. In the Library, `n` creates a playlist, `r` renames it, and `d` deletes it. Press `a` to add the selected song to the highlighted playlist, and `x` to remove it.

To bring over your Drift playlists, open the menu with `M` and choose **Import playlists**.

## Listening modes

- **Shuffle** plays the rest of the queue in random order.
- **Smart Shuffle** does the same, but sometimes slips in a recommended song you have not queued, chosen from the artists in your queue. If no suggestion is available, it just plays your queue.
- **Radio** keeps playing related songs with no fixed end. Start one from a song, an artist, a playlist, your Favorites, or your History, from the item's context menu. Press `S` to stop the radio and go back to your queue.
- **Repeat** can repeat the whole queue, or the same song over and over.

## Lyrics and offline listening

Press `T` while a song plays to see its lyrics. When timed lyrics are available, the words light up in time with the music.

Songs you play are saved in the background. Next time, they play even with no internet connection. If a download was not finished, the song simply streams as usual.

## Simpler text mode

If you do not want the fullscreen interface, run:

```sh
./playtone-linux-x86_64 --plain
```

There you type commands like `search`, `play`, `stop`, and `quit`. Run with `--help` to see all options, including `--ansi` for fewer colors.

## If something goes wrong

- Search or playback stops working: most likely YouTube Music changed something again. The player reports the failure instead of hanging.
- Sound hangs on quit: this can rarely happen depending on your audio setup. Restarting the terminal clears it.
- Please attach the log from `~/.local/state/playtone/errors.log` when reporting a problem.

Developer details live in [AGENTS.md](AGENTS.md).

## License

Playtone is released under the [MIT License](LICENSE).
