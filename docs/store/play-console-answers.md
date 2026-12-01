# Play Console answers — Raghif

Answers for Play Console → Policy → App content, and the listing URLs.
Copy them in as written. A line marked **(you)** needs a fact only you have.

## URLs

Hosted from the `Abdalrahman-py/raghif-legal` repo with GitHub Pages
(live once the repo is public and Pages is on):

| Field | URL |
|---|---|
| Privacy policy | `https://abdalrahman-py.github.io/raghif-legal/privacy.html` |
| Account deletion (Data safety) | `https://abdalrahman-py.github.io/raghif-legal/delete-account.html` |
| Website / support (optional) | `https://abdalrahman-py.github.io/raghif-legal/` |

## Privacy policy

Paste the privacy policy URL above. The app also shows the policy in
حسابي → ⋮ → سياسة الخصوصية.

## Ads

**Does your app contain ads?** No.

## App access

**All or some functionality is restricted.** Add two sets of instructions:

1. Buyer — name "Buyer account". Phone `[BUYER_PHONE]`, PIN `[BUYER_PIN]`
   **(you)**. Instructions: "Sign in with the phone number and PIN. The
   account is already verified. Pick any open bakery and tap the reserve
   button. Choose cash on pickup."
2. Bakery owner — name "Bakery owner account". Phone `[OWNER_PHONE]`, PIN
   `[OWNER_PIN]` **(you)**. Instructions: "Sign in to see the bakery's
   queue, release a batch and scan a pickup code."

Keep the owner's bakery open with stock while the review runs.

## Content rating (IARC questionnaire)

- Email: your contact email **(you)**.
- Category: **All other app types** (not a game; not a social or
  communication app).
- Violence, fear, blood: **No** to all.
- Sexuality, nudity: **No** to all.
- Language (profanity, crude humour): **No**.
- Controlled substances (drugs, alcohol, tobacco): **No**.
- Gambling, simulated gambling: **No**.
- Do users interact or exchange content with each other? **No.** There is
  no chat, profile page or user-generated content. Buyers and bakeries see
  only booking status.
- Does the app share the user's current location? **No.**
- Can users buy digital goods? **No.** The bread is a physical good,
  collected at the bakery.
- Is the app a web browser or search engine? **No.**
- Is it primarily news or educational? **No.**

Expected result: Everyone / PEGI 3 / USK 0 or the equivalent everywhere.
That is fine alongside the 18+ age in the terms: the rating is about
content, the age limit is about who may sign up.

## Target audience and content

- Target age groups: **18 and over** only.
- Could the app unintentionally appeal to children? **No.**
- The app is therefore outside the Families policy, and there is no
  teacher-approved or Designed for Families step.

## News app

**Is your app a news app?** No.

## Health apps

**None of the listed health features.**

## Government apps

**Is your app developed by or on behalf of a government?** No, unless a
ministry, municipality or other government body commissioned it **(you)**.
A UN agency such as WFP is not a government. If you answer Yes, Play asks
for written authorisation from that body.

## Financial features

Select **"My app doesn't provide any financial features."** Raghif takes
payment for a physical good through Jawwal Pay, like a shop. It is not a
wallet, bank, lender, money transfer or investment app. Jawwal Pay, the
licensed wallet, holds the money.

If Play asks about payments during review, say so: "Purchases of bread
(physical goods) are paid through the Jawwal Pay wallet, licensed by the
Palestine Monetary Authority, or in cash on pickup. Raghif does not hold
funds."

## Advertising ID

**Does your app use advertising ID?** No. The app has no ads or
analytics SDK. Check the merged manifest of the release build has no
`com.google.android.gms.permission.AD_ID` before you submit.

## Data safety

Use the table and answers in `listing.md` (Data safety section):

- Collects: name, phone number, purchase history, bookings (app activity),
  device ID (FCM token). All required, all for app functionality; the
  security data also for fraud prevention and security.
- Shared: none, apart from the payment details the user sends to Jawwal Pay
  when they start a payment (see the note in `listing.md`).
- Encrypted in transit: **Yes.**
- Users can request deletion: **Yes**, in the app (حسابي → ⋮ → حذف الحساب)
  and at the deletion URL above.
- Some data is kept after deletion for legal reasons: payment records.
- Independent security review: **No.**

## Store settings

- App category: **Food & Drink**. Tags: Food & drink, Utilities.
- Contact email: **(you)**. Phone: +972599060214 (optional).
- Countries: **Palestine** to start; add others when there are bakeries
  there.
- Price: **Free**. No in-app products.

## Testing (personal account)

- Closed testing track with **at least 12 testers opted in for 14 days in
  a row** before you can apply for production. Add testers by email list
  or a Google Group, share the opt-in link, and keep them opted in until
  you apply.
