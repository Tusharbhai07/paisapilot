# PaisaPilot

A Flutter app for Indians earning in Australia who have money goals in India: paying off an Indian education loan, saving for a home for family, or both. It plans in AUD and INR together, estimates tax in **both countries**, tracks what transfers to India really cost, and has an AI advisor that sees your real numbers.

## What's in it

| Tab | What it does |
|---|---|
| **Home** | Take-home pay now and once your job starts (from your jobs in the Pay tab), surplus, the next two tax deadlines, a payday plan (what to move each fortnight), the real cost of transfers to India, loan and home progress, and balances in both currencies |
| **Money** | Add transactions or import bank CSVs (CommBank, ANZ, NAB, Westpac, ING, Up, SBI, HDFC) with automatic categories and duplicate skipping. For a remittance, enter the ₹ received to record your real rate, and optionally the matching credit in NRE/NRO |
| **Plan** | Loan: EMI for any timeline checked against your pay, what-you-actually-send simulation, lump sums, and a comparison table. Home: down payment or buy outright, stamp duty, NRE FD returns, NRI home loan, and saving that starts when your job does. Together: full monthly budget, "loan first, then home" |
| **Pay** | The only place pay is entered. Every employer in one list, like the income statements in myGov: gross pay, tax withheld, take-home and super for the year, per job and in total, with a projection to 30 June. Upload many payslips at once; the AI reads them and the app flags duplicates, missing pays and figures that don't add up. Payday reminders, tax-free income, and super: fund balances and what each employer has paid against the 12% guarantee. See **Payslips, employers and super** below |
| **Tax → Australia** | Pay and tax withheld so far from your jobs in the Pay tab (payslips or myGov figures), plus each job's usual pay for the paydays left, so the refund uses what has really been taken out. Also temporary-resident and Medicare-levy settings, the $1,000 standard deduction, LITO, an estimated PAYG refund for this FY and next, and a button to turn the refund into a loan lump sum. Includes myTax steps |
| **Tax → India** | NRO/NRE interest, rent, TDS, education-loan interest, TRC/Form 10F. Compares old and new regimes for NRIs (no resident rebate), applies the India–Australia DTAA 15% cap where it is cheaper, estimates refund or tax due, and tells you whether ITR-2 is needed. Includes filing steps |
| **Tax → Deadlines** | The next 12 months of ATO and Indian income-tax dates with countdowns, plus document checklists for each country |
| **Advisor** | Groq's free API by default, your own self-hosted model, or Claude, given a snapshot of the active profile: income, spending, accounts, goals, tax estimates and remittance costs |

Updates are built in. (Installed from Google Play, updates come from the Play Store instead; see [PLAY_STORE.md](PLAY_STORE.md).) The app checks your GitHub repository for a newer release and shows a banner with the release notes and a download button. It also downloads the latest `rules/tax_rules.json` on every launch, so new tax rates and deadlines reach both phones without a reinstall. See **Updates** below.

Settings, profile switching and backups live under the avatar in the top-right corner. The first launch asks a few questions (goals, visa and Medicare, living costs, loan and home details) and builds your profile from the answers. Pay is then added in the Pay tab: each employer, with its payslips, or the pay from an offer letter for a job that starts later. There is no salary field anywhere else. You can also load the two example profiles instead.

Exchange rates are live: the app reads the current AUD→INR market rate from Coinbase's free rates API and refreshes it every 10 minutes while open (and when you tap the rate chip). If that's unreachable it falls back to the daily ECB rate (Frankfurter) or open.er-api.com. You can also set a manual rate.

### Tax rules built in (check yearly)

