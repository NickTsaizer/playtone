import Base
import ./src/app_menu.bend as AppMenu
import ./src/graphics.bend as Graphics
import ./src/network_retry.bend as Retry
import ./src/result_rows.bend as Rows
import ./src/library_menu.bend as LibraryMenu
import ./src/mouse.bend as Mouse
import ./src/library.bend as Library
import ./src/ytmusic.bend as Music
import ./LAWS.bend as Laws
import ./src/color.bend as Color
import ./src/playback.bend as Playback
import ./src/audio.bend as Sink
import ./src/catalog.bend as Catalog

def Laws.wide_cover_uses_entire_details_column():
  {==}

def Laws.narrow_window_has_no_cover():
  {==}

def Laws.cover_and_placeholder_keep_metadata_on_same_row(item, background):
  {==}

def Laws.kitty_takes_priority_over_sixel():
  {==}

def Laws.player_cover_reserves_the_border_pixels():
  {==}

def Laws.sixel_guard_does_not_shorten_the_footer():
  {==}

def Laws.stale_cover_cannot_draw_for_new_selection(place, pixels):
  {==}

def Laws.wide_top_bar_centers_search():
  {==}

def Laws.compact_top_bar_prioritizes_search_over_messages():
  {==}

def Laws.compact_header_sends_notices_below_search(notice):
  {==}

def Laws.dim_background_blends_reported_colors_halfway():
  {==}

def Laws.dim_background_uses_black_without_default_report(black):
  {==}

def Laws.dim_background_uses_black_without_slot_report(background):
  match background:
    case Some{_}:
      {==}
    case None{}:
      {==}

def Laws.full_slider_uses_heavy_line():
  {==}

def Laws.releasing_outside_button_does_not_click():
  {==}

def Laws.new_library_has_empty_liked_playlist():
  {==}

def Laws.new_library_has_no_custom_playlist(id):
  {==}

def Laws.removing_from_empty_membership_is_noop(id):
  {==}

def Laws.saving_same_track_id_does_not_duplicate_membership(title, artist):
  {==}

def Laws.track_activation_routes_to_audio(track):
  {==}

def Laws.artist_activation_routes_to_artist_page(id, title):
  {==}

def Laws.playlist_activation_routes_to_playlist_page():
  {==}

def Laws.empty_selection_emits_no_action():
  {==}

def Laws.playlist_id_cannot_be_used_as_artist_id():
  {==}

def Laws.duration_rejects_seconds_outside_minute():
  {==}

def Laws.duration_keeps_hour_fields():
  {==}

def Laws.search_reply_cannot_change_page_with_wrong_ticket(query, answer):
  {==}

def Laws.unchanged_row_emits_no_output():
  {==}

def Laws.changed_second_row_repaints_at_its_own_coordinates():
  {==}

def Laws.narrow_clip_does_not_split_wide_glyph():
  {==}

def Laws.enough_cells_keep_wide_glyph():
  {==}

def Laws.cyrillic_text_keeps_its_letters():
  {==}

def Laws.combining_mark_stays_on_last_visible_base():
  {==}

def Laws.empty_selection_cannot_point_to_track(index):
  {==}

def Laws.scrolling_keeps_selection_on_final_visible_row():
  {==}

def Laws.wheel_scroll_clamps_at_bottom():
  {==}

def Laws.playlist_reply_with_wrong_ticket_keeps_visible_rows(items, next, answer):
  {==}

def Laws.stty_size_reads_height_before_width():
  {==}

def Laws.invalid_tty_size_cannot_invent_a_viewport():
  {==}

def Laws.ctrl_c_is_interrupt_in_any_input_state(state):
  {==}

def Laws.standalone_escape_uses_idle_read():
  {==}

def Laws.idle_ground_has_no_key():
  {==}

def Laws.arrow_sequence_does_not_emit_search_text():
  {==}

def Laws.incomplete_utf8_is_not_a_character():
  {==}

def Laws.utf8_surrogate_is_not_an_input_key():
  {==}

def Laws.compact_has_no_side_panes(cols):
  {==}

