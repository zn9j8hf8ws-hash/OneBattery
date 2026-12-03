# Changelog

All notable changes to OneBattery are documented in this file.

## [1.2.0] - 2026-12-03

### Added

- Logitech HID++ 2.0 support for compatible receivers, mice and headsets.
- HyperX Cloud II, Cloud III and Cloud II Core wireless headset protocols.
- 37 declarative protocol families containing 158 device/interface records.
- Additional VGN, AULA and CHERRY protocol coverage.
- Multi-device handling for Logitech receivers.
- Protocol pack schema 2 validation for device evidence and unverified items.

### Changed

- Refined the menu panel and Settings behavior.
- Device details now prioritize remaining-time estimates and hide redundant
  cooldown and last-reading labels.
- Switched device indicators from percentage text to mouse and keyboard icons.
- Settings closes when clicking outside the panel.
- Removed the unused audio controls.
- Local installation now replaces the existing app bundle without keeping an
  old version.

### Distribution

- Universal macOS 14+ build for Apple silicon and Intel Macs.
- Ad-hoc signed but not notarized by Apple.
- Added the OneBattery app icon at all required macOS icon sizes.

## [1.1.1] - 2026-12-03

### Added

- Menu bar battery percentage.
- Device state, history, Settings and desktop widget improvements.
- Portable widget snapshot access for local builds.
- GitHub release packaging and app icon support.

### Fixed

- Stale local app bundles are replaced during installation.
- Device sleep, offline and last-known states are distinguished more clearly.

[1.2.0]: https://github.com/zn9j8hf8ws-hash/OneBattery/releases/tag/v1.2.0
[1.1.1]: https://github.com/zn9j8hf8ws-hash/OneBattery/releases/tag/v1.1.1
