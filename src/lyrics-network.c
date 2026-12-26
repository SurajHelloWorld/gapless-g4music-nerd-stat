#define _GNU_SOURCE
/* Local IPC to a limited, pre-filter lyrics worker. No network on startup.
 * Only lyrics metadata queries to fixed lyrics providers over verified HTTPS; no redirects,
 * proxies, files, arbitrary URLs, shell commands or other endpoints. */
#include "lyrics-network.h"
#include <curl/curl.h>
#include <sys/socket.h>
#include <sys/prctl.h>
#include <unistd.h>
#include <errno.h>
#include <stdint.h>
#include <string.h>
#include <signal.h>
#include <stdlib.h>
/* Stable public cJSON API; opaque type avoids relying on internal layout. */
typedef struct cJSON cJSON;
extern cJSON *cJSON_ParseWithLength(const char *, size_t);
extern cJSON *cJSON_GetObjectItemCaseSensitive(const cJSON *, const char *);
extern char *cJSON_GetStringValue(const cJSON *);
extern void cJSON_Delete(cJSON *);
extern int cJSON_GetArraySize(const cJSON *);
extern cJSON *cJSON_GetArrayItem(const cJSON *, int);
extern double cJSON_GetNumberValue(const cJSON *);
#include "provider-settings.inc"
#define MAX_FIELD 4096u
#define MAX_RESPONSE (512u*1024u)
static int bridge=-1;
static GMutex lock;
static gboolean transfer(int fd, void *buf, size_t n, gboolean sending) {
    char *p=buf;
    while(n) {
        ssize_t k=sending?send(fd,p,n,MSG_NOSIGNAL):recv(fd,p,n,0);
        if(k<0 && errno==EINTR) continue;
        if(k<=0) return FALSE;
        p+=k; n-=k;
    }
    return TRUE;
}
static size_t response_cb(char *p,size_t s,size_t n,void *arg) {
    GString *body=arg;
    if(s && n>MAX_RESPONSE/s) return 0;
    size_t len=s*n;
    if(len>MAX_RESPONSE-body->len) return 0;
    g_string_append_len(body,p,len); return len;
}
static const char *field(cJSON *obj,const char *name) {
    const char *v=cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(obj,name));
    return v?v:"";
}
static gboolean valid_lyrics(const char *s) {
    return s && *s && strlen(s)<MAX_RESPONSE-64 && g_utf8_validate(s,-1,NULL);
}
/* Keep version modifiers such as live, remix and acoustic; only remove
 * common soundtrack/featured-artist metadata suffixes for relaxed lookup. */
static gchar *clean_title(const char *title) {
    gchar *s=g_strdup(title),*fold=g_ascii_strdown(s,-1);
    const char *suffixes[]={" (from "," [from "," (feat. "," [feat. "," (ft. "," [ft. ",NULL};
    for(int i=0;suffixes[i];i++) {
        char *p=strstr(fold,suffixes[i]);
        if(p) {s[p-fold]=0;break;}
    }
    g_free(fold); return g_strstrip(s);
}
static gchar *primary_artist(const char *artist) {
    gchar *s=g_strdup(artist),*fold=g_ascii_strdown(s,-1);
    const char *separators[]={",",";"," & "," feat. "," ft. "," featuring ",NULL};
    size_t end=strlen(s);
    for(int i=0;separators[i];i++) {
        char *p=strstr(fold,separators[i]);
        if(p && (size_t)(p-fold)<end) end=p-fold;
    }
    s[end]=0;g_free(fold);return g_strstrip(s);
}
static gchar *normalized(const char *s) {
    if(!g_utf8_validate(s,-1,NULL)) return g_strdup("");
    gchar *fold=g_utf8_casefold(s,-1),*norm=g_utf8_normalize(fold,-1,G_NORMALIZE_ALL_COMPOSE);
    GString *out=g_string_new(NULL);
    for(const char *p=norm;p && *p;p=g_utf8_next_char(p)) {
        gunichar ch=g_utf8_get_char(p);
        if(g_unichar_isalnum(ch)||g_unichar_ismark(ch)) g_string_append_unichar(out,ch);
    }
    g_free(fold);g_free(norm);return g_string_free(out,FALSE);
}
static gboolean same(const char *a,const char *b) {
    gchar *aa=normalized(a),*bb=normalized(b);
    gboolean eq=*aa && g_str_equal(aa,bb);g_free(aa);g_free(bb);return eq;
}
static int match_score(cJSON *row,const char *t,const char *a,const char *b,int d) {
    gchar *ct=clean_title(t),*rt=clean_title(field(row,"trackName"));
    gboolean title_exact=same(t,field(row,"trackName"));
    gboolean title_match=title_exact||same(ct,rt);
    g_free(ct);g_free(rt);
    if(!title_match) return -1;
    gchar *ca=primary_artist(a),*ra=primary_artist(field(row,"artistName"));
    gboolean artist_exact=same(a,field(row,"artistName"));
    gboolean artist_match=artist_exact||same(ca,ra);
    g_free(ca);g_free(ra);
    if(!artist_match) return -1;
    double dur=cJSON_GetNumberValue(cJSON_GetObjectItemCaseSensitive(row,"duration"));
    double delta=dur-d;if(delta<0)delta=-delta;
    if(!(dur>0 && delta<=5)) return -1;
    return 100+(title_exact?20:0)+(artist_exact?20:0)+(same(b,field(row,"albumName"))?12:0)-(int)(delta*2);
}
/* Select only a closely matching recording, favor synchronized LRC over
 * plain text. Pure function used by offline synthetic regression tests. */
