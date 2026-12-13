# Playtone Architecture

## 1. Purpose

This document defines the target architecture and the rules for changing Playtone without coupling the terminal interface to playback, catalog access, persistence, or audio infrastructure.

The architecture is event-driven and unidirectional. It combines:

- a functional core for domain rules and state transitions;
- application coordinators for use cases and asynchronous work;
- ports and adapters for external systems;
- an MVVM-style presentation model for the TUI.

This is a logical architecture, not a requirement to create a class for every item or to move every file immediately. Bend modules, algebraic data types, pure functions, and typed channels are sufficient. Prefer explicit composition over a dependency-injection framework or a global event bus.

## 2. Core rules

1. **One owner per mutable state.** A subsystem has one component that applies its transitions. Other components receive immutable snapshots and submit commands.
2. **Dependencies point inward.** Domain code does not import application, presentation, or infrastructure. Application code defines the work it needs; infrastructure implements it. Presentation does not call infrastructure directly.
3. **Commands express intent; events report facts.** A command asks a component to do something. An event reports what happened. Do not use one type for both.
4. **State transitions are deterministic.** The reducer/update logic should be pure wherever possible. I/O is performed by effects outside the transition function.
5. **Asynchronous results are correlated.** Requests and replies carry an operation ID and, when replacement can make a result obsolete, a generation ID. A stale result must be rejected before it changes state.
6. **Queues and buffers are bounded.** Channel capacity, audio buffering, candidate buffers, and in-flight requests must have explicit limits and backpressure behavior.
7. **The UI is a client of the application.** It does not own playback workers, network requests, persistence handles, audio devices, or recommendation sessions.
8. **A frontend is replaceable.** Playback, Library, Catalog, and Radio use cases must not depend on the TUI. Another frontend should be able to use the same application layer.
9. **Keep module interfaces narrow.** Do not pass an entire application/session object to a helper that needs three fields. Do not create wrapper types or channels solely to hide excessive function arguments; first identify and separate the actual responsibility.
10. **Preserve behavior during migration.** Extract one cohesive responsibility at a time, keep public behavior stable, and run focused tests plus the application build after each step.

## 3. Layers and dependency direction

```text
                  ┌─────────────────────────────┐
                  │       Presentation          │
                  │ TUI input / controller      │
                  │ ViewModel / renderer        │
                  └──────────────┬──────────────┘
                                 │ intents / view state
                                 ▼
                  ┌─────────────────────────────┐
                  │        Application          │
                  │ App update / use cases      │
                  │ Playback / Radio / Catalog  │
                  │ Library / Artwork services  │
                  └──────────────┬──────────────┘
                                 │ domain rules and ports
                                 ▼
                  ┌─────────────────────────────┐
                  │           Domain            │
                  │ Track / TrackGroup / Queue  │
                  │ Playback / Radio / Library │
                  └─────────────────────────────┘

                  Infrastructure implements the
                  ports required by Application:
                  provider, audio, storage, terminal.
```

The diagram describes dependencies, not a synchronous call stack. Effects may run asynchronously and report typed events back to the application owner.

### Domain

Pure data and business rules. No terminal, file, network, process, decoder, or device APIs.

### Application

Owns application workflows and mutable subsystem state. Coordinates domain rules with infrastructure ports. It decides what a result means for the application, but it does not implement HTTP, decoding, terminal escape sequences, or file formats.

### Infrastructure

Implements external operations: YouTube Music/yt-dlp, audio decoding and sink, storage/cache, and terminal session I/O. It reports typed results and failures. It does not make UI or navigation decisions.

### Presentation

Translates terminal input into intents, derives display-only ViewModels from application snapshots, and renders them. It never mutates application subsystem state directly.

## 4. State ownership

| State | Sole owner | Other components may |
|---|---|---|
| Current playback generation, phase and active track | PlaybackCoordinator | Send playback commands; read PlaybackSnapshot |
| Playback queue and current queue index | PlaybackCoordinator | Submit queue/transport commands; read QueueSnapshot |
| Audio device, decoder and worker lifetime | AudioEngine | Send Start/Pause/Resume/Seek/Stop requests; receive AudioEvents |
| Radio sources, continuation tokens, deduplication and refill state | RadioCoordinator | Start/stop sessions; read RadioSnapshot; receive candidate events |
| Catalog request generations and request lifecycle | CatalogService | Submit searches/browse requests; receive CatalogResult |
| Visible navigation trail, selected row and search editor | Application navigation state | Send navigation intents; read immutable state |
| Library in-memory data and mutations | LibraryService / Library state owner | Submit library commands; read LibrarySnapshot |
| Library and played-cache files | Storage adapters | Use repository contracts; never edit files directly |
| Artwork jobs and cache lifecycle | ArtworkService | Request/cancel artwork; receive ArtworkResult |
| Terminal mode, input reader and output file | Terminal adapter | Send decoded input events; receive render batches |
| ViewModel and rendered frame cache | TUI presentation | Recompute from app snapshots; invalidate on geometry/output changes |

Do not put all these states into one `Session`, `Sound`, or global app record merely to pass them through the main loop. The application root may hold handles to owners, but it should not become a second owner of their internal state.

## 5. Application message flow

Use a single-direction state flow:

