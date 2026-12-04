import 'package:flutter/material.dart';

import '../finance.dart';
import '../main.dart' show ProfileMenu;
import '../state.dart';
import '../widgets/common.dart';
import '../widgets/tax_breakdown.dart';
import '../widgets/line_chart.dart';

class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Plan'),
          actions: const [ProfileMenu(), SizedBox(width: 8)],
          bottom: const TabBar(tabs: [
            Tab(text: 'Loan'),
            Tab(text: 'Home'),
            Tab(text: 'Together'),
          ]),
        ),
        body: const TabBarView(children: [_LoanTab(), _HomeTab(), _CombinedTab()]),
      ),
    );
  }
}

// ============================================================== LOAN
class _LoanTab extends StatelessWidget {
  const _LoanTab();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = s.p.loan;
    final cs = Theme.of(context).colorScheme;
    final fx = s.audInr;

    final targetEmi = emi(l.balanceInr, l.annualRate, l.targetMonths);
    final targetAud = targetEmi / fx;
    final targetRun = simulatePayoff(
        balance: l.balanceInr,
        annualRate: l.annualRate,
        monthlyPayment: targetEmi);
    final planned = s.loanPlanned;
    final plannedNoLump = simulatePayoff(
        balance: l.balanceInr,
        annualRate: l.annualRate,
        monthlyPayment: l.plannedMonthlyAud * fx);
    final surplus = s.monthlySurplusAud;
    final monthlyInterestNow = l.balanceInr * l.annualRate / 12;

