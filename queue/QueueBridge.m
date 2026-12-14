// File d'attente de l'app qui joue, telle que macOS la connaît (fonctions privées
// de MediaRemote). Chargé dans /usr/bin/perl, comme mediaremote-adapter : seul un
// programme d'Apple y a droit depuis macOS 15.4. Entrée : variables d'environnement
// ISLAND_ACTION (list, play, move), ISLAND_ITEM, ISLAND_AFTER, ISLAND_ART ("0" = sans les pochettes). Sortie : du JSON.
#import <Foundation/Foundation.h>
#include <dlfcn.h>

static const int kReorder = 130, kPlayItem = 131;
static void *mr;

static id value(id object, NSString *key) {
  @try { return [object valueForKeyPath:key]; } @catch (id e) { return nil; }
}

static void waitDone(dispatch_semaphore_t done) {
  dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC));
}

static NSString *option(const char *name) {
  NSString *__unsafe_unretained *symbol = (NSString *__unsafe_unretained *)dlsym(mr, name);
  return symbol ? *symbol : nil;
}

static NSArray *supported(id request) {
  __block NSArray *list = nil;
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  SEL selector = NSSelectorFromString(@"requestSupportedCommandsOnQueue:completion:");
  ((void (*)(id, SEL, dispatch_queue_t, id))[request methodForSelector:selector])(
      request, selector, dispatch_get_global_queue(0, 0), ^(NSArray *commands, NSError *error) {
        list = commands;
        dispatch_semaphore_signal(done);
      });
  waitDone(done);
  NSMutableArray *codes = [NSMutableArray array];
  for (id info in list)
    if ([value(info, @"enabled") boolValue]) [codes addObject:@([value(info, @"command") intValue])];
  return codes;
}

static void command(id request, int code, NSDictionary *options) {
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  SEL selector = NSSelectorFromString(@"sendCommand:options:queue:completion:");
  ((void (*)(id, SEL, int, id, dispatch_queue_t, id))[request methodForSelector:selector])(
      request, selector, code, options, dispatch_get_global_queue(0, 0), ^(void *result) {
        dispatch_semaphore_signal(done);
      });
  waitDone(done);
}

static NSDictionary *list(id path, id request, BOOL pictures) {
  typedef void (*Ask)(id, id, dispatch_queue_t, void (^)(id, NSError *));
  Ask ask = (Ask)dlsym(mr, "MRMediaRemoteRequestNowPlayingPlaybackQueueForPlayer");
  SEL init = NSSelectorFromString(@"initWithRange:");
  id wanted = [NSClassFromString(@"MRPlaybackQueueRequest") alloc];
  wanted = ((id (*)(id, SEL, NSRange))[wanted methodForSelector:init])(wanted, init, NSMakeRange(0, 40));
  // La taille demandée suffit pour que macOS joigne les pochettes.
  @try {
    [wanted setValue:@YES forKey:@"includeMetadata"];
    if (pictures) {
      [wanted setValue:@240 forKey:@"artworkWidth"];
      [wanted setValue:@240 forKey:@"artworkHeight"];
    }
  } @catch (id e) {}
  __block NSArray *found = nil;
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  if (ask && wanted)
    ask(wanted, path, dispatch_get_global_queue(0, 0), ^(id queue, NSError *error) {
      found = value(queue, @"contentItems");
      dispatch_semaphore_signal(done);
    });
  waitDone(done);
  NSMutableArray *items = [NSMutableArray array];
  for (id item in found) {
    NSString *key = value(item, @"identifier");
    NSString *title = value(item, @"metadata.title");
    if (![key isKindOfClass:NSString.class] || ![title isKindOfClass:NSString.class]) continue;
    NSData *art = value(item, @"artwork.imageData");
    // Un titre ajouté à la main se reconnaît au « + » de son repère (file+ajout::titre).
    BOOL manual = [[key componentsSeparatedByString:@"::"].firstObject containsString:@"+"];
    [items addObject:@{@"key" : key, @"manual" : @(manual), @"title" : title,
                       @"artist" : value(item, @"metadata.trackArtistName") ?: @"",
                       @"art" : [art isKindOfClass:NSData.class] ? [art base64EncodedStringWithOptions:0] : @""}];
  }
  NSArray *codes = supported(request);
  return @{@"items" : items, @"canMove" : @([codes containsObject:@(kReorder)]),
           @"canPlay" : @([codes containsObject:@(kPlayItem)])};
}

__attribute__((visibility("default"))) void island_queue(void) {
  @autoreleasepool {
    mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    Class requests = NSClassFromString(@"MRNowPlayingRequest");
    id path = value(requests, @"localNowPlayingPlayerPath");
    if (!path) { printf("{\"items\":[]}"); fflush(stdout); return; }
    id request = [requests alloc];
    SEL init = NSSelectorFromString(@"initWithPlayerPath:");
    request = ((id (*)(id, SEL, id))[request methodForSelector:init])(request, init, path);

    NSDictionary *env = NSProcessInfo.processInfo.environment;
    NSString *action = env[@"ISLAND_ACTION"], *item = env[@"ISLAND_ITEM"], *after = env[@"ISLAND_AFTER"];
    NSString *itemKey = option("kMRMediaRemoteOptionContentItemID");
    NSString *afterKey = option("kMRMediaRemoteOptionInsertAfterContentItemID");
    if ([action isEqual:@"play"] && item && itemKey)
      command(request, kPlayItem, @{itemKey : item});
    else if ([action isEqual:@"move"] && item && after && itemKey && afterKey)
      command(request, kReorder, @{itemKey : item, afterKey : after});

    NSData *data = [NSJSONSerialization dataWithJSONObject:list(path, request, ![env[@"ISLAND_ART"] isEqual:@"0"]) options:0 error:nil];
    fwrite(data.bytes, 1, data.length, stdout);
    fflush(stdout);
  }
}
