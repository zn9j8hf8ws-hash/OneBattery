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

### Fixed (2026-12-12, build 5)

- Fixed a crash that could appear after the app had been running for a while.
  HID input-report callbacks were registered again on every refresh and never
  unregistered, so a late report could be delivered to a callback whose buffer
  had already been freed. Each device session is now opened once, the callback
  is registered once per `IOHIDDevice` object, and replies are matched against
  the active request using the report ID, a local request generation and the
  report timestamp. Sessions are torn down cleanly when the device tree
  changes or the app wakes, and a device that is re-enumerated gets a fresh
  session instead of reusing the old one.

### Changed (2026-12-15, build 6)

- Device cards no longer dim while a device is in its query cooldown. A
  cooldown reading is still a valid measurement, so it is now shown at full
  opacity and only the offline and asleep states are dimmed.

### Changed (2026-12-18, build 7) — 剩余电量预测的更加精准

- Discharge sessions now keep a per-percentage trajectory (level + time), so
  the remaining-time estimate can measure each 20% band separately (0-19, 20-39,
  40-59, 60-79, 80-100) instead of assuming one constant rate for the whole
  discharge. Remaining time is summed band by band from the current level down.
- Band rates use shrinkage estimation: a band with few observations is pulled
  toward the device's overall rate, and gains its own voice as the effective
  sample weight grows (prior strength = 20 percentage points).
- Session weights now include a recency factor with a 90-day half-life, so a
  changed battery or usage pattern shows up sooner; older sessions still count
  but with less influence.
- Data quality checks: charging readings are excluded from discharge statistics,
  duplicate timestamps are ignored, and a single-step drop of more than 10
  percentage points within one hour is treated as an anomaly and left out of
  rate calculations. Raw records are kept.
- Prediction ledger (`prediction-ledger.json`): when a device drops into a
  lower band, the app records a prediction of how long it takes to drop the
  next 20%; once the device actually reaches that level the error is recorded
  per band, and a prediction interrupted by charging is marked censored.
- New `--backtest` command replays saved history without looking ahead and
  compares the old whole-session rate against the new band + recency model.
- The estimate also carries internal optimistic/pessimistic bounds derived from
  the spread of past sessions. Neither the bounds nor a confidence label are
  shown on the main panel.
- Existing sessions without a trajectory remain readable and keep working
  through the overall-rate fallback; band data accumulates from new discharge
  cycles onward.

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
