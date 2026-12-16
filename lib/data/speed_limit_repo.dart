import '../geo.dart';
import '../models.dart';
import 'overpass.dart';

/// Tốc độ tối đa của con đường đang chạy, từ tag `maxspeed` của OpenStreetMap.
/// - Chọn con đường GẦN NHẤT (tính theo đoạn thẳng, không phải theo nút) trong bán kính 40 m.
/// - Đọc `maxspeed`, nếu thiếu thì `maxspeed:forward` / `maxspeed:backward`.
/// - Nếu OSM chưa ghi: đường dân cư ở California → ước tính 25 mph (đánh dấu `estimated`).
/// Trả về null nếu không có dữ liệu; ném lỗi nếu không tải được (để UI báo lỗi mạng).
class SpeedLimitRepository {
  static const _roads =
      '^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|service)(_link)?\$';

  Future<SpeedLimit?> fetch(double lat, double lon) async {
    final q = '[out:json][timeout:10];'
        'way(around:40,$lat,$lon)[highway~"$_roads"];out tags geom;';
    final elements = await overpassElements(q);

    Map? bestTags;
    var bestD = double.infinity;
    for (final el in elements) {
      final tags = (el['tags'] as Map?) ?? const {};
      final geom = el['geometry'] as List?;
      if (geom == null || geom.length < 2) continue;
      for (var i = 0; i < geom.length - 1; i++) {
        final a = geom[i];
        final b = geom[i + 1];
        final d = distanceToSegmentM(
          lat,
          lon,
          (a['lat'] as num).toDouble(),
          (a['lon'] as num).toDouble(),
          (b['lat'] as num).toDouble(),
          (b['lon'] as num).toDouble(),
        );
        if (d < bestD) {
          bestD = d;
          bestTags = tags;
        }
      }
    }
    if (bestTags == null) return null;

    final raw = bestTags['maxspeed'] ??
        bestTags['maxspeed:forward'] ??
        bestTags['maxspeed:backward'];
    final parsed = _parse(raw?.toString());
    if (parsed != null) return parsed;

    final hw = bestTags['highway']?.toString();
    if ((hw == 'residential' || hw == 'living_street') && inCalifornia(lat, lon)) {
      return const SpeedLimit(25, true, estimated: true);
    }
    return null;
  }

  /// "65 mph" -> 65 mph ; "50" (theo chuẩn OSM là km/h) -> 50 km/h ; "none"/"signals" -> null
  static SpeedLimit? _parse(String? raw) {
    if (raw == null) return null;
    final m = RegExp(r'^(\d+)\s*(mph|km/h|kmh)?').firstMatch(raw.trim().toLowerCase());
    if (m == null) return null;
    return SpeedLimit(int.parse(m.group(1)!), m.group(2) == 'mph');
  }
}
