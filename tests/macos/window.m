// Test-only GTK module. Drive the unmodified bundle in its own CI VM, with
// app-local NSEvents. Never send input to the system or capture other windows.
#import <AppKit/AppKit.h>
#include <gtk/gtk.h>
#include <gdk/gdkquartz.h>
#include <gdk/quartz/gdkquartz-cocoa-access.h>
#include <unistd.h>

static GtkWidget *window;
static NSWindow *native;
static int attempts;
static enum {
    DOCUMENT, ENTER_QUERY, FIRST_MATCH, SELECTED_QUERY,
    COPY_QUERY, CUT_QUERY, PASTE_QUERY, SECOND_MATCH,
    PREVIOUS_MATCH, RETURN_TO_SECOND_MATCH, BOOKMARK,
    ZOOM, TOGGLE_THEME, DARK, WHEEL_START,
    WHEEL_FRACTION, WHEEL_STEP, RESET, AFTER_RESET,
    CHOOSE_FOLDER, FOLDER_PANEL, CHOOSE_FILE, FILE_PANEL,
    CHOOSE_FOLDER_AGAIN, FOLDER_PANEL_AGAIN, FULLSCREEN, LEAVE_FULLSCREEN,
    QUIT,
} stage;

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

// Search can update its counter before Quartz has allocated the new widgets.
// Wait for an actual paint instead of drawing a window halfway through layout.
static const char *pending_capture;
static int captured_stage = -1;

static gboolean captured(const char *file) {
    if (captured_stage == (int)stage) return TRUE;
    if (!pending_capture) {
        pending_capture = file;
        gtk_widget_queue_draw(window);
    }
    return FALSE;
}

static void after_paint(GdkFrameClock *clock, gpointer unused) {
    if (!pending_capture) return;
    const char *file = pending_capture;
    pending_capture = NULL;
    int width = gtk_widget_get_allocated_width(window), height = gtk_widget_get_allocated_height(window);
    require(native.isVisible && width >= 350 && height >= 315, "reader not visible");
    cairo_surface_t *image = cairo_image_surface_create(CAIRO_FORMAT_RGB24, width, height);
    cairo_t *cr = cairo_create(image);
    gtk_widget_draw(window, cr);
    cairo_destroy(cr);
    require(cairo_surface_write_to_png(image, file) == CAIRO_STATUS_SUCCESS, "PNG write");
    cairo_surface_destroy(image);
    captured_stage = stage;
    fprintf(stderr, "Captured %s (%d x %d) - %s\n", file, width, height, native.title.UTF8String);
}

static void press(NSString *characters, unsigned short code, NSEventModifierFlags modifiers) {
    // AppKit's charactersIgnoringModifiers still applies Shift to letter keys.
    if (modifiers & NSEventModifierFlagShift) characters = characters.uppercaseString;
    for (NSEventType type = NSEventTypeKeyDown; type <= NSEventTypeKeyUp; ++type) {
        NSEvent *event = [NSEvent keyEventWithType:type location:NSZeroPoint
                modifierFlags:modifiers timestamp:NSProcessInfo.processInfo.systemUptime
                windowNumber:native.windowNumber context:nil characters:characters
                charactersIgnoringModifiers:characters isARepeat:NO keyCode:code];
        [NSApp postEvent:event atStart:NO];
    }
}

static NSOpenPanel *open_panel(void) {
    for (NSWindow *win in NSApp.windows)
        if (win.isVisible && [win isKindOfClass:NSOpenPanel.class]) return (NSOpenPanel *)win;
    return nil;
}

static void scroll(double points) {
    GtkWidget *page = find(window, "page");
    require(GTK_IS_SCROLLED_WINDOW(page), "missing scrolling area");
    GdkEvent *wheel = gdk_event_new(GDK_SCROLL);
    wheel->scroll.window = g_object_ref(gtk_widget_get_window(page));
    wheel->scroll.state = GDK_MOD2_MASK; // Command on Quartz
    wheel->scroll.direction = GDK_SCROLL_SMOOTH;
    wheel->scroll.delta_y = points;
    gboolean handled = FALSE;
    g_signal_emit_by_name(page, "scroll-event", wheel, &handled);
    gdk_event_free(wheel);
    require(handled, "Command-scroll ignored");
}

static double heading_size(void) {
    GtkWidget *heading = find(find(window, "sheet"), "h1");
    require(GTK_IS_LABEL(heading), "missing heading");
    double size = 0;
    gtk_style_context_get(gtk_widget_get_style_context(heading), GTK_STATE_FLAG_NORMAL, "font-size", &size, NULL);
    return size;
}

static const char *active_heading(void) {
    GtkWidget *label = find(find(window, "here"), "buttonText");
    return GTK_IS_LABEL(label) ? gtk_label_get_text(GTK_LABEL(label)) : "";
}

