// Prints whether the system's now-playing app is playing, "1" or "0", a tab
// and that app's bundle ID (empty when there is none): one line at start and
// another on every change. macOS answers MediaRemote only for Apple's own
// programs, so stripbar loads this into /usr/bin/perl and reads its output
// (see PlaybackWatcher). It quits when its stdin closes, that is when
// stripbar does.
#import <Foundation/Foundation.h>
#include <dlfcn.h>

typedef void (*RegisterFn)(dispatch_queue_t);
typedef void (*IsPlayingFn)(dispatch_queue_t, void (^)(Boolean));
typedef void (*ClientFn)(dispatch_queue_t, void (^)(id));
typedef NSString *(*BundleFn)(id);

static IsPlayingFn isPlaying;
static ClientFn getClient;
static BundleFn bundleOf, parentBundleOf;
static NSString *shown;

static void show(Boolean playing, NSString *app) {
  NSString *line = [NSString stringWithFormat:@"%d\t%@\n", playing, app ?: @""];
  if ([line isEqualToString:shown]) return;
  shown = line;
  printf("%s", line.UTF8String);
  fflush(stdout);
}

static void check(void) {
  isPlaying(dispatch_get_main_queue(), ^(Boolean playing) {
    if (!getClient || !bundleOf) {
      show(playing, nil);
      return;
    }
    getClient(dispatch_get_main_queue(), ^(id client) {
      // A web page in Safari plays from a helper process; the parent is the app.
      NSString *parent = client && parentBundleOf ? parentBundleOf(client) : nil;
      show(playing, parent ?: (client ? bundleOf(client) : nil));
    });
  });
}

// Called from perl as an XSUB; its arguments are perl's and go unused.
void stripbar_watch(void *perl, void *cv) {
  void *mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
  RegisterFn registerFor = (RegisterFn)dlsym(mr, "MRMediaRemoteRegisterForNowPlayingNotifications");
  isPlaying = (IsPlayingFn)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
  if (!registerFor || !isPlaying) exit(1);
  getClient = (ClientFn)dlsym(mr, "MRMediaRemoteGetNowPlayingClient");
  bundleOf = (BundleFn)dlsym(mr, "MRNowPlayingClientGetBundleIdentifier");
  parentBundleOf = (BundleFn)dlsym(mr, "MRNowPlayingClientGetParentAppBundleIdentifier");

  registerFor(dispatch_get_main_queue());
  for (NSString *name in @[
         @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
         @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
         @"kMRMediaRemoteNowPlayingApplicationClientStateDidChange",
       ]) {
    [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil
                                                usingBlock:^(NSNotification *note) { check(); }];
  }
  check();

  dispatch_source_t input = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, dispatch_get_main_queue());
  dispatch_source_set_event_handler(input, ^{
    char buffer[64];
    if (read(STDIN_FILENO, buffer, sizeof buffer) <= 0) exit(0);
  });
  dispatch_resume(input);
  dispatch_main();
}
