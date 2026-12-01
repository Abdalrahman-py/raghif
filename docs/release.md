# Release and Play Store runbook

Everything needed to cut an Android release and get it into Google Play. The
app is `com.raghif.raghif`; the backend it talks to is the live Supabase
project.

## Who needs what

| Who | Needs | Never needs |
|---|---|---|
| Whoever builds (you, CI) | `release.jks` + its two passwords | — |
| Whoever owns the Play Console account | the **`.aab` file** and the listing text | the keystore or its passwords |

With Play App Signing — which every new app enrolls in on the first upload —
Google holds the key that actually signs the app on phones. Our keystore
becomes the *upload key*: it proves the AAB came from us, and Play re-signs
what it distributes. So handing the Play Console owner the AAB is complete
for publishing. The keystore only matters to whoever runs
`flutter build appbundle`.

## The production key

| | |
|---|---|
| Keystore | `flutter/android/app/release.jks` (gitignored) |
| Alias | `raghif` |
| Certificate | `CN=Raghif, OU=Mobile, O=Raghif, L=Ramallah, ST=Palestine, C=PS` |
| Key | RSA 2048, SHA384withRSA |
| Valid | 2026-09-03 → 2054-01-19 |
| SHA-256 | `8C:87:10:CD:D7:B1:90:FC:C0:06:D6:4F:A0:25:D9:B1:92:DD:8B:9A:4A:FE:5E:BE:BC:C2:2C:9F:F2:B0:96:47` |
| Public certificate | `flutter/android/upload_certificate.pem` (safe to share; it is public data) |

Only the `.jks` and the passwords are secret. The SHA-256 and the `.pem` are
the public half and can be sent over any channel; Play shows the same
fingerprint back under **App signing** once the first AAB is uploaded, which
is how you confirm both sides hold the same key.

### Where the passwords live

1. `flutter/android/key.properties` — plain text, gitignored:
   `storePassword`, `keyPassword`, `keyAlias`, `storeFile`.
2. GitHub repo secrets `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_PASSWORD`,
   `KEY_ALIAS`. GitHub never shows a secret again after it is set; it can only
   be overwritten. So if the local file is lost, CI still builds, but nobody
   can read the password back out of GitHub.

A password cannot be derived from the SHA-256 fingerprint — the fingerprint is
the public certificate, the password is what encrypts the private key inside
the `.jks`. If it is forgotten and `key.properties` is gone, the keystore is
unusable.

### Backup (do this once, offline)

```bash
cd flutter/android
tar czf /tmp/raghif-signing.tar.gz app/release.jks key.properties
gpg -c --cipher-algo AES256 /tmp/raghif-signing.tar.gz   # asks for a passphrase
rm /tmp/raghif-signing.tar.gz
```

Store `raghif-signing.tar.gz.gpg` in a password manager or an encrypted
cloud folder, plus the passphrase in a different place. Losing it is
recoverable while Play App Signing is on (Play Console → App signing →
**Request upload key reset**), but that is a support round-trip you do not
want on a launch day.

Local hygiene: `chmod 600 app/release.jks key.properties`.

## Cutting a release

1. Bump the version in `flutter/pubspec.yaml`: `1.0.0+2` → `1.0.1+3`. The part
   after `+` is the `versionCode`, and Play rejects an upload that reuses one.
2. Merge to `master`. `release.yml` builds the APK and the AAB with
   `--obfuscate`, writes the real `.env` from repo variables, signs with the
   production keystore, fails if the APK came out debug-signed, and replaces
   the rolling **latest** release with:
   - `app-release.apk` (arm64, for sideloading),
   - `app-release.aab` (the Play upload),
   - `dart-symbols.zip` (deobfuscates stack traces; keep it for the life of
     the release).
3. Actions → **Upload to Play** → *Run workflow*: pick the track
   (`internal`, `alpha`, `beta`, `production`) and the status. It downloads
   the AAB from the `latest` release, refuses to continue if it is signed with
   anything other than the fingerprint above, and uploads it.
4. Testers on the internal track install from the opt-in link. Promote with
   the same workflow on a higher track once it looks right.

## First-time Play Console setup (owner of the account)

1. Play Console → **Create app**: name `رغيف - دور الخبز`, Arabic (ar),
   App, Free. Declarations (ads, content rating, target audience, Data
   safety) come from `docs/store/play-console-answers.md`.
2. **Upload the first AAB by hand** (Release → Testing → Internal testing →
   Create release). The API cannot create the app record; from the second
   upload on, the workflow handles it.
3. Accept **Play App Signing** in that same dialog. Google generates the app
   signing key; our certificate is registered as the upload key. Check the
   SHA-256 Play shows matches the table above.
4. Main store listing: paste from `docs/store/listing.md`.
5. App access: add the two reviewer accounts (a verified buyer, an owner whose
   bakery is open with stock).
6. Screenshots + feature graphic: shot list in `docs/store/listing.md`.
7. Personal developer accounts need a closed test with **12 testers opted in
   for 14 continuous days** before production access can be requested. Start
   it early; it is the longest wait in the whole process.
8. Optional automation: Setup → API access → create a service account, grant
   *Release to testing tracks* (and *Release to production* when needed),
   download the JSON key, then
   `gh secret set PLAY_SERVICE_ACCOUNT_JSON < key.json`.

If Play asks for an **upload key certificate** rather than capturing it from
the first upload, upload `flutter/android/upload_certificate.pem` (or the
`.der`).

## Still blocking a production release

- **Payments are simulated.** `provider = 'simulated'`, the wallet code is the
  fixed `1234`, and `Strings.walletPaymentBody` still says it is a test. Land
  the real Jawwal Pay integration, or ship v1 cash-only with the wallet option
  hidden, before submitting.
- **No refund path.** The terms promise a wallet refund when the bakery cannot
  hand over; `payments.status` only allows `'paid'`.
- **Number verification copy.** The policy says our team verifies manually;
  the app's screen still says a code will be sent.
- **Store assets** — no screenshots, 512×512 icon or 1024×500 feature graphic
  in the repo yet.
- **Migration `20261201120000_delete_my_account`** must be applied to the live
  project (payment records survive, detached).
- **iOS**, for later: `lib/firebase_options.dart` has no iOS options yet, so
  pushes do not work on TestFlight builds.

## Troubleshooting

| Symptom | Cause |
|---|---|
| `Version code N has already been used` | bump the `+N` in `pubspec.yaml` |
| `APK is signed with the debug key` in CI | `key.properties` was not written; the `Set up release signing` step failed |
| "You uploaded an APK or App Bundle signed with a key that is not the expected upload key" | the AAB was built on a machine with a different `release.jks`, or the upload key was reset in Play |
| Play rejects the AAB for a permission or SDK-level reason | check `targetSdk` (36 required for new apps and updates) |
| Crash reports are unreadable gibberish | run `flutter symbolize -i trace.txt -d dart-symbols.zip` from that release |