    // Best affordable timeline using 85% of surplus (leaves a buffer).
    final affordable = surplus * 0.85;
    final affordableRun = affordable > 0
        ? simulatePayoff(
            balance: l.balanceInr,
            annualRate: l.annualRate,
            monthlyPayment: affordable * fx)
        : null;

    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      SwitchListTile(
        title: const Text('Track an education loan for this profile'),
        value: l.enabled,
        onChanged: (v) {
          l.enabled = v;
          s.save();
        },
      ),
      SectionCard(
        title: 'Loan details',
        child: Column(children: [
          TextFormField(
            key: ValueKey('${s.activeId}-lender'),
            initialValue: l.lender,
            decoration: const InputDecoration(
                labelText: 'Lender', border: OutlineInputBorder(), isDense: true),
            onChanged: (v) {
              l.lender = v;
              s.save();
            },
          ),
          const SizedBox(height: 6),
          NumField(
              label: 'Outstanding balance',
              prefix: '₹ ',
              value: l.balanceInr,
              onChanged: (v) {
                l.balanceInr = v;
                s.save();
              }),
          NumField(
              label: 'Interest rate',
              suffix: '% p.a.',
              decimals: 2,
              value: l.annualRate * 100,
              onChanged: (v) {
                l.annualRate = v / 100;
                s.save();
              }),
          const SizedBox(height: 4),
          KV('Interest charged right now',
              '${formatMoney(monthlyInterestNow, 'INR')}/mo ≈ ${formatMoney(monthlyInterestNow / fx, 'AUD')}'),
        ]),
      ),
      SectionCard(
        title: 'Target: debt-free in ${formatMonths(l.targetMonths)}',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Slider(
            min: 6,
            max: 180,
            divisions: 174,
            value: l.targetMonths.clamp(6, 180).toDouble(),
            label: formatMonths(l.targetMonths),
            onChanged: (v) {
              l.targetMonths = v.round();
              s.save();
            },
          ),
          StatRow([
            Stat('EMI needed', formatMoney(targetAud, 'AUD'),
                sub: formatMoney(targetEmi, 'INR'),
                color: targetAud <= surplus ? cs.primary : cs.error),
            Stat('Total interest',
                formatMoney(targetRun.totalInterest, 'INR', compact: true)),
            Stat('Of take-home',
                s.monthlyPay > 0
                    ? '${(targetAud / s.monthlyPay * 100).round()}%'
                    : '-'),
          ]),
          const SizedBox(height: 12),
          if (targetAud > s.monthlyPay && s.monthlyPay > 0)
            Callout(
                'This EMI is more than the entire take-home pay (${formatMoney(s.monthlyPay, 'AUD')}). Not possible on salary alone.',
                warning: true)
          else if (targetAud > surplus)
            Callout(
                'Needs ${formatMoney(targetAud - surplus, 'AUD')}/month more than your surplus. Cut spending, add income, or lengthen the timeline.',
                warning: true)
          else
            const Callout('This target fits inside your current surplus.'),
          if (affordableRun != null && !affordableRun.neverPaysOff) ...[
            const SizedBox(height: 8),
            Callout(
                'Realistic pace: sending ${formatMoney(affordable, 'AUD')}/month (85% of surplus) clears it in ${formatMonths(affordableRun.months)} with ${formatMoney(affordableRun.totalInterest, 'INR', compact: true)} interest.'),
          ],
        ]),
      ),
      SectionCard(
        title: 'What you will actually send',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          NumField(
              label: 'Monthly payment',
              prefix: 'A\$ ',
              value: l.plannedMonthlyAud,
              onChanged: (v) {
                l.plannedMonthlyAud = v;
                s.save();
              }),
          NumField(
              label: 'One-off lump sum (bonus, tax refund)',
              prefix: '₹ ',
              value: l.lumpSumInr,
              onChanged: (v) {
                l.lumpSumInr = v;
                s.save();
              }),
          NumField(
              label: 'Lump sum in month #',
              value: l.lumpSumMonth.toDouble(),
              onChanged: (v) {
                l.lumpSumMonth = v.round().clamp(1, 600);
                s.save();
              }),
          const SizedBox(height: 8),
          if (planned.neverPaysOff)
            Callout(
                'A\$${l.plannedMonthlyAud.round()} (${formatMoney(l.plannedMonthlyAud * fx, 'INR')}) does not even cover monthly interest of ${formatMoney(monthlyInterestNow, 'INR')}. The balance would grow.',
                warning: true)
          else ...[
            KV('Debt-free in', formatMonths(planned.months), bold: true),
            KV('Total interest', formatMoney(planned.totalInterest, 'INR')),
            KV('Total paid', formatMoney(planned.totalPaid, 'INR')),
            if (l.lumpSumInr > 0 && !plannedNoLump.neverPaysOff)
              KV('Lump sum saves',
                  '${formatMoney(plannedNoLump.totalInterest - planned.totalInterest, 'INR')} and ${plannedNoLump.months - planned.months} months'),
            const SizedBox(height: 12),
            SimpleLineChart(
              series: [
                ChartSeries('Your plan',
                    [l.balanceInr, ...planned.rows.map((r) => r.balance)], cs.primary),
                ChartSeries(
                    '${l.targetMonths}-month target',
                    [l.balanceInr, ...targetRun.rows.map((r) => r.balance)],
                    cs.tertiary),
              ],
              yLabel: (v) => formatMoney(v, 'INR', compact: true),
              xLabel: (i) => i == 0 ? 'now' : formatMonths(i),
            ),
          ],
        ]),
      ),
      SectionCard(
        title: 'Compare timelines',
        child: Column(children: [
          const Row(children: [
            Expanded(child: Text('Term', style: TextStyle(fontWeight: FontWeight.w700))),
            Expanded(child: Text('EMI (A\$)', style: TextStyle(fontWeight: FontWeight.w700))),
            Expanded(child: Text('EMI (₹)', style: TextStyle(fontWeight: FontWeight.w700))),
            Expanded(child: Text('Interest', style: TextStyle(fontWeight: FontWeight.w700))),
          ]),
          const Divider(),
          for (final m in const [24, 36, 48, 60, 84, 120])
            Builder(builder: (_) {
              final e = emi(l.balanceInr, l.annualRate, m);
              final ok = e / fx <= surplus;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(child: Text(formatMonths(m))),
                  Expanded(
                      child: Text(formatMoney(e / fx, 'AUD'),
                          style: TextStyle(
                              color: ok ? cs.primary : cs.error,
                              fontWeight: FontWeight.w600))),
                  Expanded(child: Text(formatMoney(e, 'INR', compact: true))),
                  Expanded(
                      child: Text(
                          formatMoney(e * m - l.balanceInr, 'INR', compact: true))),
                ]),
              );
            }),
        ]),
      ),
      const SectionCard(
        title: 'Ways to pay it off faster',
        child: Column(children: [
          Callout(
              'Ask about a balance transfer. Public sector banks like SBI often price education loans below private lenders, and even 1-2% lower saves lakhs.'),
          SizedBox(height: 8),
          Callout(
              'Pay from your NRE account. Remit with a low-margin service (compare the rate against the live rate shown here) and set up auto-debit so you never pay late interest.'),
          SizedBox(height: 8),
          Callout(
              'The Indian education-loan interest deduction only exists in the old regime and only helps if you have taxable Indian income (e.g. NRO interest or rent). Tax → India compares both regimes.'),
          SizedBox(height: 8),
          Callout(
              'Confirm there are no prepayment charges before sending lump sums, and ask the lender to reduce the tenure rather than the EMI.'),
        ]),
      ),
    ]);
  }
}