def Laws.medium_has_no_details_pane(cols):
  {==}

def Laws.wide_keeps_reference_panes():
  {==}

def Laws.width_mode_has_stable_breakpoints():
  {==}

def Laws.zero_height_has_no_rows():
  {==}

def Laws.player_never_uses_top_bar():
  {==}

def Laws.player_keeps_five_rows_when_space_allows(extra):
  match extra:
    case 0n:
      {==}
    case 1n+_:
      {==}

def Laws.working_viewport_is_capped():
  {==}

def Laws.clear_preserves_lower(palette, lower, upper):
  {==}

def Laws.opaque_preserves_upper(palette, lower, upper):
  {==}

def Laws.missing_palette_cannot_invent_indexed_color(percent, slot, lower):
  match lower:
    case Color.Indexed{_}:
      {==}
    case Color.Default{None{}}:
      {==}
    case Color.Default{Some{_}}:
      {==}
    case Color.Mixed{_}:
      {==}

def Laws.load_advances_generation(generation, phase):
  {==}

def Laws.stop_invalidates_generation(generation, phase):
  {==}

def Laws.matching_load_starts_playback(current, received, matches):
  %Equal.sym(Bool, Nat.is_eq(current, received), True{}, matches) : {Playback.accept_report(_, Playback.State{current, Playback.Loading{}}, Playback.Loaded{}) == Playback.State{current, Playback.Playing{}} : Playback.State}
  {==}

def Laws.refill_does_not_write_above_low_water(remaining, queued, above):
  %Equal.sym(Bool, U32.is_le(queued, Sink.low_water()), False{}, above) : {Sink.refill_if(_, remaining, queued) == 0 : U32}
  {==}

def Laws.refill_is_bounded_by_room_and_remaining(remaining, queued, due):
  %Equal.sym(Bool, U32.is_le(queued, Sink.low_water()), True{}, due) : {Sink.refill_if(_, remaining, queued) == U32.min(remaining, (Sink.high_water() - queued : U32)) : U32}
  {==}

def Laws.invalid_track_id_is_not_constructed(value, rejected):
  %Equal.sym(Bool, (Nat.is_eq(String.length(value), 11n) && Music.valid_chars(value)), False{}, rejected) : {Music.checked_id(_, value) == None{} : Maybe<&2, Music.TrackId>}
  {==}

def Laws.valid_track_id_is_preserved(value, accepted):
  %Equal.sym(Bool, (Nat.is_eq(String.length(value), 11n) && Music.valid_chars(value)), True{}, accepted) : {Music.checked_id(_, value) == Some{Music.TrackId{value}} : Maybe<&2, Music.TrackId>}
  {==}

def Laws.watch_url_selects_exact_id(value):
  {==}

def Laws.bad_source_never_produces_a_stream(url, agent, time):
  match time:
    case Some{_}:
      {==}
    case None{}:
      {==}

def Laws.no_timestamp_never_produces_a_stream(url, agent):
  {==}

def Laws.fresh_source_preserves_stream_metadata(url, agent, time):
  {==}

def Laws.exactly_ten_seconds_is_not_played():
  {==}

def Laws.seek_segments_qualify_on_the_first_sample_past_ten_seconds():
  {==}

def Laws.paused_segment_without_new_frames_keeps_count():
  {==}

def Laws.successful_decode_without_pcm_is_not_playback():
  {==}

def Laws.successful_decode_with_pcm_ends_playback():
  {==}

def Laws.repeat_off_cycles_to_all():
  {==}

def Laws.repeat_all_cycles_to_one():
  {==}

def Laws.repeat_one_cycles_to_off():
  {==}

def Laws.repeat_off_is_not_active():
  {==}

def Laws.repeat_all_is_active():
  {==}

def Laws.repeat_one_is_active():
  {==}

def Laws.json_empty_path_is_identity(item):
  {==}

def Laws.json_empty_object_cannot_invent_metadata(key):
  {==}

def Laws.json_rejects_trailing_input():
  {==}

def Laws.json_accepts_signed_numbers_and_keeps_delimiter():
  {==}

