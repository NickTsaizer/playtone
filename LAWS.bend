import Base
import ./src/artwork.bend as Artwork
import ./src/color.bend as Color
import ./src/playback.bend as Playback
import ./src/audio.bend as Sink
import ./src/listened.bend as Listened
import ./src/json.bend as Json
import ./src/catalog.bend as Catalog
import ./src/safe_text.bend as Text
import ./src/ytmusic.bend as Music
import ./src/layout.bend as Layout
import ./src/keys.bend as Keys
import ./src/frame.bend as Frame
import ./src/selection.bend as Selection
import ./src/history.bend as History
import ./src/duration.bend as Duration
import ./src/library.bend as Library
import ./src/controls.bend as Controls
import ./src/mouse.bend as Mouse
import ./src/player_panel.bend as Panel
import ./src/tui_view.bend as View
import ./src/terminal.bend as Terminal

law wide_cover_uses_entire_details_column:
  {Artwork.slot(Layout.Frame{106n, 35n, Layout.Columns{19n, 59n, 28n}, Layout.Rows{1n, 29n, 5n}}) == Artwork.Slot{2n, 79n, 28n, 14n, False{}} : Artwork.Slot}

law narrow_window_has_no_cover:
  {Artwork.slot(Layout.Frame{87n, 35n, Layout.Columns{16n, 71n, 0n}, Layout.Rows{1n, 29n, 5n}}) == Artwork.Slot{2n, 88n, 0n, 0n, False{}} : Artwork.Slot}

law cover_and_placeholder_keep_metadata_on_same_row:
  for item: Maybe<&2, Catalog.Entry>
  for background: String
  {View.detail_row(28n, 14n, View.Details{item, 14n, True{}, background, False{}}) == View.detail_row(28n, 14n, View.Details{item, 14n, False{}, background, False{}}) : String}

law kitty_takes_priority_over_sixel:
  {Artwork.request(Artwork.Probe{True{}, True{}, 16, Some{Artwork.Pixels{10n, 20n}}}, 1000, Artwork.Slot{2n, 79n, 28n, 14n, False{}}, Some{Artwork.Source{"ABCDEFGHIJK", ""}}) == Some{Artwork.Spec{Artwork.Source{"ABCDEFGHIJK", ""}, 1000, 280, 280, 28n, 14n, 0, 0}} : Maybe<&2, Artwork.Spec>}

law player_cover_reserves_the_border_pixels:
  {Artwork.request(Artwork.Probe{True{}, False{}, 16, Some{Artwork.Pixels{10n, 24n}}}, 1000, Artwork.Slot{31n, 1n, 10n, 5n, True{}}, Some{Artwork.Source{"ABCDEFGHIJK", ""}}) == Some{Artwork.Spec{Artwork.Source{"ABCDEFGHIJK", ""}, 1000, 100, 120, 10n, 5n, 0, 3}} : Maybe<&2, Artwork.Spec>}

law sixel_guard_does_not_shorten_the_footer:
  {Layout.frame(Layout.guard_sixel(Layout.viewport(106n, 35n), True{})) == Layout.Frame{106n, 34n, Layout.Columns{19n, 59n, 28n}, Layout.Rows{1n, 28n, 5n}} : Layout.Frame}

law stale_cover_cannot_draw_for_new_selection:
  for place: Artwork.Slot
  for pixels: String
  {Artwork.overlay(None{}, place, Some{Artwork.Spec{Artwork.Source{"b", ""}, 0, 280, 280, 28n, 14n, 16, 0}}, Some{Artwork.Rendered{Artwork.Spec{Artwork.Source{"", ""}, 0, 280, 280, 28n, 14n, 16, 0}, pixels}}) == Artwork.Overlay{None{}, "", ""} : Artwork.Overlay}

law wide_top_bar_centers_search:
  {View.top_columns(106n) == View.TopColumns{35n, 35n, 36n} : View.TopColumns}

law compact_top_bar_prioritizes_search_over_messages:
  {View.top_columns(28n) == View.TopColumns{16n, 12n, 0n} : View.TopColumns}

law compact_header_sends_notices_below_search:
  for notice: String
  {View.message_overflow(View.top_columns(51n), notice) == Bool.pick(String, Nat.is_lt(0n, Frame.width(notice)), notice, "") : String}

