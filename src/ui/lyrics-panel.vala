namespace G4 {
    public class LyricsPanel : Gtk.Box {
        private Application app;
        private Gtk.ScrolledWindow scroller;
        private Gtk.Box content;
        private Gtk.Label status;
        private Gtk.Label detail;
        private Gtk.Label source_label;
        private Gtk.Spinner spinner;
        private Gtk.Image state_icon;
        private Gtk.Button follow_button;
        private Gtk.Stack pages;
        private Gtk.Box message_box;
        private Gtk.Box footer;
        private bool drawer_open = false;
        private bool following = true;
        private int64 scroll_started = 0;
        private double scroll_start = 0;
        public signal void close_requested ();
        private uint duration_retry = 0;
        private int duration_tries = 0;
        private Gtk.Button retry;
        private GenericArray<Gtk.Button> rows = new GenericArray<Gtk.Button> ();
        private LyricsDocument? doc;
        private Music? music;
        private string uri = "";
        private int duration_sec = 0;
        private uint generation = 0;
        private bool attempted = false;
        private bool busy = false;
        private bool force_refresh = false;
        private int active = -2;
        private uint karaoke_tick = 0;
        private int64 anchor_ms = 0;
        private int64 anchor_clock = 0;
        private uint scroll_tick = 0;
        private uint scroll_idle = 0;
        private int follow_word = -1;
        private double scroll_target = 0;
        private string embedded = "";
        public LyricsPanel (Application app) {
            Object (orientation: Gtk.Orientation.VERTICAL, spacing: 8, vexpand: true, hexpand: true);
            this.app = app;
            add_css_class ("lyrics-panel");
            hexpand = false;
            var header = new Gtk.HeaderBar ();
            header.add_css_class ("flat");
            var title = new Gtk.Label (_("Lyrics"));
            title.add_css_class ("title-3");
            header.title_widget = title;
            var close = new Gtk.Button.from_icon_name ("sidebar-show-right-symbolic");
            close.tooltip_text = _("Hide lyrics panel");
            close.clicked.connect (() => close_requested ());
            header.pack_start (close);
            retry = new Gtk.Button.from_icon_name ("view-refresh-symbolic");
            retry.tooltip_text = _("Retry lyrics lookup");
            retry.visible = false;
            retry.add_css_class ("flat");
            retry.clicked.connect (() => { if (busy) return; attempted = false; force_refresh = true; duration_tries = 0; reload (); });
            header.pack_end (retry);
            append (header);
            pages = new Gtk.Stack ();
            pages.transition_type = Gtk.StackTransitionType.CROSSFADE;
            pages.transition_duration = 200;
            pages.vexpand = true;
            pages.hhomogeneous = false;
            pages.vhomogeneous = false;
            message_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            message_box.valign = Gtk.Align.CENTER;
            message_box.halign = Gtk.Align.FILL;
            message_box.margin_start = 30;
            message_box.margin_end = 30;
            spinner = new Gtk.Spinner ();
            spinner.set_size_request (28, 28);
            spinner.halign = Gtk.Align.CENTER;
            spinner.visible = false;
            state_icon = new Gtk.Image.from_icon_name ("media-view-subtitles-symbolic");
            state_icon.pixel_size = 36;
            state_icon.add_css_class ("lyric-state-icon");
            state_icon.halign = Gtk.Align.CENTER;
            status = new Gtk.Label (_("No track playing"));
            status.wrap = true;
            status.max_width_chars = 26;
            status.justify = Gtk.Justification.CENTER;
            status.add_css_class ("lyric-state-title");
            detail = new Gtk.Label (_("Play a song to see its lyrics."));
            detail.wrap = true;
            detail.max_width_chars = 28;
            detail.justify = Gtk.Justification.CENTER;
            detail.add_css_class ("dim-label");
            detail.add_css_class ("lyric-state-detail");
            message_box.append (spinner);
            message_box.append (state_icon);
            message_box.append (status);
            message_box.append (detail);
            pages.add_named (message_box, "message");

            scroller = new Gtk.ScrolledWindow ();
            scroller.vexpand = true;
            scroller.hscrollbar_policy = Gtk.PolicyType.NEVER;
            scroller.vscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
            scroller.overlay_scrolling = true;
            scroller.set_min_content_height (170);
            scroller.set_max_content_width (360);
            scroller.propagate_natural_width = false;
            content = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            content.margin_start = 19;
            content.margin_end = 19;
            content.margin_top = 12;
            content.margin_bottom = 20;
            scroller.child = content;
            pages.add_named (scroller, "lines");
            pages.visible_child_name = "message";
            append (pages);

            footer = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            footer.margin_start = 24;
            footer.margin_end = 16;
            footer.margin_bottom = 12;
            source_label = new Gtk.Label ("");
            source_label.xalign = 0;
            source_label.hexpand = true;
            source_label.ellipsize = Pango.EllipsizeMode.END;
            source_label.add_css_class ("caption");
            source_label.add_css_class ("lyric-source");
            follow_button = new Gtk.Button.with_label (_("Follow lyrics"));
            follow_button.add_css_class ("pill");
            follow_button.add_css_class ("flat");
            follow_button.tooltip_text = _("Return to the current lyric");
            follow_button.visible = false;
            follow_button.clicked.connect (() => {
                following = true;
                follow_button.visible = false;
                scroll_to_active ();
            });
            footer.append (source_label);
            footer.append (follow_button);
            footer.visible = false;
            append (footer);

            var scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL | Gtk.EventControllerScrollFlags.KINETIC);
            scroll.propagation_phase = Gtk.PropagationPhase.CAPTURE;
            scroll.scroll.connect ((dx,dy) => {
                if (doc != null && ((!)doc).synced && dy != 0) {
                    following = false;
                    follow_button.visible = true;
                    stop_scroll ();
                }
                return false;
            });
            scroller.add_controller (scroll);
            scroller.vadjustment.changed.connect (update_scroll_margins);
            app.player.position_updated.connect ((pos) => {
                if (drawer_open && pos != Gst.CLOCK_TIME_NONE && app.player.is_current_stream (uri))
                    update_position ((int64)(pos / Gst.MSECOND));
            });
            app.player.state_changed.connect (() => {
                if (app.player.playing) start_karaoke_tick ();
                else stop_karaoke_tick ();
            });
            app.player.duration_changed.connect ((d) => {
                refresh_duration ();
                if (drawer_open && !attempted && duration_sec > 0)
                    reload ();
            });
            app.player.tag_parsed.connect ((u,tags) => {
                if (strcmp (u, uri) == 0 && tags != null) {
                    string? value;
                    if (((!)tags).get_string (Gst.Tags.LYRICS, out value) && value != null && ((!)value).length <= 524288) {
                        embedded = (!)value;
                        if (drawer_open && doc == null) reload ();
                    }
                }
            });
        }

        public void set_track (Music? track) {
            string new_uri = track?.uri ?? "";
            if (strcmp (new_uri, uri) == 0) { music = track; return; }
            music = track;
            uri = new_uri;
            duration_sec = 0;
            duration_tries = 0;
            cancel_duration_retry ();
            refresh_duration ();
            embedded = "";
            attempted = false;
            force_refresh = false;
            generation++;
            clear ();
            show_message (_("No track playing"), _("Play a song to see its lyrics."));
            if (drawer_open) reload ();
        }

        public void opened () {
            drawer_open = true;
            duration_tries = 0;
            if (!busy && doc == null) attempted = false;
            refresh_duration ();
            if (doc == null) reload ();
            var pos = app.player.position;
            if (pos != Gst.CLOCK_TIME_NONE && app.player.is_current_stream (uri))
                update_position ((int64)(pos / Gst.MSECOND));
            if (following) scroll_to_active ();
            start_karaoke_tick ();
        }

        public void closed () {
            drawer_open = false;
            cancel_duration_retry ();
            stop_scroll ();
            stop_karaoke_tick ();
        }

        private void refresh_duration () {
            if (uri == "") return;
            var d = app.player.duration_for_uri (uri);
            if (d != Gst.CLOCK_TIME_NONE && d > 0 && d <= 86400 * Gst.SECOND)
                duration_sec = (int)((d + Gst.SECOND / 2) / Gst.SECOND);
        }

        // The existing NerdStats parser independently reads the duration
        // from each local audio file. It is a safe fallback when playback
        // preroll is late or the panel opens after the duration signal.
        public void offer_duration (string track_uri, double seconds) {
            if (strcmp (track_uri, uri) != 0 || !(seconds > 0 && seconds <= 86400)) return;
            refresh_duration ();
            if (duration_sec <= 0) duration_sec = (int)(seconds + 0.5);
            if (drawer_open && !attempted && duration_sec > 0)
                reload ();
        }

        private void cancel_duration_retry () {
            if (duration_retry != 0) {
                Source.remove (duration_retry);
                duration_retry = 0;
            }
        }

        private void wait_for_duration () {
            if (duration_retry != 0) return;
            if (duration_tries >= 6) {
                show_message (_("Track duration unavailable"), _("Try again once the track has loaded."), false, true);
                return;
            }
            show_message (_("Loading lyrics"), _("Reading track duration…"), true);
            duration_retry = Timeout.add (750, () => {
                duration_retry = 0;
                if (!drawer_open || doc != null) return Source.REMOVE;
                duration_tries++;
                reload ();
                return Source.REMOVE;
            });
        }

        private void show_message (string title, string subtitle, bool loading = false, bool can_retry = false) {
            status.label = title;
            detail.label = subtitle;
            detail.visible = subtitle.length > 0;
            spinner.visible = loading;
            if (loading) spinner.start ();
            else spinner.stop ();
            state_icon.visible = !loading;
            retry.visible = can_retry;
            footer.visible = false;
            pages.visible_child_name = "message";
        }

        private void clear () {
            stop_scroll ();
            stop_karaoke_tick ();
            following = true;
            follow_button.visible = false;
            doc = null;
            active = -2;
            follow_word = -1;
            while (content.get_first_child () != null)
                content.remove ((!)content.get_first_child ());
            rows = new GenericArray<Gtk.Button> ();
        }

        private string? read_text (string path) {
            try {
                var file = File.new_for_path (path);
                var info = file.query_info (FileAttribute.STANDARD_SIZE + "," + FileAttribute.STANDARD_TYPE, FileQueryInfoFlags.NONE);
                if (info.get_file_type () != FileType.REGULAR || info.get_size () > 524288) return null;
                uint8[] data;
                if (!file.load_contents (null, out data, null) || data.length > 524288) return null;
                string s = (string)data;
                if (s.validate ()) return s;
                return null;
            } catch (Error e) { return null; }
        }

        private string cache_path (string track_uri, int64 modified) {
            string key = Checksum.compute_for_string (ChecksumType.SHA256, track_uri + ":" + modified.to_string ());
            return Path.build_filename (Environment.get_user_cache_dir (), "g4music", "lyrics", key + ".lrc");
        }

        private bool has_synced (string? text) {
            return text != null && LyricsDocument.parse ((!)text).synced;
        }

        private string? get_embedded () {
            if (embedded != "") return embedded;
            if (app.player.is_current_stream (uri) && app.player.tag_list != null) {
                string? value;
                if (((!)app.player.tag_list).get_string (Gst.Tags.LYRICS, out value)
                    && value != null && ((!)value).length <= 524288) return value;
            }
            return null;
        }

        private void reload () {
            if (!drawer_open) return;
            if (music == null || uri == "") { show_message (_("No track playing"), _("Play a song to see its lyrics.")); return; }
            var track = (!)music;
            string? path = File.new_for_uri (uri).get_path ();
            var cache = cache_path (uri, track.modified_time);
            string? local = null;
            if (path != null) {
                string p = (!)path;
                int dot = p.last_index_of_char ('.');
                if (dot > p.last_index_of_char ('/')) local = read_text (p.substring (0, dot) + ".lrc");
            }
            var tags = get_embedded ();
            var cached = read_text (cache);
            // Preserve explicitly supplied word-timed local files. Older cached
            // or local line lyrics remain visible while searching for better timing.
            if (quality (local) == 3 && render ((!)local, _("Local LRC"))) return;
            if (quality (tags) == 3 && render ((!)tags, _("Embedded lyrics"))) return;
            // Recheck older TTML provider caches even if they claim word timing.
            bool old_ttml = cached != null && !((!)cached).has_prefix ("[g4-revision:12]\n") &&
                (((!)cached).contains ("[g4-source:Better Lyrics]\n") ||
                (!((!)cached).has_prefix ("[g4-revision:11]\n") && ((!)cached).contains ("[g4-source:lrc.red]\n")));
            if (!force_refresh && !old_ttml && quality (cached) == 3 && render ((!)cached, _("Cached lyrics"))) return;
            string? fallback = null;
            string fallback_source = "";
            if (quality (local) > 0) { fallback = local; fallback_source = _("Local LRC"); }
            if (quality (tags) > quality (fallback)) { fallback = tags; fallback_source = _("Embedded lyrics"); }
            if (quality (cached) > quality (fallback)) { fallback = cached; fallback_source = _("Cached lyrics"); }
            if (fallback != null && doc == null) render ((!)fallback, fallback_source);
            if (busy) {
                if (doc == null) show_message (_("Loading lyrics"), _("Searching lyrics providers…"), true);
                return;
            }
            refresh_duration ();
            if (duration_sec <= 0) {
                if (doc != null) return;
                if (duration_tries >= 6 && fallback != null && render ((!)fallback, fallback_source)) return;
                wait_for_duration ();
                return;
            }
            cancel_duration_retry ();
            if (attempted) return;
            attempted = true;
            bool refreshing = force_refresh || old_ttml;
            force_refresh = false;
            busy = true;
            if (doc == null) show_message (_("Loading lyrics"), _("Searching lyrics providers…"), true);
            string? isrc = null;
            if (app.player.is_current_stream (uri) && app.player.tag_list != null)
                ((!)app.player.tag_list).get_string (Gst.Tags.ISRC, out isrc);
            lookup.begin (track.title, track.artist, track.album, isrc ?? "", duration_sec, cache, fallback, fallback_source, refreshing, ++generation);
        }

        private async void lookup (string title, string artist, string album, string isrc, int duration, string cache, string? fallback, string fallback_source, bool refreshing, uint ticket) {
            var lyrics = yield run_async<string?> (() => lyrics_lookup (title, artist, album, isrc, duration));
            busy = false;
            if (ticket != generation) {
                if (drawer_open) reload ();
                return;
            }
            // Late embedded tags can be better than a returned plain result.
            var tags = get_embedded ();
            if (quality (tags) > quality (fallback)) { fallback = tags; fallback_source = _("Embedded lyrics"); }
            if (quality (lyrics) >= quality (fallback) && quality (lyrics) > 0) {
                try {
                    DirUtils.create_with_parents (Path.get_dirname (cache), 0700);
                    FileUtils.set_contents (cache, "[g4-revision:12]\n" + (!)lyrics);
                    FileUtils.chmod (cache, 0600);
                } catch (Error e) { warning ("Lyrics cache: %s", e.message); }
                if (drawer_open && (doc == null || quality (lyrics) > ((!)doc).quality || refreshing))
                    render ((!)lyrics, "LRCLIB");
                return;
            }
            if (doc != null) return;
            if (fallback != null && render ((!)fallback, fallback_source)) return;
            show_message (_("Lyrics unavailable"), _("No match found, or the lyrics providers could not be reached."), false, true);
        }

        private int quality (string? text) {
            return text == null ? 0 : LyricsDocument.parse ((!)text).quality;
        }

        private bool render (owned string lyrics, owned string source) {
            bool from_cache = source == _("Cached lyrics");
            if (source == "LRCLIB" || from_cache) {
                foreach (var rev in new string[] {"6", "7", "8", "10", "11", "12"}) {
                    string revision = "[g4-revision:" + rev + "]\n";
                    if (lyrics.has_prefix (revision)) lyrics = lyrics.substring (revision.length);
                }
                source = "LRCLIB";
                foreach (var provider in new string[] {"LRCLIB", "lrc.red", "Better Lyrics", "QQ Music", "NetEase", "KuGou", "lyrics.ovh"}) {
                    string marker = "[g4-source:" + provider + "]\n";
                    if (lyrics.has_prefix (marker)) {
                        lyrics = lyrics.substring (marker.length);
                        source = provider;
                        break;
                    }
                }
                if (from_cache) source += " · " + _("Cached");
            }
            var parsed = LyricsDocument.parse (lyrics);
            if (parsed.lines.length == 0) return false;
            cancel_duration_retry ();
            clear ();
            doc = parsed;
            source_label.label = (parsed.word_synced ? _("Word synced") : parsed.synced ? _("Line synced") : _("Plain lyrics")) + " · " + source;
            if (source.has_prefix ("lrc.red")) {
                source_label.set_markup (Markup.escape_text (parsed.word_synced ? _("Word synced") : _("Line synced")) +
                    " · <a href=\"https://lrc.red\">lrc.red</a>" + (from_cache ? " · " + _("Cached") : ""));
            }
            spinner.stop ();
            retry.visible = true;
            source_label.tooltip_text = source_label.label;
            footer.visible = true;
            pages.visible_child_name = "lines";
            for (uint i = 0; i < parsed.lines.length; i++) {
                var line = parsed.lines[i];
                var button = new Gtk.Button ();
                var label = new Gtk.Label (line.text == "" ? "♪" : line.text);
                label.wrap = true;
                label.wrap_mode = Pango.WrapMode.WORD_CHAR;
                label.xalign = 0;
                label.halign = Gtk.Align.FILL;
                label.hexpand = true;
                button.child = label;
                button.add_css_class ("flat");
                button.add_css_class ("lyric-line");
                if (!parsed.synced) { button.add_css_class ("lyric-plain"); button.can_target = false; button.focusable = false; }
                else {
                    int64 when_ms = line.time_ms;
                    button.clicked.connect (() => {
                        if (app.player.is_current_stream (uri)) {
                            following = true;
                            follow_button.visible = false;
                            app.player.seek ((Gst.ClockTime)(when_ms * Gst.MSECOND));
                            update_position (when_ms);
                        }
                    });
                }
                rows.add (button);
                content.append (button);
            }
            update_scroll_margins ();
            scroller.vadjustment.value = scroller.vadjustment.lower;
            var pos = app.player.position;
            if (pos != Gst.CLOCK_TIME_NONE && app.player.is_current_stream (uri))
                update_position ((int64)(pos / Gst.MSECOND));
            start_karaoke_tick ();
            return true;
        }

        private void update_position (int64 ms) {
            anchor_ms = ms;
            anchor_clock = get_monotonic_time ();
            update_highlight (ms);
            start_karaoke_tick ();
        }

        private void update_highlight (int64 ms) {
            if (doc == null || !((!)doc).synced) return;
            int next = ((!)doc).active_at (ms);
            if (next != active) {
                if (active >= 0 && active < rows.length) {
                    rows[active].remove_css_class ("lyric-active");
                    var old_label = rows[active].child as Gtk.Label;
                    if (old_label != null) ((!)old_label).attributes = new Pango.AttrList ();
                }
                active = next;
                follow_word = -1;
                if (active < 0 || active >= rows.length) return;
                rows[active].add_css_class ("lyric-active");
                if (following) scroll_to_active ();
            }
            if (active < 0 || active >= rows.length) return;
            var line = ((!)doc).lines[active];
            if (line.words.length == 0) return;
            var label = rows[active].child as Gtk.Label;
            if (label == null) return;
            ((!)label).attributes = line.highlight (ms);
            int word = line.following_word (ms);
            if (word != follow_word) {
                follow_word = word;
                if (following) scroll_to_active ();
            }
        }

        private void start_karaoke_tick () {
            if (karaoke_tick != 0 || !drawer_open || doc == null || !((!)doc).word_synced || !app.player.playing) return;
            karaoke_tick = add_tick_callback ((widget, clock) => {
                if (!drawer_open || doc == null || !app.player.playing) { karaoke_tick = 0; return Source.REMOVE; }
                // Interpolation is bounded by the 100 ms GStreamer position poll;
                // seek/stream-change events immediately re-anchor the clock.
                if (anchor_clock > 0)
                    update_highlight (anchor_ms + ((get_monotonic_time () - anchor_clock) / 1000).clamp (0, 150));
                return Source.CONTINUE;
            });
        }

        private void stop_karaoke_tick () {
            if (karaoke_tick != 0) { remove_tick_callback (karaoke_tick); karaoke_tick = 0; }
            anchor_clock = 0;
        }

        private void update_scroll_margins () {
            if (doc == null) return;
            if (!((!)doc).synced) {
                content.margin_top = 12;
                content.margin_bottom = 20;
                return;
            }
            var page = scroller.vadjustment.page_size;
            if (page < 100) return;
            content.margin_top = 12;
            int bottom = 20;
            if (content.margin_bottom != bottom) content.margin_bottom = bottom;
            if (following && active >= 0) scroll_to_active ();
        }

        private void stop_scroll () {
            if (scroll_idle != 0) { Source.remove (scroll_idle); scroll_idle = 0; }
            if (scroll_tick != 0) {
                remove_tick_callback (scroll_tick);
                scroll_tick = 0;
            }
        }

        private void scroll_to_active () {
            int idx = active;
            if (idx < 0 || idx >= rows.length || !drawer_open || !following) return;
            if (scroll_idle != 0) return;
            scroll_idle = Idle.add (() => {
                scroll_idle = 0;
                idx = active;
                if (idx < 0 || idx >= rows.length || !drawer_open || !following) return Source.REMOVE;
                Graphene.Rect bounds;
                if (!rows[idx].compute_bounds (content, out bounds)) return Source.REMOVE;
                var adj = scroller.vadjustment;
                if (adj.page_size <= 0 || bounds.size.height <= 0) return Source.REMOVE;
                double anchor = bounds.origin.y + bounds.size.height * 0.5;
                // Long TTML paragraphs can span several visual text rows.
                // Use the current timed word's actual Pango line position.
                if (doc != null && follow_word >= 0 && follow_word < ((!)doc).lines[idx].words.length) {
                    var label = rows[idx].child as Gtk.Label;
                    if (label != null) {
                        Graphene.Rect label_bounds;
                        if (((!)label).compute_bounds (content, out label_bounds)) {
                            int lx, ly;
                            ((!)label).get_layout_offsets (out lx, out ly);
                            var word = ((!)doc).lines[idx].words[follow_word];
                            var rect = ((!)label).get_layout ().index_to_pos ((int)word.start_byte);
                            anchor = label_bounds.origin.y + ly + (rect.y + rect.height * 0.5) / Pango.SCALE;
                        }
                    }
                }
                double target = (anchor + content.margin_top - adj.page_size * 0.20).clamp (adj.lower, double.max (adj.lower, adj.upper-adj.page_size));
                // Words on the same visual row must not restart the easing.
                if (scroll_tick != 0 && Math.fabs (scroll_target - target) < 2.0) return Source.REMOVE;
                if (scroll_tick == 0 && Math.fabs (adj.value - target) < 2.0) return Source.REMOVE;
                scroll_target = target;
                scroll_start = adj.value;
                scroll_started = get_monotonic_time ();
                var settings = Gtk.Settings.get_default ();
                if (settings != null && !((!)settings).gtk_enable_animations) {
                    stop_scroll ();
                    adj.value = scroll_target;
                    return Source.REMOVE;
                }
                if (scroll_tick == 0) {
                    scroll_tick = add_tick_callback ((widget, clock) => {
                        if (!drawer_open || !following) {
                            scroll_tick = 0;
                            return Source.REMOVE;
                        }
                        double t = ((get_monotonic_time () - scroll_started) / 360000.0).clamp (0.0, 1.0);
                        double ease = 1.0 - Math.pow (1.0 - t, 3.0);
                        adj.value = scroll_start + (scroll_target - scroll_start) * ease;
                        if (t >= 1.0) {
                            scroll_tick = 0;
                            return Source.REMOVE;
                        }
                        return Source.CONTINUE;
                    });
                }
                return Source.REMOVE;
            });
        }
    }
}
