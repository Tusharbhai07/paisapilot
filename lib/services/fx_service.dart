import 'dart:convert';
import 'package:http/http.dart' as http;

class FxQuote {
  final double audInr;
  final DateTime fetchedAt;
  final String source;
  const FxQuote(this.audInr, this.fetchedAt, this.source);
}

/// AUD->INR from free, key-less APIs.
/// 1. Coinbase: live market rate, updates every minute or so.
/// 2. Frankfurter (ECB reference rate) and 3. open.er-api: once-a-day
///    fallbacks if the live source is unreachable.
class FxService {
  static const _timeout = Duration(seconds: 8);

  static double? _num(dynamic v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

  static Future<FxQuote?> fetchAudInr() async {
    // 1) Live
    try {
      final r = await http
          .get(Uri.parse('https://api.coinbase.com/v2/exchange-rates?currency=AUD'))
          .timeout(_timeout);
      if (r.statusCode == 200) {
        final j = jsonDecode(r.body) as Map<String, dynamic>;
        final v = _num(((j['data'] as Map)['rates'] as Map)['INR']);
        if (v != null && v > 20 && v < 200) {
          return FxQuote(v, DateTime.now(), 'live (Coinbase)');
        }
      }
    } catch (_) {}
    // 2) Daily ECB reference rate
    try {
      final r = await http
          .get(Uri.parse('https://api.frankfurter.app/latest?from=AUD&to=INR'))
          .timeout(_timeout);
      if (r.statusCode == 200) {
        final j = jsonDecode(r.body) as Map<String, dynamic>;
        final v = _num((j['rates'] as Map)['INR']);
        if (v != null && v > 0) {
          return FxQuote(v, DateTime.now(), 'daily ECB rate (${j['date'] ?? 'today'})');
        }
      }
    } catch (_) {}
    // 3) Daily open rate
    try {
      final r = await http
          .get(Uri.parse('https://open.er-api.com/v6/latest/AUD'))
          .timeout(_timeout);
      if (r.statusCode == 200) {
        final j = jsonDecode(r.body) as Map<String, dynamic>;
        final v = _num((j['rates'] as Map)['INR']);
        if (v != null && v > 0) {
          return FxQuote(v, DateTime.now(), 'daily rate (open.er-api)');
        }
      }
    } catch (_) {}
    return null;
  }
}