- **Australia:** resident rates by FY (16% second bracket in 2025-26, 15% in 2026-27, 14% from 2027-28), LITO, the 2% Medicare levy, and the $1,000 standard work deduction from 2026-27. Temporary residents don't declare foreign income, so NRE/NRO interest and Indian rent stay off the Australian return. Temporary visa holders who aren't entitled to Medicare can claim a levy exemption with a Medicare Entitlement Statement each year. PAYG withholding assumes a full year of pay, so salary that starts mid-year usually produces a refund.
- **India (NRI, Income-tax Act 2025, tax year 2026-27):**
  - New regime has nil tax to ₹4L, then 5/10/15/20/25/30%. Old regime has nil to ₹2.5L, then 5/20/30%. Both add 4% cess.
  - NRIs don't get the rebate that makes income up to ₹12L tax-free for residents.
  - NRE interest is exempt. NRO interest TDS is about 31.2%, or 15% under the DTAA once the bank has your TRC and Form 10F.
  - The education-loan interest deduction exists only in the old regime.
  - File ITR-2 by 31 July.

Not modelled: Medicare levy surcharge, HELP, capital gains, surcharge on very high Indian income, advance-tax interest. This is an estimator, not tax advice.

## Run it

You need the Flutter SDK (3.44+) and Android Studio.

```bash
cd paisapilot
flutter create . --org com.yourname --project-name paisapilot --platforms android,ios
```

`com.yourname` becomes part of your permanent app ID, e.g. `com.tusharsapps.paisapilot`. `flutter create` adds the `android/` and `ios/` folders and keeps `lib/`. Then run:

```bash
.\tool\setup_android.ps1          # Windows   (Mac/Linux: ./tool/setup_android.sh)
dart run flutter_launcher_icons
flutter pub get
flutter test
flutter run                        # phone connected with USB debugging on
```

The setup script:

- creates your release signing key at `C:\Users\<you>\paisapilot-upload.jks` and saves its password in `android/key.properties`, which git ignores
- makes release builds use that key
- targets Android 16 (API 36), as Google Play requires
- adds internet access and the "PaisaPilot" app name

It's safe to re-run.

To install without a cable, run `flutter build apk --release` and copy `build/app/outputs/flutter-apk/app-release.apk` to the phone. To put it on Google Play, follow **[PLAY_STORE.md](PLAY_STORE.md)**.

To use the advisor, paste an Anthropic API key into Settings → AI advisor. The key stays on the phone and backups leave it out.

### On a Mac

Each release built by the **Build and release** GitHub Action (Actions tab → Run workflow) includes `paisapilot-<version>-macos.zip` next to the APK. GitHub builds it, so you don't need Flutter on your Mac.

1. Download the zip from the release page, open it, and drag **PaisaPilot** into Applications.
2. The app isn't notarized by Apple, so the first launch is blocked. Open System Settings → Privacy & Security, scroll down and click **Open Anyway**. Or run `xattr -dr com.apple.quarantine /Applications/PaisaPilot.app` once.
3. Updates show up as the same in-app banner. Download the new zip and replace the old app. Your data is kept in `~/Library/Containers/com.tusharsapps.paisapilot`.

To build it yourself on a Mac with Flutter installed:

```bash
flutter create . --org com.yourname --project-name paisapilot --platforms macos
flutter pub get
./tool/setup_macos.sh     # internet + file-picker permissions, app name, icon
flutter run -d macos
```

The release scripts in `tool/` only build the APK. Use the GitHub Action to get both.

## Test scenarios

### A. Graduate repaying an ₹86L education loan

**Onboarding**

- Goal: Paying off an education loan.
- Visa: Temporary visa, with "Medicare card / applied for PR" off.
- Living costs: 2,600.
- Loan: 86,00,000 at 11.75%.
- Then **Pay → Employers → Add**: fortnightly, a recent payday, and **From annual salary** 85,000 (or upload her payslips).

**Check these**

