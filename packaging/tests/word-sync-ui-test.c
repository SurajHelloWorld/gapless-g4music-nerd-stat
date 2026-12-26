/* Test the actual player window with a deliberately isolated X11 test
 * entry point. Production main and its network filter are unchanged. */
#include <gtk/gtk.h>
#include <gst/gst.h>
#include <adwaita.h>
typedef struct _G4Application G4Application;
extern G4Application *g4_application_new(void);
typedef struct _G4GstPlayer G4GstPlayer;
typedef struct _G4Music G4Music;
extern G4GstPlayer *g4_application_get_player(G4Application*);
extern void g4_application_set_current_music(G4Application*,G4Music*);
extern G4Music *g4_music_new_titled(const gchar*,const gchar*);
extern void g4_gst_player_set_audio_sink(G4GstPlayer*,const gchar*);
static gint requests;
static gint request_duration;
static gchar *fixture_uri;
/* The UI test replaces only the HTTP bridge, not the player, parser,
 * drawer, or production packaging. No actual network is used. */
gboolean g4_lyrics_helper_start(void) { return TRUE; }
gchar *g4_lyrics_lookup(const gchar *title,const gchar *artist,const gchar *album,const gchar *isrc,gint duration) {
    g_atomic_int_set(&request_duration,duration);
    g_atomic_int_inc(&requests);
    return g_strdup("[g4-source:Better Lyrics]\n[00:00.00]The stars begin to glow\n[00:01.00]<1000,1500>A quiet <-><1500,1900>river carries us<->\n[00:02.00]Home beneath the morning sky\n");
}

