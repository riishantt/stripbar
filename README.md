# stripbar

Your own Touch Bar, shown in every app, covering the Control Strip. It has
pages: swipe left on the clock for the next one, right to go back. The
first page has two layouts and switches between them by itself:

| where the cursor is | Touch Bar |
|---|---|
| not in a text field | clock · mute, volume −/+ · brightness −/+ · previous, play/pause, next · F5, Do Not Disturb, screenshot · now playing |
| in a text field | the same, plus the spelling button (abc) just before mute |
| in a text field, suggestions open | spelling · spelling suggestions (in place of volume and brightness) · previous, play/pause, next · F5, Do Not Disturb, screenshot · … now playing |

The screenshot button presses Cmd-Shift-4: drag out the area to capture,
or press Esc to cancel. Double-tap it for Cmd-Shift-3 (the whole screen)
and triple-tap it for Cmd-Shift-5 (the screenshot toolbar). A single tap
waits 0.3 s to see whether another follows. The shot is saved wherever
the keyboard's would be.

The suggestions never open by themselves: tap the spelling button to
open them, and tap it again to close them. It is lit while they are open,
and they stay open (in this and every other text field) until you close
them.

The second page has a number for each Space (tap one to go there), the
open apps, three folder buttons and the agents. It stays put, text
field or not, until you swipe away. Dots after the countdown show which
page you are on.

The suggestions fill whatever room the rest leaves, so fewer show when the
bar is full.

Hold volume or brightness −/+ and it keeps stepping, as the keyboard's
keys do. Play/pause shows ⏸ while something is playing and ▶ while it is
paused, whatever the player (Spotifast, Music, a browser tab).

On the right of the first page:

- **Now playing**: while Spotifast is running, the album art, title and
  artist of its track (dimmed while paused). Tap it to bring Spotifast
  forward. While a track shows, previous, play/pause and next move to sit
  just right of it, at the right edge, and control Spotifast itself, even
  while a video plays in Brave (the media keys would pause that instead).
- **The other player**: while the media keys reach some app other than
  Spotifast (a video in Brave or Safari, Music), that app's icon shows
  beside ⏸/▶. With no track showing it is on the play/pause button
  itself, and previous, play/pause and next move to the right end and
  control that app. While a
  track shows, it is a play/pause button of its own at the far right,
  after next. It goes when Spotifast becomes the player the media keys
  reach again.

On the second page:

- **Apps**: the icon of every app open in the Dock, in the middle of the
  bar, the one in front lit. Tap one to bring it forward, as clicking it
  in the Dock does (unhidden, with a new window if it has none). As many
  show as fit between the clock and the agents. Hold an icon for 0.4 s and
  it lifts; drag it and the others slide aside, and it drops where you let
  go. The order is kept across launches, and an app you closed comes back
  to its place when opened again. Apps never dragged follow, in the order
  they were opened.
- **Rishant**: a drive. Tap it for a new Ghostty tab in `/Library/Rishant`
  (a new window if Ghostty has none open, or Ghostty itself started there
  if it is not running; `projectsFolder` in layout.json).
- **Claude-Projects**: a folder, just right of the drive. Tap it for a new
  Ghostty tab in `/Library/Rishant/Claude-Projects`, the same way
  (`claudeProjectsFolder`).
- **Evarith**: the project's logo, just right of the folder. Tap it for a
  new Ghostty tab in `/Library/Rishant/Evarith`, the same way
  (`projectFolder`).
- **Agents**: a logo for each coding agent running in a Ghostty terminal
  (Claude Code, Codex, Antigravity, opencode, Kilo, Cline, Droid, Gemini,
  pi). Tap one to jump to its terminal. While an agent works its logo
  moves: Claude's and Droid's spin, the others pulse. Claude's state comes
  from its terminal title (a spinner while working, ✳ while waiting); the
  others count as working while their terminal uses more than 3% of a CPU
  core.

When agents and a track both show on one page, or a track would leave the
first page's clock too little room for the date and countdown, every button
gets a little narrower so it all fits.

The third page has the app controls: the icon of the app in front and
buttons for it, as many as fit. They change as you switch apps.

- **Browsers** (Brave, Chrome, Helium, Arc, Edge, Vivaldi, Safari,
  Firefox): back, forward, reload, previous tab, next tab, new tab, close
  tab, reopen closed tab.
- **Finder**: back, forward, new window, new folder, Get Info, Quick Look,
  Go to Folder, Move to Trash.
- **Ghostty**: new tab, close tab, previous tab, next tab, split right,
  split down.
