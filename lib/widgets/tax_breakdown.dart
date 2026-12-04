import 'package:flutter/material.dart';

import '../finance.dart';

/// Shows exactly how take-home pay is worked out from a salary:
/// pay before tax -> tax on each band -> offsets -> Medicare -> take-home,
/// per year and per month. Used everywhere the app shows salary tax.
class TaxBreakdown extends StatelessWidget {
  final double annualGross; // taxable pay per year (excl. super)
  final bool medicareExempt;
  final DateTime? on;
  const TaxBreakdown({
    super.key,
    required this.annualGross,
    required this.medicareExempt,
    this.on,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final date = on ?? DateTime.now();
    final fy = fyStartYearFor(date);
    final th = auTakeHome(annualGross, on: date, medicareExempt: medicareExempt);
    final bands = auBandBreakdown(annualGross, fy);
    final gross = auGrossTax(annualGross, fy);
    final lito = gross - th.incomeTax; // offset actually applied
    final muted = t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant);
    final bold = const TextStyle(fontWeight: FontWeight.w700);
    String a(double v) => formatMoney(v, 'AUD');
    String band(double from, double to) => to == double.infinity
        ? 'Over ${a(from)}'
        : from == 0
            ? 'First ${a(to)}'
            : '${a(from + 1)} – ${a(to)}';

    // Every amount carries its period so a monthly figure is never mistaken
    // for a yearly one.
    String yr(String v) => v.contains('A\$') ? '$v/yr' : v;
    String mo(String v) => v.contains('A\$') ? '$v/mo' : v;

    Widget row(String label, String year, String month,
            {TextStyle? style, String? note}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: style),
                if (note != null) Text(note, style: muted),
              ]),
            ),
            SizedBox(width: 104, child: Text(yr(year), textAlign: TextAlign.right, style: style)),
            SizedBox(width: 92, child: Text(mo(month), textAlign: TextAlign.right, style: style)),
          ]),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      row('', 'Per year', 'Per month', style: bold),
      row('Pay before tax', a(annualGross), a(annualGross / 12), style: bold),
      const Divider(height: 16),
      Text('Income tax, band by band (FY $fy-${(fy + 1).toString().substring(2)})',
          style: muted),
      const SizedBox(height: 4),
      for (final (from, to, rate, inBand, tax) in bands)
        row(
          band(from, to),
          tax == 0 ? 'A\$0' : '-${a(tax)}',
          tax == 0 ? 'A\$0' : '-${a(tax / 12)}',
          note: '${a(inBand)} taxed at ${(rate * 100).round()}%',
        ),
      if (lito > 0.5)
        row('Low income tax offset', '+${a(lito)}', '+${a(lito / 12)}',
            note: 'Reduces tax for incomes under A\$66,667'),
      row('Total income tax', '-${a(th.incomeTax)}', '-${a(th.incomeTax / 12)}', style: bold),
      row(
        'Medicare levy',
        medicareExempt ? 'A\$0' : '-${a(th.medicare)}',
        medicareExempt ? 'A\$0' : '-${a(th.medicare / 12)}',
        note: medicareExempt
            ? 'Exempt (Medicare Entitlement Statement)'
            : '2% of pay before tax',
      ),
      const Divider(height: 16),
      row('Take-home after tax', a(th.net), a(th.monthlyNet),
          style: bold.copyWith(color: t.colorScheme.primary)),
      const SizedBox(height: 6),
      Text(
        'You keep ${(th.net / (annualGross == 0 ? 1 : annualGross) * 100).toStringAsFixed(1)}% of your pay; '
        '${((th.incomeTax + th.medicare) / (annualGross == 0 ? 1 : annualGross) * 100).toStringAsFixed(1)}% goes to tax and Medicare. '
        'Resident rates for this financial year. Your employer withholds roughly this each pay; '
        'the exact amount is settled when you lodge your return.',
        style: muted,
      ),
    ]);
  }
}

/// Opens the breakdown in a bottom sheet.
Future<void> showTaxBreakdown(BuildContext context,
    {required double annualGross, required bool medicareExempt}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('How your take-home is worked out',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        TaxBreakdown(annualGross: annualGross, medicareExempt: medicareExempt),
      ]),
    ),
  );
}
