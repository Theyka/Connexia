import 'dart:convert';

import 'package:drift/drift.dart' as drift;

import '../db/database.dart';

const excludedSettingKeys = {
  'windowSize',
  'windowPosition',

  'syncServerUrl',
  'syncEmail',
  'syncUserId',
  'syncRevision',
  'syncLastPulledAt',
  'syncLastLocalWriteAt',
  'syncDirty',
  'syncLastPayloadHash',
  'syncBaseSnapshot',
  'syncBaseRevision',

  // Update checks are device-local; they should not travel through sync.
  'updateSkippedVersion',
  'updateLastCheckAt',
};

/// Per-workspace sync state is device-local as well. On another device, which
/// has the baseline but not the rows, every row would look deleted.
bool isDeviceLocalSetting(String key) =>
    excludedSettingKeys.contains(key) ||
    // How the app looks: theme, sidebar and so on.
    key.startsWith('ui.') ||
    key.startsWith('syncBaseSnapshot.') ||
    key.startsWith('syncBaseRevision.') ||
    key.startsWith('syncBaseFormat.');

const Duration syncRetentionWindow = Duration(days: 3);

/// Current snapshot format. Bumped when the payload gains fields that older
/// clients would otherwise drop (e.g. group `protocol`/`port`/`domain`).
const int currentSyncFormatVersion = 3;

class SyncSnapshotData {
  final int formatVersion;
  final List<Map<String, dynamic>> hosts;
  final List<Map<String, dynamic>> groups;
  final List<Map<String, dynamic>> identities;
  final List<Map<String, dynamic>> knownHosts;
  final List<Map<String, dynamic>> snippets;
  final List<Map<String, dynamic>> sessionLogs;
  final List<Map<String, dynamic>> themes;
  final List<Map<String, dynamic>> tunnels;
  final List<Map<String, dynamic>> metrics;
  final Map<String, String> settings;

  const SyncSnapshotData({
    this.formatVersion = currentSyncFormatVersion,
    required this.hosts,
    required this.groups,
    required this.identities,
    required this.knownHosts,
    required this.snippets,
    required this.sessionLogs,
    required this.themes,
    required this.tunnels,
    required this.metrics,
    required this.settings,
  });

  bool get isEmpty =>
      hosts.isEmpty &&
      groups.isEmpty &&
      identities.isEmpty &&
      knownHosts.isEmpty &&
      snippets.isEmpty &&
      sessionLogs.isEmpty &&
      themes.isEmpty &&
      tunnels.isEmpty &&
      metrics.isEmpty &&
      settings.isEmpty;

  /// An empty snapshot, used as the merge base on the very first sync.
  static SyncSnapshotData empty() => const SyncSnapshotData(
    hosts: [],
    groups: [],
    identities: [],
    knownHosts: [],
    snippets: [],
    sessionLogs: [],
    themes: [],
    tunnels: [],
    metrics: [],
    settings: {},
  );

  DateTime get modifiedAt {
    DateTime? latest;
    void consider(Object? value) {
      final date = _date(value);
      if (date != null && (latest == null || date.isAfter(latest!))) {
        latest = date;
      }
    }

    for (final host in hosts) {
      consider(host['lastConnected']);
    }
    for (final identity in identities) {
      consider(identity['createdAt']);
    }
    for (final knownHost in knownHosts) {
      consider(knownHost['firstSeen']);
      consider(knownHost['lastSeen']);
    }
    for (final snippet in snippets) {
      consider(snippet['createdAt']);
      consider(snippet['updatedAt']);
    }
    for (final sessionLog in sessionLogs) {
      consider(sessionLog['connectedAt']);
      consider(sessionLog['disconnectedAt']);
    }
    for (final theme in themes) {
      consider(theme['createdAt']);
    }
    for (final tunnel in tunnels) {
      consider(tunnel['createdAt']);
    }
    return latest ?? DateTime.fromMillisecondsSinceEpoch(0);
  }

  SyncSnapshotData copyWith({
    List<Map<String, dynamic>>? hosts,
    List<Map<String, dynamic>>? groups,
    List<Map<String, dynamic>>? identities,
    List<Map<String, dynamic>>? snippets,
    List<Map<String, dynamic>>? tunnels,
  }) => SyncSnapshotData(
    formatVersion: formatVersion,
    hosts: hosts ?? this.hosts,
    groups: groups ?? this.groups,
    identities: identities ?? this.identities,
    knownHosts: knownHosts,
    snippets: snippets ?? this.snippets,
    sessionLogs: sessionLogs,
    themes: themes,
    tunnels: tunnels ?? this.tunnels,
    metrics: metrics,
    settings: settings,
  );

