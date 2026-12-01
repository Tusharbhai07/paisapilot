import 'package:flutter/material.dart';

import '../finance.dart';
import '../models.dart';
import '../state.dart';
import 'category_style.dart';

/// One transaction row: coloured category icon, description, amount.
class TxnTile extends StatelessWidget {
  final Txn txn;
  final VoidCallback? onTap;
  const TxnTile(this.txn, {super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final acc = s.p.accountById(txn.accountId);
    final cur = acc?.currency ?? 'AUD';
    final t = Theme.of(context);
    final incoming = txn.amount >= 0;
    final sub = StringBuffer(txn.category);
    if (acc != null) sub.write(' · ${acc.name}');
    if (txn.counterAmount != null && txn.amount != 0) {
      sub.write(
          ' · ₹${(txn.counterAmount! / txn.amount.abs()).toStringAsFixed(2)}/A\$');
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(children: [
          CatIcon(txn.category),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(txn.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
              Text(sub.toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.bodySmall
                      ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(
              '${incoming ? '+' : '−'}${formatMoney(txn.amount.abs(), cur)}',
              style: t.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: incoming ? const Color(0xFF2E7D32) : t.colorScheme.onSurface),
            ),
            if (cur == 'INR')
              Text('≈ ${formatMoney(s.toAud(txn.amount.abs(), 'INR'), 'AUD')}',
                  style: t.textTheme.bodySmall
                      ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ]),
        ]),
      ),
    );
  }
}

String dayLabel(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final base = '${wd[d.weekday - 1]} ${d.day} ${mo[d.month - 1]}';
  return d.year == now.year ? base : '$base ${d.year}';
}
