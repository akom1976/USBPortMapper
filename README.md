# USB Port Mapper

[![MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE) ![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black) [![1.0](https://img.shields.io/badge/version-1.0-blue)](CHANGELOG.md)

USB Port Mapper is a native macOS app for mapping USB ports on a Hackintosh running OpenCore. It reads IORegistry through IOKit, highlights ports as you connect devices, pairs USB 2 and USB 3 companion ports, and checks the 15-port limit for each controller.

Export a native `USBMap.kext` or a `UTBMap.kext` for USBToolBox. The USB Assistant can also generate a temporary map to explore ports that macOS currently hides.

> **Before changing OpenCore, prepare a bootable USB drive with a working backup of your EFI.** Map generation has been tested locally. A full boot and verification cycle with OpenCore on physical hardware is still pending.

## Requirements

| Component | Requirement |
| --- | --- |
| Operating system | macOS 13 Ventura or later |
| Build tools | Xcode 15 or later, or Command Line Tools with Swift 5.9 or later |
| Permissions | Reading USB information from IORegistry requires no administrator privileges. |

## Build and run

In Xcode, choose **File → Open…** and select `Package.swift` or the project folder. Select the **USBPortMapper** scheme and **My Mac** destination. Press **⌘R** to run or **⌘U** to test.

From Terminal, clone the repository and run the app with Swift Package Manager.

```bash
git clone https://github.com/akom1976/USBPortMapper.git
cd USBPortMapper
swift test
swift run
```

To build an ad hoc signed release bundle, quit the running app and run these commands from the project directory.

```bash
bash Scripts/build_app.sh
open "build/USB Port Mapper.app"
```

If macOS asks for confirmation on first launch, Control-click the app in Finder and choose **Open**.

## Map your USB ports

To try the workflow without an XHCI controller, choose **Mapping → Demo mode**. Right-click a port and select **Simulate USB 2.0 device** or **Simulate USB 3.0 device**. The demo runs separately from hardware discovery.

1. **Detection** shows controller names, PCI IDs, HS and SS port counts, detected USB drivers, and controllers without a native driver. If some sockets are missing, follow the USB Assistant workflow below.
2. **Live mapping** highlights the active port and shows its address, controller, bus, device, and negotiated speed. Test each socket with a USB 2 device and then a USB 3 device. Test both orientations of USB-C plugs. Newly detected devices enable their ports automatically unless you have already edited the assignment. Use **Pair socket (HS ↔ SS)** and connect both devices in sequence to the same socket.
3. **Types & limit** lets you assign connector types, exclude ports, and review suggested exclusions. A single physical USB 3 socket can use two logical ports, one HS and one SS. Both count toward the limit of 15 per controller.
4. **Export kext** lets you choose the format, bundle name, and SMBIOS matching options. Resolve validation errors, review the included ports, preview or copy `Info.plist`, and export the bundle. You can also copy the entry for OpenCore’s `Kernel → Add` list.

| Physical connector | `UsbConnector` |
| --- | --- |
| USB 2.0 Type-A | 0 |
| USB 3.x Type-A | 3 |
| USB-C with a switch, using the same SS port in both orientations | 9 |
| USB-C without a switch, using different SS ports for each orientation | 10 |
| Internal device, such as onboard Bluetooth | 255 |

Press **⌘S** to save a portable `.usbmap` project as readable JSON. Press **⌘O** to reopen it. The app merges your saved choices with the current scan. Check any ports missing from the current machine before exporting.

## Discover hidden ports with USB Assistant

Open **USB Assistant** in the sidebar. This workflow groups candidate addresses into temporary maps for XHCI controllers with native drivers. The app does not mount your EFI, install files automatically, or restart your computer.

### 1. Start a session

Choose **Start and save the session** and test all visible sockets. Keep your keyboard and mouse connected. A port table may appear in IORegistry even when its source cannot be identified.

Select **Analyze config.plist…** to check known USB entries enabled in the selected file, possible conflicts, USBToolBox load order, and `XhciPortLimit`. Confirm that you selected the configuration used at boot. An enabled entry alone does not establish that a driver loaded.

### 2. Choose addresses to test

The initial range uses the controller’s reported `port-count` and the highest observed address. You can extend it to 255. Gaps identify candidates that may have no physical socket.

The assistant protects occupied ports automatically. Select any other essential ports to keep active. The temporary map fills the remaining slots with candidates, up to 15 ports per controller. Other unprotected ports on the selected controller may disappear for this round. Other native controllers retain their visible ports.

### 3. Prepare the temporary map

Choose **Generate USBMapDummy.kext…** and save the bundle in a working folder. After analyzing your configuration, choose **Prepare config copy…** to create `config-USBMapDummy.plist`. The app leaves the original file untouched. It disables recognized competing maps and `XhciPortLimit` in the copy and adds the exported bundle.

Review renamed kexts, `MinKernel` and `MaxKernel` conditions, ACPI tables, and custom entries. The assistant checks USB settings only. Validate your full OpenCore configuration separately. **Keep the copy private** because it contains the original configuration’s identifiers.

### 4. Restart and test each group

Install the bundle in `EFI/OC/Kexts` and the reviewed copy as `EFI/OC/config.plist`. Restart and reopen the app. Review the results and test the visible sockets again.

The assistant matches temporary `UK` ports to known ports by controller and address. It lists requested addresses that macOS did not publish separately. Choose **Tests completed · go to the next phase** to advance. To repeat a round, cancel it before confirming completion.

### 5. Install and verify the final map

Review companion pairs and connector types, then export the final map. Replace the temporary bundle and update the configuration. Disable old maps, `USBInjectAll`, and `XhciPortLimit`. For `UTBMap`, enable `USBToolBox.kext` before the map. If you change your SMBIOS model, regenerate any map that matches the old model.

After a restart, the assistant checks the unique export marker, PCI controller identity, SMBIOS model when required, port addresses, names, buses, and connector types. If the driver omits a required property, automatic verification may be inconclusive. Repeat the physical socket tests even after a successful check.

### Session recovery

While a session is active, the app saves changes atomically to `~/Library/Application Support/USBPortMapper/Session.json`. This file contains the project, device names, discovery progress, and expected map. **Archive and end session** stops automatic recovery. Save a separate `.usbmap` file for a portable copy.

## Language and resources

The interface supports Italian, English, Spanish, French, German, Portuguese, Russian, Simplified Chinese, and Japanese. It follows macOS by default. Change the language using the globe in the sidebar or **Mapping → Language**. The app remembers your choice.

Translations live in `Sources/USBPortMapper/Resources/<language>.lproj/Localizable.strings`. The original Italian strings serve as lookup keys and fallbacks. To add a language, create its strings file and register its code in `Loc.supportedLanguages` in `Sources/USBMapCore/Localization.swift` and in `CFBundleLocalizations` in `Scripts/build_app.sh`.

The icon shows USB 2 in blue, USB 3 in teal with a green activity highlight, and USB-C in purple. The vector source is `Resources/AppIcon.svg`. The build script copies `Resources/AppIcon.icns` into the release bundle. Development builds use `AppIcon.png`.

## Architecture

| Location | Responsibility |
| --- | --- |
| `Sources/USBMapCore/Models.swift`, `MappingEngine.swift` | Foundation models, scan merging, device events, companion pairing, and exclusion suggestions |
| `Discovery.swift`, `USBInventory.swift` | Discovery rounds, boot checks, driver inventory, and OpenCore configuration analysis |
| `Validator.swift`, `KextGenerator.swift` | Validation, property lists, kext bundles, and OpenCore entries |
| `ProjectStore.swift`, `Localization.swift` | Project storage, migration, demo data, and localization |
| `Sources/USBPortMapper/App/` | SwiftUI entry point, menus, shared application state, and session recovery |
| `Sources/USBPortMapper/Services/` | IOKit scans, hot-plug notifications, and system diagnostics |
| `Sources/USBPortMapper/Views/` | SwiftUI screens, shared controls, and the quick guide |
| `Tests/USBMapCoreTests/` | XCTest coverage of mapping logic, persistence, discovery, and export formats |

### Data flow

`USBHotplugMonitor` receives IOKit notifications and triggers a new scan. `IORegistryScanner` returns controller snapshots. `MappingEngine.merge` combines them with the current `MappingProject`. SwiftUI observes `AppModel` as the project changes. `Validator` checks the map before `KextGenerator` writes it.

### IORegistry hierarchy

```text
XHC@14           <IOPCIDevice>          vendor-id, device-id, class-code (0x0C0330)
└ XHC@14000000   <AppleUSBXHCI…>        Apple driver and controller name
  ├ HS01@…       <AppleUSB20XHCIPort>   port (little-endian data), UsbConnector
  │ └ …          <IOUSBHostDevice>      USB Product Name, USBSpeed
  └ SS01@…       <AppleUSB30XHCIPort>
```

The scanner flags XHCI PCI devices without an attached `AppleUSBXHCI` driver.

### Generated kext

The following excerpt shows one controller personality in `USBMap.kext/Contents/Info.plist`. The highest included address is 17, even though the example includes only two logical ports.

```xml
<key>XHC-iMac19,1</key>
<dict>
  <key>CFBundleIdentifier</key>   <string>com.apple.driver.AppleUSBHostMergeProperties</string>
  <key>IOClass</key>              <string>AppleUSBHostMergeProperties</string>
  <key>IONameMatch</key>          <string>XHC</string>
  <key>IOProviderClass</key>      <string>AppleUSBXHCISPTLP</string>
  <key>model</key>                <string>iMac19,1</string>
  <key>IOProviderMergeProperties</key>
  <dict>
    <key>port-count</key> <data>EQAAAA==</data>          <!-- 17, little-endian -->
    <key>ports</key>
    <dict>
      <key>HS01</key> <dict><key>UsbConnector</key><integer>3</integer><key>port</key><data>AQAAAA==</data></dict>
      <key>SS01</key> <dict><key>UsbConnector</key><integer>3</integer><key>port</key><data>EQAAAA==</data></dict>
    </dict>
  </dict>
</dict>
```

For **UTBMap**, the personality uses `IOClass = USBToolBox`, `IOProviderClass = IOPCIDevice`, and `IOPCIPrimaryMatch` (for example, `0xa36d8086`). The bundle declares a dependency on `com.dhinakg.USBToolBox.kext` in `OSBundleLibraries`.

For a native map named `USBMap.kext`, set `BundlePath` to `USBMap.kext`, leave `ExecutablePath` empty, and set `PlistPath` to `Contents/Info.plist` under `Kernel → Add` in OpenCore.

## License and contributions

USB Port Mapper is available under the [MIT License](LICENSE). Thanks to CorpNewt, USBToolBox, and the OpenCore team. See the [third-party notices](THIRD_PARTY_NOTICES.md), [changelog](CHANGELOG.md), and [contributing guide](CONTRIBUTING.md).
