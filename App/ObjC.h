// Bridging header: the few things Swift can't do itself.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
/// Runs `block` and returns the Objective-C exception it threw, or nil.
/// Swift can't catch these; one escaping through Swift frames corrupts memory and crashes later.
NSException * _Nullable NovaCatchException(NS_NOESCAPE void (^block)(void));
NS_ASSUME_NONNULL_END
