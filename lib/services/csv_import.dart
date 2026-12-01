import '../models.dart';
import 'categorizer.dart';

/// Parses bank statement CSVs from Australian banks (CommBank, ANZ, NAB,
/// Westpac, ING, Up...) and Indian banks (SBI, HDFC exports saved as CSV).
/// Works with or without a header row and with single Amount or
/// separate Debit/Credit columns.
class CsvImporter {
  static List<List<String>> parseCsv(String input) {
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    bool inQuotes = false;
    final text = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    for (int i = 0; i < text.length; i++) {
      final c = text[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(c);
        }
      } else if (c == '"') {
        inQuotes = true;
      } else if (c == ',') {
        row.add(field.toString().trim());
        field.clear();
      } else if (c == '\n') {
        row.add(field.toString().trim());
        field.clear();
        if (row.any((f) => f.isNotEmpty)) rows.add(row);
        row = <String>[];
      } else {
        field.write(c);
      }
    }
    row.add(field.toString().trim());
    if (row.any((f) => f.isNotEmpty)) rows.add(row);
    return rows;
  }

  static const _months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };

  /// Accepts dd/MM/yyyy, dd-MM-yyyy, dd.MM.yyyy, yyyy-MM-dd, dd MMM yyyy,
  /// dd-MMM-yy, d/M/yy. Day-first is assumed (AU and India convention).
  static DateTime? parseDate(String s) {
    final t = s.trim();
    if (t.isEmpty) return null;
    var m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(t);
    if (m != null) {
      return _mk(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    }
    m = RegExp(r'^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{2,4})').firstMatch(t);
    if (m != null) {
      return _mk(_year(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
    }
    m = RegExp(r'^(\d{1,2})[ \-/]([A-Za-z]{3})[A-Za-z]*[ \-/,]*(\d{2,4})')
        .firstMatch(t);
    if (m != null) {
      final mon = _months[m[2]!.toLowerCase()];
      if (mon != null) return _mk(_year(m[3]!), mon, int.parse(m[1]!));
    }
    return null;
  }

  static int _year(String y) => y.length == 2 ? 2000 + int.parse(y) : int.parse(y);

  static DateTime? _mk(int y, int mo, int d) {
    if (mo < 1 || mo > 12 || d < 1 || d > 31 || y < 1990 || y > 2100) {
      return null;
    }
    return DateTime(y, mo, d);
  }

  /// "1,234.50", "-45.00", "(45.00)", "45.00 Dr", "A$12", "₹ 1,00,000.00 CR"
  static double? parseAmount(String s) {
    var t = s.trim();
    if (t.isEmpty) return null;
    bool neg = false;
    final lower = t.toLowerCase();
    if (lower.endsWith('dr')) {
      neg = true;
      t = t.substring(0, t.length - 2);
    } else if (lower.endsWith('cr')) {
      t = t.substring(0, t.length - 2);
    }
    if (t.startsWith('(') && t.endsWith(')')) {
      neg = true;
      t = t.substring(1, t.length - 1);
    }
    t = t.replaceAll(RegExp(r'[^0-9.\-+]'), '');
    if (t.isEmpty || t == '-' || t == '.') return null;
    final v = double.tryParse(t);
    if (v == null) return null;
    return neg ? -v.abs() : v;
  }

  static bool _isHeader(List<String> row) {
    final joined = row.join(' ').toLowerCase();
    return parseDate(row.isNotEmpty ? row.first : '') == null &&
        RegExp(r'date|description|narration|amount|debit|credit|particulars|details|withdrawal|deposit')
            .hasMatch(joined);
  }

  static int _find(List<String> header, List<String> keys) {
    for (int i = 0; i < header.length; i++) {
      final h = header[i].toLowerCase();
      if (keys.any(h.contains)) return i;
    }
    return -1;
  }

  /// Returns parsed transactions (not yet de-duplicated).
  static List<Txn> toTxns(String csv, String accountId) {
    final rows = parseCsv(csv);
    if (rows.isEmpty) return [];
    int start = 0;
    int dateCol = -1, descCol = -1, amtCol = -1, debitCol = -1, creditCol = -1;

    // Skip preamble lines (SBI statements have account info at the top).
    int headerIdx = -1;
    for (int i = 0; i < rows.length && i < 30; i++) {
      if (_isHeader(rows[i])) {
        headerIdx = i;
        break;
      }
    }
    if (headerIdx >= 0) {
      final h = rows[headerIdx];
      dateCol = _find(h, ['txn date', 'transaction date', 'date']);
      descCol = _find(h, ['description', 'narration', 'particulars', 'details', 'memo', 'payee']);
      debitCol = _find(h, ['debit', 'withdrawal']);
      creditCol = _find(h, ['credit', 'deposit']);
      amtCol = _find(h, ['amount']);
      start = headerIdx + 1;
    }

    final out = <Txn>[];
    for (int i = start; i < rows.length; i++) {
      final r = rows[i];
      // Infer columns per row if no header was found.
      int dc = dateCol, sc = descCol, ac = amtCol;
      if (dc < 0) dc = r.indexWhere((f) => parseDate(f) != null);
      if (dc < 0 || dc >= r.length) continue;
      final date = parseDate(r[dc]);
      if (date == null) continue;

      double? amount;
      if (debitCol >= 0 || creditCol >= 0) {
        final deb = debitCol >= 0 && debitCol < r.length ? parseAmount(r[debitCol]) : null;
        final cre = creditCol >= 0 && creditCol < r.length ? parseAmount(r[creditCol]) : null;
        if (deb != null && deb != 0) {
          amount = -deb.abs();
        } else if (cre != null && cre != 0) {
          amount = cre.abs();
        }
      }
      if (amount == null && ac >= 0 && ac < r.length) amount = parseAmount(r[ac]);
      if (amount == null) {
        // First numeric field after the date column (CommBank: date,amount,desc,balance).
        for (int c = 0; c < r.length; c++) {
          if (c == dc) continue;
          if (RegExp(r'[a-zA-Z]{3,}').hasMatch(r[c])) continue;
          final v = parseAmount(r[c]);
          if (v != null) {
            amount = v;
            ac = c;
            break;
          }
        }
      }
      if (amount == null || amount == 0) continue;

      if (sc < 0 || sc >= r.length) {
        // Longest mostly-text field.
        int best = -1, bestLen = 0;
        for (int c = 0; c < r.length; c++) {
          if (c == dc || c == ac) continue;
          final f = r[c];
          if (RegExp(r'[a-zA-Z]').hasMatch(f) && f.length > bestLen) {
            best = c;
            bestLen = f.length;
          }
        }
        sc = best;
      }
      final desc = sc >= 0 && sc < r.length ? r[sc] : 'Transaction';
      out.add(Txn(
        date: date,
        description: desc,
        amount: amount,
        accountId: accountId,
        category: Categorizer.categorize(desc, amount),
      ));
    }
    return out;
  }
}
