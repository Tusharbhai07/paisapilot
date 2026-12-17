// Encrypts the data file with AES-256-GCM. The key is random, made on this
// device, and kept in the keychain / Keystore (see secure_store.dart).
//
// Safety rules, so encryption can never cost the user their data:
// - an encrypted file is only written after the key has been saved AND read
//   back from the keychain;
// - if the keychain can't be read when an encrypted file exists, the app
//   reports "locked" and never writes over the file;
// - if the keychain doesn't work at all, the file stays unencrypted (as in
//   earlier versions) and Settings says so.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'secure_store.dart';

const _magic = 'PPV1';
const dataKeyName = 'paisapilot.data_key';

final _aes = AesGcm.with256bits();

/// Encrypted bytes: "PPV1" + 12-byte nonce + ciphertext + 16-byte tag.
Future<Uint8List> sealText(String text, List<int> key) async {
  final box = await _aes.encrypt(utf8.encode(text), secretKey: SecretKey(key));
  return Uint8List.fromList(
      [...ascii.encode(_magic), ...box.nonce, ...box.cipherText, ...box.mac.bytes]);
}

/// Decrypts [sealText] output. Throws if the key is wrong or the file was
/// changed (GCM checks integrity).
Future<String> openText(List<int> bytes, List<int> key) async {
  if (!isSealed(bytes)) throw const FormatException('Not an encrypted file');
  final body = bytes.sublist(4);
  if (body.length < 28) throw const FormatException('File is too short');
  final box = SecretBox(
    body.sublist(12, body.length - 16),
    nonce: body.sublist(0, 12),
    mac: Mac(body.sublist(body.length - 16)),
  );
  return utf8.decode(await _aes.decrypt(box, secretKey: SecretKey(key)));
}

bool isSealed(List<int> bytes) =>
    bytes.length >= 4 && ascii.decode(bytes.sublist(0, 4), allowInvalid: true) == _magic;

List<int> newDataKey() {
  final r = Random.secure();
  return List<int>.generate(32, (_) => r.nextInt(256));
}

/// The data-file key from the keychain, or null when none was made yet.
/// Throws [SecureStoreError] when the keychain can't be read.
Future<List<int>?> readDataKey() async {
  final v = await SecureStore.read(dataKeyName);
  if (v == null || v.isEmpty) return null;
  return base64Decode(v);
}

/// Makes and saves a new key, then reads it back. Null when the keychain
/// doesn't work here (the caller then keeps the file unencrypted).
Future<List<int>?> createDataKey() async {
  final k = newDataKey();
  if (!await SecureStore.write(dataKeyName, base64Encode(k))) return null;
  try {
    final back = await readDataKey();
    if (back == null || base64Encode(back) != base64Encode(k)) return null;
    return k;
  } catch (_) {
    return null;
  }
}