```text
terminal bytes
    │
    ▼
Input decoder ──► TUI intent
                      │
                      ▼
                Application update
                  │          │
              new state    effect request
                  │          │
                  │          ▼
                  │      effect runner
                  │          │
                  │      infrastructure
                  │          │
                  ◄──── typed result event
                  │
                  ▼
             app snapshot
                  │
                  ▼
              ViewModel
                  │
                  ▼
               Renderer
                  │
                  ▼
             terminal batch
```

The application update handles an intent/event and returns the next state plus zero or more effects. Effects perform I/O and send typed result events to the state owner. The state owner validates request identity/generation before applying a result.

Do not introduce a single untyped or universal message bus. Keep channels typed and scoped to an owner or a well-defined boundary. The root may route messages, but it should not interpret every subsystem's private protocol.

### Message terminology

- **Intent:** a request from a frontend, such as `NextTrack` or `SearchSubmitted`.
- **Command:** an instruction to an application subsystem or infrastructure port, such as `StartTrack` or `FetchCatalogPage`.
- **Event:** a fact reported by a subsystem, such as `TrackStarted`, `CatalogPageReceived`, or `AudioFailed`.
- **Snapshot:** immutable data sufficient for another component to make a decision or render a view.

Keep command/event payloads small. Prefer stable IDs and domain values over passing implementation records such as workers, file handles, or channel handles.

## 6. Domain components

| Module | Owns |
|---|---|
| `Music` | Track, TrackId, Artist and other provider-independent music values |
| `TrackGroup` | Ordered, deduplicated groups of tracks and their source metadata |
| `Queue` | Queue entries, current index, shuffle ordering, next/previous and queue invariants |
| `PlaybackState` | Playback phases, generations, reports and legal state transitions |
| `Library` | Playlist/favorite/history entities and pure mutation rules |
| `Radio` | Radio session/source values, continuation state and candidate policies |
| `Recommendations` | Pure seed selection and artist-cloud counting; Smart Shuffle pick policy lives in `playback_policy.bend` |

A `TrackGroup` is the common input for group-oriented playback and recommendation operations. It is independent of remote playlist IDs. A local playlist is converted to a TrackGroup at the application boundary.

The Queue is independent of Catalog pages and UI selection. The navigation projection supplies tracks and a selected index. The queue repository stores the metadata in indexed session files; the Queue holds only track keys, ordering, and the current index.

## 7. Application components and contracts

### App update and root

The application root composes subsystem owners and routes public intents/events. It owns only truly global state, such as frontend-independent application status. It must not duplicate PlaybackCoordinator, RadioCoordinator, or LibraryService internal state.

The update/reducer layer is deterministic. It can emit effect descriptions, but must not perform network, filesystem, terminal, or audio I/O while computing a transition.

### PlaybackCoordinator

The sole owner of playback semantics and the queue.

Responsibilities:
- accept Play, Pause, Resume, Stop, Seek, Next, Previous, volume and queue commands;
- select the active track from the queue;
- coordinate track replacement and pending starts;
- advance generations and reject stale AudioEvents;
- apply AudioEngine reports to PlaybackState;
- publish immutable PlaybackSnapshot and QueueSnapshot values.

It does not open audio devices, decode media, resolve URLs, render controls, or own terminal state.

### AudioEngine

The sole owner of the actual audio pipeline and device lifetime.

Responsibilities:
- resolve/open the playable source through an injected port;
- decode, resample, and feed bounded PCM blocks to the sink;
- apply pause, seek, volume and cancellation requests;
- report progress, start, completion and errors;
- ensure replacement and shutdown release the previous worker/device safely.

It receives explicit commands and emits AudioEvents tagged with the playback generation. It does not own the playback queue or decide what track should play next.

### RadioCoordinator

The sole owner of recommendation sessions.

A session contains source identities, seed tracks, continuation state, request state, deduplication state and bounded candidate buffers. It schedules refill and merges source results fairly.

It emits candidate batches and session status. It does **not** mutate the playback queue. PlaybackCoordinator decides when and how candidates are appended or interleaved.

Stop, session replacement, and mode changes invalidate the old generation. Per-source requests are bounded; a global concurrency limit applies across sources. An empty candidate buffer is not EOF while a request is pending. Permanent exhaustion is reported only when all sources are exhausted or permanently failed and no request remains in flight.

### CatalogService

Owns catalog request lifecycle and normalized results. It accepts search/browse/copy requests and returns typed results tagged with request identity. It does not own visible navigation history, selected row, or search editor text.

### LibraryService

Owns library mutations and coordinates persistence through a repository port. It publishes a snapshot after an accepted mutation. File formats and atomic replacement remain in the storage adapter.

### ArtworkService

Owns artwork requests, validation, decoding, cache access and job scheduling. It returns image/render data or a typed failure. Rendering chooses placement; ArtworkService does not know the active screen layout.

## 8. Infrastructure ports and adapters

Infrastructure is replaceable behind narrow, typed contracts.

| Port / adapter | Contract |
|---|---|
| CatalogProvider | Search, browse and continuation requests → normalized CatalogResult |
| PlaybackSourceResolver | Track identity → fresh playable source or typed error |
| AudioSink | Bounded PCM writes, pause/resume, seek where supported, drain/close result |
| Decoder | Source and decode position → bounded PCM blocks and typed reports |
| LibraryRepository | Load and persist Library values |
| PlayedCacheRepository | Read and record played metadata, find and fill decoded audio, prune old entries, and cancel and drain fills at shutdown |
| ArtworkRepository | Fetch, validate and store original artwork bytes |
| TerminalAdapter | Open/restore terminal session, decode input, write render batch, report failures |