gchar *g4_lyrics_select_match(const gchar *json,const gchar *t,const gchar *a,const gchar *b,gint d,gboolean synced_only) {
    cJSON *root=cJSON_ParseWithLength(json,strlen(json)+1);
    if(!root) return NULL;
    int best=-1; gchar *result=NULL;
    int n=cJSON_GetArraySize(root);
    for(int i=0;i<n && i<50;i++) {
        cJSON *row=cJSON_GetArrayItem(root,i);
        int score=match_score(row,t,a,b,d);
        if(score<0) continue;
        const char *v=field(row,"syncedLyrics");
        if(valid_lyrics(v)) score+=1000;
        else if(synced_only) continue;
        else v=field(row,"plainLyrics");
        if(score>best && valid_lyrics(v)) {g_free(result);result=g_strdup(v);best=score;}
    }
    cJSON_Delete(root);return result;
}
static gchar *get_json(CURL *c,const char *url) {
    GString *body=g_string_new(NULL);long status=0;
    g_autofree gchar *key=g_str_has_prefix(url,"https://api.betterlyrics.org/")?g4_provider_read(FALSE):NULL;
    struct curl_slist *headers=provider_headers(url,key);
    curl_easy_setopt(c,CURLOPT_HTTPHEADER,headers);
    curl_easy_setopt(c,CURLOPT_URL,url);
    curl_easy_setopt(c,CURLOPT_REFERER,g_str_has_prefix(url,"https://music.163.com/")?"https://music.163.com/":NULL);
    curl_easy_setopt(c,CURLOPT_WRITEDATA,body);
    gboolean ok=curl_easy_perform(c)==CURLE_OK &&
        curl_easy_getinfo(c,CURLINFO_RESPONSE_CODE,&status)==CURLE_OK && status==200;
    curl_easy_setopt(c,CURLOPT_HTTPHEADER,NULL);
    curl_slist_free_all(headers);
    if(!ok && key && (status==401 || status==403)){
        g_string_truncate(body,0);
        ok=curl_easy_perform(c)==CURLE_OK &&
            curl_easy_getinfo(c,CURLINFO_RESPONSE_CODE,&status)==CURLE_OK && status==200;
    }
    return g_string_free(body,!ok);
}
/* Parse TTML structurally: tolerate clock time, bare seconds, and offset
 * times; retain leaf span timings and derive omitted paragraph bounds only
 * from explicit timestamps. No XML entity expansion or external resources. */
