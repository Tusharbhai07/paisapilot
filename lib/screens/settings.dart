import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../finance.dart';
import '../models.dart';
import '../state.dart';
import '../config.dart';
import '../services/bot.dart' show llmConfigFor;
import '../services/llm.dart';
import '../services/openrouter_auth.dart' show pickFreeModel;
import '../rules.dart';
import '../widgets/common.dart';
import '../widgets/lock_gate.dart' show confirmOwner;
import '../widgets/openrouter_signin.dart';
import '../widgets/update_banner.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.p;
    final k = s.activeId; // keys reset fields when the profile changes

    return Scaffold(
      appBar: AppBar(
        title: Text('Settings · ${p.name}'),
      ),
      body: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
        SectionCard(
          title: 'Profile',
          child: Column(children: [
            TextFormField(
              key: ValueKey('$k-name'),
              initialValue: p.name,
              decoration: const InputDecoration(
                  labelText: 'Name', border: OutlineInputBorder(), isDense: true),
              onChanged: (v) {
                p.name = v;
                s.save();
              },
            ),
            const SizedBox(height: 10),
            const Callout(
                'Your pay, tax and super come from your jobs in the Pay tab: add each employer there, with its payslips.'),
            const SizedBox(height: 6),
            NumField(
                key: ValueKey('$k-emerg'),
                label: 'Emergency fund held in Australia',
                prefix: 'A\$ ',
                value: p.emergencyFundAud,
                onChanged: (v) {
                  p.emergencyFundAud = v;
                  s.save();
                }),
            DropdownButtonFormField<BudgetPeriod>(
              key: ValueKey('$k-living-period-${p.livingCostPeriod.name}'),
              value: p.livingCostPeriod,
              decoration: const InputDecoration(labelText: 'Living costs input frequency'),
              items: [for (final period in BudgetPeriod.values)
                DropdownMenuItem(value: period, child: Text(period.label))],
              onChanged: (period) {
                if (period == null) return;
                p.livingCostPeriod = period;
                s.save();
              },
            ),
            NumField(
                key: ValueKey('$k-spend-${p.livingCostPeriod.name}'),
                label: 'Estimated living costs per ${p.livingCostPeriod.unit}',
                decimals: 2,
                prefix: 'A\$ ',
                value: p.livingCostPeriod.fromMonthly(p.monthlyExpenseEstimateAud),
                onChanged: (v) {
                  if (!v.isFinite || v < 0) return;
                  p.monthlyExpenseEstimateAud = p.livingCostPeriod.toMonthly(v);
                  s.save();
                }),
          ]),
        ),
        SectionCard(
          title: 'Accounts',
          trailing: IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'Add account',
            onPressed: () => _editAccount(context, s, null),
          ),
          child: Column(children: [
            for (final a in p.accounts)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(a.name),
                subtitle: Text(
                    '${a.kind.label} · ${a.currency} · opening ${formatMoney(a.openingBalance, a.currency)}'),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => _editAccount(context, s, a),
              ),
          ]),
        ),
        SectionCard(
          title: 'Category budgets (AUD)',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Choose a frequency for each category. Home spending comparisons use monthly equivalents. These budgets are separate from the payday living-cost estimate.'),
            const SizedBox(height: 8),
            for (final c in kCategories.where((c) => !kNonSpending.contains(c)))
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Expanded(child: NumField(
                  key: ValueKey('$k-budget-$c-${p.budgetPeriods[c]?.name}'),
                  label: c,
                  prefix: 'A\$ ',
                  decimals: 2,
                  value: (p.budgetPeriods[c] ?? BudgetPeriod.monthly).fromMonthly(p.budgets[c] ?? 0),
                  onChanged: (v) {
                    if (!v.isFinite) return;
                    if (v <= 0) {
                      p.budgets.remove(c);
                    } else {
                      p.budgets[c] = (p.budgetPeriods[c] ?? BudgetPeriod.monthly).toMonthly(v);
                    }
                    s.save();
                  },
                )),
                const SizedBox(width: 8),
                DropdownButton<BudgetPeriod>(
                  value: p.budgetPeriods[c] ?? BudgetPeriod.monthly,
                  items: [for (final period in BudgetPeriod.values)
                    DropdownMenuItem(value: period, child: Text(period.label))],
                  onChanged: (period) {
                    if (period == null) return;
                    p.budgetPeriods[c] = period;
                    s.save();
                  },
                ),
              ]),
          ]),
        ),
        SectionCard(
          title: 'Exchange rate',
          child: Column(children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Use my own rate'),
              subtitle: Text(s.fxManual
                  ? 'Live updates are off'
                  : 'Live from ${s.fxSource}'),
              value: s.fxManual,
              onChanged: (v) {
                s.fxManual = v;
                s.save();
                if (!v) s.refreshFx();
              },
            ),
            NumField(
              key: ValueKey('fx-${s.fxManual}'),
              label: '1 AUD in INR',
              prefix: '₹ ',
              decimals: 2,
              value: s.audInr,
              onChanged: (v) {
                if (s.fxManual && v > 0) {
                  s.audInr = v;
                  s.fxSource = 'manual';
                  s.save();
                }
              },
            ),
            const Text(
                'Tip: set this to the rate your remittance service actually gives you (after its margin) for the most accurate plans.'),
          ]),
        ),
        SectionCard(
          title: 'AI advisor',
          child: const _AdvisorSettings(),
        ),
        const SectionCard(
          title: 'Security',
          child: _SecuritySettings(),
        ),
        SectionCard(
          title: 'Profiles',
          child: Column(children: [
            for (final pr in s.profiles)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(pr.id == s.activeId
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off),
                title: Text(pr.name),
                subtitle: Text([
                  if (pr.loan.enabled) 'loan',
                  if (pr.home.enabled) 'home goal',
                  '${pr.txns.length} transactions',
                ].join(' · ')),
                onTap: () => s.switchProfile(pr.id),
                trailing: s.profiles.length > 1
                    ? IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _confirmDelete(context, s, pr),
                      )
                    : null,
              ),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.school_outlined),
                  label: const Text('New: loan payoff'),
                  onPressed: () => _newProfile(context, s, true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.home_outlined),
                  label: const Text('New: home goal'),
                  onPressed: () => _newProfile(context, s, false),
                ),
              ),
            ]),
          ]),
        ),
        SectionCard(
          title: 'Backup',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.copy),
              label: const Text('Copy backup to clipboard'),
              onPressed: () async {
                final text = s.exportJson();
                await Clipboard.setData(ClipboardData(text: text));
                // Other apps can read the clipboard: clear it after 2 minutes
                // if it still holds the backup.
                Future.delayed(const Duration(minutes: 2), () async {
                  final now = await Clipboard.getData(Clipboard.kTextPlain);
                  if (now?.text == text) {
                    await Clipboard.setData(const ClipboardData(text: ''));
                  }
                });
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      duration: Duration(seconds: 8),
                      content: Text(
                          'Backup copied, without keys or sign-ins. It holds your financial data: paste it somewhere private (e.g. a note only you can see) within 2 minutes, then the clipboard is cleared.')));
                }
              },
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.content_paste_rounded),
              label: const Text('Restore from copied backup'),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                final text = data?.text?.trim() ?? '';
                if (text.isEmpty) {
                  messenger.showSnackBar(const SnackBar(
                      content: Text('Copy your backup text first (e.g. from WhatsApp), then tap this.')));
                  return;
                }
                try {
                  s.importJson(text);
                  messenger.showSnackBar(
                      const SnackBar(content: Text('Backup restored.')));
                } catch (e) {
                  messenger.showSnackBar(const SnackBar(
                      content: Text('That text is not a PaisaPilot backup. Copy the whole message and try again.')));
                }
              },
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.restore),
              label: const Text('Restore from backup file'),
              onPressed: () => _restore(context, s),
            ),
          ]),
        ),
        const _AboutCard(),
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
              'PaisaPilot is a planning tool, not financial, tax or legal advice. Check rates with your lender and tax questions with a registered tax agent (Australia) or a CA (India).'),
        ),
      ]),
    );
  }

  Future<void> _restore(BuildContext context, AppState s) async {
    final messenger = ScaffoldMessenger.of(context);
    final res = await FilePicker.platform.pickFiles(withData: true);
    if (res == null || res.files.isEmpty) return;
    final f = res.files.first;
    try {
      final text = f.bytes != null
          ? utf8.decode(f.bytes!)
          : await File(f.path!).readAsString();
      s.importJson(text);
      messenger.showSnackBar(const SnackBar(content: Text('Backup restored.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Not a valid backup: $e')));
    }
  }

  Future<void> _newProfile(BuildContext context, AppState s, bool loan) async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(loan ? 'New loan-payoff profile' : 'New home-goal profile'),
        content: TextField(
            controller: c,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Name')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text.trim()),
              child: const Text('Create')),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) s.addProfile(name, loanTemplate: loan);
  }

  Future<void> _confirmDelete(BuildContext context, AppState s, Profile pr) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${pr.name}"?'),
        content: const Text('All its transactions and goals will be removed.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) s.deleteProfile(pr.id);
  }

  Future<void> _editAccount(BuildContext context, AppState s, Account? a) async {
    final name = TextEditingController(text: a?.name ?? '');
    final opening = TextEditingController(
        text: a == null ? '0' : a.openingBalance.toStringAsFixed(0));
    var kind = a?.kind ?? AccountKind.auBank;
    var currency = a?.currency ?? 'AUD';
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(a == null ? 'Add account' : 'Edit account'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name')),
              DropdownButtonFormField<AccountKind>(
                value: kind,
                decoration: const InputDecoration(labelText: 'Type'),
                items: [
                  for (final k in AccountKind.values)
                    DropdownMenuItem(value: k, child: Text(k.label)),
                ],
                onChanged: (v) => setD(() {
                  kind = v ?? kind;
                  if (kind == AccountKind.nre ||
                      kind == AccountKind.nro ||
                      kind == AccountKind.loan) {
                    currency = 'INR';
                  } else if (kind == AccountKind.auBank) {
                    currency = 'AUD';
                  }
                }),
              ),
              DropdownButtonFormField<String>(
                value: currency,
                decoration: const InputDecoration(labelText: 'Currency'),
                items: const [
                  DropdownMenuItem(value: 'AUD', child: Text('AUD')),
                  DropdownMenuItem(value: 'INR', child: Text('INR')),
                ],
                onChanged: (v) => setD(() => currency = v ?? currency),
              ),
              TextField(
                controller: opening,
                keyboardType: const TextInputType.numberWithOptions(
                    decimal: true, signed: true),
                decoration: const InputDecoration(
                    labelText: 'Opening balance',
                    helperText: 'Loans: enter as a negative number'),
              ),
            ]),
          ),
          actions: [
            if (a != null)
              TextButton(
                  onPressed: () => Navigator.pop(ctx, 'delete'),
                  child: const Text('Delete')),
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, 'save'),
                child: const Text('Save')),
          ],
        ),
      ),
    );
    if (result == 'delete' && a != null) {
      s.p.accounts.removeWhere((x) => x.id == a.id);
      s.p.txns.removeWhere((t) => t.accountId == a.id);
      s.save();
    } else if (result == 'save') {
      final ob = double.tryParse(opening.text.replaceAll(',', '')) ?? 0.0;
      final nm = name.text.trim().isEmpty ? kind.label : name.text.trim();
      final acc = a ??
          Account(name: nm, kind: kind, currency: currency, openingBalance: ob);
      if (a == null) {
        s.p.accounts.add(acc);
      } else {
        a
          ..name = nm
          ..kind = kind
          ..currency = currency
          ..openingBalance = ob;
      }
      s.loanAccountChanged(acc); // keeps Plan → Loan in step
      s.save();
    }
  }
}


