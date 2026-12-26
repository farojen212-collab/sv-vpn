/// Small formatting helpers shared by the UI.
String formatBytes(num bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  if (value.isNaN || value.isInfinite || value < 0) value = 0;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
}

String formatSpeed(num? bytesPerSecond) =>
    '${formatBytes(bytesPerSecond ?? 0)}/s';

String formatDuration(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60);
  final seconds = d.inSeconds.remainder(60);
  return hours > 0
      ? '$hours:${two(minutes)}:${two(seconds)}'
      : '${two(minutes)}:${two(seconds)}';
}

String formatDate(DateTime? date) {
  if (date == null) return '';
  final local = date.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}/${two(local.month)}/${two(local.day)}';
}

String protocolLabel(String protocol) {
  final p = protocol.trim().toLowerCase();
  switch (p) {
    case 'vless':
      return 'VLESS';
    case 'vmess':
      return 'VMess';
    case 'trojan':
      return 'Trojan';
    case 'shadowsocks':
    case 'ss':
      return 'Shadowsocks';
    case 'hysteria2':
    case 'hy2':
      return 'Hysteria2';
    case 'hysteria':
      return 'Hysteria';
    case 'tuic':
      return 'TUIC';
    case 'wireguard':
    case 'wg':
      return 'WireGuard';
    case 'anytls':
      return 'AnyTLS';
    case 'socks':
    case 'socks5':
      return 'SOCKS';
    case 'http':
    case 'https':
      return 'HTTP';
    default:
      return p.isEmpty ? 'Proxy' : p.toUpperCase();
  }
}

String friendlyError(String raw) {
  final text = raw.trim();
  if (text.length > 400) return '${text.substring(0, 400)}…';
  return text;
}
