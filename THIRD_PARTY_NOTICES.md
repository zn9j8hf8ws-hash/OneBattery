# Third-Party Protocol References

OneBattery itself is licensed under AGPL-3.0-only.

OneBattery's current compatibility catalog identifies HaloBattery commit
`2251f0534a8e886c9692ead42056059b4f69d8c0` as its upstream protocol source.
HaloBattery is MIT-licensed. Its copyright and license notice must remain with
distributed copies of any adapted portions.

The following projects were also reviewed while validating device IDs, report
lengths and read-only protocol behavior:

- MyFinder Device Battery, `wushuai0802/myfinder-device-battery`,
  AGPL-3.0-only. Its declarative device-family JSON files are copied and
  executed by the Swift family engine. The complete upstream license is
  packaged at `Resources/upstream-licenses/MyFinder-AGPL-3.0.txt`.
- VGN/Pulsar/ATK public protocol notes and repository documentation.
- Vendor HUB traffic descriptions recorded by the upstream maintainers.

The declarative family files retain their per-family source, revision,
evidence and license metadata. Where a family identifies HaloBattery as a
source, the MIT notice is packaged at
`Resources/upstream-licenses/HaloBattery-MIT.txt`.

The Swift adapters in this repository are intentionally limited to read-only
battery queries. They do not include vendor configuration, firmware, pairing,
lighting, DPI-write, reset or mode-switch commands.

BatteryHub (`ferloom/Wireless-Device-Battery-Monitor`, GPL-3.0-or-later) was
reviewed as a behavioral reference for driver-level cooldowns, online-status
probing, asleep/last-known state handling and HID collection caching. No
BatteryHub source files are included in this repository.

This notice records provenance and engineering boundaries. It is not legal
advice. Review all upstream licenses before publicly distributing a combined
work, especially when copying code from an AGPL-licensed repository.
