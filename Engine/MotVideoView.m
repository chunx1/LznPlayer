#define GL_SILENCE_DEPRECATION
#import "MotVideoView.h"
#import "MPVABI.h"
#import <QuartzCore/QuartzCore.h>
#import <OpenGL/gl3.h>
#import <dlfcn.h>
#import <stdatomic.h>

enum { MotUpdate = 1, MotRedraw = 2 };

// libmpv makes both callbacks on private threads, sometimes with locks held.
// Only signal the destination queue. Each source coalesces redundant wakeups.
static void signalSource(void *opaque) {
    dispatch_source_merge_data((__bridge dispatch_source_t)opaque, MotUpdate);
}

static void *resolveGL(void * __unused opaque, const char *name) {
    return dlsym(RTLD_DEFAULT, name);
}

// libmpv's accelerated render API needs a persistent GL context. Give the
// compositor the same context for every drawable, including after a resize.
@interface MotSurface : CAOpenGLLayer
- (BOOL)attachPlayer:(mpv_handle *)player source:(dispatch_source_t)source;
@property (atomic) BOOL suspended;
@property (nonatomic, readonly) uint64_t renderedFrameCount;
- (void)refresh:(unsigned long)requests;
- (void)detachPlayer;
@end

@implementation MotSurface {
    CGLPixelFormatObj _format;
    CGLContextObj _context;
    mpv_render_context *_renderer;
    BOOL _awaitingDraw;
    _Atomic(uint64_t) _frames;
}

- (instancetype)init {
    if ((self = [super init])) {
        CGLPixelFormatAttribute attributes[] = {
            kCGLPFAOpenGLProfile, (CGLPixelFormatAttribute)kCGLOGLPVersion_3_2_Core,
            kCGLPFAAccelerated, kCGLPFAAllowOfflineRenderers,
            kCGLPFAColorSize, 24, kCGLPFAAlphaSize, 8, 0
        };
        GLint count = 0;
        if (CGLChoosePixelFormat(attributes, &_format, &count) != kCGLNoError || !_format ||
            CGLCreateContext(_format, NULL, &_context) != kCGLNoError) {
            return nil;
        }
        self.opaque = YES;
        self.asynchronous = NO;
        // Geometry changes are coalesced with frame requests on the render
        // queue rather than redrawing twice during AppKit's layout pass.
        self.needsDisplayOnBoundsChange = NO;
    }
    return self;
}

- (CGLPixelFormatObj)copyCGLPixelFormatForDisplayMask:(uint32_t)mask {
    return CGLRetainPixelFormat(_format);
}

- (CGLContextObj)copyCGLContextForPixelFormat:(CGLPixelFormatObj)format {
    return CGLRetainContext(_context);
}

- (BOOL)attachPlayer:(mpv_handle *)player source:(dispatch_source_t)source {
    mpv_opengl_init_params init = { resolveGL, NULL };
    mpv_render_param params[] = {
        { MPV_RENDER_PARAM_API_TYPE, (void *)MPV_RENDER_API_TYPE_OPENGL },
        { MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &init },
        { MPV_RENDER_PARAM_INVALID, NULL }
    };

    CGLContextObj previous = CGLGetCurrentContext();
    CGLSetCurrentContext(_context);
    int result = mpv_render_context_create(&_renderer, player, params);
    CGLSetCurrentContext(previous);
    if (result < 0) return NO;
    mpv_render_context_set_update_callback(_renderer, signalSource, (__bridge void *)source);
    return YES;
}

- (uint64_t)renderedFrameCount {
    return atomic_load_explicit(&_frames, memory_order_relaxed);
}

