#include <glib.h>
#include <curl/curl.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>
#include "provider-settings.inc"
int main(void) {
    g_autofree gchar *root=g_dir_make_tmp("g4-provider-XXXXXX",NULL);
    g_assert_nonnull(root);
    g_setenv("XDG_CONFIG_HOME",root,TRUE);
    g_assert_null(g4_provider_read(FALSE));
    g_assert_true(g4_provider_save(FALSE,"example-test-value"));
    g_autofree gchar *path=provider_path(FALSE);
    struct stat st;
    g_assert_cmpint(stat(path,&st),==,0);
    g_assert_cmpint(st.st_mode&0777,==,0600);
    g_autofree gchar *saved=g4_provider_read(FALSE);
    g_assert_cmpstr(saved,==,"example-test-value");
    g_assert_false(g4_provider_save(FALSE,"first\r\nsecond"));
    g_assert_false(g4_provider_save(TRUE,"invalid"));
    g_assert_true(g4_provider_save(TRUE,"example@example.org"));
    g_autofree gchar *contact=g4_provider_read(TRUE);
    g_assert_cmpstr(contact,==,"example@example.org");
    struct curl_slist *h=provider_headers("https://api.betterlyrics.org/getLyrics?s=test",saved);
    g_assert_nonnull(h);
    g_assert_cmpstr(h->data,==,"X-API-Key: example-test-value");
    curl_slist_free_all(h);
    g_assert_null(provider_headers("https://lrc.red/search.json?q=test",saved));
    h=provider_headers("https://api.betterlyrics.org/qq/getLyrics?s=test",saved);
    g_assert_nonnull(h);curl_slist_free_all(h);
    g_assert_null(provider_headers("https://music.163.com/api/song/lyric?id=1",saved));
    g_assert_null(provider_headers("https://lyrics.kugou.com/search?keyword=test",saved));
    g_assert_null(provider_headers("https://api.betterlyrics.org.invalid/getLyrics?s=test",saved));
    g_assert_true(g4_provider_save(FALSE,""));
    g_assert_true(g4_provider_save(TRUE,""));
    g_assert_null(g4_provider_read(FALSE));
    g_assert_true(g_file_set_contents(path,"import-test\n",-1,NULL));
    g_autofree gchar *imported=g4_provider_import(path);
    g_assert_cmpstr(imported,==,"import-test");
    g_assert_true(g_file_set_contents(path,"line1\nline2",-1,NULL));
    g_assert_null(g4_provider_import(path));
    g_unlink(path);
    g_autofree gchar *dir=g_path_get_dirname(path);
    g_autofree gchar *parent=g_path_get_dirname(dir);
    g_rmdir(dir);g_rmdir(parent);g_rmdir(root);
    return 0;
}