law dim_background_blends_reported_colors_halfway:
  {View.dim_background(Some{Color.RGB{1, 2, 3}}, Some{Color.RGB{32, 64, 96}}) == Terminal.bg_rgb(Color.RGB{17, 33, 50}) : String}

law dim_background_uses_black_without_default_report:
  for black: Maybe<&2, Color.Rgb>
  {View.dim_background(black, None{}) == Terminal.bg_index(0) : String}

law dim_background_uses_black_without_slot_report:
  for background: Maybe<&2, Color.Rgb>
  {View.dim_background(None{}, background) == Terminal.bg_index(0) : String}

law full_slider_uses_heavy_line:
  {Panel.slider(4n, 100, Some{100}) == Terminal.csi("32m") ++ "━━━━" ++ Terminal.csi("39m") : String}

law releasing_outside_button_does_not_click:
  {Mouse.release(Some{Mouse.Region{Mouse.Toggle{}, Mouse.Span{12n, 10n, 1n}, Mouse.Button{}}}, Mouse.Point{13n, 10n}, None{}) == Mouse.NoneTaken{} : Mouse.Action}

law new_library_has_empty_liked_playlist:
  {Library.tracks(Library.empty(), Library.Liked{}) == Some{[]} : Maybe<&2, List<&2, Music.Track>>}

law new_library_has_no_custom_playlist:
  for id: U32
  {Library.tracks(Library.empty(), Library.Custom{id}) == None{} : Maybe<&2, List<&2, Music.Track>>}

law removing_from_empty_membership_is_noop:
  for id: Music.TrackId
  {Library.erase([], id) == [] : List<&2, Music.Track>}

law saving_same_track_id_does_not_duplicate_membership:
  for title: String
  for artist: String
  {Library.put([Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "Original", "Artist", None{}, None{}, None{}}], Music.Track{Music.TrackId{"ABCDEFGHIJK"}, title, artist, None{}, None{}, None{}}) == [Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "Original", "Artist", None{}, None{}, None{}}] : List<&2, Music.Track>}

law track_activation_routes_to_audio:
  for track: Music.Track
  {Catalog.activate(Some{Catalog.Song{track}}) == Catalog.PlaySong{track} : Catalog.Action}

law artist_activation_routes_to_artist_page:
  for id: Catalog.ArtistId
  for title: String
  {Catalog.activate(Some{Catalog.Artist{id, title, ""}}) == Catalog.OpenPage{title, Catalog.BrowseArtist{id}} : Catalog.Action}

law playlist_activation_routes_to_playlist_page:
  for id: Catalog.PlaylistId
  for title: String
  {Catalog.activate(Some{Catalog.Playlist{id, title, ""}}) == Catalog.OpenPage{title, Catalog.BrowsePlaylist{id}} : Catalog.Action}

law empty_selection_emits_no_action:
  {Catalog.activate(None{}) == Catalog.NoAction{} : Catalog.Action}

law playlist_id_cannot_be_used_as_artist_id:
  {Catalog.artist_id("VLPLabcdefghijklmnopqrst") == None{} : Maybe<&2, Catalog.ArtistId>}

law duration_rejects_seconds_outside_minute:
  {Duration.parse("1:60") == None{} : Maybe<&2, U32>}

law duration_keeps_hour_fields:
  {Duration.parse("1:02:03") == Some{3723} : Maybe<&2, U32>}

law back_then_forward_restores_entire_entry:
  for previous: History.Page
  for current: History.Page
  for older: List<&2, History.Page>
  for later: List<&2, History.Page>
  {History.forward(History.back(History.Trail{previous <> older, current, later})) == History.Trail{previous <> older, current, later} : History.Trail}

law new_page_retires_forward_branch:
  for current: History.Page
  for future: List<&2, History.Page>
  for next: History.Page
  {History.push(History.Trail{[], current, future}, next) == History.Trail{[current], next, []} : History.Trail}

law search_reply_cannot_change_page_with_wrong_ticket:
  for query: String
  for answer: Catalog.Search
  {History.resolve(History.Trail{[], History.Page{History.SearchPage{query}, History.Awaiting{1n}}, []}, 2n, answer) == History.Trail{[], History.Page{History.SearchPage{query}, History.Awaiting{1n}}, []} : History.Trail}

