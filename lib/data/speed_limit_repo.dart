import 'dart:math' as math;

import '../geo.dart';
import '../models.dart';
import 'limit_store.dart';
import 'mapbox.dart';
import 'overpass.dart';
import 'tomtom.dart';

/// Kết quả OSM: giới hạn + điểm gần nhất trên con đường được chọn.
class _OsmFix {
  const _OsmFix(this.limit, this.lat, this.lon, [this.street]);
  final String? street;
  final SpeedLimit? limit;
  final double lat;
  final double lon;
}

/// Giới hạn tốc độ của con đường đang chạy.
/// 1) TomTom (nếu có key và còn hạn mức)  2) Mapbox (nếu có token)  3) OpenStreetMap qua Overpass (dự phòng).
/// Mọi kết quả được ghi vào [store] (lưu lâu dài trong máy, tra theo vị trí + hướng chạy), nên chạy lại
/// đoạn đường cũ thì có giới hạn ngay mà không cần mạng. Có thể hỏi trước phía trước xe bằng [prefetch].
class SpeedLimitRepository {
  final TomTomSpeedLimit tomtom = TomTomSpeedLimit();
  final MapboxSpeedLimit mapbox = MapboxSpeedLimit();
  final LimitStore store = LimitStore();
  String? tomtomError; // lỗi TomTom gần nhất (hiện trong Cài đặt)
  String? mapboxError; // lỗi Mapbox gần nhất

  /// Tên đường của lần [fetch] gần nhất (null nếu đường không có tên).
  String? lastStreet;

  Future<void> init() async {
    await tomtom.load();
    await mapbox.load();
    await store.load();
  }

  /// Hỏi trước chỉ dùng TomTom (Overpass quá nặng để hỏi hàng loạt).
  bool get canPrefetch => tomtom.available && tomtom.usedToday < 2000; // gần hết hạn mức thì ngừng hỏi trước

  /// Điểm TomTom khớp được cách vị trí truy vấn quá số mét này thì coi là đường khác (song song / ở xa).
  static const double _maxSnapM = 30;

  static const _roads =
      '^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|service)(_link)?\$';

  /// Hỏi mạng giới hạn tại điểm này và ghi vào kho.
  ///
  /// [osmFallback] = false (đang đứng yên / đi rất chậm, vd. trong bãi đậu xe): nếu TomTom trả lời được mà không có
  /// giới hạn thì không hỏi thêm OpenStreetMap (Overpass), tránh gọi dồn dập. Khi TomTom không dùng được hoặc lỗi
  /// thì luôn dùng OSM vì đó là nguồn duy nhất.
  Future<SpeedLimit?> fetch(
    double lat,
    double lon, {
    double? heading,
    double purgeM = 15,
    bool osmFallback = true,
    double? speedMps,
  }) async {
    SpeedLimit? result;
    double? snapLat, snapLon;
    String? street;
    String? tomErr;
    var tomOk = false;
    if (tomtom.available) {
      try {
        final h = await tomtom.fetch(lat, lon, heading: heading);
        tomtomError = null;
        final far = h.lat != null && h.lon != null && distanceM(lat, lon, h.lat!, h.lon!) > _maxSnapM;
        if (far) {
          // TomTom khớp vào một con đường cách xa vị trí xe: rất có thể là đường song song, không tin kết quả này
          // (để Mapbox / OpenStreetMap thử, và không ghi vào kho)
          tomErr = 'bỏ kết quả: điểm khớp cách ${distanceM(lat, lon, h.lat!, h.lon!).round()} m';
        } else {
          tomOk = true;
          result = h.limit;
          snapLat = h.lat;
          snapLon = h.lon;
          street = h.street;
        }
      } catch (e) {
        tomErr = e.toString().replaceFirst('Exception: ', '');
        tomtomError = tomErr;
      }
    }

    // Mapbox: khi TomTom không dùng được / lỗi / không có giới hạn (và đang chạy, không phải đứng yên)
    String? mbErr;
    var mbOk = false;
    if (result == null && mapbox.available && (osmFallback || !tomOk)) {
      try {
        result = await mapbox.fetch(lat, lon, heading: heading);
        mapboxError = null;
        mbOk = true;
      } catch (e) {
        mbErr = e.toString().replaceFirst('Exception: ', '');
        mapboxError = mbErr;
      }
    }

    if (result == null && (osmFallback || (!tomOk && !mbOk))) {
      try {
        final o = await _fetchOsm(lat, lon, speedMps);
        result = o?.limit;
        if (o != null) {
          snapLat = o.lat;
          snapLon = o.lon;
          street ??= o.street;
        }
      } catch (e) {
        final osm = e.toString().replaceFirst('Exception: ', '');
        final prefix = <String>[
          if (tomErr != null) 'TomTom: $tomErr',
          if (mbErr != null) 'Mapbox: $mbErr',
        ];
        throw Exception(prefix.isEmpty ? osm : '${prefix.join(' | ')} | OSM: $osm');
      }
    }

    // TomTom đang lỗi thì không ghi kho (để lần sau thử lại TomTom)
    lastStreet = street;
    if (tomErr == null) {
      store.put(snapLat ?? lat, snapLon ?? lon, heading, result, purgeM: purgeM, street: street);
    }
    return result;
  }

