// File d'attente de l'app qui joue, telle que macOS la connaît (fonctions privées
// de MediaRemote). Chargé dans /usr/bin/perl, comme mediaremote-adapter : seul un
// programme d'Apple y a droit depuis macOS 15.4. Entrée : variables d'environnement
// ISLAND_ACTION (sources : toutes les apps qui ont une lecture, voir plus bas ;
// list, play, move, remove, clear, album, add : ISLAND_ITEM = numéro Apple Music,
// ISLAND_AFTER = 0 « en premier » ou 1 « en dernier » des titres ajoutés à la main), ISLAND_ITEM, ISLAND_AFTER, ISLAND_ART ("0" = sans les pochettes). Sortie : du JSON.
#import <Foundation/Foundation.h>
#include <dlfcn.h>

static const int kReorder = 130, kPlayItem = 131, kRemove = 129, kPlay = 0;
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
    // Music marque « ajouté » tout ce qu'on insère, y compris un album lancé : ceux-là nous sont donnés dans ISLAND_AUTO.
    NSArray *launched = [NSProcessInfo.processInfo.environment[@"ISLAND_AUTO"] componentsSeparatedByString:@","];
    BOOL manual = [[key componentsSeparatedByString:@"::"].firstObject containsString:@"+"] && ![launched containsObject:key];
    [items addObject:@{@"key" : key, @"manual" : @(manual), @"title" : title,
                       @"artist" : value(item, @"metadata.trackArtistName") ?: @"",
                       @"album" : value(item, @"metadata.albumName") ?: @"",
                       @"art" : [art isKindOfClass:NSData.class] ? [art base64EncodedStringWithOptions:0] : @""}];
  }
  NSArray *codes = supported(request);
  return @{@"items" : items, @"canMove" : @([codes containsObject:@(kReorder)]),
           @"canRemove" : @([codes containsObject:@(kRemove)]),
           @"canPlay" : @([codes containsObject:@(kPlayItem)])};
}

/// Place `item` juste après `after`. Quand le titre descend, macOS le pose AVANT la
/// cible (constaté sur Music) : on vise alors le titre qui suit la cible.
static void move(id path, id request, NSString *item, NSString *after) {
  NSString *itemKey = option("kMRMediaRemoteOptionContentItemID");
  NSString *afterKey = option("kMRMediaRemoteOptionInsertAfterContentItemID");
  if (!itemKey || !afterKey) return;
  NSArray *keys = [list(path, request, NO)[@"items"] valueForKey:@"key"];
  NSUInteger from = [keys indexOfObject:item], to = [keys indexOfObject:after];
  if (from == NSNotFound || to == NSNotFound || from == to || from == to + 1) return;
  if (from < to) {
    if (to + 1 >= keys.count) return;
    after = keys[to + 1];
  }
  command(request, kReorder, @{itemKey : item, afterKey : after});
}

/// Ajoute un titre d'Apple Music à la file, qu'il soit ou non dans la bibliothèque.
/// macOS le place toujours juste après le titre en cours ; `last` le redescend
/// ensuite sous les titres déjà ajoutés à la main.
static void add(id path, id request, NSString *storeID, BOOL last) {
  void *(*make)(void *, int) = dlsym(mr, "MRSystemAppPlaybackQueueCreate");
  void (*tracks)(void *, CFArrayRef) = dlsym(mr, "MRSystemAppPlaybackQueueSetTracklistStoreIDs");
  void (*insert)(void *, int, CFDictionaryRef, dispatch_queue_t, void (^)(void *, void *)) =
      dlsym(mr, "MRMediaRemoteInsertSystemAppPlaybackQueue");
  if (!make || !tracks || !insert) return;
  NSArray *before = [list(path, request, NO)[@"items"] valueForKey:@"key"];
  void *tracklist = make(NULL, 3);   // 3 : liste de titres
  tracks(tracklist, (__bridge CFArrayRef)@[ storeID ]);
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  insert(tracklist, 0, NULL, dispatch_get_global_queue(0, 0), ^(void *a, void *b) {
    dispatch_semaphore_signal(done);
  });
  waitDone(done);
  [NSThread sleepForTimeInterval:1];   // Music met un instant à ranger sa file
  if (!last) return;
  NSString *added = nil, *after = nil;
  NSArray *items = list(path, request, NO)[@"items"];
  for (NSDictionary *item in items)
    if (!added && ![before containsObject:item[@"key"]] && [item[@"manual"] boolValue]) added = item[@"key"];
  // Le premier de la liste est le titre en cours ; puis le bloc ajouté à la main.
  for (NSUInteger i = 1; i < items.count; i++) {
    NSDictionary *item = items[i];
    if ([item[@"key"] isEqual:added]) continue;
    if (![item[@"manual"] boolValue]) break;
    after = item[@"key"];
  }
  if (added && after) move(path, request, added, after);
}