def Laws.json_exposes_only_whole_unsigned_numbers():
  {==}

def Laws.search_error_keeps_invalid_json_explicit(request):
  {==}

def Laws.no_search_results_is_distinct_from_provider_failure():
  {==}

def Laws.successful_startup_probe_prefers_ipv6():
  {==}

def Laws.empty_startup_probe_uses_ipv4():
  {==}

def Laws.unavailable_ipv6_uses_ipv4(code, cause):
  {==}

def Laws.unsuccessful_ipv6_connection_uses_ipv4():
  {==}

def Laws.ipv6_tls_eof_allows_ipv4_retry():
  {==}

def Laws.ipv6_route_failure_allows_ipv4_retry(details):
  {==}

def Laws.ipv4_failure_does_not_retry(code, details):
  {==}

def Laws.certificate_failure_does_not_retry(details):
  {==}

def Laws.http_failure_does_not_retry(details):
  {==}

def Laws.tls_failure_without_eof_does_not_retry():
  {==}

def Laws.ipv6_preference_only_changes_address_family(request):
  {==}

def Laws.ipv4_retry_keeps_original_search_arguments(request):
  {==}

def Laws.successful_retry_preserves_entries(entries, primary):
  {==}

def Laws.failed_retry_preserves_both_causes(primary, secondary):
  {==}

def Laws.missing_track_id_cannot_create_search_result(empty, title, artist, cover, album, duration):
  {==}

def Laws.artwork_from_unapproved_host_is_never_selected(url, previous):
  {==}

def Laws.stale_search_results_do_not_reach_view(generation, received, results, mismatch):
  %Equal.sym(Bool, Nat.is_eq(generation, received), False{}, mismatch) : {Catalog.current(_, results) == None{} : Maybe<&2, Catalog.Search>}
  {==}

def Laws.idle_search_allocates_new_generation(generation):
  {==}

def Laws.pending_search_cannot_spawn_another_lookup(generation):
  {==}

def Laws.idle_search_cannot_adopt_unsolicited_reply(generation, received, results):
  {==}

def Laws.pending_search_adopts_only_its_reply(generation, received, results, same):
  %Equal.sym(Bool, Nat.is_eq(generation, received), True{}, same) : {Catalog.current(_, results) == Some{results} : Maybe<&2, Catalog.Search>}
  {==}

def Laws.pause_preserves_generation(generation):
  {==}

def Laws.resume_preserves_generation(generation):
  {==}

def Laws.playback_failure_in_loading_keeps_cause(cause):
  {==}

def Laws.opening_decoder_and_sink_is_not_playing():
  {==}

def Laws.prepared_decoder_starts_on_first_submitted_audio():
  {==}

def Laws.stopped_worker_cannot_prepare_playback():
  {==}

def Laws.playback_failure_during_play_keeps_cause(cause):
  {==}

def Laws.playback_failure_during_pause_keeps_cause(cause):
  {==}

def Laws.ended_playback_returns_to_idle():
  {==}

def Laws.stopped_worker_cannot_start_playback():
  {==}

def Laws.stopped_worker_can_release_its_slot():
  {==}

def Laws.cancelled_playback_returns_to_idle(phase):
  match phase:
    case Playback.Idle{}:
      {==}
    case Playback.Loading{}:
      {==}
    case Playback.Prepared{}:
      {==}
    case Playback.Playing{}:
      {==}
    case Playback.Paused{}:
      {==}
    case Playback.Failed{_}:
      {==}

def Laws.unrelated_worker_cannot_release_active_slot(phase, terminal):
  {==}

def Laws.provider_escape_cannot_be_rendered_as_terminal_control(suffix):
  {==}

def Laws.provider_newline_cannot_start_another_terminal_row(suffix):
  {==}

def Laws.stale_report_cannot_change_state(current, received, phase, report, mismatch):
  %Equal.sym(Bool, Nat.is_eq(current, received), False{}, mismatch) : {Playback.accept_report(_, Playback.State{current, phase}, report) == Playback.State{current, phase} : Playback.State}
  {==}

def Laws.maximum_volume_does_not_wrap():
  {==}

