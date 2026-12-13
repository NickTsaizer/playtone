import Base
import ./src/app_menu.bend as AppMenu
import ./src/list_pointer.bend as ListPointer
import ./src/presentation/tui/view_model.bend as ViewModel
import ./src/palette.bend as Palette
import ./src/unicode_width.bend as UnicodeWidth
import ./src/drift_import.bend as Drift
import ./src/cover_state.bend as CoverState
import ./src/mouse.bend as Mouse
import ./src/library.bend as Library
import ./src/ytmusic.bend as Music
import ./src/graphics.bend as Graphics
import ./src/network_retry.bend as Retry
import ./src/result_rows.bend as Rows
import ./src/library_menu.bend as LibraryMenu
import ./src/artwork.bend as Artwork
import ./src/color.bend as Color
import ./src/playback.bend as Playback
import ./src/audio.bend as Sink
import ./src/listened.bend as Listened
import ./src/json.bend as Json
import ./src/catalog.bend as Catalog
import ./src/safe_text.bend as Text
import ./src/layout.bend as Layout
import ./src/keys.bend as Keys
import ./src/frame.bend as Frame
import ./src/selection.bend as Selection
import ./src/history.bend as History
import ./src/duration.bend as Duration
import ./src/controls.bend as Controls
import ./src/queue.bend as Queue
import ./src/player_panel.bend as Panel
import ./src/tui_view.bend as View
import ./src/terminal.bend as Terminal
import ./src/recommendations.bend as Recs
import ./src/application/recommendation_sampler.bend as Sampler
import ./src/presentation/tui/dashboard.bend as Dash

law wide_cover_uses_entire_details_column:
  {Artwork.slot(Layout.Frame{106n, 35n, Layout.Columns{19n, 59n, 28n}, Layout.Rows{1n, 29n, 5n}}) == Artwork.Slot{2n, 79n, 28n, 14n, False{}} : Artwork.Slot}

law narrow_window_has_no_cover:
  {Artwork.slot(Layout.Frame{87n, 35n, Layout.Columns{16n, 71n, 0n}, Layout.Rows{1n, 29n, 5n}}) == Artwork.Slot{2n, 88n, 0n, 0n, False{}} : Artwork.Slot}

law cover_and_placeholder_keep_metadata_on_same_row:
  for item: Maybe<&2, Catalog.Entry>
  for background: String
  {View.detail_row(28n, 14n, View.Details{item, 14n, True{}, background, False{}, ViewModel.LyricsOff{}}) == View.detail_row(28n, 14n, View.Details{item, 14n, False{}, background, False{}, ViewModel.LyricsOff{}}) : String}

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
  {Catalog.activate(Some{Catalog.Artist{id, title, "", None{}}}) == Catalog.OpenPage{"", Catalog.BrowseArtist{id}} : Catalog.Action}

law playlist_activation_routes_to_playlist_page:
  {Catalog.activate(Some{Catalog.Playlist{Catalog.PlaylistId{"VLPLexample"}, "Title", "", None{}}}) == Catalog.OpenPage{"Title", Catalog.BrowsePlaylist{Catalog.PlaylistId{"VLPLexample"}, ""}} : Catalog.Action}

law empty_selection_emits_no_action:
  {Catalog.activate(None{}) == Catalog.NoAction{} : Catalog.Action}

law playlist_id_cannot_be_used_as_artist_id:
  {Catalog.artist_id("VLPLabcdefghijklmnopqrst") == None{} : Maybe<&2, Catalog.ArtistId>}

law duration_rejects_seconds_outside_minute:
  {Duration.parse("1:60") == None{} : Maybe<&2, U32>}

law duration_keeps_hour_fields:
  {Duration.parse("1:02:03") == Some{3723} : Maybe<&2, U32>}

law search_reply_cannot_change_page_with_wrong_ticket:
  for query: String
  for answer: Catalog.Search
  {History.receive_page(History.Page{History.SearchPage{query}, History.Awaiting{1n}}, 2n, answer) == History.Page{History.SearchPage{query}, History.Awaiting{1n}} : History.Page}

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
  {History.receive_page(History.Page{History.BrowsePage{"Playlist"}, History.Found{items, 0n, 3n, "", History.Fetching{next, [], 1n, [], [], []}}}, 2n, answer) == History.Page{History.BrowsePage{"Playlist"}, History.Found{items, 0n, 3n, "", History.Fetching{next, [], 1n, [], [], []}}} : History.Page}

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