  /// Hỏi trước một điểm phía trước xe (chỉ TomTom) và ghi vào kho. Ném lỗi nếu TomTom lỗi.
  Future<void> prefetch(double lat, double lon, double heading) async {
    if (!tomtom.available) return;
    try {
      final h = await tomtom.fetch(lat, lon, heading: heading);
      tomtomError = null;
      if (h.lat != null && h.lon != null && distanceM(lat, lon, h.lat!, h.lon!) > _maxSnapM) return; // đường khác
      store.put(h.lat ?? lat, h.lon ?? lon, heading, h.limit, street: h.street);
    } catch (e) {
      tomtomError = e.toString().replaceFirst('Exception: ', '');
      rethrow;
    }
  }

  static List<double> _closestPoint(
      double lat, double lon, double aLat, double aLon, double bLat, double bLon) {
    final k = math.cos(lat * math.pi / 180.0);
    final ax = (aLon - lon) * k, ay = aLat - lat;
    final bx = (bLon - lon) * k, by = bLat - lat;
    final dx = bx - ax, dy = by - ay;
    final len2 = dx * dx + dy * dy;
    final t = len2 == 0 ? 0.0 : (-(ax * dx + ay * dy) / len2).clamp(0.0, 1.0).toDouble();
    return [aLat + t * (bLat - aLat), aLon + t * (bLon - aLon)];
  }

  /// OSM: chọn con đường GẦN NHẤT (tính theo đoạn thẳng) trong bán kính 40 m,
  /// đọc `maxspeed` (hoặc `:forward` / `:backward`); đường dân cư ở California chưa ghi thì ước tính 25 mph.
  Future<_OsmFix?> _fetchOsm(double lat, double lon, double? mps) async {
    final q = '[out:json][timeout:8];'
        'way(around:40,$lat,$lon)[highway~"$_roads"];out tags geom;';
    final elements = await overpassElements(q, maxTries: 2, timeout: const Duration(seconds: 4));

    Map? bestTags;
    List<double>? bestPt;
    var bestD = double.infinity; // điểm số = khoảng cách thật ± hiệu chỉnh theo loại đường
    for (final el in elements) {
      final tags = (el['tags'] as Map?) ?? const {};
      final geom = el['geometry'] as List?;
      if (geom == null || geom.length < 2) continue;
      // Đường cao tốc chạy song song với đường nhỏ: dựa vào tốc độ xe đang chạy để chọn đúng loại đường
      final hw = tags['highway']?.toString() ?? '';
      final isFwy = (hw == 'motorway' || hw == 'trunk');
      var bias = 0.0;
      if (mps != null) {
        if (mps > 20 && isFwy) bias = -12; // đang chạy nhanh (>45 mph): ưu tiên cao tốc nằm sát bên
        if (mps < 11 && isFwy) bias = 12; // đang chạy chậm (<25 mph): ít khả năng đang ở cao tốc
      }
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
            ) +
            bias;
        if (d < bestD) {
          bestD = d;
          bestTags = tags;
          bestPt = _closestPoint(
            lat,
            lon,
            (a['lat'] as num).toDouble(),
            (a['lon'] as num).toDouble(),
            (b['lat'] as num).toDouble(),
            (b['lon'] as num).toDouble(),
          );
        }
      }
    }
    if (bestTags == null || bestPt == null) return null;
    final pt = bestPt;
    final osmStreet = (bestTags['name'] ?? bestTags['ref'])?.toString();

    final raw = bestTags['maxspeed'] ?? bestTags['maxspeed:forward'] ?? bestTags['maxspeed:backward'];
    final parsed = _parseOsm(raw?.toString());
    if (parsed != null) return _OsmFix(parsed, pt[0], pt[1], osmStreet);

    final hw = bestTags['highway']?.toString();
    if ((hw == 'residential' || hw == 'living_street') && inCalifornia(lat, lon)) {
      return _OsmFix(
        const SpeedLimit(25, true, estimated: true, source: 'OpenStreetMap'),
        pt[0],
        pt[1],
        osmStreet,
      );
    }
    return _OsmFix(null, pt[0], pt[1], osmStreet);
  }

  /// "65 mph" -> 65 mph ; "50" (theo chuẩn OSM là km/h) -> 50 km/h ; "none"/"signals" -> null
  static SpeedLimit? _parseOsm(String? raw) {
    if (raw == null) return null;
    final m = RegExp(r'^(\d+)\s*(mph|km/h|kmh)?').firstMatch(raw.trim().toLowerCase());
    if (m == null) return null;
    return SpeedLimit(int.parse(m.group(1)!), m.group(2) == 'mph', source: 'OpenStreetMap');
  }
}
