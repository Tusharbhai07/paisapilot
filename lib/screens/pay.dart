import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../finance.dart';
import '../main.dart' show ProfileMenu;
import '../models.dart';
import '../pay.dart';
import '../rules.dart';
import '../services/payslip_reader.dart';
import '../services/reminders.dart';
import '../state.dart';
import '../widgets/common.dart';

String _aud(double v) => formatMoney(v, 'AUD');

/// The Pay tab: jobs, payslips, tax-free income and super. Every pay, tax
/// and super figure in the app comes from here.
class PayScreen extends StatelessWidget {
  const PayScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Pay & super'),
          actions: const [ProfileMenu(), SizedBox(width: 8)],
        ),
        body: const PayView(),
      );
}

/// Employers, payslips, tax-free income and super for the active profile.
class PayView extends StatelessWidget {
  const PayView({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.p;
    final now = DateTime.now();
    final fy = fyStartYearFor(now);
    final py = payYear(p, fy, now);
    final issues = payIssues(p, fy, now);
    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      _UploadCard(issues: issues),
      if (p.employers.isNotEmpty)
        _YearCard(py: py, fyLabel: 'FY $fy-${(fy + 1).toString().substring(2)}'),
      SectionCard(
        title: 'Employers',
        trailing: TextButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Add'),
          onPressed: () => openEmployerEditor(context, null),
        ),
        child: p.employers.isEmpty
            ? const Text(
                'Add each job, like the employers listed in myGov → ATO → Employment → Income statements. Uploading a payslip adds its employer for you.')
            : Column(children: [
                for (final j in py.jobs) _EmployerTile(job: j),
              ]),
      ),
      _TaxFreeCard(py: py),
      _SuperCard(py: py),
    ]);
  }
}

// ------------------------------------------------------------ upload card
class _UploadCard extends StatelessWidget {
  final List<PayIssue> issues;
  const _UploadCard({required this.issues});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.p;
    final cs = Theme.of(context).colorScheme;
    final fg = cs.onPrimaryContainer;
    final now = DateTime.now();
    Payslip? last;
    for (final x in p.payslips) {
      if (last == null || x.payDate.isAfter(last.payDate)) last = x;
    }
    (Employer, DateTime)? next;
    for (final e in p.employers) {
      if (!e.active) continue;
      final d = nextPayday(e, now);
      if (d != null && (next == null || d.isBefore(next.$2))) next = (e, d);
    }
    final lastEmployer = last == null ? null : p.employerById(last.employerId);
    final status = <String>[
      if (last != null)
        'Last payslip: ${shortDate(last.payDate, now)}${lastEmployer == null ? '' : ' (${lastEmployer.name})'}',
      if (next != null) 'Next payday: ${dayDate(next.$2)} (${next.$1.name})',
    ];
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      color: cs.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.receipt_long_rounded, color: fg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                  p.payslips.isEmpty ? 'Upload your payslips' : 'Payslips',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700, color: fg)),
            ),
          ]),
          const SizedBox(height: 8),
          Text(
            p.payslips.isEmpty
                ? 'Strongly recommended. Payslips make every number here exact: pay, tax withheld and super for each job. Pick one or many files at once (PDF, or photos with Claude). PaisaPilot reads them, skips any it already has and tells you if a pay is missing.'
                : status.join('\n'),
            style: TextStyle(color: fg),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              icon: const Icon(Icons.upload_file_rounded),
              label: const Text('Upload payslips'),
              onPressed: () => uploadPayslips(context),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.edit_note_rounded),
              label: const Text('Type one in'),
              onPressed: () => addPayslipManually(context),
            ),
          ]),
          if (!s.advisorReady) ...[
            const SizedBox(height: 10),
            Text(
                'Reading payslips uses the AI service in Settings → AI advisor (a free Groq key works). Without one, type payslips in.',
                style: TextStyle(color: fg, fontSize: 12)),
          ],
          if (issues.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final i in issues.take(6))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Callout(i.message, warning: true),
              ),
            if (issues.length > 6)
              Text('and ${issues.length - 6} more',
                  style: TextStyle(color: fg, fontSize: 12)),
          ] else if (p.payslips.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Callout(
                'All good: no missing pays since your first payslip this year, and no duplicates.'),
          ],
        ]),
      ),
    );
  }
}

// -------------------------------------------------------------- year card
class _YearCard extends StatelessWidget {
  final PayYear py;
  final String fyLabel;
  const _YearCard({required this.py, required this.fyLabel});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final small = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: cs.onSurfaceVariant);
    return SectionCard(
      title: '$fyLabel so far',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        StatRow([
          Stat('Earned (gross)', _aud(py.gross)),
          Stat('Tax taken from pay', _aud(py.tax),
              sub: py.gross > 0
                  ? '${(py.tax / py.gross * 100).toStringAsFixed(1)}% of gross'
                  : null),
          Stat('In hand', _aud(py.net), color: cs.primary),
        ]),
        const SizedBox(height: 10),
        if (py.taxFreeIncome > 0)
          KV('Tax-free income (in hand, not taxed)', _aud(py.taxFreeIncome)),
        KV('Employer super', _aud(py.superPaid)),
        if (py.asOf != null) KV('Figures up to', shortDate(py.asOf!)),
        const Divider(height: 20),
        KV('Whole year, projected', '${_aud(py.gross + py.projGross)} gross',
            bold: true),
        KV('Tax taken from pay, projected', _aud(py.tax + py.projTax)),
        Builder(builder: (context) {
          final est = AppScope.of(context).auEstimate(py.fy);
          return Column(children: [
            KV('Tax you owe for the year (estimate)', _aud(est.liability)),
            KV(est.refund >= 0 ? 'Difference: likely refund' : 'Difference: likely to owe',
                _aud(est.refund.abs()),
                bold: true),
          ]);
        }),
        const SizedBox(height: 6),
        Text(
            'Projection: each job\'s usual pay × the paydays left before 30 June. Tax taken from pay is what your employers withhold; tax you owe is worked out from your income. The difference is your refund (details in Tax → Australia).',
            style: small),
        const SizedBox(height: 10),
        const Callout(
            'Cross-check in myGov → ATO → Employment → Income statements: each employer\'s gross and tax there should match the figures below. Employers report every payday, so allow a few days.'),
      ]),
    );
  }
}