typedef struct { gint depth; gint64 begin,end; guint start; guint child_count; } TimedSpan;
typedef struct { gint64 begin,end; guint start,end_byte; } TimedRange;
typedef struct {
    GString *out,*line;
    GArray *spans,*ranges;
    gint depth,body_depth,p_depth,skip_depth;
    gint64 time,p_end;
    gint duration;
    gboolean prefer_word_start;
    guint count;
} TtmlState;
static gint64 ttml_time(const gchar *value) {
    if(!value || !*value) return -1;
    g_autofree gchar *trim=g_strdup(value);g_strstrip(trim);
    g_auto(GStrv) parts=g_strsplit(trim,":",4);guint n=g_strv_length(parts);
    double total=0;
    if(n==1) {
        char *end=NULL;double v=g_ascii_strtod(trim,&end);
        if(end==trim||!(v>=0))return -1;
        if(g_str_equal(end,"ms"))return v<=86400000?(gint64)(v+0.5):-1;
        if(!*end||g_str_equal(end,"s"))return v<=86400?(gint64)(v*1000+0.5):-1;
        return -1;
    }
    if(n<2||n>3)return -1;
    for(guint i=0;i<n;i++){
        char *end=NULL;double v=g_ascii_strtod(parts[i],&end);
        if(end==parts[i]||*end||!(v>=0&&v<=86400)||(i>0&&v>=60))return -1;
        total=total*60+v;
    }
    return total<=86400?(gint64)(total*1000+0.5):-1;
}
static void ttml_bounds(const gchar **keys,const gchar **values,gint64 *begin,gint64 *end){
    gint64 dur=-1;*begin=*end=-1;
    for(int i=0;keys[i];i++){
        const char *key=strrchr(keys[i],':');key=key?key+1:keys[i];
        if(g_str_equal(key,"begin"))*begin=ttml_time(values[i]);
        else if(g_str_equal(key,"end"))*end=ttml_time(values[i]);
        else if(g_str_equal(key,"dur"))dur=ttml_time(values[i]);
    }
    if(*end<0&&*begin>=0&&dur>0&&dur<=86400000-*begin)*end=*begin+dur;
}
static void ttml_start(GMarkupParseContext *ctx,const gchar *name,const gchar **keys,const gchar **values,gpointer data,GError **error) {
    TtmlState *s=data;s->depth++;
    const char *local=strrchr(name,':');local=local?local+1:name;
    if(g_str_equal(local,"body")&&!s->body_depth)s->body_depth=s->depth;
    if(s->skip_depth)return;
    if(s->body_depth){
        for(int i=0;keys[i];i++){
            const char *key=strrchr(keys[i],':');key=key?key+1:keys[i];
            if(g_str_equal(key,"role")&&(strstr(values[i],"translation")||strstr(values[i],"roman")||strstr(values[i],"x-bg"))){
                s->skip_depth=s->depth;return;
            }
        }
    }
    if(s->body_depth&&!s->p_depth&&g_str_equal(local,"p")){
        s->p_depth=s->depth;g_string_truncate(s->line,0);
        g_array_set_size(s->spans,0);g_array_set_size(s->ranges,0);
        ttml_bounds(keys,values,&s->time,&s->p_end);
    }else if(s->p_depth){
        if(g_str_equal(local,"span")){
            TimedSpan span={.depth=s->depth,.start=s->line->len,.child_count=s->ranges->len};
            ttml_bounds(keys,values,&span.begin,&span.end);
            if(s->spans->len>=256){
                g_set_error_literal(error,G_MARKUP_ERROR,G_MARKUP_ERROR_INVALID_CONTENT,"TTML nesting limit");return;
            }
            g_array_append_val(s->spans,span);
        }else if(g_str_equal(local,"br"))g_string_append_c(s->line,' ');
    }
}
static void ttml_text(GMarkupParseContext *ctx,const gchar *text,gsize len,gpointer data,GError **error){
    TtmlState *s=data;
    if(s->p_depth&&!s->skip_depth&&len<MAX_RESPONSE-s->line->len)g_string_append_len(s->line,text,len);
}
static gint ttml_range_order(gconstpointer a,gconstpointer b){
    const TimedRange *x=a,*y=b;return x->start<y->start?-1:x->start>y->start?1:0;
}
static void ttml_emit(TtmlState *s){
    gint64 limit=((gint64)s->duration+3)*1000;
    g_array_sort(s->ranges,ttml_range_order);
    /* Some providers omit p begin; first word start is authoritative. */
    if(s->time<0&&s->ranges->len)s->time=g_array_index(s->ranges,TimedRange,0).begin;
    /* Better Lyrics can supply a broad or repeated paragraph start for
     * otherwise correctly timed words. Follow the first actual sung word. */
    if(s->prefer_word_start&&s->ranges->len){
        gint64 first=limit+1;
        for(guint i=0;i<s->ranges->len;i++){
            TimedRange r=g_array_index(s->ranges,TimedRange,i);
            if(r.begin>=0&&r.begin<=limit&&r.begin<first)first=r.begin;
        }
        if(first<=limit)s->time=first;
    }
    if(s->time<0||s->time>limit||s->count>=5000)return;
    GString *row=g_string_new(NULL);guint pos=0;
    for(guint i=0;i<s->ranges->len;i++){
        TimedRange r=g_array_index(s->ranges,TimedRange,i);
        gint64 end=r.end;
        if(end<=r.begin){
            if(i+1<s->ranges->len)end=g_array_index(s->ranges,TimedRange,i+1).begin;
            else end=s->p_end;
        }
        if(r.begin<s->time||end<=r.begin||end>limit||r.start<pos||r.end_byte<=r.start)continue;
        g_autofree gchar *part=g_strndup(s->line->str+r.start,r.end_byte-r.start);
        g_autofree gchar *trim=g_strdup(part);
        if(!*g_strstrip(trim)||strstr(part,"<->"))continue;
        g_string_append_len(row,s->line->str+pos,r.start-pos);
        g_string_append_printf(row,"<%" G_GINT64_FORMAT ",%" G_GINT64_FORMAT ">%s<->",r.begin,end,part);
        pos=r.end_byte;
    }
    g_string_append_len(row,s->line->str+pos,s->line->len-pos);
    gchar *line=g_strstrip(row->str);
    for(char *p=line;*p;p++)if(*p=='\n'||*p=='\r'||*p=='\t')*p=' ';
    if(*line&&s->out->len+strlen(line)+32<MAX_RESPONSE-64){
        g_string_append_printf(s->out,"[%02" G_GINT64_FORMAT ":%02" G_GINT64_FORMAT ".%03" G_GINT64_FORMAT "]%s\n",s->time/60000,(s->time/1000)%60,s->time%1000,line);
        s->count++;
    }
    g_string_free(row,TRUE);
}
static void ttml_end(GMarkupParseContext *ctx,const gchar *name,gpointer data,GError **error){
    TtmlState *s=data;
    if(s->skip_depth){if(s->skip_depth==s->depth)s->skip_depth=0;s->depth--;return;}
    if(s->spans->len){
        TimedSpan span=g_array_index(s->spans,TimedSpan,s->spans->len-1);
        if(span.depth==s->depth){
            g_array_set_size(s->spans,s->spans->len-1);
            /* Prefer the most granular timed spans, not their timed wrappers. */
            if(span.begin>=0&&span.begin<=((gint64)s->duration+3)*1000&&span.start<s->line->len&&span.child_count==s->ranges->len&&s->ranges->len<1500){
                TimedRange range={span.begin,span.end,span.start,s->line->len};
                g_array_append_val(s->ranges,range);
            }
        }
    }
    if(s->p_depth==s->depth){ttml_emit(s);s->p_depth=0;}
    if(s->body_depth==s->depth)s->body_depth=0;
    s->depth--;
}
static gchar *ttml_to_lrc(const gchar *xml,gint duration,gboolean prefer_word_start){
    if(!valid_lyrics(xml)||duration<=0||duration>86400||strstr(xml,"<!DOCTYPE")||strstr(xml,"<!ENTITY"))return NULL;
    TtmlState s={.out=g_string_new(NULL),.line=g_string_new(NULL),.duration=duration,.prefer_word_start=prefer_word_start,
        .spans=g_array_new(FALSE,FALSE,sizeof(TimedSpan)),.ranges=g_array_new(FALSE,FALSE,sizeof(TimedRange))};
    GMarkupParser parser={ttml_start,ttml_end,ttml_text,NULL,NULL};
    GMarkupParseContext *ctx=g_markup_parse_context_new(&parser,G_MARKUP_TREAT_CDATA_AS_TEXT,&s,NULL);
    gboolean ok=g_markup_parse_context_parse(ctx,xml,strlen(xml),NULL)&&g_markup_parse_context_end_parse(ctx,NULL)&&s.count>=1;
    g_markup_parse_context_free(ctx);g_string_free(s.line,TRUE);g_array_unref(s.spans);g_array_unref(s.ranges);
    return g_string_free(s.out,!ok);
}
gchar *g4_lyrics_ttml_to_lrc(const gchar *xml,gint duration){
    return ttml_to_lrc(xml,duration,FALSE);
}
gchar *g4_lyrics_better_ttml_to_lrc(const gchar *xml,gint duration){
    return ttml_to_lrc(xml,duration,TRUE);
}
/* Internal enhanced LRC uses <start_ms,end_ms>text<->. Text is displayed
 * literally; it is never interpreted as GTK/Pango markup. */
