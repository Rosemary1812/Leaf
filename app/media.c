/* Bloodslide's native GTK boundaries. No URI handlers or shell invocations.
   The program links runtime libraries directly, as in signals.c. */
#ifdef __APPLE__
#define _DARWIN_C_SOURCE 1
#else
#define _GNU_SOURCE
#endif
#include <stdint.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#define strcasecmp _stricmp
extern unsigned char *leaf_asset(const char *,const char *,const char *,size_t *,size_t);
extern void leaf_watch_stop(void);
extern uint64_t leaf_stamp(const char *,bool *,bool);
#else
#include <dirent.h>
#include <fcntl.h>
#include <strings.h>
#include <unistd.h>
#include <sys/stat.h>
#include <errno.h>
#endif

extern int leaf_px(int);
extern void cairo_scale(void*,double,double);
typedef void *Obj;
extern void leaf_emit(uint32_t);
extern unsigned g_timeout_add(unsigned,int(*)(void *),void *);
extern int g_source_remove(unsigned);
extern void g_object_unref(Obj);
extern void g_object_set_data_full(Obj,const char *,void *,void(*)(void *));
extern unsigned long g_signal_connect_data(Obj,const char*,void(*)(void),void*,void(*)(void*,void*),int);
extern Obj gtk_image_new_from_pixbuf(Obj);
extern Obj gdk_pixbuf_loader_new_with_type(const char *,void **);
extern int gdk_pixbuf_loader_write(Obj,const unsigned char *,size_t,void **);
extern int gdk_pixbuf_loader_close(Obj,void **);
extern Obj gdk_pixbuf_loader_get_pixbuf(Obj);
extern void gdk_pixbuf_loader_set_size(Obj,int,int);
extern int gdk_pixbuf_get_width(Obj);
extern int gdk_pixbuf_get_height(Obj);

#define FILE_LIMIT (8u * 1024 * 1024)
#define PIXELS_LIMIT 16000000u
#define DISPLAY_LIMIT 12000000u
static size_t retained_pixels;

/* Split at descriptor boundaries. Never pass a slash-containing string to
   openat/fstatat. Recheck the descriptor itself after opening. */
#ifndef _WIN32
/* Darwin has no O_PATH. Always pin the directory and refuse symlinks. */
#ifdef O_PATH
static const int parent_flags=O_PATH|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC;
#else
static const int parent_flags=O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC;
#endif
static int parent_of(int base, const char *path, char name[256]) {
    if (base < 0) return -1;
    for (unsigned level=0; level<64; ++level) {
        const char *end=strchr(path,'/');
        size_t n=end?(size_t)(end-path):strlen(path);
        if (n==0 || n>255 || path[0]=='.' || memchr(path,'\\',n)) break;
        memcpy(name,path,n); name[n]=0;
        if (!end) return base;
        int next=openat(base,name,parent_flags);
        close(base);
        if (next<0) return -1;
        base=next; path=end+1;
    }
    close(base);
    return -1;
}

static int selected_parent(const char *root, char name[256], struct stat *st) {
    if (!root || root[0]!='/' || strlen(root)>4096) return -1;
    int p=parent_of(open("/",parent_flags),root+1,name);
    if (p>=0 && fstatat(p,name,st,AT_SYMLINK_NOFOLLOW)!=0) { close(p); return -1; }
    return p;
}

static int asset_fd(const char *root,const char *doc,const char *key) {
    struct stat st;
    char name[256];
    int base=selected_parent(root,name,&st);
    if (base<0) return -1;
    if (S_ISDIR(st.st_mode)) {
        int child=openat(base,name,parent_flags);
        close(base);
        base=child;
    } else if (!S_ISREG(st.st_mode) || st.st_nlink!=1 || strcmp(doc,name)!=0) {
        close(base); return -1;
    }
    int dir=parent_of(base,key,name);
    if (dir<0) return -1;
    int fd=-1;
    if (!fstatat(dir,name,&st,AT_SYMLINK_NOFOLLOW) && S_ISREG(st.st_mode) && st.st_nlink==1)
        fd=openat(dir,name,O_NOFOLLOW|O_NONBLOCK|O_RDONLY|O_CLOEXEC);
    close(dir);
    return fd;
}

#endif
static unsigned be16(const unsigned char *p) { return (unsigned)p[0]*256+p[1]; }
static unsigned be32(const unsigned char *p) { return (be16(p)<<16)|be16(p+2); }
static bool fits(unsigned w, unsigned h) { return w && h && w<=PIXELS_LIMIT/h; }