// The context lock also protects _renderer and _awaitingDraw. Never hold it
// across a CA transaction, or synchronously wait for the render queue from
// AppKit: the compositor may itself hold a lock while the window is closing.
- (void)refresh:(unsigned long)requests {
    CGLLockContext(_context);
    CGLContextObj previous = CGLGetCurrentContext();
    CGLSetCurrentContext(_context);
    BOOL pending = _renderer && (mpv_render_context_update(_renderer) & MPV_RENDER_UPDATE_FRAME);
    BOOL display = _renderer && (pending || (requests & MotRedraw));
    _awaitingDraw = pending;
    CGLSetCurrentContext(previous);
    CGLUnlockContext(_context);

    if (display && !self.suspended) {
        // GCD workers have no AppKit run loop to commit an implicit transaction.
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [self display];
        [CATransaction commit];
    }
    if (!pending) return;
    CGLLockContext(_context);
    if (_renderer && _awaitingDraw) {
        // Hidden and zero-sized layers still need to consume each pending
        // frame so the decoder and audio clock can advance without blocking.
        int skip = 1, block = 0;
        mpv_render_param params[] = {
            { MPV_RENDER_PARAM_SKIP_RENDERING, &skip },
            { MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &block },
            { MPV_RENDER_PARAM_INVALID, NULL }
        };
        CGLSetCurrentContext(_context);
        mpv_render_context_render(_renderer, params);
        CGLSetCurrentContext(previous);
        _awaitingDraw = NO;
    }
    CGLUnlockContext(_context);
}

- (void)drawInCGLContext:(CGLContextObj)context pixelFormat:(CGLPixelFormatObj)format
            forLayerTime:(CFTimeInterval)time displayTime:(const CVTimeStamp *)timestamp {
    CGLLockContext(context);
    CGLSetCurrentContext(context);
    GLint viewport[4], fbo;
    glGetIntegerv(GL_VIEWPORT, viewport);
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &fbo);
    if (_renderer && viewport[2] > 0 && viewport[3] > 0) {
        mpv_opengl_fbo target = { fbo, viewport[2], viewport[3], 0 };
        int flip = 1, block = 0;
        mpv_render_param params[] = {
            { MPV_RENDER_PARAM_OPENGL_FBO, &target },
            { MPV_RENDER_PARAM_FLIP_Y, &flip },
            { MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &block },
            { MPV_RENDER_PARAM_INVALID, NULL }
        };
        mpv_render_frame_info info = {0};
        mpv_render_param query = { MPV_RENDER_PARAM_NEXT_FRAME_INFO, &info };
        if (_awaitingDraw) mpv_render_context_get_info(_renderer, query);
        int result = mpv_render_context_render(_renderer, params);
        if (result >= 0 && (info.flags & MPV_RENDER_FRAME_INFO_PRESENT) &&
            !(info.flags & (MPV_RENDER_FRAME_INFO_REDRAW | MPV_RENDER_FRAME_INFO_REPEAT))) {
            atomic_fetch_add_explicit(&_frames, 1, memory_order_relaxed);
        }
        // libmpv unbinds its target. Core Animation owns this drawable and
        // expects its framebuffer to be current when it flushes the context.
        glBindFramebuffer(GL_FRAMEBUFFER, fbo);
        _awaitingDraw = NO;
    } else {
        glClearColor(0, 0, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
    }
    CGLUnlockContext(context);
    [super drawInCGLContext:context pixelFormat:format forLayerTime:time displayTime:timestamp];
}

- (void)detachPlayer {
    if (!_renderer) return;
    CGLLockContext(_context);
    mpv_render_context_set_update_callback(_renderer, NULL, NULL);
    CGLContextObj previous = CGLGetCurrentContext();
    CGLSetCurrentContext(_context);
    mpv_render_context_free(_renderer);
    _renderer = NULL;
    CGLSetCurrentContext(previous);
    CGLUnlockContext(_context);
}

- (void)dealloc {
    [self detachPlayer];
    if (_context) CGLReleaseContext(_context);
    if (_format) CGLReleasePixelFormat(_format);
}

@end

@implementation MotVideoView {
    mpv_handle *_player;
    MotSurface *_surface;
    dispatch_source_t _events;
    dispatch_source_t _updates;
    int64_t _latestLoadID;
    int64_t _eventEntryID;
    BOOL _firstFramePending;
    BOOL _wasVisible;
}

