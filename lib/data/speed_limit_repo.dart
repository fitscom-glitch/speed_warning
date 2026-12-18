import '../geo.dart';
import '../models.dart';
import 'overpass.dart';
import 'tomtom.dart';

class _Cached {
  _Cached(this.limit) : at = DateTime.now();
  final SpeedLimit? limit;
  final DateTime at;
}

/// Giới hạn tốc độ của con đường đang chạy.
/// 1) TomTom (nếu có key và còn hạn mức)  2) OpenStreetMap qua Overpass (dự phòng).
/// Kết quả được nhớ 30 phút theo ô ~11 m + hướng, để chạy lại đoạn đường cũ không tốn thêm yêu cầu.
class SpeedLimitRepository {
  final TomTomSpeedLimit tomtom = TomTomSpeedLimit();
  String? tomtomError; // lỗi TomTom gần nhất (hiện trong Cài đặt)

  final Map<String, _Cached> _cache = {};

  Future<void> init() => tomtom.load();

  static const _roads =
      '^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|service)(_link)?\$';

  Future<SpeedLimit?> fetch(double lat, double lon, {double? heading}) async {
    final hb = heading == null ? '-' : '${(heading / 45).round() % 8}';
    final key = '${lat.toStringAsFixed(4)},${lon.toStringAsFixed(4)},$hb';
    final hit = _cache[key];
    if (hit != null && DateTime.now().difference(hit.at) < const Duration(minutes: 30)) {
      return hit.limit;
    }

    SpeedLimit? result;
    String? tomErr;
    if (tomtom.available) {
      try {
        result = await tomtom.fetch(lat, lon, heading: heading);
        tomtomError = null;
      } catch (e) {
        tomErr = e.toString().replaceFirst('Exception: ', '');
        tomtomError = tomErr;
      }
    }

    if (result == null) {
      try {
        result = await _fetchOsm(lat, lon);
      } catch (e) {
        final osm = e.toString().replaceFirst('Exception: ', '');
        throw Exception(tomErr != null ? 'TomTom: $tomErr | OSM: $osm' : osm);
      }
    }

    // TomTom đang lỗi thì không nhớ kết quả (để lần sau thử lại TomTom)
    if (tomErr == null) {
      if (_cache.length >= 300) _cache.remove(_cache.keys.first);
      _cache[key] = _Cached(result);
    }
    return result;
  }

  /// OSM: chọn con đường GẦN NHẤT (tính theo đoạn thẳng) trong bán kính 40 m,
  /// đọc `maxspeed` (hoặc `:forward` / `:backward`); đường dân cư ở California chưa ghi thì ước tính 25 mph.
  Future<SpeedLimit?> _fetchOsm(double lat, double lon) async {
    final q = '[out:json][timeout:8];'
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

    final raw = bestTags['maxspeed'] ?? bestTags['maxspeed:forward'] ?? bestTags['maxspeed:backward'];
    final parsed = _parseOsm(raw?.toString());
    if (parsed != null) return parsed;

    final hw = bestTags['highway']?.toString();
    if ((hw == 'residential' || hw == 'living_street') && inCalifornia(lat, lon)) {
      return const SpeedLimit(25, true, estimated: true, source: 'OpenStreetMap');
    }
    return null;
  }

  /// "65 mph" -> 65 mph ; "50" (theo chuẩn OSM là km/h) -> 50 km/h ; "none"/"signals" -> null
  static SpeedLimit? _parseOsm(String? raw) {
    if (raw == null) return null;
    final m = RegExp(r'^(\d+)\s*(mph|km/h|kmh)?').firstMatch(raw.trim().toLowerCase());
    if (m == null) return null;
    return SpeedLimit(int.parse(m.group(1)!), m.group(2) == 'mph', source: 'OpenStreetMap');
  }
}
