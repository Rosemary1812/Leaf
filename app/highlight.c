/* Add exact matches to the active paragraph without rewriting the Markdown
   markup. GTK and GLib both use byte offsets into the rendered UTF-8 string. */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
typedef void *Obj;
typedef struct { void *klass; unsigned start_index, end_index; } Attribute;
extern uintptr_t gtk_label_get_type(void);
extern uintptr_t gtk_container_get_type(void);
extern int g_type_check_instance_is_a(Obj,uintptr_t);
extern void gtk_container_foreach(Obj,void(*)(Obj,void*),void*);
extern const char *gtk_label_get_text(Obj);
extern const char *gtk_widget_get_name(Obj);
extern void gtk_label_set_attributes(Obj,Obj);
extern Obj pango_attr_list_new(void);
extern void pango_attr_list_unref(Obj);
extern void pango_attr_list_insert(Obj,Attribute*);
extern Attribute *pango_attr_foreground_new(uint16_t,uint16_t,uint16_t);
extern Attribute *pango_attr_background_new(uint16_t,uint16_t,uint16_t);
extern char *g_regex_escape_string(const char*,int);
extern Obj g_regex_new(const char*,int,int,Obj*);
extern Obj g_regex_ref(Obj);
extern void g_regex_unref(Obj);
extern int g_regex_match(Obj,const char*,int,Obj*);
extern int g_match_info_fetch_pos(Obj,int,int*,int*);
extern int g_match_info_next(Obj,Obj*);
extern void g_match_info_free(Obj);
extern void g_free(void*);
extern Obj g_object_get_data(Obj,const char*);
extern void g_object_set_data_full(Obj,const char*,void*,void(*)(void*));

typedef struct { Obj regex; unsigned fg,bg; } Mark;
static const char key[]="leaf-match";
static void release(void *data) {
    Mark *mark=data;
    g_regex_unref(mark->regex);
    free(mark);
}
static void paint(Obj w,Mark *mark) {
    Obj info=NULL, attrs=pango_attr_list_new();
    if (g_regex_match(mark->regex,gtk_label_get_text(w),0,&info)) {
        // Keep attribute allocation bounded even on single-character searches.
        for (unsigned n=0;n<256;n++) {
            int a,b;
            if (!g_match_info_fetch_pos(info,0,&a,&b) || b<=a) break;
            unsigned f=mark->fg, g=mark->bg;
            Attribute *fg=pango_attr_foreground_new((f>>16)*257,((f>>8)&255)*257,(f&255)*257);
            Attribute *bg=pango_attr_background_new((g>>16)*257,((g>>8)&255)*257,(g&255)*257);
            fg->start_index=bg->start_index=a;
            fg->end_index=bg->end_index=b;
            pango_attr_list_insert(attrs,bg);
            pango_attr_list_insert(attrs,fg);
            if (!g_match_info_next(info,NULL)) break;
        }
    }
    if (info) g_match_info_free(info);
    gtk_label_set_attributes(w,attrs);
    pango_attr_list_unref(attrs);
}
void leaf_mark_ready(Obj w) {
    Mark *mark=g_object_get_data(w,key);
    if (mark) {
        paint(w,mark);
        g_object_set_data_full(w,key,NULL,NULL);
    }
}
static void visit(Obj w,void *data) {
    Mark *mark=data;
    if (g_type_check_instance_is_a(w,gtk_container_get_type())) {
        gtk_container_foreach(w,visit,data);
    } else if (g_type_check_instance_is_a(w,gtk_label_get_type())) {
        if (!strcmp(gtk_widget_get_name(w),"lang")) return;
        g_object_set_data_full(w,key,NULL,NULL);
        if (!mark->regex) gtk_label_set_attributes(w,NULL);
        else if (*gtk_label_get_text(w)) paint(w,mark);
        else {
            // An offscreen label can be empty until longread materializes it.
            Mark *copy=malloc(sizeof *copy);
            if (copy) {
                *copy=*mark;
                copy->regex=g_regex_ref(mark->regex);
                g_object_set_data_full(w,key,copy,release);
            }
        }
    }
}
void leaf_mark(Obj w,const char *query,const char *fg,const char *bg) {
    Mark mark={0};
    if (*query) {
        char *escaped=g_regex_escape_string(query,-1);
        mark.regex=g_regex_new(escaped,1,0,NULL); // G_REGEX_CASELESS, literal query
        g_free(escaped);
        mark.fg=(unsigned)strtoul(fg+1,NULL,16);
        mark.bg=(unsigned)strtoul(bg+1,NULL,16);
    }
    visit(w,&mark);
    if (mark.regex) g_regex_unref(mark.regex);
}