- (uint64_t)renderedFrameCount { return _surface.renderedFrameCount; }

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self name:NSWindowDidChangeOcclusionStateNotification object:nil];
    if (self.window) {
        [center addObserver:self selector:@selector(visibilityChanged:)
                       name:NSWindowDidChangeOcclusionStateNotification object:self.window];
    }
    _wasVisible = NO;
    [self updateVisibility];
    [self updateSurface];
}

- (void)viewDidHide { [super viewDidHide]; [self updateVisibility]; }
- (void)viewDidUnhide { [super viewDidUnhide]; [self updateVisibility]; }
- (void)visibilityChanged:(NSNotification * __unused)note { [self updateVisibility]; }

- (void)updateVisibility {
    if (!_surface) return;
    BOOL visible = (self.window.occlusionState & NSWindowOcclusionStateVisible) != 0;
    // A newly attached offscreen surface can render its first frame before
    // the window is ordered in. Once shown, suppress fully occluded draws.
    _wasVisible |= visible;
    BOOL suspend = !self.window || self.hiddenOrHasHiddenAncestor ||
                   self.window.miniaturized || (_wasVisible && !visible);
    if (_surface.suspended == suspend) return;
    _surface.suspended = suspend;
    if (!suspend) dispatch_source_merge_data(_updates, MotRedraw);
}

- (NSView *)hitTest:(NSPoint)point { return nil; }
- (BOOL)acceptsFirstResponder { return NO; }

- (void)layout {
    [super layout];
    [self updateSurface];
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    [self updateSurface];
}

- (void)updateSurface {
    if (!_surface) return;
    CGFloat scale = self.window ? self.window.backingScaleFactor : 1;
    if (NSEqualRects(_surface.frame, self.bounds) && _surface.contentsScale == scale) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _surface.frame = self.bounds;
    _surface.contentsScale = scale;
    [CATransaction commit];
    dispatch_source_merge_data(_updates, MotRedraw);
}

- (BOOL)start {
    if (_player) return YES;
    if ((mpv_client_api_version() >> 16) != 2) return NO;
    _player = mpv_create();
    if (!_player) return NO;
    const char *options[][2] = {
        { "config", "no" }, { "load-scripts", "no" },
        { "vo", "libmpv" }, { "hwdec", "auto-safe" },
        { "idle", "yes" }, { "keep-open", "yes" }, { "pause", "no" },
        { "input-default-bindings", "no" }, { "input-vo-keyboard", "no" },
        { "input-media-keys", "no" }, { "osc", "no" }, { "osd-level", "0" },
        { "volume-max", "150" }, { "sub-auto", "fuzzy" }
    };
    for (size_t i = 0; i < sizeof(options) / sizeof(options[0]); i++) {
        if (mpv_set_option_string(_player, options[i][0], options[i][1]) < 0) {
            [self shutdown];
            return NO;
        }
    }
    // load-scripts=no only suppresses user scripts. Avoid separate Lua states
    // for built-ins that the native UI doesn't use. Some builds omit them.
    for (NSString *name in @[@"ytdl", @"load-stats-overlay", @"load-osd-console", @"load-auto-profiles"]) {
        mpv_set_option_string(_player, name.UTF8String, "no");
    }
    if (mpv_initialize(_player) < 0) {
        [self shutdown];
        return NO;
    }

    self.wantsLayer = YES;
    self.layer.backgroundColor = NSColor.blackColor.CGColor;
    _surface = [[MotSurface alloc] init];
    _events = dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_ADD, 0, 0, dispatch_get_main_queue());
    dispatch_queue_attr_t attributes = dispatch_queue_attr_make_with_qos_class(
        DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0);
    dispatch_queue_t queue = dispatch_queue_create("LznPlayer.video.render", attributes);
    if ([NSProcessInfo.processInfo.environment[@"MOTPLAYER_RENDER_ON_MAIN"] boolValue]) {
        queue = dispatch_get_main_queue();
    }
    _updates = dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_OR, 0, 0, queue);
    __weak MotVideoView *view = self;
    __weak MotSurface *surface = _surface;
    dispatch_source_set_event_handler(_events, ^{ [view drainEvents]; });
    __weak dispatch_source_t updates = _updates;
    dispatch_source_set_event_handler(_updates, ^{
        @autoreleasepool {
            dispatch_source_t source = updates;
            if (source) [surface refresh:dispatch_source_get_data(source)];
        }
    });
    dispatch_activate(_events);
    dispatch_activate(_updates);
    if (![_surface attachPlayer:_player source:_updates]) {
        [self shutdown];
        return NO;
    }
    [self.layer addSublayer:_surface];
    [self updateVisibility];
    [self updateSurface];
    // keep-open leaves the final frame on screen without sending end-file.
    mpv_observe_property(_player, 1, "eof-reached", MPV_FORMAT_FLAG);
    mpv_set_wakeup_callback(_player, signalSource, (__bridge void *)_events);
    return YES;
}