static int lyric_quality(const char *s) {
    if(!valid_lyrics(s))return 0;
    GRegex *r=g_regex_new("<[0-9]+,[0-9]+>",0,0,NULL);
    gboolean timed=g_regex_match(r,s,0,NULL);
    g_regex_unref(r);
    if(timed)return 3;
    for(const char *p=s;*p;p++)if(*p=='[' && g_ascii_isdigit(p[1]) && strchr(p,':'))return 2;
    return 1;
}
static void choose_lyrics(gchar **best, gchar *value, const char *source) {
    if(value && lyric_quality(value)>lyric_quality(*best)){
        g_free(*best);*best=g_strconcat("[g4-source:",source,"]\n",value,NULL);
    }
    g_free(value);
}
static gboolean valid_isrc(const char *s) {
    if(strlen(s)!=12)return FALSE;
    for(int i=0;i<12;i++)if(!g_ascii_isalnum(s[i]))return FALSE;
    return TRUE;
}
gchar *g4_lyrics_red_match(const gchar *json,const gchar *t,const gchar *a,const gchar *b,gint d) {
    cJSON *root=cJSON_ParseWithLength(json,strlen(json)+1);
    if(!root)return NULL;
    cJSON *hits=cJSON_GetObjectItemCaseSensitive(root,"hits");
    gchar *best=NULL;int best_score=-1;
    for(int i=0;i<cJSON_GetArraySize(hits)&&i<30;i++){
        cJSON *row=cJSON_GetArrayItem(hits,i);
        const char *isrc=field(row,"isrc");
        if(!valid_isrc(isrc)||!same(t,field(row,"title")))continue;
        gchar *ca=primary_artist(a),*ra=primary_artist(field(row,"artist"));
        gboolean artist=same(a,field(row,"artist"))||same(ca,ra);
        g_free(ca);g_free(ra);if(!artist)continue;
        double dur=cJSON_GetNumberValue(cJSON_GetObjectItemCaseSensitive(row,"duration")),delta=dur-d;
        if(delta<0)delta=-delta;
        if(!(dur>0&&delta<=3))continue;
        int score=100+(same(b,field(row,"album"))?20:0)-(int)(delta*3);
        if(score>best_score){g_free(best);best=g_ascii_strup(isrc,-1);best_score=score;}
    }
    cJSON_Delete(root);return best;
}
static void qrc_start(GMarkupParseContext *ctx,const gchar *name,const gchar **keys,const gchar **values,gpointer data,GError **error) {
    gchar **body=data;
    if(g_str_equal(name,"Lyric_1")&&!*body)
        for(int i=0;keys[i];i++)if(g_str_equal(keys[i],"LyricContent"))*body=g_strdup(values[i]);
}
gchar *g4_lyrics_qrc_to_lrc(const gchar *xml,gint d) {
    if(!valid_lyrics(xml)||strstr(xml,"<!DOCTYPE")||strstr(xml,"<!ENTITY"))return NULL;
    gchar *body=NULL;
    GMarkupParser parser={.start_element=qrc_start};
    GMarkupParseContext *ctx=g_markup_parse_context_new(&parser,0,&body,NULL);
    gboolean ok=g_markup_parse_context_parse(ctx,xml,strlen(xml),NULL)&&g_markup_parse_context_end_parse(ctx,NULL);
    g_markup_parse_context_free(ctx);
    if(!ok||!body){g_free(body);return NULL;}
    GRegex *line_re=g_regex_new("^\\[([0-9]+),([0-9]+)\\]",0,0,NULL);
    GRegex *word_re=g_regex_new("([^()]*?)\\(([0-9]+),([0-9]+)\\)",0,0,NULL);
    /* XML attribute whitespace is normalized to spaces by GMarkup.
     * Restore QRC line boundaries from their unambiguous numeric headers. */
    GRegex *header=g_regex_new("[ \\t]*(?=\\[[0-9]+,[0-9]+\\])",0,0,NULL);
    gchar *separated=g_regex_replace_literal(header,body,-1,0,"\n",0,NULL);
    g_regex_unref(header);
    if(!separated){g_free(body);g_regex_unref(line_re);g_regex_unref(word_re);return NULL;}
    GString *out=g_string_new(NULL);gchar **lines=g_strsplit(separated,"\n",-1);
    g_free(separated);
    for(int i=0;lines[i]&&i<5000;i++){
        GMatchInfo *m=NULL;
        if(!g_regex_match(line_re,lines[i],0,&m)){g_match_info_free(m);continue;}
        gchar *start=g_match_info_fetch(m,1),*ld=g_match_info_fetch(m,2);
        gint64 t=g_ascii_strtoll(start,NULL,10),len=g_ascii_strtoll(ld,NULL,10);
        gint end=0;g_match_info_fetch_pos(m,0,NULL,&end);g_match_info_free(m);g_free(start);g_free(ld);
        if(t<0||t>((gint64)d+3)*1000||len<=0||len>((gint64)d+3)*1000-t)continue;
        GString *row=g_string_new(NULL);
        g_regex_match(word_re,lines[i]+end,0,&m);
        while(g_match_info_matches(m)){
            gchar *word=g_match_info_fetch(m,1),*st=g_match_info_fetch(m,2),*du=g_match_info_fetch(m,3);
            gint64 begin=g_ascii_strtoll(st,NULL,10),length=g_ascii_strtoll(du,NULL,10);
            if(*word&&begin>=t&&begin<=t+len+50&&length>0&&length<=((gint64)d+3)*1000-begin)
                g_string_append_printf(row,"<%" G_GINT64_FORMAT ",%" G_GINT64_FORMAT ">%s<->",begin,begin+length,word);
            g_free(word);g_free(st);g_free(du);g_match_info_next(m,NULL);
        }
        g_match_info_free(m);
        if(row->len && out->len+row->len+32<MAX_RESPONSE-64)
            g_string_append_printf(out,"[%02" G_GINT64_FORMAT ":%02" G_GINT64_FORMAT ".%03" G_GINT64_FORMAT "]%s\n",t/60000,(t/1000)%60,t%1000,row->str);
        g_string_free(row,TRUE);
    }
    g_strfreev(lines);g_free(body);g_regex_unref(line_re);g_regex_unref(word_re);
    return g_string_free(out,out->len==0);
}
/* The public NetEase search response uses milliseconds, not seconds.
 * Accept the same recording only; never take the first search hit blindly. */
