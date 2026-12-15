import '../geo.dart';
import 'overpass.dart';

/// Tốc độ tối đa (mph) của đoạn đường gần nhất, từ tag `maxspeed` của OSM.
/// Trả về null nếu OSM không có dữ liệu.
class SpeedLimitRepository {
  Future<int?> fetch(double lat, double lon) async {
    final q = '[out:json][timeout:10];'
        'way(around:30,$lat,$lon)[highway][maxspeed];out tags geom;';
    final elements = await overpassElements(q);

    int? best;
    var bestD = double.infinity;
    for (final el in elements) {
      final tags = (el['tags'] as Map?) ?? const {};
      final limit = _parseMph(tags['maxspeed']?.toString());
      if (limit == null) continue;
      final geom = el['geometry'] as List?;
      if (geom == null) continue;
      for (final p in geom) {
        final d = distanceM(
          lat,
          lon,
          (p['lat'] as num).toDouble(),
          (p['lon'] as num).toDouble(),
        );
        if (d < bestD) {
          bestD = d;
          best = limit;
        }
      }
    }
    return best;
  }

  /// "65 mph" -> 65 ; "50" (km/h theo chuẩn OSM) -> 30 ; "none"/"signals" -> null
  static int? _parseMph(String? raw) {
    if (raw == null) return null;
    final m = RegExp(r'^(\d+)\s*(mph|km/h|kmh)?').firstMatch(raw.trim().toLowerCase());
    if (m == null) return null;
    final n = int.parse(m.group(1)!);
    if (m.group(2) == 'mph') return n;
    return ((n * 0.621371) / 5).round() * 5; // biển ở Mỹ luôn là bội số của 5
  }
}
