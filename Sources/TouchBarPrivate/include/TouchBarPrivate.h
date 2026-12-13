#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// Private API that MTMR, Pock and BetterTouchTool use to show a Touch Bar
// above every app's own. Placement 1 takes the full width, hiding the
// Control Strip; placement 0 leaves it on the right.
@interface NSTouchBar (StripbarPrivate)
+ (void)presentSystemModalTouchBar:(NSTouchBar *)touchBar
                         placement:(long long)placement
          systemTrayItemIdentifier:(nullable NSTouchBarItemIdentifier)identifier;
+ (void)dismissSystemModalTouchBar:(NSTouchBar *)touchBar;
+ (void)minimizeSystemModalTouchBar:(NSTouchBar *)touchBar;
@end

@interface NSTouchBarItem (StripbarPrivate)
+ (void)addSystemTrayItem:(NSTouchBarItem *)item;
+ (void)removeSystemTrayItem:(NSTouchBarItem *)item;
@end

/// Shows or hides a tray item's button in the Control Strip.
void SBSetControlStripPresence(NSTouchBarItemIdentifier identifier, BOOL present);
/// Whether a system-modal bar gets an X button that dismisses it.
void SBSetSystemModalCloseBox(BOOL shows);

/// Each display's Spaces in Mission Control's order, with the one showing,
/// from SkyLight; empty if it does not answer.
NSArray<NSDictionary *> *SBManagedDisplaySpaces(void);

NS_ASSUME_NONNULL_END