class _AboutCard extends StatefulWidget {
  const _AboutCard();
  @override
  State<_AboutCard> createState() => _AboutCardState();
}

class _AboutCardState extends State<_AboutCard> {
  String _appStatus = '';
  String _rulesStatus = '';
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = activeRules;
    return SectionCard(
      title: 'Updates',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        KV('App version',
            '$kAppVersion${kIsPlayBuild ? ' (Google Play)' : ''}',
            bold: true),
        if (kIsPlayBuild)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('App updates arrive through the Play Store.'),
          ),
        if (s.update != null && kSelfUpdate)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.system_update),
              label: Text('Version ${s.update!.version} available: view'),
              onPressed: () => showUpdateDetails(context),
            ),
          ),
        if (!kIsPlayBuild)
        OutlinedButton.icon(
          icon: const Icon(Icons.refresh),
          label: const Text('Check for app update'),
          onPressed: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  final msg = await s.checkForUpdate(manual: true);
                  if (mounted) setState(() {
                    _busy = false;
                    _appStatus = msg;
                  });
                },
        ),
        if (_appStatus.isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 4), child: Text(_appStatus)),
        const Divider(height: 24),
        KV('Tax rules', '${r.version} (${s.rulesSource})', bold: true),
        if (r.updated.isNotEmpty) KV('Rules last changed', r.updated),
        if (r.notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(r.notes, style: Theme.of(context).textTheme.bodySmall),
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.gavel_outlined),
          label: const Text('Refresh tax rules'),
          onPressed: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  final msg = await s.refreshRules();
                  if (mounted) setState(() {
                    _busy = false;
                    _rulesStatus = msg;
                  });
                },
        ),
        if (_rulesStatus.isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 4), child: Text(_rulesStatus)),
        const SizedBox(height: 8),
        Text(
          kUpdatesConfigured
              ? 'Source: github.com/$kGithubRepo'
              : 'Updates are off: set kGithubRepo in lib/config.dart and rebuild.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (kUpdatesConfigured)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.privacy_tip_outlined),
              label: const Text('Privacy policy'),
              onPressed: () => launchUrl(Uri.parse(kPrivacyUrl),
                  mode: LaunchMode.externalApplication),
            ),
          ),
      ]),
    );
  }
}