// ---------------------------------------------------------- employer tile
class _EmployerTile extends StatelessWidget {
  final EmployerYear job;
  const _EmployerTile({required this.job});

  static String _sourceLine(EmployerYear j) => switch (j.source) {
        'payslips' =>
          'From ${j.slips.length} payslip${j.slips.length == 1 ? '' : 's'}, up to ${shortDate(j.asOf!)}',
        'myGov' => 'From myGov, as of ${shortDate(j.asOf!)}',
        _ =>
          'No figures yet: upload a payslip, or add the year-to-date from myGov (Edit).',
      };

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final e = job.employer;
    final cs = Theme.of(context).colorScheme;
    final small = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: cs.onSurfaceVariant);
    final next = e.active ? nextPayday(e, DateTime.now()) : null;
    final tags = [
      e.frequency.label,
      if (e.taxFree) 'tax-free',
      if (!e.active) 'ended',
      if (next != null) 'next payday ${dayDate(next)}',
    ].join(' · ');

    // myGov against payslips at the same date.
    String? mismatch;
    if (e.atoFy == job.fy && e.atoGross > 0 && e.atoAsOf != null) {
      final at = payslipTotalsAt(e, s.p.payslips, job.fy, e.atoAsOf!);
      if (at != null) {
        final dg = e.atoGross - at.$1;
        final dt = e.atoTax - at.$2;
        if (dg.abs() > 1 || (!e.taxFree && dt.abs() > 1)) {
          mismatch =
              'myGov (${shortDate(e.atoAsOf!)}) shows ${_aud(e.atoGross)} gross and ${_aud(e.atoTax)} tax, but your payslips up to that date add up to ${_aud(at.$1)} and ${_aud(at.$2)}. ${dg > 0 ? 'A payslip may be missing.' : 'myGov may not have caught up yet; if it lasts, ask ${e.name}\'s payroll.'}';
        }
      }
    }

    // Usual tax per pay against the ATO tables.
    String? taxWarning;
    if (!e.taxFree && job.usual.gross > 0) {
      final want = expectedWithholding(job.usual.gross, e.frequency,
          threshold: e.claimsThreshold, medicareExempt: s.p.tax.medicareExempt);
      if (taxLooksWrong(job.usual.tax, want)) {
        taxWarning =
            'Usual tax ${_aud(job.usual.tax)} a pay looks unusual: the ATO tables give about ${_aud(want)} on ${_aud(job.usual.gross)} ${e.frequency.label.toLowerCase()}${e.claimsThreshold ? '' : ' without the tax-free threshold'}. Check your payslip, or the tax-free threshold setting (Edit).';
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SizedBox(height: 8),
              Text(e.name,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              Text(tags, style: small),
            ]),
          ),
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => openEmployerEditor(context, e),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(right: 8, top: 4),
          child: Column(children: [
            KV(e.taxFree ? 'Received so far' : 'Gross so far', _aud(job.gross)),
            if (!e.taxFree) KV('Tax taken from pay', _aud(job.tax)),
            if (!e.taxFree)
              KV('Super', job.superKnown ? _aud(job.superPaid) : 'not on payslips yet'),
            KV('In hand', _aud(job.net)),
            if (job.usual.gross > 0 || job.usual.net > 0)
              KV('Usual pay',
                  '${_aud(job.usual.gross)} gross · ${_aud(job.usual.net)} in hand'),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(_sourceLine(job), style: small),
            ),
          ]),
        ),
        if (mismatch != null)
          Padding(
            padding: const EdgeInsets.only(top: 8, right: 8),
            child: Callout(mismatch, warning: true),
          ),
        if (taxWarning != null)
          Padding(
            padding: const EdgeInsets.only(top: 8, right: 8),
            child: Callout(taxWarning, warning: true),
          ),
        if (job.slips.isNotEmpty)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: const EdgeInsets.only(right: 8),
              title: Text('Payslips this year (${job.slips.length})',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              children: [
                for (final x in job.slips.reversed) _PayslipRow(slip: x, employer: e),
              ],
            ),
          ),
      ]),
    );
  }
}

