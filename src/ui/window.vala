namespace G4 {

    public class Window : Adw.ApplicationWindow {
        private Adw.ToastOverlay _toast = new Adw.ToastOverlay ();
        private Gtk.Box _main_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        private Leaflet _leaflet = new Leaflet ();
        private Gtk.Revealer _lyrics_revealer = new Gtk.Revealer ();
        private LyricsView _lyrics_view = new LyricsView ();
        private LyricsService _lyrics_service = new LyricsService ();
        private Gtk.ProgressBar _progress_bar = new Gtk.ProgressBar ();
        private PlayPanel _play_panel;
        private StorePanel _store_panel;

        private int _blur_size = 512;
        private uint _bkgnd_blur = BlurMode.ALWAYS;
        private CrossFadePaintable _bkgnd_paintable = new CrossFadePaintable ();
        private Gdk.Paintable? _cover_paintable = null;

        private bool _lyrics_open = false;
        private int _saved_width = 800;
        private int _saved_height = 600;
        private Adw.Animation? _resize_anim = null;
        private string _lyrics_loaded_uri = "";
        private double _lyrics_loaded_duration = 0;
        private double _current_duration_sec = 0;
        private bool _lyrics_has_data = false;
        private bool _lyrics_is_synced = false;
        private uint _lyrics_req_id = 0;
        private Cancellable? _lyrics_cancellable = null;
        private uint _lyrics_tick_id = 0;

        public Window (Application app) {
            Object (application: app);

            this.icon_name = app.application_id;
            this.title = app.name;
            this.width_request = ContentWidth.MIN;
            this.close_request.connect (on_close_request);

            var overlay = new Gtk.Overlay ();
            this.content = overlay;
            overlay.child = _toast;
            _toast.child = _main_box;

            _leaflet.hexpand = true;
            _main_box.append (_leaflet);

            _lyrics_revealer.transition_type = Gtk.RevealerTransitionType.SLIDE_LEFT;
            _lyrics_revealer.transition_duration = 320;
            _lyrics_revealer.reveal_child = false;
            _lyrics_revealer.child = _lyrics_view;
            _main_box.append (_lyrics_revealer);

            _lyrics_view.seek_requested.connect (on_lyrics_seek_requested);
            _lyrics_view.fetch_online_requested.connect (() => load_lyrics_for_current (true));
            _lyrics_view.close_requested.connect (() => set_lyrics_open (false));

            ActionEntry[] action_entries = {
                { ACTION_BUTTON, button_command, "s" },
                { ACTION_REMOVE, remove_from_list, "s" },
                { ACTION_SAVE_LIST, save_list },
                { ACTION_SEARCH, search_by, "as" },
                { ACTION_SELECT, start_select },
                { ACTION_TOGGLE_LYRICS, toggle_lyrics },
                { ACTION_TOGGLE_SEARCH, toggle_search },
            };
            add_action_entries (action_entries, this);

            _progress_bar.hexpand = true;
            _progress_bar.pulse_step = 0.02;
            _progress_bar.sensitive = false;
            _progress_bar.visible = false;
            _progress_bar.add_css_class ("osd");
            overlay.add_overlay (_progress_bar);
            overlay.get_child_position.connect (on_overlay_child_position);
            app.loader.loading_changed.connect (on_loading_changed);
            app.music_changed.connect (on_music_changed);
            app.player.duration_changed.connect (on_player_duration_changed);
            app.player.position_updated.connect (on_player_position_updated);
            app.player.state_changed.connect (on_player_state_changed);
            app.player.tag_parsed.connect (on_player_tag_parsed);

            _bkgnd_paintable.queue_draw.connect (this.queue_draw);

            _store_panel = new StorePanel (app, this, _leaflet);

            _play_panel = new PlayPanel (app, this, _leaflet);
            _play_panel.cover_changed.connect (on_cover_changed);
            _play_panel.lyrics_toggled.connect (set_lyrics_open);

            _leaflet.content = _play_panel;
            _leaflet.sidebar = _store_panel;

            setup_drop_target ();
            setup_focus_controller ();

            var settings = app.settings;
            settings.bind ("leaflet-mode", _leaflet, "visible-mode", SettingsBindFlags.DEFAULT);
            settings.bind ("maximized", this, "maximized", SettingsBindFlags.DEFAULT);
            settings.bind ("blur-mode", this, "blur-mode", SettingsBindFlags.DEFAULT);

            _saved_width = int.max (settings.get_int ("width"), ContentWidth.MIN);
            _saved_height = int.max (settings.get_int ("height"), 480);

            if (settings.get_boolean ("lyrics-open")) {
                _lyrics_open = true;
                _play_panel.lyrics_active = true;
                _play_panel.header_bar.show_title_buttons = false;
                _lyrics_revealer.reveal_child = true;
                this.set_default_size (_saved_width + LyricsView.PANEL_WIDTH, int.max (_saved_height, 640));
            } else {
                this.set_default_size (_saved_width, _saved_height);
            }
        }

        public uint blur_mode {
            get {
                return _bkgnd_blur;
            }
            set {
                _bkgnd_blur = value;
                if (get_height () > 0)
                    update_background ();
            }
        }

        public bool focused_visible {
            get {
                return focus_visible;
            }
            set {
                if (!value)
                    focus_to_play_later ();
            }
        }

        public Gtk.Widget focused_widget {
            owned get {
                return focus_widget;
            }
            set {
                if (!(value is Gtk.Editable))
                    focus_to_play_later (2000);
            }
        }

        public override void snapshot (Gtk.Snapshot snapshot) {
            _bkgnd_paintable.snapshot (snapshot, get_width (), get_height ());
            base.snapshot (snapshot);
        }

        public void open_page (string uri, bool play_now = false, bool shuffle = false) {
            _store_panel.open_page (uri, play_now, shuffle);
            if (_leaflet.folded) {
                _leaflet.pop ();
            }
        }

        public int open_next_playable_page () {
            return _store_panel.open_next_playable_page ();
        }

        public void open_playing_page () {
            _store_panel.open_playing_page ();
            if (_leaflet.folded) {
                _leaflet.pop ();
            }
        }

        public void show_toast (string message, string? uri = null) {
            var toast = new Adw.Toast (message);
            if (uri != null) {
                toast.action_name = ACTION_APP + ACTION_SHOW_FILE;
                toast.action_target = new Variant.string ((!)uri);
                toast.button_label = _("Show");
            }
            _toast.add_toast (toast);
        }

        public void start_search (string text, uint mode = SearchMode.ANY) {
            _store_panel.start_search (text, mode);
            if (_leaflet.folded) {
                _leaflet.pop ();
            }
        }

        private void set_lyrics_open (bool open) {
            if (_lyrics_open == open)
                return;
            _lyrics_open = open;

            var app = (Application) application;
            app.settings.set_boolean ("lyrics-open", open);

            if (_play_panel.lyrics_active != open)
                _play_panel.lyrics_active = open;
            _play_panel.header_bar.show_title_buttons = !open;

            if (open) {
                if (!this.maximized) {
                    _saved_width = int.max (this.get_width (), ContentWidth.MIN);
                    _saved_height = int.max (this.get_height (), 480);

                    int target_w = _saved_width + LyricsView.PANEL_WIDTH;
                    int target_h = int.max (_saved_height, 640);

                    // Clamp to active monitor geometry so window + lyrics stay fully on-screen
                    var surface = this.get_surface ();
                    if (surface != null) {
                        var display = ((!)surface).get_display ();
                        var monitor = display.get_monitor_at_surface ((!)surface);
                        if (monitor != null) {
                            var geom = ((!)monitor).get_geometry ();
                            if (geom.width > 0)
                                target_w = int.min (target_w, int.max (_saved_width, geom.width - 32));
                            if (geom.height > 0)
                                target_h = int.min (target_h, int.max (_saved_height, geom.height - 48));
                        }
                    }
                    animate_window_size (target_w, target_h);
                }

                _lyrics_revealer.reveal_child = true;
                var music = app.current_music;
                _lyrics_view.set_track (music);
                if (music != null && strcmp (_lyrics_loaded_uri, ((!)music).uri) != 0) {
                    load_lyrics_for_current (false);
                } else {
                    var pos = app.player.position;
                    if (pos != Gst.CLOCK_TIME_NONE)
                        _lyrics_view.set_position_ms ((int64) (pos / Gst.MSECOND), true);
                }
                update_lyrics_tick ();
            } else {
                _lyrics_revealer.reveal_child = false;
                update_lyrics_tick ();
                if (!this.maximized) {
                    animate_window_size (_saved_width, _saved_height);
                }
            }
        }

        private void animate_window_size (int target_w, int target_h) {
            int start_w = int.max (this.get_width (), ContentWidth.MIN);
            int start_h = int.max (this.get_height (), 480);
            _resize_anim?.pause ();
            if (start_w == target_w && start_h == target_h)
                return;

            var target = new Adw.CallbackAnimationTarget ((t) => {
                int w = (int) Math.round (start_w + (target_w - start_w) * t);
                int h = (int) Math.round (start_h + (target_h - start_h) * t);
                this.set_default_size (w, h);
            });
            var anim = new Adw.TimedAnimation (this, 0.0, 1.0, 260, target);
            anim.easing = Adw.Easing.EASE_OUT_CUBIC;
            _resize_anim = anim;
            anim.play ();
        }

        private void on_music_changed (Music? music) {
            var uri = music?.uri ?? "";
            if (strcmp (uri, _lyrics_loaded_uri) != 0) {
                _lyrics_loaded_uri = "";
                _lyrics_loaded_duration = 0;
                _current_duration_sec = 0;
                _lyrics_has_data = false;
                _lyrics_is_synced = false;
                _lyrics_cancellable?.cancel ();
                _lyrics_cancellable = null;
            }
            _lyrics_view.set_track (music);
            if (_lyrics_open && music != null && strcmp (uri, _lyrics_loaded_uri) != 0) {
                load_lyrics_for_current (false);
            }
            update_lyrics_tick ();
        }

        private void on_player_duration_changed (Gst.ClockTime duration) {
            var app = (Application) application;
            var dur_sec = GstPlayer.to_second (duration);
            if (dur_sec > 1.0 && strcmp (app.player.uri, app.current_music?.uri) == 0) {
                _current_duration_sec = dur_sec;
                // Retry automatically if initial lookup happened before duration was known (unlocks lrc.red/KuGou!)
                if (_lyrics_open && (!_lyrics_has_data || (!_lyrics_is_synced && _lyrics_loaded_duration <= 1.0))) {
                    load_lyrics_for_current (false);
                }
            }
        }

        private void on_player_tag_parsed (string? uri, Gst.TagList? tags) {
            var app = (Application) application;
            if (_lyrics_open && uri != null && strcmp (uri, app.current_music?.uri) == 0 && !_lyrics_has_data) {
                load_lyrics_for_current (false);
            }
        }

        private void on_player_position_updated (Gst.ClockTime position) {
            if (_lyrics_open && position != Gst.CLOCK_TIME_NONE) {
                _lyrics_view.set_position_ms ((int64) (position / Gst.MSECOND));
            }
        }

        private void on_player_state_changed (Gst.State state) {
            update_lyrics_tick ();
        }

        private void update_lyrics_tick () {
            var app = (Application) application;
            var need_tick = _lyrics_open && _lyrics_view.has_word_sync && app.player.state == Gst.State.PLAYING;
            if (need_tick && _lyrics_tick_id == 0) {
                _lyrics_tick_id = Timeout.add (33, () => {
                    if (!_lyrics_open || !_lyrics_view.has_word_sync || app.player.state != Gst.State.PLAYING) {
                        _lyrics_tick_id = 0;
                        return false;
                    }
                    var pos = app.player.position;
                    if (pos != Gst.CLOCK_TIME_NONE) {
                        _lyrics_view.set_position_ms ((int64) (pos / Gst.MSECOND));
                    }
                    return true;
                });
            } else if (!need_tick && _lyrics_tick_id != 0) {
                Source.remove (_lyrics_tick_id);
                _lyrics_tick_id = 0;
            }
        }

        private void on_lyrics_seek_requested (double time_sec) {
            var app = (Application) application;
            if (app.player.state < Gst.State.PAUSED) {
                app.player.play ();
            }
            app.player.seek (GstPlayer.from_second (time_sec));
            _play_panel.on_position_seeked (time_sec);
        }

        private void load_lyrics_for_current (bool force_online) {
            var app = (Application) application;
            var music = app.current_music;
            if (music == null)
                return;

            var m = (!)music;
            var uri = m.uri;
            _lyrics_cancellable?.cancel ();
            var cancellable = new Cancellable ();
            _lyrics_cancellable = cancellable;
            var req_id = ++_lyrics_req_id;
            _lyrics_view.show_loading ();

            Gst.TagList? live_tags = null;
            if (strcmp (app.player.uri, uri) == 0 && app.player.tag_list != null) {
                live_tags = ((!)app.player.tag_list).copy ();
            }
            double dur_sec = _play_panel.current_audio_info?.duration_sec ?? 0;
            if (dur_sec <= 1.0 && _current_duration_sec > 1.0)
                dur_sec = _current_duration_sec;

            _lyrics_service.resolve_lyrics_async.begin (
                m, live_tags, dur_sec, true, force_online, cancellable,
                (obj, res) => {
                    var data = _lyrics_service.resolve_lyrics_async.end (res);
                    if (req_id != _lyrics_req_id || cancellable.is_cancelled ()
                            || strcmp (app.current_music?.uri, uri) != 0)
                        return;

                    _lyrics_loaded_uri = uri;
                    _lyrics_loaded_duration = dur_sec;
                    _lyrics_has_data = data != null;
                    _lyrics_is_synced = data != null && ((!)data).is_synced;
                    _lyrics_view.set_lyrics (data);
                    var pos = app.player.position;
                    if (pos != Gst.CLOCK_TIME_NONE)
                        _lyrics_view.set_position_ms ((int64) (pos / Gst.MSECOND), true);
                    update_lyrics_tick ();
                }
            );
        }

        private void save_window_size () {
            var app = (Application) application;
            if (!this.maximized) {
                if (!_lyrics_open) {
                    _saved_width = int.max (this.get_width (), ContentWidth.MIN);
                    _saved_height = int.max (this.get_height (), 480);
                }
                app.settings.set_int ("width", _saved_width);
                app.settings.set_int ("height", _saved_height);
                app.settings.set_boolean ("lyrics-open", _lyrics_open);
            }
        }

        private void focus_to_play_later (int delay = 100) {
            run_timeout_once (delay, () => {
                if (!focus_visible && !(focus_widget is Gtk.Editable)) {
                    var button = find_button_by_action_name (_leaflet, ACTION_APP + ACTION_PLAY_PAUSE);
                    button?.grab_focus ();
                }
            });
        }

        private bool on_close_request () {
            save_window_size ();
            var app = (Application) application;
            if (app.player.playing && app.settings.get_boolean ("play-background")) {
                app.request_background ();
                this.visible = false;
                return true;
            }
            if (_store_panel.save_if_modified (true, close)) {
                present ();
                return true;
            }
            return false;
        }

        private Adw.Animation? _fade_animation = null;

        private void on_cover_changed (Music? music, CrossFadePaintable cover) {
            var paintable = cover.paintable;
            while (paintable is BasePaintable) {
                paintable = (paintable as BasePaintable)?.paintable;
            }
            _cover_paintable = paintable;

            var app = (Application) application;
            var mini_cover = music != null ? (app.thumbnailer.find ((!)music) ?? _cover_paintable) : app.icon;
            _store_panel.set_mini_cover (mini_cover);
            update_background ();

            var target = new Adw.CallbackAnimationTarget ((value) => {
                _bkgnd_paintable.fade = value;
                cover.fade = value;
            });
            _fade_animation?.pause ();
            _fade_animation = new Adw.TimedAnimation (this, 1 - cover.fade, 0, 800, target);
            ((!)_fade_animation).done.connect (() => {
                _bkgnd_paintable.previous = null;
                cover.previous = null;
                _fade_animation = null;
            });
            _fade_animation?.play ();
        }

        private bool on_file_dropped (Value value, double x, double y) {
            var files = get_dropped_files (value);
            var app = (Application) application;
            app.open_files_async.begin (files, -1, app.current_music == null,
                (obj, res) => app.open_files_async.end (res));
            return true;
        }

        private bool _loading = false;
        private uint _tick_handler = 0;

        private void on_loading_changed (bool loading) {
            root.action_set_enabled (ACTION_APP + ACTION_RELOAD, !loading);

            _loading = loading;
            if (loading) {
                run_timeout_once (100, () => _progress_bar.visible = _loading);
            } else {
                _progress_bar.visible = _loading;
            }

            if (loading && _tick_handler == 0) {
                _tick_handler = add_tick_callback (on_loading_tick_callback);
            } else if (!loading && _tick_handler != 0) {
                remove_tick_callback (_tick_handler);
                _tick_handler = 0;
            }
        }

        private bool on_loading_tick_callback (Gtk.Widget widget, Gdk.FrameClock clock) {
            var app = (Application) application;
            var fraction = app.loader.loading_progress;
            if (fraction > 0)
                _progress_bar.fraction = fraction;
            else
                _progress_bar.pulse ();
            return true;
        }

        private bool on_overlay_child_position (Gtk.Widget widget, out Gdk.Rectangle rect) {
            rect = Gdk.Rectangle ();
            rect.x = rect.y = rect.width = rect.height = 0;
            if (widget == _progress_bar) {
                rect.y = _store_panel.header_bar.get_height ();
                rect.width = _store_panel.get_width ();
            }
            return true;
        }

        private void setup_drop_target () {
            var target = new Gtk.DropTarget (Type.INVALID, Gdk.DragAction.COPY | Gdk.DragAction.LINK);
            target.set_gtypes ({ Type.STRING, typeof (Gdk.FileList) });
            target.accept.connect ((drop) => drop.formats.contain_gtype (typeof (Gdk.FileList))
                                && !drop.formats.contain_gtype (typeof (Playlist)));
#if GTK_4_10
            target.drop.connect (on_file_dropped);
#else
            target.on_drop.connect (on_file_dropped);
#endif
            this.content.add_controller (target);
        }

        private void setup_focus_controller () {
            var controller = new Gtk.EventControllerFocus ();
            controller.enter.connect (() => focused_visible = false);
            this.content.add_controller (controller);
            this.bind_property ("focus_visible", this, "focused_visible");
            this.bind_property ("focus_widget", this, "focused_widget");
        }

        private void button_command (SimpleAction action, Variant? parameter) {
            var name = parameter?.get_string ();
            if (name != null) {
                _store_panel.current_list.button_command ((!)name);
            }
        }

        private void remove_from_list (SimpleAction action, Variant? parameter) {
            var app = (Application) application;
            var uri = parameter?.get_string ();
            var music = uri != null ? app.loader.find_cache ((!)uri) : null;
            if (music != null) {
                _store_panel.remove_from_list ((!)music);
            }
        }

        private void save_list () {
            _store_panel.save_if_modified (false);
        }

        private void search_by (SimpleAction action, Variant? parameter) {
            var strv = parameter?.get_strv ();
            if (strv != null && ((!)strv).length > 1) {
                var arr = (!)strv;
                var text = arr[0] + ":";
                var mode = SearchMode.ANY;
                parse_search_mode (ref text, ref mode);
                start_search (arr[1], mode);
            }
        }

        private void start_select () {
            _store_panel.current_list.multi_selection = true;
            if (_leaflet.folded) {
                _leaflet.pop ();
            }
        }

        private void toggle_lyrics () {
            set_lyrics_open (!_lyrics_open);
        }

        private void toggle_search () {
            if (_store_panel.toggle_search () && _leaflet.folded) {
                _leaflet.pop ();
            }
        }

        private void update_background () {
            var paintable = _cover_paintable;
            if ((_bkgnd_blur == BlurMode.ALWAYS && paintable != null)
                || (_bkgnd_blur == BlurMode.ART_ONLY && paintable is Gdk.Texture)) {
                _bkgnd_paintable.paintable = create_blur_paintable (this,
                    (!)paintable, _blur_size, _blur_size * 0.2, 0.25);
            } else {
                _bkgnd_paintable.paintable = null;
            }
        }

        public static Window? get_default () {
            return (GLib.Application.get_default () as Application)?.active_window as Window;
        }
    }

    public Gtk.Button? find_button_by_action_name (Gtk.Widget widget, string action) {
        for (var child = widget.get_first_child (); child != null; child = child?.get_next_sibling ()) {
            if (!((!)child).is_drawable ()) {
                continue;
            } else if (child is Gtk.Button) {
                var button = (Gtk.Button) child;
                if (button.action_name == action)
                    return button;
            } else {
                var button = find_button_by_action_name ((!)child, action);
                if (button != null)
                    return button;
            }
        }
        return null;
    }

    public File[] get_dropped_files (Value value) {
        File[] files = {};
        var type = value.type ();
        if (type == Type.STRING) {
            var text = value.get_string ();
            var list = text.split_set ("\n");
            files = new File[list.length];
            var index = 0;
            foreach (var path in list) {
                files[index++] = File.new_for_path (path);
            }
        } else if (type == typeof (Gdk.FileList)) {
            var list = ((Gdk.FileList) value).get_files ();
            files = new File[list.length ()];
            var index = 0;
            foreach (var file in list) {
                files[index++] = file;
            }
        }
        return files;
    }
}
