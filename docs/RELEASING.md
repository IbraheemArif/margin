# Making a release

A release is a signed disk image that Apple has checked. It is made on the maintainer's Mac and not by GitHub, so the certificate never leaves it.

## Once, on that Mac

1. A *Developer ID Application* certificate in the login Keychain.
2. An app-specific password from [account.apple.com](https://account.apple.com), kept in the Keychain under a name of your choice. This asks for it and never shows it:

   ```sh
   xcrun notarytool store-credentials margin
   ```

3. Python 3.11 or newer, for the disk image and the check of the copies.

None of these may ever be in the repository, in an issue or in a setting on GitHub.

## Every time

1. Put the new number in `Resources/Info.plist` (`CFBundleShortVersionString`), and raise `CFBundleVersion` by one.
2. Finish the part of `CHANGELOG.md` about it, with the date: `## [0.9.2] - 2026-12-24`. *About* shows it, because the app can't look for a newer version by itself, and the script stops if there is none.
3. Use the app for a real job: fill in a form, black something out, send the copy, quit, open it again.
4. Commit, push and wait for the checks.
5. Make it:

   ```sh
   SIGNING_IDENTITY="Developer ID Application: …" NOTARY_PROFILE=margin Scripts/release.sh
   ```

   It stops if anything isn't committed, if a test fails, if the app could do more than it should, or if Apple refuses it.

6. Open the disk image on a Mac that has never had the app, and start it from there.
7. Tag the commit, and publish the image with its checksum and the part of the changelog. `Margin.dmg` is the same image without its number: the website's download link always points to the newest one (`releases/latest/download/Margin.dmg`), so it never has to change.

   ```sh
   version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
   git tag -a "v$version" -m "margin. $version" && git push origin "v$version"
   gh release create "v$version" "Margin-$version.dmg" "Margin-$version.dmg.sha256" Margin.dmg --notes-file notes.md
   ```

## If a release is bad

Delete its files from the release but leave the page, and say there what was wrong. If something private was left in copies, say that first, and what people can do about the copies they have already sent.