law repeat_off_cycles_to_all:
  {Playback.cycle_repeat(Playback.Off{}) == Playback.All{} : Playback.Repeat}

law repeat_all_cycles_to_one:
  {Playback.cycle_repeat(Playback.All{}) == Playback.One{} : Playback.Repeat}

law repeat_one_cycles_to_off:
  {Playback.cycle_repeat(Playback.One{}) == Playback.Off{} : Playback.Repeat}

law repeat_off_is_not_active:
  {Playback.repeat_active(Playback.Off{}) == False{} : Bool}

law repeat_all_is_active:
  {Playback.repeat_active(Playback.All{}) == True{} : Bool}

law repeat_one_is_active:
  {Playback.repeat_active(Playback.One{}) == True{} : Bool}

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
  {Catalog.probe_family(Done{(0, ("musicResponsiveListItemRenderer", ""))}) == Catalog.Ipv6{} : Catalog.AddressFamily}

law empty_startup_probe_uses_ipv4:
  {Catalog.probe_family(Done{(0, ("{\"contents\":{}}", ""))}) == Catalog.Ipv4{} : Catalog.AddressFamily}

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
  {Queue.derive(rewind, False{}, 0n, 3n) == 0n : Nat}

law previous_replays_current_track_after_three_seconds:
  {Queue.step_target(1n, 3n, False{}, 3000) == 1n : Nat}

law next_at_last_track_stays:
  for rewind: Bool
  {Queue.derive(rewind, True{}, 2n, 3n) == 2n : Nat}

law progress_is_not_a_worker_release:
  for frames: U32
  {Playback.terminal_report(Playback.Progress{frames, frames}) == False{} : Bool}

law cancelled_worker_cannot_advance_playhead:
  for frames: U32
  {Playback.report_target(Playback.State{2n, Playback.Idle{}}, 1n, Playback.Progress{frames, frames}) == Playback.Stale{} : Playback.ReportTarget}

law non_song_rows_do_not_advance_queue_index:
  for id: Catalog.ArtistId
  for title: String
  for track: Music.Track
  {Catalog.songs_and_index(1n, [Catalog.Artist{id, title, "", None{}}, Catalog.Song{track}]) == ([track], 0n) : List<&2, Music.Track> & Nat}


law audio_refill_never_runs_above_high_water:
  for remaining: U32
  for queued: U32
  {Sink.refill_if(True{}, remaining, queued) == U32.min(remaining, U32.sub(Sink.high_water(), queued)) : U32}

law audio_refill_is_disabled_above_low_water:
  {Sink.refill_frames(1000, 2881) == 0 : U32}

law audio_refill_fills_to_high_water:
  {Sink.refill_frames(2000, 2880) == 960 : U32}

law audio_rate_is_48khz:
  {Sink.rate() == 48000 : U32}

law listened_threshold_is_strictly_more_than_ten_seconds:
  {(Bool.not(Listened.qualifies(480000)) && Listened.qualifies(480001)) == True{} : Bool}

law listened_accumulator_saturates_at_qualification_limit:
  {Listened.total(480000, 10000) == 480001 : U32}


law listened_retention_is_seven_days:
  {Listened.retention() == 604800 : U32}

law retry_budget_is_bounded:
  {Retry.count() == 5n : Nat}

law retry_policy_accepts_timeout_and_rate_limit:
  {(Retry.http_retry(408) && Retry.http_retry(429)) == True{} : Bool}

law retry_policy_accepts_transient_server_errors:
  {(Retry.http_retry(500) && Retry.http_retry(502) && Retry.http_retry(503) && Retry.http_retry(504)) == True{} : Bool}

law retry_policy_rejects_client_and_unknown_errors:
  {(Bool.not(Retry.http_retry(400)) && Bool.not(Retry.http_retry(403)) && Bool.not(Retry.http_retry(404)) && Bool.not(Retry.http_retry(501))) == True{} : Bool}

law duration_format_parse_round_trip_with_hours:
  {Duration.parse(Duration.format(3723)) == Some{3723} : Maybe<&2, U32>}

law duration_format_parse_round_trip_without_hours:
  {Duration.parse(Duration.format(125)) == Some{125} : Maybe<&2, U32>}

law duration_rejects_wrong_clock_field_width:
  {Duration.parse("1:2") == None{} : Maybe<&2, U32>}

law duration_rejects_too_many_segments:
  {Duration.parse("1:02:03:04") == None{} : Maybe<&2, U32>}

