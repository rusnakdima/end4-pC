#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <unistd.h>
#include <wayland-client.h>
#include "gamma-client-protocol.h"

static struct wl_display *display;
static struct wl_registry *registry;
static struct zwlr_gamma_control_manager_v1 *manager;
static char **wanted;
static int wanted_count;
static int matched;

struct output_state {
    struct wl_output *output;
    char name[64];
    struct zwlr_gamma_control_v1 *gamma;
    struct wl_output_listener listener;
};

static void gamma_size(void *data, struct zwlr_gamma_control_v1 *gamma, uint32_t size) {
    (void)data;
    if (size == 0) {
        fprintf(stderr, "end4pc-vnc-gamma: output has no gamma ramp\n");
        return;
    }
    size_t bytes = (size_t)size * 3 * sizeof(uint16_t);
    int fd = memfd_create("end4pc-vnc-gamma", MFD_CLOEXEC);
    if (fd < 0) { perror("memfd_create"); return; }
    if (ftruncate(fd, (off_t)bytes) < 0) { perror("ftruncate"); close(fd); return; }
    void *map = mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (map == MAP_FAILED) { perror("mmap"); close(fd); return; }
    memset(map, 0, bytes);
    munmap(map, bytes);
    zwlr_gamma_control_v1_set_gamma(gamma, fd);
    wl_display_flush(display);
    close(fd);
}

static void gamma_failed(void *data, struct zwlr_gamma_control_v1 *gamma) {
    (void)data; (void)gamma;
    fprintf(stderr, "end4pc-vnc-gamma: gamma control failed\n");
}

static const struct zwlr_gamma_control_v1_listener gamma_listener = {
    .gamma_size = gamma_size,
    .failed = gamma_failed,
};

static void output_geometry(void *data, struct wl_output *o, int32_t x, int32_t y, int32_t pw, int32_t ph, int32_t subpixel, const char *make, const char *model, int32_t transform) {
    (void)data; (void)o; (void)x; (void)y; (void)pw; (void)ph; (void)subpixel; (void)make; (void)model; (void)transform;
}
static void output_mode(void *data, struct wl_output *o, uint32_t flags, int32_t w, int32_t h, int32_t refresh) {
    (void)data; (void)o; (void)flags; (void)w; (void)h; (void)refresh;
}
static void output_done(void *data, struct wl_output *o) { (void)data; (void)o; }
static void output_scale(void *data, struct wl_output *o, int32_t factor) { (void)data; (void)o; (void)factor; }
static void output_description(void *data, struct wl_output *o, const char *description) { (void)data; (void)o; (void)description; }
static void output_name(void *data, struct wl_output *o, const char *name) {
    struct output_state *state = data;
    (void)o;
    snprintf(state->name, sizeof(state->name), "%s", name ? name : "");
    for (int i = 0; i < wanted_count; ++i) {
        if (strcmp(wanted[i], state->name) != 0)
            continue;
        if (state->gamma)
            return;
        if (!manager) {
            fprintf(stderr, "end4pc-vnc-gamma: compositor has no gamma control manager\n");
            return;
        }
        state->gamma = zwlr_gamma_control_manager_v1_get_gamma_control(manager, state->output);
        zwlr_gamma_control_v1_add_listener(state->gamma, &gamma_listener, state);
        matched++;
        fprintf(stderr, "end4pc-vnc-gamma: blanking %s\n", state->name);
        return;
    }
}

static const struct wl_output_listener output_listener = {
    .geometry = output_geometry,
    .mode = output_mode,
    .done = output_done,
    .scale = output_scale,
    .name = output_name,
    .description = output_description,
};

static void registry_global(void *data, struct wl_registry *reg, uint32_t name, const char *iface, uint32_t version) {
    (void)data;
    if (strcmp(iface, "zwlr_gamma_control_manager_v1") == 0) {
        manager = wl_registry_bind(reg, name, &zwlr_gamma_control_manager_v1_interface, 1);
    } else if (strcmp(iface, "wl_output") == 0) {
        struct output_state *st = calloc(1, sizeof(*st));
        if (!st) return;
        uint32_t ver = version < 4 ? version : 4;
        st->output = wl_registry_bind(reg, name, &wl_output_interface, ver);
        st->listener = output_listener;
        wl_output_add_listener(st->output, &st->listener, st);
    }
}
static void registry_global_remove(void *data, struct wl_registry *reg, uint32_t name) { (void)data; (void)reg; (void)name; }
static const struct wl_registry_listener registry_listener = {
    .global = registry_global,
    .global_remove = registry_global_remove,
};

static void on_signal(int sig) {
    (void)sig;
    if (display) {
        wl_display_flush(display);
        wl_display_disconnect(display);
        display = NULL;
    }
    _exit(0);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s OUTPUT [OUTPUT...]\n", argv[0]);
        return 2;
    }
    wanted = &argv[1];
    wanted_count = argc - 1;
    signal(SIGTERM, on_signal);
    signal(SIGINT, on_signal);
    prctl(PR_SET_PDEATHSIG, SIGTERM);
    if (getppid() == 1)
        return 1;
    display = wl_display_connect(NULL);
    if (!display) {
        fprintf(stderr, "end4pc-vnc-gamma: cannot connect to Wayland display\n");
        return 1;
    }
    registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registry_listener, NULL);
    wl_display_roundtrip(display);
    wl_display_roundtrip(display);
    if (!manager) {
        fprintf(stderr, "end4pc-vnc-gamma: gamma control protocol unavailable\n");
        return 1;
    }
    while (wl_display_dispatch(display) != -1) {}
    return 0;
}
