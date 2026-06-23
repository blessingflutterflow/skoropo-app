# Skoropo — Flutter App

Hi Nilton 👋 — this is the Skoropo on-demand local-services marketplace (laundry,
barber, cleaning, etc.) for South Africa. One Flutter app serves both **customers**
and **providers**; the role is decided by a `role` field on the user's Firestore doc.
This README gets you from a fresh clone to a running app + deployed backend.

## Stack

- **App:** Flutter (Dart SDK ^3.11), Riverpod, Google/OSM maps, background GPS
- **Backend:** Firebase — Auth, Cloud Firestore, Storage, Cloud Messaging (FCM),
  Cloud Functions (Node 20). Firebase project id: **`skoropo`**
- **Chat & voice:** GetStream (`stream_chat_flutter`, `stream_video_flutter`)
- **Payments:** Paystack (split payments + provider payouts), via Cloud Functions

## Project layout

```
skoropo/
├── lib/
│   ├── core/           services, theme, models, repositories, shared widgets
│   └── features/       auth, home, laundry, order(s), provider, chat, call, tracking
├── functions/          Firebase Cloud Functions (dispatch, payments, webhooks)
├── android/  ios/       platform projects
├── firestore.rules     Firestore security rules
├── firestore.indexes.json
└── storage.rules
```

Key entry points: [lib/main.dart](lib/main.dart) → splash → auth →
[verification_gate_screen.dart](lib/features/auth/screens/verification_gate_screen.dart)
(routes each onboarding state) → [home_screen.dart](lib/features/home/screens/home_screen.dart)
(map-first, role-aware UI). Navigation is plain `Navigator.push` (the `go_router`
dep is unused; `app_router.dart` is an empty placeholder).

## Prerequisites

- Flutter SDK (stable) + Android Studio / Android SDK, JDK 17
- Node.js 20 + Firebase CLI (`npm i -g firebase-tools`)
- Access to the `skoropo` Firebase project and the Paystack + GetStream dashboards

## App setup

```bash
cd skoropo
flutter pub get
flutter run            # debug build on a connected device/emulator
```

`google-services.json` and `lib/firebase_options.dart` are already committed
(client Firebase config). Currently **Android-only** — iOS is deferred until a
Mac is available, though the iOS project skeleton is present.

## Files NOT in this repo — ask Raymond for them

These are gitignored and must be shared privately. The app builds in debug
without them, but you **cannot sign a release** without the keystore:

| File | Purpose |
|------|---------|
| `android/skoropo-release.jks` | Release signing keystore — **irreplaceable**; needed for every Play Store update. Back it up. |
| `android/key.properties` | Keystore alias + passwords (referenced by `android/app/build.gradle.kts`) |

## Release build

With the two files above in place:

```bash
flutter build appbundle --release   # -> build/app/outputs/bundle/release/app-release.aab  (Play Store)
flutter build apk --release         # -> build/app/outputs/flutter-apk/app-release.apk      (direct install)
```

## Backend (Cloud Functions)

The functions handle the brains: nearest-provider dispatch (7 km radius),
Paystack transactions/payouts + webhook, GetStream chat-push webhook, provider
KYC approve/reject, and a scheduled stale-payment cleanup.

```bash
cd functions
npm install
firebase login
firebase use skoropo
firebase deploy --only functions                          # all functions
firebase deploy --only firestore:rules,firestore:indexes,storage   # rules & indexes
```

### Secrets / environment

`functions/index.js` reads these from `process.env` with hardcoded fallbacks
(see lines 12–16). **Move them out of source** — set them as env/secret config
and rotate the committed values. Copy `functions/.env.example` to
`functions/.env` (gitignored) and fill in real values, or use
`firebase functions:secrets:set`:

- `STREAM_API_KEY`, `STREAM_API_SECRET` — GetStream
- `PAYSTACK_SECRET` — Paystack secret key (test key currently in code; swap for live)

### Webhooks to register

- **Paystack** dashboard → Webhooks → `paystackWebhook` function URL
- **GetStream** dashboard → Webhooks → `streamWebhook` function URL
  (current: `https://streamwebhook-hes7rkixra-uc.a.run.app`)

## Notes

- Android notification channel `skoropo_jobs` is created at startup (fixes silent
  FCM drops on Android 8+).
- The app is feature-complete; remaining work is polish/touch-ups.
</content>
