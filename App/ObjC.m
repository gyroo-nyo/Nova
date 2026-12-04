#import "ObjC.h"

NSException * _Nullable NovaCatchException(NS_NOESCAPE void (^block)(void)) {
    @try { block(); }
    @catch (NSException *exception) { return exception; }
    return nil;
}
