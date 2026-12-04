import 'package:flutter/material.dart';

import '../finance.dart';
import 'category_style.dart';
import 'common.dart';

/// "Where your pay goes" for one month: salary → tax → take-home →
/// spending by category → sent to India → left. One stacked bar plus rows.
class PayFlowCard extends StatelessWidget {
  final String monthName;
  final double gross; // monthly pay before tax
  final double tax; // monthly tax + Medicare (or payslip deductions)
  final String taxLabel;
  final Map<String, double> spend; // category → AUD this month
  final double sent; // AUD sent to India / loan / savings this month
  final VoidCallback? onTaxTap;

  const PayFlowCard({
    super.key,
    required this.monthName,
    required this.gross,
    required this.tax,
    required this.taxLabel,
    required this.spend,
    required this.sent,
    this.onTaxTap,
  });

  static const _taxColor = Color(0xFF90A4AE);
  static const _sentColor = Color(0xFFF4511E);
  static const _leftColor = Color(0xFF2E7D32);
  static const _overColor = Color(0xFFE53935);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant);
    String a(double v) => formatMoney(v, 'AUD');

    final takeHome = gross - tax;
    final cats = spend.entries.where((e) => e.value > 0).toList()
      ..sort((x, y) => y.value.compareTo(x.value));
    // Keep the bar readable: top 5 categories, the rest grouped.
    final shown = cats.take(5).toList();
    final restTotal = cats.skip(5).fold(0.0, (s, e) => s + e.value);
    final spent = cats.fold(0.0, (s, e) => s + e.value);
    final left = takeHome - spent - sent;

    // Bar segments: (value, colour). The bar's full width = gross pay, or
    // everything taken out if that is more (overspending).
    final segs = <(double, Color)>[
      (tax, _taxColor),
      for (final e in shown) (e.value, catStyle(e.key).color),
      if (restTotal > 0) (restTotal, const Color(0xFFB0BEC5)),
      (sent, _sentColor),
      if (left > 0) (left, _leftColor),
    ].where((s) => s.$1 > 0).toList();
    final total = segs.fold(0.0, (s, e) => s + e.$1);

    Widget dot(Color c) => Container(
        width: 10,
        height: 10,
        margin: const EdgeInsets.only(right: 8),
        decoration: BoxDecoration(color: c, shape: BoxShape.circle));

    Widget line(String label, String value,
            {Color? color, bool bold = false, VoidCallback? onTap, String? note}) =>
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              if (color != null) dot(color) else const SizedBox(width: 18),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label,
                      style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null),
                  if (note != null) Text(note, style: muted),
                ]),
              ),
              Text(value,
                  style: TextStyle(
                      fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                      color: color == _overColor ? _overColor : null)),
              if (onTap != null)
                Icon(Icons.chevron_right_rounded, size: 18, color: t.colorScheme.onSurfaceVariant),
            ]),
          ),
        );

    String pct(double v) => gross > 0 ? ' · ${(v / gross * 100).round()}%' : '';

    return SectionCard(
      title: 'Where your pay goes · $monthName',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Per month. Percentages are of your pay before tax.', style: muted),
        const SizedBox(height: 10),
        if (total > 0)
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 18,
              child: Row(children: [
                for (final s in segs)
                  Expanded(
                    flex: (s.$1 / total * 1000).round().clamp(1, 1000),
                    child: Container(color: s.$2),
                  ),
              ]),
            ),
          ),
        const SizedBox(height: 12),
        line('Salary before tax', '${a(gross)}/mo', bold: true),
        line(taxLabel, '-${a(tax)}/mo${pct(tax)}',
            color: _taxColor,
            onTap: onTaxTap,
            note: onTaxTap != null ? 'Tap to see how it is worked out' : null),
        const Divider(height: 14),
        line('Take-home', '${a(takeHome)}/mo', bold: true),
        if (cats.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text('No spending recorded yet this month.', style: muted),
          ),
        for (final e in shown)
          line(e.key, '-${a(e.value)}${pct(e.value)}', color: catStyle(e.key).color),
        if (restTotal > 0)
          line('Other categories', '-${a(restTotal)}${pct(restTotal)}',
              color: const Color(0xFFB0BEC5)),
        line('Sent to India / loan / savings', '-${a(sent)}${pct(sent)}', color: _sentColor),
        const Divider(height: 14),
        line(left >= 0 ? 'Left this month' : 'Over by', a(left.abs()),
            bold: true, color: left >= 0 ? _leftColor : _overColor),
      ]),
    );
  }
}
