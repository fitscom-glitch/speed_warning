import 'dart:convert';
import 'dart:io' show Directory, File, gzip;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../geo.dart';
import '../models.dart';
import 'overpass.dart';
import 'road_name.dart';

/// Kết quả tra cứu trong gói offline: giới hạn (null = đường có trong gói nhưng chưa ghi giới hạn),
/// tên đường và khoảng cách từ vị trí tới đoạn đường khớp được.
class OfflineHit {
  const OfflineHit(this.limit, this.street, this.distanceM, [this.fromCity = false]);
  final SpeedLimit? limit;
  final String? street;
  final double distanceM;
  final bool fromCity; // dữ liệu đường phố của thành phố San José (không phải OpenStreetMap)
}

class _Way {
  const _Way(this.fv, this.fm, this.bv, this.bm, this.est, this.ow, this.name, [this.cls = 0, this.src = 0]);
  final int fv; // giới hạn theo chiều hình học (0 = không có)
  final int fm; // 1 = mph, 0 = km/h
  final int bv; // giới hạn theo chiều ngược
  final int bm;
  final int est; // 1 = ước tính (đường dân cư California chưa ghi maxspeed)
  final int ow; // 1 một chiều theo hình học, -1 một chiều ngược, 0 hai chiều
  final String? name;
  final int cls; // 1 = freeway / highway (motorway, trunk), 0 = khác
  final int src; // 1 = dữ liệu thành phố San José, 0 = OpenStreetMap
}

class _Tile {
  _Tile(this.ways, this.seg, this.grid);
  final List<_Way> ways;
  final List<int> seg; // mỗi đoạn 5 số: chỉ số đường, lat1, lon1, lat2, lon2 (độ × 1e5)
  final Map<int, List<int>> grid; // ô lưới (~200 m) -> danh sách chỉ số đoạn
}

const double _tileDeg = 0.025; // ~2,8 km × 2,2 km mỗi ô
const int _tilesPerDeg = 40; // = 1 / _tileDeg

int _cell(int v) => (v / 200).floor();
int _cid(int r, int c) => (r + 100000) * 1000000 + (c + 100000);

/// "25 mph" -> [25, 1] ; "50" (chuẩn OSM là km/h) -> [50, 0] ; "none" / "signals" -> null
List<int>? _parseMax(String? raw) {
  if (raw == null) return null;
  final m = RegExp(r'^(\d+)\s*(mph|km/h|kmh)?').firstMatch(raw.trim().toLowerCase());
  if (m == null) return null;
  final v = int.parse(m.group(1)!);
  if (v <= 0) return null;
  return [v, m.group(2) == 'mph' ? 1 : 0];
}