def Laws.quieter_never_goes_below_zero():
  {==}

def Laws.silent_volume_produces_silence(sample):
  {==}

def Laws.full_volume_preserves_samples(sample):
  {==}

def Laws.zero_duration_has_no_progress_cells(width, position):
  {==}

def Laws.unknown_duration_has_no_progress_cells(width, position):
  {==}

def Laws.first_track_has_no_previous(rewind):
  match rewind:
    case True{}:
      {==}
    case False{}:
      {==}

def Laws.previous_replays_current_track_after_three_seconds():
  {==}

def Laws.next_at_last_track_stays(rewind):
  match rewind:
    case True{}:
      {==}
    case False{}:
      {==}

def Laws.progress_is_not_a_worker_release(frames):
  {==}

def Laws.cancelled_worker_cannot_advance_playhead(frames):
  {==}

def Laws.non_song_rows_do_not_advance_queue_index(id, title, track):
  {==}


def Laws.audio_refill_never_runs_above_high_water(remaining, queued):
  {==}

def Laws.audio_refill_is_disabled_above_low_water():
  {==}

def Laws.audio_refill_fills_to_high_water():
  {==}

def Laws.audio_rate_is_48khz():
  {==}

def Laws.listened_threshold_is_strictly_more_than_ten_seconds():
  {==}

def Laws.listened_accumulator_saturates_at_qualification_limit():
  {==}


def Laws.listened_retention_is_seven_days():
  {==}

def Laws.retry_budget_is_bounded():
  {==}

def Laws.retry_policy_accepts_timeout_and_rate_limit():
  {==}

def Laws.retry_policy_accepts_transient_server_errors():
  {==}

def Laws.retry_policy_rejects_client_and_unknown_errors():
  {==}

def Laws.duration_format_parse_round_trip_with_hours():
  {==}

def Laws.duration_format_parse_round_trip_without_hours():
  {==}

def Laws.duration_rejects_wrong_clock_field_width():
  {==}

def Laws.duration_rejects_too_many_segments():
  {==}

def Laws.duration_formats_hours_only_when_nonzero():
  {==}

def Laws.viewport_caps_dimensions():
  {==}


def Laws.graphics_cell_dimensions_are_bounded():
  {==}

def Laws.graphics_reject_zero_cell_dimension():
  {==}


def Laws.graphics_sixel_palette_is_capped():
  {==}

def Laws.graphics_rejects_palette_with_fewer_than_two_colors():
  {==}

def Laws.graphics_kitty_reply_requires_exact_success():
  {==}

def Laws.result_heading_is_not_selectable():
  {==}

def Laws.result_song_is_selectable(track):
  {==}

def Laws.result_heading_occupies_two_rows():
  {==}

def Laws.result_song_occupies_one_row(track):
  {==}

def Laws.result_artist_occupies_three_rows(id, title):
  {==}

def Laws.safe_text_sanitization_is_idempotent():
  {==}

def Laws.safe_text_preserves_printable_unicode():
  {==}

def Laws.safe_text_replaces_terminal_controls():
  {==}

def Laws.app_menu_toggle_opens_import():
  {==}

def Laws.app_menu_toggle_closes_open_menu():
  {==}

def Laws.app_menu_context_selection_maps_to_mouse_target():
  {==}

def Laws.app_menu_move_does_not_exceed_last_item():
  {==}

def Laws.app_menu_confirmation_transition_closes_old_context():
  {==}

def Laws.library_menu_orders_artists_before_custom_playlists():
  {==}

def Laws.library_menu_maps_favorite_artist_row_to_artist_target():
  {==}

def Laws.library_menu_maps_custom_playlist_after_artists():
  {==}

def Laws.library_menu_keeps_history_after_artists_and_playlists():
  {==}

def Laws.compact_panes_tile_at_breakpoint():
  {==}

def Laws.medium_panes_tile_at_breakpoint():
  {==}

def Laws.wide_panes_tile_at_breakpoint():
  {==}

def Laws.zero_height_has_no_player_or_content_rows():
  {==}