law duration_formats_hours_only_when_nonzero:
  {(Duration.format(59), Duration.format(3600)) == ("0:59", "1:00:00") : String & String}

law viewport_caps_dimensions:
  {Layout.viewport(900n, 300n) == Layout.Viewport{512n, 256n, 0n} : Layout.Viewport}


law graphics_cell_dimensions_are_bounded:
  {Graphics.cell_reply(["6", "23", "11"]) == Some{Graphics.CellPixels{11n, 23n}} : Maybe<&2, Graphics.Reply>}

law graphics_reject_zero_cell_dimension:
  {Graphics.cell_reply(["6", "23", "0"]) == None{} : Maybe<&2, Graphics.Reply>}


law graphics_sixel_palette_is_capped:
  {Graphics.sixel_palette(["?1", "0", "256"]) == Some{Graphics.SixelPalette{128}} : Maybe<&2, Graphics.Reply>}

law graphics_rejects_palette_with_fewer_than_two_colors:
  {Graphics.sixel_palette(["?1", "0", "1"]) == None{} : Maybe<&2, Graphics.Reply>}

law graphics_kitty_reply_requires_exact_success:
  {(Graphics.kitty_reply("Gi=31;OK"), Graphics.kitty_reply("Gi=32;OK"), Graphics.kitty_reply("Gi=31;FAIL")) == (Some{Graphics.KittySupported{}}, None{}, None{}) : Maybe<&2, Graphics.Reply> & Maybe<&2, Graphics.Reply> & Maybe<&2, Graphics.Reply>}

law result_heading_is_not_selectable:
  {Rows.selectable(Catalog.Playlist{Catalog.PlaylistId{"H:top"}, "Top songs", "", None{}}) == False{} : Bool}

law result_song_is_selectable:
  for track: Music.Track
  {Rows.selectable(Catalog.Song{track}) == True{} : Bool}

law result_heading_occupies_two_rows:
  {Rows.height(Catalog.Playlist{Catalog.PlaylistId{"H:top"}, "Top songs", "", None{}}) == 2n : Nat}

law result_song_occupies_one_row:
  for track: Music.Track
  {Rows.height(Catalog.Song{track}) == 1n : Nat}

law result_artist_occupies_three_rows:
  for id: Catalog.ArtistId
  for title: String
  {Rows.height(Catalog.Artist{id, title, "", None{}}) == 3n : Nat}

law safe_text_sanitization_is_idempotent:
  {Text.sanitize(Text.sanitize("a\n\u{1B}[31m界")) == Text.sanitize("a\n\u{1B}[31m界") : String}

law safe_text_preserves_printable_unicode:
  {Text.sanitize("лето 界") == "лето 界" : String}

law safe_text_replaces_terminal_controls:
  {Text.sanitize("a\nb") == "a b" : String}

law app_menu_toggle_opens_import:
  {AppMenu.toggle(AppMenu.Closed{}) == AppMenu.OnImport{} : AppMenu.Menu}

law app_menu_toggle_closes_open_menu:
  {AppMenu.toggle(AppMenu.OnQuit{}) == AppMenu.Closed{} : AppMenu.Menu}

law app_menu_context_selection_maps_to_mouse_target:
  {AppMenu.selection(AppMenu.Context{[], 3n, 2n, 4n, 10n, 80n}) == Mouse.ContextItem{3n} : Mouse.Target}

law app_menu_move_does_not_exceed_last_item:
  {AppMenu.move(AppMenu.Context{[AppMenu.ContextItem{"Only", AppMenu.RenamePlaylist{}}], 0n, 2n, 2n, 10n, 80n}, True{}) == AppMenu.Context{[AppMenu.ContextItem{"Only", AppMenu.RenamePlaylist{}}], 0n, 2n, 2n, 10n, 80n} : AppMenu.Menu}

law app_menu_confirmation_transition_closes_old_context:
  {AppMenu.context_closes(AppMenu.Context{[AppMenu.ContextItem{"Delete", AppMenu.DeletePlaylist{}}], 0n, 2n, 2n, 10n, 80n}, AppMenu.Context{[AppMenu.ContextItem{"Confirm", AppMenu.ConfirmDeletePlaylist{1}}], 0n, 2n, 2n, 10n, 80n}) == True{} : Bool}

law library_menu_orders_artists_before_custom_playlists:
  {LibraryMenu.count(Library.Library{2, [], [Library.FavoriteArtist{"UCabcdefghijklmnopqrstuv", "Saved Artist"}], [Library.Playlist{1, "Mix", []}]}) == 4n : Nat}

