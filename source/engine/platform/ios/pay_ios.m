// pay_ios.m — engine:pay's purchases on iOS (STORE_IOS = APPLE): StoreKit
// (its Objective-C API: StoreKit 2 is Swift's only). What the App Store
// answers, on its own threads, is queued as lines of text (pay.odin has
// their kinds) for the game to take one at a time (pay_ios.odin).
// A purchase's token is its transaction's identifier: finishing it finishes
// the transaction (consumed or not: StoreKit only knows the product's type
// from App Store Connect); restore brings back what's owned for good, and
// transactions left unfinished come back by themselves at the next start.
#import <Foundation/Foundation.h>
#import <StoreKit/StoreKit.h>
#include <math.h>
#include <string.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

@interface EnginePay : NSObject <SKProductsRequestDelegate, SKPaymentTransactionObserver>
@property(strong) NSMutableArray<NSString *> *lines;
@property(strong) NSMutableDictionary<NSString *, SKProduct *> *products;
@property(strong) NSMutableSet<SKProductsRequest *> *requests;
@end

static EnginePay *engine_pay;
#if __has_feature(objc_arc)
#define EP_RETAIN(x) (x)
#define EP_RELEASE(x) ((void)0)
#define EP_AUTORELEASE(x) (x)
#else
#define EP_RETAIN(x) [(x) retain]
#define EP_RELEASE(x) [(x) release]
#define EP_AUTORELEASE(x) [(x) autorelease]
#endif

