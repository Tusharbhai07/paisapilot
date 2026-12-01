import 'package:flutter/material.dart';

import '../finance.dart';
import '../main.dart' show ProfileMenu;
import '../models.dart';
import '../state.dart';
import '../widgets/common.dart';
import '../widgets/line_chart.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.p;
    final th = s.takeHomeNow;
    final steady = s.takeHome;
    final nextDeadlines = s.deadlines.take(2).toList();
    final (sentAud, gotInr, costInr) =
        s.remittanceStats(since: DateTime(DateTime.now().year - 1, DateTime.now().month, 1));
    final payday = s.paydayPlan;
    final now = DateTime.now();
    final spend = s.spendByCategory(now);
    final cs = Theme.of(context).colorScheme;
    final aud = (double v) => formatMoney(v, 'AUD');

    final items = spend.entries
        .map((e) => (e.key, e.value, p.budgets[e.key]))
        .toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    // Show budgets that have no spending yet too.
    for (final e in p.budgets.entries) {
      if (!spend.containsKey(e.key) && e.value > 0) {
        items.add((e.key, 0.0, e.value));
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('Hi, ${p.name}'),
        actions: [
          ActionChip(
            avatar: const Icon(Icons.currency_exchange, size: 16),
            label: Text('₹${s.audInr.toStringAsFixed(2)}'),
            tooltip: 'Tap to refresh live AUD→INR',
            onPressed: () async {
              final ok = await s.refreshFx();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(ok
                        ? 'Rate updated: 1 AUD = ₹${s.audInr.toStringAsFixed(2)} (${s.fxSource})'
                        : s.fxManual
                            ? 'Manual rate is on (Settings).'
                            : 'Could not reach rate API; using last saved rate.')));
              }
            },
          ),
          const ProfileMenu(),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: s.refreshFx,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            SectionCard(
              title: 'Monthly cash flow',
              child: Column(children: [
                StatRow([
                  Stat('Take-home', aud(th.monthlyNet),
                      sub: !s.salaryStarted
                          ? 'before salary starts'
                          : p.grossSalaryAud > 0
                              ? 'from ${aud(p.grossSalaryAud)}/yr'
                              : 'set salary in Settings'),
                  Stat('Spending', aud(s.avgMonthlySpend),
                      sub: p.txns.isEmpty ? 'your estimate' : '3-month avg'),
                  Stat('Surplus', aud(s.currentSurplusAud),
                      color: s.currentSurplusAud < 0 ? cs.error : cs.primary,
                      sub: '≈ ${formatMoney(s.currentSurplusAud * s.audInr, 'INR', compact: true)}'),
                ]),
                if (!s.salaryStarted && p.grossSalaryAud > 0) ...[
                  const SizedBox(height: 12),
                  Callout(
                      'Salary starts in ${formatMonths(s.monthsUntilSalary)}. Then take-home becomes ${aud(steady.monthlyNet)}/month and your surplus ${aud(s.monthlySurplusAud)}. Goal plans already assume saving starts then.'),
                ],
                if (p.tax.auTempResident && !p.tax.medicareExempt && s.medicareSavingIfExempt > 0) ...[
                  const SizedBox(height: 12),
                  Callout(
                      'You may be able to skip the Medicare levy (about ${aud(s.medicareSavingIfExempt)}/year). See Tax → Australia.'),
                ],
                if (p.grossSalaryAud == 0) ...[
                  const SizedBox(height: 12),
                  const Callout(
                      'Add your salary (even an expected Feb start salary) in Settings so the plans use real numbers.'),
                ],
              ]),
            ),
            if (nextDeadlines.isNotEmpty)
              SectionCard(
                title: 'Next tax dates',
                child: Column(children: [
                  for (final d in nextDeadlines)
                    KV('${d.country == 'AU' ? '🇦🇺' : '🇮🇳'}  ${d.title}',
                        d.daysFrom(DateTime.now()) == 0
                            ? 'today'
                            : 'in ${d.daysFrom(DateTime.now())} days'),
                ]),
              ),
            if (steady.monthlyNet > 0)
              SectionCard(
                title: 'Payday plan (each fortnight)',
                child: Column(children: [
                  for (final e in payday.entries)
                    KV(e.key, aud(e.value),
                        bold: e.key == 'Take-home pay' || e.key == 'Free to spend'),
                  const SizedBox(height: 8),
                  if ((payday['Free to spend'] ?? 0) < 0)
                    const Callout(
                        'Your goals take more than you earn each fortnight. Adjust the loan payment or home timeline in Plan.',
                        warning: true)
                  else
                    const Callout(
                        'On payday, move the loan and home amounts first, then spend what is left. One larger monthly transfer usually costs less than several small ones.'),
                ]),
              ),
            if (sentAud > 0)
              SectionCard(
                title: 'Money sent to India (last 12 months)',
                child: Column(children: [
                  KV('Sent', aud(sentAud)),
                  KV('Received', formatMoney(gotInr, 'INR')),
                  KV('Your average rate', '₹${(gotInr / sentAud).toStringAsFixed(2)}'),
                  KV('Lost to fees and FX margin', formatMoney(costInr, 'INR'),
                      bold: true),
                  if (gotInr > 0 && costInr / (gotInr + costInr) > 0.01) ...[
                    const SizedBox(height: 8),
                    Callout(
                        'You are losing ${(costInr / (gotInr + costInr) * 100).toStringAsFixed(1)}% per transfer. Compare providers: under 0.7% is achievable for AUD→INR.',
                        warning: true),
                  ],
                ]),
              ),
            if (p.loan.enabled) _LoanCard(),
            if (p.home.enabled) _HomeCard(),
            SectionCard(
              title: 'This month by category',
              child: BarList(items: items, fmt: aud),
            ),
            SectionCard(
              title: 'Accounts',
              child: Column(children: [
                for (final a in p.accounts)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(_icon(a.kind)),
                    title: Text(a.name),
                    subtitle: Text(a.kind.label),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(formatMoney(s.accountBalance(a), a.currency),
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (a.currency == 'INR')
                          Text(
                              '≈ ${formatMoney(s.toAud(s.accountBalance(a), 'INR'), 'AUD')}',
                              style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
              ]),
            ),
            SectionCard(
              title: 'NRE vs NRO, quick rules',
              child: const Column(children: [
                Callout(
                    'Send your Australian salary to your NRE account. NRE money is fully repatriable and its interest is tax-free in India.'),
                SizedBox(height: 8),
                Callout(
                    'Use NRO for income earned in India (rent, Indian interest, dividends). NRO interest is taxed in India (TDS is deducted).'),
                SizedBox(height: 8),
                Callout(
                    'Temporary residents (most people on student, graduate or work visas) do not declare Indian interest in Australia. Once you get PR it becomes taxable here too, NRE included. The Tax tab adjusts for this.'),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(
                'Rate: ${s.fxSource}${s.fxUpdated != null ? ', updated ${s.fxUpdated!.toLocal().toString().substring(0, 16)}' : ''}. Planning tool only, not financial or tax advice.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static IconData _icon(AccountKind k) => switch (k) {
        AccountKind.auBank => Icons.account_balance,
        AccountKind.nre => Icons.flight_land,
        AccountKind.nro => Icons.home_work_outlined,
        AccountKind.loan => Icons.school_outlined,
        AccountKind.savings => Icons.savings_outlined,
        AccountKind.other => Icons.wallet,
      };
}

class _LoanCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = s.p.loan;
    final cs = Theme.of(context).colorScheme;
    final targetEmi = emi(l.balanceInr, l.annualRate, l.targetMonths);
    final targetAud = targetEmi / s.audInr;
    final plan = s.loanPlanned;
    final sentThisMonth = s.monthGoalTransfers(DateTime.now());
    final feasible = targetAud <= s.monthlySurplusAud;
    final balances = [l.balanceInr, ...plan.rows.map((r) => r.balance)];
    return SectionCard(
      title: 'Loan: ${formatMoney(l.balanceInr, 'INR', compact: true)} @ ${(l.annualRate * 100).toStringAsFixed(2)}%',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        StatRow([
          Stat('${l.targetMonths}-month EMI', formatMoney(targetAud, 'AUD'),
              sub: formatMoney(targetEmi, 'INR'),
              color: feasible ? cs.primary : cs.error),
          Stat(
              'Your plan',
              formatMoney(l.plannedMonthlyAud, 'AUD'),
              sub: plan.neverPaysOff
                  ? 'doesn\'t cover interest'
                  : 'debt-free in ${formatMonths(plan.months)}'),
          Stat('Sent this month', formatMoney(sentThisMonth, 'AUD'),
              sub: 'remittance + EMI'),
        ]),
        const SizedBox(height: 12),
        if (!feasible)
          Callout(
              'A ${l.targetMonths}-month payoff needs ${formatMoney(targetAud, 'AUD')}/month but your surplus is ${formatMoney(s.monthlySurplusAud, 'AUD')}. Open Plan → Loan to find a timeline that fits.',
              warning: true),
        if (!plan.neverPaysOff && balances.length > 1) ...[
          const SizedBox(height: 12),
          SimpleLineChart(
            height: 140,
            series: [ChartSeries('Balance', balances, cs.primary)],
            yLabel: (v) => formatMoney(v, 'INR', compact: true),
            xLabel: (i) => 'm$i',
          ),
        ],
      ]),
    );
  }
}

