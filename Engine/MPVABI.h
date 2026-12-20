#pragma once
#include <stdint.h>

// The macOS runtime bundles libmpv.2.dylib without development headers.
// This private interface describes only the parts of the public v2 C ABI we
// call. Prefer the upstream headers when building with a developer package.
#if __has_include(<mpv/client.h>) && __has_include(<mpv/render_gl.h>)
#include <mpv/client.h>
#include <mpv/render_gl.h>
#else

enum { MPV_ERROR_OPTION_NOT_FOUND = -5 };
typedef struct mpv_handle mpv_handle;
typedef struct mpv_render_context mpv_render_context;
typedef enum {
    MPV_FORMAT_NONE = 0,
    MPV_FORMAT_FLAG = 3,
    MPV_FORMAT_INT64 = 4,
    MPV_FORMAT_DOUBLE = 5
} mpv_format;

typedef enum {
    MPV_EVENT_NONE = 0,
    MPV_EVENT_START_FILE = 6,
    MPV_EVENT_END_FILE = 7,
    MPV_EVENT_FILE_LOADED = 8,
    MPV_EVENT_VIDEO_RECONFIG = 17,
    MPV_EVENT_PLAYBACK_RESTART = 21,
    MPV_EVENT_PROPERTY_CHANGE = 22
} mpv_event_id;

typedef enum {
    MPV_END_FILE_REASON_EOF = 0,
    MPV_END_FILE_REASON_STOP = 2,
    MPV_END_FILE_REASON_QUIT = 3,
    MPV_END_FILE_REASON_ERROR = 4,
    MPV_END_FILE_REASON_REDIRECT = 5
} mpv_end_file_reason;

typedef struct {
    mpv_event_id event_id;
    int error;
    uint64_t reply_userdata;
    void *data;
} mpv_event;

typedef struct {
    int64_t playlist_entry_id;
} mpv_event_start_file;

typedef struct {
    mpv_end_file_reason reason;
    int error;
    int64_t playlist_entry_id;
    int64_t playlist_insert_id;
    int playlist_insert_num_entries;
} mpv_event_end_file;

typedef struct {
    const char *name;
    mpv_format format;
    void *data;
} mpv_event_property;

unsigned long mpv_client_api_version(void);
mpv_handle *mpv_create(void);
int mpv_initialize(mpv_handle *);
void mpv_terminate_destroy(mpv_handle *);
int mpv_set_option_string(mpv_handle *, const char *, const char *);
int mpv_set_property_string(mpv_handle *, const char *, const char *);
int mpv_get_property(mpv_handle *, const char *, mpv_format, void *);
char *mpv_get_property_string(mpv_handle *, const char *);
void mpv_free(void *);
int mpv_command(mpv_handle *, const char **);
int mpv_observe_property(mpv_handle *, uint64_t, const char *, mpv_format);
void mpv_set_wakeup_callback(mpv_handle *, void (*)(void *), void *);
mpv_event *mpv_wait_event(mpv_handle *, double);
const char *mpv_error_string(int);

typedef enum {
    MPV_RENDER_PARAM_INVALID = 0,
    MPV_RENDER_PARAM_API_TYPE = 1,
    MPV_RENDER_PARAM_OPENGL_INIT_PARAMS = 2,
    MPV_RENDER_PARAM_OPENGL_FBO = 3,
    MPV_RENDER_PARAM_FLIP_Y = 4,
    MPV_RENDER_PARAM_NEXT_FRAME_INFO = 11,
    MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME = 12,
    MPV_RENDER_PARAM_SKIP_RENDERING = 13
} mpv_render_param_type;

typedef struct {
    mpv_render_param_type type;
    void *data;
} mpv_render_param;

typedef struct {
    void *(*get_proc_address)(void *, const char *);
    void *get_proc_address_ctx;
} mpv_opengl_init_params;

typedef struct {
    int fbo, w, h, internal_format;
} mpv_opengl_fbo;

#define MPV_RENDER_API_TYPE_OPENGL "opengl"
#define MPV_RENDER_UPDATE_FRAME (1ULL << 0)
#define MPV_RENDER_FRAME_INFO_PRESENT (1ULL << 0)
#define MPV_RENDER_FRAME_INFO_REDRAW (1ULL << 1)
#define MPV_RENDER_FRAME_INFO_REPEAT (1ULL << 2)

typedef struct {
    uint64_t flags;
    int64_t target_time;
} mpv_render_frame_info;

int mpv_render_context_create(mpv_render_context **, mpv_handle *, mpv_render_param *);
void mpv_render_context_free(mpv_render_context *);
void mpv_render_context_set_update_callback(mpv_render_context *, void (*)(void *), void *);
uint64_t mpv_render_context_update(mpv_render_context *);
int mpv_render_context_get_info(mpv_render_context *, mpv_render_param);
int mpv_render_context_render(mpv_render_context *, mpv_render_param *);

#endif

// Script-free builds omit these options. For builds with scripting enabled,
// still require successful suppression of user scripts and built-in overlays.
static inline int LznDisableScripts(mpv_handle *player) {
    const char *options[] = {
        "load-scripts", "osc", "ytdl", "load-stats-overlay",
        "load-osd-console", "load-auto-profiles"
    };
    for (unsigned i = 0; i < sizeof(options) / sizeof(*options); ++i) {
        int status = mpv_set_option_string(player, options[i], "no");
        if (status < 0 && status != MPV_ERROR_OPTION_NOT_FOUND) return status;
    }
    return 0;
}
