/* GTK 3 callbacks, Windows window geometry and conversion from logical pixels.
   The public ABI uses opaque handles so the build only needs runtime libraries. */
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#ifdef __APPLE__
#include "macos.h"
#endif
typedef void *Widget;
extern int gtk_init_check(int *, char ***);
extern unsigned long g_signal_connect_data(Widget,const char*,void(*)(void),void*,void(*)(void*,void*),int);
extern int g_main_context_iteration(void *,int);
extern unsigned g_timeout_add(unsigned,int(*)(void*),void*);
extern int gdk_event_get_keyval(void*,unsigned*);
extern int gdk_event_get_state(void*,unsigned*);
extern const char *gtk_entry_get_text(Widget);
extern Widget gtk_file_chooser_dialog_new(const char*,Widget,int,const char*,...);
extern int gtk_dialog_run(Widget);
extern void gtk_file_chooser_set_local_only(Widget,int);
extern char *gtk_file_chooser_get_filename(Widget);
extern void gtk_widget_destroy(Widget);
extern void g_free(void*);
extern void gtk_container_foreach(Widget,void(*)(Widget,void*),void*);
extern int gtk_widget_translate_coordinates(Widget,Widget,int,int,int*,int*);
extern Widget gtk_scrolled_window_get_vadjustment(Widget);
extern void gtk_adjustment_set_value(Widget,double);

