import 'dart:convert';
import 'package:http/http.dart' as http;

class FxQuote {
  final double audInr;
  final DateTime fetchedAt;
  final String source;
  const FxQuote(this.audInr, this.fetchedAt, this.source);
}

/// Live AUD->INR from free, key-less public APIs, with fallback.
class FxService {
  static const _timeout = Duration(seconds: 8);

  static Future<FxQuote?> fetchAudInr() async {
    // 1) Frankfurter (European Central Bank reference rates)
    try {
      final r = await http
          .get(Uri.parse('https://api.frankfurter.app/latest?from=AUD&to=INR'))
          .timeout(_timeout);
      if (r.statusCode == 200) {
        final j = jsonDecode(r.body) as Map<String, dynamic>;
        final v = (j['rates'] as Map)['INR'];
        if (v is num && v > 0) {
          return FxQuote(v.toDouble(), DateTime.now(), 'ECB via Frankfurter');
        }
      }
    } catch (_) {}
    // 2) ExchangeRate-API open endpoint
    try {
      final r = await http
          .get(Uri.parse('https://open.er-api.com/v6/latest/AUD'))
          .timeout(_timeout);
      if (r.statusCode == 200) {
        final j = jsonDecode(r.body) as Map<String, dynamic>;
        final v = (j['rates'] as Map)['INR'];
        if (v is num && v > 0) {
          return FxQuote(v.toDouble(), DateTime.now(), 'open.er-api.com');
        }
      }
    } catch (_) {}
    return null;
  }
}