Provider-specific details stay inside the YouTube Music adapter. A catalog search result is not itself a playable audio source. The playback path must resolve a fresh source for a selected track.

Infrastructure must not silently replace a failed result with another track, provider, or playback mechanism.

## 9. Presentation and MVVM

The TUI has four responsibilities:

1. **Input decoder:** terminal bytes become typed Key, Pointer, Resize, and terminal events.
2. **Controller:** maps frontend events to application intents. It does not call domain or infrastructure internals.
3. **ViewModel:** maps immutable application snapshots to display-ready values.
4. **Renderer:** maps ViewModels and geometry to terminal cells/escape sequences and emits one output batch.

ViewModels are plain data. They contain no channels, workers, file descriptors, provider objects, mutable domain state, or I/O operations.

Examples:
- `PlayerViewModel`: title, artist, position, duration, volume, paused, shuffle mode, repeat mode, can-seek, can-skip, notice.
- `CatalogViewModel`: heading, query text, rows, selected index, loading state, pagination state.
- `LibraryViewModel`: playlist rows, selected target, favorite state.
- `AppViewModel`: current page, overlays, status and viewport-dependent presentation metadata.

The renderer is a function of a ViewModel, geometry and rendering resources. It does not decide playback or navigation behavior. Mouse regions are produced from the same geometry used for drawing, and input routing returns intents.

## 10. Asynchronous work and failure handling

- Every replaceable workflow has a monotonically increasing generation.
- Every independently concurrent request has a request ID; a generation alone is insufficient when multiple requests may coexist in one session.
- A result is validated by its owner before it changes state.
- Cancellation is an optimization. Identity/generation validation is the correctness boundary.
- Failures are typed values at module boundaries. Human-readable text is produced at the presentation boundary.
- A partial success remains useful: for example, tracks already received from Radio remain playable if a later continuation request fails.
- Channel closure, worker termination, sink close/drain and storage failure are explicit outcomes, not implicit success.
- Keep progress reporting bounded/coalesced. UI refresh frequency must not determine audio or network worker frequency.

## 11. Proposed source layout

This is the intended logical layout. Existing flat modules may be moved incrementally; do not perform a mechanical directory shuffle without changing ownership.

```text
src/
├── domain/
│   ├── music.bend
│   ├── track_group.bend
│   ├── queue.bend
│   ├── playback_state.bend
│   ├── library.bend
│   ├── radio.bend
│   └── recommendations.bend
├── application/
│   ├── app_state.bend
│   ├── app_message.bend
│   ├── app_update.bend
│   ├── audio_engine.bend
│   ├── audio_ports.bend
│   ├── playback_coordinator.bend
│   ├── radio_coordinator.bend
│   ├── catalog_service.bend
│   ├── catalog_ports.bend
│   ├── library_service.bend
│   └── artwork_service.bend
├── presentation/
│   └── tui/
│       ├── input.bend
│       ├── controller.bend
│       ├── view_model.bend
│       ├── renderer.bend
│       ├── layout.bend
│       ├── player_panel.bend
│       ├── catalog_view.bend
│       ├── library_view.bend
│       └── menus.bend
├── infrastructure/
│   ├── audio_backend.bend
│   ├── catalog_provider.bend
│   ├── ytmusic/
│   ├── audio/
│   ├── storage/
│   └── terminal/
├── composition/
│   ├── audio.bend
│   └── catalog.bend
└── main.bend
```

Small low-level modules such as color, Unicode width, JSON, safe text and frame primitives may remain separate shared modules. They must not become alternate owners of application state.

## 12. Migration plan

Migrate incrementally, with a compiling application after each extraction.

1. **Define the contracts.** Establish ownership and public message/snapshot types before moving implementation.
2. **Separate Domain Queue from transport/UI controls.** Queue policy must not depend on Catalog entries or terminal input.
3. **Extract PlaybackCoordinator and AudioEngine from TUI.** PlaybackCoordinator owns playback state, queue policy and generation/report interpretation. AudioEngine owns worker creation, cancellation/release, progress-report polling and settings-channel delivery. Source resolution, decoder execution and PCM output are explicit compile-time ports in `application/audio_ports.bend`; concrete adapters are bound by the audio composition root. This keeps dynamic dispatch, per-block allocations and runtime adapter selection out of the PCM hot path.
4. **Extract RadioCoordinator.** Completed: source/session/refill state is owned by `application/radio_coordinator.bend`; PlaybackCoordinator receives candidate batches and applies them to its queue.
5. **Extract CatalogService and LibraryService.** Both are implemented in `application/catalog_service.bend` and `application/library_service.bend`. LibraryService opens the Library and applies parsed Drift imports through the injected repository. Library edits use the same repository update port. `library_menu.bend` retains the latest committed snapshot for menu projection. Moving that snapshot into application session state remains a separate step.
6. **Complete TUI MVVM boundary.** TUI emits intents and renders ViewModels; remove direct references to worker/provider/storage internals.
7. **Simplify main.** Keep it as composition root and frontend launcher.