/// Chạy ở isolate khác: gộp phản hồi Overpass (`out tags geom`, khoá 'osm') và các đoạn đường của thành phố
/// San José (khoá 'city', JSON ArcGIS) thành nội dung ô (JSON nén gzip).
Uint8List _encodeTile(Map<String, dynamic> args) {
  final elements = (args['osm'] as List?) ?? const [];
  final city = (args['city'] as List?) ?? const [];
  final ways = <List<Object?>>[];
  for (final e in elements) {
    if (e is! Map) continue;
    final tags = (e['tags'] as Map?) ?? const {};
    final geom = e['geometry'] as List?;
    if (geom == null || geom.length < 2) continue;
    final hw = tags['highway']?.toString() ?? '';
    final base = tags['maxspeed']?.toString();
    var f = _parseMax(tags['maxspeed:forward']?.toString() ?? base);
    var b = _parseMax(tags['maxspeed:backward']?.toString() ?? base);
    var est = 0;
    final lat0 = (geom.first['lat'] as num).toDouble();
    final lon0 = (geom.first['lon'] as num).toDouble();
    if (f == null && b == null && (hw == 'residential' || hw == 'living_street') && inCalifornia(lat0, lon0)) {
      f = [25, 1];
      b = [25, 1];
      est = 1;
    }
    final ow = tags['oneway']?.toString().toLowerCase();
    var o = 0;
    if (ow == 'yes' || ow == 'true' || ow == '1') {
      o = 1;
    } else if (ow == '-1' || ow == 'reverse') {
      o = -1;
    } else if (ow != 'no' && (hw == 'motorway' || tags['junction'] == 'roundabout')) {
      o = 1;
    }
    final coords = <int>[];
    for (final g in geom) {
      coords.add(((g['lat'] as num).toDouble() * 1e5).round());
      coords.add(((g['lon'] as num).toDouble() * 1e5).round());
    }
    final name = (tags['name'] ?? tags['ref'])?.toString();
    final cls = (hw == 'motorway' || hw == 'trunk') ? 1 : 0;
    ways.add([f?[0] ?? 0, f?[1] ?? 0, b?[0] ?? 0, b?[1] ?? 0, est, o, name, coords, cls, 0]);
  }

  // Dữ liệu đường phố của thành phố San José: SPEEDLIMIT (mph, một giá trị cho cả hai chiều),
  // ONEWAYDIR (P = một chiều theo hình học, N = ngược, B = hai chiều), STREETCLASS (FY / HY = freeway / highway).
  var cityCount = 0;
  for (final f in city) {
    if (f is! Map) continue;
    final a = (f['attributes'] as Map?) ?? const {};
    final g = f['geometry'] as Map?;
    final sp = a['SPEEDLIMIT'];
    if (sp is! num || sp <= 0) continue;
    final v = sp.round();
    final dir = a['ONEWAYDIR']?.toString().toUpperCase();
    final o = dir == 'P' ? 1 : (dir == 'N' ? -1 : 0);
    final sc = a['STREETCLASS']?.toString().toUpperCase();
    final cls = (sc == 'FY' || sc == 'HY') ? 1 : 0;
    final name = a['FULLNAME']?.toString();
    for (final path in ((g?['paths'] as List?) ?? const [])) {
      if (path is! List || path.length < 2) continue;
      final coords = <int>[];
      for (final pt in path) {
        if (pt is List && pt.length >= 2 && pt[0] is num && pt[1] is num) {
          coords.add(((pt[1] as num).toDouble() * 1e5).round()); // vĩ độ
          coords.add(((pt[0] as num).toDouble() * 1e5).round()); // kinh độ
        }
      }
      if (coords.length < 4) continue;
      ways.add([v, 1, v, 1, 0, o, name, coords, cls, 1]);
      cityCount++;
    }
  }

  final json = jsonEncode({'v': 2, 'at': DateTime.now().millisecondsSinceEpoch, 'c': cityCount, 'w': ways});
  return Uint8List.fromList(gzip.encode(utf8.encode(json)));
}

Map<String, dynamic> _decodeTile(Uint8List bytes) =>
    jsonDecode(utf8.decode(gzip.decode(bytes))) as Map<String, dynamic>;

/// Gói dữ liệu giới hạn tốc độ lưu trong máy, tra cứu không cần mạng. Nguồn: OpenStreetMap; riêng khu vực San José
/// còn có dữ liệu đường phố của thành phố (data.sanjoseca.gov, CC-BY) và được ưu tiên khi hai nguồn trùng nhau.
///
/// Dữ liệu chia thành các ô 0,025° (≈ 2,8 × 2,2 km), mỗi ô là một file nén trong thư mục của app. Tải theo khu vực
/// (quanh vị trí hiện tại hoặc cả San José), có thể dừng và tải tiếp (ô đã có được giữ). Khi tra cứu, app nạp các ô
/// quanh xe vào bộ nhớ, tìm đoạn đường gần nhất (có xét hướng chạy và đường một chiều) rồi đọc giới hạn theo chiều chạy.
class OfflinePack extends ChangeNotifier {
  final Map<String, int> _have = {}; // khoá ô -> kích thước file (byte)
  final Set<String> _cityOk = {}; // các ô đã gộp dữ liệu thành phố San José
  _Way? _lastWay; // đường đang bám (để không nhảy qua lại giữa hai đường song song sát nhau)
  DateTime? _lastAt;
  final Map<String, _Tile> _cache = {};
  final Map<String, Future<void>> _loading = {};
  DateTime? newest;

  // --- trạng thái tải
  bool downloading = false;
  int total = 0;
  int done = 0;
  int failed = 0;
  String? message;
  bool _cancel = false;

  bool get hasData => _have.isNotEmpty;

  int get tileCount => _have.length;

  int get bytes => _have.values.fold(0, (a, b) => a + b);

