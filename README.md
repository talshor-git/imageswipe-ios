# ImageSwipe — iPhone app

A native iOS app that lets you clean up your photo library by swiping:

- **Swipe right** → keep
- **Swipe left** → delete (with a 5 second **Undo** window)
- **Photos and videos**: videos play right on the card (autoplay, looped, tap the
  speaker to unmute). The badge in the header filters **All / Photos / Videos**.

This is the "real app" version — unlike a website, it can actually delete photos
from your library, because it uses the Photos framework with your permission.

Ported from [`AviAlima/ImageSwipe`](https://github.com/AviAlima/ImageSwipe) and
rebuilt with the required permission keys, a proper batch-delete flow, and undo.

---

## Install it on your iPhone (free, ~10 minutes)

You don't need a paid Apple Developer account. You need a Mac with Xcode, a USB
cable, and your Apple ID.

### 1. Open the project
Double-click **`ImageSwipe.xcodeproj`**.

### 2. Add your Apple ID to Xcode (once)
Xcode menu → **Settings…** → **Accounts** → **+** → **Apple ID** → sign in.
A "Personal Team" will be created for you.

### 3. Set the signing team
1. In the left sidebar click the **ImageSwipe** project (blue icon).
2. Select the **ImageSwipe** target → **Signing & Capabilities**.
3. Make sure **Automatically manage signing** is checked.
4. **Team**: pick your name (Personal Team).
5. If Xcode complains the bundle identifier is taken, change
   **Bundle Identifier** to something unique, e.g. `com.yourname.imageswipe`.

### 4. Enable Developer Mode on the iPhone
iPhone → **Settings → Privacy & Security → Developer Mode → On**, then restart
the iPhone when asked. (Only needed once.)

### 5. Run it
1. Plug the iPhone into the Mac with the cable and tap **Trust** on the phone.
2. At the top of the Xcode window, pick your iPhone as the run destination.
3. Press **▶ Run** (⌘R).

### 6. Trust the app on the iPhone
First launch will fail with "Untrusted Developer". On the iPhone go to
**Settings → General → VPN & Device Management → Developer App → your Apple ID →
Trust**. Then open the app.

### 7. Use it
The app asks for photo access — tap **Allow Access to All Photos**. Swipe away.

> **Free account limit:** apps signed with a free Apple ID stop working after
> **7 days**. Just plug in and press Run again to renew. A paid Apple Developer
> account ($99/year) makes it last a year and allows TestFlight.

---

## How deletion works

Swipe left and the item is queued for deletion — an **Undo** banner appears at the
bottom of the screen. Five seconds later the queued items are deleted through the
Photos framework (iOS shows its own confirmation), so you always get a short window
to take a delete back. Deleted items stay in the Photos app's **"Recently Deleted"**
album for 30 days, so a mistake is always recoverable.

Tap **Undo** in the banner to bring the last deleted item back, or the ↺ button to
step back to the last item you kept.

## Verified

The swipe → delete → empty-library flow is covered by a UI test that runs on a
simulator and passes:

```
xcodebuild test -project ImageSwipe.xcodeproj -scheme ImageSwipe \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

The test swipes through the whole deck, taps Delete, confirms the iOS dialog,
and asserts the library is really empty afterwards.

---

## Files

- `ImageSwipe/ImageSwipeApp.swift` — app entry point
- `ImageSwipe/ContentView.swift` — the swipe UI
- `ImageSwipe/SwipeModel.swift` — photo loading, decisions, deletion
- `ImageSwipe/Info.plist` — the permission descriptions iOS requires
- `ImageSwipeUITests/ImageSwipeUITests.swift` — end-to-end UI test
- `project.yml` — the XcodeGen spec (regenerate with `xcodegen generate`)

## Requirements

- Xcode 15 or newer
- iOS 17 or newer on the device
