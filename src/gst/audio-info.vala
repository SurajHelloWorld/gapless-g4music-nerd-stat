namespace G4 {

    public enum CompressionType {
        UNKNOWN = 0,
        LOSSLESS = 1,
        LOSSY = 2
    }

    public enum BitrateMode {
        UNKNOWN = 0,
        CBR = 1,
        VBR = 2
    }

    public class AudioInfo : Object {
        public string uri = "";
        public string filename = "";
        public string location = "";
        public string extension = "";
        public string container_format = "";
        public string codec = "";
        public string display_codec = "";
        public string codec_profile = "";
        public CompressionType compression = CompressionType.UNKNOWN;
        public uint sample_rate = 0;
        public uint input_sample_rate = 0;
        public uint bit_depth = 0;
        public double bitrate_bps = 0;
        public bool bitrate_approx = false;
        public BitrateMode bitrate_mode = BitrateMode.UNKNOWN;
        public uint channels = 0;
        public string channel_layout = "";
        public uint64 file_size = 0;
        public double duration_sec = 0;
        public uint64 total_samples = 0;
        public string encoder = "";
        public string encoded_by = "";
        public string flac_md5 = "";
        public string replay_gain_track = "";
        public string replay_gain_album = "";
        public string replay_gain_track_peak = "";
        public string replay_gain_album_peak = "";
        public string replay_gain_ref = "";
        public string r128_track_gain = "";
        public string r128_album_gain = "";
        public bool parsed_from_file = false;
        public uint64 audio_data_offset = 0;
        public uint64 audio_data_size = 0;

        public string format_primary_line () {
            var parts = new GenericArray<string> (4);
            var codec_text = display_codec.length > 0 ? display_codec : codec;
            if (codec_text.length > 0)
                parts.add (codec_text);

            if (compression == CompressionType.LOSSLESS) {
                if (bit_depth > 0)
                    parts.add (@"$(bit_depth)-bit");
                if (sample_rate > 0)
                    parts.add (format_sample_rate (sample_rate));
                parts.add (_("Lossless"));
            } else {
                if (bitrate_bps > 0)
                    parts.add (format_bitrate_kbps (bitrate_bps, bitrate_approx));
                if (sample_rate > 0)
                    parts.add (format_sample_rate (sample_rate));
                if (compression == CompressionType.LOSSY)
                    parts.add (_("Lossy"));
            }
            return join_parts (parts, "  \xc2\xb7  ");
        }

        public string format_secondary_line () {
            var parts = new GenericArray<string> (3);
            if (compression == CompressionType.LOSSLESS) {
                if (bitrate_bps > 0)
                    parts.add (format_bitrate_kbps (bitrate_bps, bitrate_approx));
            } else {
                if (bitrate_mode == BitrateMode.CBR)
                    parts.add ("CBR");
                else if (bitrate_mode == BitrateMode.VBR)
                    parts.add ("VBR");
            }

            var ch = format_channels_short (channels);
            if (ch.length > 0)
                parts.add (ch);

            if (file_size > 0)
                parts.add (format_size (file_size));

            return join_parts (parts, "  \xc2\xb7  ");
        }

        public bool has_display_text () {
            return format_primary_line ().length > 0 || format_secondary_line ().length > 0;
        }

        public string format_replay_gain_summary () {
            var lines = new GenericArray<string> (2);
            if (replay_gain_track.length > 0) {
                var s = replay_gain_track;
                if (replay_gain_track_peak.length > 0)
                    s += @" (peak $(replay_gain_track_peak))";
                lines.add (@"Track: $s");
            } else if (r128_track_gain.length > 0) {
                lines.add (@"Track (R128): $(r128_track_gain)");
            }
            if (replay_gain_album.length > 0) {
                var s = replay_gain_album;
                if (replay_gain_album_peak.length > 0)
                    s += @" (peak $(replay_gain_album_peak))";
                lines.add (@"Album: $s");
            } else if (r128_album_gain.length > 0) {
                lines.add (@"Album (R128): $(r128_album_gain)");
            }
            if (replay_gain_ref.length > 0 && lines.length > 0) {
                lines.add (@"Ref: $(replay_gain_ref)");
            }
            return join_parts (lines, "\n");
        }

        public void merge_tags (Gst.TagList tags) {
            unowned string? s = null;
            if (encoder.length == 0 && tags.peek_string_index (Gst.Tags.ENCODER, 0, out s) && s != null) {
                var val = ((!)s).strip ();
                if (val.length > 0)
                    encoder = val;
            }
            if (encoded_by.length == 0 && tags.peek_string_index (Gst.Tags.ENCODED_BY, 0, out s) && s != null) {
                var val = ((!)s).strip ();
                if (val.length > 0)
                    encoded_by = val;
            }

            double d = 0;
            if (replay_gain_track.length == 0 && tags.get_double (Gst.Tags.TRACK_GAIN, out d))
                replay_gain_track = format_db (d);
            if (replay_gain_track_peak.length == 0 && tags.get_double (Gst.Tags.TRACK_PEAK, out d))
                replay_gain_track_peak = format_decimal (d, 6);
            if (replay_gain_album.length == 0 && tags.get_double (Gst.Tags.ALBUM_GAIN, out d))
                replay_gain_album = format_db (d);
            if (replay_gain_album_peak.length == 0 && tags.get_double (Gst.Tags.ALBUM_PEAK, out d))
                replay_gain_album_peak = format_decimal (d, 6);
            if (replay_gain_ref.length == 0 && tags.get_double (Gst.Tags.REFERENCE_LEVEL, out d))
                replay_gain_ref = format_db (d);

            // Parse R128 or REPLAYGAIN from EXTENDED_COMMENT if not already set
            var ec_count = tags.get_tag_size (Gst.Tags.EXTENDED_COMMENT);
            for (var i = 0; i < ec_count; i++) {
                unowned string? ec = null;
                if (tags.peek_string_index (Gst.Tags.EXTENDED_COMMENT, i, out ec) && ec != null) {
                    var str = (!)ec;
                    var eq = str.index_of_char ('=');
                    if (eq <= 0)
                        continue;
                    var key = str.substring (0, eq).ascii_up ();
                    var val = str.substring (eq + 1).strip ();
                    if (val.length == 0)
                        continue;
                    if (key == "R128_TRACK_GAIN" && r128_track_gain.length == 0) {
                        int64 q = 0;
                        if (int64.try_parse (val, out q, null, 10))
                            r128_track_gain = format_db ((double) q / 256.0);
                    } else if (key == "R128_ALBUM_GAIN" && r128_album_gain.length == 0) {
                        int64 q = 0;
                        if (int64.try_parse (val, out q, null, 10))
                            r128_album_gain = format_db ((double) q / 256.0);
                    } else if (key == "REPLAYGAIN_TRACK_GAIN" && replay_gain_track.length == 0) {
                        replay_gain_track = val;
                    } else if (key == "REPLAYGAIN_ALBUM_GAIN" && replay_gain_album.length == 0) {
                        replay_gain_album = val;
                    } else if (key == "REPLAYGAIN_TRACK_PEAK" && replay_gain_track_peak.length == 0) {
                        replay_gain_track_peak = val;
                    } else if (key == "REPLAYGAIN_ALBUM_PEAK" && replay_gain_album_peak.length == 0) {
                        replay_gain_album_peak = val;
                    } else if (key == "ENCODER_OPTIONS" && codec == "Opus" && bitrate_mode == BitrateMode.UNKNOWN) {
                        var low = val.ascii_down ();
                        if (low.contains ("--hard-cbr") || low.contains ("--cbr"))
                            bitrate_mode = BitrateMode.CBR;
                        else if (low.contains ("--vbr"))
                            bitrate_mode = BitrateMode.VBR;
                    } else if ((key == "ENCODER" || key == "ENCODED_BY") && encoder.length == 0) {
                        encoder = val;
                    }
                }
            }

            // Fallback bitrate only if not already extracted from source headers/stream
            if (bitrate_bps <= 0) {
                uint br = 0;
                if (tags.get_uint (Gst.Tags.BITRATE, out br) && br > 0) {
                    bitrate_bps = (double) br;
                    bitrate_approx = false;
                } else if (tags.get_uint (Gst.Tags.NOMINAL_BITRATE, out br) && br > 0) {
                    bitrate_bps = (double) br;
                    bitrate_approx = true;
                }
            }
        }

        public bool update_duration_fallback (double dur_sec) {
            if (dur_sec <= 0)
                return false;
            var changed = false;
            if (duration_sec <= 0) {
                duration_sec = dur_sec;
                changed = true;
            }
            if (bitrate_bps <= 0 && duration_sec > 0) {
                if (audio_data_size > 0) {
                    bitrate_bps = (double) audio_data_size * 8.0 / duration_sec;
                    bitrate_approx = false;
                    changed = true;
                } else if (file_size > 0) {
                    var payload = file_size > audio_data_offset ? file_size - audio_data_offset : file_size;
                    bitrate_bps = (double) payload * 8.0 / duration_sec;
                    bitrate_approx = true;
                    changed = true;
                }
            }
            return changed;
        }
    }

    public static AudioInfo? parse_audio_info (string uri, Gst.TagList? existing_tags = null, double known_duration_sec = 0) {
        if (uri.length == 0)
            return null;

        var file = File.new_for_uri (uri);
        var info = new AudioInfo ();
        info.uri = uri;
        info.filename = file.get_basename () ?? "";
        info.location = file.get_path () ?? file.get_parse_name ();
        if (known_duration_sec > 0)
            info.duration_sec = known_duration_sec;

        var dot = info.filename.last_index_of_char ('.');
        if (dot > 0 && dot < info.filename.length - 1) {
            info.extension = info.filename.substring (dot + 1).ascii_up ();
        }

        try {
            var finfo = file.query_info (
                FileAttribute.STANDARD_SIZE + "," + FileAttribute.STANDARD_CONTENT_TYPE,
                FileQueryInfoFlags.NONE
            );
            var sz = finfo.get_size ();
            if (sz > 0)
                info.file_size = (uint64) sz;
        } catch (Error e) {
        }

        if (existing_tags != null) {
            info.merge_tags ((!)existing_tags);
        }

        if (file.is_native ()) {
            parse_audio_file_headers (file, info);
        }

        // If header parsing didn't find core properties, fall back to GStreamer demux/parse caps (no decoding)
        if (info.codec.length == 0 || info.sample_rate == 0 || info.channels == 0) {
            parse_audio_gst_demux_info (file, info);
        }

        // Final duration-based bitrate estimate if still missing
        if (info.bitrate_bps <= 0 && info.duration_sec > 0 && info.file_size > 0) {
            if (info.audio_data_size > 0) {
                info.bitrate_bps = (double) info.audio_data_size * 8.0 / info.duration_sec;
                info.bitrate_approx = false;
            } else {
                var payload = info.file_size > info.audio_data_offset ? info.file_size - info.audio_data_offset : info.file_size;
                info.bitrate_bps = (double) payload * 8.0 / info.duration_sec;
                info.bitrate_approx = true;
            }
        }

        // Never leave bogus bit depth on lossy formats
        if (info.compression == CompressionType.LOSSY) {
            info.bit_depth = 0;
        }

        return info.has_display_text () || info.file_size > 0 ? (AudioInfo?) info : null;
    }

    private static inline uint16 read_uint16_le (uint8[] data, uint pos = 0) {
        return (uint16) (data[pos] | ((uint16) data[pos + 1] << 8));
    }

    private static inline uint16 read_uint16_be (uint8[] data, uint pos = 0) {
        return (uint16) (((uint16) data[pos] << 8) | data[pos + 1]);
    }

    private static inline uint32 read_uint24_be (uint8[] data, uint pos = 0) {
        return ((uint32) data[pos] << 16) | ((uint32) data[pos + 1] << 8) | data[pos + 2];
    }

    private static inline uint64 read_uint64_le (uint8[] data, uint pos = 0) {
        return (uint64) read_uint32_le (data, pos) | ((uint64) read_uint32_le (data, pos + 4) << 32);
    }

    private static inline uint64 read_uint64_be (uint8[] data, uint pos = 0) {
        return ((uint64) read_uint32_be (data, pos) << 32) | (uint64) read_uint32_be (data, pos + 4);
    }

    private static double read_ieee_extended_be (uint8[] data, uint pos) {
        int expon = (((int) data[pos] & 0x7F) << 8) | (int) data[pos + 1];
        uint32 hi = read_uint32_be (data, pos + 2);
        uint32 lo = read_uint32_be (data, pos + 6);
        if (expon == 0 && hi == 0 && lo == 0)
            return 0;
        if (expon == 0x7FFF)
            return 0;
        expon -= 16383;
        double f = Math.ldexp ((double) hi, expon - 31) + Math.ldexp ((double) lo, expon - 63);
        return (data[pos] & 0x80) != 0 ? -f : f;
    }

    private static void parse_audio_file_headers (File file, AudioInfo info) {
        FileInputStream? fis = null;
        try {
            fis = file.read ();
        } catch (Error e) {
            return;
        }

        var stream = new BufferedInputStream ((!)fis);
        var head = new uint8[16];
        int64 content_start = 0;

        // Skip leading ID3v2 / APEv2 tags while collecting any embedded tags
        while (true) {
            try {
                read_full (stream, head);
                if (Memory.cmp (head, "ID3", 3) == 0) {
                    var buf = Gst.Buffer.new_wrapped_full (0, head, 0, head.length, null);
                    var size = Gst.Tag.get_id3v2_tag_size (buf);
                    if (size <= head.length)
                        break;
                    if (size <= 0x2000000) { // up to 32 MB
                        var data = new_uint8_array (size);
                        Memory.copy (data, head, head.length);
                        read_full (stream, data[head.length:]);
                        var buf2 = Gst.Buffer.new_wrapped_full (0, data, 0, data.length, null);
                        Gst.TagList? tags2 = Gst.Tag.List.from_id3v2_tag (buf2);
                        if (tags2 != null)
                            info.merge_tags ((!)tags2);
                    } else {
                        seek_full (stream, (int64) size - head.length);
                    }
                    content_start += (int64) size;
                } else if (Memory.cmp (head, "APETAGEX", 8) == 0) {
                    var size = read_uint32_le (head, 12) + 32;
                    if (size <= head.length)
                        break;
                    if (size <= 0x1000000) {
                        var data = new_uint8_array (size);
                        Memory.copy (data, head, head.length);
                        read_full (stream, data[head.length:]);
                        Gst.TagList? tags2 = GstExt.ape_demux_parse_tags (data);
                        if (tags2 != null)
                            info.merge_tags ((!)tags2);
                    } else {
                        seek_full (stream, (int64) size - head.length);
                    }
                    content_start += (int64) size;
                } else {
                    seek_full (stream, -head.length);
                    break;
                }
            } catch (Error e) {
                return;
            }
        }

        info.audio_data_offset = (uint64) content_start;

        try {
            if (Memory.cmp (head, "fLaC", 4) == 0) {
                parse_flac_info (stream, content_start, info);
            } else if ((Memory.cmp (head, "RIFF", 4) == 0 || Memory.cmp (head, "RF64", 4) == 0)
                    && Memory.cmp ((uint8*) head + 8, "WAVE", 4) == 0) {
                parse_wav_info (stream, info);
            } else if (Memory.cmp (head, "FORM", 4) == 0
                    && (Memory.cmp ((uint8*) head + 8, "AIFF", 4) == 0 || Memory.cmp ((uint8*) head + 8, "AIFC", 4) == 0)) {
                parse_aiff_info (stream, info);
            } else if (Memory.cmp (head, "OggS", 4) == 0) {
                parse_ogg_info (stream, content_start, info);
            } else if (Memory.cmp ((uint8*) head + 4, "ftyp", 4) == 0) {
                parse_mp4_info (stream, info);
            } else if (Memory.cmp (head, "MAC ", 4) == 0) {
                parse_ape_info (stream, info);
            } else if (Memory.cmp (head, "wvpk", 4) == 0) {
                parse_wavpack_info (stream, info);
            } else if (Memory.cmp (head, "DSD ", 4) == 0) {
                parse_dsf_info (stream, info);
            } else if (Memory.cmp (head, "FRM8", 4) == 0 && Memory.cmp ((uint8*) head + 12, "DSD ", 4) == 0) {
                parse_dff_info (stream, info);
            } else if (head[0] == 0xFF && (head[1] & 0xF6) == 0xF0 && info.extension == "AAC") {
                parse_adts_aac_info (stream, content_start, info);
            } else if (head[0] == 0xFF && (head[1] & 0xE0) == 0xE0) {
                if (head[1] != 0 && (head[1] & 0xF6) == 0xF0 && info.extension != "MP3" && info.extension != "MP2" && info.extension != "MP1") {
                    parse_adts_aac_info (stream, content_start, info);
                } else {
                    parse_mpeg_audio_info (stream, content_start, info);
                }
            } else if (info.extension == "MP3" || info.extension == "MP2" || info.extension == "MP1") {
                parse_mpeg_audio_info (stream, content_start, info);
            } else if (info.extension == "AAC") {
                parse_adts_aac_info (stream, content_start, info);
            }
        } catch (Error e) {
        }

        // Parse trailing APEv2/ID3v1 tags if we still lack ReplayGain/encoder info
        if (info.replay_gain_track.length == 0 && info.encoder.length == 0 && info.file_size > 128) {
            try {
                var end_tags = parse_end_tags (stream);
                if (end_tags != null)
                    info.merge_tags ((!)end_tags);
            } catch (Error e) {
            }
        }
    }

    private static void parse_flac_info (BufferedInputStream stream, int64 start_offset, AudioInfo info) throws Error {
        var magic = new uint8[4];
        read_full (stream, magic);
        if (Memory.cmp (magic, "fLaC", 4) != 0)
            return;

        info.container_format = "FLAC";
        info.codec = "FLAC";
        info.display_codec = "FLAC";
        info.compression = CompressionType.LOSSLESS;
        info.bitrate_mode = BitrateMode.VBR;
        info.parsed_from_file = true;

        int64 pos = start_offset + 4;
        var block_head = new uint8[4];
        bool is_last = false;
        while (!is_last) {
            read_full (stream, block_head);
            is_last = (block_head[0] & 0x80) != 0;
            var block_type = block_head[0] & 0x7F;
            var size = read_uint24_be (block_head, 1);
            pos += 4;

            if (block_type == 0 && size >= 34) {
                var data = new uint8[34];
                read_full (stream, data);
                if (size > 34)
                    seek_full (stream, (int64) size - 34);
                parse_flac_streaminfo (data, info);
            } else if (block_type == 4 && size > 0 && size <= 0x1000000) {
                var data = new_uint8_array (size + 4);
                read_full (stream, data[4:]);
                var hdr = new uint8[4];
                hdr[0] = (uint8) (block_head[0] & 0x7F);
                hdr[1] = block_head[1];
                hdr[2] = block_head[2];
                hdr[3] = block_head[3];
                Memory.copy (data, hdr, 4);
                parse_vorbis_vendor (data[4:], info);
                Gst.TagList? tags = Gst.Tag.List.from_vorbiscomment (data, hdr, null);
                if (tags != null)
                    info.merge_tags ((!)tags);
            } else {
                seek_full (stream, size);
            }
            pos += size;
        }

        info.audio_data_offset = (uint64) pos;
        if (info.file_size > (uint64) pos) {
            var audio_bytes = info.file_size - (uint64) pos;
            info.audio_data_size = audio_bytes;
            if (info.duration_sec > 0) {
                info.bitrate_bps = (double) audio_bytes * 8.0 / info.duration_sec;
                info.bitrate_approx = false;
            }
        }
    }

    private static void parse_flac_streaminfo (uint8[] data, AudioInfo info) {
        uint64 packed = read_uint64_be (data, 10);
        info.sample_rate = (uint) (packed >> 44);
        info.channels = (uint) (((packed >> 41) & 0x07) + 1);
        info.bit_depth = (uint) (((packed >> 36) & 0x1F) + 1);
        info.total_samples = packed & 0xFFFFFFFFFULL;
        if (info.sample_rate > 0 && info.total_samples > 0) {
            info.duration_sec = (double) info.total_samples / (double) info.sample_rate;
        }

        bool md5_nonzero = false;
        var sb = new StringBuilder.sized (32);
        for (var i = 0; i < 16; i++) {
            uint8 b = data[18 + i];
            if (b != 0)
                md5_nonzero = true;
            sb.append_printf ("%02x", b);
        }
        if (md5_nonzero) {
            info.flac_md5 = sb.str;
        }
    }

    private static void parse_vorbis_vendor (uint8[] payload, AudioInfo info) {
        if (payload.length < 4)
            return;
        var vendor_len = read_uint32_le (payload, 0);
        if (vendor_len > 0 && vendor_len <= payload.length - 4 && vendor_len < 1024) {
            var vendor = strndup ((char*) payload + 4, vendor_len).strip ();
            if (vendor.length > 0 && vendor.validate ())
                info.encoder = vendor;
        }
    }

    private static void parse_wav_info (BufferedInputStream stream, AudioInfo info) throws Error {
        var riff = new uint8[12];
        read_full (stream, riff);
        bool is_rf64 = Memory.cmp (riff, "RF64", 4) == 0;
        info.container_format = is_rf64 ? "WAV (RF64)" : "WAV (RIFF)";
        info.parsed_from_file = true;

        var chunk_hdr = new uint8[8];
        uint32 byte_rate = 0;
        uint32 block_align = 0;
        uint64 rf64_data_size = 0;
        uint64 rf64_samples = 0;
        uint64 fact_samples = 0;
        bool has_data = false;
        bool has_fmt = false;

        int chunks = 0;
        while (chunks++ < 64) {
            try {
                read_full (stream, chunk_hdr);
            } catch (Error e) {
                break;
            }
            var chunk_size = read_uint32_le (chunk_hdr, 4);
            var padded = (int64) chunk_size + (chunk_size & 1);

            if (Memory.cmp (chunk_hdr, "ds64", 4) == 0 && chunk_size >= 24) {
                var ds = new uint8[24];
                read_full (stream, ds);
                rf64_data_size = read_uint64_le (ds, 8);
                rf64_samples = read_uint64_le (ds, 16);
                if (padded > 24)
                    seek_full (stream, padded - 24);
            } else if (Memory.cmp (chunk_hdr, "fmt ", 4) == 0 && chunk_size >= 16) {
                var read_len = uint.min (chunk_size, 64);
                var fmt = new uint8[read_len];
                read_full (stream, fmt);
                if (padded > read_len)
                    seek_full (stream, padded - read_len);

                var fmt_tag = read_uint16_le (fmt, 0);
                info.channels = read_uint16_le (fmt, 2);
                info.sample_rate = read_uint32_le (fmt, 4);
                byte_rate = read_uint32_le (fmt, 8);
                block_align = read_uint16_le (fmt, 12);
                var bits = read_uint16_le (fmt, 14);

                if (fmt_tag == 0xFFFE && read_len >= 40) {
                    var valid_bits = read_uint16_le (fmt, 18);
                    var ch_mask = read_uint32_le (fmt, 20);
                    var sub_tag = read_uint32_le (fmt, 24);
                    if (ch_mask != 0)
                        info.channel_layout = format_wave_channel_mask (ch_mask);
                    if (valid_bits > 0 && valid_bits <= bits)
                        bits = valid_bits;
                    fmt_tag = (uint16) sub_tag;
                }

                switch (fmt_tag) {
                    case 0x0001:
                        info.codec = "PCM";
                        info.display_codec = "WAV";
                        info.codec_profile = "Uncompressed PCM";
                        info.compression = CompressionType.LOSSLESS;
                        info.bit_depth = bits;
                        info.bitrate_mode = BitrateMode.CBR;
                        break;
                    case 0x0003:
                        info.codec = "PCM (IEEE Float)";
                        info.display_codec = "WAV";
                        info.codec_profile = "IEEE Float PCM";
                        info.compression = CompressionType.LOSSLESS;
                        info.bit_depth = bits;
                        info.bitrate_mode = BitrateMode.CBR;
                        break;
                    case 0x0006:
                        info.codec = "A-law";
                        info.display_codec = "A-law";
                        info.compression = CompressionType.LOSSY;
                        info.bitrate_mode = BitrateMode.CBR;
                        break;
                    case 0x0007:
                        info.codec = "μ-law";
                        info.display_codec = "μ-law";
                        info.compression = CompressionType.LOSSY;
                        info.bitrate_mode = BitrateMode.CBR;
                        break;
                    case 0x0011:
                        info.codec = "IMA ADPCM";
                        info.display_codec = "ADPCM";
                        info.compression = CompressionType.LOSSY;
                        break;
                    case 0x0055:
                        info.codec = "MP3";
                        info.display_codec = "MP3";
                        info.compression = CompressionType.LOSSY;
                        break;
                    default:
                        info.codec = @"WAV (0x$(fmt_tag.to_string ("%04X")))";
                        info.display_codec = "WAV";
                        break;
                }
                has_fmt = true;
            } else if (Memory.cmp (chunk_hdr, "fact", 4) == 0 && chunk_size >= 4) {
                var f = new uint8[4];
                read_full (stream, f);
                fact_samples = read_uint32_le (f, 0);
                if (padded > 4)
                    seek_full (stream, padded - 4);
            } else if (Memory.cmp (chunk_hdr, "data", 4) == 0) {
                info.audio_data_size = (is_rf64 && chunk_size == 0xFFFFFFFFU && rf64_data_size > 0)
                    ? rf64_data_size : (uint64) chunk_size;
                has_data = true;
                if (padded > 0) {
                    try {
                        seek_full (stream, (int64) (info.audio_data_size + (info.audio_data_size & 1)));
                    } catch (Error e) {
                        break;
                    }
                }
            } else if (Memory.cmp (chunk_hdr, "LIST", 4) == 0 && chunk_size >= 4 && chunk_size <= 0x100000) {
                var list_data = new_uint8_array (chunk_size);
                read_full (stream, list_data);
                if ((chunk_size & 1) != 0)
                    seek_full (stream, 1);
                if (Memory.cmp (list_data, "INFO", 4) == 0) {
                    parse_wav_list_info (list_data, info);
                }
            } else {
                if (padded > 0) {
                    try {
                        seek_full (stream, padded);
                    } catch (Error e) {
                        break;
                    }
                }
            }
            if (has_fmt && has_data && info.encoder.length > 0)
                break;
        }

        if (byte_rate > 0) {
            info.bitrate_bps = (double) byte_rate * 8.0;
            info.bitrate_approx = false;
            if (info.audio_data_size > 0)
                info.duration_sec = (double) info.audio_data_size / (double) byte_rate;
        }
        if (rf64_samples > 0) {
            info.total_samples = rf64_samples;
        } else if (fact_samples > 0) {
            info.total_samples = fact_samples;
        } else if (info.compression == CompressionType.LOSSLESS && block_align > 0 && info.audio_data_size > 0) {
            info.total_samples = info.audio_data_size / block_align;
        }
        if (info.duration_sec <= 0 && info.total_samples > 0 && info.sample_rate > 0) {
            info.duration_sec = (double) info.total_samples / (double) info.sample_rate;
        }
    }

    private static void parse_wav_list_info (uint8[] data, AudioInfo info) {
        uint pos = 4;
        while (pos + 8 <= data.length) {
            var sz = read_uint32_le (data, pos + 4);
            pos += 8;
            if (pos + sz > data.length)
                break;
            if (Memory.cmp ((uint8*) data + pos - 8, "ISFT", 4) == 0 && sz > 0 && info.encoder.length == 0) {
                var s = strndup ((char*) data + pos, sz).strip ();
                if (s.length > 0 && s.validate ())
                    info.encoder = s;
            }
            pos += sz + (sz & 1);
        }
    }

    private static void parse_aiff_info (BufferedInputStream stream, AudioInfo info) throws Error {
        var hdr = new uint8[12];
        read_full (stream, hdr);
        bool is_aifc = Memory.cmp ((uint8*) hdr + 8, "AIFC", 4) == 0;
        info.container_format = is_aifc ? "AIFF-C" : "AIFF";
        info.parsed_from_file = true;

        var ch_hdr = new uint8[8];
        int chunks = 0;
        bool has_comm = false;
        while (chunks++ < 32) {
            try {
                read_full (stream, ch_hdr);
            } catch (Error e) {
                break;
            }
            var sz = read_uint32_be (ch_hdr, 4);
            var padded = (int64) sz + (sz & 1);
            if (Memory.cmp (ch_hdr, "COMM", 4) == 0 && sz >= 18) {
                var read_len = uint.min (sz, 64);
                var data = new uint8[read_len];
                read_full (stream, data);
                if (padded > read_len)
                    seek_full (stream, padded - read_len);

                info.channels = read_uint16_be (data, 0);
                info.total_samples = read_uint32_be (data, 2);
                var bits = read_uint16_be (data, 6);
                var sr = read_ieee_extended_be (data, 8);
                if (sr > 0)
                    info.sample_rate = (uint) (sr + 0.5);

                if (is_aifc && read_len >= 22) {
                    var comp = (uint8*) data + 18;
                    if (Memory.cmp (comp, "NONE", 4) == 0 || Memory.cmp (comp, "sowt", 4) == 0 || Memory.cmp (comp, "twos", 4) == 0) {
                        info.codec = "PCM";
                        info.display_codec = "AIFF";
                        info.codec_profile = Memory.cmp (comp, "sowt", 4) == 0 ? "PCM (Little-Endian)" : "PCM (Big-Endian)";
                        info.compression = CompressionType.LOSSLESS;
                        info.bit_depth = bits;
                        info.bitrate_mode = BitrateMode.CBR;
                    } else if (Memory.cmp (comp, "fl32", 4) == 0 || Memory.cmp (comp, "FL32", 4) == 0) {
                        info.codec = "PCM (IEEE Float)";
                        info.display_codec = "AIFF";
                        info.codec_profile = "32-bit Float PCM";
                        info.compression = CompressionType.LOSSLESS;
                        info.bit_depth = 32;
                        info.bitrate_mode = BitrateMode.CBR;
                    } else if (Memory.cmp (comp, "fl64", 4) == 0 || Memory.cmp (comp, "FL64", 4) == 0) {
                        info.codec = "PCM (IEEE Float)";
                        info.display_codec = "AIFF";
                        info.codec_profile = "64-bit Float PCM";
                        info.compression = CompressionType.LOSSLESS;
                        info.bit_depth = 64;
                        info.bitrate_mode = BitrateMode.CBR;
                    } else if (Memory.cmp (comp, "alaw", 4) == 0 || Memory.cmp (comp, "ALAW", 4) == 0) {
                        info.codec = "A-law";
                        info.display_codec = "A-law";
                        info.compression = CompressionType.LOSSY;
                        info.bitrate_mode = BitrateMode.CBR;
                    } else if (Memory.cmp (comp, "ulaw", 4) == 0 || Memory.cmp (comp, "ULAW", 4) == 0) {
                        info.codec = "μ-law";
                        info.display_codec = "μ-law";
                        info.compression = CompressionType.LOSSY;
                        info.bitrate_mode = BitrateMode.CBR;
                    } else {
                        info.codec = strndup ((char*) comp, 4).strip ();
                        info.display_codec = "AIFF-C";
                    }
                } else {
                    info.codec = "PCM";
                    info.display_codec = "AIFF";
                    info.codec_profile = "Uncompressed PCM";
                    info.compression = CompressionType.LOSSLESS;
                    info.bit_depth = bits;
                    info.bitrate_mode = BitrateMode.CBR;
                }
                has_comm = true;
            } else if (Memory.cmp (ch_hdr, "SSND", 4) == 0 && sz > 8) {
                info.audio_data_size = sz - 8;
                break;
            } else {
                seek_full (stream, padded);
            }
        }
        if (has_comm && info.sample_rate > 0 && info.total_samples > 0) {
            info.duration_sec = (double) info.total_samples / (double) info.sample_rate;
            if (info.compression == CompressionType.LOSSLESS && info.bit_depth > 0 && info.channels > 0) {
                info.bitrate_bps = (double) info.sample_rate * info.channels * info.bit_depth;
                info.bitrate_approx = false;
            }
        }
    }

    private static void parse_ogg_info (BufferedInputStream stream, int64 start_offset, AudioInfo info) throws Error {
        info.container_format = "Ogg";
        info.parsed_from_file = true;

        var page_head = new uint8[27];
        var mos = new MemoryOutputStream (null);
        int64 pos = start_offset;
        uint16 opus_pre_skip = 0;
        bool is_opus = false;
        bool is_vorbis = false;
        bool is_flac = false;
        int packets_read = 0;
        int64 audio_start = start_offset;

        while (packets_read < 4) {
            read_full (stream, page_head);
            if (Memory.cmp (page_head, "OggS", 4) != 0)
                break;
            uint seg_count = page_head[26];
            pos += 27;
            uint page_size = 0;
            bool last_page = seg_count == 0;
            if (seg_count > 0) {
                var segments = new uint8[seg_count];
                read_full (stream, segments);
                pos += seg_count;
                for (var i = 0; i < seg_count; i++)
                    page_size += segments[i];
                var body = new_uint8_array (page_size);
                read_full (stream, body);
                pos += page_size;
                mos.write (body);
                last_page = segments[seg_count - 1] != 255;
            }

            if (last_page && mos.get_data_size () > 0) {
                var size = mos.get_data_size ();
                var data = mos.get_data ()[0:size];
                packets_read++;

                if (packets_read == 1) {
                    if (size >= 19 && Memory.cmp (data, "OpusHead", 8) == 0) {
                        is_opus = true;
                        info.codec = "Opus";
                        info.display_codec = "Opus";
                        info.compression = CompressionType.LOSSY;
                        info.channels = data[9];
                        opus_pre_skip = read_uint16_le (data, 10);
                        info.input_sample_rate = read_uint32_le (data, 12);
                        info.sample_rate = 48000;
                        info.bit_depth = 0;
                        if (data[18] == 1 && size >= 21 + info.channels) {
                            info.channel_layout = format_vorbis_channel_layout (info.channels);
                        }
                    } else if (size >= 28 && Memory.cmp (data, "\x01vorbis", 7) == 0) {
                        is_vorbis = true;
                        info.codec = "Vorbis";
                        info.display_codec = "Vorbis";
                        info.compression = CompressionType.LOSSY;
                        info.channels = data[11];
                        info.sample_rate = read_uint32_le (data, 12);
                        var br_max = (int32) read_uint32_le (data, 16);
                        var br_nom = (int32) read_uint32_le (data, 20);
                        var br_min = (int32) read_uint32_le (data, 24);
                        if (br_min > 0 && br_max > 0 && br_min == br_max) {
                            info.bitrate_mode = BitrateMode.CBR;
                            info.bitrate_bps = (double) br_min;
                            info.bitrate_approx = false;
                        } else if (br_nom > 0) {
                            info.bitrate_mode = BitrateMode.VBR;
                            info.bitrate_bps = (double) br_nom;
                            info.bitrate_approx = true;
                        }
                        info.bit_depth = 0;
                        info.channel_layout = format_vorbis_channel_layout (info.channels);
                    } else if (size >= 51 && data[0] == 0x7F && Memory.cmp ((uint8*) data + 1, "FLAC", 4) == 0) {
                        is_flac = true;
                        info.codec = "FLAC";
                        info.display_codec = "FLAC";
                        info.compression = CompressionType.LOSSLESS;
                        info.bitrate_mode = BitrateMode.VBR;
                        parse_flac_streaminfo (data[17:51], info);
                    } else {
                        break;
                    }
                } else {
                    if (is_opus && size > 8 && Memory.cmp (data, "OpusTags", 8) == 0) {
                        parse_vorbis_vendor (data[8:], info);
                        Gst.TagList? tags = Gst.Tag.List.from_vorbiscomment (data, "OpusTags".data, null);
                        if (tags != null)
                            info.merge_tags ((!)tags);
                        audio_start = pos;
                        break;
                    } else if (is_vorbis && size > 7 && Memory.cmp (data, "\x03vorbis", 7) == 0) {
                        parse_vorbis_vendor (data[7:], info);
                        Gst.TagList? tags = Gst.Tag.List.from_vorbiscomment (data, "\x03vorbis".data, null);
                        if (tags != null)
                            info.merge_tags ((!)tags);
                        audio_start = pos;
                        break;
                    } else if (is_flac && size > 4 && (data[0] & 0x7F) == 4) {
                        parse_vorbis_vendor (data[4:], info);
                        var hdr = new uint8[4];
                        hdr[0] = (uint8) (data[0] & 0x7F);
                        hdr[1] = data[1];
                        hdr[2] = data[2];
                        hdr[3] = data[3];
                        Gst.TagList? tags = Gst.Tag.List.from_vorbiscomment (data, hdr, null);
                        if (tags != null)
                            info.merge_tags ((!)tags);
                        if ((data[0] & 0x80) != 0) {
                            audio_start = pos;
                            break;
                        }
                    } else {
                        break;
                    }
                }
                mos = new MemoryOutputStream (null);
            }
            if (seg_count == 0)
                break;
        }

        info.audio_data_offset = (uint64) audio_start;

        // Read last Ogg page to obtain exact granule position / duration / total samples
        if (info.file_size > 27) {
            var tail_len = (uint) uint64.min (info.file_size, 65536);
            try {
                seek_full (stream, -(int64) tail_len, SeekType.END);
                var tail = new uint8[tail_len];
                read_full (stream, tail);
                int64 last_granule = -1;
                for (int i = (int) tail_len - 27; i >= 0; i--) {
                    if (tail[i] == 'O' && tail[i + 1] == 'g' && tail[i + 2] == 'g' && tail[i + 3] == 'S') {
                        uint8 version = tail[i + 4];
                        if (version == 0) {
                            uint64 g = read_uint64_le (tail, i + 6);
                            if (g != 0xFFFFFFFFFFFFFFFFULL && g > 0) {
                                last_granule = (int64) g;
                                break;
                            }
                        }
                    }
                }
                if (last_granule > 0) {
                    if (is_opus) {
                        var samples = (uint64) last_granule;
                        if (samples > opus_pre_skip)
                            samples -= opus_pre_skip;
                        info.total_samples = samples;
                        info.duration_sec = (double) samples / 48000.0;
                    } else if ((is_vorbis || is_flac) && info.sample_rate > 0) {
                        if (info.total_samples == 0)
                            info.total_samples = (uint64) last_granule;
                        if (info.duration_sec <= 0)
                            info.duration_sec = (double) info.total_samples / (double) info.sample_rate;
                    }
                }
            } catch (Error e) {
            }
        }

        if (info.duration_sec > 0 && info.file_size > (uint64) audio_start) {
            var audio_bytes = info.file_size - (uint64) audio_start;
            info.audio_data_size = audio_bytes;
            // For Opus and FLAC-in-Ogg, always use computed audio payload bitrate (excluding headers/cover art).
            // For Vorbis, also prefer actual average payload bitrate over nominal bitrate.
            if (is_opus || is_flac || (is_vorbis && info.bitrate_mode != BitrateMode.CBR)) {
                info.bitrate_bps = (double) audio_bytes * 8.0 / info.duration_sec;
                info.bitrate_approx = !is_flac; // Ogg page framing adds minor ~1-2% overhead
            }
        }
    }

    private struct Mp4TrackInfo {
        public bool is_audio;
        public uint32 timescale;
        public uint64 duration_ticks;
        public string? codec;
        public string? display_codec;
        public string? profile;
        public CompressionType compression;
        public uint sample_rate;
        public uint channels;
        public uint bit_depth;
        public double avg_bitrate;
        public double max_bitrate;
        public uint64 stsz_total_bytes;
        public uint32 stsz_sample_count;
        public uint32 stsz_min_size;
        public uint32 stsz_max_size;
        public uint64 stts_total_samples;
        public uint32 stts_sample_count;
    }

    private static void parse_mp4_info (BufferedInputStream stream, AudioInfo info) throws Error {
        info.parsed_from_file = true;
        uint64 mdat_total = 0;
        var box_head = new uint8[8];
        var track = Mp4TrackInfo ();
        bool got_track = false;

        int64 cur_pos = 0;
        while (info.file_size == 0 || (uint64) cur_pos + 8 <= info.file_size) {
            try {
                read_full (stream, box_head);
            } catch (Error e) {
                break;
            }
            uint64 box_size = read_uint32_be (box_head, 0);
            uint32 box_type = read_uint32_be (box_head, 4);
            uint64 header_len = 8;
            if (box_size == 1) {
                var ext = new uint8[8];
                read_full (stream, ext);
                box_size = read_uint64_be (ext, 0);
                header_len = 16;
            } else if (box_size == 0) {
                box_size = info.file_size > (uint64) cur_pos ? info.file_size - (uint64) cur_pos : 0;
            }
            if (box_size < header_len)
                break;

            var payload_size = box_size - header_len;
            if (box_type == 0x66747970U && payload_size >= 4) { // ftyp
                var ftyp = new uint8[4];
                read_full (stream, ftyp);
                var brand = strndup ((char*) ftyp, 4);
                if (brand == "M4A " || brand == "M4B " || brand == "M4P ")
                    info.container_format = "M4A (MP4)";
                else if (brand == "qt  ")
                    info.container_format = "QuickTime (MOV)";
                else
                    info.container_format = "MP4";
                if (payload_size > 4)
                    seek_full (stream, (int64) (payload_size - 4));
            } else if (box_type == 0x6d646174U) { // mdat
                mdat_total += payload_size;
                seek_full (stream, (int64) payload_size);
            } else if (box_type == 0x6d6f6f76U) { // moov
                if (payload_size <= 0x4000000) {
                    var moov_end = cur_pos + (int64) box_size;
                    parse_mp4_moov (stream, (int64) payload_size, info, ref track, ref got_track);
                    seek_full (stream, moov_end, SeekType.SET);
                } else {
                    seek_full (stream, (int64) payload_size);
                }
            } else {
                seek_full (stream, (int64) payload_size);
            }
            cur_pos += (int64) box_size;
        }

        if (info.container_format.length == 0)
            info.container_format = "MP4";

        if (got_track) {
            info.codec = track.codec ?? "";
            info.display_codec = track.display_codec ?? "";
            info.codec_profile = track.profile ?? "";
            info.compression = track.compression;
            info.sample_rate = track.sample_rate;
            info.channels = track.channels;
            info.bit_depth = track.compression == CompressionType.LOSSLESS ? track.bit_depth : 0;

            if (track.timescale > 0 && track.duration_ticks > 0) {
                info.duration_sec = (double) track.duration_ticks / (double) track.timescale;
                if (track.timescale == track.sample_rate) {
                    info.total_samples = track.duration_ticks;
                } else if (track.stts_total_samples > 0 && track.timescale == track.sample_rate) {
                    info.total_samples = track.stts_total_samples;
                } else if (info.sample_rate > 0) {
                    info.total_samples = (uint64) (info.duration_sec * info.sample_rate + 0.5);
                }
            }

            if (track.stsz_total_bytes > 0) {
                info.audio_data_size = track.stsz_total_bytes;
            } else if (mdat_total > 0) {
                info.audio_data_size = mdat_total;
            }

            // For compressed lossless codecs (ALAC, FLAC), always prefer actual audio payload bitrate
            // because FFmpeg/encoders often store the uncompressed PCM rate in the codec header.
            if (info.compression == CompressionType.LOSSLESS
                    && (info.codec == "ALAC" || info.codec == "FLAC")
                    && info.audio_data_size > 0 && info.duration_sec > 0) {
                info.bitrate_bps = (double) info.audio_data_size * 8.0 / info.duration_sec;
                info.bitrate_approx = false;
            } else if (track.avg_bitrate > 0) {
                info.bitrate_bps = track.avg_bitrate;
                info.bitrate_approx = false;
            } else if (info.audio_data_size > 0 && info.duration_sec > 0) {
                info.bitrate_bps = (double) info.audio_data_size * 8.0 / info.duration_sec;
                info.bitrate_approx = false;
            }

            if (track.compression == CompressionType.LOSSLESS) {
                if (track.codec == "ALAC" || track.codec == "FLAC")
                    info.bitrate_mode = BitrateMode.VBR;
                else if (track.codec == "PCM")
                    info.bitrate_mode = BitrateMode.CBR;
            } else if (track.stsz_sample_count > 16 && track.stsz_max_size > 0) {
                // Frame size variance check for AAC/MP3-in-MP4
                double avg_sz = (double) track.stsz_total_bytes / (double) track.stsz_sample_count;
                double spread = (double) (track.stsz_max_size - track.stsz_min_size);
                if (avg_sz > 0 && (spread / avg_sz) < 0.05) {
                    info.bitrate_mode = BitrateMode.CBR;
                } else if (avg_sz > 0 && (spread / avg_sz) > 0.15) {
                    info.bitrate_mode = BitrateMode.VBR;
                }
            } else if (track.avg_bitrate > 0 && track.max_bitrate > 0 && track.avg_bitrate == track.max_bitrate) {
                info.bitrate_mode = BitrateMode.CBR;
            }
        }
    }

    private static void parse_mp4_moov (BufferedInputStream stream, int64 remaining, AudioInfo info, ref Mp4TrackInfo found_track, ref bool got_track) throws Error {
        var box_head = new uint8[8];
        int64 consumed = 0;
        while (consumed + 8 <= remaining) {
            read_full (stream, box_head);
            uint64 box_size = read_uint32_be (box_head, 0);
            uint32 box_type = read_uint32_be (box_head, 4);
            uint64 header_len = 8;
            if (box_size == 1) {
                var ext = new uint8[8];
                read_full (stream, ext);
                box_size = read_uint64_be (ext, 0);
                header_len = 16;
            } else if (box_size == 0) {
                box_size = (uint64) (remaining - consumed);
            }
            if (box_size < header_len || consumed + (int64) box_size > remaining)
                break;

            var payload_size = (int64) (box_size - header_len);
            if (box_type == 0x7472616bU && !got_track) { // trak
                var cur = Mp4TrackInfo ();
                var start = stream.tell ();
                parse_mp4_trak (stream, payload_size, ref cur);
                if (cur.is_audio && cur.codec != null && ((!)cur.codec).length > 0) {
                    found_track = cur;
                    got_track = true;
                }
                seek_full (stream, start + payload_size, SeekType.SET);
            } else if (box_type == 0x75647461U && payload_size <= 0x1000000) { // udta
                var start = stream.tell ();
                parse_mp4_udta (stream, payload_size, info);
                seek_full (stream, start + payload_size, SeekType.SET);
            } else {
                seek_full (stream, payload_size);
            }
            consumed += (int64) box_size;
        }
    }

    private static void parse_mp4_udta (BufferedInputStream stream, int64 remaining, AudioInfo info) throws Error {
        var box_head = new uint8[8];
        int64 consumed = 0;
        while (consumed + 8 <= remaining) {
            read_full (stream, box_head);
            uint32 box_size = read_uint32_be (box_head, 0);
            uint32 box_type = read_uint32_be (box_head, 4);
            if (box_size < 8 || consumed + box_size > remaining)
                break;
            int64 payload_size = box_size - 8;
            if (box_type == 0x6d657461U && payload_size > 12) { // meta
                var buf = new uint8[8];
                read_full (stream, buf);
                var v1 = read_uint32_be (buf, 0);
                var v2 = read_uint32_be (buf, 4);
                int64 inner_rem = payload_size - 8;
                if (v2 == 0x68646c72U) {
                    seek_full (stream, -8);
                    inner_rem = payload_size;
                } else if (v1 == 0) {
                    seek_full (stream, -4);
                    inner_rem = payload_size - 4;
                }
                parse_mp4_meta_ilst (stream, inner_rem, info);
                break;
            } else {
                seek_full (stream, payload_size);
            }
            consumed += box_size;
        }
    }

    private static void parse_mp4_meta_ilst (BufferedInputStream stream, int64 remaining, AudioInfo info) throws Error {
        var box_head = new uint8[8];
        int64 consumed = 0;
        while (consumed + 8 <= remaining) {
            read_full (stream, box_head);
            uint32 box_size = read_uint32_be (box_head, 0);
            uint32 box_type = read_uint32_be (box_head, 4);
            if (box_size < 8 || consumed + box_size > remaining)
                break;
            int64 payload_size = box_size - 8;
            if (box_type == 0x696c7374U && payload_size > 0 && payload_size <= 0x1000000) { // ilst
                var buf = new_uint8_array ((uint) payload_size);
                read_full (stream, buf);
                parse_mp4_ilst_encoder (buf, info);
                return;
            } else {
                seek_full (stream, payload_size);
            }
            consumed += box_size;
        }
    }

    private static void parse_mp4_ilst_encoder (uint8[] buf, AudioInfo info) {
        uint pos = 0;
        while (pos + 8 <= buf.length) {
            uint32 box_size = read_uint32_be (buf, pos);
            uint32 box_type = read_uint32_be (buf, pos + 4);
            if (box_size < 8 || pos + box_size > buf.length)
                break;
            uint box_end = pos + box_size;
            if (box_type == 0xa9746f6fU && info.encoder.length == 0) { // ©too
                uint dpos = pos + 8;
                while (dpos + 16 < box_end) {
                    uint32 ds = read_uint32_be (buf, dpos);
                    uint32 dt = read_uint32_be (buf, dpos + 4);
                    if (ds < 16 || dpos + ds > box_end)
                        break;
                    if (dt == 0x64617461U && read_uint32_be (buf, dpos + 8) == 1) {
                        var s = strndup ((char*) buf + dpos + 16, ds - 16).strip ();
                        if (s.length > 0 && s.validate ())
                            info.encoder = s;
                    }
                    dpos += ds;
                }
            }
            pos = box_end;
        }
    }

    private static void parse_mp4_trak (BufferedInputStream stream, int64 remaining, ref Mp4TrackInfo track) throws Error {
        var box_head = new uint8[8];
        int64 consumed = 0;
        while (consumed + 8 <= remaining) {
            read_full (stream, box_head);
            uint32 box_size = read_uint32_be (box_head, 0);
            uint32 box_type = read_uint32_be (box_head, 4);
            if (box_size < 8 || consumed + box_size > remaining)
                break;
            int64 payload = box_size - 8;
            if (box_type == 0x6d646961U) { // mdia
                var start = stream.tell ();
                parse_mp4_mdia (stream, payload, ref track);
                seek_full (stream, start + payload, SeekType.SET);
            } else {
                seek_full (stream, payload);
            }
            consumed += box_size;
        }
    }

    private static void parse_mp4_mdia (BufferedInputStream stream, int64 remaining, ref Mp4TrackInfo track) throws Error {
        var box_head = new uint8[8];
        int64 consumed = 0;
        while (consumed + 8 <= remaining) {
            read_full (stream, box_head);
            uint32 box_size = read_uint32_be (box_head, 0);
            uint32 box_type = read_uint32_be (box_head, 4);
            if (box_size < 8 || consumed + box_size > remaining)
                break;
            int64 payload = box_size - 8;
            var start = stream.tell ();
            if (box_type == 0x68646c72U && payload >= 12) { // hdlr
                var buf = new uint8[12];
                read_full (stream, buf);
                if (Memory.cmp ((uint8*) buf + 8, "soun", 4) == 0)
                    track.is_audio = true;
            } else if (box_type == 0x6d646864U && payload >= 24) { // mdhd
                var buf = new uint8[uint.min ((uint) payload, 32)];
                read_full (stream, buf);
                if (buf[0] == 0 && buf.length >= 20) {
                    track.timescale = read_uint32_be (buf, 12);
                    track.duration_ticks = read_uint32_be (buf, 16);
                } else if (buf[0] == 1 && buf.length >= 32) {
                    track.timescale = read_uint32_be (buf, 20);
                    track.duration_ticks = read_uint64_be (buf, 24);
                }
            } else if (box_type == 0x6d696e66U) { // minf
                parse_mp4_minf (stream, payload, ref track);
            }
            seek_full (stream, start + payload, SeekType.SET);
            consumed += box_size;
        }
    }

    private static void parse_mp4_minf (BufferedInputStream stream, int64 remaining, ref Mp4TrackInfo track) throws Error {
        var box_head = new uint8[8];
        int64 consumed = 0;
        while (consumed + 8 <= remaining) {
            read_full (stream, box_head);
            uint32 box_size = read_uint32_be (box_head, 0);
            uint32 box_type = read_uint32_be (box_head, 4);
            if (box_size < 8 || consumed + box_size > remaining)
                break;
            int64 payload = box_size - 8;
            var start = stream.tell ();
            if (box_type == 0x7374626cU) { // stbl
                parse_mp4_stbl (stream, payload, ref track);
            }
            seek_full (stream, start + payload, SeekType.SET);
            consumed += box_size;
        }
    }

    private static void parse_mp4_stbl (BufferedInputStream stream, int64 remaining, ref Mp4TrackInfo track) throws Error {
        var box_head = new uint8[8];
        int64 consumed = 0;
        while (consumed + 8 <= remaining) {
            read_full (stream, box_head);
            uint32 box_size = read_uint32_be (box_head, 0);
            uint32 box_type = read_uint32_be (box_head, 4);
            if (box_size < 8 || consumed + box_size > remaining)
                break;
            int64 payload = box_size - 8;
            var start = stream.tell ();
            if (box_type == 0x73747364U && payload > 16 && payload <= 0x100000) { // stsd
                var buf = new_uint8_array ((uint) payload);
                read_full (stream, buf);
                parse_mp4_stsd (buf, ref track);
            } else if (box_type == 0x7374737aU && payload >= 12 && payload <= 0x100000) { // stsz
                var hdr = new uint8[12];
                read_full (stream, hdr);
                uint32 sample_size = read_uint32_be (hdr, 4);
                uint32 sample_count = read_uint32_be (hdr, 8);
                track.stsz_sample_count = sample_count;
                if (sample_size > 0) {
                    track.stsz_total_bytes = (uint64) sample_size * sample_count;
                    track.stsz_min_size = sample_size;
                    track.stsz_max_size = sample_size;
                } else if (sample_count > 0 && payload >= 12 + (int64) sample_count * 4) {
                    var tbl = new_uint8_array (sample_count * 4);
                    read_full (stream, tbl);
                    uint64 sum = 0;
                    uint32 mn = uint32.MAX;
                    uint32 mx = 0;
                    for (uint32 i = 0; i < sample_count; i++) {
                        uint32 s = read_uint32_be (tbl, i * 4);
                        sum += s;
                        // Skip first/last few frames when gauging min/max (trailing frame is often shorter)
                        if (i >= 2 && i + 2 < sample_count && s > 0) {
                            if (s < mn) mn = s;
                            if (s > mx) mx = s;
                        }
                    }
                    track.stsz_total_bytes = sum;
                    track.stsz_min_size = mn == uint32.MAX ? 0 : mn;
                    track.stsz_max_size = mx;
                }
            } else if (box_type == 0x73747473U && payload >= 8 && payload <= 0x100000) { // stts
                var hdr = new uint8[8];
                read_full (stream, hdr);
                uint32 entry_count = read_uint32_be (hdr, 4);
                if (entry_count > 0 && payload >= 8 + (int64) entry_count * 8 && entry_count <= 65536) {
                    var tbl = new_uint8_array (entry_count * 8);
                    read_full (stream, tbl);
                    uint64 total = 0;
                    uint32 count = 0;
                    for (uint32 i = 0; i < entry_count; i++) {
                        uint32 c = read_uint32_be (tbl, i * 8);
                        uint32 d = read_uint32_be (tbl, i * 8 + 4);
                        count += c;
                        total += (uint64) c * d;
                    }
                    track.stts_sample_count = count;
                    track.stts_total_samples = total;
                }
            }
            seek_full (stream, start + payload, SeekType.SET);
            consumed += box_size;
        }
    }

    private static void parse_mp4_stsd (uint8[] buf, ref Mp4TrackInfo track) {
        if (buf.length < 16)
            return;
        uint32 entry_count = read_uint32_be (buf, 4);
        if (entry_count == 0)
            return;
        uint entry_size = read_uint32_be (buf, 8);
        uint32 fmt = read_uint32_be (buf, 12);
        uint entry_start = 8;
        uint entry_end = uint.min (entry_start + entry_size, buf.length);
        if (entry_end < entry_start + 36)
            return;

        uint base_pos = entry_start + 8; // skip size + type
        uint16 qt_version = read_uint16_be (buf, base_pos + 8);
        uint16 ch = read_uint16_be (buf, base_pos + 16);
        uint16 ss = read_uint16_be (buf, base_pos + 18);
        uint32 sr_fp = read_uint32_be (buf, base_pos + 24);
        uint sr = sr_fp >> 16;

        uint child_pos = base_pos + 28;
        if (qt_version == 1)
            child_pos += 16;
        else if (qt_version == 2)
            child_pos += 36;

        track.channels = ch;
        track.sample_rate = sr;

        if (fmt == 0x616c6163U) { // alac
            track.codec = "ALAC";
            track.display_codec = "ALAC";
            track.compression = CompressionType.LOSSLESS;
            track.bit_depth = ss;
            // Find nested alac cookie box
            var p = child_pos;
            while (p + 8 <= entry_end) {
                var bs = read_uint32_be (buf, p);
                var bt = read_uint32_be (buf, p + 4);
                if (bs < 8 || p + bs > entry_end)
                    break;
                if (bt == 0x616c6163U && bs >= 36) {
                    // version/flags at p+8 (4 bytes), then ALACSpecificConfig (24 bytes)
                    uint c = p + 12;
                    track.bit_depth = buf[c + 5];
                    track.channels = buf[c + 9];
                    uint32 avg_br = read_uint32_be (buf, c + 16);
                    uint32 alac_sr = read_uint32_be (buf, c + 20);
                    if (avg_br > 0)
                        track.avg_bitrate = (double) avg_br;
                    if (alac_sr > 0)
                        track.sample_rate = alac_sr;
                    break;
                }
                p += bs;
            }
        } else if (fmt == 0x664c6143U) { // fLaC
            track.codec = "FLAC";
            track.display_codec = "FLAC";
            track.compression = CompressionType.LOSSLESS;
            var p = child_pos;
            while (p + 8 <= entry_end) {
                var bs = read_uint32_be (buf, p);
                var bt = read_uint32_be (buf, p + 4);
                if (bs < 8 || p + bs > entry_end)
                    break;
                if (bt == 0x64664c61U && bs >= 50) { // dfLa
                    uint c = p + 16; // skip size(4)+dfLa(4)+ver/flags(4)+block_hdr(4)
                    if (c + 34 <= p + bs) {
                        var dummy = new AudioInfo ();
                        parse_flac_streaminfo (buf[c:c + 34], dummy);
                        track.sample_rate = dummy.sample_rate;
                        track.channels = dummy.channels;
                        track.bit_depth = dummy.bit_depth;
                    }
                    break;
                }
                p += bs;
            }
        } else if (fmt == 0x4f707573U) { // Opus
            track.codec = "Opus";
            track.display_codec = "Opus";
            track.compression = CompressionType.LOSSY;
            track.sample_rate = 48000;
            var p = child_pos;
            while (p + 8 <= entry_end) {
                var bs = read_uint32_be (buf, p);
                var bt = read_uint32_be (buf, p + 4);
                if (bs < 8 || p + bs > entry_end)
                    break;
                if (bt == 0x644f7073U && bs >= 19) { // dOps
                    track.channels = buf[p + 9];
                    break;
                }
                p += bs;
            }
        } else if (fmt == 0x6d703461U) { // mp4a
            track.codec = "AAC";
            track.display_codec = "AAC";
            track.compression = CompressionType.LOSSY;
            var p = child_pos;
            while (p + 8 <= entry_end) {
                var bs = read_uint32_be (buf, p);
                var bt = read_uint32_be (buf, p + 4);
                if (bs < 8 || p + bs > entry_end)
                    break;
                if (bt == 0x65736473U && bs >= 16) { // esds
                    parse_mp4_esds (buf[p + 12 : p + bs], ref track);
                    break;
                } else if (bt == 0x77617665U) { // wave atom in older QuickTime
                    uint wp = p + 8;
                    uint wend = p + bs;
                    while (wp + 8 <= wend) {
                        var wbs = read_uint32_be (buf, wp);
                        var wbt = read_uint32_be (buf, wp + 4);
                        if (wbs < 8 || wp + wbs > wend)
                            break;
                        if (wbt == 0x65736473U && wbs >= 16) {
                            parse_mp4_esds (buf[wp + 12 : wp + wbs], ref track);
                            break;
                        }
                        wp += wbs;
                    }
                }
                p += bs;
            }
        } else if (fmt == 0x61632d33U) { // ac-3
            track.codec = "AC-3";
            track.display_codec = "AC-3";
            track.compression = CompressionType.LOSSY;
        } else if (fmt == 0x65632d33U) { // ec-3
            track.codec = "E-AC-3";
            track.display_codec = "E-AC-3";
            track.compression = CompressionType.LOSSY;
        } else if (fmt == 0x6d6c7061U) { // mlpa
            track.codec = "TrueHD";
            track.display_codec = "TrueHD";
            track.compression = CompressionType.LOSSLESS;
        } else if (fmt == 0x6c70636dU || fmt == 0x6970636dU || fmt == 0x736f7774U || fmt == 0x74776f73U) {
            track.codec = "PCM";
            track.display_codec = "PCM";
            track.compression = CompressionType.LOSSLESS;
            track.bit_depth = ss;
        }
    }

    private static uint read_mp4_descr_len (uint8[] data, ref uint pos) {
        uint len = 0;
        for (int i = 0; i < 4 && pos < data.length; i++) {
            uint8 b = data[pos++];
            len = (len << 7) | (b & 0x7F);
            if ((b & 0x80) == 0)
                break;
        }
        return len;
    }

    private const uint[] AAC_SAMPLE_RATES = {
        96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050,
        16000, 12000, 11025, 8000, 7350
    };

    private static void parse_mp4_esds (uint8[] data, ref Mp4TrackInfo track) {
        uint pos = 0;
        if (pos + 2 > data.length || data[pos++] != 0x03)
            return;
        read_mp4_descr_len (data, ref pos);
        if (pos + 3 > data.length)
            return;
        pos += 2; // ES_ID
        uint8 flags = data[pos++];
        if ((flags & 0x80) != 0) pos += 2;
        if ((flags & 0x40) != 0 && pos < data.length) pos += 1 + data[pos];
        if ((flags & 0x20) != 0) pos += 2;

        if (pos + 2 > data.length || data[pos++] != 0x04)
            return;
        read_mp4_descr_len (data, ref pos);
        if (pos + 13 > data.length)
            return;

        uint8 oti = data[pos];
        pos += 5; // oti(1) + streamType(1) + bufferSizeDB(3)
        uint32 max_br = read_uint32_be (data, pos);
        uint32 avg_br = read_uint32_be (data, pos + 4);
        pos += 8;
        if (max_br > 0)
            track.max_bitrate = (double) max_br;
        if (avg_br > 0)
            track.avg_bitrate = (double) avg_br;

        switch (oti) {
            case 0x40:
            case 0x66:
            case 0x67:
            case 0x68:
                track.codec = "AAC";
                track.display_codec = "AAC";
                track.compression = CompressionType.LOSSY;
                break;
            case 0x69:
            case 0x6B:
                track.codec = "MP3";
                track.display_codec = "MP3";
                track.compression = CompressionType.LOSSY;
                return;
            case 0xAD:
                track.codec = "Opus";
                track.display_codec = "Opus";
                track.compression = CompressionType.LOSSY;
                track.sample_rate = 48000;
                return;
            case 0xA5:
                track.codec = "AC-3";
                track.display_codec = "AC-3";
                track.compression = CompressionType.LOSSY;
                return;
            default:
                break;
        }

        if (pos + 2 > data.length || data[pos++] != 0x05)
            return;
        uint asc_len = read_mp4_descr_len (data, ref pos);
        if (asc_len < 2 || pos + asc_len > data.length)
            return;

        uint8 b0 = data[pos];
        uint8 b1 = data[pos + 1];
        uint aot = b0 >> 3;
        uint offset_bits = 5;
        if (aot == 31 && asc_len >= 3) {
            aot = 32 + (((b0 & 0x07) << 3) | (b1 >> 5));
            offset_bits = 11;
        }

        uint sr_idx = read_bits (data, pos, ref offset_bits, 4);
        uint sr = 0;
        if (sr_idx == 0x0F && asc_len >= 5) {
            sr = read_bits (data, pos, ref offset_bits, 24);
        } else if (sr_idx < AAC_SAMPLE_RATES.length) {
            sr = AAC_SAMPLE_RATES[sr_idx];
        }
        uint ch_cfg = read_bits (data, pos, ref offset_bits, 4);
        if (ch_cfg > 0 && ch_cfg <= 7) {
            track.channels = ch_cfg == 7 ? 8 : ch_cfg;
        }

        if (aot == 5 || aot == 29) {
            // Explicit HE-AAC / HE-AACv2
            track.profile = aot == 29 ? "HE-AACv2" : "HE-AAC";
            uint ext_sr_idx = read_bits (data, pos, ref offset_bits, 4);
            if (ext_sr_idx == 0x0F)
                sr = read_bits (data, pos, ref offset_bits, 24);
            else if (ext_sr_idx < AAC_SAMPLE_RATES.length)
                sr = AAC_SAMPLE_RATES[ext_sr_idx];
            if (aot == 29 && track.channels == 1)
                track.channels = 2;
        } else if (aot == 2) {
            track.profile = "AAC-LC";
            // Check for backward-compatible SBR (0x2B7) / PS (0x548) extension
            if (asc_len >= 5) {
                uint rem_bits = asc_len * 8 - offset_bits;
                if (rem_bits >= 16) {
                    // GASpecificConfig is typically 3 bits before syncExtensionType
                    uint saved = offset_bits;
                    // Skip frameLengthFlag(1), dependsOnCoreCoder(1), extensionFlag(1)
                    uint test = saved + 3;
                    if (test + 16 <= asc_len * 8) {
                        uint ext_type = read_bits (data, pos, ref test, 11);
                        if (ext_type == 0x2B7) {
                            uint ext_aot = read_bits (data, pos, ref test, 5);
                            if (ext_aot == 5 && test + 1 <= asc_len * 8) {
                                uint sbr_flag = read_bits (data, pos, ref test, 1);
                                if (sbr_flag == 1 && test + 4 <= asc_len * 8) {
                                    track.profile = "HE-AAC";
                                    uint ext_sr_idx = read_bits (data, pos, ref test, 4);
                                    if (ext_sr_idx < AAC_SAMPLE_RATES.length)
                                        sr = AAC_SAMPLE_RATES[ext_sr_idx];
                                    if (test + 12 <= asc_len * 8) {
                                        uint ps_ext = read_bits (data, pos, ref test, 11);
                                        uint ps_flag = read_bits (data, pos, ref test, 1);
                                        if (ps_ext == 0x548 && ps_flag == 1) {
                                            track.profile = "HE-AACv2";
                                            if (track.channels == 1)
                                                track.channels = 2;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        } else if (aot == 1) {
            track.profile = "AAC-Main";
        } else if (aot == 4) {
            track.profile = "AAC-LTP";
        } else if (aot == 23) {
            track.profile = "AAC-LD";
        } else if (aot == 39) {
            track.profile = "AAC-ELD";
        }

        if (sr > 0)
            track.sample_rate = sr;
    }

    private static uint read_bits (uint8[] data, uint base_pos, ref uint bit_offset, uint count) {
        uint val = 0;
        for (uint i = 0; i < count; i++) {
            uint byte_idx = base_pos + (bit_offset >> 3);
            if (byte_idx >= data.length)
                return val;
            uint bit_idx = 7 - (bit_offset & 7);
            val = (val << 1) | ((data[byte_idx] >> bit_idx) & 1);
            bit_offset++;
        }
        return val;
    }

    private const int[] MPEG1_L1_BR = { 0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448, 0 };
    private const int[] MPEG1_L2_BR = { 0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 0 };
    private const int[] MPEG1_L3_BR = { 0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0 };
    private const int[] MPEG2_L1_BR = { 0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256, 0 };
    private const int[] MPEG2_L23_BR = { 0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0 };
    private const uint[] MPEG_SR_BASE = { 44100, 48000, 32000, 0 };

    private struct MpegFrameHeader {
        public bool valid;
        public int version;      // 1 = MPEG1, 2 = MPEG2, 3 = MPEG2.5
        public int layer;        // 1, 2, 3
        public int bitrate_kbps;
        public uint sample_rate;
        public int padding;
        public int channel_mode; // 0=Stereo, 1=Joint Stereo, 2=Dual Channel, 3=Mono
        public int frame_size;
        public int samples_per_frame;
    }

    private static MpegFrameHeader decode_mpeg_header (uint32 hdr) {
        var f = MpegFrameHeader ();
        if ((hdr & 0xFFE00000U) != 0xFFE00000U)
            return f;
        int ver_bits = (int) ((hdr >> 19) & 3);
        int lay_bits = (int) ((hdr >> 17) & 3);
        int br_idx = (int) ((hdr >> 12) & 0x0F);
        int sr_idx = (int) ((hdr >> 10) & 3);
        int pad = (int) ((hdr >> 9) & 1);
        int mode = (int) ((hdr >> 6) & 3);

        if (ver_bits == 1 || lay_bits == 0 || br_idx == 0 || br_idx == 15 || sr_idx == 3)
            return f;

        f.version = ver_bits == 3 ? 1 : (ver_bits == 2 ? 2 : 3);
        f.layer = 4 - lay_bits;
        f.padding = pad;
        f.channel_mode = mode;

        uint sr = MPEG_SR_BASE[sr_idx];
        if (f.version == 2) sr /= 2;
        else if (f.version == 3) sr /= 4;
        f.sample_rate = sr;

        int br = 0;
        if (f.version == 1) {
            if (f.layer == 1) br = MPEG1_L1_BR[br_idx];
            else if (f.layer == 2) br = MPEG1_L2_BR[br_idx];
            else br = MPEG1_L3_BR[br_idx];
        } else {
            if (f.layer == 1) br = MPEG2_L1_BR[br_idx];
            else br = MPEG2_L23_BR[br_idx];
        }
        f.bitrate_kbps = br;
        if (br == 0 || sr == 0)
            return f;

        if (f.layer == 1) {
            f.samples_per_frame = 384;
            f.frame_size = ((12 * br * 1000 / (int) sr) + pad) * 4;
        } else if (f.layer == 2) {
            f.samples_per_frame = 1152;
            f.frame_size = (144 * br * 1000 / (int) sr) + pad;
        } else {
            f.samples_per_frame = f.version == 1 ? 1152 : 576;
            f.frame_size = ((f.version == 1 ? 144 : 72) * br * 1000 / (int) sr) + pad;
        }
        f.valid = f.frame_size >= 24 && f.frame_size <= 4096;
        return f;
    }

    private static void parse_mpeg_audio_info (BufferedInputStream stream, int64 start_offset, AudioInfo info) throws Error {
        // Read up to 64 KB to locate first valid frame sync (verified by next frame if possible)
        var scan_len = 65536;
        if (info.file_size > (uint64) start_offset && info.file_size - (uint64) start_offset < (uint64) scan_len) {
            scan_len = (int) (info.file_size - (uint64) start_offset);
        }
        if (scan_len < 16)
            return;

        var buf = new uint8[scan_len];
        size_t got = 0;
        stream.read_all (buf, out got);
        if (got < 16)
            return;

        int first_off = -1;
        MpegFrameHeader first = MpegFrameHeader ();
        for (int i = 0; i + 4 <= (int) got; i++) {
            if (buf[i] != 0xFF || (buf[i + 1] & 0xE0) != 0xE0)
                continue;
            var h = decode_mpeg_header (read_uint32_be (buf, i));
            if (!h.valid)
                continue;
            // Verify with next frame header if inside buffer
            if (i + h.frame_size + 4 <= (int) got) {
                var h2 = decode_mpeg_header (read_uint32_be (buf, i + h.frame_size));
                if (h2.valid && h2.version == h.version && h2.layer == h.layer && h2.sample_rate == h.sample_rate) {
                    first_off = i;
                    first = h;
                    break;
                }
            } else if (first_off < 0) {
                first_off = i;
                first = h;
            }
        }
        if (first_off < 0 || !first.valid)
            return;

        info.parsed_from_file = true;
        info.audio_data_offset = (uint64) (start_offset + first_off);
        info.container_format = "MPEG Audio";
        info.codec = first.layer == 3 ? "MP3" : (first.layer == 2 ? "MP2" : "MP1");
        info.display_codec = info.codec;
        info.compression = CompressionType.LOSSY;
        info.sample_rate = first.sample_rate;
        info.bit_depth = 0;
        info.channels = first.channel_mode == 3 ? 1 : 2;
        switch (first.channel_mode) {
            case 0: info.channel_layout = "Stereo"; break;
            case 1: info.channel_layout = "Joint Stereo"; break;
            case 2: info.channel_layout = "Dual Channel"; break;
            case 3: info.channel_layout = "Mono"; break;
        }
        var ver_str = first.version == 1 ? "MPEG-1" : (first.version == 2 ? "MPEG-2" : "MPEG-2.5");
        var lay_str = first.layer == 3 ? "Layer III" : (first.layer == 2 ? "Layer II" : "Layer I");
        info.codec_profile = @"$ver_str $lay_str";

        // Compute audio byte length (subtract trailing ID3v1 128 bytes if present)
        uint64 audio_bytes = info.file_size > info.audio_data_offset ? info.file_size - info.audio_data_offset : 0;
        if (audio_bytes > 128) {
            try {
                seek_full (stream, -128, SeekType.END);
                var foot = new uint8[3];
                read_full (stream, foot);
                if (Memory.cmp (foot, "TAG", 3) == 0)
                    audio_bytes -= 128;
            } catch (Error e) {
            }
        }
        info.audio_data_size = audio_bytes;

        // Check Xing / Info / LAME / VBRI header inside first frame
        int side_info = (first.version == 1)
            ? (first.channel_mode == 3 ? 17 : 32)
            : (first.channel_mode == 3 ? 9 : 17);
        int xing_pos = first_off + 4 + side_info;
        bool has_vbr_header = false;
        uint32 header_frames = 0;
        uint32 header_bytes = 0;
        uint32 enc_delay = 0;
        uint32 enc_padding = 0;

        if (xing_pos + 16 <= (int) got) {
            bool is_xing = Memory.cmp ((uint8*) buf + xing_pos, "Xing", 4) == 0;
            bool is_info = Memory.cmp ((uint8*) buf + xing_pos, "Info", 4) == 0;
            if (is_xing || is_info) {
                has_vbr_header = true;
                info.bitrate_mode = is_xing ? BitrateMode.VBR : BitrateMode.CBR;
                uint32 flags = read_uint32_be (buf, xing_pos + 4);
                int p = xing_pos + 8;
                if ((flags & 0x01) != 0 && p + 4 <= (int) got) {
                    header_frames = read_uint32_be (buf, p);
                    p += 4;
                }
                if ((flags & 0x02) != 0 && p + 4 <= (int) got) {
                    header_bytes = read_uint32_be (buf, p);
                    p += 4;
                }
                if ((flags & 0x04) != 0) p += 100; // TOC
                if ((flags & 0x08) != 0) p += 4;   // quality

                // LAME extension tag
                if (p + 24 <= (int) got && (Memory.cmp ((uint8*) buf + p, "LAME", 4) == 0 || Memory.cmp ((uint8*) buf + p, "Lavf", 4) == 0 || Memory.cmp ((uint8*) buf + p, "Lavc", 4) == 0)) {
                    var lame_ver = strndup ((char*) buf + p, 9).strip ();
                    if (lame_ver.length > 0 && lame_ver.validate () && info.encoder.length == 0) {
                        info.encoder = lame_ver;
                    }
                    if (p + 24 <= (int) got && Memory.cmp ((uint8*) buf + p, "LAME", 4) == 0) {
                        uint8 vbr_method = buf[p + 9] & 0x0F;
                        if (vbr_method == 1 || vbr_method == 8)
                            info.bitrate_mode = BitrateMode.CBR;
                        else if (vbr_method == 2 || vbr_method == 3 || vbr_method == 4 || vbr_method == 5 || vbr_method == 6 || vbr_method == 9)
                            info.bitrate_mode = BitrateMode.VBR;
                        enc_delay = ((uint32) buf[p + 21] << 4) | (buf[p + 22] >> 4);
                        enc_padding = ((uint32) (buf[p + 22] & 0x0F) << 8) | buf[p + 23];
                    }
                }
            }
        }

        // Fraunhofer VBRI header
        int vbri_pos = first_off + 36;
        if (!has_vbr_header && vbri_pos + 26 <= (int) got && Memory.cmp ((uint8*) buf + vbri_pos, "VBRI", 4) == 0) {
            has_vbr_header = true;
            info.bitrate_mode = BitrateMode.VBR;
            header_bytes = read_uint32_be (buf, vbri_pos + 10);
            header_frames = read_uint32_be (buf, vbri_pos + 14);
        }

        if (has_vbr_header && header_frames > 0 && first.sample_rate > 0) {
            uint64 total_s = (uint64) header_frames * (uint64) first.samples_per_frame;
            if (enc_delay + enc_padding < total_s)
                total_s -= (enc_delay + enc_padding);
            info.total_samples = total_s;
            info.duration_sec = (double) total_s / (double) first.sample_rate;
            if (info.bitrate_mode == BitrateMode.CBR) {
                info.bitrate_bps = (double) first.bitrate_kbps * 1000.0;
                info.bitrate_approx = false;
            } else {
                uint64 bytes_for_br = header_bytes > 0 ? (uint64) header_bytes : audio_bytes;
                if (bytes_for_br > 0 && info.duration_sec > 0) {
                    info.bitrate_bps = (double) bytes_for_br * 8.0 / info.duration_sec;
                    info.bitrate_approx = false;
                }
            }
        } else {
            // No Xing/Info/VBRI header: sample frames at start + 25%/50%/75% to distinguish VBR vs CBR reliably
            bool saw_diff_br = false;
            int ref_br = first.bitrate_kbps;
            int pos = first_off + first.frame_size;
            int checked = 0;
            while (pos + 4 <= (int) got && checked < 16) {
                var h = decode_mpeg_header (read_uint32_be (buf, pos));
                if (!h.valid || h.version != first.version || h.layer != first.layer)
                    break;
                if (h.bitrate_kbps != ref_br) {
                    saw_diff_br = true;
                    break;
                }
                pos += h.frame_size;
                checked++;
            }

            if (!saw_diff_br && audio_bytes > 16384) {
                double[] fracs = { 0.25, 0.5, 0.75 };
                var probe = new uint8[4096];
                foreach (var frac in fracs) {
                    int64 off = (int64) info.audio_data_offset + (int64) (audio_bytes * frac);
                    try {
                        seek_full (stream, off, SeekType.SET);
                        size_t pgot = 0;
                        stream.read_all (probe, out pgot);
                        for (int j = 0; j + 4 <= (int) pgot; j++) {
                            if (probe[j] != 0xFF || (probe[j + 1] & 0xE0) != 0xE0)
                                continue;
                            var h = decode_mpeg_header (read_uint32_be (probe, j));
                            if (h.valid && h.version == first.version && h.layer == first.layer && h.sample_rate == first.sample_rate
                                && j + h.frame_size + 4 <= (int) pgot) {
                                var h2 = decode_mpeg_header (read_uint32_be (probe, j + h.frame_size));
                                if (h2.valid && h2.version == first.version && h2.layer == first.layer && h2.sample_rate == first.sample_rate) {
                                    if (h.bitrate_kbps != ref_br || h2.bitrate_kbps != ref_br)
                                        saw_diff_br = true;
                                    break;
                                }
                            }
                        }
                        if (saw_diff_br)
                            break;
                    } catch (Error e) {
                    }
                }
            }

            if (saw_diff_br) {
                info.bitrate_mode = BitrateMode.VBR;
                if (info.duration_sec > 0 && audio_bytes > 0) {
                    info.bitrate_bps = (double) audio_bytes * 8.0 / info.duration_sec;
                    info.bitrate_approx = true;
                }
            } else if (checked >= 4) {
                info.bitrate_mode = BitrateMode.CBR;
                info.bitrate_bps = (double) ref_br * 1000.0;
                info.bitrate_approx = false;
                if (info.duration_sec <= 0 && audio_bytes > 0 && ref_br > 0) {
                    info.duration_sec = (double) audio_bytes * 8.0 / ((double) ref_br * 1000.0);
                }
            }
        }
    }

    private static void parse_adts_aac_info (BufferedInputStream stream, int64 start_offset, AudioInfo info) throws Error {
        var hdr = new uint8[7];
        read_full (stream, hdr);
        if (hdr[0] != 0xFF || (hdr[1] & 0xF6) != 0xF0)
            return;

        uint profile_idx = (hdr[2] >> 6) & 0x03;
        uint sr_idx = (hdr[2] >> 2) & 0x0F;
        uint ch_cfg = ((hdr[2] & 0x01) << 2) | ((hdr[3] >> 6) & 0x03);
        if (sr_idx >= AAC_SAMPLE_RATES.length)
            return;

        info.parsed_from_file = true;
        info.container_format = "ADTS";
        info.codec = "AAC";
        info.display_codec = "AAC";
        info.compression = CompressionType.LOSSY;
        info.bit_depth = 0;
        info.sample_rate = AAC_SAMPLE_RATES[sr_idx];
        info.channels = ch_cfg == 7 ? 8 : ch_cfg;
        string[] profiles = { "AAC-Main", "AAC-LC", "AAC-SSR", "AAC-LTP" };
        info.codec_profile = profiles[profile_idx];
        if (info.file_size > (uint64) start_offset)
            info.audio_data_size = info.file_size - (uint64) start_offset;
    }

    private static void parse_ape_info (BufferedInputStream stream, AudioInfo info) throws Error {
        var hdr = new uint8[76];
        size_t got = 0;
        stream.read_all (hdr, out got);
        if (got < 32 || Memory.cmp (hdr, "MAC ", 4) != 0)
            return;

        info.parsed_from_file = true;
        info.container_format = "Monkey's Audio";
        info.codec = "APE";
        info.display_codec = "APE";
        info.compression = CompressionType.LOSSLESS;
        info.bitrate_mode = BitrateMode.VBR;

        uint16 version = read_uint16_le (hdr, 4);
        uint16 comp_level = 0;
        uint32 blocks_per_frame = 0;
        uint32 final_blocks = 0;
        uint32 total_frames = 0;
        if (version >= 3980 && got >= 76) {
            uint32 desc_len = read_uint32_le (hdr, 8);
            uint32 off = desc_len;
            if (off + 24 <= got) {
                comp_level = read_uint16_le (hdr, off);
                blocks_per_frame = read_uint32_le (hdr, off + 4);
                final_blocks = read_uint32_le (hdr, off + 8);
                total_frames = read_uint32_le (hdr, off + 12);
                info.bit_depth = read_uint16_le (hdr, off + 16);
                info.channels = read_uint16_le (hdr, off + 18);
                info.sample_rate = read_uint32_le (hdr, off + 20);
            }
        } else if (got >= 32) {
            comp_level = read_uint16_le (hdr, 6);
            info.channels = read_uint16_le (hdr, 10);
            info.sample_rate = read_uint32_le (hdr, 12);
            info.bit_depth = (read_uint16_le (hdr, 8) & 0x01) != 0 ? 8 : 16;
            total_frames = read_uint32_le (hdr, 24);
            final_blocks = read_uint32_le (hdr, 28);
            blocks_per_frame = version >= 3950 ? 294912 : (version >= 3900 ? 73728 : 9216);
        }

        switch (comp_level) {
            case 1000: info.codec_profile = "Fast"; break;
            case 2000: info.codec_profile = "Normal"; break;
            case 3000: info.codec_profile = "High"; break;
            case 4000: info.codec_profile = "Extra High"; break;
            case 5000: info.codec_profile = "Insane"; break;
        }
        if (total_frames > 0 && info.sample_rate > 0) {
            info.total_samples = (uint64) (total_frames - 1) * blocks_per_frame + final_blocks;
            info.duration_sec = (double) info.total_samples / (double) info.sample_rate;
        }
    }

    private const uint[] WV_SAMPLE_RATES = {
        6000, 8000, 9600, 11025, 12000, 16000, 22050, 24000,
        32000, 44100, 48000, 64000, 88200, 96000, 192000
    };

    private static void parse_wavpack_info (BufferedInputStream stream, AudioInfo info) throws Error {
        var hdr = new uint8[32];
        read_full (stream, hdr);
        if (Memory.cmp (hdr, "wvpk", 4) != 0)
            return;

        uint32 total_samples = read_uint32_le (hdr, 12);
        uint32 flags = read_uint32_le (hdr, 24);
        uint bytes_per_sample = (flags & 0x03) + 1;
        bool mono = (flags & 0x04) != 0;
        bool hybrid = (flags & 0x08) != 0;
        uint sr_idx = (flags >> 23) & 0x0F;

        info.parsed_from_file = true;
        info.container_format = "WavPack";
        info.codec = "WavPack";
        info.display_codec = "WavPack";
        info.compression = hybrid ? CompressionType.LOSSY : CompressionType.LOSSLESS;
        info.codec_profile = hybrid ? "Hybrid" : "Lossless";
        info.bit_depth = hybrid ? 0 : bytes_per_sample * 8;
        info.channels = mono ? 1 : 2;
        if (sr_idx < WV_SAMPLE_RATES.length)
            info.sample_rate = WV_SAMPLE_RATES[sr_idx];
        if (total_samples != 0xFFFFFFFFU && total_samples > 0 && info.sample_rate > 0) {
            info.total_samples = total_samples;
            info.duration_sec = (double) total_samples / (double) info.sample_rate;
        }
    }

    private static void parse_dsf_info (BufferedInputStream stream, AudioInfo info) throws Error {
        var hdr = new uint8[80];
        read_full (stream, hdr);
        if (Memory.cmp (hdr, "DSD ", 4) != 0 || Memory.cmp ((uint8*) hdr + 28, "fmt ", 4) != 0)
            return;

        info.parsed_from_file = true;
        info.container_format = "DSF";
        info.codec = "DSD";
        info.display_codec = "DSD";
        info.compression = CompressionType.LOSSLESS;
        info.bitrate_mode = BitrateMode.CBR;
        info.channels = read_uint32_le (hdr, 52);
        info.sample_rate = read_uint32_le (hdr, 56);
        info.bit_depth = read_uint32_le (hdr, 60);
        info.total_samples = read_uint64_le (hdr, 64);
        if (info.sample_rate > 0 && info.total_samples > 0) {
            info.duration_sec = (double) info.total_samples / (double) info.sample_rate;
            info.bitrate_bps = (double) info.sample_rate * info.channels * info.bit_depth;
        }
    }

    private static void parse_dff_info (BufferedInputStream stream, AudioInfo info) throws Error {
        var hdr = new uint8[16];
        read_full (stream, hdr);
        info.parsed_from_file = true;
        info.container_format = "DSDIFF";
        info.codec = "DSD";
        info.display_codec = "DSD";
        info.compression = CompressionType.LOSSLESS;
        info.bitrate_mode = BitrateMode.CBR;
        info.bit_depth = 1;
    }

    // Fallback: inspect encoded pad caps via GStreamer demux/parse ONLY (no audio decoder!)
    private static void parse_audio_gst_demux_info (File file, AudioInfo info) {
        if (!file.is_native ())
            return;
        var path = file.get_path ();
        if (path == null)
            return;

        dynamic Gst.Element? src = Gst.ElementFactory.make ("filesrc", "src");
        var tf = Gst.ElementFactory.make ("typefind", "tf");
        var sink = Gst.ElementFactory.make ("fakesink", "sink");
        var pipeline = new Gst.Pipeline ("audio-info-probe");
        if (src == null || tf == null || sink == null)
            return;

        ((!)src).location = (!)path;
        ((dynamic Gst.Element) (!)sink).sync = false;
        pipeline.add_many ((!)src, (!)tf, (!)sink);
        if (!((!)src).link ((!)tf) || !((!)tf).link ((!)sink))
            return;

        pipeline.set_state (Gst.State.PAUSED);
        var bus = pipeline.get_bus ();
        int64 deadline = get_monotonic_time () + 1500000; // 1.5s cap
        while (get_monotonic_time () < deadline) {
            var msg = bus.timed_pop (Gst.MSECOND * 50);
            if (msg == null)
                continue;
            var mtype = ((!)msg).type;
            if (mtype == Gst.MessageType.ASYNC_DONE || mtype == Gst.MessageType.ERROR || mtype == Gst.MessageType.EOS)
                break;
        }

        Gst.Caps? detected_caps = null;
        ((!)tf).get ("caps", out detected_caps);
        pipeline.set_state (Gst.State.NULL);

        if (detected_caps == null || ((!)detected_caps).is_empty ())
            return;

        unowned var st = ((!)detected_caps).get_structure (0);
        var media = st.get_name ();
        if (media == "audio/x-flac") {
            apply_demux_element_probe (file, "flacparse", info);
        } else if (media == "video/x-matroska" || media == "audio/x-matroska" || media == "video/webm" || media == "audio/webm") {
            info.container_format = media.contains ("webm") ? "WebM" : "Matroska";
            apply_demux_element_probe (file, "matroskademux", info);
        } else if (media == "video/x-ms-asf") {
            info.container_format = "ASF / WMA";
            apply_demux_element_probe (file, "asfdemux", info);
        } else if (media == "audio/x-musepack") {
            info.container_format = "Musepack";
            info.codec = "Musepack";
            info.display_codec = "MPC";
            info.compression = CompressionType.LOSSY;
        }
    }

    private static void apply_demux_element_probe (File file, string demux_name, AudioInfo info) {
        var path = file.get_path ();
        if (path == null)
            return;
        var demux = Gst.ElementFactory.make (demux_name, "demux");
        if (demux == null)
            return;
        dynamic Gst.Element? src = Gst.ElementFactory.make ("filesrc", "src");
        var sink = Gst.ElementFactory.make ("fakesink", "sink");
        var pipeline = new Gst.Pipeline ("demux-probe");
        if (src == null || sink == null)
            return;

        ((!)src).location = (!)path;
        ((dynamic Gst.Element) (!)sink).sync = false;
        pipeline.add_many ((!)src, (!)demux, (!)sink);
        if (!((!)src).link ((!)demux))
            return;

        Gst.Caps? audio_caps = null;
        Gst.Pad? linked_pad = null;
        ((!)demux).pad_added.connect ((pad) => {
            Gst.Caps? caps = pad.get_current_caps () ?? pad.query_caps (null);
            if (caps != null && !((!)caps).is_empty ()) {
                unowned var name = ((!)caps).get_structure (0).get_name ();
                if (name.has_prefix ("audio/") && linked_pad == null) {
                    var sink_pad = ((!)sink).get_static_pad ("sink");
                    if (sink_pad != null) {
                        pad.link ((!)sink_pad);
                        linked_pad = pad;
                    }
                    audio_caps = ((!)caps).copy ();
                }
            }
        });
        if (((!)demux).get_static_pad ("src") != null) {
            ((!)demux).link ((!)sink);
        }

        pipeline.set_state (Gst.State.PAUSED);
        var bus = pipeline.get_bus ();
        int64 deadline = get_monotonic_time () + 2000000;
        while (get_monotonic_time () < deadline) {
            var msg = bus.timed_pop (Gst.MSECOND * 50);
            if (msg == null) {
                continue;
            }
            var m = (!)msg;
            if (m.type == Gst.MessageType.TAG) {
                Gst.TagList? tags = null;
                m.parse_tag (out tags);
                if (tags != null)
                    info.merge_tags ((!)tags);
            } else if (m.type == Gst.MessageType.ASYNC_DONE) {
                int64 dur = 0;
                if (pipeline.query_duration (Gst.Format.TIME, out dur) && dur > 0 && info.duration_sec <= 0)
                    info.duration_sec = (double) dur / Gst.SECOND;
                var p = linked_pad ?? ((!)demux).get_static_pad ("src");
                if (p != null) {
                    var c = ((!)p).get_current_caps ();
                    if (c != null && !((!)c).is_empty ())
                        audio_caps = ((!)c).copy ();
                }
                break;
            } else if (m.type == Gst.MessageType.ERROR || m.type == Gst.MessageType.EOS) {
                break;
            }
        }
        pipeline.set_state (Gst.State.NULL);

        if (audio_caps != null && !((!)audio_caps).is_empty ()) {
            apply_caps_to_info ((!)audio_caps, info);
        }
    }

    private static void apply_caps_to_info (Gst.Caps caps, AudioInfo info) {
        unowned var st = caps.get_structure (0);
        var name = st.get_name ();
        if (info.codec.length == 0) {
            if (name == "audio/x-flac") {
                info.codec = "FLAC";
                info.display_codec = "FLAC";
                info.compression = CompressionType.LOSSLESS;
            } else if (name == "audio/x-opus") {
                info.codec = "Opus";
                info.display_codec = "Opus";
                info.compression = CompressionType.LOSSY;
            } else if (name == "audio/x-vorbis") {
                info.codec = "Vorbis";
                info.display_codec = "Vorbis";
                info.compression = CompressionType.LOSSY;
            } else if (name == "audio/x-alac") {
                info.codec = "ALAC";
                info.display_codec = "ALAC";
                info.compression = CompressionType.LOSSLESS;
            } else if (name == "audio/x-wma") {
                int wmaver = 0;
                st.get_int ("wmaversion", out wmaver);
                info.codec = wmaver == 3 ? "WMA Pro" : (wmaver == 4 ? "WMA Lossless" : "WMA");
                info.display_codec = info.codec;
                info.compression = wmaver == 4 ? CompressionType.LOSSLESS : CompressionType.LOSSY;
            } else if (name == "audio/mpeg") {
                int mv = 0, ly = 0;
                st.get_int ("mpegversion", out mv);
                st.get_int ("layer", out ly);
                if (mv == 4 || mv == 2) {
                    info.codec = "AAC";
                    info.display_codec = "AAC";
                } else {
                    info.codec = ly == 2 ? "MP2" : (ly == 1 ? "MP1" : "MP3");
                    info.display_codec = info.codec;
                }
                info.compression = CompressionType.LOSSY;
            } else if (name == "audio/x-ac3") {
                info.codec = "AC-3";
                info.display_codec = "AC-3";
                info.compression = CompressionType.LOSSY;
            } else if (name == "audio/x-eac3") {
                info.codec = "E-AC-3";
                info.display_codec = "E-AC-3";
                info.compression = CompressionType.LOSSY;
            } else if (name == "audio/x-raw") {
                info.codec = "PCM";
                info.display_codec = "PCM";
                info.compression = CompressionType.LOSSLESS;
            }
        }
        if (name == "audio/x-flac" && info.bit_depth == 0) {
            // Inspect FLAC STREAMINFO inside Matroska/Ogg streamheader caps if present
            unowned GLib.Value? sh_val = st.get_value ("streamheader");
            if (sh_val != null && Gst.ValueArray.get_size ((!)sh_val) > 0) {
                var arr_sz = Gst.ValueArray.get_size ((!)sh_val);
                for (uint i = 0; i < arr_sz; i++) {
                    unowned GLib.Value? item = Gst.ValueArray.get_value ((!)sh_val, i);
                    unowned Gst.Buffer? buf = (item != null && ((!)item).holds (typeof (Gst.Buffer)))
                        ? (Gst.Buffer?) ((!)item).get_boxed () : null;
                    if (buf != null) {
                        Gst.MapInfo map;
                        if (((!)buf).map (out map, Gst.MapFlags.READ)) {
                            if (map.size >= 42 && map.data[0] == 'f' && map.data[1] == 'L' && map.data[2] == 'a' && map.data[3] == 'C') {
                                parse_flac_streaminfo (map.data[8:42], info);
                            }
                            ((!)buf).unmap (map);
                        }
                    }
                }
            }
        }
        int rate = 0, ch = 0, depth = 0;
        if (info.sample_rate == 0 && st.get_int ("rate", out rate) && rate > 0)
            info.sample_rate = (uint) rate;
        if (info.channels == 0 && st.get_int ("channels", out ch) && ch > 0)
            info.channels = (uint) ch;
        if (info.compression == CompressionType.LOSSLESS && info.bit_depth == 0) {
            if (st.get_int ("depth", out depth) && depth > 0)
                info.bit_depth = (uint) depth;
        }
    }

    public static string format_sample_rate (uint hz) {
        if (hz == 0)
            return "";
        if (hz >= 1000000) {
            double mhz = (double) hz / 1000000.0;
            return trim_decimal (format_decimal (mhz, 2)) + " MHz";
        }
        if (hz >= 1000) {
            if (hz % 1000 == 0)
                return @"$(hz / 1000) kHz";
            double khz = (double) hz / 1000.0;
            return trim_decimal (format_decimal (khz, 3)) + " kHz";
        }
        return @"$hz Hz";
    }

    public static string format_bitrate_kbps (double bps, bool approx = false) {
        if (bps <= 0)
            return "";
        var kbps = (uint64) (bps / 1000.0 + 0.5);
        if (kbps == 0)
            kbps = 1;
        var num = format_uint64_commas (kbps);
        return approx ? @"~$num kbps" : @"$num kbps";
    }

    public static string format_uint64_commas (uint64 value) {
        var raw = value.to_string ();
        var len = raw.length;
        if (len <= 3)
            return raw;
        var sb = new StringBuilder.sized (len + (len - 1) / 3);
        for (int i = 0; i < len; i++) {
            if (i > 0 && (len - i) % 3 == 0)
                sb.append_c (',');
            sb.append_c (raw[i]);
        }
        return sb.str;
    }

    public static string format_channels_short (uint channels) {
        switch (channels) {
            case 0: return "";
            case 1: return _("Mono");
            case 2: return _("Stereo");
            case 3: return "2.1";
            case 4: return "Quad";
            case 5: return "5.0";
            case 6: return "5.1";
            case 7: return "6.1";
            case 8: return "7.1";
            default: return @"$(channels) ch";
        }
    }

    public static string format_duration_precise (double seconds) {
        if (seconds <= 0)
            return "";
        int total_ms = (int) (seconds * 1000.0 + 0.5);
        int hours = total_ms / 3600000;
        int rem = total_ms % 3600000;
        int mins = rem / 60000;
        rem %= 60000;
        int secs = rem / 1000;
        int ms = rem % 1000;
        if (hours > 0)
            return "%d:%02d:%02d.%03d".printf (hours, mins, secs, ms);
        return "%d:%02d.%03d".printf (mins, secs, ms);
    }

    private static string format_wave_channel_mask (uint32 mask) {
        string[] names = {
            "FL", "FR", "FC", "LFE", "BL", "BR", "FLC", "FRC",
            "BC", "SL", "SR", "TC", "TFL", "TFC", "TFR", "TBL", "TBC", "TBR"
        };
        var parts = new GenericArray<string> (8);
        for (int i = 0; i < names.length; i++) {
            if ((mask & (1U << i)) != 0)
                parts.add (names[i]);
        }
        return join_parts (parts, ", ");
    }

    private static string format_vorbis_channel_layout (uint channels) {
        switch (channels) {
            case 1: return "FC";
            case 2: return "FL, FR";
            case 3: return "FL, FC, FR";
            case 4: return "FL, FR, BL, BR";
            case 5: return "FL, FC, FR, BL, BR";
            case 6: return "FL, FC, FR, BL, BR, LFE";
            case 7: return "FL, FC, FR, SL, SR, BC, LFE";
            case 8: return "FL, FC, FR, SL, SR, BL, BR, LFE";
            default: return "";
        }
    }

    private static string format_decimal (double value, int decimals) {
        char buf[64];
        value.format (buf, @"%.$(decimals)f");
        return (string) buf;
    }

    private static string format_db (double value) {
        var s = format_decimal (value, 2);
        return (value > 0 ? "+" : "") + s + " dB";
    }

    private static string trim_decimal (string s) {
        if (!s.contains ("."))
            return s;
        int end = s.length;
        while (end > 0 && s[end - 1] == '0')
            end--;
        if (end > 0 && s[end - 1] == '.')
            end--;
        return s.substring (0, end);
    }

    private static string join_parts (GenericArray<string> parts, string sep) {
        var sb = new StringBuilder ();
        for (var i = 0; i < parts.length; i++) {
            if (i > 0)
                sb.append (sep);
            sb.append (parts[i]);
        }
        return sb.str;
    }
}
