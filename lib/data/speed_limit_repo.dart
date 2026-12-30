import 'dart:async';
import 'dart:io' show IOException;
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../geo.dart';
import '../models.dart';
import '../settings.dart' show LimitSource;
import 'limit_store.dart';
import 'mapbox.dart';
import 'offline_pack.dart';
import 'overpass.dart';
import 'road_name.dart';
import 'tomtom.dart';

/// Kết quả OSM: giới hạn + điểm gần nhất trên con đường được chọn.
class _OsmFix {
  const _OsmFix(this.limit, this.lat, this.lon, [this.street]);
  final String? street;
  final SpeedLimit? limit;
  final double lat;
  final double lon;
}

/// Một nguồn trả phí / có key (TomTom hoặc Mapbox) tại thời điểm hỏi.
class _Paid {
  const _Paid({
    required this.name,
    required this.pace,
    required this.prefetchOk,
    required this.fetch,
    required this.setError,
  });

  final String name;
  final double pace;
  final bool prefetchOk; // còn đủ hạn mức để hỏi trước phía trước xe
  final Future<LimitHit> Function(double lat, double lon, double? heading) fetch;
  final void Function(String? error) setError;
}

/// Giới hạn tốc độ của con đường đang chạy.
/// 1) nguồn ưu tiên (TomTom hoặc Mapbox, nếu có key và còn hạn mức)  2) nguồn còn lại  3) OpenStreetMap qua Overpass (dự phòng).
/// Mọi kết quả được ghi vào [store] (lưu lâu dài trong máy, tra theo vị trí + hướng chạy), nên chạy lại
/// đoạn đường cũ thì có giới hạn ngay mà không cần mạng. Có thể hỏi trước phía trước xe bằng [prefetch].
class SpeedLimitRepository {
  final TomTomSpeedLimit tomtom = TomTomSpeedLimit();
  final MapboxSpeedLimit mapbox = MapboxSpeedLimit();
  final OfflinePack offline = OfflinePack();
  final LimitStore store = LimitStore();
  String? tomtomError; // lỗi TomTom gần nhất (hiện trong Cài đặt)
  String? mapboxError; // lỗi Mapbox gần nhất

  /// Nguồn được hỏi trước khi có key của cả hai.
  LimitSource preferred = LimitSource.tomtom;

  /// Cài đặt gói offline (đồng bộ từ AppSettings).
  bool useOffline = true;
  bool offlineFirst = false;

  // Vừa gặp lỗi mạng (không có mạng / hết thời gian chờ): trong lúc này không gọi nguồn trực tuyến, dùng gói offline.
  DateTime? _netBadUntil;

  bool get netBad => _netBadUntil != null && DateTime.now().isBefore(_netBadUntil!);

  void _markNetBad() => _netBadUntil = DateTime.now().add(const Duration(seconds: 25));

  static bool _isNetErr(Object e) => e is IOException || e is TimeoutException || e is http.ClientException;

  /// Tên đường của lần [fetch] gần nhất (null nếu đường không có tên).
  String? lastStreet;

  Future<void> init() async {
    await tomtom.load();
    await mapbox.load();
    await offline.init();
    await store.load();
  }

  /// Các nguồn có key và còn hạn mức, theo thứ tự ưu tiên.
  List<_Paid> _order() {
    final tt = _Paid(
      name: 'TomTom',
      pace: tomtom.pace,
      prefetchOk: tomtom.usedToday < 2000, // gần hết hạn mức thì ngừng hỏi trước
      fetch: (la, lo, h) => tomtom.fetch(la, lo, heading: h),
      setError: (e) => tomtomError = e,
    );
    final mb = _Paid(
      name: 'Mapbox',
      pace: mapbox.pace,
      prefetchOk: mapbox.pace < 4.0, // đã dùng gần hết ngân sách ngày thì ngừng hỏi trước
      fetch: (la, lo, h) => mapbox.fetch(la, lo, heading: h),
      setError: (e) => mapboxError = e,
    );
    final all = preferred == LimitSource.mapbox ? [mb, tt] : [tt, mb];
    return [
      for (final p in all)
        if (p.name == 'TomTom' ? tomtom.available : mapbox.available) p,
    ];
  }

  /// Có ít nhất một nguồn có key dùng được (TomTom hoặc Mapbox).
  bool get paidAvailable => tomtom.available || mapbox.available;

  /// Hệ số giãn nhịp của nguồn đang được hỏi trước (1.0 nếu chỉ còn OpenStreetMap).
  double get pace {
    final o = _order();
    return o.isEmpty ? 1.0 : o.first.pace;
  }