static cJSON *member(cJSON *o,const char *k){return cJSON_GetObjectItemCaseSensitive(o,k);}
gchar *g4_lyrics_netease_match(const gchar *json,const gchar *t,const gchar *a,const gchar *b,gint d) {
    cJSON *root=cJSON_ParseWithLength(json,strlen(json)+1);
    if(!root)return NULL;
    cJSON *songs=member(member(root,"result"),"songs");
    gchar *id=NULL;int best=-1;
    g_autofree gchar *ct=clean_title(t),*ca=primary_artist(a);
    for(int i=0;i<cJSON_GetArraySize(songs)&&i<30;i++){
        cJSON *row=cJSON_GetArrayItem(songs,i);
        g_autofree gchar *title=clean_title(field(row,"name"));
        if(!same(ct,title))continue;
        cJSON *artists=member(row,"artists");
        if(!artists)artists=member(row,"ar");
        gboolean artist=FALSE;
        for(int j=0;j<cJSON_GetArraySize(artists)&&j<20;j++)
            if(same(ca,field(cJSON_GetArrayItem(artists,j),"name")))artist=TRUE;
        if(!artist)continue;
        cJSON *dur=member(row,"duration");if(!dur)dur=member(row,"dt");
        double ms=cJSON_GetNumberValue(dur),delta=ms-d*1000.0;
        if(delta<0)delta=-delta;
        if(!(ms>0&&delta<=3000))continue;
        double n=cJSON_GetNumberValue(member(row,"id"));
        if(!(n>=1&&n<=9007199254740991.0)||n!=(gint64)n)continue;
        cJSON *album=member(row,"album");if(!album)album=member(row,"al");
        int score=100+(same(t,field(row,"name"))?20:0)+(same(b,field(album,"name"))?20:0)-(int)(delta/200);
        if(score>best){g_free(id);id=g_strdup_printf("%" G_GINT64_FORMAT,(gint64)n);best=score;}
    }
    cJSON_Delete(root);return id;
}
/* YRC/KLyric uses absolute millisecond start and duration before each word.
 * Reject malformed or out-of-range rows instead of inventing timing. */
gchar *g4_lyrics_yrc_to_lrc(const gchar *s,gint d) {
    if(!valid_lyrics(s)||d<=0||d>86400)return NULL;
    g_autoptr(GRegex) line=g_regex_new("^\\[([0-9]{1,9}),([0-9]{1,9})\\]",0,0,NULL);
    g_autoptr(GRegex) word=g_regex_new("\\(([0-9]{1,9}),([0-9]{1,9}),[0-9]{1,9}\\)",0,0,NULL);
    g_auto(GStrv) lines=g_strsplit(s,"\n",-1);
    GString *out=g_string_new(NULL);
    guint rows=0;
    gint64 limit=((gint64)d+3)*1000;
    for(int i=0;lines[i]&&i<5000;i++){
        g_autoptr(GMatchInfo) head=NULL;
        if(!g_regex_match(line,lines[i],0,&head))continue;
        g_autofree gchar *st=g_match_info_fetch(head,1),*du=g_match_info_fetch(head,2);
        gint64 start=g_ascii_strtoll(st,NULL,10),duration=g_ascii_strtoll(du,NULL,10);
        if(start>limit||duration<=0||duration>limit-start)continue;
        gint offset=0;g_match_info_fetch_pos(head,0,NULL,&offset);
        const gchar *body=lines[i]+offset;
        g_autoptr(GMatchInfo) info=NULL;
        if(!g_regex_match(word,body,0,&info))continue;
        gint first=0;g_match_info_fetch_pos(info,0,&first,NULL);
        if(first!=0)continue;
        GString *row=g_string_new(NULL);
        gboolean ok=TRUE;gint64 previous=start;guint count=0;
        while(g_match_info_matches(info)){
            g_autofree gchar *ws=g_match_info_fetch(info,1),*wd=g_match_info_fetch(info,2);
            gint64 begin=g_ascii_strtoll(ws,NULL,10),len=g_ascii_strtoll(wd,NULL,10);
            gint end=0,next=0;g_match_info_fetch_pos(info,0,NULL,&end);
            if(g_match_info_next(info,NULL))g_match_info_fetch_pos(info,0,&next,NULL);
            else next=strlen(body);
            if(begin<previous||begin>start+duration+50||len<=0||len>limit-begin||next<=end){ok=FALSE;break;}
            g_autofree gchar *part=g_strndup(body+end,next-end);
            if(strchr(part,'<')||strchr(part,'>')){ok=FALSE;break;}
            g_string_append_printf(row,"<%" G_GINT64_FORMAT ",%" G_GINT64_FORMAT ">%s<->",begin,begin+len,part);
            previous=begin;count++;
        }
        if(ok&&count&&out->len+row->len+32<MAX_RESPONSE-64){
            g_string_append_printf(out,"[%02" G_GINT64_FORMAT ":%02" G_GINT64_FORMAT ".%03" G_GINT64_FORMAT "]%s\n",start/60000,(start/1000)%60,start%1000,row->str);
            rows++;
        }
        g_string_free(row,TRUE);
    }
    return g_string_free(out,rows<2);
}
gchar *g4_lyrics_netease_parse(const gchar *json,gint d){
    cJSON *root=cJSON_ParseWithLength(json,strlen(json)+1);
    if(!root)return NULL;
    gchar *s=g4_lyrics_yrc_to_lrc(field(member(root,"yrc"),"lyric"),d);
    if(!s)s=g4_lyrics_yrc_to_lrc(field(member(root,"klyric"),"lyric"),d);
    const gchar *lrc=field(member(root,"lrc"),"lyric");
    if(!s&&valid_lyrics(lrc)&&lyric_quality(lrc)==2)s=g_strdup(lrc);
    cJSON_Delete(root);return s;
}
/* KuGou's public LRC candidate/download exchange. No account, encryption,
 * audio, or extra endpoints; require matching title, artist and duration. */
