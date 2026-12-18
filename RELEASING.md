# Release workflow

Run the manual GitHub Actions release workflow on a GitHub-hosted macOS runner with an Xcode version that supports the checked-in Icon Composer assets. Production build scripts are included; local research/test scripts are not published.

Configure the repository's `release` environment with:

- `SIGNING_P12_BASE64`: base64-encoded PKCS#12 containing the required Developer ID certificate/private-key identities.
- `SIGNING_P12_PASSWORD`: that PKCS#12 export password.
- `NOTARY_API_KEY`, `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID`: App Store Connect API credentials authorized for notarization.
- Variable `APPLICATION_IDENTITY`: complete Developer ID Application identity name.

For EntregaDriver also configure variable `INSTALLER_IDENTITY`, secrets `DRIVER_PROFILE_BASE64` and `MANAGER_PROFILE_BASE64` containing production profiles, and `STARTUP_IMAGE_BASE64` only after distribution terms are resolved. The driver profile must permit DriverKit, USB transport and serial family for the supported adapter.

For TakeTwo, supply an exact EntregaDriver commit as `driver_ref`. Both repositories must be available before building. The source dependency is checked out beside TakeTwo.

The workflow creates a **draft prerelease**, not an automatically published installer. Review hardware acceptance and distribution status before publishing the paired release. Generated products are attached to releases rather than committed to Git. Signing material is kept in a temporary keychain and removed when the job finishes.

For local notarization, use `Tools/notarize.py ARTIFACT --keychain PATH --profile PROFILE` with a previously configured notarytool profile. A Developer ID certificate alone does not authenticate a notarization submission.
