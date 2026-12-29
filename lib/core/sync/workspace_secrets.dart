import '../crypto/vault.dart';
import 'snapshot.dart';

/// Converts the saved passwords and keys of a workspace between the two forms
/// they exist in.
///
/// On a device they are encrypted with its vault key, which other members don't
/// have. In a shared snapshot they are encrypted with the workspace key. Each
/// conversion creates a new ciphertext, so [open] reuses the local one for a
/// secret that didn't change; comparing and merging snapshots relies on that.
class WorkspaceSecrets {
  WorkspaceSecrets(this._vault, this._workspaceKey);

  final Vault _vault;
  final List<int> _workspaceKey;

  /// Marks secrets encrypted with the workspace key. Older versions shared the
  /// vault ciphertext, which only its author can read.
  static const _prefix = 'ws1:';

  static const _fields = {
    'hosts': ['encryptedPassword'],
    'groups': ['encryptedPassword'],
    'identities': ['encryptedKeyPem', 'encryptedPassphrase'],
    'tunnels': ['encryptedPassword'],
  };

  /// Prepares a local snapshot for sharing. Secrets this device can't read are
  /// passed on unchanged, so their author can still convert them.
  Future<SyncSnapshotData> seal(SyncSnapshotData local) =>
      _convert(local, (_, _, _, blob) async {
        if (blob.startsWith(_prefix)) return blob;
        final clear = await _tryLocal(blob);
        if (clear == null) return blob;
        return _prefix + await Vault.encryptWith(_workspaceKey, clear);
      });

  /// Turns a shared snapshot into its local form.
  ///
  /// [known] are local snapshots to reuse ciphertexts from, best match first.
  /// `outdated` tells that the shared snapshot has secrets that other members
  /// can't read but this device can, so it should be pushed again.
  Future<({SyncSnapshotData data, bool outdated})> open(
    SyncSnapshotData shared, {
    required List<SyncSnapshotData> known,
  }) async {
    final knownRows = [
      for (final snapshot in known)
        {
          for (final MapEntry(key: name, value: rows) in _collections(
            snapshot,
          ).entries)
            name: {for (final row in rows) row['id']: row},
        },
    ];
    var outdated = false;
    final data = await _convert(shared, (collection, row, field, blob) async {
      if (!blob.startsWith(_prefix)) {
        if (await _tryLocal(blob) != null) outdated = true;
        return blob;
      }
      String? clear;
      try {
        clear = await Vault.decryptWith(
          _workspaceKey,
          blob.substring(_prefix.length),
        );
      } catch (_) {
        // Left over from before a key rotation by an older version, which
        // didn't convert the secrets. A copy we still have replaces it.
      }
      for (final rows in knownRows) {
        final candidate = rows[collection]![row['id']]?[field];
        if (candidate is! String || candidate.isEmpty) continue;
        final value = await _tryLocal(candidate);
        if (value == null) continue;
        if (clear == null) outdated = true;
        if (clear == null || clear == value) return candidate;
      }
      return clear == null ? blob : _vault.encrypt(clear);
    });
    return (data: data, outdated: outdated);
  }

  Future<String?> _tryLocal(String blob) async {
    if (blob.startsWith(_prefix)) return null;
    try {
      return await _vault.decrypt(blob);
    } catch (_) {
      return null;
    }
  }

  static Map<String, List<Map<String, dynamic>>> _collections(
    SyncSnapshotData data,
  ) => {
    'hosts': data.hosts,
    'groups': data.groups,
    'identities': data.identities,
    'tunnels': data.tunnels,
  };

  static Future<SyncSnapshotData> _convert(
    SyncSnapshotData data,
    Future<String> Function(
      String collection,
      Map<String, dynamic> row,
      String field,
      String blob,
    )
    convert,
  ) async {
    final result = <String, List<Map<String, dynamic>>>{};
    for (final MapEntry(key: collection, value: rows) in _collections(
      data,
    ).entries) {
      final converted = <Map<String, dynamic>>[];
      for (final row in rows) {
        final copy = {...row};
        for (final field in _fields[collection]!) {
          final blob = row[field];
          if (blob is String && blob.isNotEmpty) {
            copy[field] = await convert(collection, row, field, blob);
          }
        }
        converted.add(copy);
      }
      result[collection] = converted;
    }
    return data.copyWith(
      hosts: result['hosts'],
      groups: result['groups'],
      identities: result['identities'],
      tunnels: result['tunnels'],
    );
  }
}
