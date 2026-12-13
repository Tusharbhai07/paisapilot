import 'package:flutter/material.dart';

import '../finance.dart';
import '../pay.dart';
import '../rules.dart';
import '../main.dart' show ProfileMenu;
import '../state.dart';
import '../widgets/common.dart';
import '../widgets/tax_breakdown.dart';
import 'pay.dart' show PayView;

class TaxScreen extends StatelessWidget {
  const TaxScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Tax'),
          actions: const [ProfileMenu(), SizedBox(width: 8)],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Pay & super'),
              Tab(text: 'Australia'),
              Tab(text: 'India'),
              Tab(text: 'Deadlines'),
            ],
          ),
        ),
        body: const TabBarView(children: [
          PayView(),
          _AustraliaTab(),
          _IndiaTab(),
          _DeadlinesTab(),
        ]),
      ),
    );
  }
}

// ================================================================ AUSTRALIA
class _AustraliaTab extends StatefulWidget {
  const _AustraliaTab();
  @override
  State<_AustraliaTab> createState() => _AustraliaTabState();
}

class _AustraliaTabState extends State<_AustraliaTab> {
  int _offset = 0; // 0 = this FY, 1 = next FY

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.p;
    final t = p.tax;
    final k = s.activeId;
    final cs = Theme.of(context).colorScheme;
    final fy = fyStartYearFor(DateTime.now()) + _offset;
    final e = s.auEstimate(fy);
    final months = monthsWorkedInFy(fy, p.salaryStart);
    final aud = (double v) => formatMoney(v, 'AUD');
    final fyLabel = 'FY $fy-${(fy + 1).toString().substring(2)}';

