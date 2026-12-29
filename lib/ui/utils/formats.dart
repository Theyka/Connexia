String _two(int value) => value.toString().padLeft(2, '0');

/// 2026-03-09
String formatDay(DateTime at) {
  final local = at.toLocal();
  return '${local.year}-${_two(local.month)}-${_two(local.day)}';
}

/// 2026-03-09 14:05
String formatMinute(DateTime at) {
  final local = at.toLocal();
  return '${formatDay(at)} ${_two(local.hour)}:${_two(local.minute)}';
}

/// 2026-03-09 14:05:31
String formatSecond(DateTime at) =>
    '${formatMinute(at)}:${_two(at.toLocal().second)}';

/// 1:04:09 h, 4:09 min or 9 s
String formatDuration(Duration duration) {
  final minutes = duration.inMinutes % 60;
  final seconds = duration.inSeconds % 60;
  if (duration.inHours > 0) {
    return '${duration.inHours}:${_two(minutes)}:${_two(seconds)} h';
  }
  if (minutes > 0) return '$minutes:${_two(seconds)} min';
  return '$seconds s';
}
