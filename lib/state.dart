import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'finance.dart';
import 'models.dart';
import 'pay.dart';
import 'rules.dart';
import 'services/claude_service.dart';
import 'config.dart';
import 'services/fx_service.dart';
import 'services/openrouter_auth.dart' show kOpenRouterBase, kOpenRouterFallbackModel;
import 'services/secure_store.dart';
import 'services/vault.dart';
import 'services/reminders.dart';
import 'services/update_service.dart';

class AppState extends ChangeNotifier {
  List<Profile> profiles = [];
  String activeId = '';
  double audInr = 64.0; // fallback until a live quote arrives
  DateTime? fxUpdated;
  String fxSource = 'default';
  bool fxManual = false;
  String apiKey = '';
  String model = ClaudeService.defaultModel;
  // Advisor provider: 'openrouter' = the user's own OpenRouter account
  // (signed in, free open-source models by default), 'local' = any
  // OpenAI-compatible endpoint with a pasted key (Groq, or your own server),
  // 'claude' = a pasted Anthropic key.
  String aiProvider = 'openrouter';
  String localBaseUrl = kGroqUrl;
  String localModel = kGroqModel;
  String localApiKey = '';
  String openRouterKey = '';
  String openRouterModel = kOpenRouterFallbackModel;
  // AI services the user agreed to send data to (see the consent dialog).
  Set<String> aiConsent = {};
  // Ask for Face ID / Touch ID / fingerprint / passcode when opening the app.
  bool appLock = false;

  // Storage security, shown in Settings → Security.
  bool dataEncrypted = false; // data file is AES-256-GCM encrypted
  bool secretsInKeychain = false; // keys are in the keychain / Keystore
  // The data file is encrypted but its key couldn't be read: nothing is
  // shown or written until it unlocks.
  bool storageLocked = false;
  List<int>? _dataKey;
  final Map<String, String> _savedSecrets = {};

  bool get usingGroq => localBaseUrl.contains('groq.com');

  bool get _localReady =>
      localBaseUrl.trim().isNotEmpty &&
      localModel.trim().isNotEmpty &&
      (!usingGroq || localApiKey.trim().isNotEmpty) &&
      _safeUrl(localBaseUrl);

  bool get _routerReady => openRouterKey.trim().isNotEmpty;
  bool get _claudeReady => apiKey.trim().isNotEmpty;

  bool _ready(String provider) => switch (provider) {
        'openrouter' => _routerReady,
        'claude' => _claudeReady,
        _ => _localReady,
      };

  /// The AI actually used: the one picked in Settings, or else the first one
  /// that is set up (e.g. Claude picked but only a Groq key saved).
  String get effectiveProvider {
    if (_ready(aiProvider)) return aiProvider;
    for (final x in ['openrouter', 'local', 'claude']) {
      if (_ready(x)) return x;
    }
    return aiProvider;
  }

  /// Short name of the AI in use, for the chat header.
  String get aiName => switch (effectiveProvider) {
        'claude' => 'Claude',
        'openrouter' => 'OpenRouter',
        _ => usingGroq ? 'Groq' : 'Your server',
      };

  /// Who receives the data, for the consent dialog.
  String get aiCompany => switch (effectiveProvider) {
        'claude' => 'Anthropic (Claude)',
        'openrouter' => 'OpenRouter and the model provider it routes to',
        _ => usingGroq ? 'Groq' : 'your own server (${Uri.tryParse(localBaseUrl)?.host ?? localBaseUrl})',
      };

  bool get advisorReady => _ready(effectiveProvider);

  /// Base URL and key for the OpenAI-compatible providers.
  String get openAiBaseUrl =>
      effectiveProvider == 'openrouter' ? kOpenRouterBase : localBaseUrl;
  String get openAiKey =>
      effectiveProvider == 'openrouter' ? openRouterKey : localApiKey;
  String get openAiModel =>
      effectiveProvider == 'openrouter' ? openRouterModel : localModel;

  /// HTTPS only, except a server on this same device.
  static bool _safeUrl(String url) {
    final u = Uri.tryParse(url.trim());
    if (u == null) return false;
    if (u.scheme == 'https') return true;
    return u.scheme == 'http' &&
        (u.host == 'localhost' || u.host == '127.0.0.1' || u.host == '::1');
  }

  static bool isSafeAiUrl(String url) => _safeUrl(url);
  Map<String, List<ChatMsg>> chats = {};
  bool loaded = false;
  bool onboarded = false;
  Timer? _fxTimer;
  Timer? _saveTimer;
  AppLifecycleListener? _lifecycle;

  // Updates
  String? rulesJson; // last good rules downloaded from GitHub
  DateTime? rulesFetchedAt;
  ReleaseInfo? update; // newer app version, if found this session
  String dismissedUpdate = '';
  DateTime? lastUpdateCheck;

  String get rulesSource =>
      identical(activeRules, TaxRules.defaults) ? 'built into the app' : 'GitHub';

  Profile get p => profiles.firstWhere((x) => x.id == activeId,
      orElse: () => profiles.first);