// MARK: - Toutes les sources (pas seulement celle que macOS met en avant)

static id requestFor(id path) {
  id request = [NSClassFromString(@"MRNowPlayingRequest") alloc];
  SEL init = NSSelectorFromString(@"initWithPlayerPath:");
  return ((id (*)(id, SEL, id))[request methodForSelector:init])(request, init, path);
}

static NSDictionary *clients(void) {
  void (*ask)(dispatch_queue_t, void (^)(NSArray *)) = dlsym(mr, "MRMediaRemoteGetNowPlayingClients");
  __block NSArray *found = nil;
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  if (ask)
    ask(dispatch_get_global_queue(0, 0), ^(NSArray *list) {
      found = list;
      dispatch_semaphore_signal(done);
    });
  waitDone(done);
  NSMutableDictionary *paths = [NSMutableDictionary dictionary];
  id origin = value(NSClassFromString(@"MROrigin"), @"localOrigin");
  SEL init = NSSelectorFromString(@"initWithOrigin:client:player:");
  for (id client in found) {
    NSString *bundle = value(client, @"parentApplicationBundleIdentifier") ?: value(client, @"bundleIdentifier");
    if (!bundle) continue;
    id path = [NSClassFromString(@"MRPlayerPath") alloc];
    paths[bundle] = ((id (*)(id, SEL, id, id, id))[path methodForSelector:init])(path, init, origin, client, nil);
  }
  return paths;
}

static NSDictionary *info(id path) {
  id request = requestFor(path);
  __block NSDictionary *found = nil;
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  SEL ask = NSSelectorFromString(@"requestNowPlayingInfoOnQueue:completion:");
  ((void (*)(id, SEL, dispatch_queue_t, id))[request methodForSelector:ask])(
      request, ask, dispatch_get_global_queue(0, 0), ^(NSDictionary *information, NSError *error) {
        found = information;
        dispatch_semaphore_signal(done);
      });
  waitDone(done);
  return found;
}

// Un direct a une durée infinie, que JSON ne sait pas écrire : le pont plantait et plus aucune source n'était connue.
static NSNumber *jsonNumber(id number) {
  if (![number isKindOfClass:NSNumber.class] || !isfinite([number doubleValue])) return @0;
  return number;
}

