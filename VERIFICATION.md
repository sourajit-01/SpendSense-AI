# Verification

- Dart analyzer: no errors or warnings; Material-import deprecation information from the installed Flutter SDK remains.
- Flutter engine checks: ledger precision, currency segregation, transfer accounting, retry; wallet/budget/bill workflows; receipt and voice parser/review; split math and settlement; analytics, CSV and PDF; sign-in form and local reminder scheduling.
- One integration fixture exercised the production Flutter widgets at mobile width: sign-in, empty and populated dashboard, activity, trends, AI entry without a verified account, profile, wallets, budgets, goals, bills, local groups, reports and the always-dark theme. The included screenshots are actual widget renders with illustrative records where labeled.
- Six Node backend tests passed. PDF smoke test was checked with Poppler.
- On the user's Spark Firebase project, the Android package is registered, Email/Password is enabled, and the owner-only Firestore rules are published for the default Mumbai database. The Android client configuration is included. A live Gemini request from the signed release APK is not yet verified.
- Native APK, camera, biometric, Android speech, external share sheet, physical notification delivery and live Gemini were not verified here. Functions are included but not deployed. Cloud Storage uploads and production push are not activated.