    final fullYearPay = s.takeHome.taxable;
    final py = s.payYearFor();
    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      SectionCard(
        title: 'How your salary is taxed',
        child: fullYearPay <= 0
            ? const Text('Add your salary in Settings → Profile to see the breakdown.')
            : TaxBreakdown(
                annualGross: fullYearPay,
                medicareExempt: t.medicareExempt),
      ),
      SectionCard(
        title: 'Your residency for tax',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Temporary resident'),
            subtitle: const Text(
                'On a temporary visa (500, 485, 482…) and neither you nor your spouse is an Australian citizen or PR'),
            value: t.auTempResident,
            onChanged: (v) {
              t.auTempResident = v;
              s.save();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Exempt from the Medicare levy'),
            subtitle: const Text(
                'You hold a Medicare Entitlement Statement showing you were not entitled to Medicare'),
            value: t.medicareExempt,
            onChanged: (v) {
              t.medicareExempt = v;
              s.save();
            },
          ),
          if (t.auTempResident)
            const Callout(
                'As a temporary resident you do not declare Indian interest or rent (NRE, NRO, FDs) on your Australian return. Only Australian income counts.')
          else
            const Callout(
                'As a non-temporary Australian resident you must declare worldwide income, including NRE interest that India does not tax. Indian tax paid can be claimed as a foreign income tax offset.',
                warning: true),
          if (t.auTempResident && !t.medicareExempt && s.medicareSavingIfExempt > 0) ...[
            const SizedBox(height: 8),
            Callout(
                'Indian citizens on temporary visas usually are not entitled to Medicare (no reciprocal agreement). If you have not applied for PR and your spouse is not entitled, get a Medicare Entitlement Statement: it removes the 2% levy, about ${aud(s.medicareSavingIfExempt)} a year at your salary.'),
          ],
        ]),
      ),
      SectionCard(
        title: 'Deductions and other income',
        child: Column(children: [
          NumField(
              key: ValueKey('$k-workexp'),
              label: 'Work-related expenses this year (with receipts)',
              prefix: 'A\$ ',
              value: t.workExpensesAud,
              onChanged: (v) {
                t.workExpensesAud = v;
                s.save();
              }),
          NumField(
              key: ValueKey('$k-aubankint'),
              label: 'Interest from Australian bank accounts',
              prefix: 'A\$ ',
              value: t.auBankInterestAud,
              onChanged: (v) {
                t.auBankInterestAud = v;
                s.save();
              }),
          const Callout(
              'From 2026-27 the ATO applies a \$1,000 standard deduction automatically. Only keep receipts and claim actual expenses if they add up to more than \$1,000.'),
        ]),
      ),
      if (py.hasData)
        _EmployerTaxCard(py: py)
      else
      SectionCard(
        title: 'Tax already taken from your pay (FY ${fyStartYearFor(DateTime.now())}-${(fyStartYearFor(DateTime.now()) + 1).toString().substring(2)} so far)',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text(
              'Copy the year-to-date figures from myGov (ATO → Employment → Income statements) or the YTD line on your latest payslip. Add up every job (e.g. main job + tutoring).'),
          const SizedBox(height: 6),
          NumField(
              key: ValueKey('$k-ytdinc'),
              label: 'Gross pay so far this FY (all jobs)',
              prefix: 'A\$ ',
              value: t.auYtdFy == fyStartYearFor(DateTime.now()) ? t.auYtdIncome : 0.0,
              onChanged: (v) {
                t.auYtdIncome = v;
                t.auYtdFy = fyStartYearFor(DateTime.now());
                t.auYtdAsOf ??= DateTime.now();
                s.save();
              }),
          NumField(
              key: ValueKey('$k-ytdwh'),
              label: 'Tax withheld so far (all jobs)',
              prefix: 'A\$ ',
              value: t.auYtdFy == fyStartYearFor(DateTime.now()) ? t.auYtdWithheld : 0.0,
              onChanged: (v) {
                t.auYtdWithheld = v;
                t.auYtdFy = fyStartYearFor(DateTime.now());
                t.auYtdAsOf ??= DateTime.now();
                s.save();
              }),
          OutlinedButton.icon(
            icon: const Icon(Icons.event),
            label: Text(t.auYtdAsOf == null
                ? 'Figures as of: today'
                : 'Figures as of: ${t.auYtdAsOf!.day}/${t.auYtdAsOf!.month}/${t.auYtdAsOf!.year}'),
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: t.auYtdAsOf ?? DateTime.now(),
                firstDate: DateTime(fyStartYearFor(DateTime.now()), 7, 1),
                lastDate: DateTime.now(),
              );
              if (d != null) {
                t.auYtdAsOf = d;
                s.save();
              }
            },
          ),
          if (t.auYtdFy == fyStartYearFor(DateTime.now()) && t.auYtdIncome > 0 && t.auYtdWithheld > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Callout(
                  'You are being taxed at ${(t.auYtdWithheld / t.auYtdIncome * 100).toStringAsFixed(1)}% of gross so far. The estimate below uses these real numbers and only projects the rest of the year.'),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: SegmentedButton<int>(
          segments: [
            ButtonSegment(
                value: 0,
                label: Text(
                    'FY ${fy - _offset}-${(fy - _offset + 1).toString().substring(2)}')),
            ButtonSegment(
                value: 1,
                label: Text(
                    'FY ${fy - _offset + 1}-${(fy - _offset + 2).toString().substring(2)}')),
          ],
          selected: {_offset},
          onSelectionChanged: (v) => setState(() => _offset = v.first),
        ),
      ),
      SectionCard(
        title: 'Refund estimate for $fyLabel',
        child: Column(children: [
          Text(
              'Whole financial year (1 July – 30 June): the tax you owe for the year compared with what employers take out of your pay.',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          if (e.usesActual) ...[
            KV(e.fromEmployers ? 'Pay so far (your employers)' : 'Pay so far (actual)',
                aud(e.ytdIncome)),
            KV(
                e.fromEmployers
                    ? 'Rest of year (usual pay × paydays left)'
                    : 'Projected income, rest of year',
                aud(e.salaryIncome + e.otherIncome - e.ytdIncome)),
          ] else ...[
            KV('Salary (${months.toStringAsFixed(1)} months worked)', aud(e.salaryIncome)),
            if (e.otherIncome > 0) KV('Other Australian income', aud(e.otherIncome)),
          ],
          if (e.foreignIncome > 0) KV('Indian income declared', aud(e.foreignIncome)),
          KV('Deductions', '-${aud(e.deductions)}'),
          KV('Taxable income', aud(e.taxable), bold: true),
          const Divider(),
          KV('Tax on taxable income (year)', aud(e.grossTax)),
          if (e.lito > 0) KV('Low income tax offset', '-${aud(e.lito)}'),
          if (e.foreignTaxOffset > 0)
            KV('Foreign income tax offset', '-${aud(e.foreignTaxOffset)}'),
          KV('Medicare levy (year)', aud(e.medicare)),
          KV('Total tax for the year', aud(e.liability), bold: true),
          if (e.usesActual)
            KV('Tax withheld (actual ${aud(e.ytdWithheld)} + projected)',
                aud(e.withheld))
          else
            KV('Estimated PAYG withheld', aud(e.withheld)),
          const Divider(),
          KV(e.refund >= 0 ? 'Likely refund' : 'Likely to owe',
              aud(e.refund.abs()),
              bold: true),
          const SizedBox(height: 8),
          if (!e.fromEmployers && months > 0 && months < 12)
            Callout(
                'You only earn salary for part of $fyLabel, but employers withhold as if you earn it all year. That is why a refund is likely.'),
          if (e.refund > 200 && p.loan.enabled) ...[
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.bolt),
              label: Text('Plan this refund as a loan lump sum'),
              onPressed: () {
                final now = DateTime.now();
                final payout = DateTime(fy + 1, 8, 15);
                final m = (payout.year - now.year) * 12 + payout.month - now.month;
                p.loan.lumpSumInr = (e.refund * s.audInr).roundToDouble();
                p.loan.lumpSumMonth = m < 1 ? 1 : m;
                s.save();
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(
                        'Added ${formatMoney(p.loan.lumpSumInr, 'INR')} as a lump sum in month ${p.loan.lumpSumMonth}. See Plan → Loan.')));
              },
            ),
          ],
          if (e.refund < 0) ...[
            const SizedBox(height: 8),
            Callout(
                'You may owe about ${aud(-e.refund)}. Set it aside now, or ask your employer to withhold more (or stop claiming the tax-free threshold at a second job).',
                warning: true),
          ],
          const SizedBox(height: 8),
          Text(
              'Excludes the Medicare levy surcharge, HELP and offsets not listed. Estimate only.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant)),
        ]),
      ),
      SectionCard(
        title: 'How to lodge (myTax)',
        child: Builder(builder: (_) {
          final steps = <String>[
            'Link the ATO to your myGov account and check your TFN is on file with every employer.',
            'After 14 July, wait until your income statement shows "Tax ready".',
            if (t.medicareExempt || t.auTempResident)
              'Apply to Services Australia for a Medicare Entitlement Statement for the year, then answer the Medicare levy exemption question in myTax.',
            t.auTempResident
                ? 'Check the pre-filled income. Leave Indian interest and rent out: temporary residents do not declare foreign income.'
                : 'Check the pre-filled income and add Indian interest/rent under foreign income, with Indian tax paid as a foreign income tax offset.',
            'Lodge by 31 October, or register with a tax agent before then for more time.',
          ];
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (int i = 0; i < steps.length; i++) _Step(i + 1, steps[i]),
          ]);
        }),
      ),
    ]);
  }
}

