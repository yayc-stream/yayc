## YAYC v2.3.0 (2026.12) -- Mila

### ✨ New Features

- Notice when the YouTube sign-in is incomplete or about to expire, with a "Sign in" button
- Option to add videos to history without opening them (added, pinned or sent to an external command)
- Bookmarked videos are marked in the history view
- Shortcuts to your YouTube settings and your YouTube comments (Accounts > YouTube)
- Native file dialogs on Linux (XDG desktop portal)
- Checkbox to hide an external command from the "Launch in" menus
- Reset profile button in the profile directory dialog
- Confirmation before clearing settings
- Comment on a video from the context menu (Feedback > Comment...)
- Warning icon on settings rows whose directory is not set
- Progress bar in Settings > Advanced while an update is in progress
- Scrollbar in the settings menu
- `--icon-tint` option: taskbar and tray icon in a colour, to tell instances apart
- Developer mode: review home suggestions with a filter command and remove them with YouTube's "Not interested" / "Don't recommend channel"

### 🐞 Bug fixes

- Fixed videos not playing when YouTube authentication breaks (new "Repair playback" notice)
- Fixed navigation reloading the whole page and closing the miniplayer
- "Copy link address" copies plain text only (clipboard managers showed the link as a file)
- Fewer failed thumbnail and title fetches (YouTube rate limit)
- Fixed repeated update checks when the server reply was lost
- Custom QTWEBENGINE_CHROMIUM_FLAGS are now kept
- Monochrome YouTube and Chrome icons in settings

### ⚠️ Known Issues

- `--icon-tint`: the macOS Dock icon is not tinted, and the Windows taskbar may show one icon for all instances (the tray icon is tinted)

## YAYC v2.2.0 (2026.11) -- Cedric

### ✨ New Features

- Like, dislike or remove the rating of a video from the context menu
- Link to your YouTube activity on Google in settings (Accounts > YouTube)
- External commands can be run manually on a video URL
- Volume control moved to a dropdown with a vertical slider and scale marks

### 🐞 Bug fixes

- Fixed external commands dialog layout
- Fixed appimage builds 

## YAYC v2.1.0 (2026.11) -- Maxwell

### 🐞 Bug fixes

- Improved situation with videos stopping due to incorrect tokens
- Added tooltip explaining external commands
- Fixed last destinations getting clamped at restart

## YAYC v2.0.0 (2026.11) -- Doujuan

### ✨ New Features

- Autoupdate
- Use Qt 6.12.0 with updated QtWebEngine

### 🐞 Bug fixes

- Fixed login on youtube failing
- Fixed pinning of miniatures
- Fixed frame blanking when out of background

## YAYC v1.9.1 (2026.08)

### 🐞 Bug fixes

- Fixed windows installer icon

## YAYC v1.9.0 (2026.07) -- Coalball

### ✨ New Features

- Added internationalization (UI translated in multiple languages)
- Redesigned settings menu
- Added ability to pin a playing miniature so that it will continue playing, also in background or minimized.

### 🐞 Bug fixes

- Ad AutoSkip fixed on Windows and Mac (requires patched Qt, that is included in the releases)
- Several stability improvements
- Move to now works for categories as well

### ⚠️ Known Issues

- Same as for v1.7(-> 1.4)

## YAYC v1.8.0 (2026.04) -- Spookie

### ✨ New Features

- Added support for adding youtu.be links (as opposed to only youtube.com)
- Improvements to the Web View context menu

### 🐞 Bug fixes

- Several stability improvements
- Multiple fixes to the filesystem model, and the treeviews, which should now hopefully stop glitching
  or do so much less.

### ⚠️ Known Issues

- Same as for v1.7

## YAYC v1.7.0 (2026.03) -- Maxie

### ✨ New Features

- Auto-skip ads option
- Multiple last destinations for moving bookmarks, with option to preload last destinations.
- Possibility to run external commands on arbitrary video links without needing to bookmark them first

### 🐞 Bug fixes

- Several stability improvements

### ⚠️ Known Issues

- Same as for v1.6

## YAYC v1.6.0 (2026.03) -- Winston

### ✨ New Features

- Categories can now be created inside other categories

### 🐞 Bug fixes

- Using proper QtWebEngine build on Linux, that works with YouTube lives
- Fixed issues with bookmarks/categories (creating/moving)

### ⚠️ Known Issues

- Same as for v1.5

