import 'dart:math' as math;

import '../../core/ssh/metrics_service.dart';

enum Level { good, warn, bad }

Level pctLevel(double pct) => pct >= 90
    ? Level.bad
    : pct >= 80
    ? Level.warn
    : Level.good;

String pctWord(Level l) => switch (l) {
  Level.good => 'Normal',
  Level.warn => 'High',
  Level.bad => 'Critical',
};

int? coresOf(MetricSample? s) {
  final c = int.tryParse(s?.sysInfo?.cores ?? '');
  return (c == null || c <= 0) ? null : c;
}

double? loadRatio(MetricSample? s) {
  final load = s?.load1;
  if (load == null) return null;
  return load / (coresOf(s) ?? 1);
}

(Level, String) workloadWord(double ratio) {
  if (ratio < 0.5) return (Level.good, 'Light');
  if (ratio < 1) return (Level.good, 'Moderate');
  if (ratio < 1.5) return (Level.warn, 'Heavy');
  return (Level.bad, 'Overloaded');
}

(Level, String) tempWord(double celsius) {
  if (celsius < 60) return (Level.good, 'Cool');
  if (celsius < 75) return (Level.good, 'Warm');
  if (celsius < 85) return (Level.warn, 'Hot');
  return (Level.bad, 'Too hot');
}

DiskInfo? mainDisk(MetricSample? s) {
  final disks = s?.disks ?? const <DiskInfo>[];
  if (disks.isEmpty) return null;
  return disks.where((d) => d.mount == '/').firstOrNull ?? disks.first;
}

String diskName(DiskInfo d) {
  if (d.mount == '/') return 'System disk';
  if (d.mount == '/boot' || d.mount == '/boot/efi') return 'Boot partition';
  if (d.mount == '/home') return 'User files';
  if (d.device.contains(':')) return 'Network share';
  return d.mount;
}

List<(Level, String)> healthIssues(MetricSample s) {
  final issues = <(Level, String)>[];

  final cpu = s.cpuPct;
  if (cpu != null && pctLevel(cpu) != Level.good) {
    issues.add((
      pctLevel(cpu),
      'The processor is very busy (${cpu.toStringAsFixed(0)}% in use).',
    ));
  }

  if ((s.memTotalMb ?? 0) > 0 && pctLevel(s.memPct) != Level.good) {
    issues.add((
      pctLevel(s.memPct),
      'Memory is ${s.memPct >= 90 ? 'almost full' : 'running low'} '
          '(${s.memPct.toStringAsFixed(0)}% used).',
    ));
  }

  for (final d in s.disks) {
    if (pctLevel(d.pct) == Level.good) continue;
    issues.add((
      pctLevel(d.pct),
      '${diskName(d) == d.mount ? 'Disk ${d.mount}' : '${diskName(d)} (${d.mount})'} is '
          '${d.pct >= 90 ? 'almost full' : 'filling up'} with '
          'only ${memF(math.max(0, d.totalMb - d.usedMb))} free.',
    ));
  }

  final ratio = loadRatio(s);
  if (ratio != null && ratio >= 1) {
    issues.add(
      ratio >= 1.5
          ? (Level.bad, 'The server has more work than it can keep up with.')
          : (Level.warn, 'The server is working at full capacity.'),
    );
  }

  final hot = s.hottestTemp;
  if (hot != null) {
    final (level, _) = tempWord(hot.celsius);
    if (level != Level.good) {
      issues.add((
        level,
        'It is running hot (${hot.celsius.toStringAsFixed(0)}°C).',
      ));
    }
  }

  issues.sort((a, b) => b.$1.index.compareTo(a.$1.index));
  return issues;
}

