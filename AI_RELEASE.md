# Android AI release via Supabase

The existing Firebase login, Firestore, local records and UI are unchanged.
The app classifies questions on-device and sends only a preset educational topic
to the Supabase backend. It renders the real spending comparison locally.
No typed question, financial amount, receipt, merchant or category is forwarded.

- Client: configure SPEND_AI_ORIGIN with the HTTPS Supabase project origin.
- Request: POST /functions/v1/spendsense-ai with Authorization: Bearer <Firebase ID token>
  and JSON {"app":"spendsense","topic":"budgeting"}. Allowed topics are spending,
  budgeting, and saving. The endpoint returns {"answer":"..."}.
- Server: verify the Firebase token signature, issuer and audience for
  spendsense-ai-6af8a, enforce verified email, apply quotas, then translate the
  topic ID into a fixed public educational prompt. Keep provider keys server-side.
  Do not log Firebase tokens or raw upstream details. Do not use the legacy
  expenseInsights Cloud Function with private data on an unpaid AI service.
- Debug: flutter run --dart-define=SPEND_AI_ORIGIN=https://YOUR_PROJECT.supabase.co
- Release: flutter build apk --release --dart-define=SPEND_AI_ORIGIN=https://YOUR_PROJECT.supabase.co
  The existing Android Studio build keeps its current signing behavior. Use a private release key to sign a distributable APK.
- No App Check debug token is needed for this transport. A served answer must
  still be verified with live Firebase login and a deployed Supabase endpoint.
