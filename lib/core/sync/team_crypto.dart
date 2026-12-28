import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'sync_crypto.dart';

class TeamCrypto {
  static Future<({String publicKey, String privateKey})>
  generateKeypair() async {
    final x = X25519();
    final kp = await x.newKeyPair();
    final pk = await kp.extractPublicKey();
    final sk = await kp.extractPrivateKeyBytes();
    return (publicKey: base64Encode(pk.bytes), privateKey: base64Encode(sk));
  }

  static Future<String> wrapPrivateKeyForStorage(
    String privateKeyB64,
    SecretKey syncKey,
  ) async {
    return SyncCrypto.encryptString(privateKeyB64, syncKey);
  }

  static Future<String> unwrapPrivateKeyFromStorage(
    String wrappedPrivateKey,
    SecretKey syncKey,
  ) async {
    return SyncCrypto.decryptString(wrappedPrivateKey, syncKey);
  }

  static Future<SecretKey> sharedSecret({
    required SimpleKeyPair keyPair,
    required String remotePublicKeyB64,
  }) async {
    final x = X25519();
    final remotePublic = SimplePublicKey(
      base64Decode(remotePublicKeyB64),
      type: KeyPairType.x25519,
    );
    return x.sharedSecretKey(keyPair: keyPair, remotePublicKey: remotePublic);
  }

  /// Marks keys sealed by [sealWorkspaceKey]. Blobs without it were made by
  /// older versions, which encrypted with the sender's own key pair.
  static const _sealedPrefix = 'v2:';
  static const _publicKeyLength = 32;

  /// Encrypts a workspace key so that only the owner of [recipientPublicKeyB64]
  /// can read it. A one-off key pair is used and its public key is stored along
  /// with the result, so the recipient doesn't need to know who the sender was.
  static Future<String> sealWorkspaceKey({
    required String workspaceKeyB64,
    required String recipientPublicKeyB64,
  }) async {
    final ephemeral = await X25519().newKeyPair();
    final ephemeralPublic = (await ephemeral.extractPublicKey()).bytes;
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(workspaceKeyB64),
      secretKey: await _sealingKey(
        await sharedSecret(
          keyPair: ephemeral,
          remotePublicKeyB64: recipientPublicKeyB64,
        ),
        ephemeralPublic,
        base64Decode(recipientPublicKeyB64),
      ),
    );
    return _sealedPrefix +
        base64Encode([...ephemeralPublic, ...box.concatenation()]);
  }

  /// Decrypts a workspace key addressed to [keyPair].
  ///
  /// Keys from older versions don't say who sent them, so those are tried
  /// against every key in [senderPublicKeysB64].
  static Future<String> openWorkspaceKey({
    required String wrappedWorkspaceKey,
    required SimpleKeyPair keyPair,
    required Iterable<String> senderPublicKeysB64,
  }) async {
    if (wrappedWorkspaceKey.startsWith(_sealedPrefix)) {
      final bytes = base64Decode(
        wrappedWorkspaceKey.substring(_sealedPrefix.length),
      );
      if (bytes.length <= _publicKeyLength) {
        throw const FormatException('Truncated workspace key');
      }
      final ephemeralPublic = bytes.sublist(0, _publicKeyLength);
      return _decrypt(
        bytes.sublist(_publicKeyLength),
        await _sealingKey(
          await sharedSecret(
            keyPair: keyPair,
            remotePublicKeyB64: base64Encode(ephemeralPublic),
          ),
          ephemeralPublic,
          (await keyPair.extractPublicKey()).bytes,
        ),
      );
    }

    final bytes = base64Decode(wrappedWorkspaceKey);
    for (final sender in senderPublicKeysB64) {
      try {
        return await _decrypt(
          bytes,
          await sharedSecret(keyPair: keyPair, remotePublicKeyB64: sender),
        );
      } on SecretBoxAuthenticationError {
        // Not from this sender.
      }
    }
    throw StateError('The workspace key cannot be decrypted with your key');
  }

  static Future<String> _decrypt(List<int> data, SecretKey key) async {
    final box = SecretBox.fromConcatenation(
      data,
      nonceLength: AesGcm.defaultNonceLength,
      macLength: AesGcm.aesGcmMac.macLength,
    );
    return utf8.decode(
      await AesGcm.with256bits().decrypt(box, secretKey: key),
    );
  }

  /// Derives the encryption key, bound to both public keys involved.
  static Future<SecretKey> _sealingKey(
    SecretKey shared,
    List<int> ephemeralPublic,
    List<int> recipientPublic,
  ) {
    return Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: shared,
      nonce: [...ephemeralPublic, ...recipientPublic],
      info: utf8.encode('connexia-workspace-key-v2'),
    );
  }

  static String generateWorkspaceKey() {
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    return base64Encode(bytes);
  }
}
