// A second display that exists only in memory, with twice the pixels per point
// ("Retina"), for machines whose own display is too small or not Retina: the CI
// Macs. Private API of CoreGraphics (CGVirtualDisplay), so for pictures only,
// never in the app. It is there for as long as this runs.
//
//   clang -fobjc-arc -framework Foundation -framework CoreGraphics vdisplay.m -o vdisplay
//   ./vdisplay WIDTH HEIGHT        in points; prints "display ID", then waits
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned)w height:(unsigned)h refreshRate:(double)hz;
@end
@interface CGVirtualDisplaySettings : NSObject
@property(nonatomic) unsigned hiDPI;
@property(nonatomic, retain) NSArray *modes;
@end
@interface CGVirtualDisplayDescriptor : NSObject
@property(nonatomic, retain) dispatch_queue_t queue;
@property(nonatomic, retain) NSString *name;
@property(nonatomic) unsigned maxPixelsWide, maxPixelsHigh, serialNum, productID, vendorID;
@property(nonatomic) CGSize sizeInMillimeters;
@property(nonatomic) CGPoint redPrimary, greenPrimary, bluePrimary, whitePoint;
@property(nonatomic, copy) void (^terminationHandler)(id, id);
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@property(nonatomic, readonly) unsigned displayID;
@end

int main(int argc, char **argv) {
  @autoreleasepool {
    unsigned w = argc > 2 ? atoi(argv[1]) : 1280, h = argc > 2 ? atoi(argv[2]) : 800;
    CGVirtualDisplayDescriptor *d = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
    if (!d) { fprintf(stderr, "no CGVirtualDisplay on this system\n"); return 1; }
    d.queue = dispatch_get_main_queue();
    d.name = @"Pictures";
    d.maxPixelsWide = w * 2;
    d.maxPixelsHigh = h * 2;
    d.sizeInMillimeters = CGSizeMake(w * 0.2, h * 0.2);
    d.serialNum = 1; d.productID = 0x1234; d.vendorID = 0x3456;
    // sRGB, so that the colours of a picture are those of the app.
    d.redPrimary = CGPointMake(0.640, 0.330);
    d.greenPrimary = CGPointMake(0.300, 0.600);
    d.bluePrimary = CGPointMake(0.150, 0.060);
    d.whitePoint = CGPointMake(0.3127, 0.3290);
    d.terminationHandler = ^(id a, id b) { exit(2); };
    CGVirtualDisplay *v = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:d];
    CGVirtualDisplaySettings *s = [NSClassFromString(@"CGVirtualDisplaySettings") new];
    s.hiDPI = 1;
    Class mode = NSClassFromString(@"CGVirtualDisplayMode");
    s.modes = @[ [[mode alloc] initWithWidth:w * 2 height:h * 2 refreshRate:60],
                 [[mode alloc] initWithWidth:w height:h refreshRate:60] ];
    if (!v || ![v applySettings:s]) { fprintf(stderr, "the display was refused\n"); return 1; }
    printf("display %u\n", v.displayID);
    fflush(stdout);
    [[NSRunLoop mainRunLoop] run];
    (void)v;
  }
  return 0;
}