law search_reply_does_not_select_page_in_forward_history:
  for query: String
  {History.current(History.resolve(History.Trail{[], History.Page{History.StartPage{}, History.Welcome{}}, [History.Page{History.SearchPage{query}, History.Awaiting{1n}}]}, 1n, Catalog.Rows{[]})) == History.Page{History.StartPage{}, History.Welcome{}} : History.Page}

law unchanged_row_emits_no_output:
  {Frame.diff_rows(1n, ["same"], ["same"]) == "" : String}

law changed_second_row_repaints_at_its_own_coordinates:
  {Frame.diff_rows(1n, ["same", "old"], ["same", "new"]) == Frame.position(2n) ++ "new" : String}

law narrow_clip_does_not_split_wide_glyph:
  {Frame.fit(2n, "a界") == "a " : String}

law enough_cells_keep_wide_glyph:
  {Frame.fit(3n, "a界") == "a界" : String}

law cyrillic_text_keeps_its_letters:
  {Frame.fit(4n, "лето!") == "лето" : String}

law combining_mark_stays_on_last_visible_base:
  {Frame.fit(1n, "éx") == "é" : String}

law empty_selection_cannot_point_to_track:
  for index: Nat
  {Selection.clamp(0n, index) == 0n : Nat}

law scrolling_keeps_selection_on_final_visible_row:
  {Selection.offset(3n, 7n, 3n) == 5n : Nat}

law wheel_scroll_clamps_at_bottom:
  {Selection.scroll(True{}, 5n, 9n, 3n) == 6n : Nat}

law playlist_reply_with_wrong_ticket_keeps_visible_rows:
  for items: List<&2, Catalog.Entry>
  for next: Catalog.Continuation
  for answer: Catalog.Search
  {History.receive_page(History.Page{History.BrowsePage{"Playlist"}, History.Found{items, 0n, 3n, "", History.Fetching{next, [], 1n}}}, 2n, answer) == History.Page{History.BrowsePage{"Playlist"}, History.Found{items, 0n, 3n, "", History.Fetching{next, [], 1n}}} : History.Page}

law stty_size_reads_height_before_width:
  {Layout.stty_viewport("35 106\n") == Some{Layout.Viewport{106n, 35n, 0n}} : Maybe<&2, Layout.Viewport>}

law invalid_tty_size_cannot_invent_a_viewport:
  {Layout.stty_viewport("35 -1\n") == None{} : Maybe<&2, Layout.Viewport>}

law ctrl_c_is_interrupt_in_any_input_state:
  for state: Keys.State
  {Keys.feed(state, 3) == Keys.Step{Keys.Ground{}, Some{Keys.Interrupt{}}} : Keys.Step}

law standalone_escape_uses_idle_read:
  {Keys.idle(Keys.Escaped{}) == Keys.Step{Keys.Ground{}, Some{Keys.Escape{}}} : Keys.Step}

law idle_ground_has_no_key:
  {Keys.idle(Keys.Ground{}) == Keys.Step{Keys.Ground{}, None{}} : Keys.Step}

law arrow_sequence_does_not_emit_search_text:
  {Keys.feed(Keys.Csi{[], 16n}, 65) == Keys.Step{Keys.Ground{}, Some{Keys.Up{}}} : Keys.Step}

law incomplete_utf8_is_not_a_character:
  {Keys.feed(Keys.Ground{}, 195) == Keys.Step{Keys.Utf8{1n, 3, 128}, None{}} : Keys.Step}

law utf8_surrogate_is_not_an_input_key:
  {Keys.feed(Keys.Utf8{1n, 864, 2048}, 128) == Keys.Step{Keys.Ground{}, None{}} : Keys.Step}

law compact_has_no_side_panes:
  for cols: Nat
  {Layout.panes(Layout.Compact{}, cols) == Layout.Columns{0n, cols, 0n} : Layout.Columns}

law medium_has_no_details_pane:
  for cols: Nat
  {Layout.panes(Layout.Medium{}, cols) == Layout.Columns{16n, Nat.sub(cols, 16n), 0n} : Layout.Columns}