String cleanCpuModel(String model) => model
    .replaceAll(RegExp(r'\((R|TM)\)', caseSensitive: false), '')
    .replaceAll(RegExp(r'\s+CPU\b'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String archName(String arch) => switch (arch) {
  '' => '',
  'x86_64' || 'amd64' => '64-bit Intel/AMD ($arch)',
  'aarch64' || 'arm64' => '64-bit ARM ($arch)',
  'i386' || 'i686' => '32-bit Intel/AMD ($arch)',
  _ when arch.startsWith('arm') => '32-bit ARM ($arch)',
  _ => arch,
};

String sensorName(TempReading t) {
  final raw = t.label.isEmpty ? t.zone : t.label;
  final l = raw.toLowerCase();
  final core = RegExp(r'^core (\d+)$').firstMatch(l);
  if (core != null) return 'Processor core ${core.group(1)}';

  final pkg = RegExp(r'^package id (\d+)$').firstMatch(l);
  if (pkg != null) return 'Processor ${int.parse(pkg.group(1)!) + 1}';
  if (l.contains('pkg') ||
      l.contains('package') ||
      l.contains('coretemp') ||
      l.contains('k10temp') ||
      l.contains('cpu') ||
      l == 'tctl' ||
      l == 'tdie') {
    return 'Processor';
  }
  if (l == 'acpitz') return 'Motherboard';
  if (l.contains('nvme') || l == 'composite') return 'SSD';
  if (l.contains('pch')) return 'Chipset';
  if (l.contains('wifi')) return 'Wi-Fi card';
  if (l.contains('gpu')) return 'Graphics';
  if (l.contains('soc')) return 'Main chip';
  return raw;
}

const _knownPorts = <int, String>{
  20: 'File transfer (FTP)',
  21: 'File transfer (FTP)',
  22: 'Remote login (SSH)',
  25: 'Email sending (SMTP)',
  53: 'Domain names (DNS)',
  67: 'IP addresses (DHCP)',
  68: 'IP addresses (DHCP)',
  80: 'Website (HTTP)',
  110: 'Email (POP3)',
  111: 'RPC',
  123: 'Time sync (NTP)',
  143: 'Email (IMAP)',
  443: 'Secure website (HTTPS)',
  465: 'Email sending (SMTPS)',
  587: 'Email sending (SMTP)',
  631: 'Printing (CUPS)',
  993: 'Email (IMAPS)',
  995: 'Email (POP3S)',
  1194: 'VPN (OpenVPN)',
  2375: 'Docker',
  2376: 'Docker',
  3306: 'MySQL database',
  3389: 'Remote desktop (RDP)',
  5353: 'Local discovery (mDNS)',
  5432: 'PostgreSQL database',
  5900: 'Remote desktop (VNC)',
  6379: 'Redis',
  8080: 'Web (alternate)',
  8443: 'Secure web (alternate)',
  9090: 'Prometheus',
  9100: 'Node exporter',
  9200: 'Elasticsearch',
  11211: 'Memcached',
  25565: 'Minecraft server',
  27017: 'MongoDB database',
  51820: 'VPN (WireGuard)',
};

String portService(PortRow p) =>
    _knownPorts[p.port] ??
    (p.process.isNotEmpty ? p.process : 'Unknown program');

bool portIsPublic(PortRow p) {
  final i = p.bind.lastIndexOf(':');
  if (i <= 0) return true;
  final host = p.bind
      .substring(0, i)
      .replaceAll(RegExp(r'[\[\]]'), '')
      .split('%')
      .first;
  return !(host.startsWith('127.') || host == '::1' || host == 'localhost');
}

final _weekdayStart = RegExp(r'^(Mon|Tue|Wed|Thu|Fri|Sat|Sun)\b');
final _ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

final _ipv6 = RegExp(
  r'^[0-9a-fA-F:]*::[0-9a-fA-F:.]*$|^([0-9a-fA-F]{1,4}:){3,}[0-9a-fA-F.:]*$',
);
final _dnsName = RegExp(r'^[A-Za-z][\w-]*(\.[\w-]+)+$');

bool _looksLikeHost(String s) =>
    _ipv4.hasMatch(s) || _ipv6.hasMatch(s) || _dnsName.hasMatch(s);

String _ttyWhere(String tty) {
  if (tty.startsWith('pts/')) return 'Remote session';
  if (tty.startsWith('tty') || tty == 'console') return 'Server console';
  return tty;
}

({String from, String at, String status}) describeLogin(LoginRow l) {
  if (l.active) {
    final tokens = l.detail.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
    final host = tokens
        .map((t) => t.replaceAll(RegExp(r'[()]'), ''))
        .where(_looksLikeHost)
        .firstOrNull;
    return (
      from: host ?? (tokens.isEmpty ? '' : _ttyWhere(tokens.first)),
      at: '',
      status: 'Active now',
    );
  }

  final parts = l.detail
      .split(' | ')
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty);
  if (parts.isEmpty) return (from: '', at: '', status: '');
  final host = parts.skip(1).where(_looksLikeHost).firstOrNull;
  final loginAt = parts
      .where(_weekdayStart.hasMatch)
      .firstOrNull
      ?.split(' - ')
      .first
      .trim();
  if (host == null && loginAt == null) {
    return (from: l.detail, at: '', status: '');
  }

  final duration = RegExp(r'\((?:(\d+)\+)?(\d+):(\d+)\)').firstMatch(l.detail);
  final status = l.detail.contains('still logged in')
      ? 'Still signed in'
      : duration == null
      ? ''
      : 'Lasted ${_formatDuration(int.parse(duration.group(1) ?? '0'), int.parse(duration.group(2)!), int.parse(duration.group(3)!))}';
  return (
    from: host ?? _ttyWhere(parts.first),
    at: loginAt ?? '',
    status: status,
  );
}

String _formatDuration(int days, int hours, int minutes) {
  if (days > 0) return hours > 0 ? '${days}d ${hours}h' : '${days}d';
  if (hours > 0) return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
  if (minutes > 0) return '$minutes min';
  return 'under a minute';
}

String friendlyElapsed(String etime) {
  final m = RegExp(
    r'^(?:(\d+)-)?(\d+):(\d+)(?::(\d+))?$',
  ).firstMatch(etime.trim());
  if (m == null) return etime;
  final days = int.parse(m.group(1) ?? '0');
  final a = int.parse(m.group(2)!);
  final b = int.parse(m.group(3)!);
  final hasThree = m.group(4) != null;

  final hours = hasThree || days > 0 ? a : 0;
  final minutes = hasThree || days > 0 ? b : a;
  return _formatDuration(days, hours, minutes);
}

String agoText(DateTime t) {
  final secs = DateTime.now().difference(t).inSeconds;
  if (secs < 5) return 'just now';
  if (secs < 60) return '${secs}s ago';
  if (secs < 3600) return '${secs ~/ 60} min ago';
  return '${secs ~/ 3600}h ago';
}

String sinceDate(int uptimeSec) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final d = DateTime.now().subtract(Duration(seconds: uptimeSec));
  return '${months[d.month - 1]} ${d.day}, ${d.year}';
}