  /// This snapshot without what is personal to each member of a workspace.
  /// When a member last connected would otherwise count as an edit of the host,
  /// and could win against a real one.
  SyncSnapshotData withoutPersonalFields() => copyWith(
    hosts: [
      for (final host in hosts) {...host}..remove('lastConnected'),
    ],
  );

  /// This snapshot without the workspace rows that [other] doesn't have.
  SyncSnapshotData onlyRowsIn(SyncSnapshotData other) {
    List<Map<String, dynamic>> keep(
      List<Map<String, dynamic>> rows,
      List<Map<String, dynamic>> others,
    ) {
      final ids = {for (final row in others) row['id']};
      return [
        for (final row in rows)
          if (ids.contains(row['id'])) row,
      ];
    }

    return copyWith(
      hosts: keep(hosts, other.hosts),
      groups: keep(groups, other.groups),
      identities: keep(identities, other.identities),
      snippets: keep(snippets, other.snippets),
      tunnels: keep(tunnels, other.tunnels),
    );
  }

  Map<String, dynamic> toJson() => {
    'formatVersion': formatVersion,
    'hosts': hosts,
    'groups': groups,
    'identities': identities,
    'knownHosts': knownHosts,
    'snippets': snippets,
    'sessionLogs': sessionLogs,
    'themes': themes,
    'tunnels': tunnels,
    'metrics': metrics,
    'settings': settings,
  };

  static SyncSnapshotData fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> list(String key) =>
        (json[key] as List<dynamic>? ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
    return SyncSnapshotData(
      formatVersion: (json['formatVersion'] as num?)?.toInt() ?? 1,
      hosts: list('hosts'),
      groups: list('groups'),
      identities: list('identities'),
      knownHosts: list('knownHosts'),
      snippets: list('snippets'),
      sessionLogs: list('sessionLogs'),
      themes: list('themes'),
      tunnels: list('tunnels'),
      metrics: list('metrics'),
      // Snapshots from older versions can contain device-local settings.
      settings: Map<String, String>.from(json['settings'] as Map? ?? const {})
        ..removeWhere((key, _) => isDeviceLocalSetting(key)),
    );
  }
}

/// Rows are exported with dates as milliseconds, metrics with ISO strings.
DateTime? _date(Object? value) => switch (value) {
  num() => DateTime.fromMillisecondsSinceEpoch(value.toInt()),
  String() => DateTime.tryParse(value),
  _ => null,
};

int _int(Object? value, int fallback) =>
    value is int ? value : (value is num ? value.toInt() : fallback);

bool _bool(Object? value, bool fallback) => value is bool ? value : fallback;

double? _double(Object? value) => value is num ? value.toDouble() : null;

int? _intOrNull(Object? value) => value is num ? value.toInt() : null;

Map<String, dynamic> _metricToJson(HostMetric row) => {
  'id': row.id,
  'hostId': row.hostId,
  'ts': row.ts.toIso8601String(),
  'cpuPct': row.cpuPct,
  'memPct': row.memPct,
  'memUsedMb': row.memUsedMb,
  'memTotalMb': row.memTotalMb,
  'diskPct': row.diskPct,
  'diskUsedGb': row.diskUsedGb,
  'diskTotalGb': row.diskTotalGb,
  'netRx': row.netRx,
  'netTx': row.netTx,
  'netRxCum': row.netRxCum,
  'netTxCum': row.netTxCum,
  'load1': row.load1,
  'load5': row.load5,
  'load15': row.load15,
  'temp': row.temp,
  'procCount': row.procCount,
  'uptimeSec': row.uptimeSec,
  'sysInfo': row.sysInfo,
};