- **FaceTime**: New Call, Change Background and Portrait (the buttons in
  its window), Use Portrait, Always on Top, Full Screen and Settings.
  Mute and End are the call's own controls (below).
- **Any other app**: the items of its menus that have a keyboard shortcut,
  by name, the ones you tap most first. The Window and Help menus are left
  out, and so are Edit's usual items (Undo, Cut, Copy, Paste, Select All,
  Dictation, Emoji), but not the app's own ones there (Messages' Reply and
  Tapback). When fewer than 4 of them can be used, the items without a
  shortcut come after them. A tap presses the menu item itself.

Only buttons that can be used now show: a greyed-out menu item, or a
window button that is not there, is left off. They are checked again just
after each key or click, after a tap on one of them, and when a call
starts or ends, so they follow the app (FaceTime's Use Portrait shows
once a call is on).
- **On a call** in FaceTime, WhatsApp, Messenger, Zoom, Teams, Slack,
  Discord, Webex or Skype, or in a Google Meet tab: the call's app with
  how long it has gone on, mute, camera, and a red End, before the app's
  own buttons, whichever app is in front. The bar turns to this page when
  the call starts, and back to the page you were on when it ends (unless
  you swiped away meanwhile). Mute and camera are lit while off.

When the app in front asks a question in a dialog or sheet, the bar shows
only the question and its buttons until it closes. A Touch ID prompt (an
app, sudo, or admin rights) shows its reason, Use Password… and Cancel,
with a red fingerprint, "Touch ID" and an arrow nudging right toward the
sensor at the right edge. Once you choose Use Password… the arrow goes.

The clock, first on each page, shows the time and date, with a countdown
of what is left of the day below them. It is the `flex` stretch, so on a
page with room to spare it reaches across to the items on the right. Swiping on it turns the page; past the
last page it comes back round to the first.

Double tap the clock for Mission Control: every Space along the top and
the windows of the one you are on spread out, as a three-finger swipe up
on the trackpad does. (A swipe up would be the natural gesture, but the
Touch Bar senses only where along it a finger is, never how high.) The
two taps must come within 0.35 s of each other. While Mission Control
shows, the bar keeps the
controls even if the app behind it has a text field in focus, since your
keys go to Mission Control. Tapping an app, an agent, the track or the
project button there closes Mission Control and then brings that forward
(after about 0.6 s, once Mission Control has gone: anything brought
forward sooner loses to the app that was in front before).

Hold a finger still on the clock for half a second and swiping on it
switches Space instead (left for the Space to the right, as on the
trackpad). The time, date and countdown give way to a numbered key for
each Space, 1 at the left, the one you are on lit light grey; tap a number to
go straight to that Space. Hold again to go back to the clock and turning
pages. The choice is kept across launches.

The suggestions are the system's own, the ones Apple's Touch Bar shows:
the word you are typing in quotes with completions after it, next-word
predictions after a space, and fixes for a misspelled word you have just
finished (shown in red). Tap one and it replaces the word.

## Install

```
./install.sh          # build, sign, replace /Applications/stripbar.app, launch
```

`./build-app.sh` alone builds into `build/` without installing. No Xcode
needed, only the Command Line Tools.

On first launch, macOS asks for Accessibility access: turn on stripbar in
System Settings > Privacy & Security > Accessibility. Until you do, the
buttons do nothing and the bar never switches to suggestions.

stripbar has no menu bar icon. To quit, run
`pkill -f stripbar.app/Contents/MacOS`; quitting gives the Touch Bar back to
macOS.

It starts at login, and restarts after a crash, from the LaunchAgent
`~/Library/LaunchAgents/com.rishant.stripbar.plist` (`KeepAlive` →
`Crashed`). A crash brings it back within a few seconds; quitting with
`pkill` stays quit until the next login, or until
`launchctl kickstart gui/$(id -u)/com.rishant.stripbar`. To stop it starting
at login: `launchctl bootout gui/$(id -u)/com.rishant.stripbar` and delete
the plist.

## Layout

The layout lives in `~/Library/Application Support/stripbar/layout.json`.
Save it, then relaunch stripbar. Keys you leave out keep their default.

