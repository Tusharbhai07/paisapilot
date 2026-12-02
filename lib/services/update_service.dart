import 'dart:convert';
import 'dart:io' show Platform;

import 'package:http/http.dart' as http;

import '../config.dart';

class ReleaseInfo {
  final String version; // without the leading "v"
  final String notes;
  final String pageUrl;
  final String? downloadUrl; // the APK on Android, the zip on macOS
  final DateTime? publishedAt;
  const ReleaseInfo(
      this.version, this.notes, this.pageUrl, this.downloadUrl, this.publishedAt);
}

/// Compares dotted versions like "1.10.2" or "v2026.11.1". Returns <0, 0, >0.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v
      .replaceFirst(RegExp(r'^[vV]'), '')
      .split(RegExp(r'[.+\-]'))
      .map((p) => int.tryParse(p) ?? 0)
      .toList();
  final x = parts(a), y = parts(b);
  for (int i = 0; i < x.length || i < y.length; i++) {
    final p = i < x.length ? x[i] : 0;
    final q = i < y.length ? y[i] : 0;
    if (p != q) return p.compareTo(q);
  }
  return 0;
}

class UpdateService {
  static const _timeout = Duration(seconds: 10);

  /// Whether a release file is the build for this device.
  static bool _isForThisPlatform(String fileName) {
    final n = fileName.toLowerCase();
    return Platform.isMacOS ? n.endsWith('-macos.zip') : n.endsWith('.apk');
  }

  /// Latest published GitHub release, or null if unavailable.
  static Future<ReleaseInfo?> latestRelease() async {
    if (!kUpdatesConfigured) return null;
    try {
      final r = await http.get(
        Uri.parse('https://api.github.com/repos/$kGithubRepo/releases/latest'),
        headers: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'PaisaPilot/$kAppVersion',
        },
      ).timeout(_timeout);
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      String? download;
      for (final a in (j['assets'] as List? ?? const [])) {
        final m = a as Map;
        if (_isForThisPlatform('${m['name']}')) {
          download = '${m['browser_download_url']}';
          break;
        }
      }
      return ReleaseInfo(
        '${j['tag_name'] ?? ''}'.replaceFirst(RegExp(r'^[vV]'), ''),
        '${j['body'] ?? ''}'.trim(),
        '${j['html_url'] ?? 'https://github.com/$kGithubRepo/releases'}',
        download,
        DateTime.tryParse('${j['published_at']}'),
      );
    } catch (_) {
      return null;
    }
  }

  /// Raw text of the rules file from the repository, or null.
  static Future<String?> fetchRules() async {
    if (!kUpdatesConfigured) return null;
    try {
      final r = await http
          .get(Uri.parse(
              'https://raw.githubusercontent.com/$kGithubRepo/$kRulesBranch/$kRulesPath'))
          .timeout(_timeout);
      if (r.statusCode != 200) return null;
      return utf8.decode(r.bodyBytes);
    } catch (_) {
      return null;
    }
  }
}