HostMetricsCompanion _metricFromJson(Map<String, dynamic> json) =>
    HostMetricsCompanion(
      hostId: drift.Value((json['hostId'] ?? '') as String),
      ts: drift.Value(_date(json['ts']) ?? DateTime.now()),
      cpuPct: drift.Value(_double(json['cpuPct'])),
      memPct: drift.Value(_double(json['memPct']) ?? 0.0),
      memUsedMb: drift.Value(_double(json['memUsedMb'])),
      memTotalMb: drift.Value(_double(json['memTotalMb'])),
      diskPct: drift.Value(_double(json['diskPct'])),
      diskUsedGb: drift.Value(_double(json['diskUsedGb'])),
      diskTotalGb: drift.Value(_double(json['diskTotalGb'])),
      netRx: drift.Value(_double(json['netRx'])),
      netTx: drift.Value(_double(json['netTx'])),
      netRxCum: drift.Value(_double(json['netRxCum'])),
      netTxCum: drift.Value(_double(json['netTxCum'])),
      load1: drift.Value(_double(json['load1'])),
      load5: drift.Value(_double(json['load5'])),
      load15: drift.Value(_double(json['load15'])),
      temp: drift.Value(_double(json['temp'])),
      procCount: drift.Value(_intOrNull(json['procCount'])),
      uptimeSec: drift.Value(_intOrNull(json['uptimeSec'])),
      sysInfo: drift.Value(json['sysInfo'] as String?),
    );

Future<SyncSnapshotData> exportSnapshot(AppDatabase db) async {
  final settings = await db.allSettings();
  final cutoff = DateTime.now().subtract(syncRetentionWindow);
  return SyncSnapshotData(
    hosts: (await db.allHostsInScope(null)).map((h) => h.toJson()).toList(),
    groups: (await db.allGroupsInScope(null)).map((g) => g.toJson()).toList(),
    identities: (await db.allIdentitiesInScope(
      null,
    )).map((i) => i.toJson()).toList(),
    knownHosts: (await db.allKnownHosts()).map((k) => k.toJson()).toList(),
    snippets: (await db.allSnippetsInScope(
      null,
    )).map((s) => s.toJson()).toList(),
    sessionLogs: (await db.getSessionLogsUnbounded())
        .where((l) => l.connectedAt.isAfter(cutoff))
        .map((l) => l.toJson())
        .toList(),
    themes: (await db.allThemes()).map((t) => t.toJson()).toList(),
    tunnels: (await db.allTunnelsInScope(null)).map((t) => t.toJson()).toList(),
    metrics: (await db.hostMetricsForSync())
        .where((m) => m.ts.isAfter(cutoff))
        .map(_metricToJson)
        .toList(),
    settings: {
      for (final entry in settings)
        if (!isDeviceLocalSetting(entry.key)) entry.key: entry.value,
    },
  );
}

Future<SyncSnapshotData> exportWorkspaceSnapshot(
  AppDatabase db,
  String workspaceId,
) async {
  return SyncSnapshotData(
    hosts: (await db.allHostsInScope(
      workspaceId,
    )).map((h) => h.toJson()..remove('lastConnected')).toList(),
    groups: (await db.allGroupsInScope(
      workspaceId,
    )).map((g) => g.toJson()).toList(),
    identities: (await db.allIdentitiesInScope(
      workspaceId,
    )).map((i) => i.toJson()).toList(),
    knownHosts: const [],
    snippets: (await db.allSnippetsInScope(
      workspaceId,
    )).map((s) => s.toJson()).toList(),
    sessionLogs: const [],
    themes: const [],
    tunnels: (await db.allTunnelsInScope(
      workspaceId,
    )).map((t) => t.toJson()).toList(),
    metrics: const [],
    settings: const {},
  );
}

Future<void> importSnapshot(AppDatabase db, SyncSnapshotData snapshot) async {
  if (snapshot.formatVersion > currentSyncFormatVersion) {
    throw StateError(
      'Snapshot format v${snapshot.formatVersion} is newer than the '
      'supported v$currentSyncFormatVersion',
    );
  }
  final preserved = await db.allSettings();
  final metricHostIds = <String>{
    for (final m in snapshot.metrics) m['hostId'] as String? ?? '',
  }..remove('');
  final metricIds = await db.hostMetricIdsByHostTs(metricHostIds);
  await db.transaction(() async {
    await db.clearPersonalForSync(
      sessionLogCutoff: DateTime.now().subtract(syncRetentionWindow),
    );
    await db.batch((batch) {
      _insertScoped(batch, db, snapshot, workspaceId: null);
      _insertUnscoped(batch, db, snapshot, metricIds: metricIds);
      for (final entry in preserved) {
        if (isDeviceLocalSetting(entry.key)) {
          batch.insert(
            db.settingsTable,
            SettingsTableCompanion(
              key: drift.Value(entry.key),
              value: drift.Value(entry.value),
            ),
            mode: drift.InsertMode.insertOrReplace,
          );
        }
      }
    });
    for (final hostId in metricHostIds) {
      await db.pruneHostMetrics(hostId);
    }
  });
}