For each step:
- identify the old state owner and the new owner;
- define the public contract before moving code;
- preserve existing behavior and IDs;
- move implementation, not duplicate it;
- add or adapt focused tests;
- compile the production entry point and run relevant tests;
- remove compatibility wrappers only after all callers have migrated.

## 13. Testing strategy

- **Domain:** pure tests for Queue ordering/shuffle, TrackGroup invariants, playback transitions, Radio deduplication/merge and Library rules.
- **Application:** command/event sequences, stale generations, request correlation, cancellation, partial failures and state ownership.
- **Infrastructure:** boundary tests for provider parsing, decoder EOF/errors, sink writes/drain, atomic storage and terminal restoration.
- **Presentation:** ViewModel derivation, layout and hit-region consistency, input-to-intent mapping, frame invalidation and output failure.
- **Integration:** run the actual executable with fake provider/audio/storage ports where practical; separately verify real provider and device behavior.

A test of a pure state transition does not claim to verify a network, decoder, terminal, or physical audio device.

## 14. Performance constraints

- Keep the runtime suitable for a single CPU core; parallelism is for blocking I/O and independent bounded work, not speculative thread proliferation.
- Avoid unbounded queues and retained histories in long-lived sessions.
- Keep audio buffering in frames with explicit high/low water marks and backpressure.
- Coalesce progress events and avoid rebuilding/rendering the TUI when the visible state did not change.
- Prefer compact domain values and explicit snapshots; do not copy large media buffers through application messages.
- Measure allocations, render work, output bytes, and worker scheduling before adding caches or claiming performance improvements.
- Module boundaries must reduce coupling, not introduce serialization, dynamic dispatch, or unnecessary copies.

## 15. Current implementation mapping

The current tree already contains useful pieces, but some responsibilities are still concentrated in `tui.bend`.

| Current code | Target responsibility |
|---|---|
| `playback.bend` | Domain PlaybackState and report policy |
| `queue.bend` | Domain Queue entries, capture, formula-epoch shuffle visiting order, ascending remaining positions and step policy |
| `controls.bend` | Volume scaling, playhead/time calculations, seek and slider math |
| `track_group.bend`, `recommendations.bend` | Domain TrackGroup and recommendation rules |
| `radio_queue.bend` | Domain Radio queue/deduplication policy |
| `application/radio_coordinator.bend` | Application Radio session state, source refill and candidate events |
| Playback state/queue transitions in `tui.bend` | Application PlaybackCoordinator |
| `application/playback_snapshot.bend` | Pure `PanelSnapshot` published by PlaybackCoordinator for presentation; keeps the view model out of the coordinator's foreign-effect import graph; carries the shuffle mode, repeat mode and optional Group Radio `StreamInfo` (title + heard tracks) that drive footer and dashboard state |
| `application/playback_policy.bend` | Pure next/previous pick policy for sequential, Shuffle and Smart modes, including the explicit played-history stack Previous walks |
| `application/recommendation_sampler.bend` | Single-flight background sampler worker shared by Smart Shuffle and Group Radio: lazy per-seed pages, 1500 ms cooldown after each finish, formula-epoch seed rotation, dead seeds excluded for the session; playback/UI never block on it |
| `presentation/tui/dashboard.bend` | Pure Group Radio art dashboard: heard-artist cloud around the now-playing track, static-dot center marker, and orbit dots selected per position by a deterministic hash with radial jitter (no regular ring pattern, no diagnostics) |
| `application/audio_engine.bend` | Worker lifecycle, settings delivery and report-channel adapter owned by AudioEngine |
| `application/audio_ports.bend` | Typed playback input/source result plus cancellation/report operations shared across the application boundary |
| `application/cache_ports.bend` | Typed played-cache repository commands and outcomes |
| `music_player.bend` | Playback orchestration over injected source resolver, decoder, and played-cache repository ports |
| `decoder.bend`, `tone.bend` | Decode and tone pumps over injected audio open/write/close compile-time ports |
| `infrastructure/audio_backend.bend` | Concrete source resolver, FFmpeg decoder and PCM audio-device adapters |
| `infrastructure/playback_cache_repository.bend` | Concrete PlayedCacheRepository adapter |
| `composition/audio.bend` | Binds source, decoder, sink and cache repository ports to AudioEngine/PlaybackCoordinator; exposes ready-to-use commands to TUI/CLI |
| `application/catalog_service.bend`, `playlist_copy.bend`, `radio_service.bend` | Catalog jobs, playlist copies, and Radio batches over the injected provider |
| `application/catalog_ports.bend` | Typed page and full-search requests and the compile-time fetch signature |
| `catalog.bend` | Catalog values, pure parsing and request encoding, and retry rules |
| `infrastructure/catalog_provider.bend` | YouTube Music transport, IPv6 POST probe, and bounded retries |
| `composition/catalog.bend` | Binds the provider for TUI jobs, CLI search, and cover recovery |
| `library.bend` | Domain Library values and pure mutation rules |
| `application/library_service.bend` | Library startup and Drift import through the repository port |
| `application/library_ports.bend` | Typed Library load and atomic update signatures and commit outcomes |
| `application/navigation.bend` | Pure current-page materialization, semantic History intents, local page construction and playback row projection |
| `composition/history.bend` | Archive and restore inactive navigation pages, manage file ownership, and apply late catalog results |
| `application/queue_ports.bend` | Indexed session track storage contract for playback |
| `selection.bend` | Domain-independent semantic row movement and viewport selection math |
| `presentation/input_map.bend` | Mapping physical terminal keys to application navigation intents and semantic selection moves |
| `library_menu.bend` | Library menu selection/editor and cached display snapshot; no direct storage access |
| `infrastructure/library_repository.bend` | Library file format, reload under lock, and atomic replacement |
| `composition/library.bend` | Binds the file repository and the Drift reader for the TUI |
| `cover_loader.bend`, `cover_state.bend`, `artwork.bend` | Application ArtworkService plus presentation placement |
| `presentation/tui/view_model.bend` | Presentation ViewModel and display-ready state derivation |
| `presentation/tui/browser_update.bend` | Browser catalog transitions extracted from `tui.bend`: search draft editing and submission, catalog start/poll and reply application, playlist continuation requests, list clamping, and history-change notices. Catalog start, history storage, and library copy updates go through the existing composition modules; terminal routing and playback activation stay in `tui.bend` |
| `tui_view.bend`, `presentation/tui/draw_prepare.bend`, `draw_present.bend`, `draw_runtime.bend`, `render_types.bend` | Presentation Renderer and its narrow input/result contract |
| `player_panel.bend`, `frame.bend` | Presentation geometry and frame primitives |
| `keys.bend`, `mouse.bend`, `tty_session.bend`, `terminal_io.bend` | Physical input decoding and Infrastructure terminal adapter |
| `main.bend` | Composition root / CLI entry point |