law wide_keeps_reference_panes:
  {Layout.panes(Layout.Wide{}, 106n) == Layout.Columns{19n, 59n, 28n} : Layout.Columns}

law width_mode_has_stable_breakpoints:
  {(Layout.width_mode(55n), (Layout.width_mode(56n), (Layout.width_mode(87n), Layout.width_mode(88n)))) == (Layout.Compact{}, (Layout.Medium{}, (Layout.Medium{}, Layout.Wide{}))) : Layout.WidthMode & (Layout.WidthMode & (Layout.WidthMode & Layout.WidthMode))}

law zero_height_has_no_rows:
  {Layout.rows(0n) == Layout.Rows{0n, 0n, 0n} : Layout.Rows}

law player_never_uses_top_bar:
  {Layout.rows(1n) == Layout.Rows{1n, 0n, 0n} : Layout.Rows}

law player_keeps_five_rows_when_space_allows:
  for extra: Nat
  {Layout.rows(1n+1n+1n+1n+1n+1n+extra) == Layout.Rows{1n, extra, 5n} : Layout.Rows}

law working_viewport_is_capped:
  {Layout.viewport(1024n, 512n) == Layout.Viewport{512n, 256n, 0n} : Layout.Viewport}

law clear_preserves_lower:
  for palette: Color.Palette
  for lower: Color.Color
  for upper: Color.Color
  {Color.blend(Color.Clear{}, palette, lower, upper) == Some{lower} : Maybe<&2, Color.Color>}

law opaque_preserves_upper:
  for palette: Color.Palette
  for lower: Color.Color
  for upper: Color.Color
  {Color.blend(Color.Opaque{}, palette, lower, upper) == Some{upper} : Maybe<&2, Color.Color>}

law missing_palette_cannot_invent_indexed_color:
  for percent: U32
  for slot: U32
  for lower: Color.Color
  {Color.blend(Color.Partial{percent}, [], lower, Color.Indexed{slot}) == None{} : Maybe<&2, Color.Color>}

law load_advances_generation:
  for generation: Nat
  for phase: Playback.Phase
  {Playback.step(Playback.State{generation, phase}, Playback.Load{}) == Playback.State{1n+generation, Playback.Loading{}} : Playback.State}

law stop_invalidates_generation:
  for generation: Nat
  for phase: Playback.Phase
  {Playback.step(Playback.State{generation, phase}, Playback.Stop{}) == Playback.State{1n+generation, Playback.Idle{}} : Playback.State}

law matching_load_starts_playback:
  for current: Nat
  for received: Nat
  for matches: {Nat.is_eq(current, received) == True{} : Bool}
  {Playback.step(Playback.State{current, Playback.Loading{}}, Playback.Reported{received, Playback.Loaded{}}) == Playback.State{current, Playback.Playing{}} : Playback.State}

law refill_does_not_write_above_low_water:
  for remaining: U32
  for queued: U32
  for above: {U32.is_le(queued, Sink.low_water()) == False{} : Bool}
  {Sink.refill_frames(remaining, queued) == 0 : U32}

law refill_is_bounded_by_room_and_remaining:
  for remaining: U32
  for queued: U32
  for due: {U32.is_le(queued, Sink.low_water()) == True{} : Bool}
  {Sink.refill_frames(remaining, queued) == U32.min(remaining, (Sink.high_water() - queued : U32)) : U32}

law invalid_track_id_is_not_constructed:
  for value: String
  for rejected: {(Nat.is_eq(String.length(value), 11n) && Music.valid_chars(value)) == False{} : Bool}
  {Music.track_id(value) == None{} : Maybe<&2, Music.TrackId>}

law valid_track_id_is_preserved:
  for value: String
  for accepted: {(Nat.is_eq(String.length(value), 11n) && Music.valid_chars(value)) == True{} : Bool}
  {Music.track_id(value) == Some{Music.TrackId{value}} : Maybe<&2, Music.TrackId>}

law watch_url_selects_exact_id:
  for value: String
  {Music.watch_url(Music.TrackId{value}) == ("https://music.youtube.com/watch?v=" ++ value) : String}

law bad_source_never_produces_a_stream:
  for url: String
  for agent: String
  for time: Maybe<&2, U32>
  {Music.check_source(False{}, url, agent, time) == Fail{"yt-dlp returned invalid audio stream metadata."} : Result<&2, &2, String, Music.Source>}

