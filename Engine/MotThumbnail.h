#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// A synchronous preview for a local media file. Call on a background queue.
@interface MotThumbnail : NSObject

@property (nonatomic, readonly, nullable) NSImage *image;
/// Seconds, or zero when the source does not report its duration.
@property (nonatomic, readonly) double duration;
/// Frame rate used by the preview decoder to locate the final frame.
@property (nonatomic, readonly) double frameRate;

+ (nullable instancetype)read:(NSURL *)url NS_SWIFT_NAME(read(_:));
+ (nullable instancetype)read:(NSURL *)url cancelled:(BOOL (NS_NOESCAPE ^)(void))cancelled
    NS_SWIFT_NAME(read(_:cancelled:));
/// Identity and timestamps from a fresh stat, never NSURL's cached attributes.
+ (nullable NSString *)fileVersion:(NSURL *)url NS_SWIFT_NAME(fileVersion(_:));

@end

/// Stateful seek-only decoder. Create, use and release on one serial worker
/// queue. Each returned image is independent of subsequent seeks.
@interface MotFrameReader : NSObject

- (instancetype)init NS_UNAVAILABLE;
- (nullable instancetype)initWithURL:(NSURL *)url NS_SWIFT_NAME(init(url:));
- (nullable instancetype)initWithURL:(NSURL *)url cancelled:(BOOL (NS_NOESCAPE ^)(void))cancelled
    NS_SWIFT_NAME(init(url:cancelled:));
@property (nonatomic, readonly, copy) NSString *fileVersion;
/// Shared by the timeline and playlist, even after an idle reader is released.
+ (nullable NSImage *)cachedFrameForVersion:(NSString *)version at:(double)fraction exact:(BOOL)exact
    NS_SWIFT_NAME(cachedFrame(version:at:exact:));
+ (void)discardCachedFrames;
/// The horizontal position runs from the first frame (0) to the last (1).
- (nullable NSImage *)frameAt:(double)fraction NS_SWIFT_NAME(frame(at:));
/// Pass NO while moving to allow faster keyframe seeks on long clips.
- (nullable NSImage *)frameAt:(double)fraction exact:(BOOL)exact NS_SWIFT_NAME(frame(at:exact:));
/// Release the reader on cancellation: an interrupted seek may still have events queued.
- (nullable NSImage *)frameAt:(double)fraction exact:(BOOL)exact cancelled:(BOOL (NS_NOESCAPE ^)(void))cancelled
    NS_SWIFT_NAME(frame(at:exact:cancelled:));

@end

NS_ASSUME_NONNULL_END
