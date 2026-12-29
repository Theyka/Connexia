import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import 'providers.dart';

enum HostSort {
  lastUsed('Last used'),
  name('Name');

  const HostSort(this.label);

  final String label;
}

/// How the app looks on this device. The keys start with `ui.`, which keeps
/// them out of sync: another computer can have another theme.
class UiPrefs extends ChangeNotifier {
  UiPrefs(this._db);

  static const _theme = 'ui.theme';
  static const _compact = 'ui.sidebarCompact';
  static const _hostSort = 'ui.hostSort';
  static const _hostList = 'ui.hostList';

  final AppDatabase _db;

  ThemeMode themeMode = ThemeMode.dark;

  /// Whether the sidebar shows only icons, on every page.
  bool compact = false;

  HostSort hostSort = HostSort.lastUsed;
  bool hostList = false;

  Future<void> load() async {
    T pick<T extends Enum>(List<T> values, String? name, T fallback) =>
        values.where((value) => value.name == name).firstOrNull ?? fallback;

    themeMode = pick(
      ThemeMode.values,
      await _db.getSetting(_theme),
      ThemeMode.dark,
    );
    compact = await _db.getSetting(_compact) == 'true';
    hostSort = pick(
      HostSort.values,
      await _db.getSetting(_hostSort),
      HostSort.lastUsed,
    );
    hostList = await _db.getSetting(_hostList) == 'true';
    notifyListeners();
  }

  void setThemeMode(ThemeMode value) {
    themeMode = value;
    _save(_theme, value.name);
  }

  void setCompact(bool value) {
    compact = value;
    _save(_compact, '$value');
  }

  void setHostSort(HostSort value) {
    hostSort = value;
    _save(_hostSort, value.name);
  }

  void setHostList(bool value) {
    hostList = value;
    _save(_hostList, '$value');
  }

  void _save(String key, String value) {
    notifyListeners();
    _db.setSetting(key, value);
  }
}

final uiPrefsProvider = ChangeNotifierProvider<UiPrefs>(
  (ref) => UiPrefs(ref.watch(appDatabaseProvider)),
);
