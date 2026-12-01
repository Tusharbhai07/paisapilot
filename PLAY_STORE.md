# Publishing PaisaPilot on Google Play

This guide takes you from the project folder to the app installed from the Play Store on your phone and your friend's phone. It uses Play's **internal testing** track. That means up to 100 invited testers, no public listing, no 12-tester rule, and automatic updates. Going fully public comes at the end.

## 0. Pick one way to install

A phone can't switch between a GitHub APK and the Play Store version without uninstalling, because the two are signed with different keys. If you already sideloaded the APK, take a backup first (Settings → Backup → Copy backup). Then uninstall, install from Play, and restore.

## 1. Prepare the project (once)

1. **Create the project** with your own app ID. The ID is permanent and can't be `com.example`:
   ```
   flutter create . --org com.yourname --project-name paisapilot --platforms android,ios
   ```
   For example, `--org com.tusharsapps` gives the app ID `com.tusharsapps.paisapilot`.
2. **Set up signing:** run `.\tool\setup_android.ps1` on Windows, or `./tool/setup_android.sh` on Mac/Linux. It does four things:
   - creates your **upload key** at `C:\Users\<you>\paisapilot-upload.jks`
   - makes release builds use that key
   - targets Android 16 (API 36), which Play requires
   - adds internet access to the app
3. **Generate the app icon:** `dart run flutter_launcher_icons`
4. **Check it runs:** `flutter test`, then `flutter run` with your phone connected.
5. **Point the app at your repository:** in `lib/config.dart`, set `kGithubRepo` to `your-username/paisapilot`. The tax-rules updates and the privacy-policy link use it.
6. **Publish the privacy policy:**
   - Put your email in `docs/privacy.html`.
   - Push to GitHub.
   - In the repository, go to Settings → Pages → Deploy from a branch → `main` / `/docs` → Save.
   - After a minute the policy is at `https://your-username.github.io/paisapilot/privacy.html`.

Back up `paisapilot-upload.jks` and its password, for example in a password manager. With Play App Signing, Google holds the key that actually signs what phones install. If you lose the upload key, Play support can reset it, but that's slow, so don't rely on it.

## 2. Create your developer account

1. Go to <https://play.google.com/console> and sign up for a **personal** account. It costs a one-time US$25.
2. Complete identity verification (government ID) and verify your phone number and email. Approval can take a few days.

## 3. Create the app

1. Go to Play Console → **Create app**.
2. Set:
   - App name: PaisaPilot
   - Default language: English (Australia)
   - App or game: App
   - Free or paid: Free
3. Accept the declarations.

## 4. Fill in "App content" (Policy → App content)

These are suggested answers based on how the app actually behaves. Read each question and answer truthfully. If you change the app later, for example by adding analytics, update them.

| Section | Answer |
|---|---|
| Privacy policy | Your GitHub Pages URL from step 1 |
| Ads | No ads |
| App access | All functionality is available without special access. Add a note: "The optional AI advisor needs the user's own free Groq API key (or a Claude key); every other feature works without it." |
| Content rating | Complete the questionnaire (category: Utility/Productivity). Answer No to the violence, sexual content, gambling and similar questions. |
| Target audience | 18 and over |
| News app / Government app / Health | No |
| Financial features | See below |
| Data safety | See below |

**Financial features declaration:** every app must complete this. PaisaPilot doesn't lend, accept payments, hold money, trade or connect to bank accounts. It's a planning and budgeting tool. Choose the option that matches. If none fits exactly, choose "Other" and describe it as:

> Personal budgeting, loan-repayment planning and tax estimates. No lending, payments, banking, trading or account connections.

Don't select any loan option. Those are for apps that offer loans and need lending licences.

**Data safety:** the app sends data off the phone only when the user chooses to use the AI advisor, to Groq (default), their own server, or Anthropic. Suggested answers:

- **Does your app collect or share user data?** Yes. Advisor messages and a financial summary are sent to the AI service the user picks (Groq by default, or Anthropic).
- **Data types:**
  - Financial info → Other financial info
  - App activity → Other user-generated content (the chat messages)
