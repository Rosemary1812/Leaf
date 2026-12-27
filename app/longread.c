/* Keep the same selectable labels for every block. For long articles, defer
   Pango layout of offscreen paragraphs until just before they are needed. */
#include <stddef.h>
#include <string.h>
typedef void *Obj;
extern void gtk_label_set_markup(Obj,const char *);
extern void gtk_adjustment_set_value(Obj,double);
#ifdef _WIN32
extern int leaf_px(int);
extern void leaf_mark_ready(Obj);
extern unsigned g_idle_add_full(int,int(*)(void*),void*,void(*)(void*));
extern Obj gtk_scrolled_window_get_vadjustment(Obj);
extern double gtk_adjustment_get_page_size(Obj);
extern double gtk_adjustment_get_value(Obj);
extern double gtk_adjustment_get_upper(Obj);
extern void gtk_widget_set_size_request(Obj,int,int);
extern int gtk_widget_get_allocated_height(Obj);
extern int gtk_widget_get_allocated_width(Obj);
extern void gtk_widget_get_preferred_height_for_width(Obj,int,int*,int*);
extern int gtk_widget_translate_coordinates(Obj,Obj,int,int,int*,int*);
extern void gtk_container_foreach(Obj,void(*)(Obj,void*),void*);
extern unsigned long g_signal_connect_data(Obj,const char*,void(*)(void),void*,void(*)(void*,void*),int);
extern Obj g_object_get_data(Obj,const char*);
extern void g_object_set_data_full(Obj,const char*,void*,void(*)(void*));
extern void g_free(void*);
extern char *g_strdup(const char*);

static struct {
    Obj sheet,adj;
    int width,size,n,remaining,shift;
    double top,start,end,ratio,last;
    double deferred_target,old_span;
} plan;
static const char key[]="leaf-deferred";
static unsigned pending;

static void expand(Obj w,void *unused) {
    (void)unused;
    const char *markup=g_object_get_data(w,key);
    int x,y;
    if (!markup || !gtk_widget_translate_coordinates(w,plan.sheet,0,0,&x,&y)) return;
    int height=gtk_widget_get_allocated_height(w);
    if (height<=1 || y>=plan.end || y+height<=plan.start) return;
    gtk_widget_set_size_request(w,-1,-1);
    gtk_label_set_markup(w,markup);
    leaf_mark_ready(w);
    g_object_set_data_full(w,key,NULL,NULL);
    plan.remaining--;
    if (plan.ratio<0 && y<plan.top && y+height<=plan.top+leaf_px(20)) {
        int minimum,natural;
        gtk_widget_get_preferred_height_for_width(w,gtk_widget_get_allocated_width(w),&minimum,&natural);
        plan.shift+=natural-height;
    }
}

static int update(void *unused) {
    (void)unused;
    pending=0;
    Obj adj=plan.adj;
    if (!adj || !plan.width) return 0;
    double height=gtk_adjustment_get_page_size(adj);
    if (height<=0) return 0;
    plan.top=gtk_adjustment_get_value(adj);
    double span=gtk_adjustment_get_upper(adj)-height;
    // GTK clamps a correction against the old range until layout finishes.
    // Ignore duplicate idle callbacks and yield to any intervening user scroll.
    if (plan.deferred_target>0) {
        if (plan.top==plan.old_span) {
            if (span!=plan.old_span) {
                gtk_adjustment_set_value(adj,plan.deferred_target);
                plan.top=gtk_adjustment_get_value(adj);
                plan.old_span=span;
            }
            if (span>=plan.deferred_target) plan.deferred_target=0;
        } else plan.deferred_target=0;
    }
    // Keep the saved fraction while the initial allocation settles. Any new
    // scroll from the user immediately takes precedence.
    // A shrinking range can temporarily clamp the old offset to its end.
    // This is still a restore, not an explicit scroll to the final page.
    if (plan.top!=plan.last && !(plan.last>span && plan.top==span)) plan.ratio=-1;
    if (!plan.deferred_target && plan.ratio<0 && span>0 && plan.top==span) plan.ratio=1;
    if (span>0 && plan.ratio>=0) {
        plan.top=plan.last=(int)(span*plan.ratio+.5);
        gtk_adjustment_set_value(adj,plan.top);
    }
    plan.start=plan.top-height*.5;
    plan.end=plan.top+height*2;
    plan.shift=0;
    if (plan.remaining) gtk_container_foreach(plan.sheet,expand,NULL);
    // Keep the next line in the same place as earlier paragraphs are measured.
    if (plan.shift) {
        double target=(plan.deferred_target ? plan.deferred_target : plan.top)+plan.shift;
        if (target>span) {
            plan.old_span=span;
            plan.deferred_target=target;
        } else plan.deferred_target=0;
        gtk_adjustment_set_value(adj,target);
    }
    return 0;
}