// Use one logical coordinate space even at Windows' fractional display scales.
// GTK3's Win32 backend otherwise rounds the scale while CSS px stay physical.
#include <stdio.h>
#include <stdlib.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <dwmapi.h>
#pragma comment(lib,"dwmapi.lib")
extern HWND gdk_win32_window_get_handle(Widget);
extern const char *g_getenv(const char*);
#pragma comment(lib,"user32.lib")
extern int g_setenv(const char*,const char*,int);
#endif
extern void gtk_window_set_default_size(Widget,int,int);
extern void gtk_window_move(Widget,int,int);
extern Widget gtk_box_new(int,int);
extern void gtk_widget_set_size_request(Widget,int,int);
extern void gtk_widget_set_margin_start(Widget,int);
extern void gtk_widget_set_margin_end(Widget,int);
extern void gtk_image_set_pixel_size(Widget,int);
extern int gtk_widget_get_allocated_width(Widget);
extern int gtk_css_provider_load_from_data(Widget,const char*,intptr_t,void*);
extern double g_ascii_strtod(const char*,char**);
static int dpi=96;
static int boot_width=1280;
#ifdef __APPLE__
static int restore_zoom;
#endif
int leaf_init(void) {
#ifdef _WIN32
    SetProcessDPIAware();
    g_setenv("GDK_SCALE","1",1);
    // Fontconfig caches the user's own system fonts; never write into the portable folder.
    const char *local=g_getenv("LOCALAPPDATA");
    if (local && *local) g_setenv("XDG_CACHE_HOME",local,1);
    g_setenv("PANGOCAIRO_BACKEND","fc",0);
    dpi=(int)GetDpiForSystem();
    if (dpi<96 || dpi>480) dpi=96;
#elif defined(__APPLE__)
    leaf_mac_environment();
#endif
    if (!gtk_init_check(NULL,NULL)) return 0;
#ifdef __APPLE__
    leaf_mac_start();
#endif
    return 1;
}
int leaf_native_frame(void) {
#if defined(_WIN32) || defined(__APPLE__)
    return 1;
#else
    return 0;
#endif
}
int leaf_px(int n) { return n<=0?n:(n*dpi+48)/96; }
static int units(int n) { return (n*96+dpi/2)/dpi; }
Widget leaf_row(int axis,int spacing) { return gtk_box_new(axis,leaf_px(spacing)); }
void leaf_request(Widget w,int x,int y) { gtk_widget_set_size_request(w,leaf_px(x),leaf_px(y)); }
void leaf_left(Widget w,int n) { gtk_widget_set_margin_start(w,leaf_px(n)); }
void leaf_right(Widget w,int n) { gtk_widget_set_margin_end(w,leaf_px(n)); }
void leaf_image_size(Widget w,int n) { gtk_image_set_pixel_size(w,leaf_px(n)); }
int leaf_width(Widget w) { return units(gtk_widget_get_allocated_width(w)); }
#ifdef _WIN32
static void center_window(Widget w,const RECT *work,int width,int height) {
    RECT outer={0,0,width,height};
    AdjustWindowRectEx(&outer,WS_OVERLAPPEDWINDOW,FALSE,0);
    int x=(work->right-work->left-(outer.right-outer.left))/2;
    int y=(work->bottom-work->top-(outer.bottom-outer.top))/2;
    gtk_window_set_default_size(w,width,height);
    gtk_window_move(w,work->left+max(0,x),work->top+max(0,y));
}
#endif
void leaf_size(Widget w,int width,int height) {
#ifdef _WIN32
    // Keep the complete native frame inside the taskbar-adjusted work area.
    RECT area;
    if (SystemParametersInfoW(SPI_GETWORKAREA,0,&area,0)) {
        int aw=area.right-area.left,ah=area.bottom-area.top;
        int x=min(leaf_px(1360),min(aw-leaf_px(32),max(leaf_px(1100),aw*82/100)));
        int y=min(leaf_px(880),min(ah-leaf_px(78),ah*84/100));
        boot_width=units(x);
        center_window(w,&area,x,y);
        return;
    }
#endif
    gtk_window_set_default_size(w,width,height);
}
// Only transform dimensions from the application's own theme, never document text.
int leaf_css(Widget provider,const char *src,intptr_t len,void *err) {
    if (dpi==96) return gtk_css_provider_load_from_data(provider,src,len,err);
    size_t cap=strlen(src)*3+32;
    char *buf=malloc(cap);
    if (!buf) return 0;
    size_t used=0;
    while (*src) {
        if (*src>='0' && *src<='9') {
            char *end;
            double val=g_ascii_strtod(src,&end);
            if (end[0]=='p' && end[1]=='x') {
                double n=val*dpi/96.0;
                used+=(size_t)snprintf(buf+used,cap-used,"%dpx",(int)(n+0.5));
                src=end+2;
                continue;
            }
            // Leave colors, ratios and unitless numbers intact.
            size_t size=(size_t)(end-src);
            memcpy(buf+used,src,size); used+=size; src=end;
        } else buf[used++]=*src++;
    }
    buf[used]=0;
    int ok=gtk_css_provider_load_from_data(provider,buf,(intptr_t)used,err);
    free(buf);
    return ok;
}
static uint32_t queue[128], head, tail;
static int closed;
static char dropped[4097];
static unsigned reshape_timer;
static double wheel_fraction;
static int wheel_steps;
static unsigned wheel_timer;
static void push(uint32_t id) {
    if (id == 1) closed = 1;
    // A reset must cancel pending trackpad deltas, including menu and button resets.
    if (id==28 || id==0x10000u+'0') { wheel_steps=0; wheel_fraction=0; }
    // GTK emits many scroll and resize signals before the reader can redraw.
    if ((id==15 || id==16 || id==18) && tail!=head && queue[(tail-1)%128]==id) return;
    if (tail-head < 128) queue[(tail++) % 128] = id;
}
void leaf_emit(uint32_t id) { push(id); }
#ifdef __APPLE__
// Finder's Open With uses the same bounded, read-only selection path as a drop.
int leaf_open_file(const char *path) {
    if (!path || path[0]!='/' || strlen(path)>=sizeof dropped ||
        dropped[0] || tail-head>=128 || closed) return 0;
    memcpy(dropped,path,strlen(path)+1);
    push(34);
    return 1;
}
#endif
static void signal_cb(Widget w,void *id) { (void)w; push((uint32_t)(uintptr_t)id); }
void leaf_watch(Widget w,const char *name,uint32_t id) {
    g_signal_connect_data(w,name,(void(*)(void))signal_cb,(void*)(uintptr_t)id,NULL,0);
}
extern Widget gtk_window_get_focus(Widget);
extern const char *gtk_widget_get_name(Widget);
#ifdef __APPLE__
static Widget edit_window;
// The Quartz backend does not consistently map Command to GTK's editing
// bindings. Let AppKit's responder chain fall back to the focused GTK widget.
int leaf_edit(char key,int execute) {
    extern int g_type_check_instance_is_a(Widget,uintptr_t);
    extern uintptr_t gtk_editable_get_type(void),gtk_label_get_type(void);
    extern int gtk_label_get_selectable(Widget);
    extern void gtk_label_select_region(Widget,int,int);
    extern void gtk_editable_select_region(Widget,int,int);
    extern void gtk_editable_cut_clipboard(Widget);
    extern void gtk_editable_copy_clipboard(Widget);
    extern void gtk_editable_paste_clipboard(Widget);
    extern void g_signal_emit_by_name(Widget,const char*,...);
    Widget focus=edit_window?gtk_window_get_focus(edit_window):NULL;
    if (!focus) return 0;
    if (g_type_check_instance_is_a(focus,gtk_editable_get_type())) {
        if (execute) {
            if (key=='a') gtk_editable_select_region(focus,0,-1);
            if (key=='x') gtk_editable_cut_clipboard(focus);
            if (key=='c') gtk_editable_copy_clipboard(focus);
            if (key=='v') gtk_editable_paste_clipboard(focus);
        }
        return 1;
    }
    if ((key=='a' || key=='c') && g_type_check_instance_is_a(focus,gtk_label_get_type()) &&
        gtk_label_get_selectable(focus)) {
        if (execute && key=='a') gtk_label_select_region(focus,0,-1);
        if (execute && key=='c') g_signal_emit_by_name(focus,"copy-clipboard");
        return 1;
    }
    return 0;
}
#endif
static int key_cb(Widget w,void *ev,void *ctx) {
    unsigned key=0, mods=0; (void)w; (void)ctx;
    if (!gdk_event_get_keyval(ev,&key) || !gdk_event_get_state(ev,&mods)) return 0;
#ifdef __APPLE__
    // Quartz reports Command as GDK_MOD2_MASK, distinct from Control.
    if (mods & 16) {
        if (leaf_mac_key(ev)) return 1;
        if (key=='+' || key==0xffab) { push(0x10000u + '+'); return 1; }
        return 0; // let GTK handle editing, selection and input methods
    }
#endif
    if (key==0xffc8) { push(33); return 1; } // F11
    if (key==0xffc0) { push((mods&1)?14:13); return 1; } // F3 / Shift+F3
    if ((mods&8) && (key==0xff51 || key==0xff53)) { push(key==0xff51?31:32); return 1; }
    if (key==0xff1b) { push(0x10000u + 27); return 1; }
    if (!(mods & 4)) {
        if (key==0xff55 || key==0xff56) { push(key==0xff55?50:51); return 1; }
        return 0;
    }
    if (key==0xffab) key='+';
    if (key==0xffad) key='-';
    if (key==0xffb0) key='0';
    if (key=='o' || key=='O') key=(mods&1)?'O':'o';
    // Keep text editing shortcuts inside the focused search box.
    if (key>=0xff50 && key<=0xff57) {
        Widget focus=gtk_window_get_focus(w);
        const char *name=focus?gtk_widget_get_name(focus):NULL;
        if (name && (!strcmp(name,"search") || !strcmp(name,"findentry"))) return 0;
    }
    if (key==0xff50 || key==0xff57) { push(key==0xff50?52:53); return 1; }
    if (key==0xff51 || key==0xff53) { push(key==0xff51?54:55); return 1; }
    if (key>127 || !strchr("fFkKoOqQ+-=0123dDrRtTbB", (int)key)) return 0;
    push(0x10000u + key); return 1;
}
// Keep high-resolution wheel deltas. Coalesce a burst into a single reflow.
static int send_zoom(void *unused) {
    (void)unused;
    wheel_timer=0;
    if (wheel_steps) push(39);
    return 0;
}
int leaf_wheel_steps(void) {
    int n=wheel_steps;
    wheel_steps=0;
    return n;
}
// Accumulate raw wheel units before division. For example, six messages of
// 20 units are exactly one notch, even though 1/6 is not exactly representable.
enum { UNITS_PER_NOTCH=120 };
static void wheel(double units) {
    if (wheel_fraction*units<0) wheel_fraction=0;
    wheel_fraction+=units;
    if (wheel_fraction>=UNITS_PER_NOTCH || wheel_fraction<=-UNITS_PER_NOTCH) {
        int ticks=(int)(wheel_fraction/UNITS_PER_NOTCH);
        wheel_fraction-=ticks*UNITS_PER_NOTCH;
        wheel_steps+=ticks;
        if (!wheel_timer) wheel_timer=g_timeout_add(30,send_zoom,NULL);
    }
}
#ifdef _WIN32
extern void gdk_window_add_filter(Widget,int(*)(void*,void*,void*),void*);
// GDK can route a wheel event by the current pointer position rather than the
// original target. Accept Ctrl+wheel addressed to this reader before retargeting.
static int native_wheel(void *native,void *ev,void *owner) {
    (void)ev;
    MSG *msg=native;
    if (msg->message!=WM_MOUSEWHEEL || !(LOWORD(msg->wParam)&MK_CONTROL) ||
        (owner!=msg->hwnd && !IsChild(owner,msg->hwnd)) || !IsWindowEnabled(owner)) return 0;
    wheel((short)HIWORD(msg->wParam));
    return 2; // GDK_FILTER_REMOVE: the same notch cannot reach GTK twice.
}
#endif
extern int gdk_event_get_scroll_direction(void*,int*);
extern int gdk_event_get_scroll_deltas(void*,double*,double*);
static int zoom_cb(Widget w,void *ev,void *unused) {
    unsigned mods=0;
    int dir;
    double x=0,y=0;
    if (!gdk_event_get_state(ev,&mods)) return 0;
#ifdef __APPLE__
    // Quartz sends a second, emulated event for precise trackpad scrolling.
    extern int gdk_event_get_pointer_emulated(void*);
    if (!(mods & (4|16))) return 0;
    if (gdk_event_get_pointer_emulated(ev)) return 1;
#else
    if (!(mods & 4)) return 0;
#endif
    if (gdk_event_get_scroll_direction(ev,&dir) && (dir==0 || dir==1)) y=dir==0?-1:1;
    else {
        if (!gdk_event_get_scroll_deltas(ev,&x,&y)) return 0;
#ifdef __APPLE__
        // Quartz smooth deltas are in points. Accumulate a short gesture per step.
        y /= 40.0;
#endif
    }
    wheel(-y*UNITS_PER_NOTCH);
    return 1;
}
void leaf_zoom(Widget page) {
    g_signal_connect_data(page,"scroll-event",(void(*)(void))zoom_cb,NULL,NULL,0);
}
extern void gtk_drag_dest_set(Widget,int,void*,int,int);
extern void gtk_drag_dest_add_uri_targets(Widget);
extern char **gtk_selection_data_get_uris(Widget);
extern char *g_filename_from_uri(const char*,char**,void*);
extern void g_strfreev(char**);
static void drop_cb(Widget w,Widget ctx,int x,int y,Widget data,unsigned kind,unsigned when,void *arg) {
    char **list=gtk_selection_data_get_uris(data);
    char *host=NULL;
    char *path=(list && list[0] && !list[1])?g_filename_from_uri(list[0],&host,NULL):NULL;
    if (path && (!host || !*host) && strlen(path)<sizeof dropped) {
#ifdef _WIN32
        for (char *p=path;*p;p++) if (*p=='\\') *p='/';
#endif
        memcpy(dropped,path,strlen(path)+1);
    } else dropped[0]=0;
    g_free(host); g_free(path); g_strfreev(list);
    push(34);
}
uint64_t leaf_drop(char *out,size_t cap) {
    size_t n=strlen(dropped);
    if (n>cap) return 0;
    memcpy(out,dropped,n); dropped[0]=0; return n;
}
void leaf_keys(Widget w) {
#ifdef __APPLE__
    extern void g_object_add_weak_pointer(Widget,Widget*);
    edit_window=w;
    g_object_add_weak_pointer(w,&edit_window);
#endif
    gtk_drag_dest_set(w,7,NULL,0,2);
    gtk_drag_dest_add_uri_targets(w);
    g_signal_connect_data(w,"drag-data-received",(void(*)(void))drop_cb,NULL,NULL,0);
    g_signal_connect_data(w,"key-press-event",(void(*)(void))key_cb,NULL,NULL,0);
}
uint32_t leaf_next(void) {
    while (head==tail && !closed) g_main_context_iteration(NULL,1);
    return closed ? 1 : queue[(head++) % 128];
}
extern int g_source_remove(unsigned);
static int later_cb(void *id) {
    if ((uintptr_t)id==42) reshape_timer=0;
    push((uint32_t)(uintptr_t)id); return 0;
}
void leaf_later(uint32_t id) {
    // Reflow charts once after resizing instead of rebuilding during every drag.
    if (id==42 && reshape_timer) g_source_remove(reshape_timer);
    unsigned timer=g_timeout_add(id==42?110:35,later_cb,(void*)(uintptr_t)id);
    if (id==42) reshape_timer=timer;
}
#ifdef __APPLE__
// New blocks start at 1x1. The widget's frame clock pauses while the reader
// is hidden, and GTK drops its callback if the article is replaced again.
static int allocated_tick(Widget block,void *clock,void *id) {
    (void)clock;
    if (gtk_widget_get_allocated_width(block)<=1) return 1;
    push((uint32_t)(uintptr_t)id);
    return 0;
}
#endif
int leaf_allocated_or_notify(Widget block,uint32_t id) {
#ifdef __APPLE__
    extern unsigned gtk_widget_add_tick_callback(Widget,int(*)(Widget,void*,void*),void*,void(*)(void*));
    if (gtk_widget_get_allocated_width(block)<=1) {
        gtk_widget_add_tick_callback(block,allocated_tick,(void*)(uintptr_t)id,NULL);
        return 0;
    }
#else
    (void)block; (void)id;
#endif
    return 1;
}
static size_t copy_text(const char *s,uint8_t *out,size_t cap) {
    size_t n=s?strlen(s):0;
    if (n>cap) return 0;
    if (n) memcpy(out,s,n);
    return n;
}
uint64_t leaf_input(Widget w,uint8_t *out,size_t cap) {
    return copy_text(gtk_entry_get_text(w),out,cap);
}
uint64_t leaf_choose(Widget parent,int folder,const char *title,const char *cancel,const char *ok,uint8_t *out,size_t cap) {
#if defined(_WIN32) || defined(__APPLE__)
    // GTK delegates to the Windows shell or the Quartz NSOpenPanel.
    extern Widget gtk_file_chooser_native_new(const char*,Widget,int,const char*,const char*);
    extern int gtk_native_dialog_run(Widget);
    extern void gtk_native_dialog_destroy(Widget);
    extern void g_object_unref(Widget);
    extern Widget gtk_file_filter_new(void);
    extern void gtk_file_filter_set_name(Widget,const char*);
    extern void gtk_file_filter_add_pattern(Widget,const char*);
    extern void gtk_file_chooser_add_filter(Widget,Widget);
    Widget d=gtk_file_chooser_native_new(title,parent,folder?2:0,ok,cancel);
    if (!folder) {
        Widget filter=gtk_file_filter_new();
        gtk_file_filter_set_name(filter,"Markdown (*.md, *.markdown)");
        gtk_file_filter_add_pattern(filter,"*.md");
        gtk_file_filter_add_pattern(filter,"*.markdown");
        gtk_file_chooser_add_filter(d,filter);
    }
    char *s=gtk_native_dialog_run(d)==-3?gtk_file_chooser_get_filename(d):NULL;
#ifdef _WIN32
    if (s) for (char *p=s;*p;p++) if (*p=='\\') *p='/';
#endif
    size_t n=copy_text(s,out,cap);
    g_free(s); gtk_native_dialog_destroy(d); g_object_unref(d);
    return n;
#else
    Widget d=gtk_file_chooser_dialog_new(title,parent,folder?2:0,cancel,-6,ok,-3,NULL);
    gtk_file_chooser_set_local_only(d,1);
    char *s=gtk_dialog_run(d)==-3?gtk_file_chooser_get_filename(d):NULL;
    size_t n=copy_text(s,out,cap);
    g_free(s); gtk_widget_destroy(d);
    return n;
#endif
}
static void remove_child(Widget w,void *unused) { (void)unused; gtk_widget_destroy(w); }
void leaf_clear(Widget parent) { gtk_container_foreach(parent,remove_child,NULL); }
void leaf_reveal(Widget scroll,Widget content,Widget child) {
    int x=0, y=0;
    if (child && !gtk_widget_translate_coordinates(child,content,0,0,&x,&y)) return;
    gtk_adjustment_set_value(gtk_scrolled_window_get_vadjustment(scroll),y>leaf_px(20)?y-leaf_px(20):0);
}
/* Never delegate link activation to a URI handler. Only a numeric block index
   reaches the in-memory resolver, which is owned by the Blood application. */
