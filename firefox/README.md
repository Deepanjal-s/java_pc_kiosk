# Firefox on Ubuntu

Only Firefox **ESR** (153 or newer) works. Normal Firefox refuses the extension, because Mozilla has not signed it.

1. `firefox/build.sh` makes `firefox/out/kiosk.xpi` from `browser-extension/`.
2. As root, copy it to `/etc/firefox/policies/kiosk.xpi` (readable for everybody; the snap can read only `/etc/firefox`).
3. As root, copy `firefox/policies.json` to `/etc/firefox/policies/policies.json` and fill in
   `@XPI@` (the full path, such as `/etc/firefox/policies/kiosk.xpi`, without `file://`) and `@TOKEN@` (the pairing token of the kiosk).
4. Set `MOZ_ALLOW_DOWNGRADE=1` for all users if a newer Firefox was used on the PC. Otherwise ESR does not open the old profile.

For a new extension file, raise the version in `browser-extension/manifest.json`. Firefox takes it at its next start.

Test: `FIREFOX_ESR=/folder/of/unpacked/firefox node --test src/test/browser-extension/firefox.test.mjs`.
The kiosk must not run on that computer, the test uses its port.