class _PayslipRow extends StatelessWidget {
  final Payslip slip;
  final Employer employer;
  const _PayslipRow({required this.slip, required this.employer});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final x = slip;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
          x.verified ? Icons.verified_rounded : Icons.edit_note_rounded,
          color: x.verified ? cs.primary : cs.onSurfaceVariant,
          size: 20),
      title: Text('${dayDate(x.payDate)} · ${_aud(x.gross)} gross'),
      subtitle: Text([
        if (!employer.taxFree) 'tax ${_aud(x.tax)}',
        'in hand ${_aud(x.net)}',
        if (x.superAmt > 0) 'super ${_aud(x.superAmt)}',
        if (x.fileName.isNotEmpty) x.fileName,
      ].join(' · ')),
      trailing: IconButton(
        tooltip: 'Delete payslip',
        icon: const Icon(Icons.delete_outline),
        onPressed: () {
          final list = s.p.payslips;
          final i = list.indexOf(x);
          if (i < 0) return;
          list.removeAt(i);
          s.save();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Payslip for ${dayDate(x.payDate)} deleted'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () {
                list.insert(i <= list.length ? i : list.length, x);
                s.save();
              },
            ),
          ));
        },
      ),
    );
  }
}

// --------------------------------------------------------- tax-free income
class _TaxFreeCard extends StatelessWidget {
  final PayYear py;
  const _TaxFreeCard({required this.py});

  @override
  Widget build(BuildContext context) {
    final free = py.untaxed.toList();
    final allowances = py.taxed.fold(0.0, (a, j) => a + j.taxFreeAllowances);
    return SectionCard(
      title: 'Tax-free income',
      trailing: TextButton.icon(
        icon: const Icon(Icons.add),
        label: const Text('Add'),
        onPressed: () => openEmployerEditor(context, null, taxFree: true),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (free.isEmpty && allowances == 0)
          const Text(
              'Income that isn\'t taxed, such as a research scholarship stipend. It counts towards money in hand but not towards taxable income. Add it here, or tick "Tax-free income" on an employer.'),
        for (final j in free)
          KV('${j.employer.name}${j.employer.active ? '' : ' (ended)'}',
              '${_aud(j.gross)} so far'),
        if (allowances > 0)
          KV('Tax-free allowances in your pay', _aud(allowances)),
        if (free.isNotEmpty || allowances > 0) ...[
          const Divider(),
          KV('Total tax-free this year', _aud(py.taxFreeIncome), bold: true),
        ],
      ]),
    );
  }
}

// ------------------------------------------------------------------ super
class _SuperCard extends StatelessWidget {
  final PayYear py;
  const _SuperCard({required this.py});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.p;
    final cs = Theme.of(context).colorScheme;
    final small = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: cs.onSurfaceVariant);
    final total = p.superFunds.fold(0.0, (a, f) => a + f.balance);
    final pct = '${(activeRules.superRate * 100).toStringAsFixed(0)}%';
    final jobs = py.taxed.where((j) => j.gross > 0 || j.superKnown).toList();
    return SectionCard(
      title: 'Super',
      trailing: TextButton.icon(
        icon: const Icon(Icons.add),
        label: const Text('Fund'),
        onPressed: () => _editFund(context, null),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (p.superFunds.isEmpty)
          const Text(
              'Add your super fund and its balance, from the fund\'s app or myGov → ATO → Super.')
        else ...[
          for (final f in p.superFunds)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(f.name),
              subtitle: Text(f.asOf == null
                  ? 'Tap to set the balance date'
                  : 'Balance as of ${shortDate(f.asOf!)}'),
              trailing: Text(_aud(f.balance),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              onTap: () => _editFund(context, f),
            ),
          if (p.superFunds.length > 1) KV('Total balance', _aud(total), bold: true),
        ],
        if (jobs.isNotEmpty) ...[
          const Divider(height: 24),
          Text('Paid by each employer this year',
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          for (final j in jobs) ...[
            KV(j.employer.name, j.superKnown ? _aud(j.superPaid) : 'not shown yet'),
            if (j.superKnown && j.gross > 0)
              Text(
                  '${(j.superPaid / j.gross * 100).toStringAsFixed(1)}% of gross · expected about ${_aud(j.expectedSuper)} at $pct${j.employer.superFund.isEmpty ? '' : ' · into ${j.employer.superFund}'}',
                  style: small),
            if (j.superKnown && j.gross > 0 && j.superPaid < j.expectedSuper * 0.9)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Callout(
                    '${j.employer.name} has paid ${_aud(j.expectedSuper - j.superPaid)} less than $pct of your pay. That is fine if part of it is overtime (no super is due on overtime); otherwise check your fund and ask payroll.',
                    warning: true),
              ),
          ],
          KV('Employer super this year, projected',
              _aud(py.superPaid + py.projSuper),
              bold: true),
        ],
        const SizedBox(height: 8),
        const Callout(
            'Since 1 July 2026 (Payday Super), employers must get your super into your fund within 7 business days of each payday. If a payslip shows super that your fund doesn\'t within a couple of weeks, ask payroll.'),
        if (p.tax.auTempResident) ...[
          const SizedBox(height: 8),
          Text(
              'Leaving Australia for good on a temporary visa? After your visa ends and you have left, you can claim your super as a Departing Australia Superannuation Payment (DASP). It is taxed, usually at 35%.',
              style: small),
        ],
        const SizedBox(height: 8),
        Text(
            'Linking directly to your fund and the ATO is planned. For now, update the balance every few months.',
            style: small),
      ]),
    );
  }
}