  static String _k(int la, int lo) => '${la}_$lo';

  /// Vị trí này nằm trong một ô đã tải?
  bool covers(double lat, double lon) => _have.containsKey(_k((lat * _tilesPerDeg).floor(), (lon * _tilesPerDeg).floor()));

  /// Mô tả ngắn gói đang có (hiện trong Cài đặt).
  String get summary {
    if (_have.isEmpty) return 'Chưa có gói offline.';
    var minLa = 1 << 30, maxLa = -(1 << 30), minLo = 1 << 30, maxLo = -(1 << 30);
    for (final k in _have.keys) {
      final p = k.split('_');
      final la = int.parse(p[0]), lo = int.parse(p[1]);
      minLa = math.min(minLa, la);
      maxLa = math.max(maxLa, la);
      minLo = math.min(minLo, lo);
      maxLo = math.max(maxLo, lo);
    }
    String f(int v) => (v / _tilesPerDeg).toStringAsFixed(3);
    final mb = (bytes / 1048576).toStringAsFixed(1);
    final d = newest;
    final when = d == null ? '' : ', tải lần cuối ${d.day}/${d.month}/${d.year}';
    final city = _cityOk.isEmpty ? '' : ' ${_cityOk.length} ô có dữ liệu đường phố của thành phố San José.';
    return '${_have.length} ô, $mb MB$when.$city Vùng: vĩ độ ${f(minLa)}–${f(maxLa + 1)}, kinh độ ${f(minLo)}–${f(maxLo + 1)}.';
  }