gchar *g4_lyrics_kugou_match(const gchar *json,const gchar *t,const gchar *a,gint d){
    cJSON *root=cJSON_ParseWithLength(json,strlen(json)+1);
    if(!root)return NULL;
    cJSON *items=member(root,"candidates");
    gchar *result=NULL;double best=3001;
    g_autofree gchar *ct=clean_title(t),*ca=primary_artist(a);
    for(int i=0;i<cJSON_GetArraySize(items)&&i<30;i++){
        cJSON *row=cJSON_GetArrayItem(items,i);
        g_autofree gchar *song=clean_title(field(row,"song")),*artist=primary_artist(field(row,"singer"));
        double ms=cJSON_GetNumberValue(member(row,"duration")),delta=ms-d*1000.0;if(delta<0)delta=-delta;
        if(!same(ct,song)||!same(ca,artist)||!(ms>0&&delta<=3000&&delta<best))continue;
        const gchar *id=field(row,"id"),*key=field(row,"accesskey");
        if(!*id||strlen(id)>32||strspn(id,"0123456789")!=strlen(id)||!*key||strlen(key)>512||strspn(key,"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_-")!=strlen(key))continue;
        g_free(result);result=g_strdup_printf("id=%s&accesskey=%s",id,key);best=delta;
    }
    cJSON_Delete(root);return result;
}
gchar *g4_lyrics_kugou_parse(const gchar *json){
    cJSON *root=cJSON_ParseWithLength(json,strlen(json)+1);if(!root)return NULL;
    const gchar *content=field(root,"content");
    gsize len=0;g_autofree guchar *raw=g_base64_decode(content,&len);
    gchar *result=NULL;
    if(len>0&&len<MAX_RESPONSE-64&&!memchr(raw,0,len)&&g_utf8_validate((gchar*)raw,len,NULL)){
        gchar *s=g_strndup((gchar*)raw,len);
        if(lyric_quality(s)==2)result=s;else g_free(s);
    }
    cJSON_Delete(root);return result;
}