Future<void> _editFund(BuildContext context, SuperFund? f) async {
  final s = AppScope.of(context);
  final name = TextEditingController(text: f?.name ?? '');
  final bal = TextEditingController(
      text: f == null || f.balance == 0 ? '' : f.balance.toStringAsFixed(2));
  var asOf = f?.asOf ?? dateOnly(DateTime.now());
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text(f == null ? 'Add super fund' : 'Super fund'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: name,
              decoration:
                  const InputDecoration(labelText: 'Fund (e.g. AustralianSuper)'),
            ),
            TextField(
              controller: bal,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration:
                  const InputDecoration(labelText: 'Balance', prefixText: 'A\$ '),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text('As of ${shortDate(asOf)}'),
              onTap: () async {
                final d = await showDatePicker(
                  context: ctx,
                  initialDate: asOf,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(),
                );
                if (d != null) setD(() => asOf = d);
              },
            ),
          ]),
        ),
        actions: [
          if (f != null)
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
  if (r == 'delete' && f != null) {
    s.p.superFunds.removeWhere((x) => x.id == f.id);
    s.save();
  } else if (r == 'save') {
    final b = double.tryParse(bal.text.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
    final n = name.text.trim().isEmpty ? 'Super fund' : name.text.trim();
    if (f == null) {
      s.p.superFunds.add(SuperFund(name: n, balance: b, asOf: asOf));
    } else {
      f
        ..name = n
        ..balance = b
        ..asOf = asOf;
    }
    s.save();
  }
}

// ---------------------------------------------------------------- uploads
/// Pick one or many payslip files, read them with the AI, then review them.
Future<void> uploadPayslips(BuildContext context) async {
  final s = AppScope.of(context);
  if (!s.advisorReady) {
    final manual = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set up the AI service first'),
        content: const Text(
            'PaisaPilot reads payslips with the AI service in Settings → AI advisor. A free Groq key is enough (console.groq.com/keys). You can type a payslip in instead.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false), child: const Text('OK')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Type one in')),
        ],
      ),
    );
    if (manual == true && context.mounted) await addPayslipManually(context);
    return;
  }
  final res = await FilePicker.platform.pickFiles(
    allowMultiple: true,
    type: FileType.custom,
    allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg', 'webp', 'txt'],
    withData: true,
  );
  if (res == null || res.files.isEmpty || !context.mounted) return;
  final status = ValueNotifier<String>('Reading payslips…');
  final navigator = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(children: [
          const SizedBox(
              width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
          const SizedBox(width: 16),
          Expanded(
            child: ValueListenableBuilder<String>(
              valueListenable: status,
              builder: (context, v, child) => Text(v),
            ),
          ),
        ]),
      ),
    ),
  );
  final drafts = <PayslipDraft>[];
  final files = res.files;
  for (var i = 0; i < files.length; i++) {
    status.value = 'Reading ${files[i].name} (${i + 1} of ${files.length})…';
    drafts.addAll(await PayslipReader.read(s, files[i],
        onStatus: (m) => status.value = m));
  }
  navigator.pop();
  if (!context.mounted) return;
  reviewDrafts(s.p, drafts, DateTime.now());
  await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PayslipReviewScreen(drafts: drafts)));
}

/// Type a payslip in by hand.
Future<void> addPayslipManually(BuildContext context) async {
  final s = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final d = PayslipDraft(
    fileName: '',
    employerName: s.p.employers.length == 1 ? s.p.employers.first.name : '',
    payDate: dateOnly(DateTime.now()),
  );
  final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      fullscreenDialog: true, builder: (_) => PayslipEditor(draft: d)));
  if (ok != true) return;
  reviewDrafts(s.p, [d], DateTime.now());
  if (d.duplicate) {
    messenger.showSnackBar(const SnackBar(
        content: Text('You already have a payslip for that pay date.')));
    return;
  }
  if (!d.include) {
    messenger.showSnackBar(SnackBar(
        content: Text(d.problems.isNotEmpty
            ? d.problems.first
            : 'Choose an employer, a pay date and the amounts.')));
    return;
  }
  s.addPayslips([d]);
  messenger.showSnackBar(const SnackBar(content: Text('Payslip added.')));
}

// ----------------------------------------------------------------- review
class PayslipReviewScreen extends StatefulWidget {
  final List<PayslipDraft> drafts;
  const PayslipReviewScreen({super.key, required this.drafts});
  @override
  State<PayslipReviewScreen> createState() => _PayslipReviewScreenState();
}

class _PayslipReviewScreenState extends State<PayslipReviewScreen> {
  List<PayslipDraft> get drafts => widget.drafts;

