<p align="center"><img src="Resources/IconArtwork/pre-tahoe%20App%20Icons/App%20Icon%20Exports/App%20Icon-macOS-Default-256%401x.png" width="128" alt="TakeTwo"></p>
<h1 align="center">TakeTwo</h1>
<p align="center">
<img src="https://img.shields.io/badge/status-0.1.0_beta-orange" alt="Beta">
<img src="https://img.shields.io/badge/platform-macOS-blue" alt="macOS">
<img src="https://img.shields.io/badge/sandbox-enabled-green" alt="Sandbox enabled">
<a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT"></a>
</p>

A simple photo-transfer app for vintage Apple QuickTake cameras. Connect a camera, load its photos, view them, and save copies to a folder or Apple Photos. The transfer tray is a staging area, not a photo-library replacement.

**Beta status:** QuickTake 150 transfers and camera controls have been exercised on macOS 27.2.1 with an Entrega U1-D8 and the original Apple M0197 cable. Public notarized releases are pending the paired driver release and final distribution validation. QuickTake 100 protocol support is implemented but not physically verified; QuickTake 200 is not supported.

## Use

1. Install the driver appropriate for your serial adapter. For Entrega U1-D8, use the separate [EntregaDriver](https://github.com/jonbrown21/EntregaDriver) package. TakeTwo uses the macOS serial port; it does not initialize the adapter or install firmware.
2. Choose **Camera → Set Up Camera**, connect the cable, and turn on your QuickTake.
3. Click **Load Photos**. Photos appear under **Imported Photos** as they transfer.
4. Select photos, or leave the selection empty to export all. Use **Save to Folder** or **Export to Photos**. Command-A selects all; Command-click and Shift-click support multiple selection.
5. **Clear Camera** deletes all photos on the camera after confirmation. **Delete This Photo / Delete X Photos** in the photo sidebar removes only staged copies from this Mac.

The Camera view contains camera controls and a preview of the most recently captured picture. It is not a live video feed. Imported Photos contains previews, metadata, and export actions. Previously staged photos remain until you remove them; clearing the camera does not erase staged copies.

The app is sandboxed for both direct distribution and the planned Mac App Store version. Folder export uses a user-selected destination; Photos export requests permission. No cloud service or account is required.

## Build

Clone the driver source beside this repository as `EntregaDriver`; it currently supplies shared transport interfaces and the bundled libusb dependency. No driver installation is necessary merely to build the app.

```sh
git clone https://github.com/jonbrown21/EntregaDriver.git
git clone https://github.com/jonbrown21/TakeTwo.git
cd EntregaDriver && bash Tools/build_libusb_universal.sh
cd ../TakeTwo
xcodebuild -project QuickTakePOC.xcodeproj -scheme QuickTake \
  -configuration Release build
```

Use Xcode with DriverKit/Icon Composer support and configure your signing team. The retained project filename is `QuickTakePOC.xcodeproj`; the product is **TakeTwo.app**. Deployment target is macOS 13, with physical testing on macOS 27.2.1 / Apple Silicon. Intel and older-system runtime compatibility need further testing. Adapter driver compatibility is separate from the app's deployment target.

## Attribution and license

New application code is [MIT licensed](LICENSE). Camera protocol research draws on [JQuickTake](https://github.com/Crazylegstoo/JQuickTake), [Colin Leroy's a2tools](https://github.com/colinleroy/a2tools), and [libgphoto2](https://github.com/gphoto/libgphoto2). Image decoding uses Dave Coffin's dcraw, with its complete source and original terms included. libusb retains LGPL-2.1-or-later licensing. See [third-party notices](THIRD_PARTY.md).

**Use at your own risk.** This is an independent hobbyist project without warranty, not an Apple product. Back up photographs before clearing a camera. App Store submission is planned; this repository does not imply App Store approval.