law library_menu_maps_favorite_artist_row_to_artist_target:
  {LibraryMenu.target(LibraryMenu.choose(LibraryMenu.init("", Library.Library{2, [], [Library.FavoriteArtist{"UCabcdefghijklmnopqrstuv", "Saved Artist"}], [Library.Playlist{1, "Mix", []}]}), 1n)) == Library.Artist{Library.FavoriteArtist{"UCabcdefghijklmnopqrstuv", "Saved Artist"}} : Library.Target}

law library_menu_maps_custom_playlist_after_artists:
  {LibraryMenu.target(LibraryMenu.choose(LibraryMenu.init("", Library.Library{2, [], [Library.FavoriteArtist{"UCabcdefghijklmnopqrstuv", "Saved Artist"}], [Library.Playlist{1, "Mix", []}]}), 2n)) == Library.Custom{1} : Library.Target}

law library_menu_keeps_history_after_artists_and_playlists:
  {LibraryMenu.target(LibraryMenu.choose(LibraryMenu.init("", Library.Library{2, [], [Library.FavoriteArtist{"UCabcdefghijklmnopqrstuv", "Saved Artist"}], [Library.Playlist{1, "Mix", []}]}), 3n)) == Library.RecentlyPlayed{} : Library.Target}


law compact_panes_tile_at_breakpoint:
  {Layout.panes(Layout.width_mode(55n), 55n) == Layout.Columns{0n, 55n, 0n} : Layout.Columns}

law medium_panes_tile_at_breakpoint:
  {Layout.panes(Layout.width_mode(56n), 56n) == Layout.Columns{16n, 40n, 0n} : Layout.Columns}

law wide_panes_tile_at_breakpoint:
  {Layout.panes(Layout.width_mode(88n), 88n) == Layout.Columns{15n, 50n, 23n} : Layout.Columns}

law zero_height_has_no_player_or_content_rows:
  {Layout.rows(0n) == Layout.Rows{0n, 0n, 0n} : Layout.Rows}

law one_row_viewport_reserves_only_header:
  {Layout.rows(1n) == Layout.Rows{1n, 0n, 0n} : Layout.Rows}

law six_row_viewport_reserves_full_player:
  {Layout.rows(6n) == Layout.Rows{1n, 0n, 5n} : Layout.Rows}

law seven_row_viewport_adds_one_content_row:
  {Layout.rows(7n) == Layout.Rows{1n, 1n, 5n} : Layout.Rows}

law combining_acute_has_zero_terminal_width:
  {UnicodeWidth.zero(769) == True{} : Bool}

law ascii_letter_has_nonzero_terminal_width:
  {UnicodeWidth.zero(65) == False{} : Bool}

law cjk_ideograph_is_double_width:
  {UnicodeWidth.wide(30028) == True{} : Bool}

law ascii_letter_is_not_double_width:
  {UnicodeWidth.wide(65) == False{} : Bool}

law emoji_presentation_is_recognized:
  {UnicodeWidth.emoji_presentation(35) == True{} : Bool}

law palette_parses_rgb_channels:
  {Palette.parse_rgb("rgb:00/04/08") == Some{Color.RGB{0, 4, 8}} : Maybe<&2, Color.Rgb>}

law palette_parses_full_hex_channels:
  {Palette.parse_rgb("rgb:ff/00/80") == Some{Color.RGB{255, 0, 128}} : Maybe<&2, Color.Rgb>}

law palette_rejects_malformed_rgb:
  {Palette.parse_rgb("rgb:ff/0g/80") == None{} : Maybe<&2, Color.Rgb>}

law palette_rejects_out_of_range_index:
  {Palette.parse_slot(16, "rgb:00/00/00") == None{} : Maybe<&2, Palette.Reply>}

law palette_accepts_last_ansi_index:
  {Palette.parse_slot(15, "rgb:00/00/00") == Some{Palette.Report{15, Color.RGB{0, 0, 0}}} : Maybe<&2, Palette.Reply>}

law palette_pointer_flag_accepts_one:
  {Palette.parse("22;1") == Some{Palette.PointerReport{True{}}} : Maybe<&2, Palette.Reply>}

law palette_pointer_flag_accepts_zero:
  {Palette.parse("22;0") == Some{Palette.PointerReport{False{}}} : Maybe<&2, Palette.Reply>}