law no_timestamp_never_produces_a_stream:
  for url: String
  for agent: String
  {Music.check_source(True{}, url, agent, None{}) == Fail{"yt-dlp returned invalid audio stream metadata."} : Result<&2, &2, String, Music.Source>}

law fresh_source_preserves_stream_metadata:
  for url: String
  for agent: String
  for time: U32
  {Music.check_source(True{}, url, agent, Some{time}) == Done{Music.Source{url, agent, time}} : Result<&2, &2, String, Music.Source>}

law exactly_ten_seconds_is_not_played:
  {Listened.qualifies(480000) == False{} : Bool}

law seek_segments_qualify_on_the_first_sample_past_ten_seconds:
  {Listened.qualifies(Listened.total(360000, 120001)) == True{} : Bool}

law paused_segment_without_new_frames_keeps_count:
  {Listened.total(480000, 0) == 480000 : U32}

law successful_decode_without_pcm_is_not_playback:
  {Playback.end_report(False{}) == Playback.Fault{"Decoder produced no audio."} : Playback.Report}

law successful_decode_with_pcm_ends_playback:
  {Playback.end_report(True{}) == Playback.Ended{} : Playback.Report}

law json_empty_path_is_identity:
  for item: Json.Value
  {Json.path([], item) == item : Json.Value}

law json_empty_object_cannot_invent_metadata:
  for key: String
  {Json.field(Json.Object{[]}, key) == Json.Scalar{} : Json.Value}

law json_rejects_trailing_input:
  {Json.parse("{} x") == None{} : Maybe<&2, Json.Value>}

law json_accepts_signed_numbers_and_keeps_delimiter:
  {Json.parse("[-12.5e-2, true]") == Some{Json.Array{[Json.Number{None{}}, Json.Boolean{}]}} : Maybe<&2, Json.Value>}

law json_exposes_only_whole_unsigned_numbers:
  {Json.parse("[162, 0.2, 4294967296, 1e2]") == Some{Json.Array{[Json.Number{Some{162}}, Json.Number{None{}}, Json.Number{None{}}, Json.Number{None{}}]}} : Maybe<&2, Json.Value>}

law search_error_keeps_invalid_json_explicit:
  for request: Catalog.Request
  {Catalog.parse_search(None{}, request) == Catalog.SearchFailed{"YouTube Music returned invalid JSON."} : Catalog.Search}

law no_search_results_is_distinct_from_provider_failure:
  {Catalog.catalog(Json.Array{[]}, Catalog.SearchSongs{"test"}) == Catalog.Rows{[]} : Catalog.Search}

law successful_startup_probe_prefers_ipv6:
  for out: String
  for err: String
  {Catalog.probe_family(Done{(0, (out, err))}) == Catalog.Ipv6{} : Catalog.AddressFamily}

law unavailable_ipv6_uses_ipv4:
  for code: U32
  for cause: String
  {Catalog.probe_family(Fail{(code, cause)}) == Catalog.Ipv4{} : Catalog.AddressFamily}

law unsuccessful_ipv6_connection_uses_ipv4:
  {Catalog.probe_family(Done{(7, ("", "Could not connect"))}) == Catalog.Ipv4{} : Catalog.AddressFamily}

law ipv6_tls_eof_allows_ipv4_retry:
  {Catalog.retry_ipv4(Catalog.Ipv6{}, 35, "curl: (35) TLS connect error: unexpected eof while reading") == True{} : Bool}

law ipv6_route_failure_allows_ipv4_retry:
  for details: String
  {Catalog.retry_ipv4(Catalog.Ipv6{}, 7, details) == True{} : Bool}

law ipv4_failure_does_not_retry:
  for code: U32
  for details: String
  {Catalog.retry_ipv4(Catalog.Ipv4{}, code, details) == False{} : Bool}

law certificate_failure_does_not_retry:
  for details: String
  {Catalog.retry_ipv4(Catalog.Ipv6{}, 60, details) == False{} : Bool}

law http_failure_does_not_retry:
  for details: String
  {Catalog.retry_ipv4(Catalog.Ipv6{}, 22, details) == False{} : Bool}

