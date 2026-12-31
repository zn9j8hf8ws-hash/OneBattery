# OneBattery

OneBattery is a macOS 14+ menu bar app that displays battery levels for supported
HID receivers and accessories exposed by the system Bluetooth battery API.

OneBattery is licensed under `AGPL-3.0-only`. See `LICENSE` and
`THIRD_PARTY_NOTICES.md`.

## Download

Download the latest universal macOS build from
[GitHub Releases](https://github.com/zn9j8hf8ws-hash/OneBattery/releases/latest).

The current release is OneBattery 2.1.0. The universal app bundle
contains both Apple silicon and Intel slices.

The build is signed with an Apple Development certificate with hardened runtime
but is not notarized by Apple. macOS may block the first launch on another Mac.
If that happens, verify the download checksum, then allow the app from
System Settings > Privacy & Security > Open Anyway. Do not bypass the warning
for a file obtained from an untrusted source.

## What's New In 2.1.0

- 设备协议库支持在线更新：设置 → 数据与维护 → 设备协议库点击“检查更新”后，
  后台自动下载、校验签名并安装协议数据，界面显示进度条和当前阶段，完成后立即生效。
- 协议数据每月更新，协议包可携带经过校验的声明式协议家族；校验失败或冲突时保留原协议库。
- 关于页和设置页版本更新至 2.1.0。

## What's New In 2.0.0

- In-app software updates. Open 设置 → 关于 → 软件更新 or right-click the menu
  bar icon and choose 检查更新… to check the latest GitHub Release. The app also
  checks automatically at most once every 7 days and alerts once per new version.
- Download shows real progress, then verifies the SHA-256 checksum from the
  release's `.sha256` asset (or GitHub asset digest), unpacks the zip with
  `ditto`, and checks the bundle identifier (`com.liu.onebattery`), version and
  `codesign --verify --deep --strict` before offering 更新并重启.
- Installing hands off to an independent shell script: it waits for the app to
  quit, backs up the current app bundle, moves the staged app into place,
  re-registers Launch Services and the widget extension, relaunches, and
  restores the previous app if the new one fails to start. If the automatic
  download is unavailable, 选择已安装包… lets you pick a downloaded zip.
- Failed checks and downloads show a clear reason; connectivity failures use
  the fixed message 请检查联网状态环境，目前网络不支持GitHub连接.
- The menu bar icon now has a right-click menu with 检查更新… and 退出 OneBattery.
- The app is signed with a fixed Apple Development certificate (hardened
  runtime) instead of ad-hoc signing; version numbering moves to 2.0.0.

## What's New In 1.2.0

- Added Logitech HID++ 2.0 support for compatible receivers, mice and headsets.
- Added HyperX Cloud II, Cloud III and Cloud II Core wireless headset support.
- Added 37 declarative protocol families containing 158 device/interface
  records, including ASUS ROG, Razer headsets, XIBERIA, Rongyuan, EWEADN,
  Dareu, Ninjutso and other families.
- Added additional VGN, AULA and CHERRY protocol coverage.
- Refined the menu panel and Settings, removed the unused audio controls, and
  improved local installation so the existing app bundle is replaced.
- Fixed a crash that could appear after the app had been running for a while:
  each HID device session is now opened once, its input-report callback is
  registered once per device object, and replies are matched against the
  active request instead of any report that arrives.
- Device cards no longer dim during a query cooldown, so a valid recent
  reading stays at full opacity and only offline or asleep devices are dimmed.
- Remaining-time prediction is more accurate (build 7): discharge trajectories
  are split into five 20% bands with shrinkage toward the overall rate, recent
  sessions carry more weight (90-day half-life), anomalous drops are excluded,
  and a prediction ledger checks past forecasts against what actually happened.
  A new `--backtest` command replays saved history to compare models.

See [`CHANGELOG.md`](CHANGELOG.md) for release history.

## Current Device Support

The current source registry evaluates 18 native Swift protocol definitions and
37 declarative protocol families containing 158 device/interface records, for
176 protocol device/interface records in total. These records are not a claim
that every listed model has been verified on macOS hardware.

The native Swift definitions provide these explicit read-only profiles:

- VGN F1 / `3554:F503`
- MCHOSE K99 V3 / `3837:3033`
- AULA V9Pro+ / `320F:22BA`
- HECATE G3M PRO / `320F:706E`
- VGN Dragonfly3 SE / `391D:1A01`
- Flydigi APEX5 / `37D7:2501`
- DELUX GH8K / M900 Ultra / `3554:FB26`
- WEIKAV NUT75 / `0C45:FEF9`
- Razer 91-byte Feature Report family / `1532:*`
- HyperX Cloud II Wireless / `03F0:0696`, `03F0:018B`
- HyperX Cloud III Wireless / `03F0:05B7`, `03F0:0C9D`, `03F0:0FCC`
- HyperX Cloud II Core Wireless / `03F0:0995`, `03F0:0795`
- Logitech HID++ 2.0 receivers and devices / `046D:*`

The declarative families are executed by a shared Swift protocol engine and
include ASUS ROG, Razer headsets, XIBERIA, Rongyuan receivers, EWEADN, Dareu,
Ninjutso, Logitech G325 and other families.

System Bluetooth accessories with a battery level are also supported through
`pmset -g accps`. The larger `Resources/compatibility.json` file is a catalog and
does not mean every listed reader is implemented in this native app.

Runtime HID support is selected by `Resources/device-pack.json`. A protocol
pack can only add entries for adapters compiled into the app; it cannot carry
arbitrary commands or executable code.

Declarative family files live in `Resources/declarative-families/`. They support
read-only Output, Feature, FeatureGet and listen-only exchanges, exact report
shape checks, checksums, online gates, asleep replies and response variants.

Each protocol implementation lives under `Sources/HID/Protocols/`. Drivers
control their own query cooldown: MCHOSE GLW waits at least 10 minutes after a
successful read, other drivers wait at least 60 seconds, and failed drivers
back off for 60 seconds. CompX performs its read-only status query before the
battery query and does not send a power request when the receiver reports that
the device is not linked.

HID collections are rebuilt only on device add/remove or system wake. Device
states distinguish live, stale, asleep, offline and unavailable data.

The menu bar can show the lowest live battery percentage beside the battery
icon. It can be disabled in Settings. Low-battery notifications are limited to
once per device in any 24-hour period.

The last successful reading per device is stored for up to seven days at
`~/Library/Application Support/OneBattery/readings-cache.json`, so a sleeping
device still shows its previous value and original measurement time after the
app restarts.

Raw history uses at most one sample per 10 minutes and is kept for seven days.
Valid discharge sessions are summarized separately for up to 180 days. Once
enough sessions exist, the card shows a weighted-median remaining-time estimate;
short sessions, charging periods and invalid readings are excluded.

Protocol pack schema 2 records each device's evidence reference and explicit
unverified items. New remote models must start at verification level C, and a
remote pack cannot promote an existing model's verification level. Matching can
include interface number, location ID, exact product name and report lengths;
two identical match rules are rejected as ambiguous.

Razer support is ported from the protocol facts used by BatteryHub and
OpenRazer. It remains unverified on macOS hardware and only performs the
read-only Razer battery and charging queries.

## Build And Test

Requirements:

- macOS 14 or newer
- Xcode 16 or newer
- XcodeGen

```sh
xcodegen generate
xcodebuild \
  -project OneBattery.xcodeproj \
  -scheme OneBattery \
  -configuration Debug \
  -derivedDataPath build/DerivedData \
  test
```

Useful diagnostic commands:

```sh
APP="build/DerivedData/Build/Products/Debug/OneBattery.app"
"$APP/Contents/MacOS/OneBattery" --replay
```

The app also supports `--once`, `--widget-check`, `--catalog`, `--diag`,
`--device-pack-status`, `--device-pack-update`, and `--update`.

## Protocol Pack Updates

Generate an Ed25519 key pair:

```sh
./scripts/device-pack-tool.sh generate-key build/device-pack-key
```

Configure the public key and HTTPS manifest URL:

```sh
defaults write com.liu.onebattery ob.devicePackFeedURL \
  "https://example.com/onebattery/device-pack-manifest.json"
defaults write com.liu.onebattery ob.devicePackPublicKey \
  "BASE64_ED25519_PUBLIC_KEY"
```

Sign and publish a pack:

```sh
./scripts/device-pack-tool.sh sign \
  build/device-pack-key/device-pack-private-key.txt \
  Resources/device-pack.json \
  "https://example.com/onebattery/device-pack.json" \
  build/device-pack-manifest.json
```

The app verifies the manifest, SHA256 and Ed25519 signature before atomically
installing the pack. A downloaded pack cannot add code, lower its version or
enable an adapter that is not compiled into OneBattery.

To publish manually from this repository, add the Base64 value of
`device-pack-private-key.txt` as the `DEVICE_PACK_PRIVATE_KEY_BASE64` Actions
secret. The workflow `.github/workflows/publish-device-pack.yml` is intentionally
manual: it verifies the project and publishes a `device-pack` prerelease only
when a maintainer starts the `Publish Device Pack` workflow. Point the app at:

```text
https://github.com/OWNER/REPOSITORY/releases/download/device-pack/device-pack-manifest.json
```

Disable `后台自动读取` in Settings for manual-only device access. One initial
read still runs at launch and on reconnect. Opening the menu panel only shows
the cached reading; the Refresh button is the explicit HID query.

The quiet-hours gate is enabled by default from 20:00 through 09:00. During
that interval, launch, reconnect, panel-open, background timers and manual
Refresh do not send battery queries. Cached readings remain visible.

## Data And Privacy

- Local release builds share widget snapshots through the current user's
  Application Support directory.
- Developer ID release builds use the `group.com.liu.onebattery` App Group.
- Widget snapshots are written atomically.
- Diagnostic exports redact Bluetooth addresses and other accessory identifiers.

Diagnostic files still contain device model names and HID metadata. Review them
before sharing outside this Mac.

## Signing And Distribution

Debug builds and GitHub release builds use ad-hoc signing so the project remains
buildable without an Apple Developer account. These builds are not notarized by
Apple.

Release signing requires:

- a paid Apple Developer team with the App Groups capability
- a Developer ID Application certificate
- a `notarytool` keychain profile

Run:

```sh
TEAM_ID="YOUR_TEAM_ID" \
SIGNING_IDENTITY="Developer ID Application: Your Name (YOUR_TEAM_ID)" \
NOTARY_PROFILE="onebattery-notary" \
./scripts/package.sh
```

The script creates a universal Release archive, submits it for notarization,
staples the ticket, and runs Gatekeeper verification.

## Install Locally

For this Mac, the optimized local build uses ad-hoc signing and the current
user's Application Support directory for Widget data:

```sh
./scripts/install-local.sh
```

The script builds `LocalRelease`, verifies HID access and signatures, replaces
`/Applications/OneBattery.app`, clears stale extended attributes, and registers
the Widget again. It does not keep a backup of the previous installed app.

Install a specific local build, including an older build for downgrade:

```sh
ONEBATTERY_SOURCE_APP="/path/to/OneBattery.app" ./scripts/install-local.sh
```

Uninstall while keeping settings, history and caches:

```sh
./scripts/uninstall-local.sh
```

Uninstall and delete all local OneBattery data:

```sh
./scripts/uninstall-local.sh --purge
```