class _HomeCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final h = s.p.home;
    final plan = s.homePlan;
    final cs = Theme.of(context).colorScheme;
    final needAud = plan.monthlySaving / s.audInr;
    final progress =
        plan.cashNeeded <= 0 ? 1.0 : (h.savedInr / plan.cashNeeded).clamp(0.0, 1.0);
    final feasible = needAud <= s.monthlySurplusAud;
    return SectionCard(
      title: '${h.label}: ${formatMoney(h.priceInr, 'INR', compact: true)}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        StatRow([
          Stat('Cash needed', formatMoney(plan.cashNeeded, 'INR', compact: true),
              sub: h.downPct >= 1 ? 'buy outright' : '${(h.downPct * 100).round()}% down + costs'),
          Stat('Save / month', formatMoney(needAud, 'AUD'),
              sub: formatMoney(plan.monthlySaving, 'INR'),
              color: feasible ? cs.primary : cs.error),
          Stat('Saved', formatMoney(h.savedInr, 'INR', compact: true),
              sub: '${(progress * 100).toStringAsFixed(0)}%'),
        ]),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: progress, minHeight: 10),
        ),
        if (!feasible) ...[
          const SizedBox(height: 12),
          Callout(
              'That needs more than your current surplus (${formatMoney(s.monthlySurplusAud, 'AUD')}). Stretch the timeline or lower the down payment in Plan → Home.',
              warning: true),
        ],
      ]),
    );
  }
}
