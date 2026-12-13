#import "TouchBarPrivate.h"
#import <dlfcn.h>

// DFRFoundation lives only in the dyld shared cache, with no stub in the SDK
// to link against, so its functions are looked up at run time.
static void *dfr(const char *name) {
  static void *handle;
  if (!handle) {
    handle = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_LAZY);
  }
  return handle ? dlsym(handle, name) : NULL;
}

void SBSetControlStripPresence(NSTouchBarItemIdentifier identifier, BOOL present) {
  void (*fn)(NSTouchBarItemIdentifier, BOOL) = dfr("DFRElementSetControlStripPresenceForIdentifier");
  if (fn) fn(identifier, present);
}

void SBSetSystemModalCloseBox(BOOL shows) {
  void (*fn)(BOOL) = dfr("DFRSystemModalShowsCloseBoxWhenFrontMost");
  if (fn) fn(shows);
}

static void *skyLight(const char *name) {
  static void *handle;
  if (!handle) {
    handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
  }
  return handle ? dlsym(handle, name) : NULL;
}

NSArray<NSDictionary *> *SBManagedDisplaySpaces(void) {
  int (*connection)(void) = skyLight("SLSMainConnectionID");
  CFArrayRef (*copy)(int) = skyLight("SLSCopyManagedDisplaySpaces");
  if (!connection || !copy) return @[];
  return CFBridgingRelease(copy(connection())) ?: @[];
}
