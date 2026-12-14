# SpendSense AI quick guide

- **First entry:** Create an account or sign in by email/password after Firebase is connected. Your personal finance ledger starts empty.
- **First record:** Home → Wallets creates a cash, bank or UPI record. Add a positive expense or income with amount, currency, category and payment method. Transfers use two wallets in the same currency.
- **Voice and receipts:** Enter by voice or add a receipt in the editor. Confirm the suggested amount and currency before saving. Voice uses the Android speech service, which may need internet. Receipt OCR is performed on device.
- **Plan:** Budget limits and savings contributions are separate from the actual ledger. Mark a due bill as paid to record an expense; this does not issue a payment.
- **Reports:** Set date range, currency, wallet or category, then review before exporting PDF/CSV. CSV import lets you map columns and preview duplicates before saving.
- **Privacy:** Use the eye icon to hide the home balance. Profile includes optional device authentication and local reminders. Review [SECURITY.md](SECURITY.md) before storing financial data.
- **AI:** Firebase email verification and the cloud function are needed for live answers. The submission explains which totals leave the device; avoid putting private details in the question.
