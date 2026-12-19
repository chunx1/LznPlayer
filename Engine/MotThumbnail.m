#import "MotThumbnail.h"
#import "MPVABI.h"
#import <time.h>
#import <stdatomic.h>
#import <sys/stat.h>

// Extra software-render parameters for the minimal libmpv v2 runtime interface.
#ifndef MPV_RENDER_API_TYPE_SW
#define MPV_RENDER_API_TYPE_SW "sw"
#define MPV_RENDER_PARAM_SW_SIZE    ((mpv_render_param_type)17)
#define MPV_RENDER_PARAM_SW_FORMAT  ((mpv_render_param_type)18)
#define MPV_RENDER_PARAM_SW_STRIDE  ((mpv_render_param_type)19)
#define MPV_RENDER_PARAM_SW_POINTER ((mpv_render_param_type)20)
#endif

enum {
    Width = 480, Height = 270, Stride = Width * 4,
    TransposedStride = (Height * 4 + 63) & ~63
};
typedef BOOL (^CancelCheck)(void);

// Leave the main video decoder alone. At most one interactive HEVC preview
// can use VideoToolbox. Poster jobs and AVC seeks stay on software decoding.
static atomic_bool previewHardwareBusy;

static NSCache<NSString *, NSImage *> *frameCache(void) {
    static NSCache<NSString *, NSImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 32;
        cache.totalCostLimit = 16 * 1024 * 1024;
    });
    return cache;
}

static NSString *frameKey(NSString *version, double fraction, BOOL exact) {
    // Preserve the full pointer precision for Shift fine seeking.
    return [NSString stringWithFormat:@"%@:%c:%a", version, exact ? 'E' : 'K', fraction];
}

static BOOL configure(mpv_handle *player, BOOL poster, BOOL hardware) {
    const char *options[][2] = {
        { "config", "no" }, { "load-scripts", "no" }, { "ytdl", "no" },
        { "autoload-files", "no" }, { "access-references", "no" },
        { "demuxer", "lavf" }, { "demuxer-lavf-o", "protocol_whitelist=file" },
        { "cache", "no" }, { "cache-on-disk", "no" }, { "save-position-on-quit", "no" },
        { "demuxer-readahead-secs", "0.5" }, { "demuxer-max-bytes", "8MiB" },
        { "input-media-keys", "no" }, { "input-default-bindings", "no" },
        { "osc", "no" }, { "osd-level", "0" }, { "sub", "no" },
        // Posters include duration for audio-only files. Scrubbing disables
        // audio decoding entirely. Neither mode can open a sound device.
        { "audio", poster ? "auto" : "no" }, { "ao", "null" }, { "mute", "yes" },
        { "vo", "libmpv" }, { "hwdec", "no" }, { "vd-lavc-threads", "2" },
        // The software renderer in mpv 0.38 can crop a rotated image using
        // its unrotated bounds and abort. Rotate only the scaled still below.
        { "video-rotate", "no" },
        { "idle", "yes" }, { "keep-open", "yes" }, { "pause", "yes" },
        { "start", poster ? "10%" : "0" }, { "hr-seek", "yes" }
    };
    for (size_t i = 0; i < sizeof(options) / sizeof(options[0]); i++) {
        if (mpv_set_option_string(player, options[i][0], options[i][1]) < 0) return NO;
    }
    // load-scripts disables user scripts only. Repeated short-lived decoder
    // instances do not need the built-in Lua overlays either. Older libmpv
    // builds may lack individual switches.
    mpv_set_option_string(player, "load-stats-overlay", "no");
    mpv_set_option_string(player, "load-osd-console", "no");
    mpv_set_option_string(player, "load-auto-profiles", "no");
    if (hardware && mpv_set_option_string(player, "hwdec-codecs", "hevc") >= 0) {
        mpv_set_option_string(player, "hwdec", "videotoolbox-copy");
    }
    return mpv_initialize(player) >= 0;
}

static double property(mpv_handle *player, const char *name) {
    double value;
    if (mpv_get_property(player, name, MPV_FORMAT_DOUBLE, &value) < 0 || !isfinite(value)) return 0;
    return value;
}

