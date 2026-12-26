/* Exercise the actual linked GstPlayer with a synthetic local audio file. */
#include <gst/gst.h>
#include <glib.h>
typedef struct _G4GstPlayer G4GstPlayer;
extern G4GstPlayer *g4_gst_player_new(void);
extern void g4_gst_player_set_uri(G4GstPlayer*,const gchar*);
extern void g4_gst_player_set_state(G4GstPlayer*,GstState);
extern void g4_gst_player_set_audio_sink(G4GstPlayer*,const gchar*);
extern GstClockTime g4_gst_player_duration_for_uri(G4GstPlayer*,const gchar*);
extern gboolean g4_gst_player_is_current_stream(G4GstPlayer*,const gchar*);
static guint events;
static void duration_changed(G4GstPlayer *p,GstClockTime d,gpointer data) {
    if(GST_CLOCK_TIME_IS_VALID(d) && d>0) events++;
}
int main(int argc,char **argv) {
    gst_init(&argc,&argv);
    if(argc!=2) return 2;
    GstPluginFeature *feature = GST_PLUGIN_FEATURE(gst_element_factory_find("fakesink"));
    if(!feature) return 3;
    gst_plugin_feature_set_rank(feature,GST_RANK_PRIMARY+10);
    gst_object_unref(feature);
    G4GstPlayer *p=g4_gst_player_new();
    g4_gst_player_set_audio_sink(p,"fakesink");
    gchar *uri=gst_filename_to_uri(argv[1],NULL);
    g_signal_connect(p,"duration-changed",G_CALLBACK(duration_changed),NULL);
    g4_gst_player_set_uri(p,uri);
    g4_gst_player_set_state(p,GST_STATE_PAUSED);
    gint64 deadline=g_get_monotonic_time()+8*G_TIME_SPAN_SECOND;
    while(!events && g_get_monotonic_time()<deadline) {
        while(g_main_context_iteration(NULL,FALSE)) {}
        g_usleep(10000);
    }
    gchar *copy=g_strdup(uri); /* different storage, same URI */
    GstClockTime d=g4_gst_player_duration_for_uri(p,copy);
    gboolean match=g4_gst_player_is_current_stream(p,copy);
    GstClockTime wrong=g4_gst_player_duration_for_uri(p,"file:///wrong-track.flac");
    g_print("duration events: %u; current stream match: %d; late query: %.3f s; unrelated URI rejected: %d\n",events,match,(double)d/GST_SECOND,wrong==GST_CLOCK_TIME_NONE);
    gboolean ok=events>0 && match && GST_CLOCK_TIME_IS_VALID(d) && d>0 && d<60*GST_SECOND && wrong==GST_CLOCK_TIME_NONE;
    g4_gst_player_set_state(p,GST_STATE_NULL);
    g_free(copy);g_free(uri);g_object_unref(p);
    return ok?0:1;
}
