#include "lyrics-network.h"
#include "offline.h"
#include <glib.h>
#include <stdio.h>
int main(void) {
    const char *fixture = "["
      "{\"trackName\":\"Imaginary Song\",\"artistName\":\"Example Artist\",\"duration\":180,\"plainLyrics\":\"test plain\"},"
      "{\"trackName\":\"Imaginary Song\",\"artistName\":\"Example Artist\",\"duration\":182,\"syncedLyrics\":\"[00:01]test synced\"},"
      "{\"trackName\":\"Imaginary Song\",\"artistName\":\"Wrong Artist\",\"duration\":180,\"syncedLyrics\":\"wrong artist\"},"
      "{\"trackName\":\"Imaginary Song (Live)\",\"artistName\":\"Example Artist\",\"duration\":180,\"syncedLyrics\":\"wrong version\"},"
      "{\"trackName\":\"Imaginary Song\",\"artistName\":\"Example Artist\",\"duration\":195,\"syncedLyrics\":\"wrong length\"}]";
    gchar *match=g4_lyrics_select_match(fixture,"Imaginary Song (From Film)","Example Artist, Another Artist","Film",180,TRUE);
    g_assert_cmpstr(match,==,"[00:01]test synced");g_free(match);
    g_assert_null(g4_lyrics_select_match(fixture,"Imaginary Song","Example Artist","Film",165,FALSE));
    g_assert_null(g4_lyrics_select_match(fixture,"Imaginary Song","Unrelated","Film",180,FALSE));
    g_assert_null(g4_lyrics_select_match(fixture,"Imaginary Song (Acoustic)","Example Artist","Film",180,FALSE));
    puts("Relaxed title and artist matching prefers synced lyrics and rejects unrelated recordings");
    gchar *ttml=g4_lyrics_ttml_to_lrc("<tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='00:00:01.250'><span>Sample </span><span>one</span></p><p begin='0:02.50'>Sample &amp; two</p></div></body></tt>",3);
    g_assert_cmpstr(ttml,==,"[00:01.250]Sample one\n[00:02.500]Sample & two\n");g_free(ttml);
    g_assert_null(g4_lyrics_ttml_to_lrc("<tt><body><p begin='0:10'>Too late</p></body></tt>",3));
    g_assert_null(g4_lyrics_ttml_to_lrc("<!DOCTYPE x [<!ENTITY x SYSTEM 'file:///etc/passwd'>]><tt/>",3));
    puts("TTML line conversion and unsafe XML rejection passed");
    ttml=g4_lyrics_ttml_to_lrc("<tt><body><div><p begin='1.0s'><span begin='1.0s' end='1.4s'>Test</span> <span begin='1.4s' end='1.9s'>word</span><span ttm:role='x-bg'>ignore</span></p><p begin='2s'>Second</p></div></body></tt>",3);
    g_assert_cmpstr(ttml,==,"[00:01.000]<1000,1400>Test<-> <1400,1900>word<->\n[00:02.000]Second\n");g_free(ttml);
    gchar *qrc=g4_lyrics_qrc_to_lrc("<QrcInfos><LyricInfo><Lyric_1 LyricContent='[1000,900]One (1000,400)two(1400,500)\n[2000,500]Again(2000,500)'/></LyricInfo></QrcInfos>",4);
    g_assert_cmpstr(qrc,==,"[00:01.000]<1000,1400>One <-><1400,1900>two<->\n[00:02.000]<2000,2500>Again<->\n");g_free(qrc);
    const gchar *red="{\"hits\":[{\"title\":\"Imaginary Song\",\"artist\":\"Example Artist\",\"album\":\"Film\",\"duration\":180,\"isrc\":\"USAAA0000001\"},{\"title\":\"Imaginary Song\",\"artist\":\"Example Artist\",\"duration\":199,\"isrc\":\"USAAA0000002\"}]}";
    gchar *id=g4_lyrics_red_match(red,"Imaginary Song","Example Artist","Film",180);
    g_assert_cmpstr(id,==,"USAAA0000001");g_free(id);
    g_assert_null(g4_lyrics_red_match(red,"Imaginary Song","Example Artist","",195));
    puts("TTML syllable timing, QRC word timing, strict LRC.RED recording match passed");
    if (!g4_lyrics_helper_start()) return 1;
    if (!g4_enable_offline_mode()) return 2;
    /* Empty track/artist are rejected inside the worker before any request. */
    gchar *s = g4_lyrics_lookup("", "Test", "", "", 6);
    if (s) {g_free(s); return 3;}
    s = g4_lyrics_lookup("Test", "", "", "", 6);
    if (s) {g_free(s); return 4;}
    puts("Local helper IPC works after offline filter; invalid requests make no network call");
    return 0;
}
