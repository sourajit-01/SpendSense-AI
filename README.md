<div align="center">

<img src="assets/branding/spendsense.png" width="120" alt="SpendSense AI logo">

# 💸 SpendSense AI

### Spend smarter. Save better.

**Your personal expense tracker, budget planner and AI-powered financial education companion.**

[![Download APK](https://img.shields.io/badge/Download-APK-16A34A?style=for-the-badge&logo=android&logoColor=white)](https://github.com/sourajit-01/SpendSense-AI/releases/download/v1.0.0/SpendSense-AI.apk)
[![Version](https://img.shields.io/badge/Version-v1.0.0-F97316?style=for-the-badge)](https://github.com/sourajit-01/SpendSense-AI/releases)
![Android](https://img.shields.io/badge/Android-API%2024%2B-3DDC84?style=for-the-badge&logo=android&logoColor=white)

![Flutter](https://img.shields.io/badge/Flutter-02569B?style=flat-square&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-0175C2?style=flat-square&logo=dart&logoColor=white)
![Firebase](https://img.shields.io/badge/Firebase-FFCA28?style=flat-square&logo=firebase&logoColor=black)
![Supabase](https://img.shields.io/badge/Supabase-3FCF8E?style=flat-square&logo=supabase&logoColor=white)
![Gemini](https://img.shields.io/badge/Gemini-AI-8E75B2?style=flat-square&logo=googlegemini&logoColor=white)
![SQLite](https://img.shields.io/badge/SQLite-003B57?style=flat-square&logo=sqlite&logoColor=white)
![ML Kit](https://img.shields.io/badge/Google-ML%20Kit-4285F4?style=flat-square&logo=google&logoColor=white)

</div>

---

## 🌟 About

**SpendSense AI** is an Android-first Flutter application for organizing income and expenses, monitoring budgets, managing wallets and building saving habits. It combines locally stored financial records, configured cloud synchronization and AI-assisted financial education in a warm, dark interface.

The app defaults to Indian rupees (INR) and maintains separate balances for different currencies. New accounts start with an empty workspace.

## ✨ Features

| Feature | Description |
| --- | --- |
| 💰 Expense tracking | Record, edit, search and categorize income, expenses and transfers |
| 👛 Wallets | Manage opening balances, histories and separate currency balances |
| 📊 Budgets | Set weekly, monthly or custom budgets and category caps |
| 🎯 Savings goals | Track contributions and progress |
| 🔁 Recurring bills | Organize recurring expenses and confirm bill records |
| 🤖 Ask SpendSense | Gemini educational guidance about spending, budgeting and saving |
| 📸 Receipt scanner | On-device ML Kit OCR with review before saving |
| 🎙️ Voice entry | Dictate transaction details and review them before saving |
| 👥 Expense splitting | Equal, percentage or exact shares and recorded settlements |
| 📈 Analytics | Spending totals, category breakdowns and supported forecasts |
| 📄 Reports | PDF and CSV exports, CSV import preview |
| 🔔 Reminders | Optional private reminders |
| 🔐 Security | Email/password authentication, verification and optional device lock |
| ☁️ Cloud sync | Private Firebase account records and local SQLite persistence |

Shared cloud groups and account deletion require additional deployed services. The app does not initiate payments or connect directly to banks.

## 📲 Download & install

<div align="center">

[![Download SpendSense AI](https://img.shields.io/badge/Download_SpendSense_AI-APK-16A34A?style=for-the-badge&logo=android&logoColor=white)](https://github.com/sourajit-01/SpendSense-AI/releases/download/v1.0.0/SpendSense-AI.apk)

[View GitHub Releases](https://github.com/sourajit-01/SpendSense-AI/releases)

</div>

1. Download `SpendSense-AI.apk` from the v1.0.0 release once published.
2. Open the APK on an Android 7.0 or newer device and allow installation from that source if prompted.
3. Sign in, verify your email and create your first wallet.

The buttons target the planned release asset and become usable after it is uploaded. The current Gradle release configuration uses debug signing for testing, not Play Store distribution.

## 📸 App previews

<p align="center">
  <img src="screenshots/01-Sign-In.png" width="24%" alt="Sign in">
  <img src="screenshots/03-Dashboard.png" width="24%" alt="Dashboard">
  <img src="screenshots/04-Transactions.png" width="24%" alt="Transactions">
  <img src="screenshots/05-Analytics.png" width="24%" alt="Analytics">
</p>

<p align="center">
  <img src="screenshots/06-AI-Assistant.png" width="24%" alt="AI assistant">
  <img src="screenshots/09-Budgets.png" width="24%" alt="Budgets">
  <img src="screenshots/10-Goals.png" width="24%" alt="Savings goals">
  <img src="screenshots/07-Profile.png" width="24%" alt="Profile">
</p>

[View all screenshots](screenshots/). Previews contain illustrative records and may reflect earlier layouts.

## 🛠️ Tech stack

| Technology | Purpose |
| --- | --- |
| Flutter & Dart | Mobile UI and application logic |
| Material UI, Riverpod & GoRouter | Interface, state and navigation packages |
| Firebase Authentication | Account sign-in and verification |
| Cloud Firestore | Private cloud synchronization |
| Supabase Edge Functions & Gemini | Authenticated educational AI endpoint |
| SQLite & SharedPreferences | Local records and preferences |
| Google ML Kit | Receipt text recognition |
| FL Chart | Financial charts |
| Java & Gradle | Native Android integration |
| Firebase Functions, Storage & Messaging | Additional integrations requiring setup |

## 🚀 Getting started

Prerequisites: Flutter SDK, Android Studio, Android SDK and a compatible JDK.

```bash
git clone https://github.com/sourajit-01/SpendSense-AI.git
cd SpendSense-AI
flutter pub get
```

Configure your Firebase Android client using [SETUP_GUIDE.txt](SETUP_GUIDE.txt). This build requires a Firebase account to open the ledger. Previously signed-in accounts can access cached local records offline.

```bash
flutter run
```

### 🧪 Testing

```bash
flutter analyze
flutter test
```

Reported local baseline: **30 Flutter tests passed**. Re-run against the final source and verify live services on a device.

### 📦 Build APK

```bash
flutter build apk --release
```

Output: `build/app/outputs/flutter-apk/app-release.apk`.

For a custom AI origin, use the `SPEND_AI_ORIGIN` build define documented in [AI_RELEASE.md](AI_RELEASE.md). The Android Firebase client configuration is required by the current Gradle setup.

## 🔒 Privacy & responsible AI

- The Android client classifies questions locally and sends only an approved educational topic to the Supabase gateway with a Firebase ID token.
- Typed questions, financial amounts, transaction records and receipts are not sent to Gemini by this client.
- AI provides general education, not personalized financial advice.
- Account data is scoped by Firebase UID; receipt files stay on-device.
- No bank passwords, card CVVs or UPI PINs are required.
- Keep provider secrets, service-account credentials and signing keys private.

See [AI release guide](AI_RELEASE.md), [Backend setup](BACKEND.md), [Security](SECURITY.md) and [Verification](VERIFICATION.md).

## 📁 Project structure

| Directory | Purpose |
| --- | --- |
| `lib/` | Application and feature screens |
| `assets/` | Branding and fonts |
| `android/` | Native Android configuration |
| `functions/` | Firebase backend functions |
| `test/` | Flutter tests |
| `screenshots/` | App previews |

## 📦 Release information

| Item | Details |
| --- | --- |
| Version | v1.0.0 |
| Platform | Android (API 24+) |
| APK | SpendSense-AI.apk |
| Distribution | GitHub testing pre-release |

## 👨‍💻 Developer

**Sourajit Mukherjee**

[![GitHub](https://img.shields.io/badge/GitHub-sourajit--01-181717?style=for-the-badge&logo=github)](https://github.com/sourajit-01)
[![Portfolio](https://img.shields.io/badge/Portfolio-FF4F2E?style=for-the-badge&logo=vercel&logoColor=white)](https://sourajit-dev.vercel.app/)

---

<div align="center">

**💸 Spend smarter. Save better.**

⭐ Star the repository if you find SpendSense AI useful!

Built with Flutter & Dart 💙

</div>