// A line: the kind, then the fields, tab-separated (their own tabs and line
// breaks made spaces).
static void engine_pay_push(NSArray<NSString *> *fields) {
    NSMutableArray<NSString *> *clean = [NSMutableArray array];
    for (NSString *f in fields) {
        NSString *s = [[f stringByReplacingOccurrencesOfString:@"\t" withString:@" "] stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
        [clean addObject:[s stringByReplacingOccurrencesOfString:@"\r" withString:@" "]];
    }
    @synchronized(engine_pay.lines) {
        [engine_pay.lines addObject:[clean componentsJoinedByString:@"\t"]];
    }
}

static NSString *engine_pay_str(const char *s, int len) {
    return EP_AUTORELEASE([[NSString alloc] initWithBytes:s length:(NSUInteger)len encoding:NSUTF8StringEncoding]) ?: @"";
}

@implementation EnginePay

- (void)productsRequest:(SKProductsRequest *)request didReceiveResponse:(SKProductsResponse *)response {
    for (SKProduct *p in response.products) {
        @synchronized(self.products) {
            self.products[p.productIdentifier] = p;
        }
        NSNumberFormatter *f = [[NSNumberFormatter alloc] init];
        f.numberStyle = NSNumberFormatterCurrencyStyle;
        f.locale = p.priceLocale;
        long long micros = (long long)llround(p.price.doubleValue * 1e6);
        engine_pay_push(@[ @"PRODUCT", p.productIdentifier, p.localizedTitle ?: @"", [f stringFromNumber:p.price] ?: @"",
                           [NSString stringWithFormat:@"%lld", micros], p.priceLocale.currencyCode ?: @"", p.localizedDescription ?: @"" ]);
        EP_RELEASE(f);
    }
    for (NSString *bad in response.invalidProductIdentifiers) {
        engine_pay_push(@[ @"FAILED", bad, @"not a product in App Store Connect (or not ready for sale)" ]);
    }
}

- (void)requestDidFinish:(SKRequest *)request {
    [self.requests removeObject:(SKProductsRequest *)request];
}

- (void)request:(SKRequest *)request didFailWithError:(NSError *)error {
    engine_pay_push(@[ @"FAILED", @"", [@"products: " stringByAppendingString:error.localizedDescription ?: @""] ]);
    [self.requests removeObject:(SKProductsRequest *)request];
}

// Purchases going on, done, failed — and, at a start, the ones left unfinished.
- (void)paymentQueue:(SKPaymentQueue *)queue updatedTransactions:(NSArray<SKPaymentTransaction *> *)transactions {
    for (SKPaymentTransaction *t in transactions) {
        NSString *id = t.payment.productIdentifier ?: @"";
        switch (t.transactionState) {
        case SKPaymentTransactionStatePurchased:
            engine_pay_push(@[ @"BOUGHT", id, t.transactionIdentifier ?: @"", t.transactionIdentifier ?: @"", @"" ]);
            break;
        case SKPaymentTransactionStateRestored:
            engine_pay_push(@[ @"OWNED", id, t.transactionIdentifier ?: @"", t.originalTransaction.transactionIdentifier ?: @"", @"" ]);
            break;
        case SKPaymentTransactionStateDeferred:
            engine_pay_push(@[ @"PENDING", id ]);
            break;
        case SKPaymentTransactionStateFailed:
            if (t.error.code == SKErrorPaymentCancelled)
                engine_pay_push(@[ @"CANCELED", id ]);
            else
                engine_pay_push(@[ @"FAILED", id, t.error.localizedDescription ?: @"" ]);
            [queue finishTransaction:t]; // (a failed one is over)
            break;
        default:
            break;
        }
    }
}

- (void)paymentQueue:(SKPaymentQueue *)queue restoreCompletedTransactionsFailedWithError:(NSError *)error {
    if (error.code != SKErrorPaymentCancelled)
        engine_pay_push(@[ @"FAILED", @"", [@"restore: " stringByAppendingString:error.localizedDescription ?: @""] ]);
}

@end

void engine_ios_pay_start(void) {
    if (engine_pay)
        return;
    engine_pay = [[EnginePay alloc] init];
    engine_pay.lines = [NSMutableArray array];
    engine_pay.products = [NSMutableDictionary dictionary];
    engine_pay.requests = [NSMutableSet set];
    if (![SKPaymentQueue canMakePayments]) {
        engine_pay_push(@[ @"UNAVAILABLE", @"purchases are turned off on this device (Screen Time)" ]);
        return;
    }
    [[SKPaymentQueue defaultQueue] addTransactionObserver:engine_pay];
    engine_pay_push(@[ @"READY" ]);
}

// ids: one per line.
void engine_ios_pay_products(const char *ids, int len) {
    if (!engine_pay)
        return;
    NSMutableSet<NSString *> *set = [NSMutableSet set];
    for (NSString *id in [engine_pay_str(ids, len) componentsSeparatedByString:@"\n"])
        if (id.length)
            [set addObject:id];
    if (!set.count)
        return;
    SKProductsRequest *r = [[SKProductsRequest alloc] initWithProductIdentifiers:set];
    r.delegate = engine_pay;
    [engine_pay.requests addObject:r]; // (kept until it answers)
    [r start];
    EP_RELEASE(r);
}

void engine_ios_pay_buy(const char *id, int len) {
    if (!engine_pay)
        return;
    NSString *name = engine_pay_str(id, len);
    SKProduct *p;
    @synchronized(engine_pay.products) {
        p = engine_pay.products[name];
    }
    if (!p) {
        engine_pay_push(@[ @"FAILED", name, @"not known to the App Store (yet): pay.products first" ]);
        return;
    }
    [[SKPaymentQueue defaultQueue] addPayment:[SKPayment paymentWithProduct:p]];
}

// The transaction with this identifier finished (consumed or not: StoreKit
// keeps what's owned for good by itself).
void engine_ios_pay_finish(const char *token, int len) {
    NSString *name = engine_pay_str(token, len);
    for (SKPaymentTransaction *t in [SKPaymentQueue defaultQueue].transactions) {
        if ([t.transactionIdentifier isEqualToString:name] && t.transactionState != SKPaymentTransactionStatePurchasing) {
            [[SKPaymentQueue defaultQueue] finishTransaction:t];
        }
    }
}

void engine_ios_pay_restore(void) {
    if (engine_pay)
        [[SKPaymentQueue defaultQueue] restoreCompletedTransactions];
}

// Next UTF-8 line: size on overflow, -1 when empty. Never a partial receipt.
int engine_ios_pay_next(char *buf, int size) {
    if (!engine_pay || size <= 0)
        return -1;
    NSString *line;
    @synchronized(engine_pay.lines) {
        if (!engine_pay.lines.count)
            return -1;
        line = EP_RETAIN(engine_pay.lines[0]);
        [engine_pay.lines removeObjectAtIndex:0];
    }
    const char *s = line.UTF8String;
    size_t length = strlen(s);
    int n = length >= (size_t)size ? size : (int)length;
    if (n < size)
        memcpy(buf, s, length);
    EP_RELEASE(line);
    return n;
}

#pragma clang diagnostic pop