- **Collected or shared:** collected, by a service provider acting on the user's request.
- **Purpose:** app functionality.
- **Optional:** yes. Users can use the app without the advisor.
- **Encrypted in transit:** yes (HTTPS).
- **Deletion:** data is stored on the device. Users delete it in the app or by uninstalling. Advisor requests are handled under Anthropic's policies.
- **Other data:** the exchange-rate and GitHub requests carry no user data, so they don't need declaring.

## 5. Store listing (Grow → Store presence → Main store listing)

- **App name:** PaisaPilot
- **Short description** (80 characters max):
  > Budget, repay loans, save for a home in India and estimate AU + India tax.
- **Full description:**
  > PaisaPilot helps Indians who earn in Australia plan money across both countries.
  >
  > • Track spending in AUD and INR across your Australian bank and NRE/NRO accounts. Import bank CSV statements and get automatic categories.
  > • Plan an education-loan payoff: see the EMI for any timeline, check it against your take-home pay, and test lump sums.
  > • Save for a home in India: down payment, stamp duty, NRE FD returns and the home-loan EMI afterwards.
  > • Payday plan: how much to send home each fortnight, and what transfers really cost you in fees and exchange-rate margin.
  > • Australian tax estimate: tax withheld so far, the Medicare levy exemption for temporary residents, the standard work deduction, and your likely refund.
  > • Indian NRI tax estimate: old vs new regime, TDS on NRO interest, the India–Australia DTAA rate, and whether you need to file ITR-2.
  > • Tax calendar and document checklists for both countries.
  > • Optional AI advisor (bring your own Anthropic API key) that answers questions using your numbers.
  >
  > Your data stays on your phone. No accounts, no ads, no tracking.
  >
  > PaisaPilot gives estimates for planning. It is not financial, tax or legal advice.
- **App icon:** `assets/store/play_icon_512.png`
- **Feature graphic:** `assets/store/feature_graphic_1024x500.png`
- **Phone screenshots:** at least 2, taken on your phone (Home, Plan → Loan, Tax → Australia work well). Before taking them, use a profile with made-up numbers instead of real ones.
- **Category:** Finance.
- **Contact details:** your email.

## 6. Release to internal testing

1. **Build the bundle:** `.\tool\release.ps1 -Version 1.1.0 -Play` (Mac/Linux: `./tool/release.sh 1.1.0 --play`). It builds `dist/paisapilot-1.1.0.aab` with the GitHub updater switched off, as Play requires.
2. **Add testers:** Play Console → Test and release → Testing → **Internal testing** → Testers. Create an email list with your Gmail and your friend's Gmail.
3. **Create the release:**
   - Click **Create new release**.
   - When asked about app signing, accept **Play App Signing** with a Google-generated key (the default).
   - Upload the `.aab`.
   - Add release notes, then **Save** → **Review release** → **Start rollout**.
4. **Install on phones:** copy the **opt-in link** from the Testers tab. Each person opens it on their phone while signed in to the Gmail on the list, taps Accept, then installs from the Play Store. The first rollout can take a few hours to appear.

## 7. Releasing updates

```
.\tool\release.ps1 -Version 1.2.0 -Play
```

Upload the new `.aab` as a new internal-testing release. Phones update automatically like any Play app. The version number must always go up; the script handles that.

You don't need a new release for tax-rule changes. Edit `rules/tax_rules.json` and push, and both phones pick it up on next launch.

## 8. Going public later (optional)

New personal accounts must run a **closed test with at least 12 testers for 14 continuous days** before applying for production access. Here's how:

1. Create a Closed testing track and invite 12+ people, for example classmates.
2. Keep them opted in for 14 days and ask them to actually use the app.
3. Apply for production in Play Console.
4. Once approved, roll out to Production in Australia and India, or wherever you choose.

Before going public, decide whether to keep the AI advisor as bring-your-own-key. If you ever supply an API key yourself, never put it in the app; it would need a small server.
