/* Shared by Preferences and the isolated worker. Never store credentials
 * in the music library, GSettings, log output, or the lyrics cache. */
#include <fcntl.h>
#include <sys/stat.h>
#include <glib/gstdio.h>
static gboolean valid_provider_value(const char *s,gboolean contact) {
    if (!s || !*s || strlen(s) > (contact ? 199 : 1024)) return FALSE;
    for(const unsigned char *p=(const unsigned char *)s;*p;p++)
        if(*p<33 || *p>126) return FALSE;
    if (!contact) return TRUE;
    const char *at=strchr(s,'@');
    return at && at!=s && at[1] && !strchr(at+1,'@') && !strpbrk(s,";()<>");
}
static gchar *provider_path(gboolean contact) {
    return g_build_filename(g_get_user_config_dir(),"g4music","providers",
                            contact?"lrcred.contact":"betterlyrics.key",NULL);
}
static gchar *read_provider_file(const gchar *path,gboolean contact,gboolean private_file) {
    int fd=open(path,O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK);
    struct stat st;
    if(fd<0)return NULL;
    char buf[1030]={0};
    ssize_t n=-1;
    if(!fstat(fd,&st)&&S_ISREG(st.st_mode)&&st.st_size>0&&st.st_size<sizeof(buf)
       && (!private_file || (st.st_uid==geteuid() && !(st.st_mode&0077)))) {
        n=read(fd,buf,sizeof(buf)-1);
    }
    close(fd);
    if(n<=0 || n!=st.st_size || memchr(buf,0,n))return NULL;
    g_strstrip(buf);
    return valid_provider_value(buf,contact)?g_strdup(buf):NULL;
}
gchar *g4_provider_read(gboolean contact) {
    g_autofree char *path=provider_path(contact);
    return read_provider_file(path,contact,TRUE);
}
gchar *g4_provider_import(const gchar *path) {
    return read_provider_file(path,FALSE,FALSE);
}
gboolean g4_provider_save(gboolean contact,const gchar *value) {
    g_autofree char *path=provider_path(contact);
    g_autofree char *dir=g_path_get_dirname(path);
    if(!*value)return g_unlink(path)==0 || errno==ENOENT;
    if(!valid_provider_value(value,contact) || g_mkdir_with_parents(dir,0700))return FALSE;
    return g_file_set_contents_full(path,value,-1,G_FILE_SET_CONTENTS_CONSISTENT,0600,NULL);
}
static struct curl_slist *provider_headers(const char *url,const char *key) {
    if(!g_str_has_prefix(url,"https://api.betterlyrics.org/getLyrics?") ||
       !valid_provider_value(key,FALSE))return NULL;
    g_autofree char *header=g_strconcat("X-API-Key: ",key,NULL);
    return curl_slist_append(NULL,header);
}
