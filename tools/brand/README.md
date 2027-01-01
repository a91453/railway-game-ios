# The game's brand

This repository is public and names the game only as **railway game ios**
(owner, 2026-11-15). The released game's name, the save file extension
players' files already carry, the website and the mailbox are kept out of
it:

- the master copy is `branding/game-brand.json` in the private assets
  repository that takes new material (`docs/ASSET_REPOSITORIES.md`;
  `a91453/railway-assets-private` until the switch of decision 842, whose
  copy stays there unchanged);
- CI reads the same JSON from the repository secret `GAME_BRAND_JSON`
  (Settings → Secrets and variables → Actions → Repository secrets).

The committed files carry the neutral brand (`GameBrand.neutral` in
`Sources/GamePresentation/GameBrand.swift`): "Railway Game" / 「鐵道遊戲」,
save extension `railwaygame`, no website, no mailbox. A build with the
neutral brand, a fork's or a pull request's, has no website button and no
3D city preview, and its data credits offer the derived files from "the
developer".

## The file

```json
{
  "english" : "…",
  "chinese" : "…",
  "japanese" : "…",
  "saveExtension" : "…",
  "website" : "www.….com",
  "contactEmail" : "…@….com",
  "androidApplicationId" : "com.example.game",
  "iosBundleId" : "com.example.game"
}
```

`website` is a host name only (no `https://`, no path). Keep
`saveExtension` as it is: it is the extension of every save players have
shared, and changing it stops those files opening in the game.

`androidApplicationId` is optional (decision 2551): the application ID the
Android app is released under. It is two or more parts joined by dots, each
a lowercase letter followed by lowercase letters, digits or `_`. Without it
the build keeps the neutral `io.github.a91453.railwaygame`. Google Play never
lets an app change it after the first upload, so it must stay the same from
then on. It is never written into `GameBrand.json`, which the iOS app carries.

`iosBundleId` is optional (decision 2555): the bundle ID the iOS app is
released under. It is two or more parts joined by dots, each a letter
followed by letters, digits or `-`. Without it every iOS identifier stays
the neutral one. With it, these follow from it:

| Identifier | Value |
| --- | --- |
| the app | `<iosBundleId>` |
| the map pack downloader extension | `<iosBundleId>.MapPackDownloader` |
| the UI tests | `<iosBundleId>UITests` |
| App Group | `group.<iosBundleId>` |
| iCloud container | `iCloud.<iosBundleId>` |
| save type | `<iosBundleId>.save` |

Before the first release with it, the owner registers the two App IDs, the
App Group and the iCloud container, makes the app in App Store Connect and
sets `ASC_APP_ID` to that app's. To iOS and App Store Connect another bundle
ID is another app: it does not update the one testers have, and that one's
saves and purchases stay with it. It is never written into `GameBrand.json`.

## Where it is put in

`apply_brand.py` writes it into the working copy, never into a commit:
`RailwayGameApp/Resources/GameBrand.json` (what the app reads), the en,
zh-Hant and ja `InfoPlist.strings` (the Home Screen name, the save type's
name), `RailwayGameApp/Info.plist` (the save type's name and extension),
`Android/app/src/main/res/values*/strings.xml` (`app_name`, decision 1811)
and, when the brand has `androidApplicationId`, the `applicationId` in
`Android/app/build.gradle.kts` (decision 2551; the `namespace` stays).
When the brand has `iosBundleId`, the identifiers above go into
`RailwayGameApp/project.yml`, the Xcode project, both `.entitlements` files
and `RailwayGameApp/Info.plist` (decision 2555); the app reads them from its
own bundle when it runs.
`GameBrandTests` and Android `ClosedBetaPreflightTest` fail if any of them
is committed with a brand in it.

- `testflight.yml`: the preflight job checks the secret, the release job
  applies it before the archive. A release with no secret fails.
- `android-release-aab.yml`: runs unit tests on the neutral checkout, then
  applies `GAME_BRAND_JSON` before `bundleRelease` (required when
  `require_signing` is enabled; optional for unsigned checks). It restores the
  Gradle cache but never saves it: pull requests could read the brand there.
- `website-screenshots.yml`: applies it when the secret is set, without
  `iosBundleId` (`--skip-ios-bundle-id`): its result bundles are public
  artifacts.
- `ios-build.yml`, the full lane and `release-archive.yml` build the
  neutral game; `SettingsUITests`' city preview test skips there.
- `tools/procedural-city/build_city_view.sh` puts the names into the built
  3D city page from the newest assets checkout beside this one
  (`../railway-assets-private-N/`, else `../railway-assets-private/`,
  `branding/game-brand.json`), or `GAME_BRAND_FILE`.

On the Mac, before building in Xcode with the released name:

```sh
python3 -I tools/brand/apply_brand.py ../railway-assets-private/branding/game-brand.json
# … build …
git checkout -- RailwayGameApp/Resources/GameBrand.json \
  RailwayGameApp/Resources/en.lproj/InfoPlist.strings \
  RailwayGameApp/Resources/zh-Hant.lproj/InfoPlist.strings \
  RailwayGameApp/Resources/ja.lproj/InfoPlist.strings RailwayGameApp/Info.plist \
  RailwayGameApp/project.yml \
  RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj \
  RailwayGameApp/App/RailwayGame.entitlements \
  RailwayGameApp/MapPackDownloader/MapPackDownloader.entitlements \
  Android/app/src/main/res/values/strings.xml \
  Android/app/src/main/res/values-zh-rTW/strings.xml \
  Android/app/src/main/res/values-ja/strings.xml \
  Android/app/build.gradle.kts
```

`japanese` is optional (decision 1034): without it the Japanese Home
Screen and save type show the English name.

Each value is masked in the Actions logs (`--github-mask`). Git history from
before 2026-11-15 still has the name; it is not rewritten.