law palette_pointer_flag_rejects_other_values:
  {Palette.parse("22;2") == None{} : Maybe<&2, Palette.Reply>}

law drift_optional_missing_text_is_none:
  {Drift.optional_text(Json.Scalar{}) == Some{None{}} : Maybe<&2, Maybe<&2, String>>}

law drift_optional_text_preserves_string:
  {Drift.optional_text(Json.JsonText{"Album"}) == Some{Some{"Album"}} : Maybe<&2, Maybe<&2, String>>}

law drift_zero_duration_is_unknown:
  {Drift.duration(Json.Number{Some{0}}) == Some{None{}} : Maybe<&2, Maybe<&2, U32>>}

law drift_positive_duration_is_preserved:
  {Drift.duration(Json.Number{Some{271}}) == Some{Some{271}} : Maybe<&2, Maybe<&2, U32>>}

law drift_liked_songs_imports_as_favorites:
  {Drift.named("Liked Songs", []) == Library.ImportedFavorites{[]} : Library.Imported}

law drift_custom_playlist_keeps_its_name:
  {Drift.named("Old Times", []) == Library.ImportedPlaylist{"Old Times", []} : Library.Imported}

law drift_empty_object_is_an_empty_import:
  {Drift.list_object(Json.Object{[]}) == Some{[]} : Maybe<&2, List<&2, Library.Imported>>}

law drift_non_object_cannot_be_imported:
  {Drift.list_object(Json.Scalar{}) == None{} : Maybe<&2, List<&2, Library.Imported>>}

law cover_stage_without_wanted_spec_is_idle:
  {CoverState.stage(CoverState.Idle{}, None{}, 100n, "") == CoverState.Idle{} : CoverState.Job}

law cover_stage_debounces_new_spec:
  {CoverState.stage(CoverState.Idle{}, Some{Artwork.Spec{Artwork.Source{"ABCDEFGHIJK", ""}, 1, 280, 280, 28n, 14n, 0, 0}}, 100n, "query") == CoverState.Waiting{Artwork.Spec{Artwork.Source{"ABCDEFGHIJK", ""}, 1, 280, 280, 28n, 14n, 0, 0}, 250n, "query"} : CoverState.Job}

law cover_loading_job_is_not_replaced_before_completion:
  {CoverState.stage(CoverState.Loading{Artwork.Spec{Artwork.Source{"ABCDEFGHIJK", ""}, 1, 280, 280, 28n, 14n, 0, 0}}, None{}, 100n, "") == CoverState.Loading{Artwork.Spec{Artwork.Source{"ABCDEFGHIJK", ""}, 1, 280, 280, 28n, 14n, 0, 0}} : CoverState.Job}

law pointer_lane_keeps_result_index:
  {ListPointer.result_index(Rows.Label{7n, Catalog.Song{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "Title", "Artist", None{}, None{}, None{}}}}) == 7n : Nat}

law pointer_padding_keeps_owning_result_index:
  {ListPointer.result_index(Rows.Padding{4n}) == 4n : Nat}

law pointer_menu_region_targets_library_row:
  {ListPointer.menu_region(Some{3n}, Mouse.Span{1n, 5n, 12n}, []) == [Mouse.Region{Mouse.LibraryRow{3n}, Mouse.Span{1n, 5n, 12n}, Mouse.Button{}}] : List<&2, Mouse.Region>}

law smart_epoch_prime_is_ascii_safe:
  {Queue.find_prime(6n) == 7n : Nat}

law smart_epoch_identity_value:
  {Queue.epoch_value(1, 0, 7n, 3n) == 3n : Nat}

law smart_remaining_positions_stay_ascending:
  {Queue.ascending_remaining(5n, [1n, 3n]) == [0n, 2n, 4n] : List<&2, Nat>}

law smart_next_unplayed_skips_played_head:
  {Queue.next_unplayed_after([0n, 1n], 0n, 5n) == Some{2n} : Maybe<&2, Nat>}

law sampler_fetch_waits_for_cooldown:
  {Sampler.fetch_due(2000n, 1000n) == False{} : Bool}

law sampler_fetch_due_after_cooldown:
  {Sampler.fetch_due(2500n, 1000n) == True{} : Bool}

law sampler_first_fetch_is_due_immediately:
  {Sampler.fetch_due(999n, 0n) == True{} : Bool}