This mapping is transitional. Do not preserve a misleading dependency just because a file currently has a convenient name.

## 16. Migration status (2026-12-02)

The migration is incremental. The following boundaries have been extracted from the former monolithic `tui.bend`:

- `application/playback_coordinator.bend` owns playback state, queue-facing transport operations, pending track replacement, generation validation and playback report interpretation. It holds an `AudioEngine.Worker` handle and a `RadioCoordinator.Handle`; it applies candidate batches to the playback queue but does not own Radio sources, continuation state or refill requests. It also projects immutable `PanelSnapshot`, notice, active-track and current-track values for presentation. TUI retains `Sound` as opaque application state and uses coordinator operations for transport, volume, shutdown and initialization; it no longer constructs or inspects `SoundPrefs`, `TrackView` or worker internals.
- `application/audio_engine.bend` owns the TUI playback worker lifecycle: start, cancellation/release, report polling, progress-counter access and settings-channel synchronization. `PlaybackCoordinator` no longer creates worker channels or calls `MusicPlayer.play` directly. The one-shot CLI sources also pass through AudioEngine. `main.bend` and TUI obtain ready-to-use commands from `composition/audio.bend`; the CLI still owns its terminal/session loop and report presentation.
- `application/audio_ports.bend` defines the typed local and remote playback inputs and source-resolution result. `application/cache_ports.bend` defines `Find`, `Record`, `Fill`, `Recent`, `Prepare`, and `Shutdown` commands. `MusicPlayer` receives source resolution, decoding, and cache access as compile-time function ports. The decoder and tone pumps call their specialized audio device operations directly. These calls do not dispatch through function pointers or allocate or copy a backend object per PCM block.
- `infrastructure/audio_backend.bend` binds the source resolver, FFmpeg decoder, and PCM device. `infrastructure/playback_cache_repository.bend` adapts native storage to the cache port. `composition/audio.bend` binds both adapters for AudioEngine and PlaybackCoordinator, and routes startup pruning, TUI History reads, and CLI and TUI shutdown through the same cache repository. `played_cache.bend` retains the shared cache directory and artwork setup; it does not expose playback storage operations.
- `application/radio_coordinator.bend` owns Radio session state: source identities, blocked/seen track IDs, continuation/refill state and its bounded reply channel. It fetches recommendations, polls refill results and emits `Candidates` updates. It never mutates the playback queue. TUI only projects the current History page into a Radio state and passes the resulting handle to PlaybackCoordinator.
- `queue.bend` now owns the playback queue model and its pure policy. It has no dependency on terminal input, renderer state, or transport controls. Catalog pages are converted into queue tracks at the application boundary; playback/Radio code uses its explicit queue API. `controls.bend` is limited to volume, elapsed time, seek and slider calculations.
- `presentation/tui/state.bend` owns the TUI navigation/session types.
- `presentation/tui/view_model.bend` owns display-ready state derivation, including player-panel and context-independent row data. The player-panel projection accepts `PlaybackSnapshot.PanelSnapshot`; it has no dependency on `PlaybackCoordinator.Sound`, `PlayRequest`, `Worker` or channel handles.
- `presentation/tui/draw_prepare.bend`, `draw_present.bend`, `draw_runtime.bend` and `render_types.bend` implement a narrow renderer boundary. The renderer accepts a `Render.Input` and returns `Drawn` or `Failed`; it does not receive Browser, Lookup, Sound, playback workers or the full TUI Session.
- `presentation/tui/context_menu.bend` contains pure context-menu item projections.
- `MusicPlayer` records metadata when listening qualifies and starts a background fill only after a successful record for remote playback. A lookup reports a hit, a miss, or a failure. Lookup failures warn before playback resolves a remote stream; an unavailable directory also disables further cache work for that playback segment. A duplicate fill reports `FillBusy`, and a cancelled fill reports `FillCancelled`. Neither is a successful fill.
- Cache fills outlive track skips. The directory lock protects history writes, reads, pruning, and final publication. The fill holds a lock on its temporary file while decoding and downloading, without holding the directory lock. A final rename publishes complete PCM; history remains readable while the fill runs. The CLI and TUI signal playback cancellation before `Shutdown`. The repository then rejects new fills, signals active cache decoding and cache-originated artwork downloads, and waits for active fills to clean up. That cancellation does not apply to interactive artwork.

