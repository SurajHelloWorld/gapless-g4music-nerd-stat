namespace G4 {

    [GtkTemplate (ui = "/com/github/neithern/g4music/gtk/play-panel.ui")]
    public class PlayPanel : Gtk.Box, SizeWatcher {
        [GtkChild]
        private unowned Gtk.MenuButton action_btn;
        [GtkChild]
        private unowned Gtk.HeaderBar header_bar;
        [GtkChild]
        private unowned Gtk.Button back_btn;
        [GtkChild]
        private unowned Gtk.Label index_label;
        [GtkChild]
        private unowned Gtk.Box music_box;
        [GtkChild]
        private unowned Gtk.Box cover_overlay;
        [GtkChild]
        private unowned Gtk.Image music_cover;
        [GtkChild]
        private unowned Gtk.Box audio_info_box;
        [GtkChild]
        private unowned Gtk.Label audio_info_primary;
        [GtkChild]
        private unowned Gtk.Label audio_info_secondary;
        [GtkChild]
        private unowned StableLabel music_album;
        [GtkChild]
        private unowned StableLabel music_artist;
        [GtkChild]
        private unowned StableLabel music_title;
        [GtkChild]
        private unowned Gtk.Label initial_label;

        private PlayBar _play_bar = new PlayBar ();
        private LyricsPanel lyrics_panel;
        [GtkChild]
        private unowned Gtk.ToggleButton lyrics_button;

        private Application _app;
        private double _degrees_per_second = 360 / 20; // 20s per lap
        private CrossFadePaintable _crossfade_paintable = new CrossFadePaintable ();
        private MatrixPaintable _matrix_paintable = new MatrixPaintable ();
        private RoundPaintable _round_paintable = new RoundPaintable ();
        private bool _rotate_cover = true;
        private bool _show_peak = true;
        private bool _size_allocated = false;
        private AudioInfo? _current_audio_info = null;
        private string _current_audio_info_uri = "";
        private uint _audio_info_req_id = 0;

        public signal void cover_changed (Music? music, CrossFadePaintable cover);

        public PlayPanel (Application app, Window win, Leaflet leaflet) {
            _app = app;

            lyrics_panel = win.lyrics_panel;
            lyrics_button.tooltip_text = _("Show lyrics · searches online when local lyrics are unavailable");
            lyrics_button.toggled.connect (() => {
                _app.settings.set_boolean ("lyrics-visible", lyrics_button.active);
                win.set_lyrics_visible (lyrics_button.active);
                header_bar.show_title_buttons = !lyrics_button.active;
            });
            lyrics_panel.close_requested.connect (() => lyrics_button.active = false);

            _play_bar.halign = Gtk.Align.FILL;
            _play_bar.position_seeked.connect (on_position_seeked);
            music_box.append (_play_bar);

            audio_info_box.query_tooltip.connect (on_audio_info_query_tooltip);

            leaflet.bind_property ("folded", back_btn, "visible", BindingFlags.SYNC_CREATE);

            action_btn.set_create_popup_func (() => action_btn.menu_model = create_music_action_menu ());

            back_btn.clicked.connect (leaflet.pop);

            _matrix_paintable.paintable = _round_paintable;
            _crossfade_paintable.paintable = _matrix_paintable;
            _crossfade_paintable.queue_draw.connect (music_cover.queue_draw);
            music_cover.paintable = _crossfade_paintable;
            create_drag_source ();

            index_label.tooltip_text = _("Playing");
            make_widget_clickable (index_label).released.connect (() => win.open_playing_page ());

            initial_label.activate_link.connect (on_music_folder_clicked);

            music_album.tooltip_text = _("Search Album");
            music_artist.tooltip_text = _("Search Artist");
            music_title.tooltip_text = _("Search Title");
            make_widget_clickable (music_album).released.connect (
                () => win.start_search (music_album.label, SearchMode.ALBUM));
            make_widget_clickable (music_artist).released.connect (
                () => win.start_search (music_artist.label, SearchMode.ARTIST));
            make_widget_clickable (music_title).released.connect (
                () => win.start_search (music_title.label, SearchMode.TITLE));
            make_right_clickable (music_box, show_popover_menu);

            app.index_changed.connect (on_index_changed);
            app.music_changed.connect (on_music_changed);
            app.music_cover_parsed.connect (on_music_cover_parsed);
            app.player.duration_changed.connect (on_player_duration_changed);
            app.player.state_changed.connect (on_player_state_changed);
            app.player.tag_parsed.connect (on_player_tag_parsed);

            var settings = app.settings;
            settings.bind ("rotate-cover", this, "rotate-cover", SettingsBindFlags.DEFAULT);
            settings.bind ("show-peak", this, "show-peak", SettingsBindFlags.DEFAULT);
        }

        public bool rotate_cover {
            get {
                return _rotate_cover;
            }
            set {
                _rotate_cover = value;
                _round_paintable.ratio = value ? 0.5 : 0.05;
                _matrix_paintable.rotation = value ? _play_bar.position * _degrees_per_second : 0;
                cover_overlay.queue_allocate ();
                on_player_state_changed (_app.player.state);
            }
        }

        public bool show_peak {
            get {
                return _show_peak;
            }
            set {
                _show_peak = value;
                on_player_state_changed (_app.player.state);
            }
        }

        public void restore_lyrics_visibility () {
            lyrics_button.active = _app.settings.get_boolean ("lyrics-visible");
        }

        public void first_allocated () {
            // Delay update info after the window size allocated to avoid showing slowly
            _size_allocated = true;
            on_music_changed (_app.current_music);
        }

        public void size_to_change (int width, int height) {
            // Artwork uses ~85% of the pane, capped by available vertical space.
            // Keep room for the stats and playback controls on compact windows.
            var cover_size = int.min ((int)(width * 0.85), int.max (96, height - 280));
            music_cover.pixel_size = int.max (96, cover_size);
            var margin_horz = (width - cover_size) / 2;
            var margin_bar = int.max (margin_horz / 2, 16);
            var spacing = (height - 540).clamp (8, 16);
            _play_bar.margin_start = margin_bar;
            _play_bar.margin_end = margin_bar;
            _play_bar.margin_top = spacing;
            _play_bar.margin_bottom = spacing * 2;
            _play_bar.on_size_changed (width - margin_bar * 2, spacing);
        }

        private void create_drag_source () {
            var point = Graphene.Point ();
            var source = new Gtk.DragSource ();
            source.actions = Gdk.DragAction.LINK;
            source.drag_begin.connect ((drag) => source.set_icon (create_widget_paintable (music_cover, ref point), (int) point.x, (int) point.y));
            source.prepare.connect ((x, y) => {
                var pt = Graphene.Point ();
                pt.init ((float) x, (float) y);
                var width = music_cover.get_width ();
                var height = music_cover.get_height ();
                if (width > height)
                    pt.x -= (width - height) * 0.5f;
                else if (height > width)
                    pt.y -= (height - width) * 0.5f;
                var music = _app.current_music;
                if (music != null && _round_paintable.contains (pt)) {
                    point.init ((float) x, (float) y);
                    var playlist = to_playlist ({ (!)music });
                    return create_content_provider (playlist);
                }
                return null;
            });
            music_cover.add_controller (source);
        }

        private Menu create_music_action_menu () {
            var music = _app.current_music ?? new Music.empty ();
            return create_menu_for_music (music, _app.current_cover != null);
        }

        private void on_index_changed (int index, uint size) {
            root.action_set_enabled (ACTION_APP + ACTION_PREV, index > 0);
            root.action_set_enabled (ACTION_APP + ACTION_NEXT, index < (int) size - 1);
            index_label.label = size > 0 ? @"$(index+1)/$(size)" : "";
        }

        private void on_music_changed (Music? music) {
            if (!_size_allocated)
                return;

            music_album.label = music?.album ?? "";
            music_artist.label = music?.artist ?? "";
            music_title.label = music?.title ?? "";

            _play_bar.set_track (music?.uri ?? "");
            lyrics_panel.set_track (music);
            update_audio_info (music);

            var empty = _app.current_music == null && _app.current_list.get_n_items () == 0;
            initial_label.visible = empty;
            if (empty) {
                if (_app.loading || !_app.loader.library.empty)
                    initial_label.label = "";
                else
                    update_initial_label (_app.music_folder);
            }

            var enabled = music != null;
            if (!enabled) {
                update_cover_paintables (music, _app.icon);
            }
            action_btn.sensitive = enabled;
            root.action_set_enabled (ACTION_APP + ACTION_PLAY_PAUSE, enabled);
            Window.get_default ()?.set_title (music?.get_artist_and_title () ?? _app.name);
        }

        private bool on_music_folder_clicked (string uri) {
            pick_music_folder (_app, root as Window,
                (dir) => update_initial_label (dir.get_uri ()));
            return true;
        }

        private async void on_music_cover_parsed (Music music, Gdk.Pixbuf? pixbuf, string? uri) {
            var paintable = pixbuf != null ? Gdk.Texture.for_pixbuf ((!)pixbuf)
                            : _app.thumbnailer.create_music_text_paintable (music);
            update_cover_paintables (music, paintable);
        }

        private void on_player_duration_changed (Gst.ClockTime duration) {
            if (_current_audio_info != null
                    && strcmp (_app.player.uri, _current_audio_info_uri) == 0
                    && strcmp (_app.current_music?.uri, _current_audio_info_uri) == 0) {
                var dur_sec = GstPlayer.to_second (duration);
                if (((!)_current_audio_info).update_duration_fallback (dur_sec)) {
                    update_audio_info_labels ();
                }
            }
        }

        private void on_player_tag_parsed (string? uri, Gst.TagList? tags) {
            if (uri != null && tags != null && _current_audio_info != null
                    && strcmp (uri, _current_audio_info_uri) == 0
                    && strcmp (_app.current_music?.uri, _current_audio_info_uri) == 0) {
                ((!)_current_audio_info).merge_tags ((!)tags);
                update_audio_info_labels ();
            }
        }

        private bool on_audio_info_query_tooltip (int x, int y, bool keyboard_tooltip, Gtk.Tooltip tooltip) {
            var info = _current_audio_info;
            if (info == null || audio_info_box.opacity == 0)
                return false;

            var grid = new Gtk.Grid ();
            grid.column_spacing = 14;
            grid.row_spacing = 3;
            grid.margin_top = 4;
            grid.margin_bottom = 4;
            grid.margin_start = 4;
            grid.margin_end = 4;

            int row = 0;
            var ai = (!)info;

            if (ai.filename.length > 0)
                add_tooltip_row (grid, ref row, _("File"), ai.filename, true, false);

            if (ai.container_format.length > 0 || ai.extension.length > 0) {
                string fmt = ai.container_format;
                if (ai.extension.length > 0) {
                    var ext = "." + ai.extension.ascii_down ();
                    fmt = fmt.length > 0 ? @"$fmt ($ext)" : ext;
                }
                add_tooltip_row (grid, ref row, _("Format"), fmt, false, false);
            }

            if (ai.codec.length > 0)
                add_tooltip_row (grid, ref row, _("Codec"), ai.codec, false, false);

            if (ai.codec_profile.length > 0)
                add_tooltip_row (grid, ref row, _("Profile"), ai.codec_profile, false, false);

            if (ai.compression != CompressionType.UNKNOWN) {
                var comp = ai.compression == CompressionType.LOSSLESS ? _("Lossless") : _("Lossy");
                add_tooltip_row (grid, ref row, _("Compression"), comp, false, false);
            }

            if (ai.sample_rate > 0) {
                var sr = @"$(format_sample_rate (ai.sample_rate)) ($(format_uint64_commas (ai.sample_rate)) Hz)";
                if (ai.input_sample_rate > 0 && ai.input_sample_rate != ai.sample_rate) {
                    sr += @"  \xc2\xb7  input $(format_sample_rate (ai.input_sample_rate))";
                }
                add_tooltip_row (grid, ref row, _("Sample Rate"), sr, false, false);
            }

            if (ai.bit_depth > 0 && ai.compression != CompressionType.LOSSY)
                add_tooltip_row (grid, ref row, _("Bit Depth"), @"$(ai.bit_depth)-bit", false, false);

            if (ai.bitrate_bps > 0) {
                var br = format_bitrate_kbps (ai.bitrate_bps, ai.bitrate_approx);
                if (ai.bitrate_approx)
                    br += " (" + _("estimated") + ")";
                add_tooltip_row (grid, ref row, _("Average Bitrate"), br, false, false);
            }

            if (ai.bitrate_mode != BitrateMode.UNKNOWN) {
                var mode = ai.bitrate_mode == BitrateMode.CBR ? "CBR" : "VBR";
                add_tooltip_row (grid, ref row, _("Bitrate Mode"), mode, false, false);
            }

            if (ai.channels > 0) {
                var ch_desc = format_channels_short (ai.channels);
                string ch_text;
                if (ai.channel_layout.length > 0 && ai.channel_layout != ch_desc) {
                    ch_text = ch_desc.length > 0
                        ? @"$(ai.channels) ($ch_desc \xc2\xb7 $(ai.channel_layout))"
                        : @"$(ai.channels) ($(ai.channel_layout))";
                } else {
                    ch_text = ch_desc.length > 0 ? @"$(ai.channels) ($ch_desc)" : ai.channels.to_string ();
                }
                add_tooltip_row (grid, ref row, _("Channels"), ch_text, false, false);
            }

            if (ai.file_size > 0) {
                var sz = @"$(format_size (ai.file_size)) ($(format_uint64_commas (ai.file_size)) bytes)";
                add_tooltip_row (grid, ref row, _("File Size"), sz, false, false);
            }

            if (ai.duration_sec > 0)
                add_tooltip_row (grid, ref row, _("Duration"), format_duration_precise (ai.duration_sec), false, false);

            if (ai.total_samples > 0)
                add_tooltip_row (grid, ref row, _("Total Samples"), format_uint64_commas (ai.total_samples), false, false);

            if (ai.encoder.length > 0)
                add_tooltip_row (grid, ref row, _("Encoder"), ai.encoder, true, false);

            if (ai.encoded_by.length > 0 && ai.encoded_by != ai.encoder)
                add_tooltip_row (grid, ref row, _("Encoded By"), ai.encoded_by, true, false);

            var rg = ai.format_replay_gain_summary ();
            if (rg.length > 0)
                add_tooltip_row (grid, ref row, _("ReplayGain"), rg, true, false);

            if (ai.flac_md5.length > 0)
                add_tooltip_row (grid, ref row, _("FLAC MD5"), ai.flac_md5, false, true);

            if (ai.location.length > 0)
                add_tooltip_row (grid, ref row, _("Location"), ai.location, true, false);

            if (row == 0)
                return false;

            tooltip.set_custom (grid);
            return true;
        }

        private static void add_tooltip_row (Gtk.Grid grid, ref int row, string key, string val, bool wrap, bool monospace) {
            var key_lbl = new Gtk.Label (key);
            key_lbl.halign = Gtk.Align.START;
            key_lbl.valign = Gtk.Align.START;
            key_lbl.add_css_class ("dim-label");

            var val_lbl = new Gtk.Label (val);
            val_lbl.halign = Gtk.Align.START;
            val_lbl.valign = Gtk.Align.START;
            val_lbl.xalign = 0;
            if (wrap) {
                val_lbl.wrap = true;
                val_lbl.wrap_mode = Pango.WrapMode.WORD_CHAR;
                val_lbl.max_width_chars = 48;
            }
            if (monospace)
                val_lbl.add_css_class ("monospace");

            grid.attach (key_lbl, 0, row, 1, 1);
            grid.attach (val_lbl, 1, row, 1, 1);
            row++;
        }

        private void update_audio_info (Music? music) {
            var uri = music?.uri ?? "";
            if (uri == _current_audio_info_uri && _current_audio_info != null) {
                update_audio_info_labels ();
                return;
            }

            var req_id = ++_audio_info_req_id;
            _current_audio_info_uri = uri;
            _current_audio_info = null;
            audio_info_primary.label = "";
            audio_info_secondary.label = "";
            audio_info_box.opacity = 0;
            audio_info_box.can_target = false;

            if (uri.length > 0) {
                load_audio_info_async.begin (uri, req_id, (obj, res) => load_audio_info_async.end (res));
            }
        }

        private async void load_audio_info_async (string uri, uint req_id) {
            Gst.TagList? tags_copy = null;
            if (strcmp (_app.player.uri, uri) == 0 && _app.player.tag_list != null) {
                tags_copy = ((!)_app.player.tag_list).copy ();
            }

            var info = yield run_async<AudioInfo?> (() => parse_audio_info (uri, tags_copy, 0));

            // Guard against rapid track switching / stale responses
            if (req_id != _audio_info_req_id || strcmp (_app.current_music?.uri, uri) != 0)
                return;

            if (info != null) {
                if (strcmp (_app.player.uri, uri) == 0 && _app.player.tag_list != null) {
                    ((!)info).merge_tags ((!)_app.player.tag_list);
                }
                _current_audio_info = info;
                update_audio_info_labels ();
            }
        }

        private void update_audio_info_labels () {
            var info = _current_audio_info;
            if (info == null) {
                audio_info_primary.label = "";
                audio_info_secondary.label = "";
                audio_info_box.opacity = 0;
                audio_info_box.can_target = false;
                return;
            }
            lyrics_panel.offer_duration (_current_audio_info_uri, ((!)info).duration_sec);
            _play_bar.offer_duration (_current_audio_info_uri, ((!)info).duration_sec,
                ((!)info).parsed_from_file && ((!)info).codec == "FLAC" && ((!)info).total_samples > 0);
            var primary = ((!)info).format_primary_line ();
            var secondary = ((!)info).format_secondary_line ();
            audio_info_primary.label = primary;
            audio_info_primary.visible = primary.length > 0;
            audio_info_secondary.label = secondary;
            audio_info_secondary.visible = secondary.length > 0;
            audio_info_box.opacity = (primary.length > 0 || secondary.length > 0) ? 1 : 0;
            audio_info_box.can_target = audio_info_box.opacity > 0;
            cover_overlay.queue_allocate ();
        }

        private Adw.Animation? _scale_animation = null;
        private uint _tick_handler = 0;
        private int64 _tick_last_time = 0;

        private void on_player_state_changed (Gst.State state) {
            var playing = state == Gst.State.PLAYING;
            if (state >= Gst.State.PAUSED) {
                var target = new Adw.CallbackAnimationTarget ((value) => _matrix_paintable.scale = value);
                _scale_animation?.pause ();
                _scale_animation = new Adw.TimedAnimation (music_cover, _matrix_paintable.scale,
                                        1.0, 500, target);
                _scale_animation?.play ();
            }

            var need_tick = _rotate_cover || _show_peak;
            if (need_tick && playing && _tick_handler == 0) {
                _tick_last_time = get_monotonic_time ();
                _tick_handler = add_tick_callback (on_tick_callback);
            } else if ((!need_tick || !playing) && _tick_handler != 0) {
                remove_tick_callback (_tick_handler);
                _tick_handler = 0;
            }
        }

        private void on_position_seeked (double pos) {
            if (_rotate_cover)
                _matrix_paintable.rotation = pos * _degrees_per_second;
        }

        private bool on_tick_callback (Gtk.Widget widget, Gdk.FrameClock clock) {
            if (_rotate_cover) {
                var now = get_monotonic_time ();
                var elapsed = (now - _tick_last_time) / 1e6;
                var angle = elapsed * _degrees_per_second;
                _matrix_paintable.rotation += angle;
                _tick_last_time = now;
            }
            if (_show_peak) {
                var peak = _app.player.peak;
                _play_bar.peak = peak;
            }
            return true;
        }

        private void show_popover_menu (Gtk.Widget widget, double x, double y) {
            if (_app.current_music != null) {
                var menu = create_music_action_menu ();
                var popover = create_popover_menu (menu, x, y);
                popover.set_parent (widget);
                popover.popup ();
            }
        }

        private void update_cover_paintables (Music? music, Gdk.Paintable? paintable) {
            _round_paintable = new RoundPaintable (paintable);
            _round_paintable.ratio = _rotate_cover ? 0.5 : 0.05;
            _round_paintable.queue_draw.connect (music_cover.queue_draw);
            _matrix_paintable = new MatrixPaintable (_round_paintable);
            _matrix_paintable.queue_draw.connect (music_cover.queue_draw);
            _crossfade_paintable.paintable = _matrix_paintable;
            cover_overlay.queue_allocate ();
            cover_changed (music, _crossfade_paintable);
        }

        private void update_initial_label (string uri) {
            var dir_name = Uri.escape_string (get_display_name (uri));
            var link = @"<a href=\"change_dir\">$dir_name</a>";
            initial_label.set_markup (_("Drag and drop music files here,\nor change music location: ") + link);
        }
    }
}