/// Tax withheld so far, from the employers in Pay & super.
class _EmployerTaxCard extends StatelessWidget {
  final PayYear py;
  const _EmployerTaxCard({required this.py});

  @override
  Widget build(BuildContext context) {
    final aud = (double v) => formatMoney(v, 'AUD');
    return SectionCard(
      title:
          'Tax already taken from your pay (FY ${py.fy}-${(py.fy + 1).toString().substring(2)} so far)',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final j in py.taxed.where((j) => j.gross > 0 || j.tax > 0))
          KV(j.employer.name, '${aud(j.gross)} · tax ${aud(j.tax)}'),
        const Divider(),
        KV('All jobs', '${aud(py.gross)} · tax ${aud(py.tax)}', bold: true),
        if (py.gross > 0)
          KV('Withheld so far',
              '${(py.tax / py.gross * 100).toStringAsFixed(1)}% of gross'),
        const SizedBox(height: 8),
        const Callout(
            'From your employers in Pay & super (payslips and myGov figures). The refund estimate below adds each job\'s usual pay for the paydays left this year.'),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => DefaultTabController.of(context).animateTo(0),
            child: const Text('Open Pay & super'),
          ),
        ),
      ]),
    );
  }
}

// =================================================================== INDIA
class _IndiaTab extends StatelessWidget {
  const _IndiaTab();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final t = s.p.tax;
    final k = s.activeId;
    final cs = Theme.of(context).colorScheme;
    final (n, o, best) = s.indiaTax;
    final inr = (double v) => formatMoney(v, 'INR');
    final suggestedInterest = s.p.loan.enabled ? s.loanInterestNext12 : 0.0;