static void sources(NSString *action, NSDictionary *env) {
  NSDictionary *paths = clients();
  NSMutableArray *list = [NSMutableArray array];
  for (NSString *bundle in paths) {
    NSDictionary *i = info(paths[bundle]);
    NSString *title = i[@"kMRMediaRemoteNowPlayingInfoTitle"];
    if (![title isKindOfClass:NSString.class]) continue;
    NSDate *stamp = i[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
    [list addObject:@{
      @"bundle" : bundle, @"title" : title,
      @"artist" : i[@"kMRMediaRemoteNowPlayingInfoArtist"] ?: @"",
      @"album" : i[@"kMRMediaRemoteNowPlayingInfoAlbum"] ?: @"",
      @"duration" : jsonNumber(i[@"kMRMediaRemoteNowPlayingInfoDuration"]),
      @"elapsed" : jsonNumber(i[@"kMRMediaRemoteNowPlayingInfoElapsedTime"]),
      @"rate" : jsonNumber(i[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"]),
      @"stamp" : @([stamp isKindOfClass:NSDate.class] ? stamp.timeIntervalSince1970 : 0)
    }];
  }
  NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"sources" : list} options:0 error:nil];
  fwrite(data.bytes, 1, data.length, stdout);
}

/// Remplace ce qui joue, tout de suite, par ces titres d'Apple Music, en partant de celui d'indice `start`.
/// Dans cet ordre : insérer, jouer, et seulement ensuite retirer l'ancienne suite. Vider d'abord faisait remonter
/// d'autres titres de la playlist dans la fenêtre lue (pris pour les nôtres), et perdait la file si l'insertion ratait.
static void launchTracks(id path, id request, NSArray *storeIDs, NSUInteger start) {
  void *(*make)(void *, int) = dlsym(mr, "MRSystemAppPlaybackQueueCreate");
  void (*tracks)(void *, CFArrayRef) = dlsym(mr, "MRSystemAppPlaybackQueueSetTracklistStoreIDs");
  void (*insert)(void *, int, CFDictionaryRef, dispatch_queue_t, void (^)(void *, void *)) =
      dlsym(mr, "MRMediaRemoteInsertSystemAppPlaybackQueue");
  NSString *itemKey = option("kMRMediaRemoteOptionContentItemID");
  if (!make || !tracks || !insert || !itemKey || !storeIDs.count) return;
  NSArray *before = [list(path, request, NO)[@"items"] valueForKey:@"key"];
  void *queue = make(NULL, 3);   // 3 : liste de titres
  tracks(queue, (__bridge CFArrayRef)storeIDs);
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  insert(queue, 0, NULL, dispatch_get_global_queue(0, 0), ^(void *a, void *b) {
    dispatch_semaphore_signal(done);
  });
  waitDone(done);
  // Music les range un par un : on attend qu'ils soient tous là, ou que le compte ne bouge plus.
  NSMutableArray *added = [NSMutableArray array];
  NSUInteger last = 0, still = 0;
  for (int tries = 0; tries < 16; tries++) {
    [NSThread sleepForTimeInterval:0.5];
    [added removeAllObjects];
    for (NSDictionary *item in list(path, request, NO)[@"items"])
      // Ce qu'on insère porte un « + » : un titre de la playlist qui entre dans la fenêtre lue n'en a pas.
      if (![before containsObject:item[@"key"]] &&
          [[item[@"key"] componentsSeparatedByString:@"::"].firstObject containsString:@"+"]) [added addObject:item[@"key"]];
    if (added.count >= MIN(storeIDs.count, (NSUInteger)39)) break;
    still = added.count && added.count == last ? still + 1 : 0;
    if (still >= 3) break;
    last = added.count;
  }
  if (!added.count) return;
  command(request, kPlayItem, @{itemKey : added[MIN(start, added.count - 1)]});
  [NSThread sleepForTimeInterval:0.8];
  command(request, kPlay, nil);
  // L'ancienne suite s'en va (sans le titre qui jouait, passé dans l'historique).
  for (NSUInteger i = before.count; i > 1; i--) command(request, kRemove, @{itemKey : before[i - 1]});
  [NSThread sleepForTimeInterval:0.6];
}

__attribute__((visibility("default"))) void island_queue(void) {
  @autoreleasepool {
    mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    NSString *wanted = NSProcessInfo.processInfo.environment[@"ISLAND_ACTION"];
    if ([wanted isEqual:@"sources"]) {
      sources(wanted, NSProcessInfo.processInfo.environment);
      fflush(stdout);
      return;
    }
    Class requests = NSClassFromString(@"MRNowPlayingRequest");
    // ISLAND_APP : viser cette app, même si macOS en met une autre en avant (une vidéo lancée entre-temps).
    NSString *app = NSProcessInfo.processInfo.environment[@"ISLAND_APP"];
    id path = app ? clients()[app] : value(requests, @"localNowPlayingPlayerPath");
    if (!path) { printf("{\"items\":[]}"); fflush(stdout); return; }
    id request = [requests alloc];
    SEL init = NSSelectorFromString(@"initWithPlayerPath:");
    request = ((id (*)(id, SEL, id))[request methodForSelector:init])(request, init, path);

    NSDictionary *env = NSProcessInfo.processInfo.environment;
    NSString *action = env[@"ISLAND_ACTION"], *item = env[@"ISLAND_ITEM"], *after = env[@"ISLAND_AFTER"];
    NSString *itemKey = option("kMRMediaRemoteOptionContentItemID");
    if ([action isEqual:@"play"] && item && itemKey)
      command(request, kPlayItem, @{itemKey : item});
    else if ([action isEqual:@"move"] && item && after)
      move(path, request, item, after);
    else if ([action isEqual:@"remove"] && item && itemKey) {
      command(request, kRemove, @{itemKey : item});
      [NSThread sleepForTimeInterval:0.6];   // Music met un instant à ranger sa file
    } else if ([action isEqual:@"clear"] && item.length && itemKey) {
      // `item` : les titres à retirer, séparés par des virgules (ceux qu'on a ajoutés ou remontés).
      for (NSString *key in [item componentsSeparatedByString:@","]) command(request, kRemove, @{itemKey : key});
      [NSThread sleepForTimeInterval:0.6];
    } else if ([action isEqual:@"album"] && item.length) {
      launchTracks(path, request, [item componentsSeparatedByString:@","], after.integerValue);
    }
    else if ([action isEqual:@"add"] && item && after)
      add(path, request, item, [after isEqual:@"1"]);

    NSData *data = [NSJSONSerialization dataWithJSONObject:list(path, request, ![env[@"ISLAND_ART"] isEqual:@"0"]) options:0 error:nil];
    fwrite(data.bytes, 1, data.length, stdout);
    fflush(stdout);
  }
}