static gboolean step(gpointer unused) {
    @autoreleasepool {
        if (++attempts == 50 && window)
            fprintf(stderr, "State: key %d, sheet %d, fullscreen %d, shelf %d, heading %.2f\n",
                    native.isKeyWindow, native.attachedSheet != nil, !!(native.styleMask & NSWindowStyleMaskFullScreen),
                    gtk_widget_get_mapped(find(window, "shelf")), heading_size());
        require(attempts < 50, "timeout waiting for UI state");
        if (!window) {
            GList *windows = gtk_window_list_toplevels();
            for (GList *i = windows; i; i = i->next)
                if (gtk_widget_get_mapped(i->data) && !strcmp(gtk_widget_get_name(i->data), "leaf"))
                    window = i->data;
            g_list_free(windows);
            if (!window) return G_SOURCE_CONTINUE;
            native = gdk_quartz_window_get_nswindow(gtk_widget_get_window(window));
            require(native != nil, "no Quartz window");
            g_signal_connect_after(gtk_widget_get_frame_clock(window), "after-paint", G_CALLBACK(after_paint), NULL);
            [NSNotificationCenter.defaultCenter addObserverForName:NSMenuDidSendActionNotification
                  object:nil queue:nil usingBlock:^(NSNotification *note) {
                NSMenuItem *item = note.userInfo[@"MenuItem"];
                if (item) fprintf(stderr, "Menu action: %s (%ld)\n", item.title.UTF8String, (long)item.tag);
            }];
            return G_SOURCE_CONTINUE;
        }
        GtkWidget *findbar = find(window, "findbar");
        switch (stage) {
        case DOCUMENT: {
            if (!native.isVisible) return G_SOURCE_CONTINUE;
            if (!captured("reading.png")) return G_SOURCE_CONTINUE;
            require([native.title containsString:@"本地搜索.md"], "wrong file");
            GtkWidget *search = find(window, "search");
            const char *hint = GTK_IS_ENTRY(search) ? gtk_entry_get_placeholder_text(GTK_ENTRY(search)) : NULL;
            require(hint && strstr(hint, "⌘K"), "missing Mac search shortcut");
            require(!strcmp(active_heading(), "在本地搜索 Markdown"), "wrong initial outline selection");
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
        case ENTER_QUERY: {
            if (!findbar || !gtk_widget_get_mapped(findbar)) return G_SOURCE_CONTINUE;
            GtkWidget *entry = find(findbar, "findentry");
            require(GTK_IS_ENTRY(entry), "no search input");
            gtk_entry_set_text(GTK_ENTRY(entry), "索引");
            break;
        }
        case FIRST_MATCH: {
            GtkWidget *label = find(findbar, "counter");
            if (!GTK_IS_LABEL(label) || !strstr(gtk_label_get_text(GTK_LABEL(label)), "1 / "))
                return G_SOURCE_CONTINUE;
            if (!captured("search.png")) return G_SOURCE_CONTINUE;
            GtkEditable *entry = GTK_EDITABLE(find(findbar, "findentry"));
            gtk_editable_select_region(entry, 0, 0);
            press(@"a", 0, NSEventModifierFlagCommand);
            break;
        }
        case SELECTED_QUERY: {
            int from, to;
            GtkEditable *entry = GTK_EDITABLE(find(findbar, "findentry"));
            if (!gtk_editable_get_selection_bounds(entry, &from, &to) || from != 0 || to != 2)
                return G_SOURCE_CONTINUE;
            // Only exercise the system clipboard on an explicitly disposable VM.
            if (!g_getenv("BLOODSLIDE_TEST_CLIPBOARD")) {
                press(@"g", 5, NSEventModifierFlagCommand);
                stage = SECOND_MATCH;
                attempts = 0;
                return G_SOURCE_CONTINUE;
            }
            press(@"c", 8, NSEventModifierFlagCommand);
            break;
        }
        case COPY_QUERY:
            if (![[NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString] isEqualToString:@"索引"])
                return G_SOURCE_CONTINUE;
            press(@"x", 7, NSEventModifierFlagCommand);
            break;
        case CUT_QUERY:
            if (*gtk_entry_get_text(GTK_ENTRY(find(findbar, "findentry")))) return G_SOURCE_CONTINUE;
            press(@"v", 9, NSEventModifierFlagCommand);
            break;
        case PASTE_QUERY: {
            GtkWidget *label = find(findbar, "counter");
            if (strcmp(gtk_entry_get_text(GTK_ENTRY(find(findbar, "findentry"))), "索引") ||
                !strstr(gtk_label_get_text(GTK_LABEL(label)), "1 / ")) return G_SOURCE_CONTINUE;
            fprintf(stderr, "PASS Command-C/X/V with Chinese search text\n");
            press(@"g", 5, NSEventModifierFlagCommand);
            break;
        }
        case SECOND_MATCH:
        case RETURN_TO_SECOND_MATCH: {
            GtkWidget *label = find(findbar, "counter");
            if (!GTK_IS_LABEL(label) || !strstr(gtk_label_get_text(GTK_LABEL(label)), "2 / "))
                return G_SOURCE_CONTINUE;
            if (stage == SECOND_MATCH) press(@"g", 5, NSEventModifierFlagCommand | NSEventModifierFlagShift);
            else press(@"\033", 53, 0);
            break;
        }
        case PREVIOUS_MATCH: {
            GtkWidget *label = find(findbar, "counter");
            if (!GTK_IS_LABEL(label) || !strstr(gtk_label_get_text(GTK_LABEL(label)), "1 / "))
                return G_SOURCE_CONTINUE;
            fprintf(stderr, "PASS Command-A and forward/backward search using Command-G/Shift-Command-G\n");
            press(@"g", 5, NSEventModifierFlagCommand);
            break;
        }
        case BOOKMARK:
            if (gtk_widget_get_mapped(findbar)) return G_SOURCE_CONTINUE;
            press(@"d", 2, NSEventModifierFlagCommand);
            break;
        case ZOOM:
            press(@"=", 24, NSEventModifierFlagCommand);
            break;
        case TOGGLE_THEME: {
            GtkWidget *button = find(window, "moon");
            require(GTK_IS_BUTTON(button), "no dark-mode switch");
            gtk_button_clicked(GTK_BUTTON(button));
            break;
        }
        case DARK:
            if (![NSApp.appearance.name isEqualToString:NSAppearanceNameDarkAqua])
                return G_SOURCE_CONTINUE;
            if (strcmp(active_heading(), "一次查询的路径")) {
                if (attempts == 45) fprintf(stderr, "Unexpected outline entry: %s\n", active_heading());
                return G_SOURCE_CONTINUE;
            }
            if (!captured("dark.png")) return G_SOURCE_CONTINUE;
            fprintf(stderr, "PASS outline before and after zoom and theme changes\n");
            press(@"k", 40, NSEventModifierFlagCommand);
            break;
        case WHEEL_START:
            if (gtk_window_get_focus(GTK_WINDOW(window)) != find(window, "search"))
                return G_SOURCE_CONTINUE;
            require(heading_size() == 32, "Command-= should zoom in once");
            scroll(-12);
            break;
        case WHEEL_FRACTION:
            require(heading_size() == 32, "small trackpad movement zoomed too early");
            scroll(-28);
            break;
        case WHEEL_STEP:
            if (heading_size() != 33) return G_SOURCE_CONTINUE;
            scroll(-12);
            press(@"0", 29, NSEventModifierFlagCommand);
            break;
        case RESET:
            if (heading_size() != 31) return G_SOURCE_CONTINUE;
            scroll(-28);
            break;
        case AFTER_RESET:
            require(heading_size() == 31, "reset kept a partial zoom step");
            scroll(-12);
            break;
        case CHOOSE_FOLDER:
            if (heading_size() != 32) return G_SOURCE_CONTINUE;
            fprintf(stderr, "PASS smooth Command-scroll and Command-0 reset\n");
            press(@"o", 31, NSEventModifierFlagCommand | NSEventModifierFlagShift);
            break;
        case FOLDER_PANEL:
        case FOLDER_PANEL_AGAIN:
        case FILE_PANEL: {
            NSOpenPanel *panel = open_panel();
            if (!panel) return G_SOURCE_CONTINUE;
            fprintf(stderr, "Panel %s: files %d, folders %d\n", panel.prompt.UTF8String,
                    panel.canChooseFiles, panel.canChooseDirectories);
            require(panel.canChooseFiles == (stage == FILE_PANEL) && panel.canChooseDirectories == (stage != FILE_PANEL),
                    "file or directory picker in wrong mode");
            [panel cancel:nil];
            break;
        }
        case CHOOSE_FILE:
            if (native.attachedSheet || open_panel()) return G_SOURCE_CONTINUE;
            press(@"o", 31, NSEventModifierFlagCommand);
            break;
        case CHOOSE_FOLDER_AGAIN:
            if (native.attachedSheet || open_panel()) return G_SOURCE_CONTINUE;
            press(@"o", 31, NSEventModifierFlagCommand | NSEventModifierFlagShift);
            break;
        case FULLSCREEN:
            if (native.attachedSheet || open_panel()) return G_SOURCE_CONTINUE;
            fprintf(stderr, "PASS native folder and file panels, Shift-Command-O/Command-O\n");
            require(gtk_widget_get_mapped(find(window, "shelf")), "no original sidebar");
            [native toggleFullScreen:nil];
            break;
        case LEAVE_FULLSCREEN:
            if (!(native.styleMask & NSWindowStyleMaskFullScreen) ||
                gtk_widget_get_mapped(find(window, "shelf")) || attempts < 5) return G_SOURCE_CONTINUE;
            press(@"f", 3, NSEventModifierFlagCommand | NSEventModifierFlagControl);
            break;
        case QUIT:
            if ((native.styleMask & NSWindowStyleMaskFullScreen) ||
                !gtk_widget_get_mapped(find(window, "shelf")) || attempts < 5) return G_SOURCE_CONTINUE;
            fprintf(stderr, "PASS native fullscreen, Control-Command-F and sidebar restoration\n");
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