    Widget regimeCol(String label, IndiaTaxResult r) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: identical(r, best) ? cs.primary : cs.outlineVariant,
                  width: identical(r, best) ? 2 : 1),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text('Taxable ${inr(r.taxableIncome)}'),
              Text('Tax ${inr(r.liability)}'),
              Text(r.refund >= 0 ? 'Refund ${inr(r.refund)}' : 'Pay ${inr(-r.refund)}',
                  style: TextStyle(
                      color: r.refund >= 0 ? cs.primary : cs.error,
                      fontWeight: FontWeight.w600)),
              if (r.dtaaApplied)
                Text('DTAA 15% on interest',
                    style: Theme.of(context).textTheme.bodySmall),
              if (identical(r, best))
                Text('Better', style: TextStyle(color: cs.primary)),
            ]),
          ),
        );

    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      SectionCard(
        title: 'Indian income this tax year (April–March)',
        child: Column(children: [
          NumField(
              key: ValueKey('$k-nro'),
              label: 'NRO interest (savings + FD)',
              prefix: '₹ ',
              value: t.nroInterestInr,
              onChanged: (v) {
                t.nroInterestInr = v;
                s.save();
              }),
          NumField(
              key: ValueKey('$k-nre'),
              label: 'NRE interest (tax-free in India)',
              prefix: '₹ ',
              value: t.nreInterestInr,
              onChanged: (v) {
                t.nreInterestInr = v;
                s.save();
              }),
          NumField(
              key: ValueKey('$k-rent'),
              label: 'Rent received from Indian property',
              prefix: '₹ ',
              value: t.rentInr,
              onChanged: (v) {
                t.rentInr = v;
                s.save();
              }),
          NumField(
              key: ValueKey('$k-otherin'),
              label: 'Other Indian income (dividends etc.)',
              prefix: '₹ ',
              value: t.otherIndiaIncomeInr,
              onChanged: (v) {
                t.otherIndiaIncomeInr = v;
                s.save();
              }),
          NumField(
              key: ValueKey('$k-tds'),
              label: 'TDS already deducted (see AIS / Form 26AS)',
              prefix: '₹ ',
              value: t.tdsInr,
              onChanged: (v) {
                t.tdsInr = v;
                s.save();
              }),
          NumField(
              key: ValueKey('$k-edu'),
              label: 'Education-loan interest paid (old regime deduction)',
              prefix: '₹ ',
              value: t.eduLoanInterestInr,
              onChanged: (v) {
                t.eduLoanInterestInr = v;
                s.save();
              }),
          if (suggestedInterest > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () {
                  t.eduLoanInterestInr = suggestedInterest.roundToDouble();
                  s.save();
                },
                child: Text('Use loan plan estimate: ${inr(suggestedInterest)}'),
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('TRC + Form 10F submitted'),
            subtitle: const Text(
                'Australian tax residency certificate filed, so the India–Australia DTAA 15% cap on interest applies'),
            value: t.hasTrc,
            onChanged: (v) {
              t.hasTrc = v;
              s.save();
            },
          ),
        ]),
      ),
      SectionCard(
        title: 'Old vs new regime',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            regimeCol('New regime', n),
            const SizedBox(width: 8),
            regimeCol('Old regime', o),
          ]),
          const SizedBox(height: 12),
          if (best.mustFile)
            Callout(best.refund > 0
                ? 'File ITR-2 by 31 July to get back ${inr(best.refund)} of excess TDS.'
                : best.refund < 0
                    ? 'File ITR-2 by 31 July and pay ${inr(-best.refund)}. If it is over ₹10,000, advance tax instalments apply.'
                    : 'File ITR-2 by 31 July. Your TDS roughly matches your tax.')
          else
            const Callout(
                'Your taxable Indian income is below the basic exemption and no TDS was deducted, so filing is optional. Filing a nil return still helps with visa and loan paperwork.'),
          const SizedBox(height: 8),
          const Callout(
              'NRIs do not get the rebate that makes income up to ₹12 lakh tax-free for residents, so tax starts above ₹4 lakh (new regime) or ₹2.5 lakh (old regime).'),
          if (t.eduLoanInterestInr > 0) ...[
            const SizedBox(height: 8),
            const Callout(
                'The education-loan interest deduction only exists in the old regime, and it only saves tax if you have taxable Indian income to set it against.'),
          ],
          if (!t.hasTrc && t.nroInterestInr > 0) ...[
            const SizedBox(height: 8),
            Callout(
                'Banks deduct about ${(activeRules.nroTdsRate * 100).toStringAsFixed(1)}% TDS on NRO interest. Give SBI an ATO tax residency certificate and Form 10F to cap it at ${(activeRules.dtaaInterestRate * 100).round()}%: about ${inr(t.nroInterestInr * (activeRules.nroTdsRate - activeRules.dtaaInterestRate))} less tax deducted this year.'),
          ],
        ]),
      ),
      const SectionCard(
        title: 'How to file in India',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Step(1, 'Log in to the income-tax e-filing portal with your PAN. Set residential status to non-resident.'),
          _Step(2, 'Download AIS and Form 26AS. Match NRO interest and TDS with SBI\'s interest/TDS certificates.'),
          _Step(3, 'Use ITR-2 (NRIs cannot use ITR-1). Report NRE interest as exempt income.'),
          _Step(4, 'Pick the regime the app shows as better. Without business income you can switch every year.'),
          _Step(5, 'Pre-validate your NRO account for the refund, file by 31 July and e-verify within 30 days.'),
        ]),
      ),
    ]);
  }
}

