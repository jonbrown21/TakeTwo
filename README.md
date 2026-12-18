<p align="center"><img src="Resources/IconArtwork/pre-tahoe%20App%20Icons/App%20Icon%20Exports/App%20Icon-macOS-Default-256%401x.png" width="128" alt="TakeTwo"></p>
<h1 align="center">TakeTwo</h1>
<p align="center">
<a href="https://github.com/jonbrown21/TakeTwo/releases/download/v0.1.0-beta.1/TakeTwo-0.1.0-beta.1.dmg"><img src="https://img.shields.io/badge/Download_TakeTwo_Beta-macOS_DMG-007AFF?style=for-the-badge" alt="Download TakeTwo Beta for macOS"></a><br>
<a href="https://github.com/jonbrown21/TakeTwo/releases/tag/v0.1.0-beta.1">Release notes · 0.1.0 beta 1</a>
</p>
<p align="center">
<a href="https://github.com/jonbrown21/TakeTwo/actions/workflows/build.yml"><img src="https://github.com/jonbrown21/TakeTwo/actions/workflows/build.yml/badge.svg" alt="Build public source"></a>
<img src="https://img.shields.io/badge/status-0.1.0_beta-orange" alt="Beta">
<img src="https://img.shields.io/badge/platform-macOS-blue" alt="macOS">
<img src="https://img.shields.io/badge/sandbox-enabled-green" alt="Sandbox enabled">
<a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT"></a>
</p>

Give your Apple QuickTake a second take. **TakeTwo** brings photos from vintage QuickTake cameras onto your Mac, where you can view them, save them to a folder, or send them to Apple Photos.

With QuickTake 100 and 150, you can also change camera settings and take a picture from the app. The preview shows your last captured photo; these cameras do not provide a live video feed.

## What you need

- An Apple **QuickTake 100, 150, or 200**. QuickTake 200 support includes connecting, loading photos, previews, metadata, and exporting its original JPEGs. Use the controls on the 200 itself for shooting, settings, and deleting camera photos.
- A Mac running **macOS 13 or later**. Builds target Apple Silicon and Intel; physical testing so far is on Apple Silicon with macOS 27.2.1.
- A compatible camera cable and serial adapter with a working macOS driver.

**Already have an Entrega U1-D8? Good news: there is a companion driver for it.** [EntregaDriver](https://github.com/jonbrown21/EntregaDriver) brings this old USB-to-Mac-serial adapter back as a normal macOS serial port. This combination has transferred QuickTake 150 photos using the original Apple M0197 cable.

**Have another adapter? You can try that too.** TakeTwo connects through macOS serial ports and does not require an Entrega adapter or EntregaDriver. FTDI- and Prolific-based adapters are other paths to try with a driver compatible with your macOS version and the correct QuickTake serial cable. They have not been physically verified with TakeTwo yet. A DB9 adapter does **not** accept the round Mini-DIN-8 Apple cable directly; you need the camera cable wired for that connection. An adapter's connector shape alone does not establish compatibility.

If your adapter already provides a working serial port, no additional driver installation is needed. Otherwise, get the driver for your exact adapter model and macOS version from its manufacturer. EntregaDriver is only for the Entrega U1-D8.

## Download

**[Download TakeTwo 0.1.0 beta 1 — DMG](https://github.com/jonbrown21/TakeTwo/releases/download/v0.1.0-beta.1/TakeTwo-0.1.0-beta.1.dmg).** Open the DMG and drag TakeTwo to Applications. The download is Developer ID signed and notarized by Apple.

This is a beta release; see the compatibility notes above. EntregaDriver’s public installer is still pending, so an Entrega adapter needs an existing working driver installation. Other adapters use their own macOS drivers.

## Get your photos

1. Connect your camera through the serial adapter and turn it on. For QuickTake 200, use its matching serial cable and select playback mode; the 100/150 cable is not interchangeable.
2. Open TakeTwo, select **Camera**, and click **Set Up Camera**.
3. Click **Load Photos**. The pictures appear in **Imported Photos** as they transfer.
4. Select the pictures you want, then choose **Save to Folder** or **Export to Photos**. Leave the selection empty to export everything. Use **Command-A** to select all, **Command-click** to select individual pictures, or **Shift-click** to select a range.

Loading and exporting copy your pictures. For QuickTake 100/150, they stay on the camera until you choose **Clear Camera** and confirm. On QuickTake 200, manage camera deletion using the camera itself. **Clear Camera** erases every photo on the 100/150, not just your selection.

Imported Photos is a temporary working tray, not an album library. Its copies remain between sessions until you remove them. **Delete This Photo** or **Delete X Photos** removes selected staged copies from your Mac; it does not erase photos on the camera or copies you already exported. Clearing the camera likewise leaves staged copies intact.

## Camera controls

Select **Camera** to change supported settings or take a picture. When the camera has room, the center preview shows the most recent picture captured through the app. Use **Load Photos** to bring camera photos into the transfer tray.

Select **Imported Photos** to browse pictures, enlarge them, inspect their metadata, and export them. The app asks permission before adding pictures to Apple Photos, and you choose the destination for folder exports. TakeTwo is sandboxed and requires no account or cloud service.

## Beta testing

QuickTake 150 transfers and controls have been physically exercised on Apple Silicon with macOS 27.2.1. QuickTake 100 and 200 implementations have automated protocol checks but have not been physically tested by this project. The 200 implementation draws on documented working serial clients and preserves the camera's JPEG files without recompression. Intel and older macOS runtime testing remains outstanding.

## Build and contribute

Interested in the source? See [Building TakeTwo](BUILDING.md) for dependencies and compilation, and [release configuration](RELEASE_CONFIGURATION.md) for maintainer signing instructions. These steps are for developers; they are not part of normal app setup.

## Attribution and license

QuickTake 200 support builds on **Ilya Medvedev’s [Reverse Engineering the Apple QuickTake 200 in 2026](https://medvedev.im/articles/2026-06-07/quicktake-200)** and his [QuickTake 200 client](https://github.com/iam-medvedev/quicktake-200), with protocol behavior cross-checked against libgphoto2’s Fuji driver. Thank you for documenting and preserving this hardware.

New application code is [MIT licensed](LICENSE). Camera protocol research draws on [JQuickTake](https://github.com/Crazylegstoo/JQuickTake), [Colin Leroy's a2tools](https://github.com/colinleroy/a2tools), and [libgphoto2](https://github.com/gphoto/libgphoto2). Image decoding uses Dave Coffin's dcraw, with its complete source and original terms included. libusb retains LGPL-2.1-or-later licensing. See [third-party notices](THIRD_PARTY.md).

**Use at your own risk.** This is an independent hobbyist project without warranty, not an Apple product. Back up photographs before clearing a camera.
