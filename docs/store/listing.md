# Store listings — Raghif (Google Play and App Store)

Paste each field into Play Console → Grow → Store presence → Main store listing.
Arabic (ar) is the default language; add English (en-US) as a translation.
Character limits: name 30, short description 80, full description 4000.

## Before you publish — placeholders

The published pages are already filled with the operator details — **Petabyte**,
Al-Saha, Gaza, Palestine, contact **petabyte.ps@gmail.com** — and
`grep -rn '\[[A-Z_]*\]' docs/store/site` prints nothing. The same values must
stay in step in two places: `docs/store/site/` here and the public
`raghif-legal` repo, which is what GitHub Pages actually serves.

What is still typed by hand, and only into Play Console — never into a page
that gets published:

| Placeholder | What to put | Where |
|---|---|---|
| `[BUYER_PHONE]`, `[BUYER_PIN]` | A working buyer account on the live project, already verified | Play Console → App access |
| `[OWNER_PHONE]`, `[OWNER_PIN]` | A working bakery-owner account, with the bakery open and stocked for the whole review | Play Console → App access |
| `[REVIEWER_VERIFICATION_CODE]` | Nothing — number verification is manual by our team, so give the reviewer an account that is already verified | Play Console |

Also host `site/` at a public URL (not a PDF), and put that URL in
Play Console. It is live at
`https://abdalrahman-py.github.io/raghif-legal/`.

## Must be true in the app before you host the pages

The pages describe the production app. Each line below is a promise in
them that the code does not keep yet (checked 2026-12-01):

- [ ] **Live Jawwal Pay.** Payments are still `provider = 'simulated'`, and
  `Strings.walletPaymentBody` still tells users the payment is a test.
  Change that string in the same release as the integration.
- [ ] **Confirmation flow matches the wording.** The pages say the user
  confirms with Jawwal Pay and Raghif stores no PIN or confirmation code.
  If the code is typed into Raghif, make sure it is only forwarded, never
  logged or stored.
- [x] **Payment records survive account deletion.** Done in
  `20261201120000_delete_my_account` (payments detach, user and booking set
  to null). **Apply that migration to the live project.** Nothing purges
  them after 7 yet; add a scheduled delete.
- [ ] **Refunds.** `payments.status` only allows `'paid'`; there is no
  refund path. Terms promise a full wallet refund when the bakery cannot
  hand over.
- [ ] **Manual number verification matches the app.** The pages say our
  team verifies the number by contacting the user (`admin_set_verification`
  in the admin panel). The app's verify screen still says "we will send a
  code" and `verify_my_wallet` accepts the fixed `1234`. Change that screen
  to "your number will be verified by our team" (or remove it) before
  launch, so the app and the policy agree.
- [ ] **Security data is pruned.** The policy says IP and sign-in attempt
  records are kept only briefly; confirm `auth_rate_limits` and the login
  lock rows are cleaned up.

---

## Arabic (ar) — default

**App name** (≤30)

```
رغيف - دور الخبز
```

**Short description** (≤80)

```
احجز ربطة خبزك من البيت، وانتظر إشعار دورك بدل الوقوف ساعات أمام المخبز.
```

**Full description** (≤4000)

```
رغيف ينظّم توزيع الخبز في المخابز المشاركة: تحجز من البيت، وتصلك رسالة على جوالك عندما يحين دورك، فتذهب وتستلم دون زحام ولا انتظار طويل.

كيف يعمل
• سجّل برقم جوالك واختر رمزًا سريًا من 4 أرقام.
• اختر مخبزًا قريبًا من القائمة، وشاهد إن كان مفتوحًا وفيه خبز متاح.
• احجز ربطتك لليوم بضغطة واحدة.
• ينادي المخبز الحاجزين على دفعات، ويصلك إشعار عندما يحين دورك.
• ادفع عبر جوال باي من التطبيق، أو نقدًا عند الاستلام.
• اعرض رمز الاستلام (QR) في المخبز واستلم ربطتك.

عادل للجميع
• حجز واحد لكل شخص في اليوم، في كل المخابز.
• الكمية اليومية يحددها كل مخبز، ويظهر لك ما بقي منها.
• لا تستطيع الذهاب اليوم؟ أجّل حجزك إلى الغد مرة واحدة دون أن تفقد مكانك.

مصمم للظروف الصعبة
• يعمل على الشبكات الضعيفة ويستهلك بيانات قليلة.
• عند انقطاع الإنترنت يعرض آخر قائمة مخابز ووصل حجز محفوظين على جهازك.
• واجهة عربية بالكامل، بخط واضح وأزرار كبيرة، وتدعم تكبير النص.

لأصحاب المخابز
• شاشة لإدارة الدور: حدد كمية اليوم، وأطلق الدفعات، وامسح رمز الاستلام بالكاميرا للتحقق من الحجز وتسليم الربطة.
• لإضافة مخبزك راسلنا على واتساب من داخل التطبيق.

خصوصيتك
• نجمع فقط ما يلزم لتنظيم الدور: اسمك ورقم جوالك وحجوزاتك.
• لا إعلانات، ولا نبيع بياناتك لأي جهة.
• يمكنك حذف حسابك وبياناته من داخل التطبيق في أي وقت.

الدعم: واتساب ‎+972599060214‎
```