  Future<void> _edit(PayslipDraft d) async {
    final s = AppScope.of(context);
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
        fullscreenDialog: true, builder: (_) => PayslipEditor(draft: d)));
    if (ok != true || !mounted) return;
    reviewDrafts(s.p, drafts, DateTime.now());
    // Fixed by hand: include it, unless it is still a repeat.
    if (!d.duplicate) d.choice = true;
    setState(() {});
  }

  void _save() {
    final s = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final n = s.addPayslips(drafts);
    final skipped = drafts.length - n;
    final now = DateTime.now();
    final issues = payIssues(s.p, fyStartYearFor(now), now);
    final msg = StringBuffer('Added $n payslip${n == 1 ? '' : 's'}');
    if (skipped > 0) msg.write(', skipped $skipped');
    msg.write(issues.isEmpty
        ? '. Everything is in order.'
        : '. ${issues.length} pay${issues.length == 1 ? '' : 's'} may be missing: see Pay & super.');
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: Text(msg.toString())));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final small = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: cs.onSurfaceVariant);
    int count(DraftStatus st) => drafts.where((d) => d.status == st).length;
    final adding = drafts.where((d) => d.include).length;
    final dup = count(DraftStatus.duplicate);
    final check = count(DraftStatus.check);
    final err = count(DraftStatus.error);
    return Scaffold(
      appBar: AppBar(title: const Text('Check your payslips')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        Text(
          [
            '${drafts.length} found',
            if (dup > 0) '$dup duplicate${dup == 1 ? '' : 's'}',
            if (check > 0) '$check to check',
            if (err > 0) '$err couldn\'t be read',
          ].join(' · '),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        Text(
            'Ticked payslips are added; duplicates are left out. Tap a payslip to fix anything that was read wrongly.',
            style: small),
        const SizedBox(height: 10),
        for (final d in drafts)
          _DraftCard(
            draft: d,
            onTap: d.error == null ? () => _edit(d) : null,
            onToggle: (v) => setState(() => d.choice = v),
          ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: adding == 0 ? null : _save,
            child: Text(adding == 0
                ? 'Nothing to add'
                : 'Add $adding payslip${adding == 1 ? '' : 's'}'),
          ),
        ),
      ),
    );
  }
}

class _DraftCard extends StatelessWidget {
  final PayslipDraft draft;
  final VoidCallback? onTap;
  final ValueChanged<bool> onToggle;
  const _DraftCard(
      {required this.draft, required this.onTap, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = draft;
    final cs = Theme.of(context).colorScheme;
    final small = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: cs.onSurfaceVariant);
    final (label, color, icon) = switch (d.status) {
      DraftStatus.ok => ('Looks right', cs.primary, Icons.check_circle_rounded),
      DraftStatus.check => ('Check this', cs.tertiary, Icons.error_outline_rounded),
      DraftStatus.duplicate => ('Duplicate', cs.onSurfaceVariant, Icons.copy_rounded),
      DraftStatus.error => ('Couldn\'t read', cs.error, Icons.cancel_rounded),
    };
    final emp = d.employerId == null ? null : s.p.employerById(d.employerId!);
    final who = emp?.name ??
        (d.employerName.isEmpty ? 'Unknown employer' : d.employerName);
    final when = d.payDate == null
        ? 'no pay date'
        : '${dayDate(d.payDate!)} ${d.payDate!.year}';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(d.fileName,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
              ),
              if (d.error == null)
                Checkbox(
                  value: d.include,
                  onChanged: d.blocked ? null : (v) => onToggle(v ?? false),
                ),
            ]),
            if (d.error != null)
              Text(d.error!)
            else ...[
              Text('$who · $when',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                  'Gross ${_aud(d.gross)} · tax ${_aud(d.tax)} · net ${_aud(d.net)}${d.superAmt > 0 ? ' · super ${_aud(d.superAmt)}' : ''}${d.taxFree > 0 ? ' · tax-free ${_aud(d.taxFree)}' : ''}'),
              if (d.ytdGross != null)
                Text(
                    'Year to date: ${_aud(d.ytdGross!)} gross${d.ytdTax != null ? ' · ${_aud(d.ytdTax!)} tax' : ''}',
                    style: small),
              if (d.verified)
                Text('Every amount was found in the file',
                    style: TextStyle(color: cs.primary, fontSize: 12)),
              for (final m in d.problems)
                Text('• $m', style: TextStyle(color: cs.error, fontSize: 12)),
              for (final m in d.notes) Text('• $m', style: small),
            ],
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- editors
class _DateTile extends StatelessWidget {
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime> onPick;
  const _DateTile(
      {required this.label, required this.value, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final v = value;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.event),
      title: Text(v == null ? '$label: not set' : '$label: ${dayDate(v)} ${v.year}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        final now = DateTime.now();
        final first = DateTime(now.year - 6);
        final last = DateTime(now.year + 2, 12, 31);
        final init = v == null || v.isBefore(first) || v.isAfter(last) ? now : v;
        final d = await showDatePicker(
            context: context, initialDate: init, firstDate: first, lastDate: last);
        if (d != null) onPick(d);
      },
    );
  }
}

/// Opens the employer form; saves or deletes when it closes.
Future<void> openEmployerEditor(BuildContext context, Employer? e,
    {bool taxFree = false}) async {
  final s = AppScope.of(context);
  final work = e == null
      ? Employer(name: '', taxFree: taxFree)
      : Employer.fromJson(e.toJson());
  final r = await Navigator.of(context).push<String>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => EmployerEditor(employer: work, isNew: e == null)));
  if (r == 'delete' && e != null) {
    s.deleteEmployer(e.id);
    return;
  }
  if (r != 'save') return;
  if (work.name.isEmpty) work.name = work.taxFree ? 'Tax-free income' : 'Employer';
  final i = e == null ? -1 : s.p.employers.indexWhere((x) => x.id == e.id);
  if (i >= 0) {
    s.p.employers[i] = work;
  } else {
    s.p.employers.add(work);
  }
  s.save();
  s.syncReminders();
  if (work.active && work.remind && work.payDate != null) {
    await Reminders.requestPermission();
  }
}

class EmployerEditor extends StatefulWidget {
  final Employer employer; // a working copy, changed in place
  final bool isNew;
  const EmployerEditor({super.key, required this.employer, required this.isNew});
  @override
  State<EmployerEditor> createState() => _EmployerEditorState();
}