Future<void> importWorkspaceSnapshot(
  AppDatabase db,
  String workspaceId,
  SyncSnapshotData snapshot,
) async {
  if (snapshot.formatVersion > currentSyncFormatVersion) {
    throw StateError(
      'Snapshot format v${snapshot.formatVersion} is newer than the '
      'supported v$currentSyncFormatVersion',
    );
  }
  await db.transaction(() async {
    await db.clearWorkspaceForSync(workspaceId);
    await db.batch((batch) {
      _insertScoped(batch, db, snapshot, workspaceId: workspaceId);
    });
  });
}

/// Outcome of a three-way merge between the last synced base snapshot and the
/// local/remote snapshots.
class SyncMergeResult {
  final SyncSnapshotData merged;

  /// Entity ids, keyed by collection, that must be deleted locally because
  /// another device removed them.
  final Map<String, Set<String>> deletions;

  const SyncMergeResult(this.merged, this.deletions);
}

/// Three-way merges [base] (last successfully synced snapshot), [local] and
/// [remote] into a single snapshot where no independent add/update/delete is
/// lost. When both sides changed the same record, remote wins unless only the
/// local side changed relative to [base].
SyncMergeResult mergeSnapshots({
  required SyncSnapshotData base,
  required SyncSnapshotData local,
  required SyncSnapshotData remote,
}) {
  if (remote.formatVersion > currentSyncFormatVersion) {
    // Merging would drop the fields this version doesn't know.
    throw StateError(
      'This data was saved by a newer version of Connexia. Update the app to '
      'sync it.',
    );
  }
  final deletions = <String, Set<String>>{};
  return SyncMergeResult(
    SyncSnapshotData(
      hosts: _mergeRows(
        base.hosts,
        local.hosts,
        remote.hosts,
        _rowId,
        deletions,
        'hosts',
      ),
      groups: _mergeRows(
        base.groups,
        local.groups,
        remote.groups,
        _rowId,
        deletions,
        'groups',
      ),
      identities: _mergeRows(
        base.identities,
        local.identities,
        remote.identities,
        _rowId,
        deletions,
        'identities',
      ),
      knownHosts: _mergeRows(
        base.knownHosts,
        local.knownHosts,
        remote.knownHosts,
        (row) => row['hostKey'] as String? ?? '',
        deletions,
        'knownHosts',
      ),
      snippets: _mergeRows(
        base.snippets,
        local.snippets,
        remote.snippets,
        _rowId,
        deletions,
        'snippets',
      ),
      sessionLogs: _mergeRows(
        base.sessionLogs,
        local.sessionLogs,
        remote.sessionLogs,
        _rowId,
        deletions,
        'sessionLogs',
      ),
      themes: _mergeRows(
        base.themes,
        local.themes,
        remote.themes,
        _rowId,
        deletions,
        'themes',
      ),
      tunnels: _mergeRows(
        base.tunnels,
        local.tunnels,
        remote.tunnels,
        _rowId,
        deletions,
        'tunnels',
      ),
      metrics: _mergeRows(
        base.metrics,
        local.metrics,
        remote.metrics,
        _metricId,
        deletions,
        'metrics',
      ),
      settings: _mergeSettings(base.settings, local.settings, remote.settings),
    ),
    deletions,
  );
}

String _rowId(Map<String, dynamic> row) => row['id'] as String? ?? '';

String _metricId(Map<String, dynamic> row) {
  final hostId = row['hostId'] as String? ?? '';
  final ts = _date(row['ts'])?.millisecondsSinceEpoch;
  return '$hostId|$ts';
}