static gchar *request_lyrics(const char *t,const char *a,const char *b,const char *isrc,int d) {
    if(!*t || !*a || d<=0 || d>86400 || !g_utf8_validate(t,-1,NULL) || !g_utf8_validate(a,-1,NULL) || !g_utf8_validate(b,-1,NULL)) return NULL;
    g_autofree gchar *saved_contact=g4_provider_read(TRUE);
    CURL *c=curl_easy_init();
    if(!c) return NULL;
    gchar *ct=clean_title(t),*ca=primary_artist(a);
    char *et=curl_easy_escape(c,t,0), *ea=curl_easy_escape(c,a,0), *eb=curl_easy_escape(c,b,0);
    char *rt=curl_easy_escape(c,ct,0),*ra=curl_easy_escape(c,ca,0);
    gchar *url=NULL,*json=NULL,*result=NULL,*plain=NULL,*best=NULL;
    if(!et||!ea||!eb||!rt||!ra) goto done;
    curl_easy_setopt(c,CURLOPT_PROTOCOLS_STR,"https");
    curl_easy_setopt(c,CURLOPT_FOLLOWLOCATION,0L);
    curl_easy_setopt(c,CURLOPT_PROXY,"");
    curl_easy_setopt(c,CURLOPT_NETRC,CURL_NETRC_IGNORED);
    curl_easy_setopt(c,CURLOPT_SSL_VERIFYPEER,1L);
    curl_easy_setopt(c,CURLOPT_SSL_VERIFYHOST,2L);
    const char *certs[]={"/etc/pki/tls/certs/ca-bundle.crt","/etc/ssl/certs/ca-certificates.crt",NULL};
    for(int i=0;certs[i];i++) if(access(certs[i],R_OK)==0){curl_easy_setopt(c,CURLOPT_CAINFO,certs[i]);break;}
    curl_easy_setopt(c,CURLOPT_USERAGENT,"Gapless-Enhanced/4.6.2 (optional lyrics)");
    curl_easy_setopt(c,CURLOPT_NOSIGNAL,1L);
    curl_easy_setopt(c,CURLOPT_CONNECTTIMEOUT_MS,3500L);
    curl_easy_setopt(c,CURLOPT_TIMEOUT_MS,6500L);
    curl_easy_setopt(c,CURLOPT_WRITEFUNCTION,response_cb);
    /* LRC.RED requires an identifying contact. Never invent one or expose
     * it to other providers; default uses Better Lyrics' LRC.RED-backed API. */

    const gchar *contact=saved_contact?saved_contact:g_getenv("G4MUSIC_LRC_RED_CONTACT");
    if(valid_provider_value(contact,TRUE)) {
        gchar *ua=g_strdup_printf("Gapless-Enhanced/4.6.2 (https://github.com/SurajHelloWorld/gapless-g4music-nerd-stat; %s)",contact);
        curl_easy_setopt(c,CURLOPT_USERAGENT,ua);
        gchar *id=valid_isrc(isrc)?g_ascii_strup(isrc,-1):NULL;
        if(!id){
            url=g_strdup_printf("https://lrc.red/search.json?q=%s%%20%s",rt,ra);
            json=get_json(c,url);g_clear_pointer(&url,g_free);
            if(json){id=g4_lyrics_red_match(json,t,a,b,d);g_clear_pointer(&json,g_free);}
        }
        if(id){
            url=g_strdup_printf("https://lrc.red/s/%s.ttml",id);
            json=get_json(c,url);g_clear_pointer(&url,g_free);
            if(json){choose_lyrics(&best,g4_lyrics_ttml_to_lrc(json,d),"lrc.red");g_clear_pointer(&json,g_free);}
            g_free(id);
        }
        curl_easy_setopt(c,CURLOPT_USERAGENT,"Gapless-Enhanced/4.6.2 (optional lyrics)");
        g_free(ua);
        if(lyric_quality(best)==3){result=g_steal_pointer(&best);goto done;}
    }
    /* Query high-resolution sources before line-only ones. Retain a
     * valid line fallback if a source has no individual word timestamps. */
    const char *providers[]={"getLyrics","qq/getLyrics",NULL};
    for(int i=0;providers[i];i++){
        url=g_strdup_printf("https://api.betterlyrics.org/%s?s=%s&a=%s&al=%s&d=%d",providers[i],et,ea,eb,d);
        json=get_json(c,url);g_clear_pointer(&url,g_free);
        if(json){
            cJSON *root=cJSON_ParseWithLength(json,strlen(json)+1);
            if(root){
                cJSON *score=cJSON_GetObjectItemCaseSensitive(root,"score");
                if(!score||cJSON_GetNumberValue(score)>=0.80)
                    choose_lyrics(&best,i?g4_lyrics_qrc_to_lrc(field(root,"lyrics"),d):g4_lyrics_better_ttml_to_lrc(field(root,"ttml"),d),i?"QQ Music":"Better Lyrics");
                cJSON_Delete(root);
            }
            g_clear_pointer(&json,g_free);
        }
        if(lyric_quality(best)==3){result=g_steal_pointer(&best);goto done;}
    }
    /* Keyless public NetEase API, with precise word timings when provided. */
    url=g_strdup_printf("https://music.163.com/api/search/get/web?s=%s%%20%s&type=1&limit=10&offset=0",rt,ra);
    json=get_json(c,url);g_clear_pointer(&url,g_free);
    if(json){
        gchar *id=g4_lyrics_netease_match(json,t,a,b,d);
        g_clear_pointer(&json,g_free);
        if(id){
            url=g_strdup_printf("https://music.163.com/api/song/lyric?id=%s&lv=1&kv=1&yv=1",id);
            g_free(id);json=get_json(c,url);g_clear_pointer(&url,g_free);
            if(json){choose_lyrics(&best,g4_lyrics_netease_parse(json,d),"NetEase");g_clear_pointer(&json,g_free);}
        }
    }
    if(lyric_quality(best)==3){result=g_steal_pointer(&best);goto done;}
    /* KuGou gateway can return timed text, so try it before settling for lines. */
    url=g_strdup_printf("https://api.betterlyrics.org/kugou/getLyrics?s=%s&a=%s&al=%s&d=%d",et,ea,eb,d);
    json=get_json(c,url);g_clear_pointer(&url,g_free);
    if(json){
        cJSON *root=cJSON_ParseWithLength(json,strlen(json)+1);
        if(root){const char *value=field(root,"lyrics");
            if(lyric_quality(value)>=2)choose_lyrics(&best,g_strdup(value),"KuGou");
            cJSON_Delete(root);}
        g_clear_pointer(&json,g_free);
    }
    if(lyric_quality(best)>=2){result=g_steal_pointer(&best);goto done;}
    url=g_strdup_printf("https://lrclib.net/api/get?track_name=%s&artist_name=%s&album_name=%s&duration=%d",et,ea,eb,d);
    json=get_json(c,url);g_clear_pointer(&url,g_free);
    if(json) {
        cJSON *root=cJSON_ParseWithLength(json,strlen(json)+1);
        if(root) {
            const char *synced=field(root,"syncedLyrics"),*p=field(root,"plainLyrics");
            if(valid_lyrics(synced)) result=g_strdup(synced);
            else if(valid_lyrics(p)) plain=g_strdup(p);
            cJSON_Delete(root);
        }
        g_clear_pointer(&json,g_free);
    }
    if(result) goto done;
    /* Search exact tags first, then cleaned Bollywood soundtrack titles and
     * primary artist. Verify title/artist/duration locally before accepting. */
    for(int i=0;i<2 && !result;i++) {
        if(i==1 && g_str_equal(t,ct) && g_str_equal(a,ca)) break;
        url=g_strdup_printf("https://lrclib.net/api/search?track_name=%s&artist_name=%s",i?rt:et,i?ra:ea);
        json=get_json(c,url);g_clear_pointer(&url,g_free);
        if(json) {
            result=g4_lyrics_select_match(json,t,a,b,d,TRUE);
            if(!plain && !result) plain=g4_lyrics_select_match(json,t,a,b,d,FALSE);
            g_clear_pointer(&json,g_free);
        }
    }
    if(result) goto done;
    /* A free-text search can recover indexing differences, but the same
     * strict title, artist and duration scoring still gates acceptance. */
    url=g_strdup_printf("https://lrclib.net/api/search?q=%s%%20%s",rt,ra);
    json=get_json(c,url);g_clear_pointer(&url,g_free);
    if(json) {
        result=g4_lyrics_select_match(json,t,a,b,d,TRUE);
        if(!plain && !result) plain=g4_lyrics_select_match(json,t,a,b,d,FALSE);
        g_clear_pointer(&json,g_free);
    }
    if(result) goto done;
    /* Direct KuGou public LRC fallback. The returned access token is
     * scoped to the candidate request, never saved or sent elsewhere. */
    url=g_strdup_printf("https://lyrics.kugou.com/search?ver=1&man=yes&client=pc&keyword=%s%%20%s&duration=%" G_GINT64_FORMAT,ra,rt,(gint64)d*1000);
    json=get_json(c,url);g_clear_pointer(&url,g_free);
    if(json){
        gchar *args=g4_lyrics_kugou_match(json,t,a,d);
        g_clear_pointer(&json,g_free);
        if(args){
            url=g_strdup_printf("https://lyrics.kugou.com/download?ver=1&client=pc&%s&fmt=lrc&charset=utf8",args);
            g_free(args);json=get_json(c,url);g_clear_pointer(&url,g_free);
            if(json){choose_lyrics(&best,g4_lyrics_kugou_parse(json),"KuGou");g_clear_pointer(&json,g_free);}
        }
    }
    if(lyric_quality(best)>=2){result=g_steal_pointer(&best);goto done;}
    if(plain) {result=g_steal_pointer(&plain);goto done;}
    /* Secondary service is plain-text only, with no track-duration guarantee.
     * Do not invent timing; visibly credit the provider in the UI and cache. */
    if(*ct && *ca) {
        url=g_strdup_printf("https://api.lyrics.ovh/v1/%s/%s",ra,rt);
        json=get_json(c,url);
        if(json) {
            cJSON *root=cJSON_ParseWithLength(json,strlen(json)+1);
            if(root) {
                const char *p=field(root,"lyrics");
                if(valid_lyrics(p)) result=g_strconcat("[g4-source:lyrics.ovh]\n",p,NULL);
                cJSON_Delete(root);
            }
        }
    }
done:
    curl_free(et);curl_free(ea);curl_free(eb);curl_free(rt);curl_free(ra);
    g_free(ct);g_free(ca);g_free(url);g_free(json);g_free(plain);g_free(best);curl_easy_cleanup(c);
    return result;
}
static void worker(int fd) {
    if(curl_global_init(CURL_GLOBAL_DEFAULT)!=CURLE_OK) _exit(1);
    for (;;) {
        uint32_t h[5];
        if(!transfer(fd,h,sizeof h,FALSE)) break;
        if(h[0]>MAX_FIELD || h[1]>MAX_FIELD || h[2]>MAX_FIELD || h[3]>MAX_FIELD || h[4]>86400) break;
        char *fields[4]={NULL,NULL,NULL,NULL}; gboolean ok=TRUE;
        for(int i=0;i<4;i++) {
            fields[i]=g_malloc0(h[i]+1);
            if(!transfer(fd,fields[i],h[i],FALSE)) {ok=FALSE;break;}
        }
        char *result=ok?request_lyrics(fields[0],fields[1],fields[2],fields[3],h[4]):NULL;
        for(int i=0;i<4;i++) g_free(fields[i]);
        uint32_t n=result?strlen(result):0;
        if(ok) ok=transfer(fd,&n,sizeof n,TRUE) && (!n||transfer(fd,result,n,TRUE));
        g_free(result);
        if(!ok) break;
    }
    curl_global_cleanup(); close(fd); _exit(0);
}
gboolean g4_lyrics_helper_start(void) {
    int pair[2]; if(socketpair(AF_UNIX,SOCK_STREAM|SOCK_CLOEXEC,0,pair)<0) return FALSE;
    pid_t parent=getpid(), child=fork();
    if(child<0){close(pair[0]);close(pair[1]);return FALSE;}
    if(child==0) {
        close(pair[0]); prctl(PR_SET_PDEATHSIG,SIGTERM);
        if(getppid()!=parent) _exit(1);
        /* Only the dedicated peer channel survives. */
        if(pair[1]!=3){if(dup2(pair[1],3)<0)_exit(1);close(pair[1]);}
        close_range(4,~0U,0);
        worker(3);
    }
    close(pair[1]); bridge=pair[0]; return TRUE;
}
gchar *g4_lyrics_lookup(const gchar *title,const gchar *artist,const gchar *album,const gchar *isrc,gint duration) {
    if(bridge<0 || duration<=0 || duration>86400 || strlen(title)>MAX_FIELD || strlen(artist)>MAX_FIELD || strlen(album)>MAX_FIELD || strlen(isrc)>MAX_FIELD) return NULL;
    uint32_t h[5]={strlen(title),strlen(artist),strlen(album),strlen(isrc),duration};
    gchar *out=NULL; uint32_t n=0;
    g_mutex_lock(&lock);
    if(transfer(bridge,h,sizeof h,TRUE) && transfer(bridge,(void*)title,h[0],TRUE) &&
       transfer(bridge,(void*)artist,h[1],TRUE) && transfer(bridge,(void*)album,h[2],TRUE) && transfer(bridge,(void*)isrc,h[3],TRUE) &&
       transfer(bridge,&n,sizeof n,FALSE) && n && n<=MAX_RESPONSE) {
        out=g_malloc0(n+1); if(!transfer(bridge,out,n,FALSE)){g_free(out);out=NULL;}
    }
    g_mutex_unlock(&lock); return out;
}
