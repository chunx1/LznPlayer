#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// A passive, layer-backed video surface. The owner handles input and calls
/// these methods on the main thread. Events are also delivered on that thread.
@interface MotVideoView : NSView

@property (nonatomic, copy, nullable) void (^eventHandler)(NSString *event, NSString *_Nullable detail);
/// New video frames drawn since start, excluding redraws and skipped frames.
/// This is a render counter, not a measurement of physical display scan-out.
@property (nonatomic, readonly) uint64_t renderedFrameCount;

- (BOOL)start;
- (void)shutdown;
- (BOOL)command:(NSArray<NSString *> *)args;
- (nullable NSString *)getString:(NSString *)name;
- (BOOL)setString:(NSString *)name value:(NSString *)value;
/// Returns NaN while a numeric property is unavailable.
- (double)getDouble:(NSString *)name;

@end

NS_ASSUME_NONNULL_END