List<Map<String, dynamic>> _mergeRows(
  List<Map<String, dynamic>> base,
  List<Map<String, dynamic>> local,
  List<Map<String, dynamic>> remote,
  String Function(Map<String, dynamic>) idOf,
  Map<String, Set<String>> deletions,
  String collection,
) {
  final baseById = {for (final row in base) idOf(row): row};
  final localById = {for (final row in local) idOf(row): row};
  final remoteById = {for (final row in remote) idOf(row): row};
  final ids = <String>{...localById.keys, ...remoteById.keys}.toList()..sort();

  final merged = <Map<String, dynamic>>[];
  for (final id in ids) {
    final localRow = localById[id];
    final remoteRow = remoteById[id];
    final baseRow = baseById[id];

    if (localRow != null && remoteRow != null) {
      if (_deepEquals(localRow, remoteRow)) {
        merged.add(localRow);
        continue;
      }
      final localChanged = baseRow == null || !_deepEquals(localRow, baseRow);
      final remoteChanged = baseRow == null || !_deepEquals(remoteRow, baseRow);
      merged.add((localChanged && !remoteChanged) ? localRow : remoteRow);
    } else if (localRow != null) {
      if (baseRow != null) {
        // Remote removed it: delete locally.
        (deletions[collection] ??= <String>{}).add(id);
      } else {
        merged.add(localRow); // Local addition.
      }
    } else if (remoteRow != null) {
      // Remote-only row: keep remote additions; drop rows the other device
      // deleted locally (they were in the base but not locally anymore).
      if (baseRow == null) merged.add(remoteRow);
    }
  }
  return merged;
}

Map<String, String> _mergeSettings(
  Map<String, String> base,
  Map<String, String> local,
  Map<String, String> remote,
) {
  final keys = <String>{...local.keys, ...remote.keys}.toList()..sort();
  final merged = <String, String>{};
  for (final key in keys) {
    final baseValue = base[key];
    final localValue = local[key];
    final remoteValue = remote[key];

    if (localValue == null && remoteValue == null) {
      continue;
    }
    if (localValue == null) {
      if (baseValue == null) merged[key] = remoteValue!; // Remote addition.
      // else: local deleted -> omit.
    } else if (remoteValue == null) {
      if (baseValue == null) merged[key] = localValue; // Local addition.
      // else: remote deleted -> omit.
    } else if (localValue == remoteValue) {
      merged[key] = localValue;
    } else {
      final localChanged = baseValue == null || baseValue != localValue;
      final remoteChanged = baseValue == null || baseValue != remoteValue;
      merged[key] = (localChanged && !remoteChanged) ? localValue : remoteValue;
    }
  }
  return merged;
}

/// Order-insensitive structural equality between two snapshots. Rows are
/// matched by id (so list ordering does not matter) and settings by key.
bool snapshotsEqual(SyncSnapshotData a, SyncSnapshotData b) {
  bool rowsEqual(
    List<Map<String, dynamic>> x,
    List<Map<String, dynamic>> y,
    String Function(Map<String, dynamic>) idOf,
  ) {
    if (x.length != y.length) return false;
    final yById = {for (final row in y) idOf(row): row};
    for (final row in x) {
      final other = yById[idOf(row)];
      if (other == null || !_deepEquals(row, other)) return false;
    }
    return true;
  }

  return rowsEqual(a.hosts, b.hosts, _rowId) &&
      rowsEqual(a.groups, b.groups, _rowId) &&
      rowsEqual(a.identities, b.identities, _rowId) &&
      rowsEqual(
        a.knownHosts,
        b.knownHosts,
        (row) => row['hostKey'] as String? ?? '',
      ) &&
      rowsEqual(a.snippets, b.snippets, _rowId) &&
      rowsEqual(a.sessionLogs, b.sessionLogs, _rowId) &&
      rowsEqual(a.themes, b.themes, _rowId) &&
      rowsEqual(a.tunnels, b.tunnels, _rowId) &&
      rowsEqual(a.metrics, b.metrics, _metricId) &&
      _deepEquals(a.settings, b.settings);
}