The old draw pipeline's intermediate channels and large draw wrapper records have been removed in favor of a direct prepare → artwork update → render/write flow. This also removed the production compiler's arity-over-247 failure.

`application/catalog_service.bend` owns request generations, pending state, reply delivery, and the selected address family. It handles search, browse, playlist copy, recommendation, and Radio continuation jobs. It rejects stale replies, and closing a session closes its reply channel without cancelling an in-flight transport process. The TUI still applies accepted replies to the visible History page. CatalogService, Playlist Copy, and Radio receive the same typed provider port. The catalog composition root binds the YouTube Music adapter for TUI, CLI, and cover recovery. The audio composition root binds it for Radio queue refill. `catalog.bend` has no network effects.

`application/library_ports.bend` defines compile-time load and update ports. Updates return `Saved` with the committed snapshot and any cleanup warning, or `SaveFailed` with the cause. The file adapter loads the latest `library.json` while holding `.library-lock`, applies the domain command, and syncs and renames a temporary file in the same directory. `composition/library.bend` binds that adapter for LibraryService startup, Drift import, and menu edits. `library_menu.bend` adopts the returned snapshot only on `Saved`; it does not read or write the file directly.

Pure navigation helpers in `application/navigation.bend` materialize the active page against a Library snapshot, construct local pages, resolve the active local target, and project playable rows. `composition/history.bend` applies Back, Forward, and Select intents. It stores inactive pages as anonymous session files and closes snapshots when it restores, replaces, or drops them. Only the active page, snapshot references, and pending tickets remain in the navigation trail. The existing 64-entry history limit is unchanged. `History.Position.SelectRow`, `ResultRows`, and `Selection` no longer depend on `Keys.Key` or import the terminal key decoder. `presentation/input_map.bend` is the single mapping edge from physical arrows/PageUp/PageDown/Home/End to semantic `Selection.Move` and `Navigation.Intent` values. TUI and LibraryMenu translate input at that edge; the application/domain side receives only semantic operations.

This is not yet a full Browser reducer. `presentation/tui/browser_update.bend` now owns the Browser catalog transitions described above, and `tui.bend` still routes terminal input, owns the Session loop, and coordinates playback activation. The remaining migration work is an application-level Browser update with the history-storage and catalog-start effects behind injected ports; the `Browser` value itself still lives in presentation state.

### Catalog IPv4 fallback

A real YouTube Music request exposed a difference between checking generic site reachability and checking catalog POST requests: IPv6 could return HTTP 200 with an empty catalog while the same request over IPv4 returned tracks. Startup now performs one bounded IPv6 POST to the actual InnerTube Search endpoint and accepts IPv6 only when the response contains a track renderer. The chosen family is passed into CatalogService, RadioCoordinator, TTY artwork state and cover recovery, so the TUI session does not repeatedly probe. One-shot `--search` performs its own probe; audio-only commands skip it. Catalog fetches also retry over IPv4 when an IPv6 request yields a valid but empty `Rows` or `PlaylistRows` result. This path is shared by Search, Browse and Radio. `PlaylistRows` fallback preserves its continuation sources and blocked track IDs so Radio can continue the same session. The CLI labels this neutrally as `IPv4 fallback used`.

Earlier validation before the CatalogService extraction (2026-12-01): production Bend C generation passed; a clean optimized native `make all` build completed with `-O2`. That installed binary matched the `/tmp/playtone-radio-o2/playtone` build by SHA-256 and was kept as `~/.local/bin/playtone.pre-catalog-service` when the newer CatalogService build was installed. The earlier fixture suite covered controls, player panel, history, frame/selection, catalog (including empty-IPv6 fallback policy and Radio metadata preservation), TrackGroup, RadioQueue, recommendations, catalog-radio, key input, Library contract/storage I/O and C-linked played-cache behavior. The earlier CLI and complete PTY suites also passed before the CatalogService migration.

Follow-up validation after CatalogService extraction (2026-12-01): production Bend C generation and a clean native `-O2` build passed. Typed catalog tests passed, including the new API-level IPv6 probe policy and family persistence after fallback. CLI integration passed with fixtures for unavailable IPv6, HTTP 200 with an empty catalog, IPv4 recovery, retry limits and TLS errors. Fullscreen PTY integration passed (`Fullscreen PTY integration tests passed`, exit code 0, 47.60 s), covering app menu/import, Library navigation, playlist copy and retry, paging, playback, mouse/motion, artwork transfer/recovery, offline cache replay, cache cancellation and terminal restoration. Isolated PTY runs for Playlist Copy, artwork recovery, cover rendering and 1200-event mouse motion also passed. The installed `~/.local/bin/playtone` matches `/tmp/playtone-net-o2/playtone` by SHA-256 (`d6ad63d1703077a88a536d3394574cf6753d320f5e65a90368728e0bd57733b5`); the replaced binary is preserved as `~/.local/bin/playtone.pre-catalog-service`, and `playtone.pre-radio-coordinator` is unchanged. A live `playtone --search 'chill and chill'` returned 20 tracks with IPv6 selected by the startup API probe and no IPv4 fallback notice. The uncommitted working tree at that time was subsequently saved in the checkpoint commit `cf08e3f`.