---

## English (en-US)

**App name** (≤30)

```
Raghif: Bread Queue
```

**Short description** (≤80)

```
Book your bread from home and get notified when it's your turn at the bakery.
```

**Full description** (≤4000)

```
Raghif organizes bread distribution at participating bakeries. Book from home, get a notification when your turn comes, then walk in and collect your bread without the crowd or the hours of waiting.

How it works
• Sign up with your mobile number and choose a 4-digit PIN.
• Pick a nearby bakery and see whether it is open and has bread left.
• Book today's bag with one tap.
• The bakery calls people in batches, and you get a notification when it's your turn.
• Pay with Jawwal Pay in the app, or in cash on pickup.
• Show your pickup QR code at the bakery and collect your bag.

Fair for everyone
• One booking per person per day, across all bakeries.
• Each bakery sets its own daily quantity, and you can see how much is left.
• Can't make it today? Postpone your booking to tomorrow, once, without losing it.

Built for hard conditions
• Works on weak networks and uses little mobile data.
• When the connection drops, it shows the last saved bakery list and your booking receipt.
• Fully Arabic interface with clear type, large buttons and support for large text.

For bakery owners
• A queue screen to set today's quantity, release batches, and scan pickup QR codes with the camera to check each booking and hand over the bag.
• To add your bakery, message us on WhatsApp from inside the app.

Your privacy
• We collect only what the queue needs: your name, mobile number and bookings.
• No ads, and we never sell your data.
• You can delete your account and its data from inside the app at any time.

Support: WhatsApp +972599060214
```

---

## Other listing fields

| Field | Value |
|---|---|
| Category | Food & Drink |
| Tags | Food & drink, Utilities |
| Contact email | `petabyte.ps@gmail.com` (required, shown publicly) |
| Contact phone | +972599060214 (optional) |
| Website | optional |
| Privacy policy URL | hosted `site/privacy.html` |
| Account deletion URL (Data safety) | hosted `site/delete-account.html` |
| Target audience | 18+ |
| Contains ads | No |

## Data safety form — answers

Collected and shared, all **encrypted in transit**, user **can request deletion**:

| Data type | Collected | Shared | Purpose | Optional? |
|---|---|---|---|---|
| Personal info → Name | Yes | No* | App functionality, account management | Required |
| Personal info → Phone number | Yes | No* | App functionality, account management | Required |
| Financial info → Purchase history | Yes | Yes† | App functionality | Required |
| App activity → Other user-generated content (bookings) | Yes | No | App functionality | Required |
| Device or other IDs (FCM push token) | Yes | No | App functionality (notifications) | Required |

\* Play does not count transfers to service providers acting for you (Supabase,
Firebase) or to the bakery the user chose to book from as "sharing" when the
user expects it; if unsure, mark name and phone as shared with "App
functionality".

† Amount, wallet number and order reference go to Jawwal Pay when the user
starts a payment. Play treats a transfer the user starts and expects as
not "sharing"; if you prefer to be strict, mark it shared for "App
functionality". SMS gateway, Supabase and Firebase are service providers:
not sharing.

Data deletion questions: users can request deletion (in-app and web URL);
some data is retained for legal reasons (payment records,
7 years).

Not collected: location, contacts, photos/files (the camera reads QR codes
on-device and stores nothing), audio, health, web browsing, advertising ID.

## Screenshots — 1080×1920, Arabic UI

