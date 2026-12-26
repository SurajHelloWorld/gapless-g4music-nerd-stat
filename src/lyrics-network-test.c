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
    /* Provider TTML variants from the uploaded implementation's format. */
    ttml=g4_lyrics_ttml_to_lrc("<tt><body><div><p end='2.5'><span><span begin='1.0' end='1.5'>First </span><span begin='1.5' dur='500ms'>नमस्ते</span></span><span ttm:role='x-roman'>skip</span></p><p begin='3.0' end='4.0'><span begin='3.0'>Second </span><span begin='3.5'>line</span></p></div></body></tt>",5);
    g_assert_cmpstr(ttml,==,"[00:01.000]<1000,1500>First <-><1500,2000>नमस्ते<->\n[00:03.000]<3000,3500>Second <-><3500,4000>line<->\n");g_free(ttml);
    ttml=g4_lyrics_ttml_to_lrc("<tt><body><p><span begin='1.25' end='1.75'>Single line</span></p></body></tt>",3);
    g_assert_cmpstr(ttml,==,"[00:01.250]<1250,1750>Single line<->\n");g_free(ttml);
    g_assert_null(g4_lyrics_ttml_to_lrc("<tt><head><span begin='1'>metadata</span></head><body><p>Untimed only</p></body></tt>",3));
    puts("TTML missing paragraph timing, bare seconds, nested spans and duration passed");
    /* Better Lyrics paragraphs can share a broad start despite real word positions.
     * Preserve the direct LRC.RED parsing path and use word starts for Better Lyrics. */
    const gchar *bxml="<tt><body><p begin='0' end='2'><span begin='1' end='1.5'>One</span></p><p begin='0' end='4'><span begin='3' end='3.5'>Two</span></p></body></tt>";
    ttml=g4_lyrics_better_ttml_to_lrc(bxml,5);
    g_assert_cmpstr(ttml,==,"[00:01.000]<1000,1500>One<->\n[00:03.000]<3000,3500>Two<->\n");g_free(ttml);
    ttml=g4_lyrics_ttml_to_lrc(bxml,5);
    g_assert_cmpstr(ttml,==,"[00:00.000]<1000,1500>One<->\n[00:00.000]<3000,3500>Two<->\n");g_free(ttml);
    gchar *qrc=g4_lyrics_qrc_to_lrc("<QrcInfos><LyricInfo><Lyric_1 LyricContent='[1000,900]One (1000,400)two(1400,500)\n[2000,500]Again(2000,500)'/></LyricInfo></QrcInfos>",4);
    g_assert_cmpstr(qrc,==,"[00:01.000]<1000,1400>One <-><1400,1900>two<->\n[00:02.000]<2000,2500>Again<->\n");g_free(qrc);
    const gchar *red="{\"hits\":[{\"title\":\"Imaginary Song\",\"artist\":\"Example Artist\",\"album\":\"Film\",\"duration\":180,\"isrc\":\"USAAA0000001\"},{\"title\":\"Imaginary Song\",\"artist\":\"Example Artist\",\"duration\":199,\"isrc\":\"USAAA0000002\"}]}";
    gchar *id=g4_lyrics_red_match(red,"Imaginary Song","Example Artist","Film",180);
    g_assert_cmpstr(id,==,"USAAA0000001");g_free(id);
    g_assert_null(g4_lyrics_red_match(red,"Imaginary Song","Example Artist","",195));
    puts("TTML syllable timing, QRC word timing, strict LRC.RED recording match passed");
    const gchar *ne="{\"result\":{\"songs\":[{\"id\":31,\"name\":\"Imaginary Song (Live)\",\"duration\":180000,\"artists\":[{\"name\":\"Example Artist\"}]},{\"id\":32,\"name\":\"Imaginary Song\",\"duration\":180000,\"artists\":[{\"name\":\"Wrong Artist\"}]},{\"id\":33,\"name\":\"Imaginary Song\",\"duration\":200000,\"artists\":[{\"name\":\"Example Artist\"}]},{\"id\":12345678901,\"name\":\"Imaginary Song\",\"duration\":180100,\"artists\":[{\"name\":\"Example Artist\"}],\"album\":{\"name\":\"Film\"}}]}}";
    id=g4_lyrics_netease_match(ne,"Imaginary Song (From Film)","Example Artist, Another Artist","Film",180);
    g_assert_cmpstr(id,==,"12345678901");g_free(id);
    g_assert_null(g4_lyrics_netease_match(ne,"Imaginary Song","Example Artist","Film",170));
    const gchar *yrc="[1000,900](1000,400,0)Test (1400,500,0)word\n[2000,500](2000,500,0)नमस्ते";
    gchar *y=g4_lyrics_yrc_to_lrc(yrc,4);
    g_assert_cmpstr(y,==,"[00:01.000]<1000,1400>Test <-><1400,1900>word<->\n[00:02.000]<2000,2500>नमस्ते<->\n");g_free(y);
    g_assert_null(g4_lyrics_yrc_to_lrc("[1000,100](99000,5,0)wrong\n[2000,100](99000,5,0)wrong",4));
    y=g4_lyrics_netease_parse("{\"yrc\":{\"lyric\":\"[1000,900](1000,400,0)One (1400,500,0)two\\n[2000,500](2000,500,0)Three\"},\"lrc\":{\"lyric\":\"[00:01]Fallback\"}}",4);
    g_assert_nonnull(y);g_assert_nonnull(strstr(y,"<1000,1400>"));g_free(y);
    y=g4_lyrics_netease_parse("{\"lrc\":{\"lyric\":\"[00:01]Fallback\"}}",4);
    g_assert_cmpstr(y,==,"[00:01]Fallback");g_free(y);
    const gchar *kg="{\"candidates\":[{\"id\":\"1\",\"accesskey\":\"bad&url=http\",\"song\":\"Imaginary Song\",\"singer\":\"Example Artist\",\"duration\":180000},{\"id\":\"2\",\"accesskey\":\"test_token\",\"song\":\"Imaginary Song\",\"singer\":\"Example Artist\",\"duration\":181000}]}";
    id=g4_lyrics_kugou_match(kg,"Imaginary Song","Example Artist",180);
    g_assert_cmpstr(id,==,"id=2&accesskey=test_token");g_free(id);
    g_assert_null(g4_lyrics_kugou_match(kg,"Imaginary Song","Wrong Artist",180));
    g_autofree gchar *b64=g_base64_encode((const guchar*)"[00:01]Test",11);
    g_autofree gchar *kg_json=g_strdup_printf("{\"content\":\"%s\"}",b64);
    y=g4_lyrics_kugou_parse(kg_json);g_assert_cmpstr(y,==,"[00:01]Test");g_free(y);
    puts("NetEase strict recording matching, YRC word timing, LRC and KuGou fallback passed");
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