## AudioEngine extraction validation (2026-12-02)

`bend src/main.bend` code generation passed after moving worker lifecycle ownership into `application/audio_engine.bend`, routing the one-shot CLI audio sources through the audio composition root, and moving player-panel projection behind `PlaybackCoordinator.PanelSnapshot`. The focused `tests/audio_engine.bend` contract test passed. `tests/tui_cli.bend --audio-engine` passed against a native fixture binary built with the repository's `av_input.c` and `cover_input.c` wrappers; this covers play, pause/resume, volume/mute, seek, next/previous, stop and audio sink startup failure. The full `tests/cli.bend` integration suite also passed, covering test tone, local file playback, audio-open failure, CLI argument handling and catalog search. At that validation point, binaries were built under `/tmp` and the then-installed executable was not replaced; it was updated later in this session.

## LibraryService validation (2026-12-01)

After the LibraryService extraction, production `bend src/main.bend -o ...` code generation passed and the generated executable started with the expected CLI help. The focused checks passed: `tests/library_menu.bend`, `tests/library.bend`, the new native `tests/library_service.bend` integration test, and `tests/library_io.bend` storage integration. `tests/tui_cli.bend --app-menu` passed against the new executable, covering Drift import failures, successful import, saved playlists, Favorites and a second import. `--playlist-copy` PTY integration also passed against the new executable. `git diff --check` passed, and `rg` confirmed that neither `tui.bend` nor `library_menu.bend` imports or calls the storage/Drift modules directly.

At that point, the full PTY suite stopped in the unrelated `NormalRun` scenario while waiting for `ZYXWVUTSRQP`. The same failure reproduced with the pre-extraction `/tmp/playtone-net-o2/playtone` binary and the same harness. The Library-specific PTY workflows passed separately. This verification used an `-O0` build and did not replace the installed executable.

With the repository ports in place, the independent port tests passed without the file adapter. The native Library tests passed for reloads, lock rejection, and failed writes. The full CLI and fullscreen PTY suites passed with the new `-O2` build, including Drift import, playlist copy, and persistence after restart. The native played-cache tests passed with the shared track codec.

## Navigation validation (2026-12-01)

`application/navigation.bend` is covered by the new `tests/navigation.bend`: local Library-page materialization, opening/resolving local targets, playback-queue capture, History Back/Forward and Up/Down/PageDown selection. The native test executable passed. `tests/history.bend` and `tests/library.bend` passed. Production Bend code generation passed after wiring the module into `tui.bend`, and a fresh native `-O0` build linked and started with the expected CLI help. The new build passed the `--app-menu` and `--playlist-copy` PTY workflows. The installed binary was not replaced by this architecture refactor.

## Semantic navigation input validation (2026-12-01)

`History.Position.SelectRow` now stores `Selection.Move` instead of `Keys.Key`. `result_rows.bend` and `selection.bend` no longer import the terminal key module. `application/navigation.bend` accepts `Back`, `Forward` and semantic `Select` intents; `presentation/input_map.bend` maps physical arrows, page keys, Home and End into those values. Both TUI and LibraryMenu use this presentation mapping, leaving menu editing and other non-navigation key handling in their existing UI paths.

Validation passed: the native `tests/navigation.bend` suite (including key-to-intent mapping, Back/Forward, row movement and near-end refill policy), `tests/keys.bend`, `tests/history.bend`, `tests/library_menu.bend`, and `tests/frame.bend`; `git diff --check`; production `bend src/main.bend -o ...` code generation; fresh native `-O0` build and `--help`; `--app-menu` and `--playlist-copy` PTY workflows. The binary was built for verification under `/tmp` and was not installed over `~/.local/bin/playtone`.

## Audio port extraction validation (2026-12-02)

`MusicPlayer` no longer imports the concrete source resolver or decoder. It receives both as compile-time function ports, and its real stream orchestration was exercised with fake resolver/decoder implementations in `tests/audio_ports.bend`. The fake resolver returned a deterministic source and the fake decoder validated the selected input and playback settings; the test completed without provider/network access or a physical audio device. The decoder's PCM pump now receives audio open/write/close operations as compile-time ports, while the tone pump receives write/close operations. Their concrete FFmpeg/source/ALSA implementations are bound in `infrastructure/audio_backend.bend` and `composition/audio.bend`.

Validation passed: production `bend src/main.bend` code generation; `make ... audio-engine-tests audio-port-tests`; decoder reconnect/seek tests (including five HTTP 503 responses, exhausted reconnect handling and HTTP 403 redaction); played-cache integration (exact PCM replay, failed fills and expiration cleanup); and a native O0 production executable with working `--help`. `git diff --check` and architecture-boundary scans are part of final validation. The tests/builds in this section were performed under `/tmp`; no commit was created.