class _EmployerEditorState extends State<EmployerEditor> {
  late final TextEditingController _name =
      TextEditingController(text: widget.employer.name);
  late final TextEditingController _abn =
      TextEditingController(text: widget.employer.abn);
  late final TextEditingController _fund =
      TextEditingController(text: widget.employer.superFund);

  Employer get e => widget.employer;
  int _rev = 0; // refreshes the pay fields after an estimate
  // Tax withheld is worked out from gross (ATO tables) until the user types
  // their own figure from a payslip.
  late bool _autoTax = e.taxPerPay == 0 || e.taxPerPay == _expectedTax();

  bool get _exempt => AppScope.of(context).p.tax.medicareExempt;

  double _expectedTax() => e.taxFree
      ? 0.0
      : expectedWithholding(e.grossPerPay, e.frequency,
          threshold: e.claimsThreshold, medicareExempt: _exempt);

  /// Fills in tax and net from gross while tax is automatic.
  void _recalc() {
    if (!_autoTax || e.grossPerPay <= 0) return;
    final t = _expectedTax();
    e
      ..taxPerPay = t
      ..netPerPay = ((e.grossPerPay - t) * 100).round() / 100;
  }

  @override
  void dispose() {
    _name.dispose();
    _abn.dispose();
    _fund.dispose();
    super.dispose();
  }

