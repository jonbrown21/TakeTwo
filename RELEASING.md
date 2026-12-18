# Releasing TakeTwo

Signed builds and notarization run in GitHub Actions. Configure the secrets and variables listed in [Release configuration](RELEASE_CONFIGURATION.md). Authentication uses an Apple account email and an app-specific password; no App Store Connect API key is required. This workflow distributes outside the Mac App Store.

Run the manual release workflow after the public-source build passes. The workflow builds a universal DMG, signs it with Developer ID, submits it to Apple notarization, and requires Accepted status. It then staples and verifies the ticket and checks Gatekeeper before uploading the artifact and its SHA-256 checksum.

The workflow stages assets in a draft, then publishes the verified release automatically. The title and version identify it as beta software. It is marked Latest in GitHub so it appears beneath Releases on the repository homepage. A draft or failed notarization is not a downloadable public release. Products belong in release assets, not Git source history.

Signing identities live in encrypted Actions secrets and are imported into a temporary keychain on the GitHub runner. The workflow removes that temporary signing material on completion. Do not put credentials in source or logs.

Supply an exact EntregaDriver commit as `driver_ref`; it supplies shared build dependencies and does not install the driver.