law tls_failure_without_eof_does_not_retry:
  {Catalog.retry_ipv4(Catalog.Ipv6{}, 35, "curl: (35) TLS connect error: handshake failure") == False{} : Bool}

law ipv6_preference_only_changes_address_family:
  for request: Catalog.Request
  {Catalog.search_args(Catalog.Ipv6{}, request) == "--disable" <> "--ipv6" <> Catalog.request_args(request) : List<String>}

law ipv4_retry_keeps_original_search_arguments:
  for request: Catalog.Request
  {Catalog.search_args(Catalog.Ipv4{}, request) == "--disable" <> "--ipv4" <> Catalog.request_args(request) : List<String>}

law successful_retry_preserves_entries:
  for entries: List<&2, Catalog.Entry>
  for primary: String
  {Catalog.retried(Catalog.Rows{entries}, primary) == Catalog.RowsOverIpv4{entries} : Catalog.Search}

law failed_retry_preserves_both_causes:
  for primary: String
  for secondary: String
  {Catalog.retried(Catalog.SearchFailed{secondary}, primary) == Catalog.SearchFailed{primary ++ "; IPv4 retry failed: " ++ secondary} : Catalog.Search}

law missing_track_id_cannot_create_search_result:
  for empty: Bool
  for title: String
  for artist: String
  for cover: Maybe<&2, String>
  for album: Maybe<&2, String>
  for duration: Maybe<&2, U32>
  {Catalog.identified(None{}, empty, title, artist, cover, album, duration) == None{} : Maybe<&2, Catalog.Entry>}

law artwork_from_unapproved_host_is_never_selected:
  for url: String
  for previous: Maybe<&2, String>
  {Catalog.approved_artwork(False{}, url, previous) == previous : Maybe<&2, String>}

law stale_search_results_do_not_reach_view:
  for generation: Nat
  for received: Nat
  for results: Catalog.Search
  for mismatch: {Nat.is_eq(generation, received) == False{} : Bool}
  {Catalog.accept_search(generation, received, results) == None{} : Maybe<&2, Catalog.Search>}

law idle_search_allocates_new_generation:
  for generation: Nat
  {Catalog.claim(Catalog.IdleSearch{generation}) == Some{1n+generation} : Maybe<&2, Nat>}

law pending_search_cannot_spawn_another_lookup:
  for generation: Nat
  {Catalog.claim(Catalog.PendingSearch{generation}) == None{} : Maybe<&2, Nat>}

law idle_search_cannot_adopt_unsolicited_reply:
  for generation: Nat
  for received: Nat
  for results: Catalog.Search
  {Catalog.receive(Catalog.IdleSearch{generation}, received, results) == None{} : Maybe<&2, Catalog.Search>}

law pending_search_adopts_only_its_reply:
  for generation: Nat
  for received: Nat
  for results: Catalog.Search
  for same: {Nat.is_eq(generation, received) == True{} : Bool}
  {Catalog.receive(Catalog.PendingSearch{generation}, received, results) == Some{results} : Maybe<&2, Catalog.Search>}

law pause_preserves_generation:
  for generation: Nat
  {Playback.step(Playback.State{generation, Playback.Playing{}}, Playback.Pause{}) == Playback.State{generation, Playback.Paused{}} : Playback.State}

law resume_preserves_generation:
  for generation: Nat
  {Playback.step(Playback.State{generation, Playback.Paused{}}, Playback.Resume{}) == Playback.State{generation, Playback.Playing{}} : Playback.State}

law playback_failure_in_loading_keeps_cause:
  for cause: String
  {Playback.apply_report(Playback.Loading{}, Playback.Fault{cause}) == Playback.Failed{cause} : Playback.Phase}

law opening_decoder_and_sink_is_not_playing:
  {Playback.apply_report(Playback.Loading{}, Playback.Opened{}) == Playback.Prepared{} : Playback.Phase}

law prepared_decoder_starts_on_first_submitted_audio:
  {Playback.apply_report(Playback.Prepared{}, Playback.Loaded{}) == Playback.Playing{} : Playback.Phase}

law stopped_worker_cannot_prepare_playback:
  {Playback.target(False{}, True{}, Playback.Idle{}, Playback.terminal_report(Playback.Opened{})) == Playback.Stale{} : Playback.ReportTarget}