// =============================================================== DEADLINES
class _DeadlinesTab extends StatelessWidget {
  const _DeadlinesTab();

  static const _auDocs = [
    ('au_mygov', 'myGov linked to the ATO; TFN given to every employer'),
    ('au_income', 'Income statement marked "Tax ready" (after 14 July)'),
    ('au_mes', 'Medicare Entitlement Statement (if claiming the exemption)'),
    ('au_interest', 'Interest totals from Australian bank accounts'),
    ('au_receipts', 'Receipts for work expenses (only if over \$1,000)'),
    ('au_health', 'Private health insurance statement (if you have one)'),
  ];

  static const _inDocs = [
    ('in_pan', 'PAN active and e-filing login working'),
    ('in_ais', 'AIS and Form 26AS downloaded'),
    ('in_sbi', 'SBI interest + TDS certificates for NRO and NRE'),
    ('in_trc', 'ATO tax residency certificate + Form 10F'),
    ('in_loan', 'Education-loan interest certificate from the lender'),
    ('in_rent', 'Rent receipts / agreement (if property is let)'),
    ('in_bank', 'NRO account pre-validated for refund'),
  ];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final now = DateTime.now();
    final list = s.deadlines;
    final cs = Theme.of(context).colorScheme;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final check = s.p.tax.checklist;

    Widget docs(String title, List<(String, String)> items) => SectionCard(
          title: title,
          trailing: Text(
              '${items.where((e) => check[e.$1] == true).length}/${items.length}'),
          child: Column(children: [
            for (final (id, label) in items)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: check[id] == true,
                title: Text(label),
                onChanged: (v) {
                  check[id] = v == true;
                  s.save();
                },
              ),
            TextButton(
              onPressed: () {
                for (final e in items) {
                  check.remove(e.$1);
                }
                s.save();
              },
              child: const Text('Reset for a new year'),
            ),
          ]),
        );

    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      SectionCard(
        title: 'Coming up',
        child: Column(children: [
          for (final d in list.take(10))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor:
                    d.country == 'AU' ? cs.primaryContainer : cs.tertiaryContainer,
                child: Text(d.country,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
              ),
              title: Text(d.title),
              subtitle: Text(
                  '${d.date.day} ${months[d.date.month - 1]} ${d.date.year} · ${d.detail}'),
              trailing: Text(
                d.daysFrom(now) == 0 ? 'today' : '${d.daysFrom(now)}d',
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: d.daysFrom(now) <= 14 ? cs.error : null),
              ),
            ),
        ]),
      ),
      docs('Australian return: documents', _auDocs),
      docs('Indian return: documents', _inDocs),
      const Padding(
        padding: EdgeInsets.all(16),
        child: Text(
            'Dates follow the usual ATO and Indian income-tax calendars (Income-tax Act 2025 from tax year 2026-27). Authorities sometimes extend them, so confirm on ato.gov.au and incometax.gov.in. Not tax advice.'),
      ),
    ]);
  }
}

class _Step extends StatelessWidget {
  final int n;
  final String text;
  const _Step(this.n, this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(radius: 11, child: Text('$n', style: const TextStyle(fontSize: 12))),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ]),
      );
}