static BOOL readFrame(mpv_handle *player, mpv_render_context *renderer, void *pixels,
                      int *rotation, uint64_t deadline, BOOL seeking, CancelCheck cancelled) {
    int size[] = { Width, Height }, block = 0;
    size_t stride = Stride;
    mpv_render_param target[] = {
        { MPV_RENDER_PARAM_SW_SIZE, size },
        { MPV_RENDER_PARAM_SW_FORMAT, "bgr0" },
        { MPV_RENDER_PARAM_SW_STRIDE, &stride },
        { MPV_RENDER_PARAM_SW_POINTER, pixels },
        { MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &block },
        { MPV_RENDER_PARAM_INVALID, NULL }
    };
    // The decoder can wait for a draw before reporting playback-restart.
    // Service render requests during the wait, then redraw the settled frame.
    BOOL loading = !seeking, interrupted = NO;
    while (clock_gettime_nsec_np(CLOCK_MONOTONIC) < deadline) {
        if (!interrupted && cancelled && cancelled()) {
            if (!loading) return NO;
            // Detaching the renderer during its first draw can stall libmpv
            // for half a second. Give the startup draw a short grace period.
            interrupted = YES;
            deadline = MIN(deadline, clock_gettime_nsec_np(CLOCK_MONOTONIC) + 120 * NSEC_PER_MSEC);
        }
        mpv_event_id event = mpv_wait_event(player, 0.002)->event_id;
        if (event == MPV_EVENT_END_FILE) return NO;
        // A late restart from a timed-out seek is not the requested frame.
        const mpv_event_id seekEvent = (mpv_event_id)20; // MPV_EVENT_SEEK
        if (event == seekEvent) seeking = NO;
        BOOL ready = !seeking && event == MPV_EVENT_PLAYBACK_RESTART;
        // A synchronous property query while the decoder is waiting for a
        // draw stalls it until mpv's render timeout. Always draw first.
        BOOL pending = mpv_render_context_update(renderer) & MPV_RENDER_UPDATE_FRAME;
        if (pending && mpv_render_context_render(renderer, target) < 0) return NO;
        if (ready) {
            if (interrupted) return NO;
            // Decoder metadata retains the clockwise angle with video-rotate
            // disabled. Swap the canvas before fitting to preserve full
            // resolution and letterboxing for both portrait and landscape.
            *rotation = (int)property(player, "video-dec-params/rotate");
            BOOL transpose = *rotation == 90 || *rotation == 270;
            size[0] = transpose ? Height : Width;
            size[1] = transpose ? Width : Height;
            stride = transpose ? TransposedStride : Stride;
            return (pending && !transpose) || mpv_render_context_render(renderer, target) >= 0;
        }
    }
    return NO;
}

static BOOL isBlack(const uint8_t *pixels) {
    int bright = 0;
    for (int y = 4; y < Height; y += 8) {
        for (int x = 4; x < Width; x += 8) {
            const uint8_t *p = pixels + y * Stride + x * 4;
            if (p[0] + p[1] + p[2] > 60 && ++bright > 20) return NO;
        }
    }
    return YES;
}

static NSImage *makeImage(NSData *pixels) {
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)pixels);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    // BGR0 in memory is XRGB with little-endian 32-bit channel ordering.
    CGImageRef frame = CGImageCreate(Width, Height, 8, 32, Stride, space,
                                     kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst,
                                     provider, NULL, YES, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    if (!frame) return nil;
    NSImage *image = [[NSImage alloc] initWithCGImage:frame size:NSMakeSize(Width, Height)];
    CGImageRelease(frame);
    return image;
}

static NSData *capture(mpv_handle *player, mpv_render_context *renderer,
                       uint64_t deadline, BOOL seeking, CancelCheck cancelled) {
    // A CGImage can outlive the reader. Transfer a separate aligned buffer to
    // each one so later decoder writes cannot change an already displayed still.
    void *pixels = NULL;
    int rotation = 0;
    if (posix_memalign(&pixels, 64, MAX(Stride * Height, TransposedStride * Width)) != 0) return nil;
    if (!readFrame(player, renderer, pixels, &rotation, deadline, seeking, cancelled)) {
        free(pixels);
        return nil;
    }
    if (rotation == 90 || rotation == 180 || rotation == 270) {
        NSMutableData *result = [NSMutableData dataWithLength:Stride * Height];
        uint32_t *dst = result.mutableBytes;
        const uint32_t *src = pixels;
        const int pitch = TransposedStride / 4;
        for (int y = 0; y < Height; ++y) {
            for (int x = 0; x < Width; ++x) {
                if (rotation == 90) *dst++ = src[(Width - 1 - x) * pitch + y];
                else if (rotation == 270) *dst++ = src[x * pitch + Height - 1 - y];
                else *dst++ = src[(Height - 1 - y) * Width + Width - 1 - x];
            }
        }
        free(pixels);
        return result;
    }
    return [[NSData alloc] initWithBytesNoCopy:pixels length:Stride * Height freeWhenDone:YES];
}