  /// Hỏi trước chỉ dùng nguồn có key (Overpass quá nặng để hỏi hàng loạt).
  bool get canPrefetch {
    if (netBad) return false;
    final o = _order();
    return o.isNotEmpty && o.first.prefetchOk;
  }

  /// Giới hạn từ gói offline cho vị trí này, chỉ khi nên dùng ngay không chờ mạng: đang mất mạng, hoặc người dùng
  /// bật "ưu tiên offline" (khi đó chỉ nhận giá trị có ghi trên đường). Cần [OfflinePack.warm] trước đó.
  OfflineHit? offlineNow(double lat, double lon, double? heading,
      {double? speedMps, double? accuracyM, List<List<double>>? trail}) {
    if (!useOffline || !offline.hasData || !offline.covers(lat, lon)) return null;
    final h = offline.lookup(lat, lon, heading, speedMps: speedMps, accuracyM: accuracyM, trail: trail);
    final l = h?.limit;
    if (h == null || l == null) return null;
    if (netBad) return h;
    if (offlineFirst && !l.estimated) return h;
    return null;
  }

  /// Đang dùng gói offline thay cho mạng (mất mạng và có gói).
  bool get offlineActive => useOffline && offline.hasData && netBad;

  void resetBlocks() {
    tomtom.resetBlock();
    mapbox.resetBlock();
    tomtomError = null;
    mapboxError = null;
    _netBadUntil = null; // thử lại mạng ngay
  }

  /// Điểm nguồn trả phí khớp được cách vị trí truy vấn quá số mét này thì coi là đường khác (song song / ở xa).
  static const double _maxSnapM = 24; // dùng cho hỏi trước (điểm phía trước xe, không có sai số GPS riêng)

  static const _roads =
      '^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|service)(_link)?\$';

  /// Hỏi mạng giới hạn tại điểm này và ghi vào kho.
  ///
  /// [osmFallback] = false (đang đứng yên / đi rất chậm, vd. trong bãi đậu xe): nếu TomTom / Mapbox trả lời được mà không
  /// có giới hạn thì không hỏi thêm nguồn khác hay OpenStreetMap (Overpass), tránh gọi dồn dập. Khi không nguồn nào có
  /// key dùng được hoặc đều lỗi thì luôn dùng OSM vì đó là nguồn duy nhất.
  Future<SpeedLimit?> fetch(
    double lat,
    double lon, {
    double? heading,
    double purgeM = 15, // hẹp: không xoá nhầm điểm của đường song song cách 20–40 m
    bool osmFallback = true,
    double? speedMps,
    double? accuracyM, // sai số GPS: quyết định đường cách xa bao nhiêu thì coi là đường khác
    List<List<double>>? trail, // vài vị trí gần nhất của xe, để khớp quỹ đạo vào đúng đường
  }) async {
    final maxSnap = math.max(18.0, math.min(28.0, 14 + 1.5 * (accuracyM ?? 8)));
    final packOn = useOffline && offline.hasData;
    if (packOn) {
      await offline.warm(lat, lon);
      final cover = offline.covers(lat, lon);
      final h = offline.lookup(lat, lon, heading, speedMps: speedMps, accuracyM: accuracyM, trail: trail);
      final l = h?.limit;
      if (cover && l != null && (netBad || (offlineFirst && !l.estimated))) {
        lastStreet = h?.street;
        return l; // không ghi vào kho: gói offline đã là dữ liệu lưu trong máy
      }
      if (cover && netBad) {
        lastStreet = h?.street; // đang mất mạng, gói không ghi giới hạn cho đoạn này
        return null;
      }
    }

    SpeedLimit? result;
    double? snapLat, snapLon;
    String? street;
    final errs = <String>[];
    var paidOk = false;
    var usedOffline = false;
    var farSeen = false;
    // tên đường theo nguồn định vị chính (TomTom / Mapbox): dùng để loại giới hạn của một đường khác tên
    // do nguồn dự phòng (gói offline, OpenStreetMap) khớp nhầm sang đường song song / đường cắt ngang
    String? payStreet;
    var mismatch = false;
    for (final src in _order()) {
      try {
        final h = await src.fetch(lat, lon, heading);
        src.setError(null);
        paidOk = true;
        _netBadUntil = null;
        if (h.limit != null && h.lat != null && h.lon != null && distanceM(lat, lon, h.lat!, h.lon!) > maxSnap) {
          // khớp vào một con đường cách xa vị trí xe: rất có thể là đường song song, không tin kết quả này
          farSeen = true;
          errs.add('${src.name}: bỏ kết quả (điểm khớp cách ${distanceM(lat, lon, h.lat!, h.lon!).round()} m)');
          continue;
        }
        payStreet ??= h.street;
        if (h.limit != null) {
          result = h.limit;
          snapLat = h.lat ?? snapLat;
          snapLon = h.lon ?? snapLon;
          street = h.street ?? street;
          break;
        }
        snapLat ??= h.lat;
        snapLon ??= h.lon;
        street ??= h.street;
        // đứng yên / đi rất chậm: nguồn đầu đã trả lời (dù không có giới hạn) thì không hỏi thêm nguồn khác
        if (!osmFallback) break;
      } catch (e) {
        final m = e.toString().replaceFirst('Exception: ', '');
        src.setError(m);
        errs.add('${src.name}: $m');
        if (_isNetErr(e)) {
          _markNetBad();
          break; // mất mạng thì nguồn kia cũng không gọi được
        }
      }
    }

    // nguồn có key không trả được giới hạn: dùng gói offline (dữ liệu OpenStreetMap trong máy) trước khi gọi Overpass
    if (result == null && packOn && offline.covers(lat, lon)) {
      final h = offline.lookup(lat, lon, heading,
          speedMps: speedMps, accuracyM: accuracyM, trail: trail, preferStreet: payStreet);
      if (h != null && h.limit != null) {
        if (RoadName.same(payStreet, h.street) == false) {
          mismatch = true; // giới hạn này thuộc đường khác tên với đường đang đi
        } else {
          result = h.limit;
          street ??= h.street;
          usedOffline = true;
        }
      }
    }

    if (result == null && !usedOffline && (osmFallback || !paidOk)) {
      try {
        final o = await _fetchOsm(lat, lon, speedMps, maxSnap);
        _netBadUntil = null;
        if (o != null) {
          if (o.limit != null && RoadName.same(payStreet, o.street) == false) {
            mismatch = true; // OpenStreetMap khớp vào đường khác tên với đường đang đi
          } else {
            result = o.limit;
            snapLat = o.lat;
            snapLon = o.lon;
            street ??= o.street;
          }
        }
      } catch (e) {
        if (_isNetErr(e)) _markNetBad();
        final osm = e.toString().replaceFirst('Exception: ', '');
        throw Exception(errs.isNotEmpty ? '${errs.join(' | ')} | OSM: $osm' : osm);
      }
    }

    // nguồn có key đang lỗi mà không nguồn nào trả lời được thì không ghi kho (để lần sau thử lại)
    lastStreet = street;
    if ((paidOk || errs.isEmpty) && !usedOffline && !(farSeen && result == null) && !mismatch) {
      store.put(snapLat ?? lat, snapLon ?? lon, heading, result, purgeM: purgeM, street: street);
    }
    return result;
  }