static int link_cb(Widget w,const char *uri,void *id) {
    (void)w; (void)uri; push((uint32_t)(uintptr_t)id); return 1;
}
void leaf_link(Widget w,uint32_t id) {
    g_signal_connect_data(w,"activate-link",(void(*)(void))link_cb,(void*)(uintptr_t)id,NULL,0);
}
extern int gtk_widget_get_allocated_height(Widget);
extern Widget gtk_widget_get_window(Widget);
extern unsigned gdk_window_get_state(Widget);
extern void gtk_window_maximize(Widget);
// Use the same icon in Explorer, the caption and the Windows task switcher.
void leaf_frame(Widget window,int dark) {
#ifdef _WIN32
    Widget surface=gtk_widget_get_window(window);
    if (!surface) return;
    HWND hwnd=gdk_win32_window_get_handle(surface);
    static HWND reader;
    if (!reader) {
        reader=hwnd;
        gdk_window_add_filter(NULL,native_wheel,reader);
    }
    HINSTANCE module=GetModuleHandleW(NULL);
    for (int is_small=0;is_small<2;is_small++) {
        int n=GetSystemMetrics(is_small?SM_CXSMICON:SM_CXICON);
        HICON icon=(HICON)LoadImageW(module,MAKEINTRESOURCEW(1),IMAGE_ICON,n,n,LR_SHARED);
        if (icon) SendMessageW(hwnd,WM_SETICON,is_small?ICON_SMALL:ICON_BIG,(LPARAM)icon);
    }
    BOOL mode=!!dark;
    // Older Windows builds can ignore the optional immersive dark caption.
    DwmSetWindowAttribute(hwnd,20,&mode,sizeof(mode));
#elif defined(__APPLE__)
    leaf_mac_appearance(dark);
    // Quartz only applies zoom to a mapped window. This is the first call
    // after the reader has shown it. Later calls only update the appearance.
    if (restore_zoom) {
        restore_zoom=0;
        gtk_window_maximize(window);
    }
#else
    (void)window; (void)dark;
#endif
}