/* Check dimensions before handing untrusted bytes to a decoder. Accept only
   PNG with an IHDR, or JPEG baseline/extended/progressive with a valid SOF. */
static bool image_header(const unsigned char *p,size_t len,bool png) {
    if (png) return len>=33 && !memcmp(p,"\211PNG\r\n\032\n\0\0\0\015IHDR",16)
                     && fits(be32(p+16),be32(p+20));
    if (len<4 || p[0]!=0xff || p[1]!=0xd8) return false;
    size_t i=2;
    while (i<len && p[i]==0xff) {
        while (i<len && p[i]==0xff) ++i;
        if (len-i<3) return false;
        unsigned marker=p[i++], n=be16(p+i);
        if (n<2 || n>len-i || marker==0xda || marker==0xd9) return false;
        if (marker>=0xc0 && marker<=0xc2)
            return n>=8 && fits(be16(p+i+5),be16(p+i+3));
        i+=n;
    }
    return false;
}

static bool ext(const char *path,const char *suffix) {
    const char *dot=strrchr(path,'.');
    return dot && !strcasecmp(dot,suffix);
}

typedef struct { int limit; bool valid; } Scale;
static void prepared(Obj loader,int w,int h,void *context) {
    Scale *s=context;
    if (w<1 || h<1 || !fits(w,h)) { gdk_pixbuf_loader_set_size(loader,1,1); return; }
    double ratio=w>s->limit ? s->limit/(double)w : 1;
    if (h*ratio>1200) ratio=1200.0/h;
    int x=(int)(w*ratio+.5),y=(int)(h*ratio+.5);
    gdk_pixbuf_loader_set_size(loader,x?x:1,y?y:1);
    s->valid=true;
}
static void release_pixels(void *n) { retained_pixels-=(uintptr_t)n; }

uint64_t leaf_media_image(const char *root,const char *doc,const char *key,int width) {
    width=leaf_px(width);
    bool png=ext(key,".png");
    if ((!png && !ext(key,".jpg") && !ext(key,".jpeg")) || width<1 || retained_pixels>=DISPLAY_LIMIT) return 0;
#ifdef _WIN32
    size_t size=0;
    Obj widget=NULL;
    unsigned char *raw=leaf_asset(root,doc,key,&size,FILE_LIMIT);
    if (!raw || !image_header(raw,size,png)) goto out;
#else
    int fd=asset_fd(root,doc,key);
    if (fd<0) return 0;
    struct stat st;
    Obj widget=NULL;
    unsigned char *raw=NULL;
    if (fstat(fd,&st) || !S_ISREG(st.st_mode) || st.st_nlink!=1 || st.st_size<=0 || st.st_size>FILE_LIMIT) goto out;
    size_t size=(size_t)st.st_size, pos=0;
    raw=malloc(size);
    if (!raw) goto out;
    while (pos<size) {
        ssize_t n=read(fd,raw+pos,size-pos);
        if (n<0 && errno==EINTR) continue;
        if (n<=0) goto out;
        pos+=(size_t)n;
    }
    if (fstat(fd,&st) || st.st_nlink!=1 || (size_t)st.st_size!=size || !image_header(raw,size,png)) goto out;
#endif
    Obj loader=gdk_pixbuf_loader_new_with_type(png?"png":"jpeg",NULL);
    if (!loader) goto out;
    Scale s={width>1600?1600:width,false};
    g_signal_connect_data(loader,"size-prepared",(void(*)(void))prepared,&s,NULL,0);
    int ok=gdk_pixbuf_loader_write(loader,raw,size,NULL);
    if (gdk_pixbuf_loader_close(loader,NULL) && ok && s.valid) {
        Obj pix=gdk_pixbuf_loader_get_pixbuf(loader);
        int w=pix?gdk_pixbuf_get_width(pix):0,h=pix?gdk_pixbuf_get_height(pix):0;
        size_t count=(size_t)w*h;
        if (w>0 && h>0 && w<=s.limit && h<=1200 && retained_pixels+count<=DISPLAY_LIMIT) {
            widget=gtk_image_new_from_pixbuf(pix);
            retained_pixels+=count;
            g_object_set_data_full(widget,"leaf-pixels",(void*)(uintptr_t)count,release_pixels);
        }
    }
    g_object_unref(loader);
out:
    free(raw);
#ifndef _WIN32
    close(fd);
#endif
    return (uintptr_t)widget;
}

/* On Windows compare the background observer's generation. On POSIX poll
   bounded metadata without following links. Wait for one stable interval
   before refreshing, including after an editor replaces the file. */