bool _deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// Applies a merged snapshot without clearing unrelated local rows: every
/// entity is upserted and only the ids another device deleted are removed.
Future<void> applyMergedSnapshot(
  AppDatabase db,
  SyncSnapshotData merged, {
  Map<String, Set<String>> deletions = const {},
}) async {
  if (merged.formatVersion > currentSyncFormatVersion) {
    throw StateError(
      'Snapshot format v${merged.formatVersion} is newer than the '
      'supported v$currentSyncFormatVersion',
    );
  }

  final metricHostIds = <String>{
    for (final m in merged.metrics) m['hostId'] as String? ?? '',
  }..remove('');
  final metricIds = await db.hostMetricIdsByHostTs(metricHostIds);

  Future<void> deleteIds<T extends drift.Table, D>(
    drift.TableInfo<T, D> table,
    drift.Expression<bool> Function(T) filter,
    Set<String>? ids,
  ) async {
    if (ids == null || ids.isEmpty) return;
    await (db.delete(table)..where(filter)).go();
  }

  await db.transaction(() async {
    await db.batch((batch) {
      _insertScoped(batch, db, merged, workspaceId: null);
      _insertUnscoped(batch, db, merged, metricIds: metricIds);
    });

    await deleteIds(
      db.hosts,
      (t) => t.id.isIn(deletions['hosts']!.toList()),
      deletions['hosts'],
    );
    await deleteIds(
      db.groups,
      (t) => t.id.isIn(deletions['groups']!.toList()),
      deletions['groups'],
    );
    await deleteIds(
      db.identities,
      (t) => t.id.isIn(deletions['identities']!.toList()),
      deletions['identities'],
    );
    await deleteIds(
      db.snippets,
      (t) => t.id.isIn(deletions['snippets']!.toList()),
      deletions['snippets'],
    );
    await deleteIds(
      db.tunnels,
      (t) => t.id.isIn(deletions['tunnels']!.toList()),
      deletions['tunnels'],
    );
    await deleteIds(
      db.knownHosts,
      (t) => t.hostKey.isIn(deletions['knownHosts']!.toList()),
      deletions['knownHosts'],
    );
    await deleteIds(
      db.sessionLogs,
      (t) => t.id.isIn(deletions['sessionLogs']!.toList()),
      deletions['sessionLogs'],
    );
    await deleteIds(
      db.appThemes,
      (t) => t.id.isIn(deletions['themes']!.toList()),
      deletions['themes'],
    );
  });
}

/// Applies a merged workspace snapshot: upserts the scoped rows and deletes
/// only ids another device removed, all confined to [workspaceId].
Future<void> applyMergedWorkspaceSnapshot(
  AppDatabase db,
  String workspaceId,
  SyncSnapshotData merged, {
  Map<String, Set<String>> deletions = const {},
}) async {
  if (merged.formatVersion > currentSyncFormatVersion) {
    throw StateError(
      'Snapshot format v${merged.formatVersion} is newer than the '
      'supported v$currentSyncFormatVersion',
    );
  }

  Future<void> deleteIds<T extends drift.Table, D>(
    drift.TableInfo<T, D> table,
    drift.Expression<bool> Function(T) filter,
    Set<String>? ids,
  ) async {
    if (ids == null || ids.isEmpty) return;
    await (db.delete(table)..where(filter)).go();
  }

  await db.transaction(() async {
    final lastConnected = {
      for (final host in await db.allHostsInScope(workspaceId))
        host.id: host.lastConnected,
    };
    await db.batch((batch) {
      _insertScoped(
        batch,
        db,
        merged,
        workspaceId: workspaceId,
        lastConnected: lastConnected,
      );
    });

    await deleteIds(
      db.hosts,
      (t) =>
          t.workspaceId.equals(workspaceId) &
          t.id.isIn(deletions['hosts']!.toList()),
      deletions['hosts'],
    );
    await deleteIds(
      db.groups,
      (t) =>
          t.workspaceId.equals(workspaceId) &
          t.id.isIn(deletions['groups']!.toList()),
      deletions['groups'],
    );
    await deleteIds(
      db.identities,
      (t) =>
          t.workspaceId.equals(workspaceId) &
          t.id.isIn(deletions['identities']!.toList()),
      deletions['identities'],
    );
    await deleteIds(
      db.snippets,
      (t) =>
          t.workspaceId.equals(workspaceId) &
          t.id.isIn(deletions['snippets']!.toList()),
      deletions['snippets'],
    );
    await deleteIds(
      db.tunnels,
      (t) =>
          t.workspaceId.equals(workspaceId) &
          t.id.isIn(deletions['tunnels']!.toList()),
      deletions['tunnels'],
    );
  });
}

