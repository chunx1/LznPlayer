#import "MotThumbnail.h"

#define CHECK(test) do { \
    if (!(test)) { \
        fprintf(stderr, "ThumbnailSmoke failed at line %d (%s)\n", __LINE__, #test); \
        return 1; \
    } \
} while (0)

#ifdef MOT_THUMBNAIL_BENCHMARK
#import <sys/resource.h>
#import <time.h>

static double wallMilliseconds(void) {
    return clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1e6;
}

static double cpuMilliseconds(void) {
    struct rusage usage = {0};
    getrusage(RUSAGE_SELF, &usage);
    return (usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) * 1000.0 +
           (usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1000.0;
}

// Intentionally use only the original MotFrameReader API so an older
// checkout can run exactly the same workload. One process per video.
int main(int argc, const char **argv) {
    @autoreleasepool {
        CHECK(argc == 2);
        NSURL *file = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]]];
        static const double positions[] = {
            .86, .53, .241, .77, .149, .445, .094, .321, .65, .057, .497, .38
        };
        static const int count = (int)(sizeof(positions) / sizeof(positions[0]));
        const char *labels[] = {"moving", "precise", "repeat"};
        double started = wallMilliseconds();
        MotFrameReader *reader = [[MotFrameReader alloc] initWithURL:file];
        CHECK(reader);
        printf("%s (n=%d) open=%.2f ms\n", file.lastPathComponent.UTF8String, count, wallMilliseconds() - started);
        long long precise = 0;
        for (int pass = 0; pass < 3; pass++) {
            long long sum = 0;
            int hits = 0;
            double start = wallMilliseconds(), cpu = cpuMilliseconds();
            for (int i = 0; i < count; i++) {
                @autoreleasepool {
                    NSImage *image = [reader frameAt:positions[i] exact:pass != 0];
                    CHECK(image);
                    CGImageRef frame = [image CGImageForProposedRect:NULL context:nil hints:nil];
                    CHECK(frame);
                    // Touch pixel data on every pass, including cache hits.
                    CFDataRef pixels = CGDataProviderCopyData(CGImageGetDataProvider(frame));
                    CHECK(pixels);
                    const UInt8 *bytes = CFDataGetBytePtr(pixels);
                    for (CFIndex b = 0; b < CFDataGetLength(pixels); b += 31) {
                        sum += bytes[b] * (i + 1);
                    }
                    CFRelease(pixels);
                    hits++;
                }
            }
            printf("  %-8s  %.3f ms/frame  %.3f CPU ms/frame  frames=%d  sample=%lld\n",
                   labels[pass], (wallMilliseconds() - start) / count, (cpuMilliseconds() - cpu) / count,
                   hits, sum);
            if (pass == 1) precise = sum;
            if (pass == 2) CHECK(sum == precise);
        }
        struct rusage usage = {0};
        getrusage(RUSAGE_SELF, &usage);
        printf("  peak RSS %.1f MiB\n", usage.ru_maxrss / 1048576.0);
    }
    return 0;
}
#else

