> Current Android AI path: use the Supabase AI endpoint as described in [AI_RELEASE.md](AI_RELEASE.md). The expenseInsights callable below is legacy, not used by this app, and must not be deployed with free Gemini and real financial data.

# SpendSense AI cloud setup

This build requires a Firebase account to open the ledger. A previously signed-in account can still work offline with its cached local records. The sign-in screen does not simulate login.

1. Add the Android app `dev.sourajit.spendsense` in Firebase. Enable **Authentication → Sign-in method → Email/Password**.
2. Create Firestore in production mode. Copy `firebase.client.example.json` to `firebase.client.json` and fill the public Android client configuration for your Firebase project. The app ID must match the Android app. Do not put a service account credential or a Gemini key in that file.
3. Install Firebase CLI and use Node.js 22. Connect the service rules to your project without enabling blanket public access:
   ```sh
   firebase login
   firebase deploy --only firestore --project YOUR_PROJECT_ID
   flutter run --dart-define-from-file=firebase.client.json
   ```
4. To enable Gemini for verified email accounts, deploy the callable. Firebase requires Blaze to deploy Cloud Functions. Confirm that you want billing and configure spend alerts; a budget alert is not a spending cap. In these commands the server-only secret is entered at a masked prompt:
   ```sh
   npm --prefix functions ci
   npm --prefix functions test
   firebase functions:secrets:set GEMINI_API_KEY --project YOUR_PROJECT_ID
   firebase deploy --only functions --project YOUR_PROJECT_ID
   ```
5. Optional Storage rules use the authenticated UID and an account-deletion marker. Deploy these only if enabling the Firebase bucket, and follow the Firebase Console cross-service rules prompts if shown. The app’s default receipt attachment is saved locally on the device. Rules are not antivirus or content inspection.
6. Run account creation, email verification, syncing and one AI request on your own emulator or phone before relying on the cloud service. The Android client file is not bundled. The SpendSense Spark project already has Email/Password and private Firestore rules; Gemini Functions are not deployed.

See [Flutter password-based Firebase Auth](https://firebase.google.com/docs/auth/flutter/password-auth), [Deploy Firebase Functions](https://firebase.google.com/docs/functions/get-started?platform=flutter), and [Configure Firebase secrets](https://firebase.google.com/docs/functions/config-env).

## Data and privacy

- Each signed-in account has its own namespace, `users/{uid}/records/{key}`. The client synchronizes typed wrappers with `collection`, `id`, `data`, integer UTC `updatedAt`, and a `removed` tombstone. Latest timestamp wins; writes older than the stored timestamp are ignored. Device-only receipt file paths are not synced. Guest data is not uploaded by signing in.
- `expenseInsights` in `us-central1` requires verified Firebase Auth. It accepts a user-written question, one currency, and allowlisted integer aggregates. Merchant names, receipt images, raw transactions, notes, login identifiers, and custom category names are not sent; custom categories roll into Other. Avoid pasting private details into a question. Gemini outputs are educational, not financial advice, and may need verification. No prompt content is logged by this function.
- AI requests reaching Gemini are limited to 12 a day per account and 150 a day per project (UTC). Provider quotas can be lower. Offline, missing configuration, and provider failures do not produce canned Gemini answers.
- `deleteSpendAccount` checks recent reauthentication, blocks future writes to that account path, removes Firestore records and any media in the configured default bucket, then deletes the Auth account. If deployment uses a custom storage bucket, configure `SPENDSENSE_PRIVATE_STORAGE_BUCKET` in the Functions environment before enabling deletion. Existing local guest data is separate and not erased by cloud deletion.
- No bank connection, payments, Google OAuth setup, Play Store onboarding or paid cloud deployment is performed automatically.

## Shared expense groups

Open **Shared groups** with a verified email account. The Functions deployment includes four group callables: `createExpenseGroup`, `joinExpenseGroup`, `addSharedExpense`, and `settleGroupBalance`. A group has one currency and up to 20 members. Share a group's invite code only with intended members. Only authenticated, verified members can read the associated Firestore data. Callable transactions apply splits and settlements exactly once per request ID; membership and sums are independently enforced on the server. A settlement is an accounting entry; it does not initiate a payment.

Shared history retains contribution and balance records for other members. On account deletion the former member loses group access and their displayed label is replaced with “Former member.” Historical shared descriptions are retained for the remaining members, who should not include personal financial identifiers in expense titles.