def Laws.one_row_viewport_reserves_only_header():
  {==}

def Laws.six_row_viewport_reserves_full_player():
  {==}

def Laws.seven_row_viewport_adds_one_content_row():
  {==}

def Laws.combining_acute_has_zero_terminal_width():
  {==}

def Laws.ascii_letter_has_nonzero_terminal_width():
  {==}

def Laws.cjk_ideograph_is_double_width():
  {==}

def Laws.ascii_letter_is_not_double_width():
  {==}

def Laws.emoji_presentation_is_recognized():
  {==}

def Laws.palette_parses_rgb_channels():
  {==}

def Laws.palette_parses_full_hex_channels():
  {==}

def Laws.palette_rejects_malformed_rgb():
  {==}

def Laws.palette_rejects_out_of_range_index():
  {==}

def Laws.palette_accepts_last_ansi_index():
  {==}

def Laws.palette_pointer_flag_accepts_one():
  {==}

def Laws.palette_pointer_flag_accepts_zero():
  {==}

def Laws.palette_pointer_flag_rejects_other_values():
  {==}

def Laws.drift_optional_missing_text_is_none():
  {==}

def Laws.drift_optional_text_preserves_string():
  {==}

def Laws.drift_zero_duration_is_unknown():
  {==}

def Laws.drift_positive_duration_is_preserved():
  {==}

def Laws.drift_liked_songs_imports_as_favorites():
  {==}

def Laws.drift_custom_playlist_keeps_its_name():
  {==}

def Laws.drift_empty_object_is_an_empty_import():
  {==}

def Laws.drift_non_object_cannot_be_imported():
  {==}

def Laws.cover_stage_without_wanted_spec_is_idle():
  {==}

def Laws.cover_stage_debounces_new_spec():
  {==}

def Laws.cover_loading_job_is_not_replaced_before_completion():
  {==}

def Laws.pointer_lane_keeps_result_index():
  {==}

def Laws.pointer_padding_keeps_owning_result_index():
  {==}

def Laws.pointer_menu_region_targets_library_row():
  {==}

def Laws.smart_epoch_prime_is_ascii_safe():
  {==}

def Laws.smart_epoch_identity_value():
  {==}

def Laws.smart_remaining_positions_stay_ascending():
  {==}

def Laws.smart_next_unplayed_skips_played_head():
  {==}

def Laws.sampler_fetch_waits_for_cooldown():
  {==}

def Laws.sampler_fetch_due_after_cooldown():
  {==}

def Laws.sampler_first_fetch_is_due_immediately():
  {==}

def Laws.sampler_take_head_returns_buffer_head():
  {==}

def Laws.sampler_take_head_empty_buffer_yields_none():
  {==}

def Laws.dashboard_clamp_never_passes_right_edge():
  {==}

def Laws.dashboard_clamp_keeps_inside_start():
  {==}

def Laws.dashboard_centered_start_hugs_middle():
  {==}

def Laws.dashboard_centered_start_clips_oversize_text():
  {==}

def Laws.dashboard_depth_of_one_is_zero():
  {==}

def Laws.dashboard_depth_grows_logarithmically():
  {==}

def Laws.dashboard_cloud_weight_one_is_dim():
  {==}

def Laws.dashboard_cloud_weight_two_is_cyan():
  {==}

def Laws.dashboard_cloud_heavy_weight_is_bold_cyan():
  {==}

def Laws.cloud_counts_artists_in_first_seen_order():
  {==}

def Laws.cloud_respects_cap():
  {==}

def Laws.cloud_skips_tracks_without_artist():
  {==}

def Laws.repeat_one_only_off_becomes_one():
  {==}

def Laws.repeat_one_only_one_becomes_off():
  {==}

def Laws.repeat_one_only_skips_all():
  {==}

def Laws.dashboard_orbit_outer_draws_low_roll():
  {==}

def Laws.dashboard_orbit_outer_skips_at_threshold():
  {==}

def Laws.dashboard_orbit_inner_draws_below_threshold():
  {==}

def Laws.dashboard_orbit_inner_skips_at_threshold():
  {==}
