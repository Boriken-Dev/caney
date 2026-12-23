// Keeps a virtual pointer in a wlroots compositor until it is ended, so that the seat has a pointer: sway's headless backend has
// no input device, and `swaymsg seat - cursor ...` then moves and presses that pointer. Prints "ready" once it is there.
//
//   wayland-scanner client-header virtual-pointer.xml vp.h && wayland-scanner private-code virtual-pointer.xml vp.c
//   cc -o caney-pointer pointer.c vp.c -lwayland-client
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <wayland-client.h>

#include "vp.h"

static struct zwlr_virtual_pointer_manager_v1 *manager;
static struct wl_seat *seat;
static volatile sig_atomic_t ended;

static void global(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version) {
  if (strcmp(interface, zwlr_virtual_pointer_manager_v1_interface.name) == 0) {
    manager = wl_registry_bind(registry, name, &zwlr_virtual_pointer_manager_v1_interface, 1);
  } else if (strcmp(interface, wl_seat_interface.name) == 0 && seat == NULL) {
    seat = wl_registry_bind(registry, name, &wl_seat_interface, 1);
  }
}

static void global_remove(void *data, struct wl_registry *registry, uint32_t name) {}

static const struct wl_registry_listener listener = {global, global_remove};

static void end(int signal) { ended = 1; }

int main(void) {
  struct wl_display *display = wl_display_connect(NULL);
  if (display == NULL) {
    fprintf(stderr, "no Wayland display\n");
    return 2;
  }
  struct wl_registry *registry = wl_display_get_registry(display);
  wl_registry_add_listener(registry, &listener, NULL);
  wl_display_roundtrip(display);
  if (manager == NULL) {
    fprintf(stderr, "the compositor has no virtual pointer\n");
    return 2;
  }
  struct zwlr_virtual_pointer_v1 *pointer = zwlr_virtual_pointer_manager_v1_create_virtual_pointer(manager, seat);
  wl_display_roundtrip(display);
  signal(SIGTERM, end);
  signal(SIGINT, end);
  printf("ready\n");
  fflush(stdout);
  while (!ended && wl_display_dispatch(display) != -1) {
  }
  zwlr_virtual_pointer_v1_destroy(pointer);
  wl_display_roundtrip(display);
  wl_display_disconnect(display);
  return 0;
}
