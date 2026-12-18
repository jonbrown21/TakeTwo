# GitHub release configuration

Release builds and notarization run in GitHub Actions, using the `release` environment. This does not submit software to the Mac App Store. The separate `build.yml` workflow compiles without credentials and never publishes binaries.

## Repository or release-environment secrets

| Name | Contents |
| --- | --- |
| `APPLE_ID` | Apple account email associated with the app-specific password |
| `APPLE_APP_SPECIFIC_PASSWORD` | App-specific password generated for GitHub notarization |
| `SIGNING_P12_BASE64` | Base64-encoded signing certificate and its private key, exported as a password-protected PKCS#12 file |
| `SIGNING_P12_PASSWORD` | Password protecting that PKCS#12 file |

The signing bundle must include the Developer ID Application identity. Do not put secrets into source files, commit them, or paste them into workflow logs. This workflow does not use `NOTARY_API_KEY`, `NOTARY_KEY_ID`, or `NOTARY_ISSUER_ID`.

## Repository variables

| Name | Value for this project |
| --- | --- |
| `APPLE_TEAM_ID` | `N6M8RXD2XR` |
| `APPLICATION_IDENTITY` | `Developer ID Application: Jonathan Brown (N6M8RXD2XR)` |

The credentials script validates required settings before preparing the runner. Apple authentication is validated by `notarytool store-credentials` on that runner. Success or failure of a mock test is not evidence that real credentials have been accepted by Apple.

## Paired source revision

The release workflow requires `driver_ref`: the exact EntregaDriver commit used for the app's shared build dependency. The source-build workflow pins a known commit independently. TakeTwo does not embed or activate the DriverKit extension; users install their adapter's driver separately.

The release artifact is `TakeTwo-0.1.0-beta.2.dmg`. It contains the sandboxed app and an Applications shortcut.

Signing setup refuses to run outside a GitHub-hosted Actions runner. This prevents accidental access to a maintainer’s local keychains.
