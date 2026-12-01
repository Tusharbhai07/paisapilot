import '../finance.dart';
import '../models.dart';

/// Compact text summary of a bank statement for the AI advisor.
/// Kept short on purpose: free AI tiers have small per-minute token limits.
String summariseStatement(List<Txn> txns, String accountName, String currency) {
  if (txns.isEmpty) return 'Statement for $accountName had no transactions.';
  final sorted = [...txns]..sort((a, b) => a.date.compareTo(b.date));
  String d(DateTime x) => x.toIso8601String().substring(0, 10);
  String m(double v) => formatMoney(v, currency);

  double inSum = 0, outSum = 0;
  final byCat = <String, double>{};
  final byMerchant = <String, double>{};
  final byMonth = <String, (double, double)>{};
  for (final t in sorted) {
    final key = t.date.toIso8601String().substring(0, 7);
    final cur = byMonth[key] ?? (0.0, 0.0);
    if (t.amount >= 0) {
      inSum += t.amount;
      byMonth[key] = (cur.$1 + t.amount, cur.$2);
    } else {
      outSum += -t.amount;
      byMonth[key] = (cur.$1, cur.$2 - t.amount);
      byCat[t.category] = (byCat[t.category] ?? 0) - t.amount;
      final name = t.description
          .replaceAll(RegExp(r'[0-9#*/\\-]+'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
          .split(' ')
          .take(3)
          .join(' ');
      if (name.isNotEmpty) byMerchant[name] = (byMerchant[name] ?? 0) - t.amount;
    }
  }
  List<MapEntry<String, double>> top(Map<String, double> mp, int n) =>
      (mp.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
          .take(n)
          .toList();
  final biggest = ([...sorted]..sort((a, b) => a.amount.compareTo(b.amount)))
      .where((t) => t.amount < 0)
      .take(5);

  final b = StringBuffer()
    ..writeln('ATTACHED BANK STATEMENT ($accountName, $currency)')
    ..writeln('Period ${d(sorted.first.date)} to ${d(sorted.last.date)}, ${txns.length} transactions')
    ..writeln('Money in ${m(inSum)}, money out ${m(outSum)}, net ${m(inSum - outSum)}')
    ..writeln('By month (in / out):');
  for (final e in byMonth.entries) {
    b.writeln(' - ${e.key}: ${m(e.value.$1)} / ${m(e.value.$2)}');
  }
  b.writeln('Spending by category:');
  for (final e in top(byCat, 8)) {
    b.writeln(' - ${e.key}: ${m(e.value)} (${(e.value / (outSum == 0 ? 1 : outSum) * 100).round()}%)');
  }
  b.writeln('Top payees:');
  for (final e in top(byMerchant, 8)) {
    b.writeln(' - ${e.key}: ${m(e.value)}');
  }
  b.writeln('Largest payments:');
  for (final t in biggest) {
    b.writeln(' - ${d(t.date)} ${t.description}: ${m(-t.amount)} [${t.category}]');
  }
  return b.toString();
}
