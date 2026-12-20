# Keep the NativeColumns signing identity stable on each Mac

A stable signing identity preserves Accessibility permission across updates. Each Mac generates its own local development identity. Two certificates with the same name have different fingerprints. If you copy a signed app to another Mac, the destination Mac sees a different identity.

Share the source code between Macs. Build the app on each Mac.

## First installation or migration from ad hoc signing

You need macOS 14 or later, Swift 6.2 or later, and an unlocked login keychain.

Open Terminal at the repository root. Use your usual account without `sudo`.

```sh
swift --version
xcode-select -p
Scripts/setup-signing.sh
```

1. If macOS asks you to trust the certificate, check that its name is **NativeColumns Development**. Check that its SHA-256 fingerprint matches the one the script prints. Then approve the request in the system dialog.
2. Use the first command below to check that a valid identity has that name. If you run the setup script again, it reuses the existing identity.
3. Run the remaining commands to build and check the app bundle.

```sh
security find-identity -v -p codesigning | grep -F '"NativeColumns Development"'
Scripts/package.sh
codesign --verify --strict --verbose=2 .build/NativeColumns.app
codesign -dr - .build/NativeColumns.app
```

The last line must include `identifier "local.nativecolumns.manager"` and `certificate leaf = H"..."`.

**Caution:** If you see only `cdhash`, stop. This copy has an ad hoc signature.

4. If NativeColumns is open, quit it with **⌃⌥Q**. This restores the window positions on the active desktop. Install the app at a fixed path in your home directory.

```sh
mkdir -p "$HOME/Applications"
ditto .build/NativeColumns.app "$HOME/Applications/NativeColumns.app"
codesign --verify --strict "$HOME/Applications/NativeColumns.app"
open "$HOME/Applications/NativeColumns.app"
```

5. Open **System Settings → Privacy & Security → Accessibility**. Enable NativeColumns. If an old entry is active and the icon still shows a triangle, remove only that entry with **−**. Click **+**. Press **⌘⇧G**. Paste `~/Applications/NativeColumns.app`. Add the app again. If macOS asks you to restart the app, restart it.

## Updates

Keep the certificate, its key, and the app identifier. Run `Scripts/package.sh`. Check that the script succeeded. Then repeat step 4.

The script requires exactly one valid identity with the expected name. It checks the app identifier and the signer’s fingerprint. If no identity matches or more than one matches, the script stops.

**Caution:** Do not open the copy in `.build` or sign it again with `codesign --sign -`.

## Check Accessibility across two versions

**Close NativeColumns first.** If an instance is open, `open -W` can wait indefinitely. The installed app bundle runs the query and exits without a permission prompt or changes to the window layout.

Run these commands before and after the update:

```sh
app="$HOME/Applications/NativeColumns.app"
codesign -dr - "$app"
codesign -dv --verbose=4 "$app" 2>&1 | grep '^CDHash='
out=$(mktemp)
open -W --stdout "$out" "$app" --args --check-accessibility
cat "$out"
rm -f "$out"
```

Both versions must return `authorized` with the same `designated` requirement. The `CDHash` can change.

To test two different binaries without changes to the code:

1. Build the first binary with `Scripts/package.sh -Xswiftc -Osize`.
2. Install it. Grant Accessibility permission only to this build.
3. Close the app before you run the commands above.
4. Build the second binary with `Scripts/package.sh`.
5. Install it. Close the app before you repeat the commands.
6. Reopen the app with `open "$HOME/Applications/NativeColumns.app"`.

On December 16, 2026, the first migration from ad hoc signing required authorization on macOS 27.2.1 with Swift 6.4.4. After authorization, both builds returned `authorized` with the same requirement and different `CDHash` values.

## What the script stores

The script generates a 3072-bit RSA key and a self-signed certificate for code signing only. The certificate lasts about ten years. The script uses a private temporary directory outside the project. It removes the exchange files on exit.

The script imports the key into the login keychain as a nonexportable key. It authorizes `/usr/bin/codesign` to use the key. Trust applies only to the user’s code signing policy. The script does not change the system keychain.

**Caution:** Do not share keys, exchange files, or passwords.

This identity is for local development. For public distribution, evaluate Developer ID and notarization. If you replace the certificate after loss, expiration, or a change of Mac, grant Accessibility permission again.

## Troubleshooting

- **Certificate without a valid identity.** Open **Keychain Access → login → My Certificates**. Check that the certificate has a private key and has not expired. If you canceled the trust dialog, check the fingerprint. Change only the code signing trust for that certificate. Do not grant general trust. Run `Scripts/setup-signing.sh` again.
- **Multiple identities.** Before you decide which identity to keep, compare the fingerprints with the requirement of the installed copy. Do not remove the key in use.
- **SwiftUIMacros with Command Line Tools.** If SDK 27 lacks the plug-in and SDK 26.5 is available, the packaging script automatically selects SDK 26.5 with the standalone tools. If SDK 26.5 is unavailable and plug-ins are missing, select a compatible full installation of Xcode.
- **No permission after an update.** Compare the two requirements. Check that you opened the copy in `~/Applications`. Review step 5. You do not need to reset permissions for other apps.

Apple explains how macOS identifies code across versions in [TN3127](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements). [TN2206](https://developer.apple.com/library/archive/technotes/tn2206/_index.html) covers self-signed certificates.

### Tests with standalone tools

With a full installation of Xcode, run `swift test`.

On this Mac, the Command Line Tools included SDK 26.5 and a test plug-in at a path that Swift did not detect. This command ran all 74 tests:

```sh
developer=$(xcode-select -p)
swift test --sdk "$developer/SDKs/MacOSX26.5.sdk" --scratch-path .build/check26 \
    -Xswiftc -plugin-path -Xswiftc "$developer/usr/lib/swift/host/plugins/testing"
```

## Avoid repeated prompts during development

If macOS requests approval for each signature with the keychain unlocked, inspect the dialog during a build you started. Check that it names `/usr/bin/codesign` and the local `NativeColumns Development` key.

**Caution:** Do not grant access to all apps. **Always Allow** lets other calls to `codesign` use the same key, even to sign other binaries.

If you trust this use, select **Always Allow** and approve the request in macOS. Run `Scripts/package.sh` again to check the result.

Authorization applies only to that key in that account’s keychain. A locked keychain or a new identity can require another approval. See [Apple’s guide to keychain access control](https://support.apple.com/es-mx/guide/mac-help/kychn002/mac).
