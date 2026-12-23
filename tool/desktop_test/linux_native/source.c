// A GTK 3 window that offers what check_linux.sh gives it, as another program does: a drag that begins when the pointer is pressed
// in it and moved, or the clipboard, taken at the first press in it (Wayland gives the clipboard only after an input event).
//
//   cc -o caney-source source.c $(pkg-config --cflags --libs gtk+-3.0)
//   caney-source drag|clipboard [--actions copy|move|copy,move] TARGET=FILE...
//
// Each TARGET is offered with the bytes of its FILE. It prints, one a line: "shown" once its window is drawn, and "get TARGET",
// "end", "failed N" (drag) or "owned", "get TARGET", "cleared" (clipboard) as GTK tells them.
#include <gtk/gtk.h>
#include <stdio.h>
#include <string.h>

static int count;
static GtkTargetEntry *entries;
static GBytes **contents;

static void say(const char *what, const char *detail) {
  printf(detail == NULL ? "%s\n" : "%s %s\n", what, detail);
  fflush(stdout);
}

static void give(GtkSelectionData *selection, guint info) {
  if (info >= (guint)count) return;
  gsize length = 0;
  const guchar *data = g_bytes_get_data(contents[info], &length);
  say("get", entries[info].target);
  gtk_selection_data_set(selection, gtk_selection_data_get_target(selection), 8, data, (gint)length);
}

static void drag_get(GtkWidget *widget, GdkDragContext *context, GtkSelectionData *selection, guint info, guint time,
                     gpointer data) {
  give(selection, info);
}

static void drag_end(GtkWidget *widget, GdkDragContext *context, gpointer data) { say("end", NULL); }

static gboolean drag_failed(GtkWidget *widget, GdkDragContext *context, GtkDragResult result, gpointer data) {
  char number[16];
  snprintf(number, sizeof number, "%d", (int)result);
  say("failed", number);
  return FALSE;
}

static void clipboard_get(GtkClipboard *clipboard, GtkSelectionData *selection, guint info, gpointer data) {
  give(selection, info);
}

static void clipboard_clear(GtkClipboard *clipboard, gpointer data) { say("cleared", NULL); }

static gboolean pressed(GtkWidget *widget, GdkEventButton *event, gpointer data) {
  GtkClipboard *clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
  if (gtk_clipboard_set_with_data(clipboard, entries, count, clipboard_get, clipboard_clear, NULL)) {
    say("owned", NULL);
  } else {
    say("not owned", NULL);
  }
  return TRUE;
}

static gboolean drawn(GtkWidget *widget, cairo_t *cairo, gpointer data) {
  static gboolean told;
  cairo_set_source_rgb(cairo, 0.9, 0.6, 0.2);
  cairo_paint(cairo);
  if (!told) {
    told = TRUE;
    say("shown", NULL);
  }
  return FALSE;
}

int main(int argc, char **argv) {
  gtk_init(&argc, &argv);
  if (argc < 3) {
    fprintf(stderr, "usage: caney-source drag|clipboard [--actions copy|move|copy,move] TARGET=FILE...\n");
    return 2;
  }
  gboolean drag = strcmp(argv[1], "drag") == 0;
  GdkDragAction actions = GDK_ACTION_COPY;
  entries = g_new0(GtkTargetEntry, argc);
  contents = g_new0(GBytes *, argc);
  for (int at = 2; at < argc; at++) {
    if (strcmp(argv[at], "--actions") == 0 && at + 1 < argc) {
      const char *given = argv[++at];
      actions = (strstr(given, "copy") ? GDK_ACTION_COPY : 0) | (strstr(given, "move") ? GDK_ACTION_MOVE : 0);
      continue;
    }
    char *equals = strchr(argv[at], '=');
    if (equals == NULL) {
      fprintf(stderr, "not TARGET=FILE: %s\n", argv[at]);
      return 2;
    }
    gchar *data = NULL;
    gsize length = 0;
    GError *error = NULL;
    if (!g_file_get_contents(equals + 1, &data, &length, &error)) {
      fprintf(stderr, "%s\n", error->message);
      return 2;
    }
    entries[count].target = g_strndup(argv[at], equals - argv[at]);
    entries[count].info = count;
    contents[count] = g_bytes_new_take(data, length);
    count++;
  }

  GtkWidget *window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
  gtk_window_set_title(GTK_WINDOW(window), "caney-source");
  gtk_window_set_default_size(GTK_WINDOW(window), 240, 200);
  g_signal_connect(window, "destroy", G_CALLBACK(gtk_main_quit), NULL);
  GtkWidget *box = gtk_event_box_new();
  gtk_widget_set_app_paintable(box, TRUE);
  g_signal_connect(box, "draw", G_CALLBACK(drawn), NULL);
  if (drag) {
    gtk_drag_source_set(box, GDK_BUTTON1_MASK, entries, count, actions);
    g_signal_connect(box, "drag-data-get", G_CALLBACK(drag_get), NULL);
    g_signal_connect(box, "drag-end", G_CALLBACK(drag_end), NULL);
    g_signal_connect(box, "drag-failed", G_CALLBACK(drag_failed), NULL);
  } else {
    g_signal_connect(box, "button-press-event", G_CALLBACK(pressed), NULL);
  }
  gtk_container_add(GTK_CONTAINER(window), box);
  gtk_widget_show_all(window);
  gtk_main();
  return 0;
}