static struct {
    char root[4097];
    uint64_t stamp;
    unsigned timer;
    bool pending, folder;
} monitor;

#ifdef _WIN32
static uint64_t snapshot(bool initial) {
    return leaf_stamp(monitor.root,&monitor.folder,initial);
}
#else
static uint64_t sample(uint64_t hash,const char *name,const struct stat *st) {
    for (const unsigned char *p=(const unsigned char *)name; *p; ++p)
        hash=(hash^*p)*1099511628211ULL;
#ifdef __APPLE__
    struct timespec modified=st->st_mtimespec, changed=st->st_ctimespec;
#else
    struct timespec modified=st->st_mtim, changed=st->st_ctim;
#endif
    uint64_t values[]={st->st_dev,st->st_ino,st->st_size,st->st_nlink,st->st_mode,
                       modified.tv_sec,modified.tv_nsec,changed.tv_sec,changed.tv_nsec};
    for (unsigned i=0;i<sizeof(values)/sizeof(*values);++i) hash=(hash^values[i])*1099511628211ULL;
    return hash;
}

static uint64_t scan_dir(int base,const char *name,unsigned level,unsigned *left,uint64_t hash) {
    int fd=openat(base,name,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    if (fd<0) return hash;
    DIR *dir=fdopendir(fd);
    if (!dir) { close(fd); return hash; }
    struct dirent *e;
    while (*left && (e=readdir(dir))) {
        const char *n=e->d_name;
        if (!strcmp(n,".") || !strcmp(n,"..")) continue;
        --*left;
        if (n[0]=='.' || strchr(n,'\\')) continue;
        struct stat st;
        if (fstatat(fd,n,&st,AT_SYMLINK_NOFOLLOW)) continue;
        if (S_ISDIR(st.st_mode) && level<12) {
            // Include directory identity so renaming a subtree also updates paths.
            hash=scan_dir(fd,n,level+1,left,sample(hash,n,&st));
        } else if (S_ISREG(st.st_mode) && st.st_nlink==1 &&
                   (ext(n,".md") || ext(n,".markdown") || ext(n,".png") || ext(n,".jpg") || ext(n,".jpeg"))) {
            hash=sample(hash,n,&st);
        }
    }
    closedir(dir);
    return hash;
}

static uint64_t snapshot(bool initial) {
    char name[256];
    struct stat st;
    int p=selected_parent(monitor.root,name,&st);
    if (p<0) return 0;
    if (initial) monitor.folder=S_ISDIR(st.st_mode);
    uint64_t hash=0;
    if (monitor.folder && S_ISDIR(st.st_mode)) {
        unsigned left=4096;
        hash=scan_dir(p,name,0,&left,14695981039346656037ULL);
    } else if (!monitor.folder && S_ISREG(st.st_mode) && st.st_nlink==1) {
        hash=sample(14695981039346656037ULL,name,&st);
    }
    close(p);
    return hash;
}

#endif
static int poll_changes(void *unused) {
    (void)unused;
    uint64_t now=snapshot(false);
    if (now!=monitor.stamp) {
        monitor.stamp=now;
        monitor.pending=true;
    } else if (monitor.pending) {
        monitor.pending=false;
        leaf_emit(41);
    }
    return 1;
}
void leaf_media_watch(const char *root) {
    if (monitor.timer) g_source_remove(monitor.timer);
    memset(&monitor,0,sizeof monitor);
    size_t len=root?strlen(root):0;
    if (!len || len>=sizeof monitor.root) {
#ifdef _WIN32
        leaf_watch_stop();
#endif
        return;
    }
    memcpy(monitor.root,root,len+1);
    monitor.stamp=snapshot(true);
#ifdef _WIN32
    // O(1) generation check, no filesystem walk on the UI thread.
    monitor.timer=g_timeout_add(100,poll_changes,NULL);
#else
    monitor.timer=g_timeout_add(400,poll_changes,NULL);
#endif
}

/* A bounded scene generated by Blood. GTK redraws the vectors at native
   resolution. Labels go through Pango's plain text API, never markup. */
extern Obj gtk_drawing_area_new(void);
extern void gtk_widget_set_size_request(Obj,int,int);
extern int gtk_widget_get_allocated_width(Obj);
extern void cairo_set_source_rgb(Obj,double,double,double);
extern void cairo_set_line_width(Obj,double);
extern void cairo_set_dash(Obj,const double*,int,double);
extern void cairo_new_path(Obj);
extern void cairo_move_to(Obj,double,double);
extern void cairo_line_to(Obj,double,double);
extern void cairo_curve_to(Obj,double,double,double,double,double,double);
extern void cairo_arc(Obj,double,double,double,double,double);
extern void cairo_close_path(Obj);
extern void cairo_stroke(Obj);
extern void cairo_fill(Obj);
extern void cairo_fill_preserve(Obj);
extern Obj pango_cairo_create_layout(Obj);
extern void pango_cairo_show_layout(Obj,Obj);
extern Obj pango_font_description_from_string(const char*);
extern void pango_font_description_free(Obj);
extern void pango_layout_set_font_description(Obj,Obj);
extern void pango_layout_set_text(Obj,const char*,int);
extern void pango_layout_set_width(Obj,int);
extern void pango_layout_set_height(Obj,int);
extern void pango_layout_set_ellipsize(Obj,int);
extern void pango_layout_get_pixel_size(Obj,int*,int*);

typedef struct {
    unsigned rank,shape;
    char label[129];
    double x,y,w,h;
} Node;
typedef struct {
    unsigned start,end,kind;
    char label[129];
} Edge;
typedef struct {
    Node nodes[24];
    Edge edges[40];
    unsigned count,links,levels,at[24],rows;
    bool lr;
    unsigned paper,fill,line,text;
} Diagram;

uint64_t leaf_media_chart(void) { return (uintptr_t)calloc(1,sizeof(Diagram)); }
void leaf_media_node(uint64_t g,unsigned rank,unsigned shape,const char *label,size_t n) {
    Diagram *d=(void*)(uintptr_t)g;
    if (!d || rank>=24 || d->count>=24 || n>128) return;
    Node *v=&d->nodes[d->count++];
    v->rank=rank; v->shape=shape; memcpy(v->label,label,n);
    if (d->levels<=rank) d->levels=rank+1;
    if (++d->at[rank]>d->rows) d->rows=d->at[rank];
}
void leaf_media_edge(uint64_t g,unsigned a,unsigned b,unsigned kind,const char *label,size_t n) {
    Diagram *d=(void*)(uintptr_t)g;
    if (!d || a>=d->count || b>=d->count || d->links>=40 || n>128) return;
    Edge *e=&d->edges[d->links++];
    e->start=a; e->end=b; e->kind=kind;
    if (n) memcpy(e->label,label,n);
}

static double smaller(double a,double b) { return a<b?a:b; }
static void ink(Obj cr,unsigned color) {
    cairo_set_source_rgb(cr,((color>>16)&255)/255.,((color>>8)&255)/255.,(color&255)/255.);
}
static void box(Obj cr,double x,double y,double w,double h,double r) {
    cairo_new_path(cr);
    const double halfpi=1.5707963267948966;
    r=smaller(r,smaller(w,h)/2);
    cairo_arc(cr,x+w/2-r,y-h/2+r,r,-halfpi,0);
    cairo_arc(cr,x+w/2-r,y+h/2-r,r,0,halfpi);
    cairo_arc(cr,x-w/2+r,y+h/2-r,r,halfpi,2*halfpi);
    cairo_arc(cr,x-w/2+r,y-h/2+r,r,2*halfpi,3*halfpi);
    cairo_close_path(cr);
}
static void caption(Obj cr,Diagram *d,const char *label,double x,double y,double max,bool edge) {
    Obj layout=pango_cairo_create_layout(cr);
#ifdef _WIN32
    Obj font=pango_font_description_from_string(edge?"Microsoft YaHei UI 12px":"Microsoft YaHei UI 14px");
#else
    Obj font=pango_font_description_from_string(edge?"Inter 12px":"Inter Medium 14px");
#endif
    pango_layout_set_font_description(layout,font);
    pango_font_description_free(font);
    pango_layout_set_width(layout,(int)(max*1024));
    pango_layout_set_height(layout,-1);
    pango_layout_set_ellipsize(layout,3);
    pango_layout_set_text(layout,label,-1);
    int w,h;
    pango_layout_get_pixel_size(layout,&w,&h);
    if (edge) {
        box(cr,x,y,w+8,h+3,6);
        ink(cr,d->paper);
        cairo_fill(cr);
    }
    ink(cr,d->text);
    cairo_move_to(cr,x-w/2.,y-h/2.);
    pango_cairo_show_layout(cr,layout);
    cairo_new_path(cr);
    g_object_unref(layout);
}
static void connection(Obj cr,Diagram *d,const Edge *e) {
    const Node *a=&d->nodes[e->start], *b=&d->nodes[e->end];
    double u=d->lr?1:0,v=1-u;
    double sx=a->x+u*a->w/2,sy=a->y+v*a->h/2;
    double tx=b->x-u*(b->w/2+1),ty=b->y-v*(b->h/2+1);
    double x=(sx+tx)/2,y=(sy+ty)/2;
    ink(cr,d->line);
    cairo_set_line_width(cr,e->kind==3?2.6:1.55);
    double dash[]={4,3};
    if (e->kind==2) cairo_set_dash(cr,dash,2,0);
    cairo_move_to(cr,sx,sy);
    if (d->lr) cairo_curve_to(cr,x,sy,x,ty,tx,ty);
    else cairo_curve_to(cr,sx,y,tx,y,tx,ty);
    cairo_stroke(cr);
    if (e->kind==2) cairo_set_dash(cr,NULL,0,0);
    if (e->kind!=1) {
        cairo_move_to(cr,tx,ty);
        cairo_line_to(cr,tx-8*u-4*v,ty-8*v-4*u);
        cairo_line_to(cr,tx-8*u+4*v,ty-8*v+4*u);
        cairo_close_path(cr); cairo_fill(cr);
    }
    if (*e->label) caption(cr,d,e->label,x,y-((d->lr && sy==ty)?12:0),d->lr?smaller(tx-sx,96):110,true);
}
static int draw_chart(Obj widget,Obj cr,void *data) {
    Diagram *d=data;
    unsigned taken[24]={0};
    // Keep chart strokes and text at the same monitor scale as the article.
    double scale=leaf_px(96)/96.0;
    cairo_scale(cr,scale,scale);
    double width=gtk_widget_get_allocated_width(widget)/scale;
    unsigned columns=d->lr?d->levels:d->rows;
    double dx=smaller(width/columns,d->lr?225:195);
    double dy=d->lr?88:112;
    for (unsigned i=0;i<d->count;++i) {
        Node *n=&d->nodes[i];
        double lane=taken[n->rank]++-(d->at[n->rank]-1)/2.;
        n->x=width/2+dx*(d->lr?n->rank-(d->levels-1)/2.:lane);
        n->y=d->lr?44+dy*((d->rows-1)/2.+lane):46+dy*n->rank;
        n->w=smaller(155,dx*(d->lr?.68:.88));
        n->h=n->shape==2?68:46;
        if (n->shape==3) n->w=n->h=smaller(n->w,68);
    }
    for (unsigned i=0;i<d->links;++i) connection(cr,d,&d->edges[i]);
    for (unsigned i=0;i<d->count;++i) {
        Node *n=&d->nodes[i];
        if (n->shape==2) {
            cairo_move_to(cr,n->x,n->y-n->h/2);
            cairo_line_to(cr,n->x+n->w/2,n->y);
            cairo_line_to(cr,n->x,n->y+n->h/2);
            cairo_line_to(cr,n->x-n->w/2,n->y);
            cairo_close_path(cr);
        } else {
            box(cr,n->x,n->y,n->w,n->h,n->shape==0?7:n->shape==1?14:n->h/2);
        }
        ink(cr,d->fill); cairo_fill_preserve(cr);
        ink(cr,d->line); cairo_set_line_width(cr,1.35); cairo_stroke(cr);
        caption(cr,d,n->label,n->x,n->y,n->shape==2?n->w*.70:n->w-12,false);
    }
    return 0;
}

uint64_t leaf_media_finish(uint64_t g,int width,int lr,int plum,int dark) {
    Diagram *d=(void*)(uintptr_t)g;
    if (!d) return 0;
    d->lr=lr!=0;
    unsigned cols=lr?d->levels:d->rows;
    if (!cols || width<0 || (unsigned)width<cols*(lr?85u:72u)) { free(d); return 0; }
    d->paper=plum?(dark?0x25191f:0xfdf9fb):(dark?0x1c1c1c:0xffffff);
    d->fill=plum?(dark?0x493444:0xf3e9f0):(dark?0x353535:0xf5f5f5);
    d->line=plum?(dark?0xd6a8c4:0x885378):(dark?0xbcbcbc:0x686868);
    d->text=plum?(dark?0xf4e4ee:0x532f47):(dark?0xf3f3f3:0x242424);
    Obj widget=gtk_drawing_area_new();
    gtk_widget_set_size_request(widget,-1,leaf_px(lr?(int)d->rows*88:(int)d->levels*112-20));
    g_object_set_data_full(widget,"leaf-chart",d,free);
    g_signal_connect_data(widget,"draw",(void(*)(void))draw_chart,d,NULL,0);
    return (uintptr_t)widget;
}
