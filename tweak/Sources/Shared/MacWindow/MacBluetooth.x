#import <CoreBluetooth/CoreBluetooth.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"

// On a Mac (PlayCover) Spotify asked for Bluetooth after every build: PlayCover signs each import ad hoc, so macOS
// takes it for a new app and forgets the answer. Recorded with lldb on 0.102.56: at launch Spotify only reads
// +[CBManager authorization] (15 times), finds it not determined and shows its own page
// (Bluetooth_AppStartBluetoothOnboardingPermissionsPageImpl); its Continue makes a CBCentralManager, which is what
// raises macOS's prompt. Bluetooth finds speakers near a phone, nothing a Mac copy uses: there the answer is "denied",
// so Spotify's page doesn't come. Phones never run this.
%hook CBManager
+ (CBManagerAuthorization)authorization {
    return CBManagerAuthorizationDenied;
}
%end

// Answering "denied" was not enough: the owner still got macOS's prompt. lldb on 0.102.57 caught Spotify's own code
// (main thread, no page shown) making a CBCentralManager with -initWithDelegate:queue:options: anyway, and making one
// is what asks macOS. On a Mac that manager is left empty: it never reaches bluetoothd, reports itself unauthorized,
// and tells its delegate so, as a manager the user said no to would.
static char kEmptyKey;
static BOOL emptyManager(id manager) {
    return objc_getAssociatedObject(manager, &kEmptyKey) != nil;
}

%hook CBCentralManager
- (instancetype)initWithDelegate:(id<CBCentralManagerDelegate>)delegate queue:(dispatch_queue_t)queue options:(NSDictionary *)options {
    objc_setAssociatedObject(self, &kEmptyKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"mac: a Bluetooth manager left empty, no macOS prompt"); });
    __weak id<CBCentralManagerDelegate> weakDelegate = delegate;
    __weak CBCentralManager *weakManager = self;
    dispatch_async(queue ?: dispatch_get_main_queue(), ^{
        id<CBCentralManagerDelegate> target = weakDelegate;
        CBCentralManager *manager = weakManager;
        if (manager && [target respondsToSelector:@selector(centralManagerDidUpdateState:)]) [target centralManagerDidUpdateState:manager];
    });
    return self;
}
- (CBManagerState)state {
    return emptyManager(self) ? CBManagerStateUnauthorized : %orig;
}
- (void)scanForPeripheralsWithServices:(NSArray *)services options:(NSDictionary *)options {
    if (!emptyManager(self)) %orig;
}
- (void)stopScan {
    if (!emptyManager(self)) %orig;
}
- (BOOL)isScanning {
    return emptyManager(self) ? NO : %orig;
}
- (NSArray *)retrievePeripheralsWithIdentifiers:(NSArray *)identifiers {
    return emptyManager(self) ? @[] : %orig;
}
- (NSArray *)retrieveConnectedPeripheralsWithServices:(NSArray *)services {
    return emptyManager(self) ? @[] : %orig;
}
- (void)connectPeripheral:(CBPeripheral *)peripheral options:(NSDictionary *)options {
    if (!emptyManager(self)) %orig;
}
- (void)cancelPeripheralConnection:(CBPeripheral *)peripheral {
    if (!emptyManager(self)) %orig;
}
%end

%ctor {
    if (!NSProcessInfo.processInfo.isiOSAppOnMac) return;
    %init;
    SGLog(@"mac: Bluetooth answered as denied");
}