@interface MotFrameReader ()
@property (nonatomic, readonly) double duration;
@property (nonatomic, readonly) double frameRate;
@property (nonatomic, readonly) NSImage *initialImage;
- (instancetype)initWithURL:(NSURL *)url poster:(BOOL)poster cancelled:(CancelCheck)cancelled;
@end

@implementation MotFrameReader {
    mpv_handle *_player;
    mpv_render_context *_renderer;
    double _lastTime;
    NSURL *_url;
    BOOL _ownsHardwareSlot;
}

- (instancetype)initWithURL:(NSURL *)url {
    return [self initWithURL:url poster:NO cancelled:nil];
}

- (instancetype)initWithURL:(NSURL *)url cancelled:(NS_NOESCAPE CancelCheck)cancelled {
    return [self initWithURL:url poster:NO cancelled:cancelled];
}

- (NSData *)openFile:(BOOL)poster deadline:(uint64_t)deadline cancelled:(CancelCheck)cancelled {
    _player = mpv_create();
    if (!_player || !configure(_player, poster, _ownsHardwareSlot)) return nil;
    mpv_render_param params[] = {
        { MPV_RENDER_PARAM_API_TYPE, MPV_RENDER_API_TYPE_SW }, { MPV_RENDER_PARAM_INVALID, NULL }
    };
    if (mpv_render_context_create(&_renderer, _player, params) < 0) return nil;
    const char *load[] = { "loadfile", _url.fileSystemRepresentation, NULL };
    if (mpv_command(_player, load) < 0) return nil;
    return capture(_player, _renderer, deadline, NO, cancelled);
}

- (void)releaseHardwareSlot {
    if (_ownsHardwareSlot) {
        _ownsHardwareSlot = NO;
        atomic_store(&previewHardwareBusy, false);
    }
}

- (void)closeFile {
    if (_renderer) { mpv_render_context_free(_renderer); _renderer = NULL; }
    if (_player) { mpv_terminate_destroy(_player); _player = NULL; }
    [self releaseHardwareSlot];
}

- (instancetype)initWithURL:(NSURL *)url poster:(BOOL)poster cancelled:(CancelCheck)cancelled {
    self = [super init];
    if (!self || (cancelled && cancelled())) return nil;
    _url = url;
    _fileVersion = [MotThumbnail fileVersion:url];
    if (!_fileVersion) return nil;
    NSNumber *local = nil;
    [url getResourceValue:&local forKey:NSURLVolumeIsLocalKey error:nil];
    if (!local.boolValue || (mpv_client_api_version() >> 16) != 2) return nil;

    uint64_t deadline = clock_gettime_nsec_np(CLOCK_MONOTONIC) + 3 * NSEC_PER_SEC;
    _ownsHardwareSlot = !poster &&
        ![[NSUserDefaults.standardUserDefaults stringForKey:@"performance.hwdec"] isEqualToString:@"no"] &&
        !atomic_exchange(&previewHardwareBusy, true);
    NSData *first = [self openFile:poster deadline:deadline cancelled:cancelled];
    if (cancelled && cancelled()) return nil;
    if (_ownsHardwareSlot) {
        char *mode = _player ? mpv_get_property_string(_player, "hwdec-current") : NULL;
        BOOL accelerated = mode && !strcmp(mode, "videotoolbox-copy");
        if (mode) mpv_free(mode);
        if (!accelerated) [self releaseHardwareSlot];
        if (accelerated && !first && !(cancelled && cancelled())) {
            [self closeFile];
            deadline = clock_gettime_nsec_np(CLOCK_MONOTONIC) + 3 * NSEC_PER_SEC;
            first = [self openFile:poster deadline:deadline cancelled:cancelled];
        }
    }
    if (!first) return nil;
    _duration = fmax(0, property(_player, "duration"));
    if (property(_player, "dwidth") > 0) {
        // Only skip a black intro when picking the cover. Scrubbing to the
        // beginning must show the real first frame, even if it is black.
        if (poster && _duration > 0 && isBlack(first.bytes)) {
            const char *seek[] = { "seek", "35", "absolute-percent+exact", NULL };
            if (mpv_command(_player, seek) >= 0) {
                first = capture(_player, _renderer, deadline, YES, cancelled) ?: first;
            }
        }
        _initialImage = makeImage(first);
        double fps = property(_player, "container-fps");
        _frameRate = isfinite(fps) && fps > 0 ? fps : 0;
        _lastTime = fmax(0, _duration - (_frameRate > 0 ? 1.0 / _frameRate : 0.001));
    }
    // A poster may contain only a duration (music) or an image (raw video).
    // Mapping the pointer to a time, however, requires both.
    if (!_initialImage && _duration == 0) return nil;
    if (!poster && (!_initialImage || _duration == 0)) return nil;
    if ((cancelled && cancelled()) || ![_fileVersion isEqual:[MotThumbnail fileVersion:url]]) return nil;
    return self;
}

