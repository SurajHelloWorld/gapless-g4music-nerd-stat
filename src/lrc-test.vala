[CCode (cheader_filename = "lyrics-network.h", cname = "g4_lyrics_ttml_to_lrc")]
public extern string? test_ttml_to_lrc (string xml, int duration);

int main () {
    var doc = G4.LyricsDocument.parse ("[ar:Test]\n[00:01.20][00:05.500]First\n[00:03.02]Second\n[offset:+100]\n[00:08.00]\n");
    assert (doc.synced && doc.lines.length == 4);
    assert (doc.lines[0].time_ms == 1300 && doc.lines[1].time_ms == 3120);
    assert (doc.lines[2].time_ms == 5600 && doc.lines[3].time_ms == 8100);
    assert (doc.active_at (1299) == -1 && doc.active_at (1300) == 0);
    assert (doc.active_at (5599) == 1 && doc.active_at (5600) == 2 && doc.active_at (9999) == 3);
    var plain = G4.LyricsDocument.parse ("Original test line\nSecond test line");
    assert (!plain.synced && plain.lines.length == 2 && plain.active_at (10000) == -1);
    var empty = G4.LyricsDocument.parse ("[offset:-100]\n");
    assert (empty.lines.length == 0);
    var karaoke = G4.LyricsDocument.parse ("[00:01.000]<1000,1500>नमस्ते<-> <1500,2000>world<->\n[00:02.500]A normal line\n[offset:+100]");
    assert (karaoke.word_synced && karaoke.quality == 3 && karaoke.lines.length == 2);
    assert (karaoke.lines[0].text == "नमस्ते world" && karaoke.lines[0].words.length == 2);
    assert (karaoke.lines[0].words[0].start_byte == 0);
    assert (karaoke.lines[0].words[0].end_byte == "नमस्ते".length);
    assert (karaoke.lines[0].words[1].start_byte == "नमस्ते ".length);
    assert (karaoke.lines[0].words[0].begin_ms == 1100 && karaoke.lines[0].words[0].end_ms == 1600);
    assert (karaoke.lines[0].words[0].progress (1100) == 0 && karaoke.lines[0].words[0].progress (1350) == 0.5 && karaoke.lines[0].words[0].progress (1600) == 1);
    var enhanced = G4.LyricsDocument.parse ("[00:01.00]<00:01.00>Hello <00:01.50>world<00:02.00>");
    assert (enhanced.word_synced && enhanced.lines[0].text == "Hello world" && enhanced.lines[0].words.length == 2);
    var attrs = karaoke.lines[0].highlight (1350);
    var iter = attrs.get_iterator ();
    unowned Pango.Attribute? alpha = iter.get (Pango.AttrType.FOREGROUND_ALPHA);
    assert (alpha != null);
    assert (((Pango.AttrInt)alpha).value > 24000 && ((Pango.AttrInt)alpha).value < 65535);
    // Exercise the actual production decoder all the way to the display
    // model, not a preconverted timestamp fixture.
    var converted = test_ttml_to_lrc ("<tt><body><p end='2.5'><span begin='1.0'>Test </span><span begin='1.5' end='2.0'>नमस्ते</span></p><p begin='3.00'><span begin='3.00' end='3.5'>Next</span></p></body></tt>", 5);
    assert (converted != null);
    var live = G4.LyricsDocument.parse ((!)converted);
    assert (live.synced && live.word_synced && live.quality == 3);
    assert (live.lines[0].text == "Test नमस्ते" && live.lines[0].words.length == 2);
    assert (live.active_at (999) == -1 && live.active_at (1000) == 0 && live.active_at (2999) == 0 && live.active_at (3000) == 1);
    assert (live.lines[0].words[0].progress (1250) == 0.5);
    assert (live.lines[0].following_word (900) == 0 && live.lines[0].following_word (1499) == 0 && live.lines[0].following_word (1500) == 1 && live.lines[0].following_word (2999) == 1);
    assert (live.lines[0].words[1].progress (1750) == 0.5);
    assert (live.lines[0].words[1].start_byte == "Test ".length);
    var first_attrs = live.lines[0].highlight (1000);
    var first_iter = first_attrs.get_iterator ();
    var later_attrs = live.lines[0].highlight (1250);
    var later_iter = later_attrs.get_iterator ();
    unowned Pango.Attribute? first_alpha = first_iter.get (Pango.AttrType.FOREGROUND_ALPHA);
    unowned Pango.Attribute? later_alpha = later_iter.get (Pango.AttrType.FOREGROUND_ALPHA);
    assert (first_alpha != null && later_alpha != null);
    assert (((Pango.AttrInt)later_alpha).value > ((Pango.AttrInt)first_alpha).value);
    stdout.printf ("Production TTML to timed lyrics to changing Pango highlight passed\n");
    stdout.printf ("Word timing, progress, offset and UTF-8 byte indices passed\n");
    stdout.printf ("LRC timestamps, sorting, offsets, repeated time tags, seeking and plain lyrics passed\n");
    return 0;
}
