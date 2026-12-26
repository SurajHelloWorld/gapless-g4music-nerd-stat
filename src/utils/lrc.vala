namespace G4 {
    public class LyricWord : Object {
        public int64 begin_ms;
        public int64 end_ms;
        public uint start_byte;
        public uint end_byte;
        public LyricWord (int64 begin_ms, int64 end_ms, uint start_byte, uint end_byte) {
            this.begin_ms = begin_ms; this.end_ms = end_ms;
            this.start_byte = start_byte; this.end_byte = end_byte;
        }
        public double progress (int64 ms) {
            return ((ms - begin_ms) / (double) int64.max (1, end_ms - begin_ms)).clamp (0.0, 1.0);
        }
    }

    public class LyricLine : Object {
        public int64 time_ms;
        public string text;
        public GenericArray<LyricWord> words = new GenericArray<LyricWord> ();
        public LyricLine (int64 time_ms, string text) {
            this.time_ms = time_ms;
            this.text = text;
            if (time_ms >= 0) parse_words (text);
        }

        // A bounded internal format preserves the original begin/end timestamps.
        // Byte offsets (not character counts) match Pango's UTF-8 attribute API.
        private void parse_words (string raw) {
            try {
                var re = new Regex ("<([0-9]{1,9}),([0-9]{1,9})>(.*?)<->");
                MatchInfo mi;
                if (!re.match (raw, 0, out mi)) { parse_enhanced_lrc (raw); return; }
                var output = new StringBuilder ();
                int last = 0;
                do {
                    int a, b;
                    if (!mi.fetch_pos (0, out a, out b)) break;
                    output.append (raw.substring (last, a-last));
                    var word = mi.fetch (3) ?? "";
                    int64 begin = int64.parse (mi.fetch (1) ?? "0");
                    int64 end = int64.parse (mi.fetch (2) ?? "0");
                    var start = (uint)output.len;
                    output.append (word);
                    if (words.length < 1500 && begin >= time_ms && end > begin && end <= 86403000 && word.strip () != "")
                        words.add (new LyricWord (begin, end, start, (uint)output.len));
                    last = b;
                } while (mi.next ());
                output.append (raw.substring (last));
                text = output.str;
            } catch (Error e) {}
        }

        private void parse_enhanced_lrc (string raw) throws RegexError {
            var marks = new Regex ("<([0-9]{1,4}):([0-5]?[0-9])(?:[.:]([0-9]{1,3}))?>");
            MatchInfo mi;
            if (!marks.match (raw, 0, out mi)) return;
            var output = new StringBuilder ();
            int last = 0;
            int64 previous = -1;
            do {
                int a, b;
                if (!mi.fetch_pos (0, out a, out b)) break;
                var fraction = mi.fetch (3) ?? "";
                int64 ms = fraction == "" ? 0 : int64.parse (fraction);
                if (fraction.length == 1) ms *= 100;
                else if (fraction.length == 2) ms *= 10;
                int64 next = (int64.parse (mi.fetch (1) ?? "0") * 60 + int64.parse (mi.fetch (2) ?? "0"))*1000 + ms;
                string segment = raw.substring (last, a-last);
                uint start = (uint)output.len;
                output.append (segment);
                if (words.length < 1500 && previous >= time_ms && next > previous && next <= 86403000 && segment.strip () != "")
                    words.add (new LyricWord (previous, next, start, (uint)output.len));
                previous = next;
                last = b;
            } while (mi.next ());
            output.append (raw.substring (last));
            text = output.str;
        }

        // Follow the real word start, not fabricated sub-line timestamps.
        // Before the first word, anchor at the first word; after the last,
        // keep it in view until the next lyric activates.
        public int following_word (int64 ms) {
            int best = -1;
            int64 best_begin = -1;
            for (int i = 0; i < words.length; i++) {
                if (words[i].begin_ms <= ms && words[i].begin_ms >= best_begin) {
                    best = i;
                    best_begin = words[i].begin_ms;
                }
            }
            return best >= 0 ? best : (words.length > 0 ? 0 : -1);
        }

        // Same Pango attributes used by the actual GTK panel and the headless
        // regression test. Do not use markup derived from untrusted lyrics.
        public Pango.AttrList highlight (int64 ms) {
            var attrs = new Pango.AttrList ();
            foreach (var word in words) {
                var alpha = (uint16)(24000 + 41535 * word.progress (ms));
                var attr = Pango.attr_foreground_alpha_new (alpha);
                attr.start_index = word.start_byte;
                attr.end_index = word.end_byte;
                attrs.insert ((owned)attr);
            }
            return attrs;
        }
    }

    public class LyricsDocument : Object {
        public GenericArray<LyricLine> lines = new GenericArray<LyricLine> ();
        public bool synced = false;
        public bool word_synced = false;
        public int quality { get { return word_synced ? 3 : synced ? 2 : lines.length > 0 ? 1 : 0; } }

        public static LyricsDocument parse (string content) {
            var result = new LyricsDocument ();
            var plain = new GenericArray<string> ();
            int64 offset = 0;
            try {
                var tag = new Regex ("^\\[([0-9]{1,4}):([0-5]?[0-9])(?:[.:]([0-9]{1,3}))?\\]");
                var offset_re = new Regex ("^\\[offset:([+-]?[0-9]+)\\]$", RegexCompileFlags.CASELESS);
                foreach (var raw in content.split ("\n")) {
                    string line = raw.strip ();
                    if (line.has_prefix ("\xef\xbb\xbf"))
                        line = line.substring (3);
                    MatchInfo mi;
                    if (offset_re.match (line, 0, out mi)) {
                        offset = int64.parse ((mi.fetch (1) ?? ""), 10).clamp (-600000, 600000);
                        continue;
                    }
                    int64[] times = {};
                    while (tag.match (line, 0, out mi)) {
                        var fraction = (mi.fetch (3) ?? "");
                        int64 ms = fraction.length == 0 ? 0 : int64.parse (fraction, 10);
                        if (fraction.length == 1) ms *= 100;
                        else if (fraction.length == 2) ms *= 10;
                        times += (int64.parse ((mi.fetch (1) ?? ""), 10) * 60 + int64.parse ((mi.fetch (2) ?? ""), 10)) * 1000 + ms;
                        string matched = mi.fetch (0) ?? "";
                        line = line.substring (matched.length);
                    }
                    if (times.length > 0) {
                        foreach (var time in times)
                            if (result.lines.length < 5000)
                                result.lines.add (new LyricLine (time, line.strip ()));
                    } else if (line.length > 0 && !(line.has_prefix ("[") && line.has_suffix ("]")) && plain.length < 5000)
                        plain.add (line);
                }
            } catch (RegexError e) { warning ("%s", e.message); }
            if (result.lines.length > 0) {
                result.synced = true;
                for (uint i = 0; i < result.lines.length; i++) {
                    var lyric = result.lines[i];
                    lyric.time_ms = int64.max (0, lyric.time_ms + offset);
                    foreach (var word in lyric.words) {
                        word.begin_ms = int64.max (0, word.begin_ms + offset);
                        word.end_ms = int64.max (word.begin_ms+1, word.end_ms + offset);
                    }
                    if (lyric.words.length > 0) result.word_synced = true;
                }
                result.lines.sort ((a,b) => a.time_ms < b.time_ms ? -1 : (a.time_ms > b.time_ms ? 1 : 0));
            } else {
                for (uint i=0; i<plain.length; i++)
                    result.lines.add (new LyricLine (-1, plain[i]));
            }
            return result;
        }

        public int active_at (int64 pos_ms) {
            if (!synced) return -1;
            int lo = 0, hi = (int)lines.length;
            while (lo < hi) {
                int mid = lo + (hi-lo)/2;
                if (lines[mid].time_ms <= pos_ms) lo = mid+1;
                else hi = mid;
            }
            return lo-1;
        }
    }
}
