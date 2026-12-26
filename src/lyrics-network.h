#pragma once
#include <glib.h>
gboolean g4_lyrics_helper_start(void);
gchar *g4_lyrics_lookup(const gchar *title, const gchar *artist, const gchar *album, const gchar *isrc, gint duration);
gchar *g4_lyrics_select_match(const gchar *json,const gchar *title,const gchar *artist,const gchar *album,gint duration,gboolean synced_only);
gchar *g4_lyrics_ttml_to_lrc(const gchar *xml,gint duration);
gchar *g4_lyrics_better_ttml_to_lrc(const gchar *xml,gint duration);
gchar *g4_lyrics_qrc_to_lrc(const gchar *xml,gint duration);
gchar *g4_lyrics_red_match(const gchar *json,const gchar *title,const gchar *artist,const gchar *album,gint duration);
gchar *g4_provider_read(gboolean contact);
gchar *g4_provider_import(const gchar *path);
gboolean g4_provider_save(gboolean contact,const gchar *value);
gchar *g4_lyrics_netease_match(const gchar *json,const gchar *title,const gchar *artist,const gchar *album,gint duration);
gchar *g4_lyrics_yrc_to_lrc(const gchar *text,gint duration);
gchar *g4_lyrics_netease_parse(const gchar *json,gint duration);
gchar *g4_lyrics_kugou_match(const gchar *json,const gchar *title,const gchar *artist,gint duration);
gchar *g4_lyrics_kugou_parse(const gchar *json);