  // ---------------------------------------------------------------- storage
  Future<File> _file([String name = 'paisapilot.json']) async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$name');
  }

  Future<File> _vaultFile() => _file('paisapilot.vault');

  static const _secretNames = {
    'apiKey': 'paisapilot.anthropic_key',
    'localApiKey': 'paisapilot.openai_compatible_key',
    'openRouterKey': 'paisapilot.openrouter_key',
  };

  Map<String, String> get _secrets => {
        'apiKey': apiKey,
        'localApiKey': localApiKey,
        'openRouterKey': openRouterKey,
      };

  void _setSecret(String k, String v) {
    switch (k) {
      case 'apiKey':
        apiKey = v;
      case 'localApiKey':
        localApiKey = v;
      case 'openRouterKey':
        openRouterKey = v;
    }
  }

  /// Reads the data file (decrypting it), then the keys from the keychain.
  /// Moves older unencrypted files and keys into the secure storage.
  Future<void> _readStorage() async {
    final vault = await _vaultFile();
    final plain = await _file();
    List<int>? key;
    var keychainOk = true;
    try {
      key = await readDataKey();
    } catch (_) {
      keychainOk = false;
    }
    if (await vault.exists()) {
      if (key == null) {
        // Never guess or overwrite: wait until the keychain lets us in.
        storageLocked = true;
        return;
      }
      String text;
      try {
        text = await openText(await vault.readAsBytes(), key);
      } catch (_) {
        // Wrong key or a damaged file: lock rather than start over on top.
        storageLocked = true;
        return;
      }
      importJson(text, save: false, trusted: true);
      _dataKey = key;
      dataEncrypted = true;
    } else {
      if (await plain.exists()) {
        importJson(await plain.readAsString(), save: false, trusted: true);
      }
      if (keychainOk) {
        _dataKey = key ?? await createDataKey();
        dataEncrypted = _dataKey != null;
      }
    }
    storageLocked = false;
    // Keys: the keychain wins; keys still in an old file are moved over.
    if (keychainOk) {
      var moved = true;
      for (final e in _secretNames.entries) {
        String? v;
        try {
          v = await SecureStore.read(e.value);
        } catch (_) {
          moved = false;
          continue;
        }
        final fromFile = _secrets[e.key]!;
        if ((v == null || v.isEmpty) && fromFile.isNotEmpty) {
          if (!await SecureStore.write(e.value, fromFile)) moved = false;
          v = fromFile;
        }
        _setSecret(e.key, v ?? '');
        _savedSecrets[e.key] = v ?? '';
      }
      secretsInKeychain = moved;
    }
    if (dataEncrypted || secretsInKeychain) {
      await flush(); // rewrite without plain-text data or keys
    }
  }

  /// After "Try again" on the locked screen.
  Future<void> retryUnlock() => load();

  /// Last resort on the locked screen: keeps the unreadable file (renamed,
  /// never deleted) and starts with empty data, e.g. to restore a backup.
  Future<void> setAsideLockedData() async {
    final vault = await _vaultFile();
    if (await vault.exists()) {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      await vault.rename('${vault.path}.unreadable-$stamp');
    }
    await load();
  }

  Future<void> load() async {
    try {
      await _readStorage();
    } catch (_) {}
    if (storageLocked) {
      notifyListeners();
      return;
    }
    if (profiles.isEmpty) onboarded = false;
    if (rulesJson != null) _applyRules(rulesJson!);
    loaded = true;
    notifyListeners();
    syncReminders();
    refreshFx();
    // Keep the rate live while the app is open.
    _fxTimer?.cancel();
    _fxTimer = Timer.periodic(const Duration(minutes: 10), (_) => refreshFx());
    // Save pending edits when leaving the app; fresh rate when coming back.
    _lifecycle ??= AppLifecycleListener(
      onPause: flush,
      onDetach: flush,
      onResume: refreshFx,
    );
    refreshRules();
    checkForUpdate();
  }

  Map<String, dynamic> toJson() => {
        'version': 2,
        'onboarded': onboarded,
        'profiles': profiles.map((e) => e.toJson()).toList(),
        'activeId': activeId,
        'audInr': audInr,
        'fxUpdated': fxUpdated?.toIso8601String(),
        'fxSource': fxSource,
        'fxManual': fxManual,
        // Keys go to the keychain; only kept here if it isn't available.
        if (!secretsInKeychain) 'apiKey': apiKey,
        'model': model,
        'aiProvider': aiProvider,
        'localBaseUrl': localBaseUrl,
        'localModel': localModel,
        if (!secretsInKeychain) 'localApiKey': localApiKey,
        if (!secretsInKeychain) 'openRouterKey': openRouterKey,
        'openRouterModel': openRouterModel,
        'aiConsent': aiConsent.toList(),
        'appLock': appLock,
        'rulesJson': rulesJson,
        'rulesFetchedAt': rulesFetchedAt?.toIso8601String(),
        'dismissedUpdate': dismissedUpdate,
        'lastUpdateCheck': lastUpdateCheck?.toIso8601String(),
        'chats': chats.map(
            (k, v) => MapEntry(k, v.map((m) => m.toJson()).toList())),
      };

  /// A saved profile; a salary typed in by an older version becomes an
  /// employer in the Pay tab.
  static Profile _profileFrom(Map<String, dynamic> j) {
    final p = Profile.fromJson(j);
    migrateLegacyPay(p, j);
    _loanAccountFromPlan(p); // older versions let the two drift apart
    return p;
  }

  // ------------------------------------------------------------------ loan
  // The loan in Plan → Loan and the INR loan account under Accounts are the
  // same loan: changing the balance in either place changes both.

  static Account? _loanAccountOf(Profile p) {
    for (final a in p.accounts) {
      if (a.kind == AccountKind.loan && a.currency == 'INR') return a;
    }
    return null;
  }

  static double _txnSum(Profile p, Account a) => p.txns
      .where((t) => t.accountId == a.id)
      .fold(0.0, (s, t) => s + t.amount);

  static void _loanAccountFromPlan(Profile p) {
    final a = _loanAccountOf(p);
    if (a == null || !p.loan.enabled) return;
    a.openingBalance = -p.loan.balanceInr - _txnSum(p, a);
  }

  /// Plan → Loan: new outstanding balance.
  void setLoanBalance(double v) {
    p.loan.balanceInr = v;
    _loanAccountFromPlan(p);
    save();
  }

  /// Moves the loan account to match Plan → Loan, without saving.
  void syncLoanAccount() => _loanAccountFromPlan(p);

  /// After the loan account was edited under Accounts.
  void loanAccountChanged(Account a) {
    if (identical(_loanAccountOf(p), a)) {
      final owed = -accountBalance(a);
      p.loan.balanceInr = owed < 0 ? 0.0 : owed;
    }
  }

  /// Loads app data from JSON. [trusted]: our own data file. A backup the
  /// user restores is not trusted: it can't change which AI service the app
  /// talks to, its keys or the tax rules, so a tampered backup can't send
  /// the user's data elsewhere.
  void importJson(String raw, {bool save = true, bool trusted = false}) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    profiles = [
      for (final e in (j['profiles'] ?? []) as List)
        _profileFrom(Map<String, dynamic>.from(e as Map)),
    ];
    activeId = '${j['activeId'] ?? ''}';
    onboarded = j['onboarded'] != false && profiles.isNotEmpty;
    if (profiles.isNotEmpty && !profiles.any((x) => x.id == activeId)) {
      activeId = profiles.first.id;
    }
    final fx = j['audInr'];
    if (fx is num && fx > 0) audInr = fx.toDouble();
    fxUpdated = DateTime.tryParse('${j['fxUpdated']}');
    fxSource = '${j['fxSource'] ?? 'saved'}';
    fxManual = j['fxManual'] == true;
    if (trusted) {
      if (j.containsKey('apiKey')) apiKey = '${j['apiKey'] ?? ''}';
      model = '${j['model'] ?? ClaudeService.defaultModel}';
      if (j['aiProvider'] is String) aiProvider = j['aiProvider'] as String;
      if (j['localBaseUrl'] is String) localBaseUrl = j['localBaseUrl'] as String;
      if (j['localModel'] is String) localModel = j['localModel'] as String;
      if (j.containsKey('localApiKey')) localApiKey = '${j['localApiKey'] ?? ''}';
      if (j.containsKey('openRouterKey')) {
        openRouterKey = '${j['openRouterKey'] ?? ''}';
      }
      if (j['openRouterModel'] is String) {
        openRouterModel = j['openRouterModel'] as String;
      }
      aiConsent = {
        for (final x in (j['aiConsent'] as List? ?? const [])) '$x'
      };
      appLock = j['appLock'] == true;
      if (j['rulesJson'] is String) rulesJson = j['rulesJson'] as String;
    }
    rulesFetchedAt = DateTime.tryParse('${j['rulesFetchedAt']}');
    dismissedUpdate = '${j['dismissedUpdate'] ?? ''}';
    lastUpdateCheck = DateTime.tryParse('${j['lastUpdateCheck']}');
    chats = {};
    final c = j['chats'];
    if (c is Map) {
      c.forEach((k, v) {
        chats['$k'] = (v as List)
            .map((e) => ChatMsg.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      });
    }
    if (save) this.save();
  }

  /// Export without keys or AI settings, safe to keep as a backup.
  String exportJson() {
    final j = toJson()
      ..remove('apiKey')
      ..remove('localApiKey')
      ..remove('openRouterKey')
      ..remove('localBaseUrl')
      ..remove('aiConsent')
      ..remove('rulesJson');
    return const JsonEncoder.withIndent('  ').convert(j);
  }

  /// Updates the screen immediately; writes to disk shortly after the last
  /// change, so typing in a field doesn't rewrite the whole file per keystroke.
  Future<void> save() async {
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), flush);
  }

  /// Writes any pending changes to disk now (also called when the app
  /// goes to the background).
  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    // Locked: the file on disk is newer than anything in memory.
    if (storageLocked) return;
    try {
      final text = jsonEncode(toJson());
      if (dataEncrypted && _dataKey != null) {
        final vault = await _vaultFile();
        // Write a new file, then swap it in, so a crash never leaves half a file.
        final tmp = File('${vault.path}.tmp');
        await tmp.writeAsBytes(await sealText(text, _dataKey!), flush: true);
        await tmp.rename(vault.path);
        final plain = await _file();
        if (await plain.exists()) await plain.delete();
      } else {
        final f = await _file();
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(text, flush: true);
        await tmp.rename(f.path);
      }
    } catch (_) {}
    // Keys that changed go to the keychain.
    if (secretsInKeychain) {
      for (final e in _secretNames.entries) {
        final v = _secrets[e.key]!;
        if (_savedSecrets[e.key] != v &&
            await SecureStore.write(e.value, v)) {
          _savedSecrets[e.key] = v;
        }
      }
    }
  }

  // ---------------------------------------------------------------- updates
  /// Applies a rules file if it parses and is not older than the built-in one.
  bool _applyRules(String raw) {
    try {
      final r = TaxRules.parse(raw);
      if (compareVersions(r.version, TaxRules.defaults.version) < 0) {
        return false; // the app already ships newer rules
      }
      activeRules = r;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Downloads rules/tax_rules.json. Returns a short status message.
  Future<String> refreshRules() async {
    if (!kUpdatesConfigured) {
      return 'Set your GitHub repo in lib/config.dart to enable rule updates.';
    }
    final raw = await UpdateService.fetchRules();
    if (raw == null) return 'Could not reach GitHub. Using rules ${activeRules.version}.';
    final before = activeRules.version;
    if (!_applyRules(raw)) {
      return 'Downloaded rules were invalid or older. Keeping ${activeRules.version}.';
    }
    rulesJson = raw;
    rulesFetchedAt = DateTime.now();
    await save();
    return activeRules.version == before
        ? 'Tax rules are up to date (${activeRules.version}).'
        : 'Tax rules updated to ${activeRules.version}.';
  }

  /// Checks GitHub Releases. Automatic checks run at most every 12 hours.
  Future<String> checkForUpdate({bool manual = false}) async {
    if (kIsPlayBuild) return 'Updates for this app come from Google Play.';
    if (!kSelfUpdate) {
      return 'Set your GitHub repo in lib/config.dart to enable update checks.';
    }
    final now = DateTime.now();
    if (!manual &&
        lastUpdateCheck != null &&
        now.difference(lastUpdateCheck!) < const Duration(hours: 12)) {
      return '';
    }
    final r = await UpdateService.latestRelease();
    lastUpdateCheck = now;
    if (r == null) {
      await save();
      return 'Could not reach GitHub Releases.';
    }
    if (compareVersions(r.version, kAppVersion) > 0) {
      update = r;
      if (manual) dismissedUpdate = '';
      await save();
      return 'Version ${r.version} is available.';
    }
    update = null;
    await save();
    return 'You have the latest version ($kAppVersion).';
  }

  void dismissUpdate() {
    if (update != null) dismissedUpdate = update!.version;
    save();
  }

  bool get showUpdateBanner =>
      kSelfUpdate && update != null && update!.version != dismissedUpdate;

  // --------------------------------------------------------------------- fx
  Future<bool> refreshFx() async {
    if (fxManual) return false;
    final q = await FxService.fetchAudInr();
    if (q == null) return false;
    audInr = q.audInr;
    fxUpdated = q.fetchedAt;
    fxSource = q.source;
    await save();
    return true;
  }

  double toAud(double amount, String currency) =>
      currency == 'INR' ? amount / audInr : amount;
  double toInr(double amount, String currency) =>
      currency == 'AUD' ? amount * audInr : amount;

  // --------------------------------------------------------------- profiles
  void finishOnboarding(Profile first, {bool addExamples = false}) {
    profiles.add(first);
    if (addExamples) {
      profiles.addAll([Profile.loanStarter(), Profile.homeStarter()]);
    }
    activeId = first.id;
    onboarded = true;
    save();
    refreshFx();
  }

  void loadExamples() {
    final a = Profile.loanStarter();
    profiles.addAll([a, Profile.homeStarter()]);
    activeId = a.id;
    onboarded = true;
    save();
    refreshFx();
  }

  void switchProfile(String id) {
    activeId = id;
    save();
  }

  void addProfile(String name, {bool loanTemplate = false}) {
    final np = loanTemplate ? Profile.loanStarter() : Profile.homeStarter();
    np.name = name;
    profiles.add(np);
    activeId = np.id;
    save();
  }

  void deleteProfile(String id) {
    if (profiles.length <= 1) return;
    profiles.removeWhere((x) => x.id == id);
    chats.remove(id);
    if (activeId == id) activeId = profiles.first.id;
    save();
  }

  // ------------------------------------------------------------ transactions
  void addTxn(Txn t) {
    p.txns.add(t);
    save();
  }

  void updateTxn(Txn t) {
    final i = p.txns.indexWhere((x) => x.id == t.id);
    if (i >= 0) p.txns[i] = t;
    save();
  }

  void deleteTxn(String id) {
    p.txns.removeWhere((x) => x.id == id);
    save();
  }

  /// Adds new transactions, skipping duplicates. Returns number added.
  int importTxns(List<Txn> list) {
    final seen = p.txns.map((t) => t.dedupeKey).toSet();
    int added = 0;
    for (final t in list) {
      if (seen.add(t.dedupeKey)) {
        p.txns.add(t);
        added++;
      }
    }
    save();
    return added;
  }

  // -------------------------------------------------------------- analytics
  // ------------------------------------------------------------------- pay
  // All pay comes from the jobs in the Pay tab (payslips, or the usual pay
  // typed into an employer). Nothing else holds a salary.

  /// Usual monthly pay of every current job, including one that starts
  /// later: (gross, in hand). Plans are built on this.
  (double, double) get employerMonthly => monthlyFromEmployers(p);

  /// Same, only jobs that have started.
  (double, double) get employerMonthlyNow =>
      monthlyFromEmployers(p, now: DateTime.now());

  /// THE monthly take-home used for plans.
  double get monthlyPay => employerMonthly.$2;

  /// Take-home right now (zero before the first job starts).
  double get monthlyPayNow => employerMonthlyNow.$2;

  /// Monthly pay before tax that goes with [monthlyPayNow].
  double get monthlyGross => employerMonthlyNow.$1;

  /// Taxable pay for a full year at the jobs' usual pay.
  double get annualTaxedGross => yearlyTaxedGross(p);

  bool get hasPay => monthlyPay > 0;

  /// When pay starts, if no job has started yet.
  DateTime? get payStartsOn => firstPayStart(p, DateTime.now());

  bool get salaryStarted => payStartsOn == null;

  int get monthsUntilSalary {
    final s = payStartsOn;
    if (s == null) return 0;
    final now = DateTime.now();
    final m = (s.year - now.year) * 12 + s.month - now.month;
    return m < 0 ? 0 : m;
  }

  // ---------------------------------------------------------- pay and super
  Timer? _reminderTimer;

  PayYear payYearFor([int? fy]) =>
      payYear(p, fy ?? fyStartYearFor(DateTime.now()), DateTime.now());

  /// Reschedules payday reminders shortly after employers change.
  void syncReminders() {
    _reminderTimer?.cancel();
    _reminderTimer =
        Timer(const Duration(seconds: 2), () => Reminders.sync(profiles));
  }

  /// Saves reviewed payslips; returns how many were added.
  int addPayslips(List<PayslipDraft> drafts) {
    final n = saveDrafts(p, drafts);
    save();
    syncReminders();
    return n;
  }

  void deleteEmployer(String id) {
    p.employers.removeWhere((e) => e.id == id);
    p.payslips.removeWhere((x) => x.employerId == id);
    save();
    syncReminders();
  }

  /// AUD income actually recorded in [month] (Income category, AUD accounts).
  double incomeRecorded(DateTime month) {
    double r = 0;
    for (final t in p.txns) {
      if (t.date.year != month.year || t.date.month != month.month) continue;
      if (t.amount <= 0 || t.category != 'Income') continue;
      final acc = p.accountById(t.accountId);
      if (acc != null && acc.currency == 'AUD') r += t.amount;
    }
    return r;
  }

  /// Medicare levy the user would save per year by claiming the exemption.
  double get medicareSavingIfExempt =>
      p.tax.medicareExempt ? 0.0 : annualTaxedGross * activeRules.medicareRate;

  double accountBalance(Account a) => p.txns
      .where((t) => t.accountId == a.id)
      .fold(a.openingBalance, (s, t) => s + t.amount);

  /// Spending by category (AUD) for the calendar month containing [month].
  Map<String, double> spendByCategory(DateTime month) {
    final out = <String, double>{};
    for (final t in p.txns) {
      if (t.date.year != month.year || t.date.month != month.month) continue;
      if (t.amount >= 0 || kNonSpending.contains(t.category)) continue;
      final acc = p.accountById(t.accountId);
      if (acc == null || acc.kind == AccountKind.loan) continue;
      out[t.category] =
          (out[t.category] ?? 0.0) + toAud(-t.amount, acc.currency);
    }
    return out;
  }

  double monthSpend(DateTime month) =>
      spendByCategory(month).values.fold(0.0, (s, v) => s + v);

  /// Average monthly spend over the last 3 complete months with data,
  /// falling back to the user's estimate.
  double get avgMonthlySpend {
    final now = DateTime.now();
    final vals = <double>[];
    for (int i = 1; i <= 3; i++) {
      final m = DateTime(now.year, now.month - i, 1);
      final v = monthSpend(m);
      if (v > 0) vals.add(v);
    }
    if (vals.isEmpty) return p.monthlyExpenseEstimateAud;
    return vals.reduce((a, b) => a + b) / vals.length;
  }

  /// AUD sent to India / loan / savings this month.
  double monthGoalTransfers(DateTime month) {
    double s = 0;
    for (final t in p.txns) {
      if (t.date.year != month.year || t.date.month != month.month) continue;
      if (t.amount >= 0) continue;
      if (t.category == 'Remittance to India' ||
          t.category == 'Loan repayment' ||
          t.category == 'Savings / investment') {
        final acc = p.accountById(t.accountId);
        // Count money leaving Australia only, so an AUD remittance and the
        // EMI paid from NRE are not double counted.
        if (acc != null && acc.currency == 'AUD') {
          s += -t.amount;
        }
      }
    }
    return s;
  }

  /// Surplus once salary is flowing (what plans are built on).
  double get monthlySurplusAud => monthlyPay - avgMonthlySpend;

  /// Surplus this month.
  double get currentSurplusAud => monthlyPayNow - avgMonthlySpend;

  /// Interest the loan will charge over the next 12 months on the current plan.
  double get loanInterestNext12 {
    final run = loanPlanned;
    if (run.rows.isEmpty) return p.loan.balanceInr * p.loan.annualRate;
    return run.rows.take(12).fold(0.0, (s, r) => s + r.interest);
  }

  // ------------------------------------------------------------------- tax
  (IndiaTaxResult, IndiaTaxResult, IndiaTaxResult) get indiaTax {
    final t = p.tax;
    return indiaTaxCompare(
      nroInterest: t.nroInterestInr,
      rentReceived: t.rentInr,
      otherIncome: t.otherIndiaIncomeInr,
      eduLoanInterest: t.eduLoanInterestInr,
      tds: t.tdsInr,
      nreInterest: t.nreInterestInr,
      hasTrc: t.hasTrc,
    );
  }

  AuYearEstimate auEstimate([int? fyStartYear]) {
    final fy = fyStartYear ?? fyStartYearFor(DateTime.now());
    final t = p.tax;
    double foreignAud = 0, foreignTaxAud = 0;
    if (!t.auTempResident) {
      // Australian residents who are not temporary residents declare
      // worldwide income, including NRE interest that is exempt in India.
      foreignAud =
          (t.nroInterestInr + t.nreInterestInr + t.rentInr + t.otherIndiaIncomeInr) /
              audInr;
      foreignTaxAud = indiaTax.$3.liability / audInr;
    }
    // Pay from the jobs in the Pay tab: actual pay so far (payslips or
    // myGov) plus each job's usual pay for the paydays left in the year.
    final py = payYear(p, fy, DateTime.now());
    return auYearEstimate(
      fyStartYear: fy,
      annualSalary: 0,
      monthsWorkedInFy: 0,
      otherTaxedIncome: 0,
      otherUntaxedIncome: t.auBankInterestAud,
      foreignIncomeAud: foreignAud,
      foreignTaxPaidAud: foreignTaxAud,
      workExpenses: t.workExpensesAud,
      medicareExempt: t.medicareExempt,
      ytdTaxedIncome: py.gross,
      ytdWithheld: py.tax,
      projectedTaxedIncome: py.projGross,
      projectedWithheld: py.projTax,
    );
  }

  List<Deadline> get deadlines => upcomingDeadlines(DateTime.now(),
      indiaAdvanceTax: indiaTax.$3.refund < -activeRules.advanceTaxThreshold,
      medicareExempt: p.tax.medicareExempt);

  // ----------------------------------------------------------- remittances
  /// (AUD sent, INR received, cost in INR vs live mid-market at the time).
  (double, double, double) remittanceStats({DateTime? since}) {
    double aud = 0, inr = 0, cost = 0;
    for (final t in p.txns) {
      if (t.counterAmount == null || t.midRate == null || t.amount >= 0) continue;
      if (since != null && t.date.isBefore(since)) continue;
      final acc = p.accountById(t.accountId);
      if (acc == null || acc.currency != 'AUD') continue;
      aud += -t.amount;
      inr += t.counterAmount!;
      cost += -t.amount * t.midRate! - t.counterAmount!;
    }
    return (aud, inr, cost);
  }

  // --------------------------------------------------------------- payday
  /// Average allocation per selected pay period; not a due-date schedule.
  Map<String, double> get paydayPlan {
    final k = p.payPeriod.fromMonthly(1);
    final pay = monthlyPay * k;
    final living = avgMonthlySpend * k;
    final loan = p.loan.enabled ? p.loan.plannedMonthlyAud * k : 0.0;
    final home = p.home.enabled ? homePlan.monthlySaving / audInr * k : 0.0;
    final emergencyTarget = avgMonthlySpend * 3;
    final left = pay - living - loan - home;
    final buffer = p.emergencyFundAud < emergencyTarget && left > 0
        ? (left * 0.5)
        : 0.0;
    return {
      'Take-home pay': pay,
      'Living costs': living,
      if (p.loan.enabled) 'Loan repayment reserve': loan,
      if (p.home.enabled) 'Home savings reserve': home,
      if (buffer > 0) 'Emergency savings': buffer,
      'Free to spend': left - buffer,
    };
  }

  PayoffResult get loanPlanned => simulatePayoff(
        balance: p.loan.balanceInr,
        annualRate: p.loan.annualRate,
        monthlyPayment: p.loan.plannedMonthlyAud * audInr,
        lumpSum: p.loan.lumpSumInr,
        lumpSumMonth: p.loan.lumpSumMonth,
      );

  /// Months the user can actually save before buying (salary may start later).
  int get homeSavingMonths {
    final m = p.home.monthsToBuy - monthsUntilSalary;
    return m < 1 ? 1 : m;
  }

  HomePlan get homePlan => planHome(
        price: p.home.priceInr,
        downPct: p.home.downPct,
        costsPct: p.home.costsPct,
        monthsToBuy: homeSavingMonths,
        savingsReturn: p.home.savingsReturn,
        currentSaved: p.home.savedInr,
        loanRate: p.home.loanRate,
        loanYears: p.home.loanYears,
      );

  /// Employers, tax-free income and super for the advisor snapshot.
  String _payContext() {
    if (p.employers.isEmpty && p.superFunds.isEmpty) {
      return 'No jobs added yet (pay is added in the Pay tab).\n';
    }
    final b = StringBuffer();
    final py = payYearFor();
    String d(DateTime? x) =>
        x == null ? 'no figures yet' : x.toIso8601String().substring(0, 10);
    if (p.employers.isNotEmpty) {
      b.writeln(
          'EMPLOYERS, FY ${py.fy}-${py.fy + 1} so far (from payslips or myGov income statements):');
      for (final j in py.jobs) {
        final e = j.employer;
        b.writeln(
            ' - ${e.name}${e.taxFree ? ' [tax-free income]' : ''}${e.active ? '' : ' [no longer working there]'}${e.startDate != null && e.startDate!.isAfter(DateTime.now()) ? ' [starts ${e.startDate!.toIso8601String().substring(0, 10)}]' : ''}: paid ${e.frequency.label.toLowerCase()}; gross ${formatMoney(j.gross, 'AUD')}, tax withheld ${formatMoney(j.tax, 'AUD')}, super ${formatMoney(j.superPaid, 'AUD')}, in hand ${formatMoney(j.net, 'AUD')} (as of ${d(j.asOf)}, ${j.slips.length} payslips); usual pay ${formatMoney(j.usual.gross, 'AUD')} gross / ${formatMoney(j.usual.net, 'AUD')} in hand');
      }
      b.writeln(
          ' Totals so far: taxable gross ${formatMoney(py.gross, 'AUD')}, tax withheld ${formatMoney(py.tax, 'AUD')}, tax-free income ${formatMoney(py.taxFreeIncome, 'AUD')}, employer super ${formatMoney(py.superPaid, 'AUD')}');
      b.writeln(
          ' Projected rest of year: gross ${formatMoney(py.projGross, 'AUD')}, tax ${formatMoney(py.projTax, 'AUD')}');
      final issues = payIssues(p, py.fy, DateTime.now());
      if (issues.isNotEmpty) {
        b.writeln(' Payslip gaps: ${issues.take(3).map((x) => x.message).join(' | ')}');
      }
    }
    if (p.superFunds.isNotEmpty) {
      final total = p.superFunds.fold(0.0, (a, f) => a + f.balance);
      b.writeln(
          'SUPER: balance ${formatMoney(total, 'AUD')} across ${p.superFunds.map((f) => f.name).join(', ')}');
    }
    return b.toString();
  }

  /// Snapshot handed to the AI advisor as context.
  String advisorContext() {
    final now = DateTime.now();
    final lastMonth = DateTime(now.year, now.month - 1, 1);
    final b = StringBuffer()
      ..writeln('Profile: ${p.name}')
      ..writeln('Today: ${now.toIso8601String().substring(0, 10)}')
      ..writeln('FX: 1 AUD = ${audInr.toStringAsFixed(2)} INR ($fxSource)')
      ..writeln(
          'Take-home used for all plans: ${formatMoney(monthlyPay, 'AUD')}/month from the jobs below (${formatMoney(employerMonthly.$1, 'AUD')}/month gross); now ${formatMoney(monthlyPayNow, 'AUD')}/month${payStartsOn == null ? '' : ', first job starts ${payStartsOn!.toIso8601String().substring(0, 10)}'}')
      ..writeln(
          'Average monthly spending: ${formatMoney(avgMonthlySpend, 'AUD')}')
      ..write(_payContext())
      ..writeln('Monthly surplus before goals: ${formatMoney(monthlySurplusAud, 'AUD')}')
      ..writeln('Accounts:');
    for (final a in p.accounts) {
      b.writeln(
          ' - ${a.name} [${a.kind.label}, ${a.currency}] balance ${formatMoney(accountBalance(a), a.currency)}');
    }
    final cats = spendByCategory(lastMonth).entries.toList()
      ..sort((x, y) => y.value.compareTo(x.value));
    if (cats.isNotEmpty) {
      b.writeln('Last month spending by category (AUD):');
      for (final e in cats.take(10)) {
        b.writeln(' - ${e.key}: ${e.value.toStringAsFixed(0)}');
      }
    }
    final t = p.tax;
    final au = auEstimate();
    final (_, _, ind) = indiaTax;
    b
      ..writeln('AU residency: temporary resident=${t.auTempResident}, Medicare levy exempt=${t.medicareExempt}')
      ..writeln('AU FY ${au.fyStartYear}-${au.fyStartYear + 1} estimate: taxable ${formatMoney(au.taxable, 'AUD')}, liability ${formatMoney(au.liability, 'AUD')}, est. withheld ${formatMoney(au.withheld, 'AUD')}, refund ${formatMoney(au.refund, 'AUD')}')
      ..writeln('India (NRI): NRO interest ${formatMoney(t.nroInterestInr, 'INR')}, NRE interest ${formatMoney(t.nreInterestInr, 'INR')} (exempt), rent ${formatMoney(t.rentInr, 'INR')}, TDS ${formatMoney(t.tdsInr, 'INR')}, TRC filed=${t.hasTrc}')
      ..writeln(' Best regime: ${ind.regime == IndiaRegime.newRegime ? 'new' : 'old'}, liability ${formatMoney(ind.liability, 'INR')}, refund ${formatMoney(ind.refund, 'INR')}, must file ITR-2=${ind.mustFile}');
    final (sentAud, gotInr, costInr) = remittanceStats();
    if (sentAud > 0) {
      b.writeln('Remittances logged: ${formatMoney(sentAud, 'AUD')} -> ${formatMoney(gotInr, 'INR')}, cost vs mid-market ${formatMoney(costInr, 'INR')}');
    }
    if (p.loan.enabled) {
      final l = p.loan;
      final tgtEmi = emi(l.balanceInr, l.annualRate, l.targetMonths);
      final plan = loanPlanned;
      b
        ..writeln('LOAN GOAL: ${l.lender}, outstanding ${formatMoney(l.balanceInr, 'INR')}, rate ${(l.annualRate * 100).toStringAsFixed(2)}%')
        ..writeln(' Target ${l.targetMonths} months needs EMI ${formatMoney(tgtEmi, 'INR')} = ${formatMoney(tgtEmi / audInr, 'AUD')}/month')
        ..writeln(' Planned ${formatMoney(l.plannedMonthlyAud, 'AUD')}/month -> ${plan.neverPaysOff ? 'never pays off' : 'paid off in ${formatMonths(plan.months)}, total interest ${formatMoney(plan.totalInterest, 'INR')}'}')
        ..writeln(' Interest charged now: ${formatMoney(l.balanceInr * l.annualRate / 12, 'INR')}/month')
        ..writeln(' APP-CALCULATED payoff by monthly payment (AUD -> time, total interest):');
      for (final a in const [1500.0, 2000.0, 2500.0, 3000.0, 4000.0, 5000.0]) {
        final r = simulatePayoff(
            balance: l.balanceInr,
            annualRate: l.annualRate,
            monthlyPayment: a * audInr);
        b.writeln(r.neverPaysOff
            ? '  - A\$${a.round()}: never (below monthly interest)'
            : '  - A\$${a.round()}: ${formatMonths(r.months)}, interest ${formatMoney(r.totalInterest, 'INR', compact: true)}');
      }
      b.writeln(' APP-CALCULATED EMI by term:');
      for (final m in const [24, 36, 48, 60, 84]) {
        final e = emi(l.balanceInr, l.annualRate, m);
        b.writeln('  - ${formatMonths(m)}: ${formatMoney(e, 'INR')} = ${formatMoney(e / audInr, 'AUD')}/month');
      }
    } else {
      final loanAccs = p.accounts.where((a) => a.kind == AccountKind.loan);
      for (final a in loanAccs) {
        b.writeln('Loan account ${a.name}: balance ${formatMoney(accountBalance(a), a.currency)}. Loan planning is OFF for this profile: tell the user to turn it on in Plan → Loan and enter the interest rate for exact payoff figures.');
      }
    }
    if (p.home.enabled) {
      final h = homePlan;
      b
        ..writeln('HOME GOAL: ${p.home.label}, price ${formatMoney(h.price, 'INR')}, down ${(p.home.downPct * 100).round()}%, purchase costs ${(p.home.costsPct * 100).toStringAsFixed(1)}%')
        ..writeln(' Cash needed ${formatMoney(h.cashNeeded, 'INR')} in ${p.home.monthsToBuy} months, already saved ${formatMoney(p.home.savedInr, 'INR')}')
        ..writeln(' Monthly saving needed ${formatMoney(h.monthlySaving, 'INR')} = ${formatMoney(h.monthlySaving / audInr, 'AUD')}')
        ..writeln(' Then home loan ${formatMoney(h.loanAmount, 'INR')} at ${(p.home.loanRate * 100).toStringAsFixed(2)}% for ${p.home.loanYears}y, EMI ${formatMoney(h.loanEmi, 'INR')}')
        ..writeln(' APP-CALCULATED monthly saving needed by timeline:');
      for (final m in const [12, 24, 36, 48, 60]) {
        final need = monthlySavingNeeded(
            h.cashNeeded, m, p.home.savingsReturn, p.home.savedInr);
        b.writeln('  - ${formatMonths(m)}: ${formatMoney(need, 'INR')} = ${formatMoney(need / audInr, 'AUD')}/month');
      }
    }
    b.writeln('Monthly surplus after living costs (salary flowing): ${formatMoney(monthlySurplusAud, 'AUD')}; right now: ${formatMoney(currentSurplusAud, 'AUD')}');
    return b.toString();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
