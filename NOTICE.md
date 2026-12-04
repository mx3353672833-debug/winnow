# NOTICE

This project is a fork. Almost all of it is other people's MIT-licensed work.

## Upstream

**winnow** — https://github.com/alimuqeem/winnow
Copyright (c) 2026 Ali Muqeem · MIT (see `LICENSE`)

Used as the base for: PhotoKit access and authorisation, the Photos library
browsing tree, iCloud on-demand download, batch deletion to *Recently Deleted*,
the persisting pending-deletion bin (undo), the SQLite analysis/review cache,
the duplicate/similarity scan, video compression, and the surrounding app.

## Added in this fork

The **quick-cull** feature: sequential, keyboard-only clean-up of one album
(one photo at a time, mark → advance → undo, commit in one batch), which the
upstream review flow does not offer — it only surfaces groups of similar photos.

Files added:

- `Sources/WinnowCore/QuickCullSession.swift` — order, cursor, marks, undo stack
- `Sources/WinnowCore/QuickCullKeyMap.swift` — key table (pure, unit-tested)
- `Sources/Winnow/Model/QuickCullModel.swift` — cull session + prefetch window
- `Sources/Winnow/Views/QuickCullView.swift` — the view
- `Tests/WinnowCoreTests/QuickCullSessionTests.swift`
- `Tests/WinnowCoreTests/QuickCullKeyMapTests.swift`

Files changed (no upstream file was deleted; upstream logic is untouched):

`PhotoLibraryService.swift`, `AnalysisCache.swift`, `AppModel.swift`,
`WinnowApp.swift`, `CollectionView.swift`, `SidebarView.swift`, `SelfTest.swift`,
`project.yml`, `Info.plist`, and `README.md` — which got a fork notice at the
top so the repository's landing page says what this fork adds.

## Ideas borrowed (no code copied)

The sequential-culling interaction — sliding prefetch window, mark-and-advance,
undo stack, resumable position — follows the approach of
[photoCull](https://github.com/JohnW-07/photoCull) (MIT). No source file from
that project is included here.

## Apple

Apple, Photos, iCloud, macOS and App Store are trademarks of Apple Inc. This is
an independent project, not affiliated with or endorsed by Apple, and it is not
an Apple product. It uses Apple's public PhotoKit framework, which requires the
user to grant Photos access; the app reads and deletes only what that permission
covers, on the user's own Mac.

## Before publishing

- Replace `Maler X` in `LICENSE` and `project.yml`.
- Change `bundleIdPrefix` in `project.yml` to a reverse-DNS prefix you own, and
  pick a name that is not confusable with Apple's "Photos".
- Do not commit `local.env` (your Team ID) or any self-test report — the report
  lists your library's album names, counts and dates.
