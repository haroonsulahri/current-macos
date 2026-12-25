# Current release guide

Current builds for the host architecture. The development installer installs only into the current user’s Applications folder.

## Local verification

Run `./test.sh` and `./build.sh`. For a release, the designated signing Mac also runs `./package.sh --local`. This verifies the nested recovery helper and the expanded installer payload, then emits a ZIP, PKG, detached signatures and SHA-256 checksums under `dist/<version>/`. The app has an ad hoc macOS signature and hardened runtime. The PKG lacks an Apple installer signature in local mode. Gatekeeper may block downloaded copies. Build from source on other development Macs.

The private release key lives outside the project in `~/.config/current-release/signing.key`. Keep a secure offline backup. Never upload it, log its contents or include it in a support report. The repository contains only the Ed25519 public key. Tools/Sign.swift refuses to overwrite an existing key. If the private key is lost, already installed copies must be updated manually to a separately verified build with a new trust anchor.

## Developer ID release

Provision Developer ID Application and Developer ID Installer identities in the release Mac’s keychain. Configure a notarytool keychain profile. Set `CURRENT_SIGN_IDENTITY`, `CURRENT_INSTALLER_IDENTITY` and `CURRENT_NOTARY_PROFILE` to their names. Run `./package.sh --developer-id` only for a release authorized for submission to Apple. This path requires timestamping, accepted notarization, stapling and Gatekeeper assessments. A local development build does not establish that those checks passed.

## Source releases

For a source release, run `./Packaging/quick-start.sh` from a clean checkout of the release commit and verify with `./Tests/install.sh`. Attach the setup ZIP and SHA-256 file to the matching tag. The updater skips source-only releases. Use the following binary workflow only once Developer ID signing and notarization have been verified.

## Verified updates

1. Update the semantic version and bundle build in build.sh, the fixture version in Tools/UpdateTest.swift and changelog. Run the tests, release build and installer verification.
2. From the repository root run the following to verify the signed package and exercise the updater in a temporary directory.

```sh
swiftc Sources/Updates.swift Tools/UpdateTest.swift -o dist/update-test
dist/update-test
```

3. Verify the repository visibility and macOS CI result. Tag the tested commit as `vMAJOR.MINOR.PATCH`. Attach the ZIP for each supported architecture and its corresponding .sig file to the approved release. Attach the installer, installer signature and SHA256SUMS. Use stable releases only for tested packages.
4. Run `dist/update-test --remote` against the release. It tests anonymous fetch, signature verification, installation to a throwaway directory and same-version refusal. It leaves the installed app untouched.

Automatic updates default to off. When enabled, Current checks GitHub at launch if due and then hourly for a 24-hour interval between successful checks. It uses the system curl over HTTPS to read public releases from haroonsulahri/current-macos. The update feed requires a public repository. Only stable v-prefixed tags containing a matching architecture archive and signature are eligible. Forks should change the repository and use a separate signing key before distributing builds. It holds the verified archive in memory until a normal quit. The app verifies its detached signature again, checks the bundle identifier, version, executable, public key and macOS code signature, then swaps directories atomically on a writable volume. A failure before the swap leaves the existing copy in place. After a crash, any pending download must be fetched again. For rollback, quit and reinstall a previously verified local copy manually.
