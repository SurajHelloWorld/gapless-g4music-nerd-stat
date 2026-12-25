#pragma once
#include <gtk/gtk.h>
#include <glib/gwin32.h>

// Use GTK's display font map so the fonts are private to this process.
// Resolve the package relative to the EXE even when launched from another cwd.
static inline void g4_load_fonts (void)
{
    g_autofree char *root = g_win32_get_package_installation_directory_of_module (NULL);
    GtkWidget *label = g_object_ref_sink (gtk_label_new (NULL));
    PangoFontMap *map = pango_context_get_font_map (gtk_widget_get_pango_context (label));
    const char *files[] = {"NotoSansDevanagari-Regular.ttf", "NotoSansDevanagari-Bold.ttf"};
    for (unsigned i = 0; i < G_N_ELEMENTS (files); i++) {
        g_autofree char *path = g_build_filename (root, "share", "fonts", files[i], NULL);
        g_autoptr(GError) err = NULL;
        if (!pango_font_map_add_font_file (map, path, &err))
            g_warning ("Could not load %s: %s", files[i], err ? err->message : "unknown error");
    }
    g_object_unref (label);
}

static inline void g4_test_fonts (void)
{
    if (!g_getenv ("G4_TEST_HINDI")) return;
    const char *styles[] = {"lyrics-line", "lyrics-plain"};
    GtkWidget *window = gtk_window_new ();
    for (unsigned i = 0; i < G_N_ELEMENTS (styles); i++) {
        GtkWidget *label = gtk_label_new ("Music हिंदी संगीत क्षितिज आँखें २०२६");
        GtkWidget *box = gtk_box_new (GTK_ORIENTATION_VERTICAL, 0);
        gtk_window_set_child (GTK_WINDOW (window), box);
        gtk_box_append (GTK_BOX (box), label);
        gtk_widget_add_css_class (i ? label : box, styles[i]);
        PangoLayout *layout = gtk_label_get_layout (GTK_LABEL (label));
        int missing = pango_layout_get_unknown_glyphs_count (layout);
        gboolean noto = FALSE;
        PangoLayoutIter *it = pango_layout_get_iter (layout);
        do {
            PangoLayoutRun *run = pango_layout_iter_get_run_readonly (it);
            if (!run || !run->item->analysis.font) continue;
            PangoFontDescription *desc = pango_font_describe (run->item->analysis.font);
            if (g_strcmp0 (pango_font_description_get_family (desc), "Noto Sans Devanagari") == 0)
                noto = TRUE;
            pango_font_description_free (desc);
        } while (pango_layout_iter_next_run (it));
        pango_layout_iter_free (it);
        g_print ("Hindi %s: missing=%d noto=%d\n", styles[i], missing, noto);
    }
    gtk_window_destroy (GTK_WINDOW (window));
}