  /// No payslip yet (e.g. a job that starts later): work out one pay from
  /// the annual salary in the offer.
  Future<void> _estimate() async {
    final medicareExempt = AppScope.of(context).p.tax.medicareExempt;
    final ctl = TextEditingController();
    var withSuper = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Pay from your salary'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: ctl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Annual salary (gross)', prefixText: 'A\$ '),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: withSuper,
              onChanged: (v) => setD(() => withSuper = v ?? false),
              title: const Text('Includes super ("package")'),
            ),
            const Text(
                'Tax is estimated with the PAYG tables. Your first payslip replaces these numbers.',
                style: TextStyle(fontSize: 12)),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Use')),
          ],
        ),
      ),
    );
    final annual =
        double.tryParse(ctl.text.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
    if (ok != true || annual <= 0 || !mounted) return;
    final u = estimatePerPay(annual, e.frequency,
        includesSuper: withSuper,
        medicareExempt: medicareExempt,
        threshold: e.claimsThreshold);
    setState(() {
      e
        ..grossPerPay = u.gross
        ..taxPerPay = e.taxFree ? 0.0 : u.tax
        ..netPerPay = e.taxFree ? u.gross : u.net
        ..superPerPay = e.taxFree ? 0.0 : u.superAmt;
      _autoTax = true;
      _rev++;
    });
  }

  /// myGov figures belong to one financial year: starting a new year's
  /// figures clears last year's.
  void _stampAto(int fy) {
    if (e.atoFy != fy) {
      e
        ..atoFy = fy
        ..atoGross = 0
        ..atoTax = 0
        ..atoSuper = 0
        ..atoAsOf = dateOnly(DateTime.now());
      setState(() {});
    }
    e.atoAsOf ??= dateOnly(DateTime.now());
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${e.name.isEmpty ? 'this employer' : e.name}?'),
        content: const Text('Its payslips are deleted too.'),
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
    if (ok == true && mounted) Navigator.pop(context, 'delete');
  }

  void _save() {
    e
      ..name = _name.text.trim()
      ..abn = _abn.text.trim()
      ..superFund = _fund.text.trim();
    Navigator.pop(context, 'save');
  }

  @override
  Widget build(BuildContext context) {
    final fy = fyStartYearFor(DateTime.now());
    final cs = Theme.of(context).colorScheme;
    final small = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: cs.onSurfaceVariant);
    final heading = Theme.of(context).textTheme.titleSmall;
    final thisYear = e.atoFy == fy;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isNew
            ? (e.taxFree ? 'Add tax-free income' : 'Add employer')
            : 'Edit ${e.taxFree ? 'income' : 'employer'}'),
        actions: [
          if (!widget.isNew)
            IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline),
                onPressed: _delete),
          TextButton(onPressed: _save, child: const Text('Save')),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        TextField(
          controller: _name,
          decoration: InputDecoration(
              labelText: e.taxFree ? 'Name (e.g. RTP scholarship)' : 'Employer name',
              border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        if (!e.taxFree)
          TextField(
            controller: _abn,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
                labelText: 'ABN (optional, printed on payslips)',
                border: OutlineInputBorder()),
          ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: e.taxFree,
          onChanged: (v) => setState(() => e.taxFree = v ?? false),
          title: const Text('Tax-free income'),
          subtitle: const Text(
              'For example a research scholarship stipend. Not taxed and not part of your taxable income.'),
        ),
        if (!e.taxFree)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: e.claimsThreshold,
            onChanged: (v) => setState(() {
              e.claimsThreshold = v;
              _recalc();
            }),
            title: const Text('Tax-free threshold claimed at this job'),
            subtitle: const Text(
                'Ticked on the TFN declaration you gave this employer. Usually on for your main job only; a second job withholds more tax.'),
          ),
        const SizedBox(height: 4),
        Text('Paid', style: heading),
        const SizedBox(height: 6),
        SegmentedButton<PayFrequency>(
          segments: [
            for (final f in PayFrequency.values)
              ButtonSegment(value: f, label: Text(f.label)),
          ],
          selected: {e.frequency},
          onSelectionChanged: (v) => setState(() {
            e.frequency = v.first;
            _recalc();
          }),
        ),
        _DateTile(
            label: 'A payday',
            value: e.payDate,
            onPick: (d) => setState(() => e.payDate = dateOnly(d))),
        Text(
            'Any recent or upcoming payday. The others follow from how often you are paid.',
            style: small),
        _DateTile(
            label: 'Job starts on',
            value: e.startDate,
            onPick: (d) => setState(() => e.startDate = dateOnly(d))),
        Row(children: [
          Expanded(
            child: Text(
                e.startDate == null
                    ? 'Only for a job that starts later (an accepted offer). Leave empty if you already work here.'
                    : 'No pay is counted before this date.',
                style: small),
          ),
          if (e.startDate != null)
            TextButton(
                onPressed: () => setState(() => e.startDate = null),
                child: const Text('Already started')),
        ]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: e.remind,
          onChanged: (v) => setState(() => e.remind = v),
          title: const Text('Remind me on payday'),
          subtitle: Text(e.payDate == null
              ? 'Set a payday first'
              : 'A notification at 6 pm each payday to upload the payslip'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: e.active,
          onChanged: (v) => setState(() => e.active = v),
          title: const Text('I still work here'),
          subtitle: const Text(
              'Turn off when a job ends: its pay so far still counts, but no more pay is projected'),
        ),
        const Divider(height: 28),
        Row(children: [
          Expanded(child: Text('Usual pay (one pay)', style: heading)),
          TextButton.icon(
            icon: const Icon(Icons.calculate_outlined, size: 18),
            label: const Text('From annual salary'),
            onPressed: _estimate,
          ),
        ]),
        Text(
            'Filled in from your latest payslips. No payslip yet? Type the amounts or work them out from your annual salary. Used for take-home on every screen, your tax estimate and the rest of the year.',
            style: small),
        NumField(
            key: ValueKey('gross$_rev'),
            label: e.taxFree ? 'Amount each payment' : 'Gross pay',
            prefix: 'A\$ ',
            decimals: 2,
            value: e.grossPerPay,
            onChanged: (v) => setState(() {
                  e.grossPerPay = v;
                  _recalc();
                })),
        if (!e.taxFree) ...[
          NumField(
              key: ValueKey('tax$_rev'),
              label: _autoTax
                  ? 'Tax withheld (worked out from gross)'
                  : 'Tax withheld (from your payslip)',
              prefix: 'A\$ ',
              decimals: 2,
              value: e.taxPerPay,
              onChanged: (v) => setState(() {
                    e.taxPerPay = v;
                    _autoTax = false;
                  })),
          _TaxCheck(
              tax: e.taxPerPay,
              gross: e.grossPerPay,
              frequency: e.frequency,
              threshold: e.claimsThreshold,
              medicareExempt: _exempt,
              auto: _autoTax,
              onUseExpected: () => setState(() {
                    _autoTax = true;
                    _recalc();
                    _rev++;
                  })),
          NumField(
              key: ValueKey('net$_rev'),
              label: 'Net pay (in hand)',
              prefix: 'A\$ ',
              decimals: 2,
              value: e.netPerPay,
              onChanged: (v) => e.netPerPay = v),
          NumField(
              key: ValueKey('super$_rev'),
              label: 'Employer super',
              prefix: 'A\$ ',
              decimals: 2,
              value: e.superPerPay,
              onChanged: (v) => e.superPerPay = v),
        ],
        const Divider(height: 28),
        Text(
            e.taxFree
                ? 'Received this financial year'
                : 'From myGov (this financial year)',
            style: heading),
        Text(
            e.taxFree
                ? 'Only needed if you have no payment statements to upload.'
                : 'Copy this employer\'s gross payments and tax withheld from myGov → ATO → Employment → Income statements. Used when it is newer than your latest payslip, and to cross-check your payslips.',
            style: small),
        NumField(
            key: const ValueKey('atoGross'),
            label: e.taxFree ? 'Received so far' : 'Gross payments',
            prefix: 'A\$ ',
            decimals: 2,
            value: thisYear ? e.atoGross : 0.0,
            onChanged: (v) {
              _stampAto(fy);
              e.atoGross = v;
            }),
        if (!e.taxFree) ...[
          NumField(
              key: const ValueKey('atoTax'),
              label: 'Tax withheld',
              prefix: 'A\$ ',
              decimals: 2,
              value: thisYear ? e.atoTax : 0.0,
              onChanged: (v) {
                _stampAto(fy);
                e.atoTax = v;
              }),
          NumField(
              key: const ValueKey('atoSuper'),
              label: 'Super contributions (myGov → ATO → Super, optional)',
              prefix: 'A\$ ',
              decimals: 2,
              value: thisYear ? e.atoSuper : 0.0,
              onChanged: (v) {
                _stampAto(fy);
                e.atoSuper = v;
              }),
        ],
        _DateTile(
            label: 'Figures as of',
            value: thisYear ? e.atoAsOf : null,
            onPick: (d) {
              _stampAto(fy);
              setState(() => e.atoAsOf = dateOnly(d));
            }),
        if (!e.taxFree) ...[
          const Divider(height: 28),
          TextField(
            controller: _fund,
            decoration: const InputDecoration(
                labelText: 'Super fund this employer pays into (optional)',
                border: OutlineInputBorder()),
          ),
        ],
      ]),
    );
  }
}

