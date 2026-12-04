import 'dart:convert';
import 'package:http/http.dart' as http;

class FxQuote {
  final double audInr;
  final DateTime fetchedAt;
  final String source;
  const FxQuote(this.audInr, this.fetchedAt, this.source);
}

/// AUD->INR from free, key-less APIs, fastest first.
/// 1. Yahoo Finance AUDINR=X: forex market quote, moves every few seconds
///    while markets are open (Mon–Fri).
/// 2. Coinbase: live rate, refreshed about once a minute.
/// 3. Frankfurter (ECB) and 4. open.er-api: once-a-day fallbacks.
/// Every request bypasses caches so one tap always gets a fresh number.
class FxService {
  static const _timeout = Duration(seconds: 6);

  static double? _num(dynamic v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

  static const _noCache = {
    'Cache-Control': 'no-cache, no-store',
    'Pragma': 'no-cache',
    'User-Agent': 'Mozilla/5.0 (Linux; Android 14) PaisaPilot',
  };

  static String _bust() => DateTime.now().millisecondsSinceEpoch.toString();

  static Future<FxQuote?> fetchAudInr() async {
    // 1) Real-time forex quote
    for (final host in ['query1', 'query2']) {
      try {
        final r = await http
            .get(
                Uri.parse(
                    'https://$host.finance.yahoo.com/v8/finance/chart/AUDINR=X?interval=1m&range=1d&_=${_bust()}'),
                headers: _noCache)
            .timeout(_timeout);
        if (r.statusCode == 200) {
          final j = jsonDecode(r.body) as Map<String, dynamic>;
          final meta = (((j['chart'] as Map)['result'] as List).first as Map)['meta'] as Map;
          final v = _num(meta['regularMarketPrice']);
          final t = _num(meta['regularMarketTime']);
          if (v != null && v > 20 && v < 200) {
            final at = t == null
                ? DateTime.now()
                : DateTime.fromMillisecondsSinceEpoch(t.toInt() * 1000);
            return FxQuote(v, at, 'live market (Yahoo Finance)');
          }
        }
      } catch (_) {}
    }
    // 2) Live, about once a minute
    try {
      final r = await http
          .get(
              Uri.parse(
                  'https://api.coinbase.com/v2/exchange-rates?currency=AUD&_=${_bust()}'),
              headers: _noCache)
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
          .get(Uri.parse('https://api.frankfurter.app/latest?from=AUD&to=INR'), headers: _noCache)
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
          .get(Uri.parse('https://open.er-api.com/v6/latest/AUD'), headers: _noCache)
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