- (void)shutdown {
    if (!_player) return;
    mpv_set_wakeup_callback(_player, NULL, NULL);
    if (_updates) dispatch_source_cancel(_updates);
    [_surface detachPlayer];
    [_surface removeFromSuperlayer];
    _surface = nil;
    mpv_terminate_destroy(_player);
    _player = NULL;
    _latestLoadID = _eventEntryID = 0;
    if (_events) dispatch_source_cancel(_events);
    _updates = nil;
    _events = nil;
}

- (void)dealloc {
    [self shutdown];
}

// mpv composites subtitles on the full source before cropping a snapshot.
// Keep their relative positions inside a vertically cropped image. Suppress
// presentation during the temporary change, without locking the renderer:
// its worker still consumes pending frames and the audio clock can advance.
- (int)captureWithSubtitles:(const char **)argv {
    double y = [self getDouble:@"video-out-params/crop-y"];
    double h = [self getDouble:@"video-out-params/crop-h"];
    double full = [self getDouble:@"video-out-params/h"];
    if (!(y > 0 && h > 0 && y + h <= full)) return mpv_command(_player, argv);

    NSMutableDictionary<NSString *, NSString *> *saved = [NSMutableDictionary dictionary];
    BOOL suspended = _surface.suspended;
    for (NSString *prefix in @[@"", @"secondary-"]) {
        if (!([self getDouble:[prefix stringByAppendingString:@"sid"]] > 0)) continue;
        NSString *key = [prefix stringByAppendingString:@"sub-pos"];
        NSString *position = [self getString:key];
        if (!position) continue;
        _surface.suspended = YES;
        saved[key] = position;
        double local = position.doubleValue;
        if (local < 50) {
            // sub-pos anchors the bottom of the text block. mpv clamps it
            // against the uncropped top edge, so reserve room for upper
            // cues ourselves using the subtitle style's 720-line scale.
            NSString *text = [self getString:[prefix stringByAppendingString:@"sub-text"]];
            NSUInteger lines = MAX(1, [text componentsSeparatedByString:@"\n"].count);
            double size = [self getDouble:@"sub-font-size"] * [self getDouble:@"sub-scale"];
            double room = (1.2 * lines * size + [self getDouble:@"sub-margin-y"]) / 7.2;
            if (isfinite(room)) local = fmax(local, fmin(50, room * full / h));
        }
        [self setString:key value:@((100 * y + h * local) / full).stringValue];
    }
    int result = mpv_command(_player, argv);
    for (NSString *key in saved) [self setString:key value:saved[key]];
    if (saved.count && !suspended) {
        _surface.suspended = NO;
        dispatch_source_merge_data(_updates, MotRedraw);
    }
    return result;
}

- (BOOL)command:(NSArray<NSString *> *)args {
    if (!_player || args.count == 0) return NO;
    const char **argv = calloc(args.count + 1, sizeof(*argv));
    if (!argv) return NO;
    for (NSUInteger i = 0; i < args.count; ++i) argv[i] = args[i].UTF8String;
    BOOL capture = args.count == 3 && [args[0] isEqual:@"screenshot-to-file"] && [args[2] isEqual:@"subtitles"];
    int result = capture ? [self captureWithSubtitles:argv] : mpv_command(_player, argv);
    free(argv);
    if (result >= 0 && [args.firstObject isEqual:@"loadfile"] &&
        (args.count == 2 || [args[2] isEqual:@"replace"])) {
        // replace installs the new playlist entry synchronously. Its ID
        // remains available even if opening a damaged file already failed.
        int64_t entry;
        _latestLoadID = mpv_get_property(_player, "playlist/0/id", MPV_FORMAT_INT64, &entry) >= 0 ? entry : 0;
    }
    return result >= 0;
}

