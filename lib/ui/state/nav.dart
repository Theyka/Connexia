import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final bool isDesktop =
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;

final appNavigatorKey = GlobalKey<NavigatorState>();

/// On a phone, Sessions is a list of the open sessions. This is true while one
/// of them is shown instead of the list.
final liveSessionViewProvider = StateProvider<bool>((ref) => false);

/// How many file transfers are running; shown next to Files in the sidebar.
final activeTransfersProvider = StateProvider<int>((ref) => 0);

enum AppSection {
  hosts,
  metrics,
  keys,
  tunnels,
  snippets,
  knownHosts,
  logs,
  teams,
  settings,
  terminals,
  remotes,
  sftp,
}

extension AppSectionInfo on AppSection {
  String get label => switch (this) {
    AppSection.hosts => 'Hosts',
    AppSection.metrics => 'Metrics',
    AppSection.keys => 'Keys',
    AppSection.tunnels => 'Tunnels',
    AppSection.snippets => 'Snippets',
    AppSection.knownHosts => 'Known hosts',
    AppSection.logs => 'Logs',
    AppSection.teams => 'Teams',
    AppSection.settings => 'Settings',
    AppSection.terminals => 'Terminals',
    AppSection.remotes => 'Remote desktops',
    AppSection.sftp => 'Files',
  };

  IconData get icon => switch (this) {
    AppSection.hosts => Icons.dns_outlined,
    AppSection.metrics => Icons.query_stats_outlined,
    AppSection.keys => Icons.vpn_key_outlined,
    AppSection.tunnels => Icons.lan_outlined,
    AppSection.snippets => Icons.code,
    AppSection.knownHosts => Icons.shield_outlined,
    AppSection.logs => Icons.receipt_long_outlined,
    AppSection.teams => Icons.groups_outlined,
    AppSection.settings => Icons.settings_outlined,
    AppSection.terminals => Icons.terminal,
    AppSection.remotes => Icons.desktop_windows_outlined,
    AppSection.sftp => Icons.folder_outlined,
  };
}

/// The pages in the order the sidebar lists them.
const sidebarSections = [
  AppSection.hosts,
  AppSection.sftp,
  AppSection.metrics,
  AppSection.tunnels,
  AppSection.snippets,
  AppSection.keys,
  AppSection.knownHosts,
  AppSection.logs,
  AppSection.teams,
];

enum SettingsPage {
  account('Account', Icons.person_outline),
  appearance('Appearance', Icons.palette_outlined),
  terminal('Terminal', Icons.terminal),
  shortcuts('Shortcuts', Icons.keyboard_outlined),
  data('Your data', Icons.storage_outlined),
  about('About', Icons.info_outline);

  const SettingsPage(this.label, this.icon);

  final String label;
  final IconData icon;
}

final settingsPageProvider = StateProvider<SettingsPage>(
  (ref) => SettingsPage.account,
);
