import 'package:flutter/material.dart';

import '../finance.dart';
import '../main.dart' show ProfileMenu;
import '../models.dart';
import '../pay.dart';
import '../state.dart';
import '../widgets/common.dart';
import '../widgets/category_style.dart';
import '../widgets/donut_chart.dart';
import '../widgets/tax_breakdown.dart';
import '../widgets/line_chart.dart';
import '../widgets/pay_flow.dart';
import '../widgets/txn_tile.dart';
import 'pay.dart' show PayScreen, uploadPayslips;
import 'transactions.dart' show openTxnEditor, importStatement;

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.p;
    final th = s.takeHomeNow;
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

    final spentNow = spend.values.fold(0.0, (a, b) => a + b);
    final sentNow = s.monthGoalTransfers(now);
    // One take-home figure everywhere: payslip amount if set, else estimate.
    final incomeNow = s.monthlyPayNow;
    final usingPayslip =
        s.usingEmployers || (s.usingPayslip && s.salaryStarted);
    final receivedNow = s.incomeRecorded(now);
    final leftNow = incomeNow - spentNow - sentNow;
    final recent = [...p.txns]..sort((a, b) => b.date.compareTo(a.date));
    final segs = items.where((e) => e.$2 > 0).toList();
    final hour = now.hour;
    final greet = hour < 12 ? 'Good morning' : hour < 18 ? 'Good afternoon' : 'Good evening';
    const monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(greet,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant, fontWeight: FontWeight.w500)),
          Text(p.name),
        ]),
        actions: [
          ActionChip(
            avatar: const Icon(Icons.currency_exchange_rounded, size: 16),
            label: Text('₹${s.audInr.toStringAsFixed(2)}'),
            tooltip: 'Tap to refresh live AUD→INR',
            onPressed: () async {
              final ok = await s.refreshFx();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(ok
                        ? '1 AUD = ₹${s.audInr.toStringAsFixed(4)} · ${s.fxSource} · ${TimeOfDay.fromDateTime(s.fxUpdated ?? DateTime.now()).format(context)}'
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
            // ---------------------------------------------------------- hero
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: GestureDetector(
                onTap: usingPayslip || th.taxable <= 0
                    ? null
                    : () => showTaxBreakdown(context,
                        annualGross: th.taxable,
                        medicareExempt: p.tax.medicareExempt),
                child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF0F7B6C), Color(0xFF0B5E66)],
                  ),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Spent in ${monthNames[now.month - 1]}',
                      style: const TextStyle(color: Colors.white70, fontSize: 14)),
                  const SizedBox(height: 4),
                  Text(aud(spentNow),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 36,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: incomeNow > 0
                          ? ((spentNow + sentNow) / incomeNow).clamp(0.0, 1.0)
                          : 0.0,
                      minHeight: 8,
                      backgroundColor: Colors.white24,
                      color: leftNow < 0 ? const Color(0xFFFFB4A9) : Colors.white,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(children: [
                    _HeroStat(usingPayslip ? 'Take-home/mo (payslip)' : 'Take-home/mo (est.)',
                        aud(incomeNow)),
                    _HeroStat('Sent to India', aud(sentNow)),
                    _HeroStat('Left', aud(leftNow), warn: leftNow < 0),
                  ]),
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                        [
                          if (usingPayslip)
                            s.usingEmployers
                                ? 'From your payslips (Tax → Pay & super)'
                                : 'From your payslip (Settings → Profile)'
                          else if (th.taxable > 0)
                            'Salary after tax · tap to see how · add payslip amount in Settings',
                          if (receivedNow > 0)
                            'Pay received so far this month: ${aud(receivedNow)}',
                        ].join('\n'),
                        style: const TextStyle(color: Colors.white70, fontSize: 11)),
                  ),
                ]),
              ),
              ),
            ),
            // ---------------------------------------------- payday reminders
            for (final (e, d) in paydaysAwaitingPayslip(p, now).take(2))
              _PaydayCard(employer: e, date: d),
            if (p.employers.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    leading: Icon(Icons.receipt_long_rounded, color: cs.primary),
                    title: const Text('Add your payslips'),
                    subtitle: const Text(
                        'Exact pay, tax withheld and super for every job, with a reminder each payday.'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const PayScreen())),
                  ),
                ),
              ),
            // ------------------------------------------------- quick actions
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Row(children: [
                _QuickAction(
                    icon: Icons.add_rounded,
                    label: 'Expense',
                    onTap: () => openTxnEditor(context)),
                _QuickAction(
                    icon: Icons.currency_rupee_rounded,
                    label: 'Send home',
                    onTap: () =>
                        openTxnEditor(context, category: 'Remittance to India')),
                _QuickAction(
                    icon: Icons.upload_file_rounded,
                    label: 'Statement',
                    onTap: () => importStatement(context)),
                _QuickAction(
                    icon: Icons.payments_rounded,
                    label: 'Income',
                    onTap: () => openTxnEditor(context, category: 'Income')),
                _QuickAction(
                    icon: Icons.receipt_long_rounded,
                    label: 'Payslip',
                    onTap: () => uploadPayslips(context)),
              ]),
            ),
            // ------------------------------------------- where pay goes
            if (s.monthlyGross > 0)
              PayFlowCard(
                monthName: monthNames[now.month - 1],
                gross: s.monthlyGross,
                tax: usingPayslip
                    ? (s.monthlyGross - incomeNow).clamp(0.0, double.infinity).toDouble()
                    : (th.incomeTax + th.medicare) / 12,
                taxLabel: usingPayslip
                    ? 'Tax and deductions (payslip)'
                    : 'Income tax + Medicare',
                spend: spend,
                sent: sentNow,
                onTaxTap: () => showTaxBreakdown(context,
                    annualGross: th.taxable,
                    medicareExempt: p.tax.medicareExempt),
              ),
            // ------------------------------------------- spending breakdown
            SectionCard(
              title: 'Spending this month',
              child: segs.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                          p.txns.isEmpty
                              ? 'Add an expense or import a bank statement to see where your money goes.'
                              : 'No spending recorded this month yet.',
                          style: TextStyle(color: cs.onSurfaceVariant)),
                    )
                  : Column(children: [
                      Center(
                        child: DonutChart(
                          segments: [
                            for (final e in segs) (e.$2, catStyle(e.$1).color)
                          ],
                          centerTitle: formatMoney(spentNow, 'AUD', compact: true),
                          centerSub: '${segs.length} categories',
                        ),
                      ),
                      const SizedBox(height: 16),
                      for (final (cat, v, budget) in items)
                        _CategoryRow(
                          category: cat,
                          amount: v,
                          budget: budget,
                          share: spentNow > 0 ? v / spentNow : 0,
                        ),
                    ]),
            ),
            // ----------------------------------------------- recent activity
            if (recent.isNotEmpty)
              SectionCard(
                title: 'Recent',
                child: Column(children: [
                  for (final x in recent.take(5))
                    TxnTile(x, onTap: () => openTxnEditor(context, existing: x)),
                ]),
              ),
            // ------------------------------------------------- notices
            if (!s.salaryStarted && p.grossSalaryAud > 0)
              _Notice(
                  'Salary starts in ${formatMonths(s.monthsUntilSalary)}. Then take-home becomes ${aud(s.monthlyPay)}/month and your surplus ${aud(s.monthlySurplusAud)}. Goal plans already assume saving starts then.'),
            if (p.tax.auTempResident && !p.tax.medicareExempt && s.medicareSavingIfExempt > 0)
              _Notice(
                  'You may be able to skip the Medicare levy (about ${aud(s.medicareSavingIfExempt)}/year). See Tax → Australia.'),
            if (p.grossSalaryAud == 0)
              const _Notice(
                  'Add your salary (even an expected Feb start salary) in Settings so the plans use real numbers.'),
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
            if (s.monthlyPay > 0)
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
              title: 'Accounts',
              child: Column(children: [
                for (final a in p.accounts)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(13)),
                      child: Icon(_icon(a.kind), color: cs.onPrimaryContainer),
                    ),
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
              child: const ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Where should my money go?'),
                childrenPadding: EdgeInsets.only(bottom: 8),
                children: [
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


class _HeroStat extends StatelessWidget {
  final String label;
  final String value;
  final bool warn;
  const _HeroStat(this.label, this.value, {this.warn = false});
  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 2),
          Text(value,
              style: TextStyle(
                  color: warn ? const Color(0xFFFFB4A9) : Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700)),
        ]),
      );
}

