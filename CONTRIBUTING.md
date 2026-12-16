# Contributing to USB Port Mapper

## Report a problem

Include your macOS and OpenCore versions, USB controller model, steps to reproduce the problem, expected behavior, and actual results. Specify whether you used demo mode or physical hardware.

Keep your EFI, `config.plist`, session files, and full IORegistry dumps private. Remove serial numbers, UUIDs, and device names from screenshots before sharing them.

## Submit a change

Open a pull request describing the change and include the results of `swift test` on macOS. Add a regression test for reproducible bugs. Report demo tests and hardware checks separately.

Write documentation and API reference comments in English. Preserve the Italian localization keys used by the app and add translations to the appropriate language resources.
