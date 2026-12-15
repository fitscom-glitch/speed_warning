import 'dart:math' as math;

/// Đơn vị hiển thị / đọc: mph (dặm) hoặc km/h.
class Units {
  const Units(this.mph);
  final bool mph;

  String get speedLabel => mph ? 'mph' : 'km/h';

  double fromMps(double mps) => mps * (mph ? 2.236936 : 3.6);

  /// Khoảng cách ngắn để hiển thị: 450 ft / 0.6 mi hoặc 450 m / 1.2 km.
  String distance(double m) {
    if (mph) {
      final ft = m * 3.28084;
      if (ft < 1000) return '${(ft / 50).round() * 50} ft';
      return '${(m / 1609.344).toStringAsFixed(1)} mi';
    }
    if (m < 1000) return '${(m / 10).round() * 10} m';
    return '${(m / 1000).toStringAsFixed(1)} km';
  }

  String tripDistance(double m) => mph
      ? '${(m / 1609.344).toStringAsFixed(1)} mi'
      : '${(m / 1000).toStringAsFixed(1)} km';

  /// Khoảng cách để đọc bằng giọng nói.
  String spokenDistance(double m, bool vi) {
    if (mph) {
      final ft = m * 3.28084;
      if (ft < 1000) {
        final n = math.max(100, (ft / 100).round() * 100);
        return '$n feet';
      }
      final mi = (m / 1609.344).toStringAsFixed(1);
      return vi ? '$mi dặm' : '$mi miles';
    }
    if (m < 1000) {
      final n = math.max(100, (m / 50).round() * 50);
      return vi ? '$n mét' : '$n meters';
    }
    final km = (m / 1000).toStringAsFixed(1);
    return vi ? '$km ki lô mét' : '$km kilometers';
  }
}

String fmtDuration(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}
