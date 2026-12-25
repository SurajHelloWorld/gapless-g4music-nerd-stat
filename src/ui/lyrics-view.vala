namespace G4 {

    private class LyricsFadeBin : Gtk.Widget {
        private Gtk.Widget? _child = null;

        public Gtk.Widget? child {
            get {
                return _child;
            }
            set {
                if (_child != null)
                    ((!)_child).unparent ();
                _child = value;
                if (_child != null)
                    ((!)_child).set_parent (this);
            }
        }

        ~LyricsFadeBin () {
            if (_child != null)
                ((!)_child).unparent ();
        }

        public override void measure (Gtk.Orientation orientation, int for_size, out int minimum, out int natural, out int minimum_baseline, out int natural_baseline) {
            if (_child != null) {
                ((!)_child).measure (orientation, for_size, out minimum, out natural, out minimum_baseline, out natural_baseline);
            } else {
                minimum = natural = 0;
                minimum_baseline = natural_baseline = -1;
            }
        }

        public override void size_allocate (int width, int height, int baseline) {
            if (_child != null) {
                var alloc = Gtk.Allocation ();
                alloc.x = 0;
                alloc.y = 0;
                alloc.width = width;
                alloc.height = height;
                ((!)_child).allocate_size (alloc, baseline);
            }
        }

        public override void snapshot (Gtk.Snapshot snapshot) {
            if (_child == null)
                return;

            var w = (float) get_width ();
            var h = (float) get_height ();
#if GTK_4_10
            if (w > 0 && h > 160) {
                var top_h = float.min (44f, h * 0.14f);
                var bot_h = float.min (58f, h * 0.18f);
                Gsk.ColorStop[] stops = {
                    { 0f, color_from_uint (0xff000000u) },
                    { 1f, color_from_uint (0x00000000u) }
                };
                var rect = Graphene.Rect ();
                snapshot.push_mask (Gsk.MaskMode.INVERTED_ALPHA);
                rect.init (0, 0, w, top_h);
                snapshot.append_linear_gradient (rect, rect.get_top_left (), rect.get_bottom_left (), stops);
                rect.init (0, h - bot_h, w, bot_h);
                snapshot.append_linear_gradient (rect, rect.get_bottom_left (), rect.get_top_left (), stops);
                snapshot.pop ();
                base.snapshot (snapshot);
                snapshot.pop ();
                return;
            }
#endif
            base.snapshot (snapshot);
        }
    }

    private class LyricsLineRow : Gtk.Box {
        public int index;
        public LyricsLine line;
        private Gtk.Label _label = new Gtk.Label (null);
        private bool _is_active = false;
        private int64 _last_word_ms = -1;

        public signal void activated (int index, int64 time_ms);

        public LyricsLineRow (int index, LyricsLine line) {
            this.index = index;
            this.line = line;
            this.orientation = Gtk.Orientation.VERTICAL;
            this.halign = Gtk.Align.FILL;
            this.set_cursor_from_name ("pointer");
            this.add_css_class ("lyrics-line");
            if (line.text == "\u266a") {
                this.add_css_class ("lyrics-interlude");
            }

            _label.label = line.text;
            _label.xalign = 0f;
            _label.wrap = true;
            _label.wrap_mode = Pango.WrapMode.WORD_CHAR;
            _label.halign = Gtk.Align.FILL;
            _label.hexpand = true;
            append (_label);

            var click = new Gtk.GestureClick ();
            click.button = Gdk.BUTTON_PRIMARY;
            click.released.connect ((n, x, y) => {
                if (x >= 0 && y >= 0 && x <= get_width () && y <= get_height ()) {
                    activated (this.index, this.line.time_ms);
                }
            });
            add_controller (click);
        }

        public void set_line_state (bool active, bool past) {
            _is_active = active;
            if (active) {
                add_css_class ("active");
                remove_css_class ("past");
            } else if (past) {
                remove_css_class ("active");
                add_css_class ("past");
                _label.attributes = new Pango.AttrList ();
                _last_word_ms = -1;
            } else {
                remove_css_class ("active");
                remove_css_class ("past");
                _label.attributes = new Pango.AttrList ();
                _last_word_ms = -1;
            }
        }

        public void update_word_progress (int64 pos_ms) {
            if (!_is_active || !line.has_word_sync)
                return;
            // Avoid redundant Pango layout invalidation on tiny deltas
            if (_last_word_ms >= 0 && (pos_ms - _last_word_ms).abs () < 30)
                return;
            _last_word_ms = pos_ms;

            var attrs = new Pango.AttrList ();
            // Base muted alpha for words not yet sung inside the active line
            var base_alpha = Pango.attr_foreground_alpha_new (29000);
            base_alpha.start_index = 0;
            base_alpha.end_index = (uint) line.text.length;
            attrs.insert ((owned) base_alpha);

            for (int i = 0; i < line.words.length; i++) {
                var w = line.words[i];
                if (w.end_byte <= w.start_byte || w.end_byte > line.text.length)
                    continue;
                uint16 alpha;
                if (pos_ms >= w.end_ms || (pos_ms >= w.start_ms && w.end_ms <= w.start_ms)) {
                    alpha = 65535;
                } else if (pos_ms >= w.start_ms) {
                    double frac = (double) (pos_ms - w.start_ms) / (double) (w.end_ms - w.start_ms);
                    frac = frac.clamp (0.0, 1.0);
                    alpha = (uint16) (36000 + frac * (65535 - 36000));
                } else {
                    continue;
                }
                var wa = Pango.attr_foreground_alpha_new (alpha);
                wa.start_index = (uint) w.start_byte;
                wa.end_index = (uint) w.end_byte;
                attrs.change ((owned) wa);
            }
            _label.attributes = attrs;
        }
    }

    public class LyricsView : Gtk.Box {
        public const int PANEL_WIDTH = 380;

        private Gtk.Label _heading_label = new Gtk.Label (_("Lyrics"));
        private Gtk.Label _source_label = new Gtk.Label (null);
        private Gtk.Button _refresh_btn = new Gtk.Button.from_icon_name ("view-refresh-symbolic");
        private Gtk.Button _close_btn = new Gtk.Button.from_icon_name ("window-close-symbolic");

        private Gtk.Stack _stack = new Gtk.Stack ();
        private Gtk.Spinner _spinner = new Gtk.Spinner ();
        private Gtk.ScrolledWindow _synced_scroll = new Gtk.ScrolledWindow ();
        private Gtk.Box _lines_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        private Gtk.Box _top_spacer = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        private Gtk.Box _bottom_spacer = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        private Gtk.Revealer _jump_revealer = new Gtk.Revealer ();
        private Gtk.Button _jump_btn = new Gtk.Button.with_label (_("Sync Lyrics"));

        private Gtk.ScrolledWindow _plain_scroll = new Gtk.ScrolledWindow ();
        private Gtk.Label _plain_label = new Gtk.Label (null);

        private Gtk.Image _empty_icon = new Gtk.Image.from_icon_name ("media-view-subtitles-symbolic");
        private Gtk.Label _empty_title = new Gtk.Label (null);
        private Gtk.Label _empty_subtitle = new Gtk.Label (null);
        private Gtk.Button _fetch_btn = new Gtk.Button.with_label (_("Try Again"));

        private GenericArray<LyricsLineRow> _rows = new GenericArray<LyricsLineRow> (64);
        private LyricsData? _lyrics = null;
        private int _active_index = -1;
        private int64 _last_pos_ms = 0;
        private bool _user_scrolling = false;
        private bool _programmatic_scroll = false;
        private uint _resume_scroll_id = 0;
        private Adw.Animation? _scroll_anim = null;

        public signal void seek_requested (double time_seconds);
        public signal void fetch_online_requested ();
        public signal void close_requested ();

        public LyricsView () {
            orientation = Gtk.Orientation.VERTICAL;
            hexpand = false;
            vexpand = true;
            width_request = PANEL_WIDTH;
            add_css_class ("lyrics-panel");

            build_header ();
            build_stack ();
        }

        ~LyricsView () {
            clear_resume_timer ();
            _scroll_anim?.pause ();
        }

        public override void snapshot (Gtk.Snapshot snapshot) {
            base.snapshot (snapshot);
            // Draw subtle vertical gradient divider matching Leaflet aesthetic
            var h = (float) get_height ();
            if (h > 0) {
                var rect = Graphene.Rect ();
                rect.init (0, 0, 0.5f, h);
                var c_trans = Gdk.RGBA ();
                c_trans.red = c_trans.green = c_trans.blue = c_trans.alpha = 0;
#if GTK_4_10
                var c_mid = get_color ();
#else
                var c_mid = get_style_context ().get_color ();
#endif
                c_mid.alpha = 0.22f;
                Gsk.ColorStop[] stops = { { 0, c_trans }, { 0.5f, c_mid }, { 1, c_trans } };
                snapshot.append_linear_gradient (rect, rect.get_top_left (), rect.get_bottom_left (), stops);
            }
        }

        private void build_header () {
            var win_handle = new Gtk.WindowHandle ();
            var header = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            header.add_css_class ("lyrics-header");
            header.margin_start = 24;
            header.margin_end = 10;
            header.margin_top = 8;
            header.margin_bottom = 6;

            var title_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            title_box.hexpand = true;
            title_box.valign = Gtk.Align.CENTER;

            _heading_label.xalign = 0f;
            _heading_label.add_css_class ("heading");
            title_box.append (_heading_label);

            _source_label.xalign = 0f;
            _source_label.ellipsize = Pango.EllipsizeMode.END;
            _source_label.single_line_mode = true;
            _source_label.visible = false;
            _source_label.add_css_class ("dim-label");
            _source_label.add_css_class ("caption");
            title_box.append (_source_label);

            header.append (title_box);

            _refresh_btn.valign = Gtk.Align.CENTER;
            _refresh_btn.tooltip_text = _("Refresh Lyrics");
            _refresh_btn.add_css_class ("flat");
            _refresh_btn.add_css_class ("circular");
            _refresh_btn.clicked.connect (() => fetch_online_requested ());
            header.append (_refresh_btn);

            _close_btn.valign = Gtk.Align.CENTER;
            _close_btn.tooltip_text = _("Close Lyrics");
            _close_btn.add_css_class ("flat");
            _close_btn.add_css_class ("circular");
            _close_btn.clicked.connect (() => close_requested ());
            header.append (_close_btn);

            var win_controls = new Gtk.WindowControls (Gtk.PackType.END);
            win_controls.valign = Gtk.Align.CENTER;
            header.append (win_controls);

            win_handle.child = header;
            append (win_handle);
        }

        private void build_stack () {
            _stack.vexpand = true;
            _stack.hexpand = true;
            _stack.transition_type = Gtk.StackTransitionType.CROSSFADE;
            _stack.transition_duration = 240;

            // 1. Loading page
            var loading_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            loading_box.halign = Gtk.Align.CENTER;
            loading_box.valign = Gtk.Align.CENTER;
            _spinner.set_size_request (26, 26);
            loading_box.append (_spinner);
            var loading_lbl = new Gtk.Label (_("Finding lyrics…"));
            loading_lbl.add_css_class ("dim-label");
            loading_lbl.add_css_class ("caption");
            loading_box.append (loading_lbl);
            _stack.add_named (loading_box, "loading");

            // 2. Synced lyrics page
            _synced_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
            _synced_scroll.vscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
            _synced_scroll.vexpand = true;
            _synced_scroll.hexpand = true;
            _synced_scroll.add_css_class ("lyrics-scroll");

            _lines_box.margin_start = 16;
            _lines_box.margin_end = 16;
            _top_spacer.height_request = 140;
            _bottom_spacer.height_request = 220;
            _lines_box.append (_top_spacer);
            _lines_box.append (_bottom_spacer);
            _synced_scroll.child = _lines_box;

            var scroll_ctrl = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL);
            scroll_ctrl.scroll.connect ((dx, dy) => {
                mark_user_scrolling ();
                return false;
            });
            _synced_scroll.add_controller (scroll_ctrl);

            _synced_scroll.vadjustment.value_changed.connect (() => {
                if (!_programmatic_scroll && _stack.visible_child_name == "synced") {
                    mark_user_scrolling ();
                }
            });

            var fade_bin = new LyricsFadeBin ();
            fade_bin.vexpand = true;
            fade_bin.hexpand = true;
            fade_bin.child = _synced_scroll;

            var synced_overlay = new Gtk.Overlay ();
            synced_overlay.child = fade_bin;

            _jump_btn.add_css_class ("pill");
            _jump_btn.add_css_class ("osd");
            _jump_btn.add_css_class ("lyrics-sync-pill");
            _jump_btn.clicked.connect (() => {
                _user_scrolling = false;
                _jump_revealer.reveal_child = false;
                clear_resume_timer ();
                scroll_to_active (true);
            });

            _jump_revealer.halign = Gtk.Align.CENTER;
            _jump_revealer.valign = Gtk.Align.END;
            _jump_revealer.margin_bottom = 18;
            _jump_revealer.transition_type = Gtk.RevealerTransitionType.SLIDE_UP;
            _jump_revealer.transition_duration = 200;
            _jump_revealer.reveal_child = false;
            _jump_revealer.child = _jump_btn;
            synced_overlay.add_overlay (_jump_revealer);
            _stack.add_named (synced_overlay, "synced");

            // 3. Plain (unsynced) lyrics page
            _plain_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
            _plain_scroll.vscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
            _plain_scroll.vexpand = true;
            _plain_scroll.hexpand = true;

            var plain_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
            plain_box.margin_start = 26;
            plain_box.margin_end = 26;
            plain_box.margin_top = 24;
            plain_box.margin_bottom = 48;

            _plain_label.xalign = 0f;
            _plain_label.wrap = true;
            _plain_label.wrap_mode = Pango.WrapMode.WORD_CHAR;
            _plain_label.selectable = true;
            _plain_label.add_css_class ("lyrics-plain");
            plain_box.append (_plain_label);
            _plain_scroll.child = plain_box;

            var plain_fade = new LyricsFadeBin ();
            plain_fade.vexpand = true;
            plain_fade.hexpand = true;
            plain_fade.child = _plain_scroll;
            _stack.add_named (plain_fade, "plain");

            // 4. Empty / instrumental page
            var empty_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
            empty_box.halign = Gtk.Align.CENTER;
            empty_box.valign = Gtk.Align.CENTER;
            empty_box.margin_start = 28;
            empty_box.margin_end = 28;

            _empty_icon.pixel_size = 40;
            _empty_icon.add_css_class ("dim-label");
            empty_box.append (_empty_icon);

            _empty_title.wrap = true;
            _empty_title.justify = Gtk.Justification.CENTER;
            _empty_title.add_css_class ("title-4");
            empty_box.append (_empty_title);

            _empty_subtitle.wrap = true;
            _empty_subtitle.justify = Gtk.Justification.CENTER;
            _empty_subtitle.max_width_chars = 32;
            _empty_subtitle.add_css_class ("dim-label");
            _empty_subtitle.add_css_class ("caption");
            empty_box.append (_empty_subtitle);

            _fetch_btn.halign = Gtk.Align.CENTER;
            _fetch_btn.margin_top = 8;
            _fetch_btn.add_css_class ("pill");
            _fetch_btn.clicked.connect (() => fetch_online_requested ());
            empty_box.append (_fetch_btn);
            _stack.add_named (empty_box, "empty");

            append (_stack);
        }

        public void set_track (Music? music) {
            _refresh_btn.sensitive = music != null;
            if (music == null) {
                show_empty (_("No Track Playing"), "", false, false);
            }
        }

        public void show_loading () {
            _lyrics = null;
            _active_index = -1;
            _source_label.visible = false;
            _spinner.start ();
            _stack.visible_child_name = "loading";
        }

        public void show_empty (string title, string subtitle, bool show_fetch_button, bool instrumental = false) {
            _spinner.stop ();
            _lyrics = null;
            _active_index = -1;
            clear_synced_rows ();
            _source_label.visible = false;
            _empty_icon.icon_name = instrumental ? "audio-x-generic-symbolic" : "media-view-subtitles-symbolic";
            _empty_title.label = title;
            _empty_subtitle.label = subtitle;
            _empty_subtitle.visible = subtitle.length > 0;
            _fetch_btn.visible = show_fetch_button;
            _stack.visible_child_name = "empty";
        }

        public void set_lyrics (LyricsData? data) {
            _spinner.stop ();
            if (data == null) {
                show_empty (_("No Lyrics Found"), _("Checked lrc.red, LRCLIB, NetEase, and local files."), true);
                return;
            }

            var d = (!)data;
            if (d.is_instrumental && !d.is_synced && d.plain_text.length == 0) {
                show_empty (_("Instrumental"), _("No vocals for this track."), false, true);
                return;
            }

            _lyrics = d;
            _active_index = -1;
            _user_scrolling = false;
            _jump_revealer.reveal_child = false;
            clear_resume_timer ();

            var src = d.source_label ();
            _source_label.label = src;
            _source_label.visible = src.length > 0;

            if (d.is_synced && d.lines.length > 0) {
                rebuild_synced_rows (d);
                _stack.visible_child_name = "synced";
                set_position_ms (_last_pos_ms, true);
            } else if (d.plain_text.length > 0) {
                clear_synced_rows ();
                _plain_label.label = d.plain_text;
                _programmatic_scroll = true;
                _plain_scroll.vadjustment.value = 0;
                _programmatic_scroll = false;
                _stack.visible_child_name = "plain";
            } else {
                show_empty (_("No Lyrics Found"), "", true);
            }
        }

        public bool has_word_sync {
            get {
                return _lyrics != null && ((!)_lyrics).is_word_synced;
            }
        }

        public void set_position_ms (int64 pos_ms, bool force_center = false) {
            _last_pos_ms = pos_ms;
            if (_lyrics == null || !((!)_lyrics).is_synced || _rows.length == 0)
                return;

            var idx = ((!)_lyrics).find_active_index (pos_ms);
            if (idx != _active_index || force_center) {
                _active_index = idx;
                for (int i = 0; i < _rows.length; i++) {
                    _rows[i].set_line_state (i == idx, idx >= 0 && i < idx);
                }
                if (idx >= 0 && idx < _rows.length) {
                    _rows[idx].update_word_progress (pos_ms);
                }
                if (idx >= 0 && (!_user_scrolling || force_center)) {
                    Idle.add (() => {
                        scroll_to_active (!force_center);
                        return false;
                    });
                }
            } else if (idx >= 0 && idx < _rows.length && ((!)_lyrics).is_word_synced) {
                _rows[idx].update_word_progress (pos_ms);
            }
        }

        private void clear_synced_rows () {
            for (int i = 0; i < _rows.length; i++) {
                _lines_box.remove (_rows[i]);
            }
            _rows.remove_range (0, _rows.length);
        }

        private void rebuild_synced_rows (LyricsData d) {
            clear_synced_rows ();
            _lines_box.remove (_bottom_spacer);
            for (int i = 0; i < d.lines.length; i++) {
                var row = new LyricsLineRow (i, d.lines[i]);
                row.activated.connect (on_line_activated);
                _rows.add (row);
                _lines_box.append (row);
            }
            _lines_box.append (_bottom_spacer);
            _programmatic_scroll = true;
            _synced_scroll.vadjustment.value = 0;
            _programmatic_scroll = false;
        }

        private void on_line_activated (int index, int64 time_ms) {
            _user_scrolling = false;
            _jump_revealer.reveal_child = false;
            clear_resume_timer ();
            set_position_ms (time_ms, true);
            seek_requested ((double) time_ms / 1000.0);
        }

        private void mark_user_scrolling () {
            if (_lyrics == null || !((!)_lyrics).is_synced)
                return;
            _user_scrolling = true;
            _jump_revealer.reveal_child = true;
            _scroll_anim?.pause ();
            clear_resume_timer ();
            _resume_scroll_id = Timeout.add (4000, () => {
                _resume_scroll_id = 0;
                _user_scrolling = false;
                _jump_revealer.reveal_child = false;
                scroll_to_active (true);
                return false;
            });
        }

        private void clear_resume_timer () {
            if (_resume_scroll_id != 0) {
                Source.remove (_resume_scroll_id);
                _resume_scroll_id = 0;
            }
        }

        private void scroll_to_active (bool animate) {
            if (_active_index < 0 || _active_index >= _rows.length)
                return;

            var row = _rows[_active_index];
            var vadj = _synced_scroll.vadjustment;
            double page_h = vadj.page_size;
            if (page_h <= 0)
                return;

            Graphene.Point pt = Graphene.Point ();
            Graphene.Point out_pt;
            if (!row.compute_point (_lines_box, pt, out out_pt))
                return;

            double row_h = row.get_height ();
            double target_y = out_pt.y + row_h * 0.5 - page_h * 0.38;
            double max_val = double.max (0, vadj.upper - page_h);
            target_y = target_y.clamp (0, max_val);

            _scroll_anim?.pause ();
            if (!animate || Math.fabs (vadj.value - target_y) < 2.0) {
                _programmatic_scroll = true;
                vadj.value = target_y;
                _programmatic_scroll = false;
                return;
            }

            var target = new Adw.CallbackAnimationTarget ((val) => {
                _programmatic_scroll = true;
                vadj.value = val;
                _programmatic_scroll = false;
            });
            var anim = new Adw.TimedAnimation (_synced_scroll, vadj.value, target_y, 420, target);
            anim.easing = Adw.Easing.EASE_OUT_CUBIC;
            _scroll_anim = anim;
            anim.play ();
        }
    }
}