The optimized `-O2` production build passed and its CLI integration suite passed. The TUI playback PTY suite passed on the matching O0 fixture executable, including transport controls and sink-start failure. At that point, the installed `~/.local/bin/playtone` matched the optimized `/tmp/playtone-ports-release/playtone` build by SHA-256 (`92306b30f6e47b558b93d0e19b071a8f26b5240b148a9403ce44230f5cc1ffcd`). The previously installed executable from before the audio-port extraction is preserved as `~/.local/bin/playtone.pre-audio-ports-20261202`; the older pre-AudioEngine executable is also retained as `~/.local/bin/playtone.pre-audio-engine-20261202`.

## Played-cache repository validation (2026-12-02)

`tests/audio_ports.bend` runs `MusicPlayer` with an independent repository, resolver, and decoder, without linking the production media libraries. It checks local hits, remote misses, metadata records, asynchronous fill requests, and warning propagation for cache failures. The native cache test checks exact PCM replay, failure reporting, expiration, concurrent reads and writes during a gated fill, duplicate-fill handling, and shutdown cleanup. The full CLI and fullscreen PTY suites passed, including offline replay, filling after a skip, quitting during a fill, and terminal restoration. Bend C generation, the native `-O2` build under `/tmp/playtone-next-release`, and `--help` passed. That tested build was later installed at `~/.local/bin/playtone` and verified by SHA-256. The previous binary was kept at `~/.local/bin/playtone.pre-played-cache-repository-20261202`.

## Catalog provider validation (2026-12-02)

The independent provider test covers request generations, stale and late replies, playlist page order, effective address family, and Radio candidate filtering. The real adapter test uses a curl fixture to check that empty IPv6 Browse and Radio pages retry over IPv4 with the same continuation, that Radio retains its blocked track IDs, and that a failed IPv4 retry reports both causes once. Catalog parsing, Track Radio, History, Radio queue, and recommendation tests passed. The full CLI and fullscreen PTY suites passed against builds under `/tmp/playtone-catalog-provider-release`. Production Bend C generation, the native `-O2` build, and `--help` passed. This build was not installed.

The History proof now supplies all six fields to `History.Fetching`. Back and Forward, branch cleanup, and replies for inactive pages are covered by the native History tests. The IPv6 startup-probe laws now match the implemented policy: a successful probe response containing a track renderer prefers IPv6, and a successful but empty IPv6 response falls back to IPv4. `PanelSnapshot` was extracted from `application/playback_coordinator.bend` into the pure `application/playback_snapshot.bend`, so the presentation view model no longer imports the coordinator; that removes the foreign-effect definitions (`music_player`, `audio_engine`, `playback_coordinator`, `errors`) from the proof import graph, and `bend PROOF.bend --verdict` now reports `ALL PROOFS CHECK`. The native history, navigation, and session-queue tests link the session-blob C code and must be compiled with `bend -o` rather than run through the interpreter. Repeat mode was added on the same boundaries: `Playback.Repeat` (`Off`/`All`/`One`) and its cycle laws live in `playback.bend`, `Queue.advance_wrap` in `queue.bend`, EOF selection in `PlaybackCoordinator.ended_queue`, and the `↻` footer button plus `R` key in the presentation layer; manual Next still does not wrap.

## Smart Shuffle, Group Radio streaming, and dashboard validation (2026-12-11)

Unified Shuffle is implemented on the boundaries above: one `Playback.ShuffleMode` (`ShuffleOff`/`Shuffle`/`Smart`) cycles off → Shuffle → Smart → off in the footer (`⇄` grey/green, Smart cyan `⇄✦`), visiting remaining queue tracks in the formula-epoch order from `queue.bend` without materializing a permutation. Smart Shuffle and Group Radio sampling run only in the single-flight `recommendation_sampler.bend` worker (one catalog request in flight, 1500 ms cooldown, lazy per-seed pages, dead seeds not retried); the coordinator polls it, so recommendation work never blocks playback or UI. Smart Shuffle starts sampling lazily and prefetches one sampled candidate in the last 20 seconds of the current track; `AudioEngine` prefetch checks the played cache first and invokes the source resolver only on a miss. Group Radio appends sampled tracks to a growing queue and, while streaming, `PanelSnapshot.stream` drives two presentation changes: `dashboard.bend` replaces the track list with the heard-artist cloud around a static `●` center marker (orbit dots are hash-selected per position with ±5% radial jitter rather than placed by a regular step, and no sampling diagnostics are shown), and the player footer hides the Shuffle button and its click region while Repeat cycles only off ↔ one (`Playback.cycle_repeat_one_only`; repeat-all normalizes to one). Pressing `S` during a stream ends it through the existing shuffle-apply path with Shuffle off. Verification for this state: `bend PROOF.bend --verdict` reports `ALL PROOFS CHECK` (235 laws, including repeat-one-only cycling and dashboard orbit-roll thresholds), and the native `tests/dashboard.bend`, `tests/player_panel.bend`, `tests/playback_policy.bend`, and `tests/queue.bend` suites pass. `make` builds the production binary, which was installed to `~/.local/bin/playtone` by rename-over; a player instance already running keeps its previous image until restarted.
