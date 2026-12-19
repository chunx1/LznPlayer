#import "MotVideoView.h"
#import "MPVABI.h"
#import <QuartzCore/QuartzCore.h>

// Pump the AppKit run loop so the actual renderer and main-thread libmpv
// callbacks run. Bound each wait independently to catch lost events.
static BOOL waitUntil(BOOL (^condition)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:6];
    while (!condition()) {
        if (deadline.timeIntervalSinceNow <= 0) return NO;
        @autoreleasepool {
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        }
    }
    return YES;
}

#define CHECK(...) do { \
    if (!(__VA_ARGS__)) { \
        fprintf(stderr, "EngineSmoke failed at line %d (%s)\n", __LINE__, #__VA_ARGS__); \
        return 1; \
    } \
} while (0)

// Check the installed runtime's embeddable API directly. The presence of
// Metal.framework in a binary's dependencies does not imply a Metal renderer.
static int probeRenderer(void) {
    mpv_handle *mpv = mpv_create();
    CHECK(mpv);
    CHECK(mpv_set_option_string(mpv, "config", "no") >= 0);
    CHECK(mpv_set_option_string(mpv, "vo", "libmpv") >= 0);
    CHECK(mpv_set_option_string(mpv, "ao", "null") >= 0);
    CHECK(mpv_initialize(mpv) >= 0);
    char *version = mpv_get_property_string(mpv, "mpv-version");
    printf("%s render API probe", version ?: "libmpv");
    mpv_free(version);
    const char *types[] = { "metal", "vulkan", "sw" };
    for (size_t i = 0; i < sizeof(types) / sizeof(types[0]); i++) {
        mpv_render_context *renderer = NULL;
        mpv_render_param params[] = {
            { MPV_RENDER_PARAM_API_TYPE, (void *)types[i] }, { MPV_RENDER_PARAM_INVALID, NULL }
        };
        int status = mpv_render_context_create(&renderer, mpv, params);
        printf("  %s=%d (%s)", types[i], status, mpv_error_string(status));
        if (renderer) mpv_render_context_free(renderer);
        if (!strcmp(types[i], "sw")) CHECK(status >= 0);
    }
    puts("");
    mpv_terminate_destroy(mpv);
    return 0;
}

