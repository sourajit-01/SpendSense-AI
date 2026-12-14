# Security and privacy

- Production has no bundled accounts, transaction samples, Firebase service-account material or Gemini API key.
- Private auth records are separated by UID; local guest data does not migrate to cloud implicitly. Store receipts in the app directory. Keep conservative owner rules and deny unrecognized Firestore/Storage paths. Test deployed rules using a separate project and accounts before release.
- SQLite is not an encrypted database in this build. Device lock is a UI gate using operating-system authentication; rely on Android device encryption and screen lock for at-rest protection. Local and cloud profile data and receipts may have different deletion lifecycles.
- Do not enter account credentials, private card details or personally identifying information into any transaction notes or AI inputs. Never log financial data or store bank credentials.
- Cloud AI uses a Firebase ID token verified by a Supabase Edge Function. A public educational prompt is selected on-device. Gemini receives no typed questions, amounts, categories, or receipts. No Gemini key is bundled; Firebase project quotas still apply.
- External PDF/CSV copies may contain private information. The app asks before sharing, but it cannot revoke downstream copies.
- Offline sync uses per-record last-write-wins by timestamp. Incorrect device clocks can affect conflict resolution. Deletion tombstones prevent simple resurrection during retries.
- Manual group settlement and savings progress are bookkeeping records, not bank transfers.
