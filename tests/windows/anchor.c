/* Link with app/longread.c and GTK 3 on Windows. Run in a writable directory.
 * Exercise the actual GTK adjustment, allocation and deferred layout callbacks. */
#include <gtk/gtk.h>
#include <stdio.h>

extern void leaf_text_plan(void *, void *, int, int);
extern void leaf_text_run(void *, const char *);
int leaf_px(int n) { return n; }
void leaf_mark_ready(void *label) { (void)label; }

static GtkWidget *window, *sheet, *target, *paragraph;
static GtkAdjustment *scroll;
static int result = 1, estimate;

static GtkWidget *row(const char *markup) {
    GtkWidget *label = gtk_label_new(NULL);
    gtk_label_set_xalign(GTK_LABEL(label), 0);
    gtk_widget_set_margin_start(label, 24);
    gtk_box_pack_start(GTK_BOX(sheet), label, FALSE, FALSE, 0);
    if (markup) gtk_label_set_markup(GTK_LABEL(label), markup);
    return label;
}

static int position(void) {
    int x, y;
    if (!gtk_widget_translate_coordinates(target, sheet, 0, 0, &x, &y))
        g_error("No target coordinates");
    return y;
}

static void capture(const char *name) {
    int w = gtk_widget_get_allocated_width(window);
    int h = gtk_widget_get_allocated_height(window);
    cairo_surface_t *image = cairo_image_surface_create(CAIRO_FORMAT_RGB24, w, h);
    cairo_t *cr = cairo_create(image);
    gtk_widget_draw(window, cr);
    cairo_destroy(cr);
    if (cairo_surface_write_to_png(image, name) != CAIRO_STATUS_SUCCESS)
        g_error("Cannot save %s", name);
    cairo_surface_destroy(image);
}

static gboolean verify(gpointer unused) {
    (void)unused;
    int height = gtk_widget_get_allocated_height(paragraph);
    double offset = position() - gtk_adjustment_get_value(scroll);
    double page = gtk_adjustment_get_page_size(scroll);
    capture("end.png");
    printf("Paragraph %d -> %d, target offset %.1f, viewport %.1f\n",
           estimate, height, offset, page);
    /* Require real growth beyond the original scroll range and a stable anchor. */
    if (height > estimate + page && offset >= 18 && offset <= 22)
        result = 0;
    gtk_main_quit();
    return G_SOURCE_REMOVE;
}

static gboolean jump(gpointer unused) {
    (void)unused;
    capture("start.png");
    estimate = gtk_widget_get_allocated_height(paragraph);
    double top = position() - leaf_px(20);
    double page = gtk_adjustment_get_page_size(scroll);
    double remaining = gtk_adjustment_get_upper(scroll) - page - top;
    if (remaining <= 0 || remaining >= page || *gtk_label_get_text(GTK_LABEL(paragraph)))
        g_error("Expected an unmeasured paragraph before the penultimate screen");
    /* Same 20-pixel inset as leaf_reveal. Capture before the next idle pass. */
    gtk_adjustment_set_value(scroll, top);
    capture("jump.png");
    g_timeout_add(750, verify, NULL);
    return G_SOURCE_REMOVE;
}

int main(int argc, char **argv) {
    gtk_init(&argc, &argv);
    window = gtk_offscreen_window_new();
    gtk_window_set_default_size(GTK_WINDOW(window), 640, 420);
    GtkWidget *page = gtk_scrolled_window_new(NULL, NULL);
    gtk_container_add(GTK_CONTAINER(window), page);
    scroll = gtk_scrolled_window_get_vadjustment(GTK_SCROLLED_WINDOW(page));
    sheet = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
    gtk_container_add(GTK_CONTAINER(page), sheet);
    leaf_text_plan(page, sheet, 600, 17);

    row("<span size='xx-large' weight='bold'>A long article</span>");
    for (int i = 0; i < 12; ++i)
        leaf_text_run(row(NULL), "The opening paragraphs are laid out immediately.");
    for (int i = 0; i < 80; ++i)
        row("Earlier sections of the article");

    /* Large type makes the underestimate deterministic across system fonts. */
    GString *text = g_string_new("<span size='32768'>");
    for (int i = 1; i <= 40; ++i)
        g_string_append_printf(text, "Previous section, line %d\n", i);
    g_string_append(text, "End of previous section</span>");
    paragraph = row(NULL);
    leaf_text_run(paragraph, text->str);
    g_string_free(text, TRUE);
    target = row("<span size='xx-large' weight='bold'>Destination heading</span>");
    row("This heading should remain in view after the text above it expands.");
    gtk_widget_set_size_request(row("Final section"), -1, 520);

    gtk_widget_show_all(window);
    g_timeout_add(350, jump, NULL);
    gtk_main();
    gtk_widget_destroy(window);
    return result;
}