class _AdvisorSettings extends StatefulWidget {
  const _AdvisorSettings();
  @override
  State<_AdvisorSettings> createState() => _AdvisorSettingsState();
}

class _AdvisorSettingsState extends State<_AdvisorSettings> {
  String _status = '';
  bool _testing = false;
  bool _advanced = false;
  int _preset = 0; // bumps to refresh the text fields after a preset tap

  InputDecoration _dec(String label, [String? help]) => InputDecoration(
      labelText: label,
      helperText: help,
      helperMaxLines: 3,
      border: const OutlineInputBorder(),
      isDense: true);

  Future<void> _test(AppState s) async {
    setState(() {
      _testing = true;
      _status = 'Testing…';
    });
    String msg;
    try {
      final r = await Llm.step(llmConfigFor(s), 'You are a connection test.',
          const [LlmMsg('user', 'Reply with just: OK')],
          maxTokens: 400);
      final t = r.text.isEmpty ? '(empty reply)' : r.text;
      msg = 'Connected to ${s.aiName}. Model replied: ${t.length > 60 ? t.substring(0, 60) : t}';
    } catch (e) {
      msg = '$e';
    }
    if (mounted) {
      setState(() {
        _testing = false;
        _status = msg;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final signedIn = s.openRouterKey.trim().isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // ---------------------------------------------- default: OpenRouter
      Row(children: [
        Icon(Icons.hub_outlined, color: cs.primary),
        const SizedBox(width: 8),
        const Expanded(
            child: Text('OpenRouter (recommended)',
                style: TextStyle(fontWeight: FontWeight.w700))),
        if (s.effectiveProvider == 'openrouter')
          const Chip(label: Text('In use'), visualDensity: VisualDensity.compact),
      ]),
      const SizedBox(height: 4),
      const Text(
          'Sign in with your own free OpenRouter account: no API key to copy. Uses free open-source models by default; '
          'better models use your own OpenRouter credit.'),
      const SizedBox(height: 10),
      if (!signedIn)
        FilledButton.icon(
          icon: const Icon(Icons.login),
          label: const Text('Sign in with OpenRouter'),
          onPressed: () async {
            await signInWithOpenRouter(context, s);
            if (mounted) setState(() => _preset++);
          },
        )
      else ...[
        TextFormField(
          key: ValueKey('ormodel-$_preset'),
          initialValue: s.openRouterModel,
          decoration: _dec('Model',
              'Free models end in ":free". Any model on openrouter.ai/models works; paid ones use your credit.'),
          onChanged: (v) {
            s.openRouterModel = v.trim();
            s.save();
          },
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          if (s.aiProvider != 'openrouter')
            FilledButton.tonal(
                onPressed: () {
                  s.aiProvider = 'openrouter';
                  s.save();
                },
                child: const Text('Use OpenRouter')),
          OutlinedButton(
            onPressed: () async {
              final m = await pickFreeModel();
              s.openRouterModel = m;
              s.save();
              if (mounted) setState(() => _preset++);
            },
            child: const Text('Pick the best free model'),
          ),
          TextButton(
            onPressed: () {
              s.openRouterKey = '';
              s.save();
              setState(() => _preset++);
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text(
                      'Signed out. To revoke the key completely, delete "PaisaPilot" at openrouter.ai/settings/keys.')));
            },
            child: const Text('Sign out'),
          ),
        ]),
      ],
      const Divider(height: 28),
      // ------------------------------------- advanced: pasted keys
      InkWell(
        onTap: () => setState(() => _advanced = !_advanced),
        child: Row(children: [
          const Expanded(
              child: Text('Use an API key instead (advanced)',
                  style: TextStyle(fontWeight: FontWeight.w600))),
          Icon(_advanced ? Icons.expand_less : Icons.expand_more),
        ]),
      ),
      if (_advanced) ...[
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'openrouter', label: Text('OpenRouter')),
            ButtonSegment(value: 'local', label: Text('Groq / own server')),
            ButtonSegment(value: 'claude', label: Text('Claude')),
          ],
          selected: {s.aiProvider},
          onSelectionChanged: (v) {
            s.aiProvider = v.first;
            s.save();
            setState(() => _status = '');
          },
        ),
        const SizedBox(height: 12),
        if (s.aiProvider == 'local') ...[
          Wrap(spacing: 8, children: [
            ChoiceChip(
              label: const Text('Groq'),
              selected: s.usingGroq,
              onSelected: (_) {
                s.localBaseUrl = kGroqUrl;
                s.localModel = kGroqModel;
                s.save();
                setState(() {
                  _preset++;
                  _status = '';
                });
              },
            ),
            ChoiceChip(
              label: const Text('My own server'),
              selected: !s.usingGroq,
              onSelected: (_) {
                s.localBaseUrl = '';
                s.localModel = 'qwen3:14b';
                s.save();
                setState(() {
                  _preset++;
                  _status = '';
                });
              },
            ),
          ]),
          const SizedBox(height: 12),
          TextFormField(
            key: ValueKey('localurl-$_preset'),
            initialValue: s.localBaseUrl,
            keyboardType: TextInputType.url,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            validator: (v) => v == null || v.trim().isEmpty || AppState.isSafeAiUrl(v)
                ? null
                : 'Must start with https:// (http:// only for localhost)',
            decoration: _dec('Server address',
                'https:// only, e.g. https://gpu-server.your-tailnet.ts.net. Works with Ollama, vLLM or LM Studio.'),
            onChanged: (v) {
              s.localBaseUrl = v.trim();
              s.save();
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: ValueKey('localmodel-$_preset'),
            initialValue: s.localModel,
            decoration: _dec('Model name',
                s.usingGroq ? 'Any model listed in your Groq console' : 'Exactly as on the server, e.g. qwen3:14b'),
            onChanged: (v) {
              s.localModel = v.trim();
              s.save();
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: ValueKey('localkey-$_preset'),
            initialValue: s.localApiKey,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: _dec(s.usingGroq ? 'Groq API key' : 'Server API key (optional)',
                'Kept in this device\'s secure keychain, never in the app\'s data or backups.'),
            onChanged: (v) {
              s.localApiKey = v.trim();
              s.save();
            },
          ),
        ] else if (s.aiProvider == 'claude') ...[
          TextFormField(
            key: const ValueKey('claudekey'),
            initialValue: s.apiKey,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: _dec('Anthropic API key',
                'Kept in this device\'s secure keychain. Create one at platform.claude.com; usage is billed per question. Claude can also read photos and scans of payslips.'),
            onChanged: (v) {
              s.apiKey = v.trim();
              s.save();
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const ValueKey('claudemodel'),
            initialValue: s.model,
            decoration: _dec('Model'),
            onChanged: (v) {
              s.model = v.trim();
              s.save();
            },
          ),
        ] else
          const Text('OpenRouter uses the sign-in above.'),
      ],
      const SizedBox(height: 12),
      OutlinedButton.icon(
        icon: const Icon(Icons.wifi_tethering),
        label: const Text('Test connection'),
        onPressed: _testing || !s.advisorReady ? null : () => _test(s),
      ),
      if (_status.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 6), child: Text(_status)),
    ]);
  }
}