| key | meaning |
|---|---|
| `controls` | items on the first page when no text field has focus |
| `typing` | items on the first page in a text field |
| `pages` | more pages, each a list of items; give each a `flex` to swipe on |
| `suggestionCount` | how many suggestions to show (default 4) |
| `hideControlStrip` | `true` takes the whole bar; `false` leaves the Control Strip on the right |
| `dndOnShortcut`, `dndOffShortcut` | the Shortcuts the `dnd` button runs |
| `terminalApps` | bundle IDs whose suggestions come from what you type (terminals by default) |
| `projectFolder` | the folder the `project` button opens a Ghostty tab in |
| `claudeProjectsFolder`, `projectsFolder` | the folders the `claudeProjects` and `projects` buttons open a Ghostty tab in |
| `appControls` | buttons for an app by bundle ID, in place of its preset or menus (see below) |
| `ownBarDuringCalls` | apps whose own Touch Bar replaces stripbar while they are in front during one of their calls (default FaceTime); tap stripbar's Control Strip button to bring it back until you switch apps. Needs System Settings → Keyboard → Touch Bar Settings → Touch Bar shows set to **App Controls** |

Items for `controls`, `typing` and `pages`:

| item | what it does |
|---|---|
| `previous`, `playPause`, `next` | media keys, for whatever is playing; `playPause` shows whether it is |
| `mute`, `volumeDown`, `volumeUp` | volume, with the system HUD; −/+ repeat while held |
| `brightnessDown`, `brightnessUp` | screen brightness, repeating while held |
| `keyboardLightDown`, `keyboardLightUp` | keyboard backlight, repeating while held |
| `dnd` | Do Not Disturb (lit while on) |
| `screenshot` | Cmd-Shift-4: a screenshot of the area you drag out; double tap Cmd-Shift-3, triple tap Cmd-Shift-5 |
| `f1` … `f12` | function keys |
| `suggestions` | the suggestion area (meant for `typing`) |
| `spelling` | opens and closes the suggestions (lit while open); shows only while a text field has focus, so put it in both `controls` and `typing` |
| `project` | a new Ghostty tab in `projectFolder`; its logo is `Resources/logos/project.png` |
| `claudeProjects` | a new Ghostty tab in `claudeProjectsFolder`, shown as a folder |
| `projects` | a new Ghostty tab in `projectsFolder`, shown as a drive |
| `agents` | logos of the agents running in Ghostty |
| `apps` | icons of the open apps, centred between the items on either side (an equal gap each way, however many Space numbers there are), taking the room the clock leaves; tap one to bring it forward |
| `appControls` | the front app's buttons and a call's controls, taking the room the clock leaves |
| `nowPlaying` | Spotifast's track; previous/play/next move beside it while it shows |
| `otherPlayPause` | play/pause for a player other than Spotifast, shown only while a track shows and that player is what the media keys reach; added after next by itself unless you place it (with no track, `playPause` wears that player's icon instead) |
| `spaces` | a number for each Space, the one you are on lit; tap one to go there. Hidden while swipes switch Space, since the clock shows the numbers then |
| `gap` | a fixed space between groups |
| `flex` | the free space, pushing later items to the right edge; swipe on it to turn the page |

## App controls

`appControls` maps an app's bundle ID to its buttons. Each is a name, or
an object with a `title`, an optional SF Symbol `symbol`, and one of a
`key` (a shortcut), a `menu` (a path from the menu bar) or a `button` (a
button in the app's window, by its accessibility label or identifier,
without case):

```json
"appControls": {
  "com.apple.TextEdit": [
    "find",
    {"title": "Bold", "symbol": "bold", "key": "cmd+b"},
    {"title": "Show Fonts", "menu": ["Format", "Font", "Show Fonts"]}
  ],
  "com.apple.FaceTime": [
    {"title": "New Call", "symbol": "video.badge.plus", "button": "NewFaceTimeCall"}
  ]
}
```

A `menu` or `button` one shows only while that item can be used; a `key`
one always shows.

Names: `back`, `forward`, `reload`, `newTab`, `closeTab`, `reopenTab`,
`previousTab`, `nextTab`, `newWindow`, `find`, `newFolder`, `getInfo`,
`quickLook`, `goToFolder`, `trash`, `splitRight`, `splitDown`. Keys are
`cmd`, `shift`, `opt`, `ctrl` joined with `+` to a letter, digit,
punctuation, `f1`…`f12`, `tab`, `space`, `return`, `delete`, `escape` or
an arrow (`left`, `right`, `up`, `down`), as on a US keyboard.

In WhatsApp a button can instead have `videoCall`, a phone number with
its country code (`"919876543210"`). A tap closes the open chat, opens
that number's chat and starts a video call to it. If the open chat does
not close within 2 s, nothing is called, so it never calls the wrong
person.

## Do Not Disturb

macOS gives apps no way to switch Focus, so the `dnd` button runs a
shortcut from the Shortcuts app: `dndOnShortcut` to turn it on and
`dndOffShortcut` to turn it off. They default to "Mac Focus On" and "Mac
Focus Off", each a single "Set Focus" step turning Do Not Disturb on or
off. ("Focus Mode" and "No Focus Mode" are for the iPhone.) If a shortcut
is missing or fails, stripbar shows an alert with the reason.

The button lights up while a Focus is really on, whichever way it was
turned on. After a tap it shows the state asked for, and goes back after
5 seconds if the shortcut did not change it.

## How it works and its limits

- The bar uses private AppKit and DFRFoundation calls
  (`presentSystemModalTouchBar`, the same ones MTMR and Pock use). A macOS
  update could break them. Checked on macOS 27.0.1.
- It reads the text before the caret through the Accessibility API, at most
  200 characters, only while a text field has focus, and never from password
  fields. Nothing is stored or sent anywhere.
- A suggestion is applied by sending backspaces and typing the new word, so
  it works in any app that takes keyboard input. A tap is ignored if the
  text changed since the suggestion was made.
- If an app has a text field but hides its text from Accessibility, stripbar
  steps aside there and the app's own Touch Bar (with Apple's suggestions,
  if it has them) shows instead. Tap the stripbar button in the Control Strip
  to bring yours back.
