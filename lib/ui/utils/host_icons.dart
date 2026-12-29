import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../core/db/database.dart';
import '../../core/host_protocol.dart';

IconData protocolIcon(HostProtocol protocol) {
  switch (protocol) {
    case HostProtocol.ssh:
    case HostProtocol.telnet:
      return Icons.terminal;
    case HostProtocol.rdp:
      return Icons.desktop_windows_outlined;
    case HostProtocol.vnc:
      return Icons.monitor_outlined;
  }
}

String protocolName(HostProtocol protocol) => switch (protocol) {
  HostProtocol.ssh => 'SSH',
  HostProtocol.telnet => 'Telnet',
  HostProtocol.rdp => 'RDP',
  HostProtocol.vnc => 'VNC',
};

/// The installed system when it is known, otherwise the kind of connection.
IconData hostIcon(Host host) {
  final protocol = HostProtocol.fromId(host.protocol);
  if (protocol == HostProtocol.ssh || host.os != null) return osIcon(host.os);
  return protocolIcon(protocol);
}

/// `user@address`, with the port when it is not the usual one.
String hostLogin(Host host) {
  final usual = HostProtocol.fromId(host.protocol).defaultPort;
  final user = host.username.isEmpty ? '' : '${host.username}@';
  return '$user${host.address}${host.port == usual ? '' : ':${host.port}'}';
}

IconData osIcon(String? os) {
  if (os == null) return Icons.dns_outlined;
  final lower = os.toLowerCase();
  if (lower.contains('windows') ||
      lower.contains('mingw') ||
      lower.contains('cygwin') ||
      lower.contains('msys')) {
    return FontAwesomeIcons.windows.data;
  }
  if (lower.contains('mac') || lower.contains('darwin')) {
    return FontAwesomeIcons.apple.data;
  }
  if (lower.contains('ubuntu')) return FontAwesomeIcons.ubuntu.data;
  if (lower.contains('debian')) return FontAwesomeIcons.debian.data;
  if (lower.contains('fedora')) return FontAwesomeIcons.fedora.data;
  if (lower.contains('arch')) return FontAwesomeIcons.linux.data;
  if (lower.contains('centos')) return FontAwesomeIcons.centos.data;
  if (lower.contains('red hat')) return FontAwesomeIcons.redhat.data;
  if (lower.contains('freebsd')) return FontAwesomeIcons.freebsd.data;
  if (lower.contains('alpine')) return FontAwesomeIcons.mountainSun.data;
  if (lower.contains('android')) return FontAwesomeIcons.android.data;
  if (lower.contains('linux')) return FontAwesomeIcons.linux.data;
  return Icons.dns_outlined;
}

/// The host's own colour, or the one of its group.
Color? hostColor(Host host, Iterable<Group> groups) {
  final value =
      host.color ??
      groups.where((group) => group.id == host.groupId).firstOrNull?.color;
  return value == null ? null : Color(value);
}
