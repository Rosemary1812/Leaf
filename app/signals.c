/* GTK 3 callback/varargs glue. No documents, layout, CSS or app state here.
   The public ABI uses opaque handles so the build only needs runtime libraries. */
#include <stdint.h>
#include <stddef.h>
#include <string.h>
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

int leaf_init(void) { return gtk_init_check(NULL,NULL); }
static uint32_t queue[128], head, tail;
static int closed;
static void push(uint32_t id) {
    if (id == 1) closed = 1;
    if (tail-head < 128) queue[(tail++) % 128] = id;
}
void leaf_emit(uint32_t id) { push(id); }
static void signal_cb(Widget w,void *id) { (void)w; push((uint32_t)(uintptr_t)id); }
void leaf_watch(Widget w,const char *name,uint32_t id) {
    g_signal_connect_data(w,name,(void(*)(void))signal_cb,(void*)(uintptr_t)id,NULL,0);
}
static int key_cb(Widget w,void *ev,void *ctx) {
    unsigned key=0, mods=0; (void)w; (void)ctx;
    if (!gdk_event_get_keyval(ev,&key) || !gdk_event_get_state(ev,&mods)) return 0;
    if (key==0xff1b) { push(0x10000u + 27); return 1; }
    if (!(mods & 4)) {
        if (key==0xff55 || key==0xff56) { push(key==0xff55?50:51); return 1; }
        return 0;
    }
    if (key==0xff50 || key==0xff57) { push(key==0xff50?52:53); return 1; }
    if (key==0xff51 || key==0xff53) { push(key==0xff51?54:55); return 1; }
    if (key>127 || !strchr("fFkKoOqQ+-=0123dDrRtTbB", (int)key)) return 0;
    push(0x10000u + key); return 1;
}
void leaf_keys(Widget w) {
    g_signal_connect_data(w,"key-press-event",(void(*)(void))key_cb,NULL,NULL,0);
}
uint32_t leaf_next(void) {
    while (head==tail && !closed) g_main_context_iteration(NULL,1);
    return closed ? 1 : queue[(head++) % 128];
}
static int later_cb(void *id) { push((uint32_t)(uintptr_t)id); return 0; }
void leaf_later(uint32_t id) { g_timeout_add(45,later_cb,(void*)(uintptr_t)id); }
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
    Widget d=gtk_file_chooser_dialog_new(title,parent,folder?2:0,cancel,-6,ok,-3,NULL);
    gtk_file_chooser_set_local_only(d,1);
    char *s=gtk_dialog_run(d)==-3?gtk_file_chooser_get_filename(d):NULL;
    size_t n=copy_text(s,out,cap);
    g_free(s); gtk_widget_destroy(d);
    return n;
}
static void remove_child(Widget w,void *unused) { (void)unused; gtk_widget_destroy(w); }
void leaf_clear(Widget parent) { gtk_container_foreach(parent,remove_child,NULL); }
void leaf_reveal(Widget scroll,Widget content,Widget child) {
    int x=0, y=0;
    if (child && !gtk_widget_translate_coordinates(child,content,0,0,&x,&y)) return;
    gtk_adjustment_set_value(gtk_scrolled_window_get_vadjustment(scroll),y>20?y-20:0);
}
/* Never delegate link activation to a URI handler. Only a numeric block index
   reaches the in-memory resolver, which is owned by the Blood application. */
static int link_cb(Widget w,const char *uri,void *id) {
    (void)w; (void)uri; push((uint32_t)(uintptr_t)id); return 1;
}
void leaf_link(Widget w,uint32_t id) {
    g_signal_connect_data(w,"activate-link",(void(*)(void))link_cb,(void*)(uintptr_t)id,NULL,0);
}
extern int gtk_widget_get_allocated_width(Widget);
static int last_width;
static void resize_cb(Widget w,void *allocation,void *id) {
    (void)allocation;
    int width=gtk_widget_get_allocated_width(w);
    if (width!=last_width) { last_width=width; push((uint32_t)(uintptr_t)id); }
}
void leaf_resize(Widget w,uint32_t id) {
    g_signal_connect_data(w,"size-allocate",(void(*)(void))resize_cb,(void*)(uintptr_t)id,NULL,0);
}
int leaf_position(Widget parent,Widget child) {
    int x=0,y=0;
    return gtk_widget_translate_coordinates(child,parent,0,0,&x,&y)?y:0;
}