- Now playing asks the running Spotifast with `Spotifast now-playing --raw`
  every 2 seconds and downloads the album art from Spotify's image server.
- Beside the track, previous, play/pause and next run `Spotifast previous`,
  `play-pause` and `next`. Everywhere else they are media keys.
- Whether anything is playing, and which app, comes from MediaRemote,
  which macOS answers only for its own programs. So `Helper/MediaState.m`, built into
  `Contents/Frameworks/MediaState.dylib`, runs inside `/usr/bin/perl` and
  prints each change to stripbar. That process uses about 3.5 MB and
  quits with stripbar. If it cannot run, the button follows Spotifast's
  state, and shows both symbols when nothing is known.
- Agents are found every 2 seconds by process name (or, for node-based
  CLIs, by script path) among processes descended from Ghostty, one per
  terminal. Ghostty's AppleScript lists terminals by id and title but not
  by tty, so stripbar learns which terminal a tty is by setting a marker
  title on it for 0.2 s, once per session, then putting the old title
  back. macOS asks once for permission to control Ghostty.
- Switching Space posts a synthetic trackpad swipe (the undocumented Dock
  swipe event, as Tinycast's Instant Space Switcher does), so macOS shows
  the new Space at once, without the slide Ctrl-arrows play, and needs no
  keyboard shortcut on. A tapped number is reached with one swipe per
  Space between, 10 ms apart. The numbers come from SkyLight's private
  `SLSCopyManagedDisplaySpaces`, for the display under the pointer.
  Full-screen apps count as Spaces and get numbers too. Swipes stop at
  the first and last Space: past them the macOS 27 Dock can stick on a
  black screen. Each switch is logged to
  `~/Library/Logs/stripbar/stripbar.log` (`spaces:` lines).
- An app's menus are read through Accessibility only while the app
  controls page shows, at most every 30 seconds per app (Finder takes
  about 0.1 s).
- Calls are looked for every 2 seconds, only while some app records from
  a microphone (CoreAudio's process list), by walking the calling app's
  windows for buttons labelled End, Leave, Hang up, Mute, Camera, Video
  and the like; once found, the call is followed until its End button
  goes. Whether you are muted comes from the button's label ("Unmute").
  A Meet tab counts while it is the browser window's active tab and its
  title starts "Meet"; its buttons are searched for when tapped, so the
  first tap can take a moment, and mute and camera show no state.
- Logos are the sites' favicons, in `Resources/logos`. A harness without
  one shows a text badge.
- Terminals do not tell Accessibility where their cursor is, so in the
  `terminalApps` the suggestions come from the keys you typed since the
  last Enter, click, arrow key or shortcut. The bar shows suggestions once
  you start typing and goes back to the controls after Enter. Paste or
  move the cursor and it starts over, so a tap only ever erases what you
  just typed.
- Brave, Chrome and other Chromium browsers hide the text fields inside a
  web page from Accessibility until a client looks through the window, so
  stripbar does that once when a browser reports nothing focused.

## Signing

`build-app.sh` signs with the self-signed `wisprlite-local` certificate,
made for wisprlite (see its README), so the Accessibility grant survives
rebuilds. Without it, the build falls back to ad-hoc signing and you
re-grant after every rebuild.