law playback_failure_during_play_keeps_cause:
  for cause: String
  {Playback.apply_report(Playback.Playing{}, Playback.Fault{cause}) == Playback.Failed{cause} : Playback.Phase}

law playback_failure_during_pause_keeps_cause:
  for cause: String
  {Playback.apply_report(Playback.Paused{}, Playback.Fault{cause}) == Playback.Failed{cause} : Playback.Phase}

law ended_playback_returns_to_idle:
  {Playback.apply_report(Playback.Playing{}, Playback.Ended{}) == Playback.Idle{} : Playback.Phase}

law stopped_worker_cannot_start_playback:
  {Playback.target(False{}, True{}, Playback.Idle{}, Playback.terminal_report(Playback.Loaded{})) == Playback.Stale{} : Playback.ReportTarget}

law stopped_worker_can_release_its_slot:
  {Playback.target(False{}, True{}, Playback.Idle{}, Playback.terminal_report(Playback.Cancelled{})) == Playback.StoppedWorker{} : Playback.ReportTarget}

law cancelled_playback_returns_to_idle:
  for phase: Playback.Phase
  {Playback.apply_report(phase, Playback.Cancelled{}) == Playback.Idle{} : Playback.Phase}

law unrelated_worker_cannot_release_active_slot:
  for phase: Playback.Phase
  for terminal: Bool
  {Playback.target(False{}, False{}, phase, terminal) == Playback.Stale{} : Playback.ReportTarget}

law provider_escape_cannot_be_rendered_as_terminal_control:
  for suffix: String
  {Text.sanitize(SCon{Char.from_u32(27), suffix}) == SCon{' ', Text.sanitize(suffix)} : String}

law provider_newline_cannot_start_another_terminal_row:
  for suffix: String
  {Text.sanitize(SCon{'\n', suffix}) == SCon{' ', Text.sanitize(suffix)} : String}

law stale_report_cannot_change_state:
  for current: Nat
  for received: Nat
  for phase: Playback.Phase
  for report: Playback.Report
  for mismatch: {Nat.is_eq(current, received) == False{} : Bool}
  {Playback.step(Playback.State{current, phase}, Playback.Reported{received, report}) == Playback.State{current, phase} : Playback.State}

law maximum_volume_does_not_wrap:
  {Controls.louder(100) == 100 : U32}

law quieter_never_goes_below_zero:
  {Controls.quieter(0) == 0 : U32}

law silent_volume_produces_silence:
  for sample: F32
  {Controls.apply_volume(0, [sample]) == [(0.0 : F32)] : List<&2, F32>}

law full_volume_preserves_samples:
  for sample: F32
  {Controls.apply_volume(100, [sample]) == [sample] : List<&2, F32>}

law zero_duration_has_no_progress_cells:
  for width: U32
  for position: U32
  {Controls.filled(width, position, Some{0}) == 0 : U32}

law unknown_duration_has_no_progress_cells:
  for width: U32
  for position: U32
  {Controls.filled(width, position, None{}) == 0 : U32}

law first_track_has_no_previous:
  for rewind: Bool
  {Controls.derive(rewind, False{}, 0n, 3n) == 0n : Nat}

law previous_replays_current_track_after_three_seconds:
  {Controls.step_target(1n, 3n, False{}, 3000) == 1n : Nat}

law next_at_last_track_stays:
  for rewind: Bool
  {Controls.derive(rewind, True{}, 2n, 3n) == 2n : Nat}

law progress_is_not_a_worker_release:
  for frames: U32
  {Playback.terminal_report(Playback.Progress{frames}) == False{} : Bool}

law cancelled_worker_cannot_advance_playhead:
  for frames: U32
  {Playback.report_target(Playback.State{2n, Playback.Idle{}}, 1n, Playback.Progress{frames}) == Playback.Stale{} : Playback.ReportTarget}

law non_song_rows_do_not_advance_queue_index:
  for id: Catalog.ArtistId
  for title: String
  for track: Music.Track
  {Controls.capture([Catalog.Artist{id, title, ""}, Catalog.Song{track}], 1n) == Controls.Queue{[track], 0n} : Controls.Queue}