static int exercise(MotVideoView *view, NSString *path) {
    __block int loads = 0, restarts = 0;
    __block BOOL eof = NO, stopped = NO;
    __block NSString *error = nil;
    view.eventHandler = ^(NSString *event, NSString *detail) {
        if ([event isEqual:@"file-loaded"]) loads++;
        if ([event isEqual:@"playback-restart"]) restarts++;
        if ([event isEqual:@"eof-reached"]) eof = YES;
        if ([event isEqual:@"end-file"] && [detail isEqual:@"stop"]) stopped = YES;
        if ([event isEqual:@"error"]) error = detail;
    };

    CHECK([view start]);
    CHECK([view setString:@"mute" value:@"yes"]);
    CHECK([view command:@[@"loadfile", path]]);
    CHECK(waitUntil(^BOOL{ return loads == 1 && restarts > 0 && [view getDouble:@"time-pos"] >= 0.2; }));
    CHECK([view getDouble:@"width"] == 1920 && [view getDouble:@"height"] == 1080);
    CHECK(fabs([view getDouble:@"container-fps"] - 60) < 0.001);
    CHECK(fabs([view getDouble:@"duration"] - 4) < 0.001);
    CHECK([[view getString:@"sid"] integerValue] == 1);
    NSString *decoder = [view getString:@"hwdec-current"];
    CHECK([decoder hasPrefix:@"videotoolbox"]);
    CHECK(waitUntil(^BOOL{ return view.renderedFrameCount > 0; }));
    uint64_t first = view.renderedFrameCount;
    CFTimeInterval started = CACurrentMediaTime();
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.25]];
    CFTimeInterval elapsed = CACurrentMediaTime() - started;
    uint64_t drawn = view.renderedFrameCount - first;
    NSSize pixels = [view convertRectToBacking:view.bounds].size;
    printf("Render sample (%s, %.0fx%.0f) %llu new frames in %.3f s, %.2f draws/s\n",
           view.window.visible ? "window" : "offscreen", pixels.width, pixels.height,
           (unsigned long long)drawn, elapsed, drawn / elapsed);
    CHECK(drawn > 16);
    // Model a busy AppKit thread. The independent scheduler should continue
    // to render even while the event handler cannot run.
    BOOL legacy = [NSProcessInfo.processInfo.environment[@"MOTPLAYER_RENDER_ON_MAIN"] boolValue];
    uint64_t before = view.renderedFrameCount;
    [NSThread sleepForTimeInterval:0.18];
    uint64_t busyDraws = view.renderedFrameCount - before;
    printf("Draws during 180 ms main-thread pause (%s queue): %llu\n",
           legacy ? "main" : "render", (unsigned long long)busyDraws);
    CHECK(legacy || busyDraws > 0);
    view.hidden = YES;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    uint64_t hiddenCount = view.renderedFrameCount;
    double hiddenTime = [view getDouble:@"time-pos"];
    CHECK(waitUntil(^BOOL{ return [view getDouble:@"time-pos"] >= hiddenTime + 0.15; }));
    CHECK(view.renderedFrameCount == hiddenCount);
    view.hidden = NO;
    CHECK(waitUntil(^BOOL{ return view.renderedFrameCount > hiddenCount; }));

    CHECK([view setString:@"pause" value:@"yes"]);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    uint64_t pausedCount = view.renderedFrameCount;
    [view setFrameSize:NSMakeSize(290, 160)];
    [view layoutSubtreeIfNeeded];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    CHECK(view.renderedFrameCount == pausedCount);
    // Exercise all text subtitle options on the bundled engine, including
    // applying them while stopped on a frame with an external subtitle.
    CHECK([view setString:@"sub-font" value:@"PingFang SC"]);
    CHECK([view setString:@"sub-font-size" value:@"65"]);
    CHECK([view setString:@"sub-color" value:@"#FFD60A"]);
    CHECK([view setString:@"sub-border-size" value:@"4"]);
    CHECK([view setString:@"sub-ass-override" value:@"force"]);
    CHECK([view setString:@"sub-pos" value:@"80"]);
    CHECK([view setString:@"slang" value:@"zh-Hans,zh,chi,zho"]);
    CHECK(fabs([view getDouble:@"sub-font-size"] - 65) < 0.01);
    CHECK(fabs([view getDouble:@"sub-pos"] - 80) < 0.01);
    int beforeSeek = restarts;
    CHECK([view command:@[@"seek", @"2", @"absolute+exact"]]);
    CHECK(waitUntil(^BOOL{
        return restarts > beforeSeek && fabs([view getDouble:@"time-pos"] - 2) < 0.001;
    }));
    CHECK([view command:@[@"frame-step"]]);
    CHECK(waitUntil(^BOOL{
        return fabs([view getDouble:@"time-pos"] - (2 + 1.0 / 60)) < 0.001 &&
               [[view getString:@"pause"] isEqual:@"yes"];
    }));
    CHECK([view command:@[@"frame-back-step"]]);
    CHECK(waitUntil(^BOOL{
        return fabs([view getDouble:@"time-pos"] - 2) < 0.001 &&
               [[view getString:@"pause"] isEqual:@"yes"];
    }));

    CHECK([view command:@[@"seek", @"3.75", @"absolute+exact"]]);
    CHECK([view setString:@"pause" value:@"no"]);
    CHECK(waitUntil(^BOOL{ return eof && [[view getString:@"pause"] isEqual:@"yes"]; }));
    CHECK([view getDouble:@"time-pos"] >= 3.97);
    CHECK(error == nil);
    CHECK([view command:@[@"stop"]]);
    CHECK(waitUntil(^BOOL{ return stopped; }));
    CHECK([view command:@[@"loadfile", [path stringByAppendingString:@".missing"]]]);
    CHECK(waitUntil(^BOOL{ return error.length > 0; }));

    // Let libmpv finish opening a broken file while its error callback waits
    // in the main queue. Replacing it must discard that callback.
    NSString *broken = [path stringByAppendingString:@".broken.mp4"];
    CHECK([[@"invalid media" dataUsingEncoding:NSUTF8StringEncoding]
           writeToFile:broken options:NSDataWritingWithoutOverwriting error:NULL]);
    error = nil;
    CHECK([view command:@[@"loadfile", broken, @"replace"]]);
    [NSThread sleepForTimeInterval:0.10];
    CHECK([view setString:@"pause" value:@"no"]);
    CHECK([view command:@[@"loadfile", path, @"replace"]]);
    CHECK(waitUntil(^BOOL{ return loads == 2 && [view getDouble:@"time-pos"] > 0.05; }));
    CHECK(error == nil && [[view getString:@"path"] isEqual:path]);
    CHECK([view command:@[@"loadfile", broken, @"replace"]]);
    CHECK(waitUntil(^BOOL{ return error.length > 0; }));

    [view shutdown];
    CHECK(isnan([view getDouble:@"duration"]));
    CHECK([view start]);
    CHECK(view.renderedFrameCount == 0);
    CHECK([view command:@[@"loadfile", path]]);
    CHECK(waitUntil(^BOOL{ return loads == 3 && [view getDouble:@"time-pos"] > 0.05; }));
    printf("Engine smoke passed (%s, 1080p60 H.264, render counter, hide, resize, subtitles, seek, ±1 frame, EOF, stale and current errors, restart)\n",
           decoder.UTF8String);
    return 0;
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        CHECK(argc == 2);
        [NSApplication.sharedApplication setActivationPolicy:NSApplicationActivationPolicyAccessory];
        CHECK(probeRenderer() == 0);
        BOOL visible = [NSProcessInfo.processInfo.environment[@"MOTPLAYER_SMOKE_VISIBLE"] boolValue];
        NSRect bounds = NSMakeRect(0, 0, 960, 540);
        NSWindow *window = [[NSWindow alloc] initWithContentRect:bounds
                                                      styleMask:NSWindowStyleMaskBorderless
                                                        backing:NSBackingStoreBuffered defer:NO];
        MotVideoView *view = [[MotVideoView alloc] initWithFrame:window.contentView.bounds];
        [window.contentView addSubview:view];
        NSTimer *consume = nil;
        if (visible) {
            [window center];
            [window orderFront:nil];
        } else {
            // WindowServer never consumes an unordered window's drawables.
            // Release the real layer's contents in the harness only, otherwise
            // the finite pool stalls after ~16 frames even as decoding continues.
            consume = [NSTimer scheduledTimerWithTimeInterval:0.01 repeats:YES
                block:^(NSTimer * __unused timer) {
                    [CATransaction begin];
                    [CATransaction setDisableActions:YES];
                    view.layer.sublayers.firstObject.contents = nil;
                    [CATransaction commit];
                }];
        }
        int result = exercise(view, [NSString stringWithUTF8String:argv[1]]);
        [consume invalidate];
        [view shutdown];
        if (visible) [window orderOut:nil];
        return result;
    }
}