law sampler_take_head_returns_buffer_head:
  {Sampler.take_head([Sampler.Buffer{Music.TrackId{"SEEDSEED001"}, [Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "One", "Alpha", None{}, None{}, None{}}, Music.Track{Music.TrackId{"LMNOPQRSTUVWXYZ"}, "Two", "Beta", None{}, None{}, None{}}], None{}, [], False{}, False{}}], 0n) == ([Sampler.Buffer{Music.TrackId{"SEEDSEED001"}, [Music.Track{Music.TrackId{"LMNOPQRSTUVWXYZ"}, "Two", "Beta", None{}, None{}, None{}}], None{}, [], False{}, False{}}], Some{Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "One", "Alpha", None{}, None{}, None{}}}) : +Sigma<List<&2, Sampler.Buffer>, _ => Maybe<&2, Music.Track>>}

law sampler_take_head_empty_buffer_yields_none:
  {Sampler.take_head([Sampler.Buffer{Music.TrackId{"SEEDSEED001"}, [], None{}, [], False{}, False{}}], 0n) == ([Sampler.Buffer{Music.TrackId{"SEEDSEED001"}, [], None{}, [], False{}, False{}}], None{}) : +Sigma<List<&2, Sampler.Buffer>, _ => Maybe<&2, Music.Track>>}

law dashboard_clamp_never_passes_right_edge:
  {Dash.clamp_start(True{}, 80n, 10n, 75n) == 70n : Nat}

law dashboard_clamp_keeps_inside_start:
  {Dash.clamp_start(True{}, 80n, 10n, 5n) == 5n : Nat}

law dashboard_centered_start_hugs_middle:
  {Dash.centered_start(80n, 10n) == 35n : Nat}

law dashboard_centered_start_clips_oversize_text:
  {Dash.centered_start(10n, 20n) == 0n : Nat}

law dashboard_depth_of_one_is_zero:
  {Dash.depth_of(1n) == 0n : Nat}

law dashboard_depth_grows_logarithmically:
  {Dash.depth_of(3n) == 2n : Nat}

law dashboard_cloud_weight_one_is_dim:
  {Dash.cloud_style(1n) == Terminal.csi("90m") : String}

law dashboard_cloud_weight_two_is_cyan:
  {Dash.cloud_style(2n) == Terminal.csi("36m") : String}

law dashboard_cloud_heavy_weight_is_bold_cyan:
  {Dash.cloud_style(9n) == Terminal.csi("1;36m") : String}

law cloud_counts_artists_in_first_seen_order:
  {Recs.artist_cloud([Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "One", "Alpha", None{}, None{}, None{}}, Music.Track{Music.TrackId{"LMNOPQRSTUVWXYZ"}, "Two", "Beta", None{}, None{}, None{}}, Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "Three", "Alpha", None{}, None{}, None{}}], 10n) == [Recs.CloudWord{"Alpha", 2n}, Recs.CloudWord{"Beta", 1n}] : List<&2, Recs.CloudWord>}

law cloud_respects_cap:
  {Recs.artist_cloud([Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "One", "Alpha", None{}, None{}, None{}}, Music.Track{Music.TrackId{"LMNOPQRSTUVWXYZ"}, "Two", "Beta", None{}, None{}, None{}}], 1n) == [Recs.CloudWord{"Alpha", 1n}] : List<&2, Recs.CloudWord>}

law cloud_skips_tracks_without_artist:
  {Recs.artist_cloud([Music.Track{Music.TrackId{"ABCDEFGHIJK"}, "One", "", None{}, None{}, None{}}], 10n) == [] : List<&2, Recs.CloudWord>}

law repeat_one_only_off_becomes_one:
  {Playback.cycle_repeat_one_only(Playback.Off{}) == Playback.One{} : Playback.Repeat}

law repeat_one_only_one_becomes_off:
  {Playback.cycle_repeat_one_only(Playback.One{}) == Playback.Off{} : Playback.Repeat}

law repeat_one_only_skips_all:
  {Playback.cycle_repeat_one_only(Playback.All{}) == Playback.One{} : Playback.Repeat}

law dashboard_orbit_outer_draws_low_roll:
  {Dash.ring_drawn(False{}, 0n) == True{} : Bool}

law dashboard_orbit_outer_skips_at_threshold:
  {Dash.ring_drawn(False{}, 320n) == False{} : Bool}

law dashboard_orbit_inner_draws_below_threshold:
  {Dash.ring_drawn(True{}, 429n) == True{} : Bool}

law dashboard_orbit_inner_skips_at_threshold:
  {Dash.ring_drawn(True{}, 430n) == False{} : Bool}
