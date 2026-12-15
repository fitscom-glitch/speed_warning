import '../geo.dart';
import '../models.dart';
import 'overpass.dart';

/// Tốc độ tối đa của đoạn đường gần nhất, từ tag `maxspeed` của OpenStreetMap.
/// Trả về null nếu OSM không có dữ liệu.
class SpeedLimitRepository {
  Future<SpeedLimit?> fetch(double lat, double lon) async {
    final q = '[out:json][timeout:10];'
        'way(around:30,$lat,$lon)[highway][maxspeed];out tags geom;';
    final elements = await overpassElements(q);

    SpeedLimit? best;
    var bestD = double.infinity;
    for (final el in elements) {
      final tags = (el['tags'] as Map?) ?? const {};
      final limit = _parse(tags['maxspeed']?.toString());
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

  /// "65 mph" -> 65 mph ; "50" (theo chuẩn OSM là km/h) -> 50 km/h ; "none"/"signals" -> null
  static SpeedLimit? _parse(String? raw) {
    if (raw == null) return null;
    final m = RegExp(r'^(\d+)\s*(mph|km/h|kmh)?').firstMatch(raw.trim().toLowerCase());
    if (m == null) return null;
    return SpeedLimit(int.parse(m.group(1)!), m.group(2) == 'mph');
  }
}