static NSColor *sample(NSImage *image, NSInteger x, NSInteger y) {
    if (!image) return nil;
    CGImageRef source = [image CGImageForProposedRect:NULL context:nil hints:nil];
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:source];
    return [[rep colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
}

static int rotation(NSURL *folder) {
    for (int angle = 90; angle <= 270; angle += 90) {
        NSString *name = [NSString stringWithFormat:@"rotate-%d.mp4", angle];
        NSURL *url = [folder URLByAppendingPathComponent:name];
        MotThumbnail *poster = [MotThumbnail read:url];
        MotFrameReader *reader = [[MotFrameReader alloc] initWithURL:url];
        NSImage *middle = [reader frameAt:0.5];
        CHECK(poster.image && middle && fabs(poster.duration - 3) < 0.01);
        // The original image has a red upper half and blue lower half.
        // FFmpeg display_rotation is counterclockwise.
        for (NSImage *image in @[poster.image, middle]) {
            CHECK(NSEqualSizes(image.size, NSMakeSize(480, 270)));
            if (angle == 180) {
                CHECK(sample(image, 35, 40).blueComponent > 0.9);
                CHECK(sample(image, 445, 230).redComponent > 0.9);
            } else {
                NSInteger red = angle == 90 ? 198 : 282;
                CHECK(sample(image, red, 10).redComponent > 0.9);
                CHECK(sample(image, 480 - red, 260).blueComponent > 0.9);
                CHECK(sample(image, 145, 135).redComponent < 0.05);
                CHECK(sample(image, 335, 135).blueComponent < 0.05);
            }
        }
        CHECK(sample([reader frameAt:1], 240, 135).greenComponent > 0.9);
        NSImage *first = [reader frameAt:0];
        CHECK(first && sample(first, 240, 135).redComponent < 0.05);
    }
    // A portrait source rotated into landscape fills the entire canvas.
    NSURL *url = [folder URLByAppendingPathComponent:@"portrait-90.mp4"];
    CHECK(sample([MotThumbnail read:url].image, 12, 10).greenComponent > 0.8);
    MotFrameReader *reader = [[MotFrameReader alloc] initWithURL:url];
    CHECK(sample([reader frameAt:0.85 exact:NO], 470, 260).blueComponent > 0.85);
    CHECK(sample([reader frameAt:0.25], 12, 10).greenComponent > 0.8);
    puts("Rotated posters and scrubbing passed (90/180/270 degrees, landscape and portrait)");
    return 0;
}

static int scrub(NSURL *folder) {
    NSURL *movie = [folder URLByAppendingPathComponent:@"黑场 开头.mp4"];
    NSURL *portrait = [folder URLByAppendingPathComponent:@"portrait.mkv"];
    MotFrameReader *reader = [[MotFrameReader alloc] initWithURL:movie];
    CHECK(reader != nil);
    NSImage *first = [reader frameAt:0];
    CHECK(first && sample(first, 240, 40).redComponent < 0.05);
    NSImage *middle = [reader frameAt:0.5 exact:NO];
    CHECK(sample(middle, 240, 40).redComponent > 0.9);
    CHECK(sample(middle, 240, 230).blueComponent > 0.9);
    NSImage *tail = [reader frameAt:0.95];
    CHECK(sample(tail, 240, 40).blueComponent > 0.8);
    CHECK(sample(tail, 240, 40).greenComponent < 0.5);
    NSImage *last = [reader frameAt:1];
    CHECK(sample(last, 240, 40).greenComponent > 0.9);
    NSImage *intro = [reader frameAt:0.1];
    CHECK(intro && sample(intro, 240, 40).redComponent < 0.05);
    CHECK(sample([reader frameAt:0.35], 240, 230).blueComponent > 0.9);
    CHECK([reader frameAt:NAN] == nil);

    reader = [[MotFrameReader alloc] initWithURL:portrait];
    CHECK(reader != nil);
    CHECK(sample([reader frameAt:0.85 exact:NO], 240, 135).blueComponent > 0.85);
    // A provisional keyframe must never satisfy a precise Shift request.
    CHECK(![MotFrameReader cachedFrameForVersion:reader.fileVersion at:0.85 exact:YES]);
    NSImage *settled = [reader frameAt:0.85 exact:YES];
    CHECK(settled && [reader frameAt:0.85 exact:YES] == settled);
    CHECK([reader frameAt:0.85 exact:NO] == settled);
    CHECK(sample([reader frameAt:0.25 exact:NO], 240, 135).greenComponent > 0.8);
    CHECK(sample([reader frameAt:0.51], 240, 135).blueComponent > 0.85);
    CHECK(sample([reader frameAt:0.49], 240, 135).greenComponent > 0.8);
    CHECK(sample([reader frameAt:1], 240, 135).blueComponent > 0.85);
    // Subsequent seeks and switching files must not modify old stills.
    CHECK(sample(middle, 240, 230).blueComponent > 0.9);
    CHECK(sample(middle, 240, 40).blueComponent < 0.1);
    CHECK(sample(last, 240, 40).greenComponent > 0.9);
    CHECK([[MotFrameReader alloc] initWithURL:[folder URLByAppendingPathComponent:@"audio.wav"]] == nil);
    CHECK([[MotFrameReader alloc] initWithURL:[folder URLByAppendingPathComponent:@"invalid.mp4"]] == nil);
    return 0;
}

static int cacheAndCancellation(NSURL *folder) {
    NSURL *movie = [folder URLByAppendingPathComponent:@"黑场 开头.mp4"];
    NSURL *portrait = [folder URLByAppendingPathComponent:@"portrait.mkv"];
    NSURL *temporary = [folder URLByAppendingPathComponent:@"changing.mp4"];
    NSFileManager *files = NSFileManager.defaultManager;
    CHECK([files copyItemAtURL:movie toURL:temporary error:nil]);
    MotFrameReader *reader = [[MotFrameReader alloc] initWithURL:temporary];
    CHECK(reader);
    NSString *version = reader.fileVersion;
    NSImage *exact = [reader frameAt:0.5 exact:NO]; // short clips already use exact seeks
    CHECK(exact && [MotFrameReader cachedFrameForVersion:version at:0.5 exact:YES] == exact);
    CHECK([files removeItemAtURL:temporary error:nil]);
    CHECK([files copyItemAtURL:portrait toURL:temporary error:nil]);
    CHECK(![[MotThumbnail fileVersion:temporary] isEqual:version]);
    CHECK(![reader frameAt:0.5]);
    CHECK(![MotFrameReader cachedFrameForVersion:[MotThumbnail fileVersion:temporary] at:0.5 exact:YES]);
    reader = [[MotFrameReader alloc] initWithURL:temporary];
    CHECK(sample([reader frameAt:0.8], 240, 135).blueComponent > 0.85);
    [MotFrameReader discardCachedFrames];
    CHECK(![MotFrameReader cachedFrameForVersion:version at:0.5 exact:YES]);
    CHECK(sample(exact, 240, 40).redComponent > 0.9);
    CHECK(![MotThumbnail read:movie cancelled:^BOOL{ return YES; }]);
    CHECK(![[MotFrameReader alloc] initWithURL:movie cancelled:^BOOL{ return YES; }]);
    __block int checks = 0;
    CHECK(![reader frameAt:0.1 exact:YES cancelled:^BOOL{ return ++checks > 1; }]);
    CHECK(checks > 1);
    return 0;
}

static int hevc(NSURL *folder) {
    NSURL *url = [folder URLByAppendingPathComponent:@"main10.mp4"];
    if (![NSFileManager.defaultManager fileExistsAtPath:url.path]) return 0;
    // Keep the first reader alive to exercise the second reader's software path.
    MotFrameReader *first = [[MotFrameReader alloc] initWithURL:url];
    MotFrameReader *second = [[MotFrameReader alloc] initWithURL:url];
    CHECK(first && second);
    CHECK(sample([first frameAt:0.2], 240, 135).redComponent > 0.85);
    CHECK(sample([second frameAt:0.75], 240, 135).blueComponent > 0.85);
    CHECK(sample([first frameAt:0.65], 240, 135).blueComponent > 0.85);
    CHECK(sample([second frameAt:0.3], 240, 135).redComponent > 0.85);
    first = nil; // Release the hardware slot before loading the rotated sample.
    first = [[MotFrameReader alloc] initWithURL:[folder URLByAppendingPathComponent:@"main10-90.mp4"]];
    NSImage *rotated = [first frameAt:0.75];
    CHECK(sample(rotated, 240, 25).blueComponent > 0.85);
    CHECK(sample(rotated, 20, 135).blueComponent < 0.05);
    puts("HEVC Main10 simultaneous preview readers passed");
    return 0;
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        CHECK(argc == 2);
        NSURL *folder = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]] isDirectory:YES];
        dispatch_group_t group = dispatch_group_create();
        dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_UTILITY, 0);
        __block MotThumbnail *movie, *portrait, *audio, *broken;
        __block int scrubStatus = 1;
        dispatch_group_async(group, dispatch_queue_create("test.scrub", DISPATCH_QUEUE_SERIAL), ^{
            @autoreleasepool {
                scrubStatus = scrub(folder);
                if (scrubStatus == 0) scrubStatus = rotation(folder);
            }
        });
        dispatch_group_async(group, queue, ^{
            @autoreleasepool {
                movie = [MotThumbnail read:[folder URLByAppendingPathComponent:@"黑场 开头.mp4"]];
                audio = [MotThumbnail read:[folder URLByAppendingPathComponent:@"audio.wav"]];
            }
        });
        dispatch_group_async(group, queue, ^{
            @autoreleasepool {
                portrait = [MotThumbnail read:[folder URLByAppendingPathComponent:@"portrait.mkv"]];
                broken = [MotThumbnail read:[folder URLByAppendingPathComponent:@"invalid.mp4"]];
            }
        });
        CHECK(dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0);
        CHECK(scrubStatus == 0);
        CHECK(movie.image && fabs(movie.duration - 3) < 0.01);
        CHECK(fabs(movie.frameRate - 60) < 0.01);
        CHECK(NSEqualSizes(movie.image.size, NSMakeSize(480, 270)));
        CHECK(sample(movie.image, 240, 40).redComponent > 0.9);
        CHECK(sample(movie.image, 240, 230).blueComponent > 0.9);
        CHECK(portrait.image && fabs(portrait.duration - 12) < 0.01);
        CHECK(fabs(portrait.frameRate - 60) < 0.01);
        CHECK(sample(portrait.image, 240, 135).greenComponent > 0.8);
        CHECK(sample(portrait.image, 20, 135).greenComponent < 0.05);
        CHECK(audio && !audio.image && fabs(audio.duration - 2) < 0.01);
        CHECK(audio.frameRate == 0);
        CHECK(broken == nil);
        CHECK([MotThumbnail read:folder] == nil);
        CHECK([MotThumbnail read:[NSURL URLWithString:@"https://example.invalid/sample.mp4"]] == nil);
        CHECK(cacheAndCancellation(folder) == 0);
        CHECK(hevc(folder) == 0);
        puts("Preview cache, replacement, memory purge and cancellation passed");
        puts("Thumbnail smoke passed (MP4, MKV, black intro, portrait, duration, audio, invalid inputs, keyframe and exact scrubbing, last frame, switching files)");
    }
    return 0;
}
#endif