class _SecuritySettings extends StatelessWidget {
  const _SecuritySettings();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    Widget row(bool ok, String title, String detail) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(ok ? Icons.verified_user_outlined : Icons.warning_amber_rounded,
              color: ok ? Colors.green : cs.error),
          title: Text(title),
          subtitle: Text(detail),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      row(
          s.dataEncrypted,
          s.dataEncrypted ? 'Data encrypted on this device' : 'Data not encrypted',
          s.dataEncrypted
              ? 'AES-256 encryption; the key is in the system keychain.'
              : 'This device\'s keychain isn\'t available, so the data file is stored as before (inside the app\'s private folder).'),
      row(
          s.secretsInKeychain,
          s.secretsInKeychain ? 'Keys in the secure keychain' : 'Keys stored with app data',
          s.secretsInKeychain
              ? 'Sign-ins and API keys are never in the data file or backups.'
              : 'The keychain isn\'t available on this device.'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.lock_outline),
        title: const Text('App lock'),
        subtitle: const Text(
            'Ask for Face ID, Touch ID, fingerprint or your passcode when opening PaisaPilot, and after a minute away.'),
        value: s.appLock,
        onChanged: (v) async {
          final messenger = ScaffoldMessenger.of(context);
          // Prove the lock works before turning it on (or off).
          final ok = await confirmOwner(v ? 'Turn on app lock' : 'Turn off app lock');
          if (!ok) {
            messenger.showSnackBar(const SnackBar(
                content: Text(
                    'Could not confirm it\'s you. Set up a passcode, fingerprint, Face ID or Touch ID on this device first.')));
            return;
          }
          s.appLock = v;
          s.save();
        },
      ),
      if (s.aiConsent.isNotEmpty)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.shield_outlined),
          title: const Text('AI data sharing'),
          subtitle: Text('You agreed for: ${s.aiConsent.map((k) => k.startsWith('local:') ? k.substring(6) : k).join(', ')}. '
              'Withdraw to be asked again before anything is sent.'),
          trailing: TextButton(
              onPressed: () {
                s.aiConsent.clear();
                s.save();
              },
              child: const Text('Withdraw')),
        ),
    ]);
  }
}