+ (NSImage *)cachedFrameForVersion:(NSString *)version at:(double)fraction exact:(BOOL)exact {
    NSImage *frame = [frameCache() objectForKey:frameKey(version, fraction, YES)];
    if (!frame && !exact) frame = [frameCache() objectForKey:frameKey(version, fraction, NO)];
    return frame;
}

+ (void)discardCachedFrames { [frameCache() removeAllObjects]; }

- (NSImage *)frameAt:(double)fraction {
    return [self frameAt:fraction exact:YES];
}

- (NSImage *)frameAt:(double)fraction exact:(BOOL)exact {
    return [self frameAt:fraction exact:exact cancelled:^BOOL{ return NO; }];
}

- (NSImage *)frameAt:(double)fraction exact:(BOOL)exact cancelled:(NS_NOESCAPE CancelCheck)cancelled {
    if (!isfinite(fraction) || cancelled() || ![_fileVersion isEqual:[MotThumbnail fileVersion:_url]]) return nil;
    fraction = fmax(0, fmin(fraction, 1));
    if (fraction == 0 || _lastTime == 0) return _initialImage;
    double position = fmin(_lastTime, fraction * _duration);
    // A short clip can consist of just one GOP. A keyframe-only seek in
    // that case would present the same still across the entire timeline.
    BOOL precise = exact || _duration < 10 || position == _lastTime;
    NSImage *cached = [MotFrameReader cachedFrameForVersion:_fileVersion at:fraction exact:precise];
    if (cached) return cached;
    NSString *seconds = [NSString stringWithFormat:@"%.9f", position];
    const char *seek[] = {
        "seek", seconds.UTF8String, precise ? "absolute+exact" : "absolute+keyframes", NULL
    };
    uint64_t deadline = clock_gettime_nsec_np(CLOCK_MONOTONIC) +
                        (precise ? 1500 : 400) * NSEC_PER_MSEC;
    if (mpv_command(_player, seek) < 0) return nil;
    NSData *pixels = capture(_player, _renderer, deadline, YES, cancelled);
    if (!pixels || cancelled() || ![_fileVersion isEqual:[MotThumbnail fileVersion:_url]]) return nil;
    NSImage *frame = makeImage(pixels);
    if (frame) {
        if (precise) [frameCache() removeObjectForKey:frameKey(_fileVersion, fraction, NO)];
        [frameCache() setObject:frame forKey:frameKey(_fileVersion, fraction, precise) cost:Stride * Height];
    }
    return frame;
}

- (void)dealloc { [self closeFile]; }

@end

@implementation MotThumbnail

+ (instancetype)read:(NSURL *)url {
    return [self read:url cancelled:^BOOL{ return NO; }];
}

+ (NSString *)fileVersion:(NSURL *)url {
    if (!url.isFileURL || (url.host.length && ![url.host isEqual:@"localhost"])) return nil;
    struct stat file;
    const char *path = url.fileSystemRepresentation;
    if (!path || stat(path, &file) != 0 || !S_ISREG(file.st_mode)) return nil;
    return [NSString stringWithFormat:@"%d:%llu:%lld:%ld:%ld:%ld:%ld", file.st_dev, file.st_ino,
        file.st_size, file.st_mtimespec.tv_sec, file.st_mtimespec.tv_nsec,
        file.st_ctimespec.tv_sec, file.st_ctimespec.tv_nsec];
}

+ (instancetype)read:(NSURL *)url cancelled:(NS_NOESCAPE CancelCheck)cancelled {
    MotFrameReader *reader = [[MotFrameReader alloc] initWithURL:url poster:YES cancelled:cancelled];
    if (!reader) return nil;
    MotThumbnail *result = [[self alloc] init];
    result->_duration = reader.duration;
    result->_frameRate = reader.frameRate;
    result->_image = reader.initialImage;
    return result;
}

@end