/// Compares tax withheld with what the ATO tables give for that gross pay.
class _TaxCheck extends StatelessWidget {
  final double tax, gross;
  final PayFrequency frequency;
  final bool threshold, medicareExempt, auto;
  final VoidCallback? onUseExpected;
  const _TaxCheck(
      {required this.tax,
      required this.gross,
      required this.frequency,
      required this.threshold,
      required this.medicareExempt,
      required this.auto,
      this.onUseExpected});

  @override
  Widget build(BuildContext context) {
    if (gross <= 0) return const SizedBox.shrink();
    final want = expectedWithholding(gross, frequency,
        threshold: threshold, medicareExempt: medicareExempt);
    final cs = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodySmall;
    if (auto || !taxLooksWrong(tax, want)) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(
            auto
                ? 'From the ATO withholding tables for ${_aud(gross)} ${frequency.label.toLowerCase()}${threshold ? '' : ', no tax-free threshold'}${medicareExempt ? ', Medicare exempt' : ''}. Type the figure from your payslip to replace it.'
                : 'Matches the ATO tables (about ${_aud(want)}).',
            style: small?.copyWith(color: cs.onSurfaceVariant)),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Callout(
            'Expected about ${_aud(want)} for ${_aud(gross)} ${frequency.label.toLowerCase()}${threshold ? '' : ' without the tax-free threshold'}. Check the figure on your payslip, or whether you claimed the tax-free threshold at this job.',
            warning: true),
        if (onUseExpected != null)
          TextButton(
              onPressed: onUseExpected,
              child: Text('Use ${_aud(want)} from the ATO tables')),
      ]),
    );
  }
}

/// Edits one payslip draft (typed in, or read by the AI).
class PayslipEditor extends StatefulWidget {
  final PayslipDraft draft;
  const PayslipEditor({super.key, required this.draft});
  @override
  State<PayslipEditor> createState() => _PayslipEditorState();
}

class _PayslipEditorState extends State<PayslipEditor> {
  static const _newKey = '__new';
  late final TextEditingController _name =
      TextEditingController(text: widget.draft.employerName);
  String _pick = _newKey;
  bool _picked = false;

  PayslipDraft get d => widget.draft;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_picked) return;
    _picked = true;
    final e = matchEmployer(AppScope.of(context).p.employers, d.employerName, d.abn);
    _pick = e?.id ?? _newKey;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final s = AppScope.of(context);
    if (_pick == _newKey) {
      d.employerName = _name.text.trim();
    } else {
      final e = s.p.employerById(_pick);
      if (e != null) {
        d.employerName = e.name;
        if (e.abn.isNotEmpty) d.abn = e.abn;
      }
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final heading = Theme.of(context).textTheme.titleSmall;
    Widget money(String key, String label, double v, ValueChanged<double> set) =>
        NumField(
            key: ValueKey(key),
            label: label,
            prefix: 'A\$ ',
            decimals: 2,
            value: v,
            onChanged: set);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Payslip'),
        actions: [
          TextButton(onPressed: _save, child: const Text('Done')),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        if (d.fileName.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('From ${d.fileName}',
                style: Theme.of(context).textTheme.bodySmall),
          ),
        DropdownButtonFormField<String>(
          value: _pick,
          decoration: const InputDecoration(
              labelText: 'Employer', border: OutlineInputBorder()),
          items: [
            for (final e in s.p.employers)
              DropdownMenuItem(value: e.id, child: Text(e.name)),
            const DropdownMenuItem(value: _newKey, child: Text('New employer…')),
          ],
          onChanged: (v) => setState(() => _pick = v ?? _newKey),
        ),
        if (_pick == _newKey)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TextField(
              controller: _name,
              decoration: const InputDecoration(
                  labelText: 'Employer name', border: OutlineInputBorder()),
            ),
          ),
        const SizedBox(height: 4),
        _DateTile(
            label: 'Pay date',
            value: d.payDate,
            onPick: (v) => setState(() => d.payDate = dateOnly(v))),
        money('gross', 'Gross pay (this pay)', d.gross,
            (v) => setState(() => d.gross = v)),
        money('tax', 'Tax withheld (PAYG)', d.tax, (v) => setState(() => d.tax = v)),
        Builder(builder: (context) {
          final emp = _pick == _newKey ? null : s.p.employerById(_pick);
          if (emp != null && emp.taxFree) return const SizedBox.shrink();
          return _TaxCheck(
              tax: d.tax,
              gross: d.gross,
              frequency: emp?.frequency ?? PayFrequency.fortnightly,
              threshold: emp?.claimsThreshold ?? true,
              medicareExempt: s.p.tax.medicareExempt,
              auto: false);
        }),
        money('net', 'Net pay (into your bank)', d.net, (v) => d.net = v),
        money('super', 'Employer super', d.superAmt, (v) => d.superAmt = v),
        money('free', 'Tax-free allowances or reimbursements', d.taxFree,
            (v) => d.taxFree = v),
        const SizedBox(height: 12),
        Text('Year to date (optional, from the YTD column)', style: heading),
        money('ytdg', 'YTD gross', d.ytdGross ?? 0,
            (v) => d.ytdGross = v > 0 ? v : null),
        money('ytdt', 'YTD tax', d.ytdTax ?? 0, (v) => d.ytdTax = v > 0 ? v : null),
        money('ytds', 'YTD super', d.ytdSuper ?? 0,
            (v) => d.ytdSuper = v > 0 ? v : null),
      ]),
    );
  }
}
