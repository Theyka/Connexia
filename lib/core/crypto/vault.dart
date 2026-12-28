import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'secret_storage.dart';

class Vault {
  static const String _masterKeyKey = 'connexia_master_key_v1';

  final SecretStorage _storage;
  Uint8List? _masterKey;

  Vault(this._storage);

  Future<Uint8List> _ensureMasterKey() async {
    final cached = _masterKey;
    if (cached != null) return cached;

    final stored = await _storage.read(_masterKeyKey);
    if (stored != null) {
      _masterKey = base64Decode(stored);
      return _masterKey!;
    }

    final random = Random.secure();
    final key = Uint8List.fromList(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    await _storage.write(_masterKeyKey, base64Encode(key));
    _masterKey = key;
    return key;
  }

  Future<String?> exportKey() async {
    final stored = await _storage.read(_masterKeyKey);
    if (stored == null) return null;
    _masterKey = base64Decode(stored);
    return stored;
  }

  Future<void> adoptKey(String base64Key) async {
    final key = base64Decode(base64Key);
    if (key.length != 32) {
      throw ArgumentError('Vault master key must be 32 bytes');
    }
    _masterKey = key;
    await _storage.write(_masterKeyKey, base64Key);
  }

  Future<String> encrypt(String plaintext) async =>
      encryptWith(await _ensureMasterKey(), plaintext);

  Future<String> decrypt(String ciphertext) async =>
      decryptWith(await _ensureMasterKey(), ciphertext);

  /// Encrypts with an explicit [masterKey] instead of the vault's own.
  static Future<String> encryptWith(
    List<int> masterKey,
    String plaintext,
  ) async {
    final secretBox = await AesGcm.with256bits().encrypt(
      utf8.encode(plaintext),
      secretKey: SecretKey(masterKey),
    );
    return base64Encode(secretBox.concatenation());
  }

  /// Decrypts with an explicit [masterKey] instead of the vault's own.
  static Future<String> decryptWith(
    List<int> masterKey,
    String ciphertext,
  ) async {
    final secretBox = SecretBox.fromConcatenation(
      base64Decode(ciphertext),
      nonceLength: AesGcm.defaultNonceLength,
      macLength: AesGcm.aesGcmMac.macLength,
    );
    final clearText = await AesGcm.with256bits().decrypt(
      secretBox,
      secretKey: SecretKey(masterKey),
    );
    return utf8.decode(clearText);
  }
}
