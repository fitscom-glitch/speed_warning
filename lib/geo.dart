import 'dart:math' as math;

const double _earthR = 6371000.0;
double _rad(double d) => d * math.pi / 180.0;

/// Khoảng cách (mét) giữa 2 toạ độ.
double distanceM(double lat1, double lon1, double lat2, double lon2) {
  final dLat = _rad(lat2 - lat1);
  final dLon = _rad(lon2 - lon1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_rad(lat1)) *
          math.cos(_rad(lat2)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return 2 * _earthR * math.asin(math.min(1.0, math.sqrt(a)));
}

/// Hướng (độ, 0–360) từ điểm 1 đến điểm 2.
double bearingDeg(double lat1, double lon1, double lat2, double lon2) {
  final phi1 = _rad(lat1);
  final phi2 = _rad(lat2);
  final dLon = _rad(lon2 - lon1);
  final y = math.sin(dLon) * math.cos(phi2);
  final x = math.cos(phi1) * math.sin(phi2) -
      math.sin(phi1) * math.cos(phi2) * math.cos(dLon);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

/// Độ lệch giữa 2 góc (0–180).
double angleDiffDeg(double a, double b) => (((a - b + 540) % 360) - 180).abs();

/// Hộp bao xấp xỉ của California (có thể lẹm sang bang lân cận).
bool inCalifornia(double lat, double lon) =>
    lat >= 32.5 && lat <= 42.0 && lon >= -124.5 && lon <= -114.1;

/// Hộp bao xấp xỉ nước Mỹ (48 bang + Alaska/Hawaii không tính) để tự chọn mph.
bool inUnitedStates(double lat, double lon) =>
    lat >= 24.3 && lat <= 49.6 && lon >= -125.1 && lon <= -66.8;

/// Khoảng cách (mét) từ điểm (lat, lon) đến đoạn thẳng nối 2 toạ độ.
double distanceToSegmentM(
  double lat,
  double lon,
  double lat1,
  double lon1,
  double lat2,
  double lon2,
) {
  final cosLat = math.cos(_rad(lat));
  const mPerDeg = 111320.0;
  double x(double lo) => (lo - lon) * cosLat * mPerDeg;
  double y(double la) => (la - lat) * mPerDeg;
  final ax = x(lon1), ay = y(lat1), bx = x(lon2), by = y(lat2);
  final dx = bx - ax, dy = by - ay;
  final len2 = dx * dx + dy * dy;
  var t = len2 == 0 ? 0.0 : (-(ax * dx + ay * dy)) / len2;
  if (t < 0) t = 0.0;
  if (t > 1) t = 1.0;
  final px = ax + t * dx, py = ay + t * dy;
  return math.sqrt(px * px + py * py);
}
