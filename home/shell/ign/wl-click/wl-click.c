// Clicks and scrolls at a point on a Wayland compositor, for driving a shell
// panel in the nested test compositor.
//
// It speaks wlr-virtual-pointer, so it reaches exactly the compositor named by
// WAYLAND_DISPLAY and nothing else -- which is the point: `wtype` and a uinput
// device both go wherever the focus happens to be, and that has twice been the
// user's own terminal.
//
//     gcc -O2 -o wl-click wl-click.c wlr-virtual-pointer-unstable-v1-protocol.c
//         $(pkg-config --cflags --libs wayland-client)
//
//     WAYLAND_DISPLAY=wayland-2 ./wl-click 470 600 1920 1080          # left click
//     WAYLAND_DISPLAY=wayland-2 ./wl-click 470 600 1920 1080 right    # right click
//     WAYLAND_DISPLAY=wayland-2 ./wl-click 470 600 1920 1080 move     # move only
//     WAYLAND_DISPLAY=wayland-2 ./wl-click 470 600 1920 1080 wheel -3 # scroll up 3
//     WAYLAND_DISPLAY=wayland-2 ./wl-click 470 600 1920 1080 drag 900 600 # swipe right
//
// The width and height are the compositor's own, since a virtual pointer's
// absolute motion is a fraction of the output rather than a pixel count.

#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <time.h>
#include <wayland-client.h>

#include "wlr-virtual-pointer-unstable-v1-client-protocol.h"

#define BTN_LEFT 0x110
#define BTN_RIGHT 0x111
#define BTN_MIDDLE 0x112

// One wheel notch, in the units wl_pointer reports for a discrete scroll.
#define WHEEL_STEP 15

static struct wl_seat *seat;
static struct zwlr_virtual_pointer_manager_v1 *manager;

static uint32_t now_millis(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint32_t)(ts.tv_sec * 1000 + ts.tv_nsec / 1000000);
}

static void on_global(void *data, struct wl_registry *registry, uint32_t name, const char *interface,
                      uint32_t version) {
    (void)data;
    (void)version;
    if (!strcmp(interface, wl_seat_interface.name))
        seat = wl_registry_bind(registry, name, &wl_seat_interface, 1);
    else if (!strcmp(interface, zwlr_virtual_pointer_manager_v1_interface.name))
        manager = wl_registry_bind(registry, name, &zwlr_virtual_pointer_manager_v1_interface, 1);
}

static void on_global_remove(void *data, struct wl_registry *registry, uint32_t name) {
    (void)data;
    (void)registry;
    (void)name;
}

static const struct wl_registry_listener registry_listener = {
    .global = on_global,
    .global_remove = on_global_remove,
};

// Which button a name means, or 0 for a name that is not a button.
static uint32_t button_code(const char *name) {
    if (!strcmp(name, "left"))
        return BTN_LEFT;
    if (!strcmp(name, "right"))
        return BTN_RIGHT;
    if (!strcmp(name, "middle"))
        return BTN_MIDDLE;
    return 0;
}

// A drag has to travel in steps with a pause between them. A single jump to the
// far end arrives as one motion event, and a MouseArea reads that as a click
// that happened to land somewhere else.
#define DRAG_STEPS 24
#define DRAG_STEP_MICROS 12000

static void sleep_micros(long micros) {
    const struct timespec ts = {.tv_sec = micros / 1000000, .tv_nsec = (micros % 1000000) * 1000};
    nanosleep(&ts, NULL);
}

int main(int argc, char **argv) {
    if (argc < 5) {
        fprintf(stderr, "usage: %s <x> <y> <width> <height> [left|right|middle|move|wheel <notches>|drag <x2> <y2>]\n",
                argv[0]);
        return 2;
    }
    const uint32_t x = (uint32_t)atoi(argv[1]);
    const uint32_t y = (uint32_t)atoi(argv[2]);
    const uint32_t width = (uint32_t)atoi(argv[3]);
    const uint32_t height = (uint32_t)atoi(argv[4]);
    const char *action = argc > 5 ? argv[5] : "left";
    const int notches = argc > 6 ? atoi(argv[6]) : 0;

    struct wl_display *display = wl_display_connect(NULL);
    if (!display) {
        fprintf(stderr, "wl-click: no compositor at WAYLAND_DISPLAY\n");
        return 1;
    }
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registry_listener, NULL);
    wl_display_roundtrip(display);
    if (!manager) {
        fprintf(stderr, "wl-click: the compositor does not offer wlr-virtual-pointer\n");
        return 1;
    }

    struct zwlr_virtual_pointer_v1 *pointer =
        zwlr_virtual_pointer_manager_v1_create_virtual_pointer(manager, seat);

    zwlr_virtual_pointer_v1_motion_absolute(pointer, now_millis(), x, y, width, height);
    zwlr_virtual_pointer_v1_frame(pointer);

    if (!strcmp(action, "wheel")) {
        zwlr_virtual_pointer_v1_axis_source(pointer, WL_POINTER_AXIS_SOURCE_WHEEL);
        zwlr_virtual_pointer_v1_axis_discrete(pointer, now_millis(), WL_POINTER_AXIS_VERTICAL_SCROLL,
                                              wl_fixed_from_int(notches * WHEEL_STEP), notches);
        zwlr_virtual_pointer_v1_frame(pointer);
        zwlr_virtual_pointer_v1_axis_stop(pointer, now_millis(), WL_POINTER_AXIS_VERTICAL_SCROLL);
        zwlr_virtual_pointer_v1_frame(pointer);
    } else if (!strcmp(action, "drag")) {
        if (argc < 8) {
            fprintf(stderr, "wl-click: drag needs an end point: drag <x2> <y2>\n");
            return 2;
        }
        const int endX = atoi(argv[6]);
        const int endY = atoi(argv[7]);
        zwlr_virtual_pointer_v1_button(pointer, now_millis(), BTN_LEFT, WL_POINTER_BUTTON_STATE_PRESSED);
        zwlr_virtual_pointer_v1_frame(pointer);
        wl_display_roundtrip(display);
        for (int step = 1; step <= DRAG_STEPS; step++) {
            const uint32_t stepX = (uint32_t)((int)x + (endX - (int)x) * step / DRAG_STEPS);
            const uint32_t stepY = (uint32_t)((int)y + (endY - (int)y) * step / DRAG_STEPS);
            zwlr_virtual_pointer_v1_motion_absolute(pointer, now_millis(), stepX, stepY, width, height);
            zwlr_virtual_pointer_v1_frame(pointer);
            wl_display_roundtrip(display);
            sleep_micros(DRAG_STEP_MICROS);
        }
        zwlr_virtual_pointer_v1_button(pointer, now_millis(), BTN_LEFT, WL_POINTER_BUTTON_STATE_RELEASED);
        zwlr_virtual_pointer_v1_frame(pointer);
    } else {
        const uint32_t button = button_code(action);
        if (button) {
            zwlr_virtual_pointer_v1_button(pointer, now_millis(), button, WL_POINTER_BUTTON_STATE_PRESSED);
            zwlr_virtual_pointer_v1_frame(pointer);
            zwlr_virtual_pointer_v1_button(pointer, now_millis(), button, WL_POINTER_BUTTON_STATE_RELEASED);
            zwlr_virtual_pointer_v1_frame(pointer);
        } else if (strcmp(action, "move")) {
            fprintf(stderr, "wl-click: unknown action %s\n", action);
            return 2;
        }
    }

    wl_display_roundtrip(display);
    zwlr_virtual_pointer_v1_destroy(pointer);
    wl_display_roundtrip(display);
    wl_display_disconnect(display);
    return 0;
}