void _insertScoped(
  drift.Batch batch,
  AppDatabase db,
  SyncSnapshotData snapshot, {
  required String? workspaceId,
  Map<String, DateTime?> lastConnected = const {},
}) {
  for (final json in snapshot.hosts) {
    batch.insert(
      db.hosts,
      HostsCompanion(
        id: drift.Value(json['id'] as String),
        name: drift.Value((json['name'] ?? '') as String),
        address: drift.Value((json['address'] ?? '') as String),
        port: drift.Value(_int(json['port'], 22)),
        username: drift.Value((json['username'] ?? '') as String),
        authType: drift.Value((json['authType'] ?? 'password') as String),
        keyId: drift.Value(json['keyId'] as String?),
        encryptedPassword: drift.Value(json['encryptedPassword'] as String?),
        groupId: drift.Value(json['groupId'] as String?),
        tags: drift.Value((json['tags'] ?? '') as String),
        color: drift.Value(json['color'] as int?),
        notes: drift.Value((json['notes'] ?? '') as String),
        favorite: drift.Value(_bool(json['favorite'], false)),
        lastConnected: drift.Value(
          _date(json['lastConnected']) ?? lastConnected[json['id']],
        ),
        os: drift.Value(json['os'] as String?),
        protocol: drift.Value((json['protocol'] ?? 'ssh') as String),
        domain: drift.Value(json['domain'] as String?),
        workspaceId: drift.Value(workspaceId),
      ),
      mode: drift.InsertMode.insertOrReplace,
    );
  }
  for (final json in snapshot.groups) {
    batch.insert(
      db.groups,
      GroupsCompanion(
        id: drift.Value(json['id'] as String),
        name: drift.Value((json['name'] ?? '') as String),
        parentId: drift.Value(json['parentId'] as String?),
        color: drift.Value(json['color'] as int?),
        sortOrder: drift.Value(_int(json['sortOrder'], 0)),
        username: drift.Value(json['username'] as String?),
        authType: drift.Value(json['authType'] as String?),
        keyId: drift.Value(json['keyId'] as String?),
        encryptedPassword: drift.Value(json['encryptedPassword'] as String?),
        protocol: drift.Value(json['protocol'] as String?),
        port: drift.Value(_intOrNull(json['port'])),
        domain: drift.Value(json['domain'] as String?),
        workspaceId: drift.Value(workspaceId),
      ),
      mode: drift.InsertMode.insertOrReplace,
    );
  }
  for (final json in snapshot.identities) {
    batch.insert(
      db.identities,
      IdentitiesCompanion(
        id: drift.Value(json['id'] as String),
        name: drift.Value((json['name'] ?? '') as String),
        encryptedKeyPem: drift.Value((json['encryptedKeyPem'] ?? '') as String),
        encryptedPassphrase: drift.Value(
          json['encryptedPassphrase'] as String?,
        ),
        comment: drift.Value((json['comment'] ?? '') as String),
        publicKey: drift.Value((json['publicKey'] ?? '') as String),
        certificate: drift.Value((json['certificate'] ?? '') as String),
        createdAt: drift.Value(_date(json['createdAt']) ?? DateTime.now()),
        workspaceId: drift.Value(workspaceId),
      ),
      mode: drift.InsertMode.insertOrReplace,
    );
  }
  for (final json in snapshot.snippets) {
    batch.insert(
      db.snippets,
      SnippetsCompanion(
        id: drift.Value(json['id'] as String),
        title: drift.Value((json['title'] ?? '') as String),
        command: drift.Value((json['command'] ?? '') as String),
        createdAt: drift.Value(_date(json['createdAt']) ?? DateTime.now()),
        updatedAt: drift.Value(_date(json['updatedAt'])),
        workspaceId: drift.Value(workspaceId),
      ),
      mode: drift.InsertMode.insertOrReplace,
    );
  }
  for (final json in snapshot.tunnels) {
    batch.insert(
      db.tunnels,
      TunnelsCompanion(
        id: drift.Value(json['id'] as String),
        name: drift.Value((json['name'] ?? '') as String),
        hostId: drift.Value(json['hostId'] as String?),
        type: drift.Value((json['type'] ?? 'local') as String),
        address: drift.Value(json['address'] as String?),
        port: drift.Value(_int(json['port'], 22)),
        username: drift.Value(json['username'] as String?),
        authType: drift.Value(json['authType'] as String?),
        keyId: drift.Value(json['keyId'] as String?),
        encryptedPassword: drift.Value(json['encryptedPassword'] as String?),
        bindAddress: drift.Value(
          (json['bindAddress'] ?? '127.0.0.1') as String,
        ),
        bindPort: drift.Value(json['bindPort'] as int?),
        targetHost: drift.Value(json['targetHost'] as String?),
        targetPort: drift.Value(json['targetPort'] as int?),
        autoStart: drift.Value(_bool(json['autoStart'], false)),
        color: drift.Value(json['color'] as int?),
        notes: drift.Value((json['notes'] ?? '') as String),
        createdAt: drift.Value(_date(json['createdAt']) ?? DateTime.now()),
        workspaceId: drift.Value(workspaceId),
      ),
      mode: drift.InsertMode.insertOrReplace,
    );
  }
}