  Future<Directory> _dir() async {
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/offline_limits');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Đọc danh sách ô đã có trong máy.
  Future<void> init() async {
    try {
      final d = await _dir();
      final re = RegExp(r't_(-?\d+)_(-?\d+)\.gz$');
      await for (final e in d.list()) {
        if (e is! File) continue;
        final m = re.firstMatch(e.path);
        if (m == null) continue;
        final st = await e.stat();
        _have['${m.group(1)}_${m.group(2)}'] = st.size;
        if (newest == null || st.modified.isAfter(newest!)) newest = st.modified;
      }
      final idx = File('${d.path}/city_index.txt');
      if (await idx.exists()) {
        for (final l in (await idx.readAsString()).split('\n')) {
          final k = l.trim();
          if (k.isNotEmpty && _have.containsKey(k)) _cityOk.add(k);
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  // ---------------------------------------------------------------- Tra cứu

  /// Các ô cách điểm (lat, lon) không quá [margin] độ (gồm ô chứa điểm đó).
  List<String> _keysNear(double lat, double lon, double margin) {
    final la0 = ((lat - margin) * _tilesPerDeg).floor();
    final la1 = ((lat + margin) * _tilesPerDeg).floor();
    final lo0 = ((lon - margin) * _tilesPerDeg).floor();
    final lo1 = ((lon + margin) * _tilesPerDeg).floor();
    return [
      for (var a = la0; a <= la1; a++)
        for (var o = lo0; o <= lo1; o++) _k(a, o),
    ];
  }

  /// Nạp các ô quanh xe vào bộ nhớ (gọi liên tục khi chạy; rẻ khi ô đã nạp). Lỗi thì bỏ qua.
  Future<void> warm(double lat, double lon) async {
    if (_have.isEmpty) return;
    for (final k in _keysNear(lat, lon, 0.006)) {
      if (!_have.containsKey(k) || _cache.containsKey(k)) continue;
      await _load(k);
    }
  }

  Future<void> _load(String k) {
    final running = _loading[k];
    if (running != null) return running;
    final f = _doLoad(k).whenComplete(() {
      _loading.remove(k);
    });
    _loading[k] = f;
    return f;
  }

  Future<void> _doLoad(String k) async {
    try {
      final d = await _dir();
      final raw = await File('${d.path}/t_$k.gz').readAsBytes();
      final m = await compute(_decodeTile, raw);
      _cache[k] = _build(m);
      while (_cache.length > 9) {
        _cache.remove(_cache.keys.first);
      }
    } catch (_) {}
  }

  static _Tile _build(Map<String, dynamic> m) {
    final ws = (m['w'] as List?) ?? const [];
    final ways = <_Way>[];
    final seg = <int>[];
    final grid = <int, List<int>>{};
    var n = 0;
    for (var i = 0; i < ws.length; i++) {
      final w = ws[i] as List;
      ways.add(_Way(
        (w[0] as num).toInt(),
        (w[1] as num).toInt(),
        (w[2] as num).toInt(),
        (w[3] as num).toInt(),
        (w[4] as num).toInt(),
        (w[5] as num).toInt(),
        w[6] as String?,
        w.length > 8 ? (w[8] as num).toInt() : 0,
        w.length > 9 ? (w[9] as num).toInt() : 0,
      ));
      final c = w[7] as List;
      for (var j = 0; j + 3 < c.length; j += 2) {
        final a1 = (c[j] as num).toInt(), o1 = (c[j + 1] as num).toInt();
        final a2 = (c[j + 2] as num).toInt(), o2 = (c[j + 3] as num).toInt();
        seg..add(i)..add(a1)..add(o1)..add(a2)..add(o2);
        final r0 = _cell(math.min(a1, a2)), r1 = _cell(math.max(a1, a2));
        final c0 = _cell(math.min(o1, o2)), c1 = _cell(math.max(o1, o2));
        for (var r = r0; r <= r1; r++) {
          for (var cc = c0; cc <= c1; cc++) {
            (grid[_cid(r, cc)] ??= <int>[]).add(n);
          }
        }
        n++;
      }
    }
    return _Tile(ways, seg, grid);
  }

  /// Tra giới hạn tại (lat, lon) trong các ô đã nạp (xem [warm]); [heading] = hướng chạy (độ) hoặc null khi đứng yên.
  /// Trả null nếu ô chưa nạp hoặc không có đường nào trong 35 m.
  ///
  /// Chọn đường bằng cách khớp **quỹ đạo**, không chỉ điểm hiện tại: [trail] = vài vị trí gần nhất của xe (vĩ độ, kinh độ,
  /// cũ -> mới, chỉ truyền khi xe đang chạy). Đường nào nằm dọc theo quỹ đạo thì được ưu tiên; đường song song cách
  /// 10–30 m sai lệch có hệ thống nên bị loại. Thêm: tốc độ xe phải hợp lý với giới hạn của đường (chạy 70 mph khó là
  /// đường 25–35 mph bên cạnh), đường đang bám được giữ lại trừ khi đường khác tốt hơn rõ rệt, và đường quá xa so với
  /// sai số GPS ([accuracyM]) bị bỏ (xe trong bãi đậu bên cạnh đường lớn không phải đang trên đường lớn).
  OfflineHit? lookup(double lat, double lon, double? heading,
      {double? speedMps, double? accuracyM, List<List<double>>? trail, String? preferStreet}) {
    final maxD = math.max(16.0, math.min(30.0, 14 + 1.5 * (accuracyM ?? 8)));
    final now = DateTime.now();
    final la = (lat * 1e5).round(), lo = (lon * 1e5).round();
    final r0 = _cell(la), c0 = _cell(lo);
    _Way? bw;
    var bFwd = true;
    var bScore = double.infinity;
    var bDist = 0.0;
    for (final k in _keysNear(lat, lon, 0.0005)) {
      final t = _cache[k];
      if (t == null) continue;
      for (var r = r0 - 1; r <= r0 + 1; r++) {
        for (var c = c0 - 1; c <= c0 + 1; c++) {
          final l = t.grid[_cid(r, c)];
          if (l == null) continue;
          for (final s in l) {
            final b = s * 5;
            final aLat = t.seg[b + 1] / 1e5, aLon = t.seg[b + 2] / 1e5;
            final bLat = t.seg[b + 3] / 1e5, bLon = t.seg[b + 4] / 1e5;
            final d = distanceToSegmentM(lat, lon, aLat, aLon, bLat, bLon);
            final w = t.ways[t.seg[b]];
            if (d > (w.cls == 1 ? maxD + 10 : maxD)) continue; // freeway rộng: đường tim có thể cách làn ngoài xa hơn
            var score = d;
            final off = trail == null ? null : _trailOffset(trail, aLat, aLon, bLat, bLon);
            if (off != null) score = 0.5 * d + 0.5 * off;
            var fwd = true;
            if (heading != null) {
              final diff = angleDiffDeg(heading, bearingDeg(aLat, aLon, bLat, bLon));
              fwd = diff < 90;
              // đi ngược chiều đường một chiều, hoặc đường cắt ngang gần như vuông góc: kém ưu tiên
              if (w.ow == 1 && diff > 100) score += 25;
              if (w.ow == -1 && diff < 80) score += 25;
              if (math.min(diff, 180 - diff) > 50) score += 12;
            }
            // dữ liệu thành phố được ưu tiên khi trùng với OpenStreetMap
            if (w.src == 1) score -= 6;
            // tên đường đang hiển thị (từ nguồn định vị khác): đường cùng tên được ưu tiên, đường khác tên bị trừ điểm
            if (preferStreet != null && w.name != null) {
              final same = RoadName.same(preferStreet, w.name);
              if (same == true) score -= 14;
              if (same == false) score += 14;
            }
            // freeway chạy song song với đường nhỏ: dựa vào tốc độ xe để chọn đúng loại đường
            if (speedMps != null && w.cls == 1) {
              if (speedMps > 20) score -= 12;
              if (speedMps < 11) score += 12;
            }
            // tốc độ xe phải hợp lý với giới hạn của đường này
            if (speedMps != null && speedMps > 9) {
              final lv = w.fv > 0 ? w.fv : w.bv;
              final lm = w.fv > 0 ? w.fm : w.bm;
              if (lv > 0) {
                final limMph = lm == 1 ? lv.toDouble() : lv * 0.621371;
                final gap = (speedMps * 2.236936 - limMph).abs() - 20;
                if (gap > 0) score += math.min(10.0, gap * 0.25);
              }
            }
            // đang bám đường nào thì giữ đường đó, trừ khi đường khác tốt hơn rõ rệt
            if (trail != null && identical(w, _lastWay) && _lastAt != null && now.difference(_lastAt!) < const Duration(seconds: 4)) {
              score -= 6;
            }
            if (score < bScore) {
              bScore = score;
              bw = w;
              bFwd = fwd;
              bDist = d;
            }
          }
        }
      }
    }
    final w = bw;
    if (w == null) return null;
    if (trail != null) {
      _lastWay = w;
      _lastAt = now;
    }
    final useFwd = w.ow == 1 ? true : (w.ow == -1 ? false : bFwd);
    var v = useFwd ? w.fv : w.bv;
    var m = useFwd ? w.fm : w.bm;
    if (v == 0 && heading == null) {
      v = useFwd ? w.bv : w.fv;
      m = useFwd ? w.bm : w.fm;
    }
    final lim = v > 0 ? SpeedLimit(v, m == 1, estimated: w.est == 1, source: 'Offline') : null;
    return OfflineHit(lim, w.name, bDist, w.src == 1);
  }

  /// Khoảng cách vuông góc trung bình từ các điểm quỹ đạo tới đường thẳng chứa đoạn (A, B), chỉ tính điểm nằm trong
  /// khoảng dọc theo đoạn ±80 m. Trả null nếu có dưới 2 điểm như vậy (quỹ đạo không nằm dọc theo đoạn này).
  static double? _trailOffset(List<List<double>> trail, double aLat, double aLon, double bLat, double bLon) {
    const mPerDeg = 111320.0;
    final cosLat = math.cos(aLat * math.pi / 180.0);
    final bx = (bLon - aLon) * cosLat * mPerDeg;
    final by = (bLat - aLat) * mPerDeg;
    final len = math.sqrt(bx * bx + by * by);
    if (len < 1) return null;
    final ux = bx / len, uy = by / len;
    var sum = 0.0;
    var n = 0;
    for (final p in trail) {
      final px = (p[1] - aLon) * cosLat * mPerDeg;
      final py = (p[0] - aLat) * mPerDeg;
      final along = px * ux + py * uy;
      if (along < -80 || along > len + 80) continue;
      sum += (px * uy - py * ux).abs();
      n++;
    }
    return n >= 2 ? sum / n : null;
  }

  // ---------------------------------------------------------------- Tải gói

  /// Các ô phủ hình tròn bán kính [km] quanh (lat, lon), gần tâm trước.
  static List<List<int>> tilesForRadius(double lat, double lon, double km) {
    final dLat = km / 111.32;
    final dLon = km / (111.32 * math.cos(lat * math.pi / 180.0));
    return tilesForBox(lat - dLat, lon - dLon, lat + dLat, lon + dLon, centerLat: lat, centerLon: lon);
  }

  /// Các ô phủ hộp (nam, tây, bắc, đông); sắp theo khoảng cách tới tâm nếu có.
  static List<List<int>> tilesForBox(double s, double w, double n, double e, {double? centerLat, double? centerLon}) {
    final cLat = centerLat ?? (s + n) / 2;
    final cLon = centerLon ?? (w + e) / 2;
    final out = <List<int>>[];
    for (var la = (s * _tilesPerDeg).floor(); la <= (n * _tilesPerDeg).floor(); la++) {
      for (var lo = (w * _tilesPerDeg).floor(); lo <= (e * _tilesPerDeg).floor(); lo++) {
        out.add([la, lo]);
      }
    }
    double dist(List<int> t) => distanceM(cLat, cLon, (t[0] + 0.5) / _tilesPerDeg, (t[1] + 0.5) / _tilesPerDeg);
    out.sort((a, b) => dist(a).compareTo(dist(b)));
    return out;
  }

  static String _query(int la, int lo) {
    final s = (la / _tilesPerDeg).toStringAsFixed(4);
    final w = (lo / _tilesPerDeg).toStringAsFixed(4);
    final n = ((la + 1) / _tilesPerDeg).toStringAsFixed(4);
    final e = ((lo + 1) / _tilesPerDeg).toStringAsFixed(4);
    return '[out:json][timeout:90];'
        'way["highway"~"^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street)(_link)?\$"]'
        '($s,$w,$n,$e);out tags geom;';
  }

  void cancel() {
    _cancel = true;
  }

  // ---- Dữ liệu đường phố của thành phố San José (ArcGIS, lớp "Streets", giấy phép CC-BY)
  static const _cityUrl = 'https://geo.sanjoseca.gov/server/rest/services/OPN/OPN_OpenDataService/MapServer/60/query';

  /// Ô (theo tâm) nằm trong khu vực San José (hộp bao rộng hơn thành phố một chút).
  static bool inSanJoseBox(int la, int lo) {
    final cLat = (la + 0.5) / _tilesPerDeg;
    final cLon = (lo + 0.5) / _tilesPerDeg;
    return cLat >= 37.10 && cLat <= 37.50 && cLon >= -122.08 && cLon <= -121.55;
  }

  /// Các đoạn đường do San José quản lý (có ghi giới hạn tốc độ) giao với ô. Ném lỗi nếu không tải được.
  Future<List<dynamic>> _fetchCity(int la, int lo) async {
    final s = (la / _tilesPerDeg).toStringAsFixed(5);
    final w = (lo / _tilesPerDeg).toStringAsFixed(5);
    final n = ((la + 1) / _tilesPerDeg).toStringAsFixed(5);
    final e = ((lo + 1) / _tilesPerDeg).toStringAsFixed(5);
    final out = <dynamic>[];
    var offset = 0;
    for (var page = 0; page < 10; page++) {
      final uri = Uri.parse(_cityUrl).replace(queryParameters: {
        'where': "(MUNILEFT='SJ' OR MUNIRIGHT='SJ') AND SPEEDLIMIT>0",
        'geometry': '$w,$s,$e,$n',
        'geometryType': 'esriGeometryEnvelope',
        'inSR': '4326',
        'spatialRel': 'esriSpatialRelIntersects',
        'outFields': 'FULLNAME,SPEEDLIMIT,ONEWAYDIR,STREETCLASS',
        'returnGeometry': 'true',
        'outSR': '4326',
        'resultOffset': '$offset',
        'resultRecordCount': '2000',
        'f': 'json',
      });
      final res = await http
          .get(uri, headers: {'User-Agent': 'SpeedWarning/1.4 (Flutter app)'})
          .timeout(const Duration(seconds: 40));
      if (res.statusCode != 200) throw Exception('dữ liệu thành phố: HTTP ${res.statusCode}');
      final text = utf8.decode(res.bodyBytes, allowMalformed: true).trimLeft();
      if (!text.startsWith('{')) throw Exception('dữ liệu thành phố: phản hồi không phải JSON');
      final json = jsonDecode(text) as Map;
      final cityErr = json['error'];
      if (cityErr != null) throw Exception('dữ liệu thành phố: $cityErr');
      final feats = (json['features'] as List?) ?? const [];
      out.addAll(feats);
      if (json['exceededTransferLimit'] == true && feats.isNotEmpty) {
        offset += feats.length;
      } else {
        break;
      }
    }
    return out;
  }

  Future<void> _saveCityIndex(Directory dir) async {
    try {
      await File('${dir.path}/city_index.txt').writeAsString(_cityOk.join('\n'), flush: true);
    } catch (_) {}
  }

  /// Tải lần lượt từng ô (ô đã có thì bỏ qua, trừ khi [refresh]). Mỗi ô thử tối đa 3 lần; 3 ô liên tiếp lỗi thì dừng
  /// (thường do mất mạng hoặc máy chủ OpenStreetMap đang bận) — bấm tải lại để tiếp tục.
  Future<void> download(List<List<int>> tiles, {bool refresh = false}) async {
    if (downloading || tiles.isEmpty) return;
    downloading = true;
    _cancel = false;
    total = tiles.length;
    done = 0;
    failed = 0;
    message = null;
    notifyListeners();
    var streak = 0;
    try {
      final dir = await _dir();
      for (final t in tiles) {
        if (_cancel) {
          message = 'Đã dừng ($done/$total ô). Bấm tải lại để tiếp tục, các ô đã tải được giữ nguyên.';
          break;
        }
        final k = _k(t[0], t[1]);
        final inSj = inSanJoseBox(t[0], t[1]);
        // ô cũ trong khu vực San José mà chưa có dữ liệu thành phố thì tải lại để bổ sung
        if (!refresh && _have.containsKey(k) && !(inSj && !_cityOk.contains(k))) {
          done++;
          notifyListeners();
          continue;
        }
        var ok = false;
        for (var attempt = 0; attempt < 3 && !_cancel; attempt++) {
          try {
            final els = await overpassElements(
              _query(t[0], t[1]),
              maxTries: 3,
              timeout: const Duration(seconds: 100),
            );
            // San José: gộp thêm dữ liệu đường phố của thành phố; nơi khác chỉ dùng OpenStreetMap
            final city = inSj ? await _fetchCity(t[0], t[1]) : const <dynamic>[];
            final data = await compute(_encodeTile, <String, dynamic>{'osm': els, 'city': city});
            final f = File('${dir.path}/t_$k.gz');
            final tmp = File('${f.path}.tmp');
            await tmp.writeAsBytes(data, flush: true);
            await tmp.rename(f.path);
            _have[k] = data.length;
            _cache.remove(k);
            if (inSj) {
              _cityOk.add(k);
              await _saveCityIndex(dir);
            }
            newest = DateTime.now();
            ok = true;
            break;
          } catch (_) {
            await Future<void>.delayed(Duration(seconds: 4 * (attempt + 1)));
          }
        }
        if (ok) {
          done++;
          streak = 0;
        } else if (!_cancel) {
          failed++;
          streak++;
          if (streak >= 3) {
            message = 'Dừng vì 3 ô liên tiếp lỗi (mất mạng hoặc máy chủ OpenStreetMap đang bận). '
                'Bấm tải lại để tiếp tục, các ô đã tải được giữ nguyên.';
            break;
          }
        }
        notifyListeners();
        await Future<void>.delayed(const Duration(milliseconds: 1200)); // nhẹ tay với máy chủ công cộng
      }
      message ??= _cancel
          ? null
          : (failed == 0
              ? 'Đã tải xong $done ô.'
              : 'Xong, $failed ô lỗi (bấm tải lại để thử lại các ô đó).');
    } catch (e) {
      message = 'Lỗi khi tải: $e';
    } finally {
      downloading = false;
      notifyListeners();
    }
  }

  /// Xoá toàn bộ gói offline.
  Future<void> clear() async {
    try {
      final d = await _dir();
      await for (final e in d.list()) {
        if (e is File) await e.delete();
      }
    } catch (_) {}
    _have.clear();
    _cityOk.clear();
    _cache.clear();
    newest = null;
    message = null;
    notifyListeners();
  }
}