// ============================================================== HOME
class _HomeTab extends StatelessWidget {
  const _HomeTab();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final h = s.p.home;
    final cs = Theme.of(context).colorScheme;
    final fx = s.audInr;
    final plan = s.homePlan;
    final needAud = plan.monthlySaving / fx;
    final delay = h.monthsToBuy - s.homeSavingMonths;
    final pre = savingsPath(0, delay < 0 ? 0 : delay, h.savingsReturn, h.savedInr);
    final post = savingsPath(
        plan.monthlySaving, s.homeSavingMonths, h.savingsReturn, pre.last);
    final path = [...pre, ...post.skip(1)];
    final outright = planHome(
      price: h.priceInr,
      downPct: 1,
      costsPct: h.costsPct,
      monthsToBuy: s.homeSavingMonths,
      savingsReturn: h.savingsReturn,
      currentSaved: h.savedInr,
      loanRate: h.loanRate,
      loanYears: h.loanYears,
    );
    final surplus = s.monthlySurplusAud;

    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      SwitchListTile(
        title: const Text('Saving for a home in India'),
        value: h.enabled,
        onChanged: (v) {
          h.enabled = v;
          s.save();
        },
      ),
      SectionCard(
        title: 'Property',
        child: Column(children: [
          TextFormField(
            key: ValueKey('${s.activeId}-homelabel'),
            initialValue: h.label,
            decoration: const InputDecoration(
                labelText: 'Goal name', border: OutlineInputBorder(), isDense: true),
            onChanged: (v) {
              h.label = v;
              s.save();
            },
          ),
          const SizedBox(height: 6),
          NumField(
              label: 'Property price',
              prefix: '₹ ',
              value: h.priceInr,
              onChanged: (v) {
                h.priceInr = v;
                s.save();
              }),
          NumField(
              label: 'Stamp duty + registration + other costs',
              suffix: '% of price',
              decimals: 1,
              value: h.costsPct * 100,
              onChanged: (v) {
                h.costsPct = v / 100;
                s.save();
              }),
          NumField(
              label: 'Already saved towards it',
              prefix: '₹ ',
              value: h.savedInr,
              onChanged: (v) {
                h.savedInr = v;
                s.save();
              }),
          NumField(
              label: 'Return on savings (NRE FD)',
              suffix: '% p.a.',
              decimals: 2,
              value: h.savingsReturn * 100,
              onChanged: (v) {
                h.savingsReturn = v / 100;
                s.save();
              }),
        ]),
      ),
      SectionCard(
        title: h.downPct >= 1
            ? 'Buy outright'
            : 'Down payment: ${(h.downPct * 100).round()}%',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Slider(
            min: 10,
            max: 100,
            divisions: 18,
            value: (h.downPct * 100).clamp(10, 100).toDouble(),
            label: '${(h.downPct * 100).round()}%',
            onChanged: (v) {
              h.downPct = v / 100;
              s.save();
            },
          ),
          Text('Buy in ${formatMonths(h.monthsToBuy)}'),
          Slider(
            min: 6,
            max: 120,
            divisions: 114,
            value: h.monthsToBuy.clamp(6, 120).toDouble(),
            label: formatMonths(h.monthsToBuy),
            onChanged: (v) {
              h.monthsToBuy = v.round();
              s.save();
            },
          ),
          StatRow([
            Stat('Cash needed', formatMoney(plan.cashNeeded, 'INR', compact: true),
                sub: 'incl. ${formatMoney(plan.purchaseCosts, 'INR', compact: true)} costs'),
            Stat('Save / month', formatMoney(needAud, 'AUD'),
                sub: formatMoney(plan.monthlySaving, 'INR'),
                color: needAud <= surplus ? cs.primary : cs.error),
            Stat('Of surplus',
                surplus > 0 ? '${(needAud / surplus * 100).round()}%' : '-'),
          ]),
          if (delay > 0) ...[
            const SizedBox(height: 8),
            Callout(
                'Saving starts when your salary does, so you have ${formatMonths(s.homeSavingMonths)} of saving in a ${formatMonths(h.monthsToBuy)} timeline.'),
          ],
          const SizedBox(height: 12),
          SimpleLineChart(
            series: [
              ChartSeries('Savings', path, cs.primary),
              ChartSeries('Cash needed',
                  List.filled(path.length, plan.cashNeeded), cs.tertiary),
            ],
            yLabel: (v) => formatMoney(v, 'INR', compact: true),
            xLabel: (i) => i == 0 ? 'now' : formatMonths(i),
          ),
        ]),
      ),
      if (h.downPct < 1)
        SectionCard(
          title: 'Home loan for the rest (NRI home loan)',
          child: Column(children: [
            NumField(
                label: 'Home loan rate',
                suffix: '% p.a.',
                decimals: 2,
                value: h.loanRate * 100,
                onChanged: (v) {
                  h.loanRate = v / 100;
                  s.save();
                }),
            NumField(
                label: 'Loan term',
                suffix: 'years',
                value: h.loanYears.toDouble(),
                onChanged: (v) {
                  h.loanYears = v.round().clamp(1, 30);
                  s.save();
                }),
            KV('Loan amount', formatMoney(plan.loanAmount, 'INR')),
            KV('EMI after purchase',
                '${formatMoney(plan.loanEmi, 'INR')} ≈ ${formatMoney(plan.loanEmi / fx, 'AUD')}',
                bold: true),
            KV('Total interest over term',
                formatMoney(plan.loanEmi * h.loanYears * 12 - plan.loanAmount,
                    'INR', compact: true)),
            const SizedBox(height: 8),
            Callout(
                'Buying outright instead needs ${formatMoney(outright.monthlySaving / fx, 'AUD')}/month for ${formatMonths(h.monthsToBuy)}.'),
          ]),
        ),
      const SectionCard(
        title: 'Before you buy',
        child: Column(children: [
          Callout(
              'NRIs can buy residential property in India and repay an NRI home loan from NRE/NRO. Rates, LTV limits and documents vary by bank. Get quotes from at least three.'),
          SizedBox(height: 8),
          Callout(
              'Decide whose name the property is in (yours, parents\', or joint). It affects stamp duty concessions (some states discount for women owners), loan eligibility and future capital-gains tax.'),
          SizedBox(height: 8),
          Callout(
              'Keep the home fund in NRE FDs or a recurring deposit so it stays repatriable and does not swing with markets close to the purchase date.'),
        ]),
      ),
    ]);
  }
}

