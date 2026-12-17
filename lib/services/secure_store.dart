// Secrets (AI keys, the data-file key) live in the system keychain on the
// Mac and in the Android Keystore, never in the app's data file.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureStore {
  static const _s = FlutterSecureStorage(
    // Keystore-backed encrypted preferences.
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    // The Mac app isn't signed with an Apple Developer ID, so it can't use
    // the data-protection keychain; the login keychain works without it.
    mOptions: MacOsOptions(
      useDataProtectionKeyChain: false,
      accessibility: KeychainAccessibility.first_unlock,
    ),
  );

  /// The value, or null when it isn't set. Throws [SecureStoreError] when
  /// the keychain can't be read (e.g. the user denied access).
  static Future<String?> read(String key) async {
    try {
      return await _s.read(key: key);
    } catch (e) {
      throw SecureStoreError('$e');
    }
  }

  /// Saves [value] (or deletes the entry when it is empty). Returns false
  /// when the keychain isn't available.
  static Future<bool> write(String key, String value) async {
    try {
      if (value.isEmpty) {
        await _s.delete(key: key);
      } else {
        await _s.write(key: key, value: value);
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}

class SecureStoreError implements Exception {
  final String message;
  SecureStoreError(this.message);
  @override
  String toString() => message;
}
