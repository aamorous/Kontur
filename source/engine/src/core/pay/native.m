#include "native.c"
#include <TargetConditionals.h>
#if TARGET_OS_IOS
#include "../../../platform/ios/pay_ios.m"

int kp_start(int store) {
    if (store != 5)
        return 0;
    void (^start)(void) = ^{
      @autoreleasepool {
          engine_ios_pay_start();
      }
    };
    if ([NSThread isMainThread])
        start();
    else
        dispatch_sync(dispatch_get_main_queue(), start);
    return 1;
}

int kp_call(int op, const unsigned char *arg, int length, int consume) {
    (void)consume;
    if (op < 1 || op > 4 || length < 0)
        return -1;
    NSData *data = [NSData dataWithBytes:arg length:(NSUInteger)length];
    dispatch_async(dispatch_get_main_queue(), ^{
      @autoreleasepool {
          switch (op) {
          case 1:
              engine_ios_pay_products(data.bytes, length);
              break;
          case 2:
              engine_ios_pay_buy(data.bytes, length);
              break;
          case 3:
              engine_ios_pay_finish(data.bytes, length);
              break;
          case 4:
              engine_ios_pay_restore();
              break;
          }
      }
    });
    return 0;
}

int kp_next(unsigned char *out, int capacity) {
    @autoreleasepool {
        return engine_ios_pay_next((char *)out, capacity);
    }
}
#else
int kp_start(int store) {
    (void)store;
    return 0;
}

int kp_call(int op, const unsigned char *arg, int length, int consume) {
    (void)op;
    (void)arg;
    (void)length;
    (void)consume;
    return -1;
}

int kp_next(unsigned char *out, int capacity) {
    (void)out;
    (void)capacity;
    return -1;
}
#endif