String memF(double mb) {
  if (mb >= 1024 * 1024) {
    return '${(mb / 1024 / 1024).toStringAsFixed(1)} TB';
  }
  if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(1)} GB';
  return '${mb.toStringAsFixed(0)} MB';
}

String bytesF(double b) {
  if (b >= 1024 * 1024 * 1024) {
    return '${(b / 1024 / 1024 / 1024).toStringAsFixed(1)} GB';
  }
  if (b >= 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  if (b >= 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
  return '${b.toStringAsFixed(0)} B';
}

String formatUptime(int seconds) {
  final d = seconds ~/ 86400;
  final h = (seconds % 86400) ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  if (d > 0) return '$d d $h h';
  if (h > 0) return '$h h $m m';
  return '$m m';
}

(String, String)? splitCronLine(String raw) {
  final line = raw.trim();
  final m =
      RegExp(r'^(@\w+)\s+(.+)$').firstMatch(line) ??
      RegExp(r'^(\S+\s+\S+\s+\S+\s+\S+\s+\S+)\s+(.+)$').firstMatch(line);
  if (m == null || m.group(1)!.contains('=')) return null;
  return (m.group(1)!.replaceAll(RegExp(r'\s+'), ' '), m.group(2)!);
}

String describeSchedule(String expr) {
  const specials = {
    '@reboot': 'When the server starts',
    '@yearly': 'Once a year',
    '@annually': 'Once a year',
    '@monthly': 'Once a month',
    '@weekly': 'Once a week',
    '@daily': 'Every day at midnight',
    '@midnight': 'Every day at midnight',
    '@hourly': 'Every hour',
  };
  if (expr.startsWith('@')) return specials[expr] ?? expr;

  final f = expr.split(' ');
  if (f.length != 5) return expr;
  final [min, hour, dom, mon, dow] = f;
  bool isNum(String v) => RegExp(r'^\d+$').hasMatch(v);
  final step = RegExp(r'^\*/(\d+)$');
  final anyDay = dom == '*' && mon == '*' && dow == '*';
  String time() => '${hour.padLeft(2, '0')}:${min.padLeft(2, '0')}';
  const weekdays = [
    'Sunday',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  if (min == '*' && hour == '*' && anyDay) return 'Every minute';
  if (step.hasMatch(min) && hour == '*' && anyDay) {
    return 'Every ${step.firstMatch(min)!.group(1)} minutes';
  }
  if (isNum(min) && hour == '*' && anyDay) {
    return min == '0' ? 'Every hour' : 'Every hour at :${min.padLeft(2, '0')}';
  }
  if (isNum(min) && step.hasMatch(hour) && anyDay) {
    return 'Every ${step.firstMatch(hour)!.group(1)} hours';
  }
  if (isNum(min) && isNum(hour) && mon == '*') {
    if (dom == '*' && dow == '*') return 'Every day at ${time()}';
    if (dom == '*' && dow == '1-5') return 'Weekdays at ${time()}';
    if (dom == '*' && isNum(dow) && int.parse(dow) <= 7) {
      return 'Every ${weekdays[int.parse(dow)]} at ${time()}';
    }
    if (isNum(dom) && dow == '*') return 'Monthly on day $dom at ${time()}';
  }
  return expr;
}
