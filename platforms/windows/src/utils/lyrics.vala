namespace G4 {

    public enum LyricsSource {
        NONE = 0,
        SIDECAR_LRC = 1,
        EMBEDDED_TAG = 2,
        CACHE = 3,
        LRCLIB = 4,
        BETTER_LYRICS = 5,
        NETEASE = 6,
        KUGOU = 7,
        LYRICS_OVH = 8
    }

    public class LyricsWord : Object {
        public int64 start_ms;
        public int64 end_ms;
        public int start_byte;
        public int end_byte;

        public LyricsWord (int64 start_ms, int64 end_ms, int start_byte, int end_byte) {
            this.start_ms = start_ms;
            this.end_ms = end_ms;
            this.start_byte = start_byte;
            this.end_byte = end_byte;
        }
    }

    public class LyricsLine : Object {
        public int64 time_ms;
        public int64 end_ms;
        public string text;
        public GenericArray<LyricsWord> words = new GenericArray<LyricsWord> (0);

        public LyricsLine (int64 time_ms, string text, int64 end_ms = 0) {
            this.time_ms = time_ms;
            this.text = text;
            this.end_ms = end_ms;
        }

        public bool has_word_sync {
            get {
                return words.length > 0;
            }
        }
    }

    public class LyricsData : Object {
        public LyricsSource source = LyricsSource.NONE;
        public string provider_name = "";
        public string raw_format = "plain";
        public bool is_synced = false;
        public bool is_word_synced = false;
        public bool is_instrumental = false;
        public bool not_found = false;
        public string raw_lrc = "";
        public string plain_text = "";
        public string track_name = "";
        public string artist_name = "";
        public GenericArray<LyricsLine> lines = new GenericArray<LyricsLine> (64);

        public string source_label () {
            string prov = provider_name.length > 0 ? provider_name : default_provider_name ();
            if (prov.length == 0)
                return "";
            if (is_word_synced)
                return @"Word-synced · $prov";
            if (is_synced)
                return @"Synced · $prov";
            return prov;
        }

        private string default_provider_name () {
            switch (source) {
                case LyricsSource.SIDECAR_LRC:
                    return _("Local");
                case LyricsSource.EMBEDDED_TAG:
                    return _("Embedded");
                case LyricsSource.CACHE:
                    return _("Cached");
                case LyricsSource.LRCLIB:
                    return "LRCLIB";
                case LyricsSource.BETTER_LYRICS:
                    return "lrc.red";
                case LyricsSource.NETEASE:
                    return "NetEase";
                case LyricsSource.KUGOU:
                    return "KuGou";
                case LyricsSource.LYRICS_OVH:
                    return "lyrics.ovh";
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
        data.raw_format = "lrc";
        data.raw_lrc = content;

        int64 offset_ms = 0;
        var parsed_lines = new GenericArray<LyricsLine> (64);
        var raw_lines = content.replace ("\r\n", "\n").replace ("\r", "\n").split ("\n");
        bool any_word_sync = false;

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
                var rest = line.substring (pos);
                string clean_text;
                var words = parse_enhanced_lrc_words (rest, offset_ms, out clean_text);
                clean_text = clean_text.strip ();
                if (words.length > 0)
                    any_word_sync = true;

                for (int i = 0; i < timestamps.length; i++) {
                    int64 ts = timestamps[i] ?? 0;
                    int64 adj = ts - offset_ms;
                    if (adj < 0)
                        adj = 0;
                    var lr = new LyricsLine (adj, clean_text);
                    if (i == 0 && words.length > 0) {
                        lr.words = words;
                    }
                    parsed_lines.add (lr);
                }
            }
        }

        if (parsed_lines.length > 0) {
            parsed_lines.sort ((a, b) => {
                if (a.time_ms < b.time_ms) return -1;
                if (a.time_ms > b.time_ms) return 1;
                return 0;
            });

            var cleaned = new GenericArray<LyricsLine> (parsed_lines.length);
            var plain_sb = new StringBuilder ();
            for (int i = 0; i < parsed_lines.length; i++) {
                var cur = parsed_lines[i];
                if (cur.text.length == 0) {
                    bool has_prev = cleaned.length > 0 && strcmp (cleaned[cleaned.length - 1].text, "\u266a") != 0;
                    bool has_next = (i + 1 < parsed_lines.length) && parsed_lines[i + 1].text.length > 0;
                    if (has_prev && has_next && (parsed_lines[i + 1].time_ms - cur.time_ms) >= 3000) {
                        cleaned.add (new LyricsLine (cur.time_ms, "\u266a"));
                    }
                    continue;
                }
                if (cleaned.length > 0 && cleaned[cleaned.length - 1].end_ms == 0) {
                    cleaned[cleaned.length - 1].end_ms = cur.time_ms;
                }
                cleaned.add (cur);
                if (plain_sb.len > 0)
                    plain_sb.append_c ('\n');
                plain_sb.append (cur.text);
            }

            if (cleaned.length > 0) {
                data.lines = cleaned;
                data.is_synced = true;
                data.is_word_synced = any_word_sync;
                data.plain_text = plain_sb.str;
                return data;
            }
        }

        var plain_trimmed = content.replace ("\r\n", "\n").replace ("\r", "\n").strip ();
        data.is_synced = false;
        data.is_word_synced = false;
        data.raw_format = "plain";
        data.plain_text = plain_trimmed;
        return data;
    }

    public static LyricsData? parse_yrc_content (string yrc, LyricsSource source = LyricsSource.NETEASE) {
        var data = new LyricsData ();
        data.source = source;
        data.provider_name = "NetEase";
        data.raw_format = "yrc";
        data.raw_lrc = yrc;

        var raw_lines = yrc.replace ("\r\n", "\n").replace ("\r", "\n").split ("\n");
        var cleaned = new GenericArray<LyricsLine> (64);
        var plain_sb = new StringBuilder ();
        bool any_words = false;

        foreach (var raw in raw_lines) {
            var line = raw.strip ();
            if (line.length == 0 || line[0] != '[')
                continue;
            // Skip NetEase JSON metadata lines like {"t":0,"c":[...]}
            if (line[0] == '{')
                continue;
            var close = line.index_of_char (']');
            if (close <= 1)
                continue;
            var header = line.substring (1, close - 1);
            var comma = header.index_of_char (',');
            if (comma <= 0)
                continue;
            int64 line_start = 0, line_dur = 0;
            if (!int64.try_parse (header.substring (0, comma), out line_start, null, 10))
                continue;
            int64.try_parse (header.substring (comma + 1), out line_dur, null, 10);

            var body = line.substring (close + 1);
            var sb = new StringBuilder ();
            var words = new GenericArray<LyricsWord> (16);
            int i = 0;
            while (i < body.length) {
                if (body[i] == '(') {
                    int c = body.index_of_char (')', i + 1);
                    if (c > i + 1) {
                        var inner = body.substring (i + 1, c - i - 1);
                        var parts = inner.split (",");
                        if (parts.length >= 2) {
                            int64 w_start = 0, w_dur = 0;
                            if (int64.try_parse (parts[0], out w_start, null, 10)
                                    && int64.try_parse (parts[1], out w_dur, null, 10)) {
                                int next_open = body.index_of_char ('(', c + 1);
                                string token = next_open > c ? body.substring (c + 1, next_open - c - 1) : body.substring (c + 1);
                                int b_start = (int) sb.len;
                                sb.append (token);
                                int b_end = (int) sb.len;
                                if (token.length > 0) {
                                    words.add (new LyricsWord (w_start, w_start + int64.max (w_dur, 0), b_start, b_end));
                                }
                                i = next_open > c ? next_open : body.length;
                                continue;
                            }
                        }
                    }
                }
                sb.append_c (body[i]);
                i++;
            }

            var text = sb.str.strip ();
            if (text.length == 0)
                continue;

            // Skip common NetEase metadata credit lines at the very start
            if (cleaned.length < 3 && (text.has_prefix ("作词 :") || text.has_prefix ("作曲 :")
                    || text.has_prefix ("编曲 :") || text.has_prefix ("制作人 :")
                    || text.has_prefix ("作词:") || text.has_prefix ("作曲:"))) {
                continue;
            }

            // Adjust word byte offsets if leading whitespace was stripped
            int lead_trim = sb.str.index_of (text);
            if (lead_trim > 0) {
                for (int w = 0; w < words.length; w++) {
                    words[w].start_byte = int.max (0, words[w].start_byte - lead_trim);
                    words[w].end_byte = int.max (0, int.min (text.length, words[w].end_byte - lead_trim));
                }
            }

            var ll = new LyricsLine (line_start, text, line_start + int64.max (line_dur, 0));
            if (words.length > 0) {
                ll.words = words;
                any_words = true;
            }
            cleaned.add (ll);
            if (plain_sb.len > 0)
                plain_sb.append_c ('\n');
            plain_sb.append (text);
        }

        if (cleaned.length == 0)
            return null;

        data.lines = cleaned;
        data.is_synced = true;
        data.is_word_synced = any_words;
        data.plain_text = plain_sb.str;
        return data;
    }

    public static LyricsData? parse_ttml_content (string xml, LyricsSource source = LyricsSource.BETTER_LYRICS) {
        var data = new LyricsData ();
        data.source = source;
        data.provider_name = source == LyricsSource.SIDECAR_LRC ? _("Local") : "lrc.red";
        data.raw_format = "ttml";
        data.raw_lrc = xml;

        var cleaned = new GenericArray<LyricsLine> (64);
        var plain_sb = new StringBuilder ();
        bool any_words = false;

        int pos = 0;
        while (pos < xml.length) {
            int p_start = xml.index_of ("<p ", pos);
            if (p_start < 0)
                p_start = xml.index_of ("<p>", pos);
            if (p_start < 0)
                break;

            int p_tag_end = xml.index_of_char ('>', p_start);
            if (p_tag_end < 0)
                break;
            var p_attrs = xml.substring (p_start + 2, p_tag_end - p_start - 2);
            int p_close = xml.index_of ("</p>", p_tag_end + 1);
            if (p_close < 0)
                break;

            int64 p_begin_ms = parse_ttml_time (extract_xml_attr (p_attrs, "begin"));
            int64 p_end_ms = parse_ttml_time (extract_xml_attr (p_attrs, "end"));
            var p_inner = xml.substring (p_tag_end + 1, p_close - p_tag_end - 1);
            pos = p_close + 4;

            var sb = new StringBuilder ();
            var words = new GenericArray<LyricsWord> (16);
            int inner_pos = 0;
            while (inner_pos < p_inner.length) {
                int sp_start = p_inner.index_of ("<span ", inner_pos);
                if (sp_start < 0) {
                    sb.append (unescape_xml (p_inner.substring (inner_pos)));
                    break;
                }
                if (sp_start > inner_pos) {
                    sb.append (unescape_xml (p_inner.substring (inner_pos, sp_start - inner_pos)));
                }
                int sp_tag_end = p_inner.index_of_char ('>', sp_start);
                if (sp_tag_end < 0)
                    break;
                var sp_attrs = p_inner.substring (sp_start + 5, sp_tag_end - sp_start - 5);
                int sp_close = p_inner.index_of ("</span>", sp_tag_end + 1);
                if (sp_close < 0)
                    break;

                var role = extract_xml_attr (sp_attrs, "ttm:role");
                if (role == "x-translation" || role == "x-roman") {
                    inner_pos = sp_close + 7;
                    continue;
                }

                var raw_word = strip_xml_tags (p_inner.substring (sp_tag_end + 1, sp_close - sp_tag_end - 1));
                var word_text = unescape_xml (raw_word);
                int64 w_begin = parse_ttml_time (extract_xml_attr (sp_attrs, "begin"));
                int64 w_end = parse_ttml_time (extract_xml_attr (sp_attrs, "end"));

                int b_start = (int) sb.len;
                sb.append (word_text);
                int b_end = (int) sb.len;
                if (w_begin >= 0 && word_text.strip ().length > 0) {
                    words.add (new LyricsWord (w_begin, w_end >= w_begin ? w_end : w_begin, b_start, b_end));
                }
                inner_pos = sp_close + 7;
            }

            var raw_text = sb.str;
            var text = raw_text.strip ();
            if (text.length == 0)
                continue;

            int lead_trim = raw_text.index_of (text);
            if (lead_trim > 0) {
                for (int w = 0; w < words.length; w++) {
                    words[w].start_byte = int.max (0, words[w].start_byte - lead_trim);
                    words[w].end_byte = int.max (0, int.min (text.length, words[w].end_byte - lead_trim));
                }
            }

            if (p_begin_ms < 0 && words.length > 0)
                p_begin_ms = words[0].start_ms;
            if (p_begin_ms < 0)
                continue;

            // Insert subtle musical interlude dot for large gaps >= 5s
            if (cleaned.length > 0) {
                var prev = cleaned[cleaned.length - 1];
                int64 gap_start = prev.end_ms > prev.time_ms ? prev.end_ms : prev.time_ms + 3000;
                if (p_begin_ms - gap_start >= 5000 && strcmp (prev.text, "\u266a") != 0) {
                    cleaned.add (new LyricsLine (gap_start + 300, "\u266a", p_begin_ms));
                }
            }

            var ll = new LyricsLine (p_begin_ms, text, p_end_ms > 0 ? p_end_ms : 0);
            if (words.length > 0) {
                ll.words = words;
                any_words = true;
            }
            cleaned.add (ll);
            if (plain_sb.len > 0)
                plain_sb.append_c ('\n');
            plain_sb.append (text);
        }

        if (cleaned.length == 0)
            return null;

        data.lines = cleaned;
        data.is_synced = true;
        data.is_word_synced = any_words;
        data.plain_text = plain_sb.str;
        return data;
    }

    private static string extract_xml_attr (string attrs, string name) {
        var needle = name + "=\"";
        var idx = attrs.index_of (needle);
        char quote = '"';
        if (idx < 0) {
            needle = name + "='";
            idx = attrs.index_of (needle);
            quote = '\'';
        }
        if (idx < 0)
            return "";
        int val_start = idx + needle.length;
        int val_end = attrs.index_of_char (quote, val_start);
        if (val_end <= val_start)
            return "";
        return attrs.substring (val_start, val_end - val_start);
    }

    private static string strip_xml_tags (string s) {
        if (!s.contains ("<"))
            return s;
        var sb = new StringBuilder.sized (s.length);
        bool in_tag = false;
        for (int i = 0; i < s.length; i++) {
            if (s[i] == '<') {
                in_tag = true;
                continue;
            }
            if (s[i] == '>') {
                in_tag = false;
                continue;
            }
            if (!in_tag)
                sb.append_c (s[i]);
        }
        return sb.str;
    }

    private static string unescape_xml (string s) {
        if (!s.contains ("&"))
            return s;
        return s.replace ("&amp;", "&")
                .replace ("&lt;", "<")
                .replace ("&gt;", ">")
                .replace ("&quot;", "\"")
                .replace ("&apos;", "'")
                .replace ("&#39;", "'");
    }

    private static int64 parse_ttml_time (string raw) {
        var s = raw.strip ();
        if (s.length == 0)
            return -1;
        // Format: [hh:][mm:]ss[.xxx]
        var parts = s.split (":");
        int64 hours = 0, mins = 0, secs = 0, ms = 0;
        string sec_str = "";
        if (parts.length == 3) {
            int64.try_parse (parts[0], out hours, null, 10);
            int64.try_parse (parts[1], out mins, null, 10);
            sec_str = parts[2];
        } else if (parts.length == 2) {
            int64.try_parse (parts[0], out mins, null, 10);
            sec_str = parts[1];
        } else if (parts.length == 1) {
            sec_str = parts[0];
        } else {
            return -1;
        }
        if (sec_str.has_suffix ("s"))
            sec_str = sec_str.substring (0, sec_str.length - 1);
        var dot = sec_str.index_of_char ('.');
        if (dot >= 0) {
            int64.try_parse (sec_str.substring (0, dot), out secs, null, 10);
            var frac = sec_str.substring (dot + 1);
            var buf = new StringBuilder ();
            for (int i = 0; i < 3; i++) {
                if (i < frac.length && frac[i] >= '0' && frac[i] <= '9')
                    buf.append_c (frac[i]);
                else
                    buf.append_c ('0');
            }
            int64.try_parse (buf.str, out ms, null, 10);
        } else {
            if (!int64.try_parse (sec_str, out secs, null, 10))
                return -1;
        }
        return ((hours * 3600) + (mins * 60) + secs) * 1000 + ms;
    }

    private static GenericArray<LyricsWord> parse_enhanced_lrc_words (string rest, int64 offset_ms, out string clean_text) {
        var words = new GenericArray<LyricsWord> (0);
        if (!rest.contains ("<")) {
            clean_text = rest;
            return words;
        }

        var sb = new StringBuilder.sized (rest.length);
        int i = 0;
        int64 cur_word_start = -1;
        int cur_byte_start = 0;
        while (i < rest.length) {
            if (rest[i] == '<') {
                int close = rest.index_of_char ('>', i + 1);
                if (close > i + 1) {
                    var inner = rest.substring (i + 1, close - i - 1);
                    int64 ts_ms = -1;
                    if (inner.contains (":") && is_digit_at (inner, 0)) {
                        ts_ms = parse_ttml_time (inner);
                    }
                    if (ts_ms >= 0) {
                        int64 adj = ts_ms - offset_ms;
                        if (adj < 0)
                            adj = 0;
                        if (cur_word_start >= 0 && sb.len > cur_byte_start) {
                            words.add (new LyricsWord (cur_word_start, adj, cur_byte_start, (int) sb.len));
                        }
                        cur_word_start = adj;
                        cur_byte_start = (int) sb.len;
                        i = close + 1;
                        continue;
                    }
                }
            }
            sb.append_c (rest[i]);
            i++;
        }
        if (cur_word_start >= 0 && sb.len > cur_byte_start) {
            words.add (new LyricsWord (cur_word_start, cur_word_start + 500, cur_byte_start, (int) sb.len));
        }

        var raw_clean = sb.str;
        clean_text = raw_clean.strip ();
        int lead_trim = clean_text.length > 0 ? raw_clean.index_of (clean_text) : 0;
        if (lead_trim > 0) {
            for (int w = 0; w < words.length; w++) {
                words[w].start_byte = int.max (0, words[w].start_byte - lead_trim);
                words[w].end_byte = int.max (0, int.min (clean_text.length, words[w].end_byte - lead_trim));
            }
        }
        return words;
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

        var colon1 = inner.index_of_char (':');
        if (colon1 <= 0)
            return false;

        int64 hours = 0;
        int64 mins = 0;
        string sec_part;

        var colon2 = inner.index_of_char (':', colon1 + 1);
        var dot = inner.index_of_char ('.', colon1 + 1);

        if (colon2 > colon1 && (dot < 0 || colon2 < dot)) {
            var colon3 = inner.index_of_char (':', colon2 + 1);
            if (dot > colon2) {
                if (!int64.try_parse (inner.substring (0, colon1), out hours, null, 10))
                    return false;
                if (!int64.try_parse (inner.substring (colon1 + 1, colon2 - colon1 - 1), out mins, null, 10))
                    return false;
                sec_part = inner.substring (colon2 + 1);
            } else if (colon3 < 0 && inner.length - colon2 - 1 <= 3 && dot < 0) {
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

        if (hours < 0 || mins < 0 || secs < 0 || (secs >= 60 && hours > 0))
            return false;

        time_ms = ((hours * 3600) + (mins * 60) + secs) * 1000 + ms;
        pos = close + 1;
        return true;
    }

    public class LyricsService : Object {
        private const int64 NEGATIVE_CACHE_TTL_SEC = 2 * 3600;
        private Soup.Session _session;
        private File _cache_dir;

        public LyricsService () {
            _session = new Soup.Session ();
            _session.timeout = 9;
            _session.user_agent = "Gapless-Enhanced/4.6.2 (https://github.com/SurajHelloWorld/gapless-g4music-nerd-stat)";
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

            // 1. Local sidecar (.ttml, .elrc, .lrc, .LRC) and embedded file tags
            var local = yield run_async<LyricsData?> (() => {
                if (cancellable != null && ((!)cancellable).is_cancelled ())
                    return null;

                var sidecar = load_sidecar_lyrics (file);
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

            // 2. Local JSON cache (unless explicitly refreshing)
            var cache_file = get_cache_file (music);
            if (!force_online) {
                var cached = yield run_async<LyricsData?> (() => load_cached_lyrics (cache_file));
                if (cancellable != null && ((!)cancellable).is_cancelled ())
                    return null;
                if (cached != null) {
                    var c = (!)cached;
                    if (!c.not_found)
                        return c;
                    if (!allow_online)
                        return null;
                    return null;
                }
            }

            // 3. Multi-provider online lookup: lrc.red, LRCLIB, NetEase, KuGou, lyrics.ovh
            if (!allow_online && !force_online)
                return null;

            if (music.title.strip ().length == 0)
                return null;

            var fetched = yield fetch_best_online_async (music, duration_sec, cancellable);
            if (cancellable != null && ((!)cancellable).is_cancelled ())
                return null;

            if (fetched != null) {
                yield run_async<bool> (() => {
                    save_cached_lyrics (cache_file, (!)fetched);
                    return true;
                });
                return fetched;
            } else if (duration_sec > 1.0) {
                // Only cache negative misses when duration was known so initial lookup can retry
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

        private delegate void CandidateCallback (LyricsData? cand);

        private async LyricsData? fetch_best_online_async (Music music, double duration_sec, Cancellable? cancellable) {
            LyricsData? best = null;
            int best_score = -1;
            int pending = 5;
            SourceFunc resume = fetch_best_online_async.callback;

            CandidateCallback consider = (cand) => {
                if (cand != null) {
                    int s = score_lyrics ((!)cand);
                    if (s > best_score) {
                        best_score = s;
                        best = cand;
                    }
                }
                pending--;
                if (pending == 0) {
                    resume ();
                }
            };

            fetch_better_lyrics_async.begin (music, duration_sec, cancellable, (obj, res) => {
                consider (fetch_better_lyrics_async.end (res));
            });
            fetch_lrclib_async.begin (music, duration_sec, cancellable, (obj, res) => {
                consider (fetch_lrclib_async.end (res));
            });
            fetch_netease_async.begin (music, duration_sec, cancellable, (obj, res) => {
                consider (fetch_netease_async.end (res));
            });
            fetch_kugou_async.begin (music, duration_sec, cancellable, (obj, res) => {
                consider (fetch_kugou_async.end (res));
            });
            fetch_lyrics_ovh_async.begin (music, cancellable, (obj, res) => {
                consider (fetch_lyrics_ovh_async.end (res));
            });

            yield;
            return best;
        }

        private static int score_lyrics (LyricsData d) {
            int score = 0;
            if (d.is_word_synced) score += 3000;
            else if (d.is_synced) score += 1000;
            else if (d.plain_text.length > 0) score += 200;
            else if (d.is_instrumental) score += 50;

            switch (d.source) {
                case LyricsSource.BETTER_LYRICS:
                    score += 40;
                    break;
                case LyricsSource.LRCLIB:
                    score += 30;
                    break;
                case LyricsSource.NETEASE:
                    score += 20;
                    break;
                case LyricsSource.KUGOU:
                    score += 15;
                    break;
                case LyricsSource.LYRICS_OVH:
                    score += 5;
                    break;
                default:
                    break;
            }
            return score;
        }

        private static LyricsData? load_sidecar_lyrics (File audio_file) {
            if (!audio_file.is_native ())
                return null;
            var path = audio_file.get_path ();
            if (path == null)
                return null;

            var p = (!)path;
            var dot = p.last_index_of_char ('.');
            var slash = p.last_index_of_char ('/');
            var base_path = (dot > slash && dot > 0) ? p.substring (0, dot) : p;

            string[] candidates = {
                base_path + ".ttml",
                base_path + ".elrc",
                base_path + ".lrc",
                base_path + ".LRC"
            };
            foreach (var cand in candidates) {
                var f = File.new_for_path (cand);
                if (f.query_exists ()) {
                    try {
                        uint8[] raw;
                        if (f.load_contents (null, out raw, null) && raw.length > 0) {
                            var text = decode_text_bytes (raw);
                            if (text.strip ().length > 0) {
                                if (cand.has_suffix (".ttml")) {
                                    var ttml = parse_ttml_content (text, LyricsSource.SIDECAR_LRC);
                                    if (ttml != null) {
                                        ((!)ttml).provider_name = _("Local .ttml");
                                        return ttml;
                                    }
                                }
                                var lrc = parse_lrc_content (text, LyricsSource.SIDECAR_LRC);
                                lrc.provider_name = cand.has_suffix (".elrc") ? _("Local .elrc") : _("Local .lrc");
                                return lrc;
                            }
                        }
                    } catch (Error e) {
                    }
                }
            }
            return null;
        }

        private static string decode_text_bytes (uint8[] raw) {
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
                var data = parse_lrc_content ((!)text, LyricsSource.EMBEDDED_TAG);
                data.provider_name = _("Embedded");
                return data;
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
            var key = @"v3\x1f$artist\x1f$title\x1f$album";
            if (title.length == 0)
                key = "v3\x1f" + music.uri;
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

                var format = obj.get_string_member_with_default ("format", "lrc");
                var provider = obj.get_string_member_with_default ("provider", "Cached");
                var synced = obj.get_string_member_with_default ("syncedLyrics", "");
                var plain = obj.get_string_member_with_default ("plainLyrics", "");
                var instrumental = obj.get_boolean_member_with_default ("instrumental", false);

                LyricsData? data = null;
                if (format == "ttml" && synced.length > 0) {
                    data = parse_ttml_content (synced, LyricsSource.CACHE);
                } else if (format == "yrc" && synced.length > 0) {
                    data = parse_yrc_content (synced, LyricsSource.CACHE);
                }
                if (data == null) {
                    data = build_lyrics_data (synced, plain, instrumental, LyricsSource.CACHE);
                }
                var d = (!)data;
                d.provider_name = provider;
                d.track_name = obj.get_string_member_with_default ("trackName", "");
                d.artist_name = obj.get_string_member_with_default ("artistName", "");
                return d;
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
                builder.set_member_name ("format");
                builder.add_string_value (data.raw_format);
                builder.set_member_name ("provider");
                builder.add_string_value (data.provider_name);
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

        private static string clean_search_title (string raw) {
            var s = raw.strip ();
            // Strip common edition/feature suffixes like "(Remastered 2009)", "[Deluxe]", "(feat. X)"
            try {
                var re_paren = new Regex ("\\s*[\\(\\[][^\\)\\]]*(remaster|deluxe|explicit|clean|bonus|version|edit|mono|stereo|live|acoustic|feat\\.|ft\\.|with |prod\\.)[^\\)\\]]*[\\)\\]]", RegexCompileFlags.CASELESS);
                s = re_paren.replace (s, -1, 0, "");
                var re_dash = new Regex ("\\s*[-–—]\\s*(remaster(ed)?|radio edit|single version|album version|bonus track|deluxe|explicit|clean).*$", RegexCompileFlags.CASELESS);
                s = re_dash.replace (s, -1, 0, "");
            } catch (RegexError e) {
            }
            s = s.strip ();
            return s.length > 0 ? s : raw.strip ();
        }

        private static string clean_search_artist (string raw) {
            if (raw == UNKNOWN_ARTIST)
                return "";
            var s = raw.strip ();
            try {
                var re_feat = new Regex ("\\s+(feat\\.|ft\\.|featuring|x)\\s+.*$", RegexCompileFlags.CASELESS);
                s = re_feat.replace (s, -1, 0, "");
            } catch (RegexError e) {
            }
            // Prefer primary artist if comma/semicolon separated
            var comma = s.index_of_char (',');
            if (comma > 0)
                s = s.substring (0, comma);
            var semi = s.index_of_char (';');
            if (semi > 0)
                s = s.substring (0, semi);
            s = s.strip ();
            return s.length > 0 ? s : raw.strip ();
        }

        // Provider 1: BetterLyrics API (backed by lrc.red) — Apple Music TTML word-synced lyrics
        private async LyricsData? fetch_better_lyrics_async (Music music, double duration_sec, Cancellable? cancellable) {
            var track = clean_search_title (music.title);
            var artist = clean_search_artist (music.artist);
            if (track.length == 0 || duration_sec <= 1.0)
                return null;

            var sb = new StringBuilder ("https://api.betterlyrics.org/getLyrics?s=");
            sb.append (Uri.escape_string (track, null, true));
            if (artist.length > 0) {
                sb.append ("&a=");
                sb.append (Uri.escape_string (artist, null, true));
            }
            sb.append_printf ("&d=%d", (int) Math.round (duration_sec));

            var node = yield http_get_json_async (sb.str, cancellable);
            if (cancellable != null && ((!)cancellable).is_cancelled ())
                return null;
            if (node != null && ((!)node).get_node_type () == Json.NodeType.OBJECT) {
                var obj = ((!)node).get_object ();
                if (obj != null) {
                    var ttml = get_json_str ((!)obj, "ttml");
                    if (ttml.strip ().length > 0) {
                        var parsed = parse_ttml_content (ttml, LyricsSource.BETTER_LYRICS);
                        if (parsed != null) {
                            ((!)parsed).provider_name = "lrc.red";
                            ((!)parsed).track_name = track;
                            ((!)parsed).artist_name = artist;
                            return parsed;
                        }
                    }
                }
            }
            return null;
        }

        // Provider 2: LRCLIB — open synced/enhanced/plain lyrics database
        private async LyricsData? fetch_lrclib_async (Music music, double duration_sec, Cancellable? cancellable) {
            var track = clean_search_title (music.title);
            var artist = clean_search_artist (music.artist);
            var album = music.album == UNKNOWN_ALBUM ? "" : music.album.strip ();
            if (track.length == 0)
                return null;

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
                    sb.append_printf ("&duration=%d", (int) Math.round (duration_sec));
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
                if (arr != null) {
                    var picked = pick_best_lrclib_result ((!)arr, duration_sec);
                    if (picked != null)
                        return picked;
                }
            }

            // Fuzzy fallback with q=
            var q = artist.length > 0 ? @"$artist $track" : track;
            var q_url = "https://lrclib.net/api/search?q=" + Uri.escape_string (q, null, true);
            var q_node = yield http_get_json_async (q_url, cancellable);
            if (cancellable != null && ((!)cancellable).is_cancelled ())
                return null;
            if (q_node != null && ((!)q_node).get_node_type () == Json.NodeType.ARRAY) {
                var arr = ((!)q_node).get_array ();
                if (arr != null)
                    return pick_best_lrclib_result ((!)arr, duration_sec);
            }

            return null;
        }

        // Provider 3: NetEase Cloud Music — huge catalog with yrc (word-synced) and lrc (line-synced)
        private async LyricsData? fetch_netease_async (Music music, double duration_sec, Cancellable? cancellable) {
            var track = clean_search_title (music.title);
            var artist = clean_search_artist (music.artist);
            if (track.length == 0)
                return null;

            var query = artist.length > 0 ? @"$artist $track" : track;
            var s_url = "https://music.163.com/api/search/get?type=1&limit=5&s=" + Uri.escape_string (query, null, true);
            var search_node = yield http_get_json_async (s_url, cancellable);
            if (cancellable != null && ((!)cancellable).is_cancelled ())
                return null;
            if (search_node == null || ((!)search_node).get_node_type () != Json.NodeType.OBJECT)
                return null;

            var root_obj = ((!)search_node).get_object ();
            if (root_obj == null || !((!)root_obj).has_member ("result"))
                return null;
            var result_obj = ((!)root_obj).get_object_member ("result");
            if (result_obj == null || !((!)result_obj).has_member ("songs"))
                return null;
            var songs = ((!)result_obj).get_array_member ("songs");
            if (songs == null || ((!)songs).get_length () == 0)
                return null;

            int64 best_id = -1;
            double best_diff = 1e9;
            var len = ((!)songs).get_length ();
            for (uint i = 0; i < len; i++) {
                unowned Json.Node? sn = ((!)songs).get_element (i);
                if (sn == null || ((!)sn).get_node_type () != Json.NodeType.OBJECT)
                    continue;
                var so = ((!)sn).get_object ();
                if (so == null || !((!)so).has_member ("id"))
                    continue;
                var song_obj = (!)so;
                int64 sid = song_obj.get_int_member ("id");
                if (duration_sec > 1.0 && song_obj.has_member ("duration")) {
                    double dur_s = song_obj.get_double_member ("duration") / 1000.0;
                    double diff = Math.fabs (dur_s - duration_sec);
                    if (diff < best_diff) {
                        best_diff = diff;
                        best_id = sid;
                    }
                } else if (best_id < 0) {
                    best_id = sid;
                }
            }
            if (best_id < 0 || (duration_sec > 1.0 && best_diff > 15.0))
                return null;

            var l_url = @"https://music.163.com/api/song/lyric?id=$best_id&lv=1&yv=1";
            var lyric_node = yield http_get_json_async (l_url, cancellable);
            if (cancellable != null && ((!)cancellable).is_cancelled ())
                return null;
            if (lyric_node == null || ((!)lyric_node).get_node_type () != Json.NodeType.OBJECT)
                return null;

            var lobj = ((!)lyric_node).get_object ();
            if (lobj == null)
                return null;
            var lo = (!)lobj;
            if (lo.has_member ("yrc") && !lo.get_null_member ("yrc")) {
                var yrc_obj = lo.get_object_member ("yrc");
                if (yrc_obj != null) {
                    var yrc_str = get_json_str ((!)yrc_obj, "lyric");
                    if (yrc_str.strip ().length > 0) {
                        var parsed_yrc = parse_yrc_content (yrc_str, LyricsSource.NETEASE);
                        if (parsed_yrc != null) {
                            ((!)parsed_yrc).provider_name = "NetEase";
                            ((!)parsed_yrc).track_name = track;
                            ((!)parsed_yrc).artist_name = artist;
                            return parsed_yrc;
                        }
                    }
                }
            }
            if (lo.has_member ("lrc") && !lo.get_null_member ("lrc")) {
                var lrc_obj = lo.get_object_member ("lrc");
                if (lrc_obj != null) {
                    var lrc_str = get_json_str ((!)lrc_obj, "lyric");
                    if (lrc_str.strip ().length > 0) {
                        var parsed_lrc = parse_lrc_content (lrc_str, LyricsSource.NETEASE);
                        parsed_lrc.provider_name = "NetEase";
                        parsed_lrc.track_name = track;
                        parsed_lrc.artist_name = artist;
                        return parsed_lrc;
                    }
                }
            }
            return null;
        }

        // Provider 4: KuGou Music — synced LRC lyrics (base64 decoded)
        private async LyricsData? fetch_kugou_async (Music music, double duration_sec, Cancellable? cancellable) {
            var track = clean_search_title (music.title);
            var artist = clean_search_artist (music.artist);
            if (track.length == 0)
                return null;

            var keyword = artist.length > 0 ? @"$artist - $track" : track;
            var sb = new StringBuilder ("https://lyrics.kugou.com/search?ver=1&man=yes&client=pc&keyword=");
            sb.append (Uri.escape_string (keyword, null, true));
            if (duration_sec > 1.0) {
                sb.append_printf ("&duration=%d", (int) Math.round (duration_sec * 1000.0));
            }

            var search_node = yield http_get_json_async (sb.str, cancellable);
            if (cancellable != null && ((!)cancellable).is_cancelled ())
                return null;
            if (search_node == null || ((!)search_node).get_node_type () != Json.NodeType.OBJECT)
                return null;

            var robj = ((!)search_node).get_object ();
            if (robj == null || !((!)robj).has_member ("candidates"))
                return null;
            var cands = ((!)robj).get_array_member ("candidates");
            if (cands == null || ((!)cands).get_length () == 0)
                return null;

            string best_id = "";
            string best_key = "";
            double best_diff = 1e9;
            var len = ((!)cands).get_length ();
            for (uint i = 0; i < len; i++) {
                unowned Json.Node? cn = ((!)cands).get_element (i);
                if (cn == null || ((!)cn).get_node_type () != Json.NodeType.OBJECT)
                    continue;
                var co_opt = ((!)cn).get_object ();
                if (co_opt == null)
                    continue;
                var co = (!)co_opt;
                var id = get_json_str (co, "id");
                var key = get_json_str (co, "accesskey");
                if (id.length == 0 || key.length == 0)
                    continue;
                if (duration_sec > 1.0 && co.has_member ("duration")) {
                    double dur_s = co.get_double_member ("duration") / 1000.0;
                    double diff = Math.fabs (dur_s - duration_sec);
                    if (diff < best_diff) {
                        best_diff = diff;
                        best_id = id;
                        best_key = key;
                    }
                } else if (best_id.length == 0) {
                    best_id = id;
                    best_key = key;
                }
            }
            if (best_id.length == 0 || (duration_sec > 1.0 && best_diff > 12.0))
                return null;

            var dl_url = @"https://lyrics.kugou.com/download?ver=1&client=pc&id=$best_id&accesskey=$best_key&fmt=lrc&charset=utf8";
            var dl_node = yield http_get_json_async (dl_url, cancellable);
            if (cancellable != null && ((!)cancellable).is_cancelled ())
                return null;
            if (dl_node == null || ((!)dl_node).get_node_type () != Json.NodeType.OBJECT)
                return null;

            var dobj = ((!)dl_node).get_object ();
            if (dobj == null)
                return null;
            var content_b64 = get_json_str ((!)dobj, "content");
            if (content_b64.strip ().length == 0)
                return null;
            var decoded = Base64.decode (content_b64);
            if (decoded.length == 0)
                return null;
            var lrc_text = decode_text_bytes (decoded);
            if (lrc_text.strip ().length == 0)
                return null;

            var parsed = parse_lrc_content (lrc_text, LyricsSource.KUGOU);
            parsed.provider_name = "KuGou";
            parsed.track_name = track;
            parsed.artist_name = artist;
            return parsed;
        }

        // Provider 5: lyrics.ovh — plain lyrics last-resort fallback
        private async LyricsData? fetch_lyrics_ovh_async (Music music, Cancellable? cancellable) {
            var track = clean_search_title (music.title);
            var artist = clean_search_artist (music.artist);
            if (track.length == 0 || artist.length == 0)
                return null;

            var url = "https://api.lyrics.ovh/v1/" + Uri.escape_string (artist, null, true) + "/" + Uri.escape_string (track, null, true);
            var node = yield http_get_json_async (url, cancellable);
            if (cancellable != null && ((!)cancellable).is_cancelled ())
                return null;
            if (node == null || ((!)node).get_node_type () != Json.NodeType.OBJECT)
                return null;

            var obj = ((!)node).get_object ();
            if (obj == null)
                return null;
            var text = get_json_str ((!)obj, "lyrics").strip ();
            if (text.length == 0)
                return null;

            var d = new LyricsData ();
            d.source = LyricsSource.LYRICS_OVH;
            d.provider_name = "lyrics.ovh";
            d.raw_format = "plain";
            d.is_synced = false;
            d.is_word_synced = false;
            d.plain_text = text;
            d.track_name = track;
            d.artist_name = artist;
            return d;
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
            data.provider_name = "LRCLIB";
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
                if (c.is_word_synced) score += 2000.0;
                else if (c.is_synced) score += 1000.0;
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
            d.raw_format = "plain";
            d.is_synced = false;
            d.is_word_synced = false;
            d.is_instrumental = instrumental;
            d.plain_text = plain.strip ();
            return d;
        }
    }
}
