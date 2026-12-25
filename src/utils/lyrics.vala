namespace G4 {

    public enum LyricsSource {
        NONE = 0,
        SIDECAR_LRC = 1,
        EMBEDDED_TAG = 2,
        CACHE = 3,
        LRCLIB = 4
    }

    public class LyricsLine : Object {
        public int64 time_ms;
        public string text;

        public LyricsLine (int64 time_ms, string text) {
            this.time_ms = time_ms;
            this.text = text;
        }
    }

    public class LyricsData : Object {
        public LyricsSource source = LyricsSource.NONE;
        public bool is_synced = false;
        public bool is_instrumental = false;
        public bool not_found = false;
        public string raw_lrc = "";
        public string plain_text = "";
        public string track_name = "";
        public string artist_name = "";
        public GenericArray<LyricsLine> lines = new GenericArray<LyricsLine> (64);

        public string source_label () {
            switch (source) {
                case LyricsSource.SIDECAR_LRC:
                    return _("Local .lrc");
                case LyricsSource.EMBEDDED_TAG:
                    return _("Embedded");
                case LyricsSource.CACHE:
                    return is_synced ? _("Cached (Synced)") : _("Cached");
                case LyricsSource.LRCLIB:
                    return is_synced ? _("LRCLIB (Synced)") : _("LRCLIB");
                default:
                    return "";
            }
        }

        public int find_active_index (int64 pos_ms) {
            if (!is_synced || lines.length == 0)
                return -1;
            if (pos_ms < lines[0].time_ms)
                return -1;

            int lo = 0;
            int hi = lines.length - 1;
            int ans = 0;
            while (lo <= hi) {
                int mid = lo + (hi - lo) / 2;
                if (lines[mid].time_ms <= pos_ms) {
                    ans = mid;
                    lo = mid + 1;
                } else {
                    hi = mid - 1;
                }
            }
            // If multiple consecutive entries share the exact timestamp, pick the last non-empty one (or last one)
            while (ans + 1 < lines.length && lines[ans + 1].time_ms == lines[ans].time_ms) {
                ans++;
            }
            return ans;
        }
    }

    public static bool is_lrc_content (string text) {
        int matches = 0;
        var lines = text.split ("\n");
        foreach (var raw in lines) {
            var line = raw.strip ();
            int pos = 0;
            int64 ts = 0;
            if (try_parse_lrc_timestamp (line, ref pos, out ts)) {
                matches++;
                if (matches >= 2)
                    return true;
            }
        }
        return matches >= 1;
    }

    public static LyricsData parse_lrc_content (string content, LyricsSource source = LyricsSource.SIDECAR_LRC) {
        var data = new LyricsData ();
        data.source = source;
        data.raw_lrc = content;

        int64 offset_ms = 0;
        var parsed_lines = new GenericArray<LyricsLine> (64);
        var raw_lines = content.replace ("\r\n", "\n").replace ("\r", "\n").split ("\n");

        foreach (var raw in raw_lines) {
            var line = raw.strip ();
            if (line.length == 0)
                continue;

            // Check metadata tags like [offset:+500], [ti:...], [ar:...], [al:...]
            if (line.has_prefix ("[") && !is_digit_at (line, 1)) {
                var close = line.index_of_char (']');
                if (close > 1) {
                    var tag_body = line.substring (1, close - 1);
                    var colon = tag_body.index_of_char (':');
                    if (colon > 0) {
                        var tag_name = tag_body.substring (0, colon).strip ().ascii_down ();
                        var tag_val = tag_body.substring (colon + 1).strip ();
                        if (tag_name == "offset") {
                            int64 parsed_off = 0;
                            if (int64.try_parse (tag_val, out parsed_off, null, 10))
                                offset_ms = parsed_off;
                        }
                        if (close == line.length - 1)
                            continue;
                    }
                }
            }

            var timestamps = new GenericArray<int64?> (2);
            int pos = 0;
            while (pos < line.length) {
                int next_pos = pos;
                int64 ts_ms = 0;
                if (try_parse_lrc_timestamp (line, ref next_pos, out ts_ms)) {
                    timestamps.add (ts_ms);
                    pos = next_pos;
                    while (pos < line.length && line[pos] == ' ')
                        pos++;
                } else {
                    break;
                }
            }

            if (timestamps.length > 0) {
                var lyric_text = strip_inline_word_timestamps (line.substring (pos)).strip ();
                for (int i = 0; i < timestamps.length; i++) {
                    int64 ts = timestamps[i] ?? 0;
                    // LRC [offset:+X] shifts lyrics earlier by X ms (or standard: displayed_time = ts - offset)
                    int64 adj = ts - offset_ms;
                    if (adj < 0)
                        adj = 0;
                    parsed_lines.add (new LyricsLine (adj, lyric_text));
                }
            }
        }

        if (parsed_lines.length > 0) {
            parsed_lines.sort ((a, b) => {
                if (a.time_ms < b.time_ms) return -1;
                if (a.time_ms > b.time_ms) return 1;
                return 0;
            });

            // Collapse leading/duplicate empty interlude lines while keeping real gaps visible as subtle musical break
            var cleaned = new GenericArray<LyricsLine> (parsed_lines.length);
            var plain_sb = new StringBuilder ();
            for (int i = 0; i < parsed_lines.length; i++) {
                var cur = parsed_lines[i];
                if (cur.text.length == 0) {
                    // Keep at most one interlude marker between non-empty lyrics if >= 3s gap
                    bool has_prev = cleaned.length > 0 && strcmp (cleaned[cleaned.length - 1].text, "\u266a") != 0;
                    bool has_next = (i + 1 < parsed_lines.length) && parsed_lines[i + 1].text.length > 0;
                    if (has_prev && has_next && (parsed_lines[i + 1].time_ms - cur.time_ms) >= 3000) {
                        cleaned.add (new LyricsLine (cur.time_ms, "\u266a"));
                    }
                    continue;
                }
                cleaned.add (cur);
                if (plain_sb.len > 0)
                    plain_sb.append_c ('\n');
                plain_sb.append (cur.text);
            }

            if (cleaned.length > 0) {
                data.lines = cleaned;
                data.is_synced = true;
                data.plain_text = plain_sb.str;
                return data;
            }
        }

        // Fall back to plain unsynced lyrics
        var plain_trimmed = content.replace ("\r\n", "\n").replace ("\r", "\n").strip ();
        data.is_synced = false;
        data.plain_text = plain_trimmed;
        return data;
    }

    private static bool is_digit_at (string s, int idx) {
        return idx >= 0 && idx < s.length && s[idx] >= '0' && s[idx] <= '9';
    }

    private static bool try_parse_lrc_timestamp (string line, ref int pos, out int64 time_ms) {
        time_ms = 0;
        if (pos >= line.length || line[pos] != '[')
            return false;
        int close = line.index_of_char (']', pos + 1);
        if (close <= pos + 1)
            return false;
        var inner = line.substring (pos + 1, close - pos - 1).strip ();
        if (inner.length < 4 || !is_digit_at (inner, 0))
            return false;

        // Supports [mm:ss], [mm:ss.xx], [mm:ss.xxx], [mm:ss:xx], [hh:mm:ss.xx]
        var colon1 = inner.index_of_char (':');
        if (colon1 <= 0)
            return false;

        int64 hours = 0;
        int64 mins = 0;
        string sec_part;

        var colon2 = inner.index_of_char (':', colon1 + 1);
        var dot = inner.index_of_char ('.', colon1 + 1);

        if (colon2 > colon1 && (dot < 0 || colon2 < dot)) {
            // Check if hh:mm:ss(.xxx) vs mm:ss:xx
            var colon3 = inner.index_of_char (':', colon2 + 1);
            if (dot > colon2) {
                if (!int64.try_parse (inner.substring (0, colon1), out hours, null, 10))
                    return false;
                if (!int64.try_parse (inner.substring (colon1 + 1, colon2 - colon1 - 1), out mins, null, 10))
                    return false;
                sec_part = inner.substring (colon2 + 1);
            } else if (colon3 < 0 && inner.length - colon2 - 1 <= 3 && dot < 0) {
                // Treat [mm:ss:xx] as [mm:ss.xx]
                if (!int64.try_parse (inner.substring (0, colon1), out mins, null, 10))
                    return false;
                sec_part = inner.substring (colon1 + 1).replace (":", ".");
            } else {
                return false;
            }
        } else {
            if (!int64.try_parse (inner.substring (0, colon1), out mins, null, 10))
                return false;
            sec_part = inner.substring (colon1 + 1);
        }

        int64 secs = 0;
        int64 ms = 0;
        var sdot = sec_part.index_of_char ('.');
        if (sdot >= 0) {
            if (sdot == 0 || !int64.try_parse (sec_part.substring (0, sdot), out secs, null, 10))
                return false;
            var frac = sec_part.substring (sdot + 1);
            if (frac.length == 0) {
                ms = 0;
            } else {
                // Normalize fractional seconds to milliseconds (1 digit -> x100, 2 digits -> x10, 3+ -> first 3 digits)
                var buf = new StringBuilder ();
                for (int i = 0; i < 3; i++) {
                    if (i < frac.length && frac[i] >= '0' && frac[i] <= '9')
                        buf.append_c (frac[i]);
                    else if (i < frac.length && (frac[i] < '0' || frac[i] > '9'))
                        return false;
                    else
                        buf.append_c ('0');
                }
                if (!int64.try_parse (buf.str, out ms, null, 10))
                    return false;
            }
        } else {
            if (!int64.try_parse (sec_part, out secs, null, 10))
                return false;
        }

        if (hours < 0 || mins < 0 || secs < 0 || secs >= 60 && hours > 0)
            return false;

        time_ms = ((hours * 3600) + (mins * 60) + secs) * 1000 + ms;
        pos = close + 1;
        return true;
    }

    private static string strip_inline_word_timestamps (string text) {
        if (!text.contains ("<"))
            return text;
        var sb = new StringBuilder.sized (text.length);
        int i = 0;
        while (i < text.length) {
            if (text[i] == '<') {
                int close = text.index_of_char ('>', i + 1);
                if (close > i + 1) {
                    var inner = text.substring (i + 1, close - i - 1);
                    if (inner.contains (":") && is_digit_at (inner, 0)) {
                        i = close + 1;
                        continue;
                    }
                }
            }
            sb.append_c (text[i]);
            i++;
        }
        return sb.str;
    }

    public class LyricsService : Object {
        private const int64 NEGATIVE_CACHE_TTL_SEC = 7 * 24 * 3600;
        private Soup.Session _session;
        private File _cache_dir;

        public LyricsService () {
            _session = new Soup.Session ();
            _session.timeout = 10;
            _session.user_agent = "Gapless/4.6.2 (https://gitlab.gnome.org/neithern/g4music)";
            var cache_root = Environment.get_user_cache_dir ();
            _cache_dir = File.new_build_filename (cache_root, Config.APP_ID, "lyrics");
        }

        public async LyricsData? resolve_lyrics_async (
            Music music,
            Gst.TagList? live_tags,
            double duration_sec,
            bool allow_online,
            bool force_online,
            Cancellable? cancellable
        ) {
            var uri = music.uri;
            var file = File.new_for_uri (uri);

            // 1. Check local sidecar .lrc and embedded file tags off the main thread
            var local = yield run_async<LyricsData?> (() => {
                if (cancellable != null && ((!)cancellable).is_cancelled ())
                    return null;

                var sidecar = load_sidecar_lrc (file);
                if (sidecar != null)
                    return sidecar;

                var embedded = load_embedded_lyrics (file, live_tags);
                if (embedded != null)
                    return embedded;

                return null;
            });

            if (cancellable != null && ((!)cancellable).is_cancelled ())
                return null;

            if (local != null)
                return local;

            // 2. Check local JSON cache (unless user explicitly requested a fresh LRCLIB fetch)
            var cache_file = get_cache_file (music);
            if (!force_online) {
                var cached = yield run_async<LyricsData?> (() => load_cached_lyrics (cache_file));
                if (cancellable != null && ((!)cancellable).is_cancelled ())
                    return null;
                if (cached != null) {
                    var c = (!)cached;
                    if (!c.not_found)
                        return c;
                    // If it was a cached miss and online lookup is off, return null without hitting network
                    if (!allow_online)
                        return null;
                    // Respect fresh negative cache
                    return null;
                }
            }

            // 3. Online LRCLIB lookup (strictly opt-in via preference or explicit user button click)
            if (!allow_online && !force_online)
                return null;

            if (music.title.strip ().length == 0)
                return null;

            var fetched = yield fetch_lrclib_async (music, duration_sec, cancellable);
            if (cancellable != null && ((!)cancellable).is_cancelled ())
                return null;

            if (fetched != null) {
                yield run_async<bool> (() => {
                    save_cached_lyrics (cache_file, (!)fetched);
                    return true;
                });
                return fetched;
            } else {
                // Save negative cache entry so we don't repeatedly query LRCLIB for tracks without lyrics
                var miss = new LyricsData ();
                miss.not_found = true;
                miss.track_name = music.title;
                miss.artist_name = music.artist;
                yield run_async<bool> (() => {
                    save_cached_lyrics (cache_file, miss);
                    return true;
                });
            }

            return null;
        }

        private static LyricsData? load_sidecar_lrc (File audio_file) {
            if (!audio_file.is_native ())
                return null;
            var path = audio_file.get_path ();
            if (path == null)
                return null;

            var p = (!)path;
            var dot = p.last_index_of_char ('.');
            var slash = p.last_index_of_char ('/');
            var base_path = (dot > slash && dot > 0) ? p.substring (0, dot) : p;

            string[] candidates = { base_path + ".lrc", base_path + ".LRC" };
            foreach (var cand in candidates) {
                var lrc_file = File.new_for_path (cand);
                if (lrc_file.query_exists ()) {
                    try {
                        uint8[] raw;
                        if (lrc_file.load_contents (null, out raw, null) && raw.length > 0) {
                            var text = decode_text_bytes (raw);
                            if (text.strip ().length > 0) {
                                return parse_lrc_content (text, LyricsSource.SIDECAR_LRC);
                            }
                        }
                    } catch (Error e) {
                    }
                }
            }
            return null;
        }

        private static string decode_text_bytes (uint8[] raw) {
            // Strip UTF-8 BOM if present
            int start = 0;
            if (raw.length >= 3 && raw[0] == 0xEF && raw[1] == 0xBB && raw[2] == 0xBF) {
                start = 3;
            }
            if (raw.length - start > 0) {
                var str = strndup ((char*) ((uint8*) raw + start), raw.length - start);
                if (str.validate ())
                    return str;
                try {
                    return convert (str, -1, "UTF-8", "ISO-8859-1");
                } catch (Error e) {
                }
            }
            return "";
        }

        private static LyricsData? load_embedded_lyrics (File audio_file, Gst.TagList? live_tags) {
            string? text = extract_lyrics_from_taglist (live_tags);
            if (text == null && audio_file.is_native ()) {
                var parsed = parse_gst_tags (audio_file);
                text = extract_lyrics_from_taglist (parsed);
            }
            if (text != null && ((!)text).strip ().length > 0) {
                return parse_lrc_content ((!)text, LyricsSource.EMBEDDED_TAG);
            }
            return null;
        }

        private static string? extract_lyrics_from_taglist (Gst.TagList? tags) {
            if (tags == null)
                return null;
            var t = (!)tags;
            unowned string? s = null;
            if (t.peek_string_index (Gst.Tags.LYRICS, 0, out s) && s != null && ((!)s).strip ().length > 0) {
                return s;
            }
            var ec_count = t.get_tag_size (Gst.Tags.EXTENDED_COMMENT);
            string? fallback_unsynced = null;
            for (int i = 0; i < ec_count; i++) {
                unowned string? ec = null;
                if (t.peek_string_index (Gst.Tags.EXTENDED_COMMENT, i, out ec) && ec != null) {
                    var str = (!)ec;
                    var eq = str.index_of_char ('=');
                    if (eq <= 0)
                        continue;
                    var key = str.substring (0, eq).ascii_up ();
                    var val = str.substring (eq + 1);
                    if (val.strip ().length == 0)
                        continue;
                    if (key == "SYNCEDLYRICS" || key == "LYRICS")
                        return val;
                    if (key == "UNSYNCEDLYRICS" && fallback_unsynced == null)
                        fallback_unsynced = val;
                }
            }
            return fallback_unsynced;
        }

        private File get_cache_file (Music music) {
            var artist = music.artist == UNKNOWN_ARTIST ? "" : music.artist.strip ().down ();
            var title = music.title.strip ().down ();
            var album = music.album == UNKNOWN_ALBUM ? "" : music.album.strip ().down ();
            var key = @"$artist\x1f$title\x1f$album";
            if (title.length == 0)
                key = music.uri;
            var hash = Checksum.compute_for_string (ChecksumType.SHA256, key);
            return _cache_dir.get_child (hash + ".json");
        }

        private static LyricsData? load_cached_lyrics (File cache_file) {
            if (!cache_file.query_exists ())
                return null;
            try {
                uint8[] raw;
                if (!cache_file.load_contents (null, out raw, null) || raw.length == 0)
                    return null;
                var parser = new Json.Parser ();
                if (!parser.load_from_data ((string) raw, (ssize_t) raw.length))
                    return null;
                var root = parser.get_root ();
                if (root == null || ((!)root).get_node_type () != Json.NodeType.OBJECT)
                    return null;
                var obj_opt = ((!)root).get_object ();
                if (obj_opt == null)
                    return null;
                var obj = (!)obj_opt;
                if (obj.get_boolean_member_with_default ("notFound", false)) {
                    var ts = obj.get_int_member_with_default ("cachedAt", 0);
                    var now = GLib.get_real_time () / 1000000;
                    if (now - ts > NEGATIVE_CACHE_TTL_SEC)
                        return null;
                    var miss = new LyricsData ();
                    miss.not_found = true;
                    return miss;
                }

                var synced = obj.get_string_member_with_default ("syncedLyrics", "");
                var plain = obj.get_string_member_with_default ("plainLyrics", "");
                var instrumental = obj.get_boolean_member_with_default ("instrumental", false);
                var data = build_lyrics_data (synced, plain, instrumental, LyricsSource.CACHE);
                data.track_name = obj.get_string_member_with_default ("trackName", "");
                data.artist_name = obj.get_string_member_with_default ("artistName", "");
                return data;
            } catch (Error e) {
                return null;
            }
        }

        private void save_cached_lyrics (File cache_file, LyricsData data) {
            try {
                var parent = cache_file.get_parent ();
                if (parent != null && !((!)parent).query_exists ())
                    ((!)parent).make_directory_with_parents ();

                var builder = new Json.Builder ();
                builder.begin_object ();
                builder.set_member_name ("notFound");
                builder.add_boolean_value (data.not_found);
                builder.set_member_name ("instrumental");
                builder.add_boolean_value (data.is_instrumental);
                builder.set_member_name ("syncedLyrics");
                builder.add_string_value (data.raw_lrc);
                builder.set_member_name ("plainLyrics");
                builder.add_string_value (data.plain_text);
                builder.set_member_name ("trackName");
                builder.add_string_value (data.track_name);
                builder.set_member_name ("artistName");
                builder.add_string_value (data.artist_name);
                builder.set_member_name ("cachedAt");
                builder.add_int_value (GLib.get_real_time () / 1000000);
                builder.end_object ();

                var root_node = builder.get_root ();
                if (root_node == null)
                    return;
                var gen = new Json.Generator ();
                gen.set_root ((!)root_node);
                size_t len = 0;
                var json_str = gen.to_data (out len);
                cache_file.replace_contents (json_str.data[0:len], null, false, FileCreateFlags.NONE, null, null);
            } catch (Error e) {
            }
        }

        private async LyricsData? fetch_lrclib_async (Music music, double duration_sec, Cancellable? cancellable) {
            var track = music.title.strip ();
            var artist = music.artist == UNKNOWN_ARTIST ? "" : music.artist.strip ();
            var album = music.album == UNKNOWN_ALBUM ? "" : music.album.strip ();
            if (track.length == 0)
                return null;

            // 1. Try exact match /api/get when artist and track are known
            if (artist.length > 0) {
                var sb = new StringBuilder ("https://lrclib.net/api/get?artist_name=");
                sb.append (Uri.escape_string (artist, null, true));
                sb.append ("&track_name=");
                sb.append (Uri.escape_string (track, null, true));
                if (album.length > 0) {
                    sb.append ("&album_name=");
                    sb.append (Uri.escape_string (album, null, true));
                }
                if (duration_sec > 1.0) {
                    int dur_i = (int) Math.round (duration_sec);
                    sb.append_printf ("&duration=%d", dur_i);
                }

                var node = yield http_get_json_async (sb.str, cancellable);
                if (cancellable != null && ((!)cancellable).is_cancelled ())
                    return null;
                if (node != null && ((!)node).get_node_type () == Json.NodeType.OBJECT) {
                    var obj = ((!)node).get_object ();
                    if (obj != null) {
                        var parsed = parse_lrclib_object ((!)obj);
                        if (parsed != null)
                            return parsed;
                    }
                }
            }

            // 2. Fallback to /api/search
            var s_sb = new StringBuilder ("https://lrclib.net/api/search?track_name=");
            s_sb.append (Uri.escape_string (track, null, true));
            if (artist.length > 0) {
                s_sb.append ("&artist_name=");
                s_sb.append (Uri.escape_string (artist, null, true));
            }
            var search_node = yield http_get_json_async (s_sb.str, cancellable);
            if (cancellable != null && ((!)cancellable).is_cancelled ())
                return null;
            if (search_node != null && ((!)search_node).get_node_type () == Json.NodeType.ARRAY) {
                var arr = ((!)search_node).get_array ();
                if (arr != null)
                    return pick_best_lrclib_result ((!)arr, duration_sec);
            }

            return null;
        }

        private async Json.Node? http_get_json_async (string url, Cancellable? cancellable) {
            try {
                var msg = new Soup.Message ("GET", url);
                var bytes = yield _session.send_and_read_async (msg, Priority.DEFAULT, cancellable);
                if (msg.get_status () != Soup.Status.OK)
                    return null;
                var data = bytes.get_data ();
                if (data.length == 0)
                    return null;
                var parser = new Json.Parser ();
                if (!parser.load_from_data ((string) data, (ssize_t) data.length))
                    return null;
                return parser.get_root ()?.copy ();
            } catch (Error e) {
                return null;
            }
        }

        private static LyricsData? parse_lrclib_object (Json.Object obj) {
            bool instrumental = obj.get_boolean_member_with_default ("instrumental", false);
            string synced = get_json_str (obj, "syncedLyrics");
            string plain = get_json_str (obj, "plainLyrics");
            if (!instrumental && synced.strip ().length == 0 && plain.strip ().length == 0)
                return null;

            var data = build_lyrics_data (synced, plain, instrumental, LyricsSource.LRCLIB);
            data.track_name = get_json_str (obj, "trackName");
            data.artist_name = get_json_str (obj, "artistName");
            return data;
        }

        private static LyricsData? pick_best_lrclib_result (Json.Array arr, double target_duration_sec) {
            LyricsData? best = null;
            double best_score = -1e9;
            var len = arr.get_length ();
            for (uint i = 0; i < len; i++) {
                unowned Json.Node? node = arr.get_element (i);
                if (node == null || ((!)node).get_node_type () != Json.NodeType.OBJECT)
                    continue;
                var obj_opt = ((!)node).get_object ();
                if (obj_opt == null)
                    continue;
                var obj = (!)obj_opt;
                var candidate = parse_lrclib_object (obj);
                if (candidate == null)
                    continue;
                var c = (!)candidate;
                double score = 0;
                if (c.is_synced) score += 1000.0;
                else if (c.plain_text.length > 0) score += 200.0;
                else if (c.is_instrumental) score += 50.0;

                if (target_duration_sec > 1.0 && obj.has_member ("duration") && !obj.get_null_member ("duration")) {
                    double dur = obj.get_double_member ("duration");
                    double diff = Math.fabs (dur - target_duration_sec);
                    score -= diff * 10.0;
                }
                if (score > best_score) {
                    best_score = score;
                    best = c;
                }
            }
            return best;
        }

        private static string get_json_str (Json.Object obj, string member) {
            if (!obj.has_member (member) || obj.get_null_member (member))
                return "";
            return obj.get_string_member_with_default (member, "");
        }

        private static LyricsData build_lyrics_data (string synced, string plain, bool instrumental, LyricsSource source) {
            if (synced.strip ().length > 0) {
                var d = parse_lrc_content (synced, source);
                if (d.plain_text.length == 0 && plain.strip ().length > 0)
                    d.plain_text = plain.strip ();
                d.is_instrumental = instrumental;
                return d;
            }
            var d = new LyricsData ();
            d.source = source;
            d.is_synced = false;
            d.is_instrumental = instrumental;
            d.plain_text = plain.strip ();
            return d;
        }
    }
}