/// Payday with no payslip yet: a nudge to upload it.
class _PaydayCard extends StatelessWidget {
  final Employer employer;
  final DateTime date;
  const _PaydayCard({required this.employer, required this.date});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = cs.onTertiaryContainer;
    final ago = daysBetween(date, DateTime.now());
    final when = ago == 0
        ? 'today'
        : ago == 1
            ? 'yesterday'
            : dayDate(date);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Card(
        margin: EdgeInsets.zero,
        color: cs.tertiaryContainer,
        child: ListTile(
          leading: Icon(Icons.payments_rounded, color: fg),
          title: Text('Payday at ${employer.name} ($when)',
              style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
          subtitle: Text('Upload the payslip to keep pay, tax and super exact.',
              style: TextStyle(color: fg)),
          trailing: FilledButton(
            onPressed: () => uploadPayslips(context),
            child: const Text('Upload'),
          ),
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _QuickAction({required this.icon, required this.label, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                  color: Theme.of(context).cardTheme.color,
                  borderRadius: BorderRadius.circular(18)),
              child: Icon(icon, color: cs.primary),
            ),
            const SizedBox(height: 6),
            Text(label,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  final String category;
  final double amount;
  final double? budget;
  final double share;
  const _CategoryRow(
      {required this.category,
      required this.amount,
      required this.budget,
      required this.share});
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final st = catStyle(category);
    final over = budget != null && amount > budget!;
    final progress = budget != null && budget! > 0
        ? (amount / budget!).clamp(0.0, 1.0)
        : share.clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        CatIcon(category, size: 36),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text(category,
                      style: const TextStyle(fontWeight: FontWeight.w600))),
              Text(
                budget != null
                    ? '${formatMoney(amount, 'AUD')} / ${formatMoney(budget!, 'AUD')}'
                    : formatMoney(amount, 'AUD'),
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: over ? t.colorScheme.error : null),
              ),
            ]),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: progress.toDouble(),
                minHeight: 6,
                color: over ? t.colorScheme.error : st.color,
                backgroundColor: st.color.withValues(alpha: 0.12),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Notice extends StatelessWidget {
  final String text;
  const _Notice(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Callout(text),
      );
}
