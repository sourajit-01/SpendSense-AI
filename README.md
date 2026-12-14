# SpendSense AI

**Track smarter. Spend better. Save more.**

SpendSense AI is an Android-first Flutter app for tracking income and expenses, managing wallets, budgeting and saving toward goals. Production starts with an empty workspace. The preview screenshots use labeled test data.

## What works in the source

- **Transactions:** Add, edit, duplicate, search, filter and delete income, expenses and same-currency wallet transfers. Separate balances by currency and default to INR. Capture or choose a receipt, review ML Kit OCR suggestions and save explicitly. Voice transcription also opens an editable review before saving. Receipt files stay on the device.
- **Money tools:** Wallet opening balances and histories, weekly/monthly/custom budgets, category caps, one-period rollover, savings contributions, recurring bills, and manually confirmed bill records.
- **Analytics:** Real income and spending totals, date and wallet breakdowns, category trends, completed-month forecast where there is enough history. No unverified foreign-exchange conversions.
- **Reports:** Export PDF or CSV for a filtered period and import CSV through a mapping/preview screen; confirm before copying or sharing financial data.
- **Accounts and AI:** Required Firebase email/password account with verification and password recovery. Each account has a private SQLite scope. Older guest data is preserved but is not exposed or migrated automatically. Firestore sync uses Firebase rules; account deletion requires its own deployed function. Gemini general guidance uses a Supabase Edge Function secured by Firebase sign-in. Only a fixed public educational prompt reaches Gemini; typed questions and balances are not sent.
- **Splitting:** Device-only group expense tracking with equal, percentage or exact shares and recorded settlements. The verified-account shared group module is included but requires deployed Functions. No real payments are issued.
- **Privacy:** Optional device unlock, hidden dashboard balances, user-enabled private reminders, private app storage and no bank password, CVV or UPI PIN collection.

## Run from Android Studio

1. Extract the ZIP and open **SpendSenseAI**, the folder containing `pubspec.yaml`.
2. Let Android Studio configure its Android SDK. Select an emulator or phone and run:
   ```powershell
   flutter pub get
   flutter run
   ```
3. Configure Firebase before running this sign-in-only build (see the setup guide). After signing in, create a wallet to add transactions.

See [SETUP_GUIDE.txt](SETUP_GUIDE.txt) for Firebase, AI and APK instructions. The selected ₹ launcher artwork is included. **Typography:** Manrope headings and Inter body text, bundled under the SIL Open Font License. The interface always opens in black-and-orange dark mode.

## What is not a store-ready guarantee

This source is not a signed Play Store release or a financial adviser. The Spark project and owner-only Firestore rules were configured in Firebase Console. This ZIP retains the Android Firebase client configuration; it does not contain a signing key or Gemini credential. No Firebase Functions were deployed, no production Gemini call was made, and physical Android camera, biometric and voice features remain unverified. Do not use the app as your only financial record. Review [SECURITY.md](SECURITY.md) before deploying; privacy controls are not a substitute for device encryption or independent review.
