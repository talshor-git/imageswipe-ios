# AGENTS.md

ImageSwipe — iPhone app. Native SwiftUI port of `AviAlima/ImageSwipe`.
Uses the Photos framework: real permission prompt, real batch deletion.

## Layout
- `ImageSwipe/ImageSwipeApp.swift` — `@main` entry point
- `ImageSwipe/ContentView.swift` — all screens (deck, summary, done, states)
- `ImageSwipe/SwipeModel.swift` — state + logic (auth, loading, decisions, delete)
- `ImageSwipe/Info.plist` — required `NSPhotoLibraryUsageDescription` keys
- `project.yml` — XcodeGen spec; the `.xcodeproj` is generated from it

## Commands
- Regenerate the project: `xcodegen generate`
- Build (no signing): `xcodebuild -project ImageSwipe.xcodeproj -scheme ImageSwipe -sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`
- Run the UI test: `xcodebuild test -project ImageSwipe.xcodeproj -scheme ImageSwipe -destination 'platform=iOS Simulator,name=iPhone 17'`

## Conventions
- iOS 17+, Swift 5 language mode.
- English UI, mobile-first.
- Deletion is always batched at the end so every decision is undoable.
- Never delete without the user confirming on the summary screen.
- Keep the permission strings in Info.plist accurate — a missing key crashes the app.

## After every change, always
- commit and `git push origin main`.
- Commit messages: concise, describing the change.
