# Release (App Store for iOS, GitHub for the Mac)

Projects ships in two ways:

| Platform | Channel | Signing | Tool |
|---|---|---|---|
| iPhone, iPad | App Store (TestFlight first) | Apple Distribution | `scripts/release_ios.sh` |
| Mac | GitHub Releases as a notarized DMG, outside the Mac App Store (like [Stats](https://github.com/exelban/stats)) | Developer ID | `scripts/release_mac.sh` |

Both need a **paid Apple Developer Program membership**. A personal (free) team can neither sign
iCloud, push notifications and distribution builds nor notarize. iCloud sync is therefore a build
setting, `PROJECTS_CLOUD_SYNC` (`Config/Projects.xcconfig`): off by default, so the project keeps
building with a free team, and on in both release scripts.

## One-time setup

### 1. Apple Developer account

1. Join the Apple Developer Program and note the team ID (developer.apple.com › Membership).
2. In `Config/Local.xcconfig` (copied from `Local.xcconfig.example`):
   ```
   DEVELOPMENT_TEAM = <team ID>
   PROJECTS_BUNDLE_ID = <your reverse-DNS identifier>
   PROJECTS_CLOUD_SYNC = YES
   ```
3. Open the project in Xcode, choose the **Projects** scheme and build once for an iPhone and once
   for "My Mac". Automatic signing registers the App ID, the App Groups (`group.<bundle ID>` on
   iOS, `<team ID>.<bundle ID>` on macOS), the iCloud container `iCloud.<bundle ID>` and push
   notifications. Check them in Signing & Capabilities of the targets **Projects** and
   **ProjectsWidgets** (App Groups only).
4. Run the app with sync on both platforms, create a task, then open the
   [CloudKit Console](https://icloud.developer.apple.com) › your container › **Deploy Schema
   Changes to Production**. Without this step, TestFlight, App Store and Developer ID builds cannot
   sync. Repeat it whenever a release adds a new `SchemaV…`.

### 2. Privacy policy and support page

App Store Connect needs both URLs.

- Privacy policy: [`docs/PRIVACY.md`](PRIVACY.md). Fill in the TODO at the top (name, postal
  address, e-mail; the GDPR requires them), then use its GitHub URL or publish `docs/` with GitHub
  Pages (Settings › Pages › Branch `main`, folder `/docs`).
- Support: `https://github.com/<owner>/Projects/issues`.

### 3. App Store Connect (iOS)

1. App Store Connect › Apps › **+** › New App: platform **iOS**, the bundle ID from above, SKU of
   your choice. The name must be unique in the App Store; "Projects" is most likely taken, so
   choose a distinct name (it can differ from the name below the icon, `CFBundleDisplayName`).
2. App Privacy: **Data Not Collected** (matches `PrivacyInfo.xcprivacy`).
3. Export compliance is answered by the Info.plist (`ITSAppUsesNonExemptEncryption = NO`).
4. Age rating questionnaire, category Productivity, privacy policy and support URL. Name,
   subtitle, description and keywords: [`docs/appstore/en-US.md`](appstore/en-US.md).
5. Screenshots, in English and German: `TEST_RUNNER_PROJECTS_SCREENSHOTS=1 xcodebuild test
   -scheme Projects -only-testing:ProjectsUITests/ScreenshotTests -destination '…'`, run on an
   iPhone with a 6.9" display (e.g. iPhone 17 Pro Max) and an iPad with a 13" display
   (iPad Pro 13-inch); App Store Connect scales them for smaller devices.

### 4. Developer ID (Mac)

1. Xcode › Settings › Accounts › your team › Manage Certificates › **+** › *Developer ID
   Application*. (Only the account holder can create it.)
2. Store notarization credentials once in the keychain, with an
   [app-specific password](https://account.apple.com) or an App Store Connect API key:
   ```bash
   xcrun notarytool store-credentials projects-notary \
       --apple-id <Apple ID> --team-id <team ID> --password <app-specific password>
   ```

## Every release

- [ ] CI green (lint, package tests, app + UI tests in English and German, localization check)
- [ ] If the schema changed: new `SchemaV…` + migration stage + test, CloudKit schema deployed
- [ ] Release notes in English and German

### iOS → TestFlight → App Store

```bash
scripts/release_ios.sh 1.0.0 1        # version, build number (must grow with every upload)
```

The build appears in App Store Connect › TestFlight after processing. Test it there (internal
testers need no review), then add it to the version and submit it for review. Alternatively:
Xcode › Product › Archive › Distribute App › App Store Connect.

### Mac → GitHub Release

```bash
NOTARY_PROFILE=projects-notary scripts/release_mac.sh 1.0.0
```

The script archives, exports with Developer ID, checks that the app uses the **production**
CloudKit and push environments, creates `build/release-mac/Projects-1.0.0.dmg`, signs and
notarizes it, staples the ticket and verifies it with Gatekeeper. Upload the DMG and its
`.sha256` file to a new GitHub Release (`gh release create v1.0.0 build/release-mac/*.dmg
build/release-mac/*.sha256`).

If the check reports `com.apple.developer.icloud-container-environment` as missing, add the key
with the value `Production` to `Config/Projects-macOS-Sync.entitlements` (Xcode normally adds it
when exporting with Developer ID).

## Automated releases (GitHub Actions)

[`.github/workflows/release.yml`](../.github/workflows/release.yml) runs when a tag such as
`v1.0.0` is pushed: it builds and notarizes the Mac DMG and attaches it to a **draft** release
(review and publish it on GitHub), and uploads the iOS build to App Store Connect when the
repository variable `UPLOAD_IOS` is `true`.

Repository settings › Secrets and variables › Actions:

| Name | Kind | Value |
|---|---|---|
| `DEVELOPMENT_TEAM` | variable | team ID |
| `PROJECTS_BUNDLE_ID` | variable | bundle ID |
| `UPLOAD_IOS` | variable | `true` to upload iOS builds |
| `DEVELOPER_ID_P12_BASE64` | secret | Developer ID Application certificate with its private key, exported from Keychain Access as .p12: `base64 -i DeveloperID.p12 \| pbcopy` |
| `DEVELOPER_ID_P12_PASSWORD` | secret | password of the .p12 |
| `ASC_KEY_P8` | secret | contents of an App Store Connect API key (Users and Access › Integrations › App Store Connect API, role **Admin**, so Xcode may create profiles and distribution certificates) |
| `ASC_KEY_ID`, `ASC_ISSUER_ID` | secret | key ID and issuer ID of that key |

```bash
git tag v1.0.0 && git push origin v1.0.0
```

## Later

- **Updates on the Mac**: the GitHub build has no automatic updates yet; users download new
  versions from the Releases page. [Sparkle](https://sparkle-project.org) is the standard way to
  add them (an appcast next to the releases, signed with an EdDSA key).
- **Homebrew**: once releases exist, a cask (`brew install --cask projects`) makes installing and
  updating easier, as Stats does.