static GtkApplication *app;
static GtkWindow *window;
static GtkWidget *lyrics,*cover,*toggle,*leaflet;
static int base_leaflet_width;
static int base_width, expanded_width;
static int result=1;
static gboolean restore_open;
static GSettings *prefs;
static GtkWidget *target_line;
static GtkWidget *find_type(GtkWidget *root,const char *name) {
    if(g_str_equal(G_OBJECT_TYPE_NAME(root),name)) return root;
    for(GtkWidget *c=gtk_widget_get_first_child(root);c;c=gtk_widget_get_next_sibling(c)){
        GtkWidget *found=find_type(c,name); if(found) return found;
    }
    return NULL;
}
static GtkWidget *find_line(GtkWidget *root,const char *text) {
    if(GTK_IS_BUTTON(root) && gtk_widget_has_css_class(root,"lyric-line")){
        GtkWidget *child=gtk_button_get_child(GTK_BUTTON(root));
        if(GTK_IS_LABEL(child) && g_strcmp0(gtk_label_get_text(GTK_LABEL(child)),text)==0) return root;
    }
    for(GtkWidget *c=gtk_widget_get_first_child(root);c;c=gtk_widget_get_next_sibling(c)){
        GtkWidget *found=find_line(c,text); if(found) return found;
    }
    return NULL;
}
static GtkWidget *find_cover(GtkWidget *root) {
    if(GTK_IS_IMAGE(root) && gtk_widget_has_css_class(root,"now-playing-cover")) return root;
    for(GtkWidget *c=gtk_widget_get_first_child(root);c;c=gtk_widget_get_next_sibling(c)){
        GtkWidget *found=find_cover(c); if(found) return found;
    }
    return NULL;
}
static GtkWidget *find_toggle(GtkWidget *root) {
    if(GTK_IS_TOGGLE_BUTTON(root) && g_strcmp0(gtk_button_get_icon_name(GTK_BUTTON(root)),"media-view-subtitles-symbolic")==0) return root;
    for(GtkWidget *c=gtk_widget_get_first_child(root);c;c=gtk_widget_get_next_sibling(c)){
        GtkWidget *found=find_toggle(c); if(found) return found;
    }
    return NULL;
}
extern void g4_play_bar_set_track(gpointer bar,const gchar *uri);
extern void g4_play_bar_offer_duration(gpointer bar,const gchar *uri,gdouble sec,gboolean exact);
static gboolean check_duration(void) {
    GtkWidget *bar=find_type(GTK_WIDGET(window),"G4PlayBar");
    GtkWidget *scale=bar?find_type(bar,"GtkScale"):NULL;
    if(!scale)return FALSE;
    GtkAdjustment *adj=gtk_range_get_adjustment(GTK_RANGE(scale));
    g4_play_bar_set_track(bar,"file:///duration-test-new.flac");
    gboolean reset=gtk_adjustment_get_upper(adj)==0;
    g4_play_bar_offer_duration(bar,"file:///old-track.flac",99,TRUE);
    gboolean ignored=gtk_adjustment_get_upper(adj)==0;
    g4_play_bar_offer_duration(bar,"file:///duration-test-new.flac",4.75,TRUE);
    gboolean fractional=gtk_adjustment_get_upper(adj)==4.75;
    g_print("Duration reset=%d stale metadata ignored=%d exact fractional seek duration=%d\n",reset,ignored,fractional);
    return reset&&ignored&&fractional;
}
static gboolean check_closed(gpointer data) {
    int closed_width=gtk_widget_get_width(GTK_WIDGET(window));
    g_print("closed: width=%d, lyrics mapped=%d, cover mapped=%d\n",closed_width,gtk_widget_get_mapped(lyrics),gtk_widget_get_mapped(cover));
    if(!g_settings_get_boolean(prefs,"lyrics-visible") && !gtk_widget_get_mapped(lyrics) && gtk_widget_get_mapped(cover) && abs(closed_width-expanded_width)<=4 && abs(expanded_width-base_width)<=12 && g_atomic_int_get(&requests)==1 && check_duration()) result=0;
    g_application_quit(G_APPLICATION(app));
    return G_SOURCE_REMOVE;
}
static gboolean check_seek(gpointer data) {
    gboolean active=gtk_widget_has_css_class(target_line,"lyric-active");
    g_print("click-to-seek: second timed line highlighted=%d\n",active);
    GtkWidget *child=gtk_button_get_child(GTK_BUTTON(target_line));
    PangoAttrList *attrs=gtk_label_get_attributes(GTK_LABEL(child));
    GSList *items=attrs?pango_attr_list_get_attributes(attrs):NULL;
    guint count=0;
    for(GSList *it=items;it;it=it->next) {
        PangoAttribute *attr=it->data;
        if(attr->klass->type==PANGO_ATTR_FOREGROUND_ALPHA && attr->end_index>attr->start_index) count++;
    }
    g_slist_free_full(items,(GDestroyNotify)pango_attribute_destroy);
    g_print("Word-level Pango alpha ranges on active line: %u\n",count);
    if(!active||count!=2){g_application_quit(G_APPLICATION(app));return G_SOURCE_REMOVE;}
    gtk_toggle_button_set_active(GTK_TOGGLE_BUTTON(toggle),FALSE);
    g_timeout_add(800,check_closed,NULL);
    return G_SOURCE_REMOVE;
}
static gboolean check_open(gpointer data) {
    expanded_width=gtk_widget_get_width(GTK_WIDGET(window));
    target_line=find_line(lyrics,"A quiet river carries us");
    gboolean checkbox=find_type(lyrics,"GtkCheckButton")!=NULL;
    GtkWidget *first=find_line(lyrics,"The stars begin to glow");
    int top=first?gtk_widget_get_margin_top(gtk_widget_get_parent(first)):-1;
    g_print("lyric top margin=%d; remembered open=%d; saved base width=%d\n",top,g_settings_get_boolean(prefs,"lyrics-visible"),g_settings_get_int(prefs,"width"));
    if(top<0||top>16||!g_settings_get_boolean(prefs,"lyrics-visible")){g_application_quit(G_APPLICATION(app));return G_SOURCE_REMOVE;}
    g_print("open: width=%d, lyrics mapped=%d, cover mapped=%d, checkboxes=%d, automatic lookup requests=%d, request duration=%d, line=%p\n",expanded_width,gtk_widget_get_mapped(lyrics),gtk_widget_get_mapped(cover), checkbox,g_atomic_int_get(&requests),g_atomic_int_get(&request_duration),target_line);
    GtkWidget *play=find_type(GTK_WIDGET(window),"G4PlayPanel");
    int cover_size=gtk_image_get_pixel_size(GTK_IMAGE(cover));
    g_print("Cover requested size=%d, player width=%d\n",cover_size,gtk_widget_get_width(play));
    if(cover_size<280 || cover_size>gtk_widget_get_width(play)){g_application_quit(G_APPLICATION(app));return G_SOURCE_REMOVE;}
    g_print("main library/player width: %d -> %d\n",base_leaflet_width,gtk_widget_get_width(leaflet));
    graphene_rect_t bounds;
    gboolean contained=gtk_widget_compute_bounds(lyrics,GTK_WIDGET(window),&bounds) && bounds.origin.x>=0 && bounds.origin.x+bounds.size.width<=expanded_width+1;
    g_print("Drawer fully inside window=%d\n",contained);
    if(!contained || !gtk_widget_get_mapped(lyrics) || !gtk_widget_get_mapped(cover) || abs(expanded_width-base_width)>12 || checkbox || g_atomic_int_get(&requests)!=1 || g_atomic_int_get(&request_duration)!=3 || !target_line){g_application_quit(G_APPLICATION(app));return G_SOURCE_REMOVE;}
    g_signal_emit_by_name(target_line,"clicked");
    g_timeout_add(450,check_seek,NULL);
    return G_SOURCE_REMOVE;
}
static gboolean check_start(gpointer data) {
    window=gtk_application_get_active_window(app);
    if(!window){g_application_quit(G_APPLICATION(app));return G_SOURCE_REMOVE;}
    GtkWidget *play=find_type(GTK_WIDGET(window),"G4PlayPanel");
    lyrics=find_type(GTK_WIDGET(window),"G4LyricsPanel");
    leaflet=find_type(GTK_WIDGET(window),"G4Leaflet");
    cover=play?find_cover(play):NULL;
    toggle=play?find_toggle(play):NULL;
    if(!lyrics||!cover||!toggle||!leaflet){g_print("Could not find UI widgets %p %p %p\n",lyrics,cover,toggle);g_application_quit(G_APPLICATION(app));return G_SOURCE_REMOVE;}
    if(restore_open) {
        if(!gtk_widget_get_mapped(lyrics)||!gtk_toggle_button_get_active(GTK_TOGGLE_BUTTON(toggle))) {
            g_print("Saved open state did not restore\n");g_application_quit(G_APPLICATION(app));return G_SOURCE_REMOVE;
        }
        g_print("Saved open state restored automatically\n");
        base_width=g_settings_get_int(prefs,"width");
        base_leaflet_width=gtk_widget_get_width(leaflet);
        g_timeout_add(1800,check_open,NULL);return G_SOURCE_REMOVE;
    }
    base_width=gtk_widget_get_width(GTK_WIDGET(window));
    base_leaflet_width=gtk_widget_get_width(leaflet);
    g_print("closed initial: width=%d lyrics mapped=%d cover mapped=%d\n",base_width,gtk_widget_get_mapped(lyrics),gtk_widget_get_mapped(cover));
    if(gtk_widget_get_mapped(lyrics)||!gtk_widget_get_mapped(cover)||g_atomic_int_get(&requests)!=0){g_application_quit(G_APPLICATION(app));return G_SOURCE_REMOVE;}
    gtk_toggle_button_set_active(GTK_TOGGLE_BUTTON(toggle),TRUE);
    g_timeout_add(1800,check_open,NULL); return G_SOURCE_REMOVE;
}
static gboolean set_fixture(gpointer data) {
    GstPluginFeature *feature=GST_PLUGIN_FEATURE(gst_element_factory_find("fakesink"));
    gst_plugin_feature_set_rank(feature,GST_RANK_PRIMARY+10);
    gst_object_unref(feature);
    g4_gst_player_set_audio_sink(g4_application_get_player((G4Application*)app),"fakesink");
    G4Music *music=g4_music_new_titled("Synthetic regression track",fixture_uri);
    g4_application_set_current_music((G4Application*)app,music);
    g_object_unref(music);
    g_timeout_add(1000,check_start,NULL);
    return G_SOURCE_REMOVE;
}
static void activate(GtkApplication *a,gpointer data) {g_timeout_add(800,set_fixture,NULL);}
int main(int argc,char **argv) {
    gst_init(&argc,&argv);
    fixture_uri=gst_filename_to_uri("/stage/testaudio/tone.flac",NULL);
    prefs=g_settings_new("com.github.neithern.g4music");
    restore_open=g_getenv("G4_TEST_RESTORE_OPEN")!=NULL;
    g_settings_set_boolean(prefs,"lyrics-visible",restore_open);
    g_settings_set_int(prefs,"width",1400);
    app=GTK_APPLICATION(g4_application_new());
    g_signal_connect_after(app,"activate",G_CALLBACK(activate),NULL);
    g_application_run(G_APPLICATION(app),argc,argv);
    return result;
}