// ============================================================== COMBINED
class _CombinedTab extends StatelessWidget {
  const _CombinedTab();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.p;
    final cs = Theme.of(context).colorScheme;
    final th = s.takeHome;
    final spend = s.avgMonthlySpend;
    final loanAud = p.loan.enabled ? p.loan.plannedMonthlyAud : 0.0;
    final homeAud = p.home.enabled ? s.homePlan.monthlySaving / s.audInr : 0.0;
    final pay = s.monthlyPay;
    final left = pay - spend - loanAud - homeAud;
    final emergencyTarget = spend * 3;

    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      SectionCard(
        title: 'Your pay after tax',
        child: th.taxable <= 0
            ? const Text('Add your salary in Settings → Profile.')
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                TaxBreakdown(
                    annualGross: th.taxable, medicareExempt: p.tax.medicareExempt),
                if (s.usingPayslip) ...[
                  const SizedBox(height: 10),
                  Callout(
                      'Your plans use your payslip amount, ${formatMoney(pay, 'AUD')}/month, not this estimate. Change it in Settings → Profile.'),
                ],
              ]),
      ),
      SectionCard(
        title: 'Monthly budget with all goals',
        child: Column(children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text('All amounts per month',
                style: Theme.of(context).textTheme.bodySmall),
          ),
          KV(s.usingPayslip ? 'Take-home (from payslip)' : 'Take-home after tax (est.)',
              '${formatMoney(pay, 'AUD')}/mo', bold: true),
          const Divider(),
          KV('Living costs', '-${formatMoney(spend, 'AUD')}/mo'),
          if (p.loan.enabled) KV('Loan payment', '-${formatMoney(loanAud, 'AUD')}/mo'),
          if (p.home.enabled) KV('Home fund', '-${formatMoney(homeAud, 'AUD')}/mo'),
          const Divider(),
          KV('Left over', '${formatMoney(left, 'AUD')}/mo', bold: true),
          const SizedBox(height: 12),
          if (left < 0)
            Callout(
                'You are ${formatMoney(-left, 'AUD')}/month short. Usually the fix is: finish the high-interest loan first, then redirect that payment into the home fund.',
                warning: true)
          else if (left < 300)
            const Callout(
                'Very tight. Keep a buffer for rent increases, visa fees and flights home.',
                warning: true)
          else
            Callout(
                'Healthy. Build an emergency fund of about ${formatMoney(emergencyTarget, 'AUD')} (3 months of costs) in an Australian high-interest savings account before speeding up goals.'),
        ]),
      ),
      if (p.loan.enabled && p.home.enabled)
        SectionCard(
          title: 'Loan first, then home?',
          child: Builder(builder: (_) {
            final run = s.loanPlanned;
            if (run.neverPaysOff) {
              return const Text('Increase the loan payment first: it does not cover interest.');
            }
            final freed = p.loan.plannedMonthlyAud + homeAud;
            return Column(children: [
              KV('Loan cleared after', formatMonths(run.months)),
              KV('Then available for home', '${formatMoney(freed, 'AUD')}/month'),
              const SizedBox(height: 8),
              Callout(
                  'Loan interest (${(p.loan.annualRate * 100).toStringAsFixed(2)}%) is higher than what NRE FDs pay (${(p.home.savingsReturn * 100).toStringAsFixed(2)}%), so every extra rupee usually does more on the loan.'),
            ]);
          }),
        ),
      SectionCard(
        title: 'Tax notes (Australia ${fyLabel()})',
        child: Column(children: [
          KV('Effective rate (tax + Medicare ÷ gross)',
              p.grossSalaryAud > 0
                  ? '${((th.incomeTax + th.medicare) / th.taxable * 100).toStringAsFixed(1)}%'
                  : '-'),
          const SizedBox(height: 8),
          Callout(
              'Super is paid on top by your employer (12%). Salary sacrifice into super cuts tax, but it is locked until retirement. Usually not ideal while you have an ${p.loan.enabled ? 'expensive loan' : 'India goal'}.',
              warning: false),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'Estimates only. Uses resident tax rates for the current financial year and excludes offsets. Not financial or tax advice.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
      ),
    ]);
  }

  static String fyLabel() {
    final y = fyStartYearFor(DateTime.now());
    return 'FY $y-${(y + 1).toString().substring(2)}';
  }
}

