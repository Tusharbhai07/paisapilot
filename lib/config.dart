// App-wide settings for updates. Edit kGithubRepo once before your first build.

/// Must match the `version:` line in pubspec.yaml (the release script keeps
/// them in sync).
const String kAppVersion = '1.1.0';

/// Your public GitHub repository as "username/repo", e.g. "tushar/paisapilot".
/// Releases (Android APK, macOS zip) and rules/tax_rules.json are read from here.
const String kGithubRepo = 'Tusharbhai07/paisapilot';

const String kRulesBranch = 'main';
const String kRulesPath = 'rules/tax_rules.json';

bool get kUpdatesConfigured => !kGithubRepo.startsWith('YOUR_');

/// Distribution channel, set at build time:
///   GitHub APK:   flutter build apk --release                 (default)
///   Google Play:  flutter build appbundle --dart-define=CHANNEL=play
/// Play builds never download or offer APKs (Play policy); updates come from
/// the Play Store. Both channels still download the tax-rules data file.
const String kChannel = String.fromEnvironment('CHANNEL', defaultValue: 'github');
bool get kIsPlayBuild => kChannel == 'play';
bool get kSelfUpdate => !kIsPlayBuild && kUpdatesConfigured;

/// Free hosted model used by default for the AI advisor (Groq free tier).
const String kGroqUrl = 'https://api.groq.com/openai/v1';
const String kGroqModel = 'openai/gpt-oss-120b';

/// Privacy policy hosted with GitHub Pages from the docs/ folder.
String get kPrivacyUrl {
  final parts = kGithubRepo.split('/');
  return parts.length == 2
      ? 'https://${parts[0].toLowerCase()}.github.io/${parts[1]}/privacy.html'
      : 'https://github.com/$kGithubRepo';
}