- (NSString *)getString:(NSString *)name {
    if (!_player) return nil;
    char *string = mpv_get_property_string(_player, name.UTF8String);
    if (!string) return nil;
    NSString *result = [NSString stringWithUTF8String:string];
    mpv_free(string);
    return result;
}

- (double)getDouble:(NSString *)name {
    double value;
    if (!_player || mpv_get_property(_player, name.UTF8String, MPV_FORMAT_DOUBLE, &value) < 0) {
        return NAN;
    }
    return value;
}

- (BOOL)setString:(NSString *)name value:(NSString *)value {
    return _player && mpv_set_property_string(_player, name.UTF8String, value.UTF8String) >= 0;
}

// A paused load can retain the original first frame when a filter and crop
// are initialized together. Re-decode at the same timestamp only if the
// output still disagrees with the requested crop, never during a user seek.
- (void)checkPausedCrop {
    if (![[self getString:@"pause"] isEqual:@"yes"]) return;
    NSString *crop = [self getString:@"video-crop"];
    int width, height;
    if (!crop.length || sscanf(crop.UTF8String, "%dx%d", &width, &height) != 2) return;
    double w = [self getDouble:@"video-out-params/crop-w"];
    double h = [self getDouble:@"video-out-params/crop-h"];
    if (w > 0 && h > 0 && (w != width || h != height) &&
        [[self getString:@"seeking"] isEqual:@"no"]) {
        [self command:@[@"seek", @"0", @"relative+exact"]];
    }
}

- (void)drainEvents {
    while (_player) {
        mpv_event *event = mpv_wait_event(_player, 0);
        if (event->event_id == MPV_EVENT_NONE) break;
        if (event->event_id == MPV_EVENT_START_FILE) {
            _eventEntryID = ((mpv_event_start_file *)event->data)->playlist_entry_id;
            _firstFramePending = YES;
            continue;
        }
        // mpv assigns increasing IDs. A later replace can land before the
        // main thread drains the previous file's load, EOF or error events.
        int64_t entry = event->event_id == MPV_EVENT_END_FILE
            ? ((mpv_event_end_file *)event->data)->playlist_entry_id : _eventEntryID;
        if (entry < _latestLoadID) continue;
        void (^handler)(NSString *, NSString *) = self.eventHandler;
        if (!handler) continue;
        switch (event->event_id) {
            case MPV_EVENT_FILE_LOADED: handler(@"file-loaded", nil); break;
            case MPV_EVENT_VIDEO_RECONFIG: handler(@"video-reconfig", nil); break;
            case MPV_EVENT_PLAYBACK_RESTART:
                if (_firstFramePending) {
                    _firstFramePending = NO;
                    [self checkPausedCrop];
                }
                handler(@"playback-restart", nil);
                break;
            case MPV_EVENT_END_FILE: {
                mpv_event_end_file *end = event->data;
                NSString *reason = @"stop", *message = nil;
                if (end->reason == MPV_END_FILE_REASON_EOF) reason = @"eof";
                else if (end->reason == MPV_END_FILE_REASON_REDIRECT) reason = @"redirect";
                else if (end->reason == MPV_END_FILE_REASON_ERROR) {
                    reason = @"error";
                    message = [NSString stringWithUTF8String:mpv_error_string(end->error)];
                }
                handler(@"end-file", reason);
                if (message && _player && entry >= _latestLoadID) handler(@"error", message);
                break;
            }
            case MPV_EVENT_PROPERTY_CHANGE: {
                mpv_event_property *change = event->data;
                if (event->reply_userdata == 1 && change->format == MPV_FORMAT_FLAG &&
                    change->data && *(int *)change->data) {
                    handler(@"eof-reached", nil);
                }
                break;
            }
            default: break;
        }
    }
}

@end
