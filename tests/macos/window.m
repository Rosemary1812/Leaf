// Test-only GTK module. Drive the unmodified bundle in its own CI VM, with
// app-local NSEvents. Never send input to the system or capture other windows.
#import <AppKit/AppKit.h>
#include <gtk/gtk.h>
#include <gdk/gdkquartz.h>
#include <gdk/quartz/gdkquartz-cocoa-access.h>
#include <unistd.h>

static GtkWidget *window;
static NSWindow *native;
static int stage, attempts;

static void require(gboolean ok, const char *message) {
    if (!ok) {
        fprintf(stderr, "FAIL window stage %d: %s\n", stage, message);
        _exit(1);
    }
}

static GtkWidget *find(GtkWidget *root, const char *name) {
    if (root && !strcmp(gtk_widget_get_name(root), name)) return root;
    if (!GTK_IS_CONTAINER(root)) return NULL;
    GList *children = gtk_container_get_children(GTK_CONTAINER(root));
    GtkWidget *result = NULL;
    for (GList *i = children; i && !result; i = i->next)
        result = find(i->data, name);
    g_list_free(children);
    return result;
}

static void check_media(GtkWidget *w, gpointer data) {
    int *counts = data;
    if (GTK_IS_IMAGE(w) && gtk_image_get_storage_type(GTK_IMAGE(w)) == GTK_IMAGE_PIXBUF)
        counts[0]++;
    if (GTK_IS_DRAWING_AREA(w)) counts[1]++;
    if (GTK_IS_CONTAINER(w)) gtk_container_foreach(GTK_CONTAINER(w), check_media, data);
}

static void capture(const char *file) {
    int width = gtk_widget_get_allocated_width(window), height = gtk_widget_get_allocated_height(window);
    require(native.isVisible && width >= 350 && height >= 315, "reader not visible");
    cairo_surface_t *image = cairo_image_surface_create(CAIRO_FORMAT_RGB24, width, height);
    cairo_t *cr = cairo_create(image);
    gtk_widget_draw(window, cr);
    cairo_destroy(cr);
    require(cairo_surface_write_to_png(image, file) == CAIRO_STATUS_SUCCESS, "PNG write");
    cairo_surface_destroy(image);
    fprintf(stderr, "Captured %s (%d x %d) - %s\n", file, width, height, native.title.UTF8String);
}

static void press(NSString *characters, unsigned short code, NSEventModifierFlags modifiers) {
    for (NSEventType type = NSEventTypeKeyDown; type <= NSEventTypeKeyUp; ++type) {
        NSEvent *event = [NSEvent keyEventWithType:type location:NSZeroPoint
                modifierFlags:modifiers timestamp:NSProcessInfo.processInfo.systemUptime
                windowNumber:native.windowNumber context:nil characters:characters
                charactersIgnoringModifiers:characters isARepeat:NO keyCode:code];
        [NSApp postEvent:event atStart:NO];
    }
}

static gboolean step(gpointer unused) {
    @autoreleasepool {
        require(++attempts < 50, "timeout waiting for UI state");
        if (!window) {
            GList *windows = gtk_window_list_toplevels();
            for (GList *i = windows; i; i = i->next)
                if (gtk_widget_get_mapped(i->data) && !strcmp(gtk_widget_get_name(i->data), "leaf"))
                    window = i->data;
            g_list_free(windows);
            if (!window) return G_SOURCE_CONTINUE;
            native = gdk_quartz_window_get_nswindow(gtk_widget_get_window(window));
            require(native != nil, "no Quartz window");
            return G_SOURCE_CONTINUE;
        }
        GtkWidget *findbar = find(window, "findbar");
        switch (stage) {
        case 0: {
            if (!native.isVisible) return G_SOURCE_CONTINUE;
            capture("reading.png");
            require([native.title containsString:@"本地搜索.md"], "wrong file");
            GtkWidget *search = find(window, "search");
            const char *hint = GTK_IS_ENTRY(search) ? gtk_entry_get_placeholder_text(GTK_ENTRY(search)) : NULL;
            require(hint && strstr(hint, "⌘K"), "missing Mac search shortcut");
            GtkWidget *active = find(find(window, "here"), "buttonText");
            require(GTK_IS_LABEL(active) && !strcmp(gtk_label_get_text(GTK_LABEL(active)), "在本地搜索 Markdown"),
                    "wrong initial outline selection");
            int media[] = {0, 0};
            check_media(find(window, "sheet"), media);
            require(media[0] && media[1], "missing local PNG or chart");
            GError *error = NULL;
            GdkPixbuf *icon = gtk_icon_theme_load_icon(gtk_icon_theme_get_default(),
                    "document-open-symbolic", 16, GTK_ICON_LOOKUP_FORCE_SIZE, &error);
            require(icon != NULL, error ? error->message : "missing Adwaita icon");
            g_object_unref(icon);
            press(@"f", 3, NSEventModifierFlagCommand);
            break;
        }
        case 1: {
            if (!findbar || !gtk_widget_get_mapped(findbar)) return G_SOURCE_CONTINUE;
            GtkWidget *entry = find(findbar, "findentry");
            require(GTK_IS_ENTRY(entry), "no search input");
            gtk_entry_set_text(GTK_ENTRY(entry), "索引");
            break;
        }
        case 2: {
            GtkWidget *label = find(findbar, "counter");
            if (!GTK_IS_LABEL(label) || !strstr(gtk_label_get_text(GTK_LABEL(label)), "1 / "))
                return G_SOURCE_CONTINUE;
            capture("search.png");
            press(@"g", 5, NSEventModifierFlagCommand);
            break;
        }
        case 3: {
            GtkWidget *label = find(findbar, "counter");
            if (!GTK_IS_LABEL(label) || !strstr(gtk_label_get_text(GTK_LABEL(label)), "2 / "))
                return G_SOURCE_CONTINUE;
            press(@"\033", 53, 0);
            break;
        }
        case 4:
            if (gtk_widget_get_mapped(findbar)) return G_SOURCE_CONTINUE;
            press(@"d", 2, NSEventModifierFlagCommand);
            break;
        case 5:
            press(@"=", 24, NSEventModifierFlagCommand);
            break;
        case 6: {
            GtkWidget *button = find(window, "moon");
            require(GTK_IS_BUTTON(button), "no dark-mode switch");
            gtk_button_clicked(GTK_BUTTON(button));
            break;
        }
        case 7:
            if (![NSApp.appearance.name isEqualToString:NSAppearanceNameDarkAqua])
                return G_SOURCE_CONTINUE;
            capture("dark.png");
            press(@"k", 40, NSEventModifierFlagCommand);
            break;
        case 8:
            if (gtk_window_get_focus(GTK_WINDOW(window)) != find(window, "search"))
                return G_SOURCE_CONTINUE;
            fprintf(stderr, "PASS Quartz window, PNG, chart, icons, Command-F/G/K, appearance\n");
            press(@"q", 12, NSEventModifierFlagCommand);
            return G_SOURCE_REMOVE;
        }
        stage++;
        attempts = 0;
        return G_SOURCE_CONTINUE;
    }
}

G_MODULE_EXPORT void gtk_module_init(gint *argc, gchar ***argv) {
    g_timeout_add(250, step, NULL);
}