1. **Plan → Loan.** With the slider at 24 months, the EMI is about ₹4.04L (about A$6,300), shown in red as more than her whole take-home. The "Realistic pace" callout gives an affordable timeline. Set *Monthly payment* to what she will really send; A$3,000 clears the loan in about 5 years.
2. **Tax → Australia.** Pay and tax withheld so far come from the Pay tab (upload payslips, or type the employer's year-to-date figures from myGov). The Medicare exemption saves about A$1,700 a year. Turn the switch on and the FY 2026-27 refund appears. Tap "Plan this refund as a loan lump sum", then check Plan → Loan for months saved.
3. **Tax → India.** Put in a typical NRO savings interest figure and its TDS. Compare the regimes: with real loan interest the old regime often wins. Turn on TRC to see the DTAA effect.
4. **Money.** Add an expense in the AU account: category *Remittance to India*, A$3,000, ₹ received, and "Also record in SBI NRE". Home then shows the transfer cost.
5. **Home.** The payday plan shows the fortnightly split.

### B. Graduate starting a job in Feb 2027 and saving for a ₹80L home for parents

**Onboarding**

- Goal: Buying a home in India.
- Visa: Temporary visa.
- Then in **Pay**: add the new employer with **Job starts on** 1 Feb 2027, its first payday and **From annual salary**. Add tutoring as a second employer (monthly).
- Home: 80,00,000.

**Check these**

1. **Home.** A callout gives take-home once the job starts.
2. **Plan → Home.** The timeline notes that saving starts in Feb. Try 20% down versus buy outright, and 24 versus 36 months.
3. **Tax → Australia.** Upload the tutoring payslips (or its myGov figures). For FY 2026-27, only the paydays from February count, so expect a refund in July–Oct 2027. Switch to FY 2027-28 to see a normal full year.
4. **Tax → India.** Enter expected NRE FD interest (exempt, so no tax) and any NRO interest. The app says whether ITR-2 is needed.
5. **Tax → Deadlines.** Tick off documents as you collect them.

Switch between the two profiles with the avatar menu.

## Updates

There are two kinds of update.

| What changed | What you do | What the phones do |
|---|---|---|
| Tax rates, thresholds or deadlines | Edit `rules/tax_rules.json`, raise its `"version"` (e.g. `2027.07.1`), commit and push | Download it on next launch. Settings → Updates shows the rules version |
| App features or fixes | Run the release script | Show an "update available" banner. Tap View → Download → Install, and data is kept |

The app only accepts a rules file if it parses correctly and is at least as new as the rules built into the app. A broken edit can't break the phones; they keep the last good copy.

### One-time setup

1. **Create a repository.** Make a free GitHub account and a **public** repository called `paisapilot`. It must be public so the app can read releases without a password. It holds only code and tax rules. Your finances and API key stay on each phone.
2. **Point the app at it.** In `lib/config.dart`, set `kGithubRepo` to `your-username/paisapilot`.
3. **Install the tools.** Install [git](https://git-scm.com) and the [GitHub CLI](https://cli.github.com), then run `gh auth login`.
4. **Push the code.** In the project folder (after `flutter create .` and `tool/setup_android`), run:
   ```
   git init
   git add -A
   git commit -m "PaisaPilot"
   gh repo create paisapilot --public --source . --push
   ```
5. **Publish the first release:**
   - Windows: `.\tool\release.ps1 -Version 1.1.0 -Notes "First release"`
   - Mac/Linux: `./tool/release.sh 1.1.0 "First release"`
6. **Install it on phones.** Install the APK from the release page on each phone, yours and your friend's: `github.com/<you>/paisapilot/releases`. From then on, updates arrive as in-app banners.

### Each new version

Run the release script with a higher version number (e.g. `1.2.0`) and short notes. The script does the rest:

- bumps the version in `pubspec.yaml` and `lib/config.dart`
- bundles the current tax rules into the app
- runs the tests and builds the APK
- commits and pushes
- creates the GitHub release with the APK attached

### Keep your signing key safe

Android only installs an update over the old app if both builds are signed with the same key. `tool/setup_android` creates that key at `paisapilot-upload.jks` in your home folder.

- **Back up the key and its password** together, for example in a password manager.
- **GitHub APKs:** losing the key means every phone must back up its data, uninstall and reinstall.
- **Google Play:** Play App Signing holds the real signing key, and Play support can reset a lost upload key.
- **Pick one channel per phone.** GitHub APKs and the Play version are signed differently, so a phone can't switch between them without reinstalling.

## AI advisor: free with Groq (default)

The advisor uses Groq's free API by default. Nothing needs to stay switched on, and there's no server to run.

1. Create a free account at **console.groq.com**. No card is needed.
2. Make an API key at **console.groq.com/keys**.
3. In the app, go to **Settings → AI advisor → Free → Groq (free)**, paste the key and tap **Test connection**.

The default model is `openai/gpt-oss-120b`. You can use any model listed in your Groq console instead. The free plan allows roughly 40–60 advisor questions a day per account: each question uses about 3–5k tokens, against a daily token limit. If you ask too fast you'll see "Free limit reached"; wait a minute. Each person should use their own key so the limits aren't shared. Exact limits are on the Limits page of the Groq console. Paid Claude remains available under **Claude API (paid)**.

## Optional: AI advisor on your own GPU server

The advisor can use a model running on your own machine instead of the paid Claude API. Choose **Settings → AI advisor → My server (free)**. Any server with an OpenAI-compatible API works: Ollama, vLLM, LM Studio or llama.cpp. All the tax maths and planning run on the phone either way; the model only explains and answers questions.

**1. Run a model (Ollama is the easiest).** Install it from ollama.com on the server, then pull a model that fits your GPU memory (VRAM):

| VRAM | Model to pull |
|---|---|
| 8 GB | `ollama pull qwen3:8b` |
| 16–24 GB | `ollama pull qwen3:14b` (default in the app) |
| 32–48 GB | `ollama pull qwen3:32b` |

Newer open models work the same way. Put the exact name in the app's **Model name** field.

**2. Make it reachable from the phones, privately.** Don't open a port to the internet. Use [Tailscale](https://tailscale.com) (free for personal use):

- Install Tailscale on the server and on each phone, and sign in.
- On the server, run `tailscale serve --bg 11434`. This gives Ollama a private **https** address like `https://gpu-server.your-tailnet.ts.net`, reachable only from your own devices.
- Put that address in the app's **Server address** field and tap **Test connection**.
- For your friend's phone, share the server with her Tailscale account (Tailscale admin console → Machines → the server → Share).

Android blocks plain `http://`, which is one more reason to use the https address from `tailscale serve`.

**3. Things to know.**

- **Always on:** the server has to be on and connected whenever someone uses the advisor. If it's off, the advisor shows an error and everything else still works.
- **Answer quality:** open models are good at explaining numbers, but weaker than Claude on tricky tax questions. The app computes the actual figures in code either way.
- **Privacy:** your financial summary never leaves your own devices.
- **Mix and match:** each phone chooses its own provider, so you can keep a Claude key as a backup.

## Payslips, employers and super

The **Pay** tab keeps one entry per employer, like the income statements in myGov: what each job has paid this financial year, the tax it withheld and the super it paid, plus totals and a projection to 30 June. It is the only place pay is entered: Home, Plan, Tax → Australia and the advisor all use these figures. A job that starts later (an accepted offer) gets a start date and its usual pay from the annual salary in the offer, until its first payslip.

- **Upload payslips:** tap **Upload payslips** and pick as many files as you like at once: PDF, PNG, JPG, WEBP or TXT. The AI provider chosen in Settings only reads each payslip and returns its figures. The app then checks them itself:
  - **Duplicate:** the same pay date or pay period as a payslip you already have, or the same amounts within 3 days. Duplicates start unticked, so they aren't added twice.
  - **Missing pay:** a gap in the pay schedule, or year-to-date totals that grow by more than the payslips in between.
  - **Check:** a figure that doesn't appear in the file, tax higher than gross pay, or a pay date in the future.
  - You see every payslip before anything is saved and can correct any figure. **Type one in** adds a payslip by hand.
- **Scans and photos** need Claude (Settings → AI advisor → Claude API). Groq and your own server read PDFs that contain text, which most payroll PDFs do. Remove the password from a protected PDF first.
- **Tax withheld is checked, not trusted:** for every job and payslip the app works out what the ATO withholding tables give for that gross pay (annualised at this year's rates, with LITO and Medicare, and with or without the tax-free threshold, which is set per job: usually on for the main job only). Typing gross is enough: tax and net fill in from it until you type the figure from a payslip. A payslip or usual pay more than 10% (and A$20) away from the tables gets a warning, so a typo doesn't quietly change your refund. Every screen also separates **tax taken from pay** (what employers withhold) from **tax you owe for the year** (worked out from your income); the difference is your refund.
- **Pay frequency and payday** are set on each employer (weekly, fortnightly or monthly). The first upload guesses them from the payslips.
- **Payday reminders:** at 6 pm on each payday, a notification asks for that day's payslip; tapping it opens the Pay tab. They're scheduled on the device, so they arrive with the app closed. Turn them off per employer.
- **myGov cross-check:** type an employer's year-to-date figures from myGov (Employment → Income statements) into the employer. The app shows them beside your payslip totals and points out a difference.
- **Tax-free income** (a scholarship stipend, say) counts towards money in hand but not taxable income. Tax-free allowances on a payslip are counted the same way.
- **Super:** fund balances, the super each employer has paid compared with 12% of gross pay, and a warning when it looks short. From 1 July 2026 employers must pay super within 7 business days of each payday (Payday Super), so it should show up in your fund soon after payday.

PDF text is read on the device with Syncfusion's PDF library (`syncfusion_flutter_pdf`). It is free for individuals and small businesses under the [Syncfusion Community License](https://www.syncfusion.com/products/communitylicense); check that you qualify before publishing the app commercially.

## Bank feeds (next step)

- **Australia:** Consumer Data Right providers such as Basiq or Fiskil.
- **India:** the Account Aggregator network via Setu, Finvu or OneMoney.

Both need a small backend, because API secrets can't ship in an app and AA access goes through licensed providers. Until then, import a CSV from each bank once a month.

## Layout

```
lib/
  config.dart           app version + your GitHub repo (for updates)
  rules.dart            tax rules loaded from JSON (bundled copy + downloaded copy)
  finance.dart          AU tax + LITO + part-year/PAYG, India NRI tax + DTAA, EMI, savings, deadlines, formatting
  models.dart           Profile, TaxProfile, Account, Txn (with ₹-received), LoanGoal, HomeGoal, Employer, Payslip, SuperFund
  pay.dart              paydays, per-employer year totals, projections, payslip checks (duplicates, missing pays)
  state.dart            storage, live rate, analytics, payday plan, remittance cost, advisor snapshot
  services/             fx, Claude, CSV import, categoriser, GitHub updates, payslip reader, payday reminders
  screens/              onboarding, dashboard, transactions, plan, tax, pay & super, advisor, settings
  widgets/              cards, number fields, charts
rules/tax_rules.json    the live tax rules phones download - edit this when rates change
tool/setup_android.*    one-time signing key + Android settings (incl. payday reminders)
tool/release.ps1|.sh    one-command release: GitHub APK, or Play bundle with -Play / --play
docs/privacy.html       privacy policy (publish with GitHub Pages)
assets/icon, assets/store  app icon and Play Store graphics
PLAY_STORE.md           step-by-step Google Play guide
test/finance_test.dart, test/pay_test.dart
```

Planning tool only, not financial, tax or legal advice. For Australian tax questions see a registered tax agent; for Indian tax, see a CA.
