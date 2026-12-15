#import <Foundation/Foundation.h>
#import "SpaceBridge.h"

// Optional SkyLight operation. Its return is not a receipt. Verify via Space membership.
@protocol NCSpaceOperation
- (instancetype)initWithWindows:(NSArray<NSNumber *> *)windows spaceID:(uint64_t)space;
- (void)performWithWMBridgeDelegate;
@end

static Class operationClass(void) {
    return NSClassFromString(@"SLSBridgedMoveWindowsToManagedSpaceOperation");
}

bool NCMoveSupported(void) {
    Class cls = operationClass();
    return [cls instancesRespondToSelector:@selector(initWithWindows:spaceID:)] &&
           [cls instancesRespondToSelector:@selector(performWithWMBridgeDelegate)];
}

bool NCRequestMove(uint32_t windowID, uint64_t destination) {
    if (!windowID || !destination || !NCMoveSupported()) return false;
    @try {
        id<NCSpaceOperation> op = [(id<NCSpaceOperation>)[operationClass() alloc]
                                    initWithWindows:@[@(windowID)] spaceID:destination];
        if (!op) return false;
        [op performWithWMBridgeDelegate];
#if !__has_feature(objc_arc)
        [(id)op release];
#endif
        return true;
    } @catch (NSException *exception) {
        return false;
    }
}
