# Building TakeTwo

Clone the driver source beside this repository as `EntregaDriver`; it currently supplies shared transport interfaces and the bundled libusb dependency. No driver installation is necessary merely to build the app.

```sh
git clone https://github.com/jonbrown21/EntregaDriver.git
git clone https://github.com/jonbrown21/TakeTwo.git
cd EntregaDriver && bash Tools/build_libusb_universal.sh
cd ../TakeTwo
xcodebuild -project QuickTakePOC.xcodeproj -scheme QuickTake \
  -configuration Release CODE_SIGNING_ALLOWED=NO \
  'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO build
```

Use Xcode with Icon Composer support. The command above checks compilation without release credentials; distributable builds are signed through the release workflow. The retained project filename is `QuickTakePOC.xcodeproj`; the product is **TakeTwo.app**. Deployment target is macOS 13, with physical testing on macOS 27.2.1 / Apple Silicon. Intel and older-system runtime compatibility need further testing. Adapter driver compatibility is separate from the app's deployment target.

## GitHub builds and releases

The **Build public source** workflow compiles the public checkout for Apple Silicon and Intel without signing credentials, private startup data, or attached hardware. A successful build confirms compilation, not hardware behavior or notarization.

The separate, manually started **Signed and notarized beta** workflow signs on a GitHub-hosted Mac, submits the package to Apple's notary service using an **app-specific password**, staples the accepted ticket, verifies it with Gatekeeper, and publishes the verified result as a GitHub prerelease. No App Store Connect API key is used. Notarization reports are retained as workflow artifacts, including Apple's rejection details when available. Signing material is removed from the temporary runner keychain when the job ends.

Maintainer setup is documented in [the release configuration](RELEASE_CONFIGURATION.md). An unsigned CI build or locally signed development installer is not a notarized public release.