Ready to upload from `docs/store/assets/play/`, rendered from the real widgets
(not mockups) by `flutter/test/visual/play_store_assets_test.dart`:

| File | Screen |
|---|---|
| `01_store_list.png` | bakery list, open/closed and bags left |
| `02_store_details.png` | bakery details: photo, 45/300 bags, reserve button |
| `03_my_booking.png` | booking card, "in the queue" state |
| `04_your_turn.png` | inbox: "حان دورك، تفضّل بالاستلام" |
| `05_receipt_qr.png` | pickup receipt with the QR code |
| `06_postpone.png` | postpone today to tomorrow |
| `07_owner_queue.png` | owner queue screen with batches |
| `08_owner_customers.png` | owner's customers and their states |

The owner-side "QR scan result" shot from the old list is not included: a
widget test cannot run the camera, so the scanner renders its
camera-unavailable state. `08_owner_customers.png` replaces it. If you want the
real scan shot, take it by hand on a phone.

Regenerate after a UI change (asks for nothing, writes PNGs only when the env
var is set):

```bash
cd flutter
PLAY_ASSET_DIR=../docs/store/assets/play flutter test test/visual/play_store_assets_test.dart
```

Add a one-line Arabic caption at the top of each frame if you have time; plain
screenshots are accepted.

## Feature graphic (1024×500) and icon (512×512)

- `docs/store/assets/play/feature_graphic_1024x500.png`: app icon on the navy
  brand background with "احجز خبزك من البيت" in large type, centred so Play's
  cropping cannot cut it.
- `docs/store/assets/play/icon_512.png`: the 512×512 app icon Play requires,
  downscaled from `flutter/assets/images/app_icon.png`.

## Reviewer access (App content → App access)

Give Play two working accounts on the live project, with instructions:

- Buyer: phone `[BUYER_PHONE]`, PIN `[BUYER_PIN]`, already verified. Number
  verification is a manual support action (`admin_set_verification`), so hand
  Play an account that is already verified rather than a code.
- Payment: tell the reviewer to choose cash on pickup.
- Bakery owner: phone `[OWNER_PHONE]`, PIN `[OWNER_PIN]`.

Make sure the owner's bakery is open with stock on review days, so the
reviewer can book.

---

# Apple App Store (App Store Connect)

Reuse the Play descriptions above. Fields that differ:

| Field | Arabic | English |
|---|---|---|
| Name (≤30) | `رغيف - دور الخبز` | `Raghif: Bread Queue` |
| Subtitle (≤30) | `احجز خبزك من البيت` | `Book your bread from home` |
| Promotional text (≤170) | `احجز ربطتك من البيت، وانتظر إشعار دورك بدل الوقوف ساعات أمام المخبز.` | `Book your bag from home and get notified when it's your turn, instead of waiting for hours at the bakery.` |
| Keywords (≤100, comma-separated) | `خبز,مخبز,دور,طابور,حجز,ربطة,رغيف,غزة,توزيع` | `bread,bakery,queue,line,booking,pickup,raghif,gaza` |

- Primary category Food & Drink; secondary Utilities. Price: free.
- Support URL: hosted `site/` index or `delete-account.html`. Privacy policy
  URL: hosted `site/privacy.html`. Both required.
- Age rating questionnaire: no objectionable content; result 4+. Set the
  age in the app's own terms (18+) separately.
- App Privacy: the same data as the Play Data safety table above, all
  "linked to you", none "used for tracking". Purposes: App Functionality;
  security data also Fraud Prevention.
- Export compliance: answered in `Info.plist`
  (`ITSAppUsesNonExemptEncryption = false`, HTTPS only).
- Screenshots: iPhone 6.9" (1320×2868) required; Apple scales them for
  smaller iPhones. iPhone-only build, so no iPad screenshots.
- App Review notes: the same reviewer accounts as Play, plus one line:
  "Bread is a physical good collected at the bakery; payment is through
  Jawwal Pay or cash, not in-app purchase."

## Apple account deletion

- [x] **In-app account deletion.** حسابي → ⋮ → حذف الحساب → confirm calls
  `delete_my_account()` and signs out. Bakery owners and buyers with a
  booking still to collect are refused and pointed to support or to wait;
  Apple accepts support-handled deletion for such cases only if review
  agrees, so mention it in the review notes.