int leaf_confirm_clear(Widget window) {
#ifdef _WIN32
    Widget surface=gtk_widget_get_window(window);
    if (!surface) return 0;
    HWND hwnd=gdk_win32_window_get_handle(surface);
    return MessageBoxW(hwnd,L"清空所有最近文档、阅读进度和本地全文索引？\n\n"
        L"收藏、外观设置和原文件都会保留。",L"Bloodslide · 清空阅读记录",
        MB_YESNO|MB_DEFBUTTON2|MB_ICONQUESTION)==IDYES;
#elif defined(__APPLE__)
    (void)window;
    return leaf_mac_confirm_clear();
#else
    (void)window; return 1;
#endif
}
static int last_width,normal_width,normal_height,maximized;
int leaf_geometry(int field) {
    return field==0?normal_width:field==1?normal_height:maximized;
}
int leaf_restore(Widget w,int x,int y,int maxim) {
#ifdef _WIN32
    RECT a;
    if (x>0 && y>0 && SystemParametersInfoW(SPI_GETWORKAREA,0,&a,0)) {
        int aw=a.right-a.left,ah=a.bottom-a.top;
        int width=min(leaf_px(max(350,x)),aw-leaf_px(30));
        int height=min(leaf_px(max(330,y)),ah-leaf_px(64));
        center_window(w,&a,width,height);
        normal_width=units(width);
        normal_height=units(height);
        boot_width=normal_width;
    }
    if (maxim) gtk_window_maximize(w);
#elif defined(__APPLE__)
    leaf_mac_size(&x,&y);
    gtk_window_set_default_size(w,x,y);
    normal_width=boot_width=x;
    normal_height=y;
    restore_zoom=maxim;
#endif
    return boot_width;
}
static void resize_cb(Widget w,void *allocation,void *id) {
    (void)allocation;
    int width=gtk_widget_get_allocated_width(w);
    Widget surface=gtk_widget_get_window(w);
    if (surface) {
        unsigned flags=gdk_window_get_state(surface);
        if (!(flags & (2|16))) { // Don't persist iconified or fullscreen geometry.
            maximized=!!(flags&4);
            if (!maximized && width>1) {
                normal_width=units(width);
                normal_height=units(gtk_widget_get_allocated_height(w));
            }
        }
    }
    if (width!=last_width) { last_width=width; push((uint32_t)(uintptr_t)id); }
}
#ifdef __APPLE__
// The green traffic light and Mission Control can change fullscreen state
// without ever sending a reader command. Quartz updates GDK before this signal.
static int window_state_cb(Widget w,void *event,void *unused) {
    (void)event; (void)unused;
    Widget surface=gtk_widget_get_window(w);
    if (surface) push((gdk_window_get_state(surface)&16)?43:44);
    return 0;
}
#endif
void leaf_resize(Widget w,uint32_t id) {
    g_signal_connect_data(w,"size-allocate",(void(*)(void))resize_cb,(void*)(uintptr_t)id,NULL,0);
#ifdef __APPLE__
    g_signal_connect_data(w,"window-state-event",(void(*)(void))window_state_cb,NULL,NULL,0);
#endif
}
int leaf_position(Widget parent,Widget child) {
    int x=0,y=0;
    return gtk_widget_translate_coordinates(child,parent,0,0,&x,&y)?y:0;
}