// GTK may emit adjustment signals while replacing the sheet and before the
// labels have allocations. Run after layout (110) and before redraw (120).
// The callback only accesses the current live sheet.
static void changed(Obj adj,void *unused) {
    (void)unused;
    if (adj==plan.adj && plan.width && !pending)
        pending=g_idle_add_full(115,update,NULL,NULL);
}

static void destroyed(Obj sheet,void *unused) {
    (void)unused;
    if (sheet==plan.sheet) memset(&plan,0,sizeof(plan));
}

void leaf_text_plan(Obj page,Obj sheet,int width,int size) {
    Obj adj=gtk_scrolled_window_get_vadjustment(page);
    if (adj!=plan.adj) {
        g_signal_connect_data(adj,"value-changed",(void(*)(void))changed,NULL,NULL,0);
        g_signal_connect_data(adj,"changed",(void(*)(void))changed,NULL,NULL,0);
    }
    if (sheet!=plan.sheet) {
        g_signal_connect_data(sheet,"destroy",(void(*)(void))destroyed,NULL,NULL,0);
    }
    plan.adj=adj;
    plan.sheet=sheet;
    plan.width=width;
    plan.size=size;
    plan.n=plan.remaining=0;
    plan.deferred_target=0;
    plan.ratio=-1;
    changed(adj,NULL);
}

// Estimate height in logical pixels. Exact heights are supplied by GTK.
static int height_hint(const char *markup) {
    unsigned cells=0,lines=1;
    for (const unsigned char *p=(const unsigned char*)markup;*p;p++) {
        if (*p=='<') { while (p[1] && *p!='>') p++; continue; }
        if (*p=='&') { while (p[1] && *p!=';') p++; }
        if (*p=='\n') lines++;
        else if (*p<128) cells++;
        else if (*p>=192) cells+=2;
    }
    lines+=cells*plan.size/(2*plan.width);
    return leaf_px(16+(int)(lines*plan.size*1.72));
}

static void resize_hint(Obj w,void *unused) {
    (void)unused;
    const char *markup=g_object_get_data(w,key);
    if (markup) gtk_widget_set_size_request(w,-1,height_hint(markup));
}

void leaf_text_resize(int width) {
    if (!plan.sheet || !plan.width || width<=0 || width==plan.width) return;
    plan.width=width;
    if (plan.remaining) gtk_container_foreach(plan.sheet,resize_hint,NULL);
}

void leaf_text_run(Obj w,const char *markup) {
    if (!plan.width || ++plan.n<=12) { gtk_label_set_markup(w,markup); return; }
    g_object_set_data_full(w,key,g_strdup(markup),g_free);
    gtk_widget_set_size_request(w,-1,height_hint(markup));
    plan.remaining++;
}
#else
void leaf_text_resize(int width) { (void)width; }
void leaf_text_plan(Obj page,Obj sheet,int width,int size) {
    (void)page; (void)sheet; (void)width; (void)size;
}
void leaf_text_run(Obj w,const char *markup) { gtk_label_set_markup(w,markup); }
#endif

void leaf_text_restore(Obj adj,double value) {
#ifdef _WIN32
    if (adj==plan.adj && plan.width) {
        double span=gtk_adjustment_get_upper(adj)-gtk_adjustment_get_page_size(adj);
        plan.deferred_target=0;
        plan.ratio=span>0 ? value/span : -1;
        plan.last=value;
    }
#endif
    gtk_adjustment_set_value(adj,value);
}