## YAYC v1.5.0 (2026.03) -- Skye (R.I.P.)

### ✨ New Features

- Tray icon now changes when a video is playing or the app is sleeping
- Arrow keys now work also when the player isn't in focus

### 🐞 Bug fixes

- Fixed (or rather mitigated) a couple of QtWebEngine issues by upgrading to Qt 6.11.0rc from 6.10.1
- Fixed sync between toolbar + button and TreeView

### ⚠️ Known Issues

- Same as for v1.4
- Easylist support dropped

## YAYC v1.4.0 (2026.02) -- Paquito

### ✨ New Features

- Ported to Qt6 (uses Qt 6.10)
- Added context menu option to move a video where the last one was moved
- Added a home button to load youtube home
- Added a toggle button to remove youtube category bar on the main page
- Added a toggle button to switch PIP on/off
- Added a menu to change the video quality
- Added a slider to configure the number of columns in youtube home's miniature grid
- Run external command now runs also for categories, recursively

### 🐞 Bug fixes

- Fixed QtQuickControls1 TreeView glitches by porting YAYC to Qt6
- Fixed scrollbar gliching on/after searching/filtering
- Changing the youtube page scaling will now correctly show the new scale in an ephemeral overlay
- Ctrl+Q fixed for Windows
- Fixed settings clearance through the UI dialog
- Fixed Light/Dark theme
- Fixed command line options
- Fixed macOS support
- Fixed moving or deleting videos or categories
- Various internal fixes

### ⚠️ Known Issues

- Drag and drop is currently not able to pan the TreeView or to automatically expand categories.
- Building YAYC from sources using Qt6 binaries from the Qt online installer will cause YAYC to
  miss extra codecs.  This will cause some videos, specifically live streams, to not play.

## YAYC v1.3.0 (2024.06) -- Limes

### ✨ New Features

- Added button to disable/enable custom JS javascript
- Yayc can be configured to switch homepage to about:blank when in bg to save CPU

### 🐞 Bug fixes

- Fixed handling presses to the window X button
- Various internal fixes
- Fixed a bug causing doubled startup time
- Fixed bookmark sorting by date

## YAYC v1.2.0 (2023.08) -- Chase

### ✨ New Features

- Browsing history support.
- Search support -- both in history and bookmarks.
- Some video controls now wrapped: playback speed, play/pause, audio volume, and
  the toggle for the Guide pane.
- Menu item to delete storage data for a video, if present.
- Add video button in toolbar now also provides access to context menu for the video, if added.
- The scrollbar on Bookmarks and History views is now touch friendly and works on tablets and without a physical keyboard attached.
- various minor UI improvements, including a splash screen to hide possibly long loading time.

### 🐞 Bug fixes

- Videos added via context menu on links now correctly fetch video titles without
  the need for updating the tooltip first
- Last opened video now saved/restored keeping track of progress
- Progress of shorts videos now also tracked


## YAYC v1.1.0 (2023.06) -- Luna

### ✨ New Features

- License upgrade: now CC-BY-NC-SA
- Easylist support
- Option to define custom javascript to be ran at every page load
- Option to enable/disable dark theme (bright theme not really maintained at the present, though)
- Switched to dense UI theme
- Support to launch video URLs in external applications
- Star button now also in the main toolbar

### 🐞 Bug fixes

- Fixed directory selection on Windows
- Last opened video now saved/restored keeping track of progress


## YAYC v1.0.0 (2023.03) -- Neo

### ✨ New Features

- Bookmark support
- Video progress support
- Star/Unstar bookmark support
- Categories/subcategories support
- Viewed status support
- Google profile support (enabling also to comment with own account)

### ⚠️ Known Issues

- Currently the used QtQuick.Controls1 TreeView appear to be fairly buggy, and might glitch easily.
  More specifically, categories into which a video has been recently moved might show only that video.
  Sometimes icons also mix up in categories, showing them as videos.
  The plan is to either use the new QtQuick.Controls2 TreeView, if that proves to work OK in particular with partial model updates, or to copy the currently used one into a separate plugin, and try to fix it.
- View history, that is recorded if a directory for it has been provided, is currently not exposed to the UI.  
- Drag and drop is currently not able to pan the TreeView or to automatically expand categories.
- Adding a video through the context menu -> Add video button currently only captures the correct video title if the related tooltip has been shown.
- Ctrl+q shortcut not working on Windows
