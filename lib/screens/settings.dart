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
import '../services/claude_service.dart';
import '../services/local_llm_service.dart';
import '../rules.dart';
import '../widgets/common.dart';
import '../widgets/tax_breakdown.dart';
import '../widgets/update_banner.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.p;
    final th = s.takeHome;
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
            const SizedBox(height: 6),
            NumField(
                key: ValueKey('$k-salary'),
                label: 'Annual salary (gross)',
                prefix: 'A\$ ',
                value: p.grossSalaryAud,
                onChanged: (v) {
                  p.grossSalaryAud = v;
                  s.save();
                }),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Salary figure includes super'),
              subtitle: const Text('Turn on if your offer says "package" or "incl. super"'),
              value: p.salaryIncludesSuper,
              onChanged: (v) {
                p.salaryIncludesSuper = v;
                s.save();
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text(p.salaryStart == null
                  ? 'Salary already being paid'
                  : 'Salary starts ${p.salaryStart!.day}/${p.salaryStart!.month}/${p.salaryStart!.year}'),
              subtitle: const Text('Tap to set a future start date'),
              trailing: p.salaryStart == null
                  ? null
                  : IconButton(
                      tooltip: 'Already started',
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        p.salaryStart = null;
                        s.save();
                      }),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: p.salaryStart ?? DateTime.now(),
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100),
                );
                if (d != null) {
                  p.salaryStart = d;
                  s.save();
                }
              },
            ),
            NumField(
                key: ValueKey('$k-other'),
                label: 'Other monthly income (tutoring, casual; gross)',
                prefix: 'A\$ ',
                value: p.otherMonthlyIncomeAud,
                onChanged: (v) {
                  p.otherMonthlyIncomeAud = v;
                  s.save();
                }),
            NumField(
                key: ValueKey('$k-emerg'),
                label: 'Emergency fund held in Australia',
                prefix: 'A\$ ',
                value: p.emergencyFundAud,
                onChanged: (v) {
                  p.emergencyFundAud = v;
                  s.save();
                }),
            KV('Estimated take-home after tax',
                '${formatMoney(p.payPeriod.fromMonthly(th.monthlyNet), 'AUD')}/${p.payPeriod.unit}'),
            KV('Tax + Medicare taken out',
                '${formatMoney((th.incomeTax + th.medicare) / 12, 'AUD')}/mo · ${formatMoney(th.incomeTax + th.medicare, 'AUD')}/yr'),
            if (th.taxable > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.calculate_outlined),
                  label: const Text('See how this is worked out'),
                  onPressed: () => showTaxBreakdown(context,
                      annualGross: th.taxable,
                      medicareExempt: p.tax.medicareExempt),
                ),
              ),
            const Divider(height: 24),
            DropdownButtonFormField<BudgetPeriod>(
              key: ValueKey('$k-pay-period-${p.payPeriod.name}'),
              value: p.payPeriod,
              decoration: const InputDecoration(labelText: 'How often are you paid?'),
              items: [for (final period in BudgetPeriod.values)
                DropdownMenuItem(value: period, child: Text(period.label))],
              onChanged: (period) {
                if (period == null) return;
                p.payPeriod = period;
                s.save();
              },
            ),
            NumField(
                key: ValueKey('$k-payslip-${p.payPeriod.name}'),
                label: 'Net pay per ${p.payPeriod.unit} (optional)',
                decimals: 2,
                prefix: 'A\$ ',
                value: p.payPeriod.fromMonthly(p.payslipMonthlyAud),
                onChanged: (v) {
                  if (!v.isFinite) return;
                  p.payslipMonthlyAud = p.payPeriod.toMonthly(v < 0 ? 0.0 : v);
                  s.save();
                }),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: Callout(s.usingPayslip
                  ? 'Every screen now uses ${formatMoney(s.monthlyPay, 'AUD')}/month from your payslip. Set to 0 to go back to the estimate.'
                  : 'Leave at 0 to use estimated pay. Enter the net amount for your selected pay frequency; monthly plans are converted automatically.'),
            ),
            const SizedBox(height: 6),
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
                await Clipboard.setData(ClipboardData(text: s.exportJson()));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text(
                          'Backup copied (API key excluded). Paste it into a note or email to yourself.')));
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
      if (a == null) {
        s.p.accounts.add(Account(
            name: nm, kind: kind, currency: currency, openingBalance: ob));
      } else {
        a
          ..name = nm
          ..kind = kind
          ..currency = currency
          ..openingBalance = ob;
      }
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
  int _preset = 0; // bumps to refresh the text fields after a preset tap

  InputDecoration _dec(String label, [String? help]) => InputDecoration(
      labelText: label,
      helperText: help,
      helperMaxLines: 3,
      border: const OutlineInputBorder(),
      isDense: true);

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final local = s.aiProvider == 'local';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'local', label: Text('Free (Groq / own server)')),
          ButtonSegment(value: 'claude', label: Text('Claude API (paid)')),
        ],
        selected: {s.aiProvider},
        onSelectionChanged: (v) {
          s.aiProvider = v.first;
          s.save();
          setState(() => _status = '');
        },
      ),
      const SizedBox(height: 12),
      if (local) ...[
        Wrap(spacing: 8, children: [
          ChoiceChip(
            label: const Text('Groq (free)'),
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
        if (s.usingGroq)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
                'Free: create an API key at console.groq.com/keys and paste it below. Each person should use their own key.'),
          ),
        TextFormField(
          key: ValueKey('localurl-$_preset'),
          initialValue: s.localBaseUrl,
          keyboardType: TextInputType.url,
          decoration: _dec('Server address',
              'e.g. https://gpu-server.your-tailnet.ts.net (from "tailscale serve"). Works with Ollama, vLLM or LM Studio.'),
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
          decoration: s.usingGroq
              ? _dec('Groq API key', 'Stored only on this phone.')
              : _dec('Server API key (optional)', 'Only if you set one on vLLM / LM Studio.'),
          onChanged: (v) {
            s.localApiKey = v.trim();
            s.save();
          },
        ),
      ] else ...[
        TextFormField(
          key: const ValueKey('claudekey'),
          initialValue: s.apiKey,
          obscureText: true,
          decoration: _dec('Anthropic API key',
              'Stored only on this phone. Create one at platform.claude.com; usage is billed per question.'),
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
      ],
      const SizedBox(height: 8),
      OutlinedButton.icon(
        icon: const Icon(Icons.wifi_tethering),
        label: const Text('Test connection'),
        onPressed: _testing
            ? null
            : () async {
                setState(() {
                  _testing = true;
                  _status = 'Testing…';
                });
                String msg;
                try {
                  const hello = [ChatMsg('user', 'Reply with just: OK')];
                  final r = local
                      ? await LocalLlmService.chat(
                          baseUrl: s.localBaseUrl,
                          model: s.localModel,
                          apiKey: s.localApiKey,
                          system: 'You are a connection test.',
                          history: hello,
                          maxTokens: 400)
                      : await ClaudeService.chat(
                          apiKey: s.apiKey,
                          model: s.model,
                          system: 'You are a connection test.',
                          history: hello);
                  msg = 'Connected. Model replied: ${r.length > 60 ? r.substring(0, 60) : r}';
                } catch (e) {
                  msg = '$e';
                }
                if (mounted) {
                  setState(() {
                    _testing = false;
                    _status = msg;
                  });
                }
              },
      ),
      if (_status.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 6), child: Text(_status)),
    ]);
  }
}
