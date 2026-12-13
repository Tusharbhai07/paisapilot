# Security Policy

PaisaPilot handles personal financial data (bank statements, salary, loan and tax details), so security reports are taken seriously.

## Supported versions

Only the latest release receives security fixes. Please update to the newest version from the [Releases page](https://github.com/Tusharbhai07/paisapilot/releases) (or Google Play, once available) before reporting.

| Version | Supported |
| ------- | --------- |
| Latest release | ✅ |
| Older releases | ❌ |

## Reporting a vulnerability

**Please do not open a public issue for security problems.**

Report privately through GitHub: go to the **Security** tab of this repository and click **Report a vulnerability**. Include:

- what the problem is and where it is (screen, file or feature)
- steps to reproduce it
- what an attacker could do with it
- the app version and Android version

You can expect an acknowledgement within 7 days and an update on a fix within 30 days. Once fixed, the issue will be credited to you in the release notes unless you prefer to stay anonymous.

## How the app handles data

- **On the device only:** profiles, transactions, imported statements and plans are stored in the app's private storage on the phone. There is no PaisaPilot server and no account system.
- **API keys:** Groq, Claude or own-server keys are stored only on the phone and are left out of backups.
- **AI advisor:** when you ask a question, your message and a short summary of your finances (totals, categories, goals; no account numbers) are sent to the AI provider you chose (Groq, Anthropic or your own server). Nothing is sent unless you use the advisor.
- **Payslip reading:** when you upload payslips, the text of each one goes to the same AI provider, which returns the figures. For scanned PDFs and photos (Claude only), the file itself is sent. The app keeps only the figures and the file name, not the file.
- **Payday reminders:** scheduled on the device by the operating system. No notification server is involved.
- **Other network calls:** exchange rates (Yahoo Finance, Coinbase, Frankfurter, open.er-api), tax-rule updates and update checks (GitHub). These send no personal data.
- **Backups:** backups you copy or save contain your financial data in plain text. Keep them somewhere private.

## In scope

- leaks of financial data or API keys from the app
- tampered tax-rule or update files being accepted
- crashes or data loss triggered by a crafted bank statement or payslip file

## Out of scope

- problems in third-party services (Groq, Anthropic, GitHub, bank websites)
- attacks that need a rooted phone or physical access to an unlocked phone
- the accuracy of tax or financial estimates (please open a normal issue for those)