  /// Hỏi trước một điểm phía trước xe (chỉ nguồn có key) và ghi vào kho. Ném lỗi nếu nguồn đó lỗi.
  Future<void> prefetch(double lat, double lon, double heading) async {
    final o = _order();
    if (o.isEmpty) return;
    final src = o.first;
    try {
      final h = await src.fetch(lat, lon, heading);
      src.setError(null);
      if (h.lat != null && h.lon != null && distanceM(lat, lon, h.lat!, h.lon!) > _maxSnapM) return; // đường khác
      store.put(h.lat ?? lat, h.lon ?? lon, heading, h.limit, street: h.street);
    } catch (e) {
      src.setError(e.toString().replaceFirst('Exception: ', ''));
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
  Future<_OsmFix?> _fetchOsm(double lat, double lon, double? mps, double maxSnap) async {
    final q = '[out:json][timeout:8];'
        'way(around:40,$lat,$lon)[highway~"$_roads"];out tags geom;';
    final elements = await overpassElements(q, maxTries: 2, timeout: const Duration(seconds: 4));

    Map? bestTags;
    List<double>? bestPt;
    var bestD = double.infinity;
    for (final el in elements) {
      final tags = (el['tags'] as Map?) ?? const {};
      final geom = el['geometry'] as List?;
      if (geom == null || geom.length < 2) continue;
      // Đường cao tốc chạy song song với đường nhỏ: dựa vào tốc độ xe để chọn đúng loại đường
      final hw0 = tags['highway']?.toString() ?? '';
      final isFwy = hw0 == 'motorway' || hw0 == 'trunk';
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
        );
        if (d > maxSnap + (isFwy ? 10 : 0)) continue; // quá xa so với sai số GPS: là đường khác
        if (d + bias < bestD) {
          bestD = d + bias;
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
