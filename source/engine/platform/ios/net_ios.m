// net_ios.m — HTTP(S) and WebSockets on iOS with NSURLSession (the system's
// own: certificates, proxies, HTTP/2 included), for net_ios.odin. Results
// come back through two C callbacks on NSURLSession's own threads; the Odin
// side copies them into its slots under its lock. Compiled into the iOS
// build with ARC.
#import <Foundation/Foundation.h>

typedef void (*Net_Http_Done)(uint32_t id, int status, const void *body, int len, int ok);
// kind: 1 open, 2 message, 3 closed, 4 failed
typedef void (*Net_Ws_Event)(uint32_t id, int kind, const void *data, int len, int binary);

static Net_Http_Done http_done;
static Net_Ws_Event ws_event;
static NSURLSession *session;
static NSMutableDictionary<NSNumber *, NSURLSessionTask *> *http_tasks;

@interface Net_Ws_Delegate : NSObject <NSURLSessionWebSocketDelegate>
@end

@implementation Net_Ws_Delegate

- (void)URLSession:(NSURLSession *)s webSocketTask:(NSURLSessionWebSocketTask *)task didOpenWithProtocol:(NSString *)protocol {
    ws_event((uint32_t)task.taskDescription.longLongValue, 1, NULL, 0, 0);
}

- (void)URLSession:(NSURLSession *)s webSocketTask:(NSURLSessionWebSocketTask *)task didCloseWithCode:(NSURLSessionWebSocketCloseCode)code reason:(NSData *)reason {
    ws_event((uint32_t)task.taskDescription.longLongValue, 3, NULL, 0, 0);
}

- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (error && [task isKindOfClass:[NSURLSessionWebSocketTask class]]) {
        ws_event((uint32_t)task.taskDescription.longLongValue, 4, NULL, 0, 0);
    }
}

@end

void net_ios_init(Net_Http_Done done, Net_Ws_Event event) {
    http_done = done;
    ws_event = event;
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration defaultSessionConfiguration];
    config.timeoutIntervalForRequest = 30;
    session = [NSURLSession sessionWithConfiguration:config delegate:[Net_Ws_Delegate new] delegateQueue:nil];
    http_tasks = [NSMutableDictionary new];
}

void net_ios_http_start(uint32_t id, const char *method, const char *url, const char *headers, const void *body, int len) {
    NSURL *u = [NSURL URLWithString:[NSString stringWithUTF8String:url]];
    if (!u) {
        http_done(id, 0, NULL, 0, 0);
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:u];
    request.HTTPMethod = [NSString stringWithUTF8String:method];
    for (NSString *line in [[NSString stringWithUTF8String:headers] componentsSeparatedByString:@"\n"]) {
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location == NSNotFound)
            continue;
        NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
        [request setValue:[[line substringFromIndex:colon.location + 1] stringByTrimmingCharactersInSet:space]
            forHTTPHeaderField:[[line substringToIndex:colon.location] stringByTrimmingCharactersInSet:space]];
    }
    if (len > 0)
        request.HTTPBody = [NSData dataWithBytes:body length:(NSUInteger)len];
    NSURLSessionDataTask *task = [session dataTaskWithRequest:request
                                            completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                                              @synchronized(http_tasks) {
                                                  [http_tasks removeObjectForKey:@(id)];
                                              }
                                              if (error) {
                                                  if (error.code != NSURLErrorCancelled)
                                                      NSLog(@"[net] %@ %@: %@", request.HTTPMethod, u, error.localizedDescription);
                                                  http_done(id, 0, NULL, 0, 0);
                                                  return;
                                              }
                                              NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)response).statusCode : 0;
                                              http_done(id, (int)status, data.bytes, (int)data.length, 1);
                                            }];
    @synchronized(http_tasks) {
        http_tasks[@(id)] = task;
    }
    [task resume];
}

void net_ios_http_cancel(uint32_t id) {
    NSURLSessionTask *task;
    @synchronized(http_tasks) {
        task = http_tasks[@(id)];
    }
    [task cancel];
}

static void receive_next(NSURLSessionWebSocketTask *task, uint32_t id) {
    [task receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *message, NSError *error) {
      if (error)
          return; // didCompleteWithError / didClose says why
      if (message.type == NSURLSessionWebSocketMessageTypeString) {
          NSData *data = [message.string dataUsingEncoding:NSUTF8StringEncoding];
          ws_event(id, 2, data.bytes, (int)data.length, 0);
      } else {
          ws_event(id, 2, message.data.bytes, (int)message.data.length, 1);
      }
      receive_next(task, id);
    }];
}

// The task, retained for the caller (net_ios_ws_close lets go of it).
void *net_ios_ws_connect(uint32_t id, const char *url) {
    NSURL *u = [NSURL URLWithString:[NSString stringWithUTF8String:url]];
    if (!u)
        return NULL;
    NSURLSessionWebSocketTask *task = [session webSocketTaskWithURL:u];
    task.taskDescription = [NSString stringWithFormat:@"%u", id];
    task.maximumMessageSize = 64 << 20;
    receive_next(task, id);
    [task resume];
    return (void *)CFBridgingRetain(task);
}

int net_ios_ws_send(void *handle, const void *data, int len, int binary) {
    NSURLSessionWebSocketTask *task = (__bridge NSURLSessionWebSocketTask *)handle;
    NSData *bytes = [NSData dataWithBytes:data length:(NSUInteger)len];
    NSURLSessionWebSocketMessage *message = binary
                                                ? [[NSURLSessionWebSocketMessage alloc] initWithData:bytes]
                                                : [[NSURLSessionWebSocketMessage alloc] initWithString:[[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding]];
    [task sendMessage:message
        completionHandler:^(NSError *error){
        }];
    return 1;
}

void net_ios_ws_close(void *handle) {
    NSURLSessionWebSocketTask *task = (NSURLSessionWebSocketTask *)CFBridgingRelease(handle);
    [task cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
}