void _insertUnscoped(
  drift.Batch batch,
  AppDatabase db,
  SyncSnapshotData snapshot, {
  required Map<String, int> metricIds,
}) {
  for (final json in snapshot.knownHosts) {
    batch.insert(
      db.knownHosts,
      KnownHostsCompanion(
        hostKey: drift.Value(json['hostKey'] as String),
        keyType: drift.Value((json['keyType'] ?? '') as String),
        fingerprint: drift.Value((json['fingerprint'] ?? '') as String),
        firstSeen: drift.Value(_date(json['firstSeen']) ?? DateTime.now()),
        lastSeen: drift.Value(_date(json['lastSeen']) ?? DateTime.now()),
      ),
      mode: drift.InsertMode.insertOrReplace,
    );
  }
  for (final json in snapshot.sessionLogs) {
    batch.insert(
      db.sessionLogs,
      SessionLogsCompanion(
        id: drift.Value(json['id'] as String),
        address: drift.Value((json['address'] ?? '') as String),
        username: drift.Value((json['username'] ?? '') as String),
        connectedAt: drift.Value(_date(json['connectedAt']) ?? DateTime.now()),
        disconnectedAt: drift.Value(_date(json['disconnectedAt'])),
        status: drift.Value((json['status'] ?? '') as String),
      ),
      mode: drift.InsertMode.insertOrReplace,
    );
  }
  for (final json in snapshot.themes) {
    batch.insert(
      db.appThemes,
      AppThemesCompanion(
        id: drift.Value(json['id'] as String),
        name: drift.Value((json['name'] ?? '') as String),
        paletteJson: drift.Value((json['paletteJson'] ?? '{}') as String),
        createdAt: drift.Value(_date(json['createdAt']) ?? DateTime.now()),
      ),
      mode: drift.InsertMode.insertOrReplace,
    );
  }
  metricLoop:
  for (final json in snapshot.metrics) {
    final hostId = (json['hostId'] ?? '') as String;
    final ts = _date(json['ts']);
    if (ts == null) continue;
    if (metricIds.containsKey('$hostId|${ts.millisecondsSinceEpoch}')) {
      continue metricLoop;
    }
    batch.insert(db.hostMetrics, _metricFromJson(json));
  }
  for (final entry in snapshot.settings.entries) {
    batch.insert(
      db.settingsTable,
      SettingsTableCompanion(
        key: drift.Value(entry.key),
        value: drift.Value(entry.value),
      ),
      mode: drift.InsertMode.insertOrReplace,
    );
  }
}

class SyncPayload {
  final String format;
  final int version;
  final DateTime modifiedAt;
  final SyncSnapshotData data;

  const SyncPayload({
    required this.format,
    required this.version,
    required this.modifiedAt,
    required this.data,
  });

  String encode() => jsonEncode({
    'format': format,
    'version': version,
    'modifiedAt': modifiedAt.toIso8601String(),
    'data': data.toJson(),
  });

  static SyncPayload decode(String json) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    return SyncPayload(
      format: map['format'] as String,
      version: (map['version'] as num).toInt(),
      modifiedAt:
          DateTime.tryParse(map['modifiedAt'] as String? ?? '') ??
          DateTime.now(),
      data: SyncSnapshotData.fromJson(
        Map<String, dynamic>.from(map['data'] as Map),
      ),
    );
  }
}

SyncPayload buildPayload(SyncSnapshotData data, {DateTime? modifiedAt}) =>
    SyncPayload(
      format: 'connexia-sync',
      version: 1,
      modifiedAt: modifiedAt ?? data.modifiedAt,
      data: data,
    );
