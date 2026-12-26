import 'dart:convert';
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../geo.dart';
import '../models.dart';
import 'overpass.dart';

/// Kết quả nhập danh sách: số camera thêm được và số dòng bị bỏ (thiếu / sai toạ độ).
class CaImportResult {
  const CaImportResult(this.added, this.skipped);
  final int added;
  final int skipped;
}

/// Thông tin kèm theo camera nhập từ file: thành phố, tên đường, đoạn đường, khu vực, giới hạn, trạng thái.
class CaMeta {
  const CaMeta({this.city, this.street, this.segment, this.district, this.limit, this.status});

  final String? city;
  final String? street;
  final String? segment;
  final String? district;
  final String? limit;
  final String? status;

  /// Camera chưa hoạt động (đang thi công, dự kiến, đã gỡ...) thì vẫn xem được trong danh sách nhưng không dùng để cảnh báo.
  bool get active {
    final s = (status ?? '').toLowerCase();
    const off = ['construction', 'planned', 'proposed', 'removed', 'inactive', 'decommission', 'thi công', 'dự kiến'];
    return !off.any(s.contains);
  }

  /// Nhãn trạng thái tiếng Việt cho các giá trị thường gặp.
  String? get statusLabel {
    final s = (status ?? '').trim();
    if (s.isEmpty) return null;
    final l = s.toLowerCase();
    if (l.contains('issuing') || l.contains('ticket')) return 'Đang phạt';
    if (l.contains('warning')) return 'Giai đoạn cảnh báo';
    if (l.contains('construction')) return 'Đang thi công';
    return s;
  }
}

class _Item {
  const _Item(this.cam, this.meta);
  final Camera cam;
  final CaMeta? meta;
}

class _Parsed {
  _Parsed(this.items, this.skipped);
  final List<_Item> items;
  final int skipped;
}

/// Camera tốc độ / đèn đỏ của bang California lưu trong máy để dùng offline, gồm hai phần:
///  - tải từ OpenStreetMap (toàn bang, một lần; ODbL, © OpenStreetMap contributors);
///  - danh sách do bạn nhập (CSV / JSON / link / file trên máy; có thể kèm thành phố, tên đường, giới hạn, trạng thái),
///    giữ riêng nên không bị xoá khi cập nhật từ OSM.
/// Tách riêng với danh sách San José: khi trùng vị trí (< 40 m) thì San José được ưu tiên.
class CaCameras extends ChangeNotifier {
  static const _osmFile = 'ca_cameras.json';
  static const _userFile = 'ca_cameras_user.json';
  static const _kinds = 'maxspeed|average_speed|traffic_signals';

  // Ranh giới bang theo quan hệ hành chính US-CA; nếu máy chủ không xử lý được thì dùng hộp bao rồi lọc lại
  static const _areaQuery = '[out:json][timeout:150];'
      'area["ISO3166-2"="US-CA"][admin_level=4]->.ca;'
      '(node(area.ca)["highway"="speed_camera"];node(area.ca)["enforcement"~"$_kinds"];);out;';
  static const _boxQuery = '[out:json][timeout:150];'
      '(node["highway"="speed_camera"](32.4,-124.6,42.1,-114.0);'
      'node["enforcement"~"$_kinds"](32.4,-124.6,42.1,-114.0););out;';

  List<Camera> _osm = const [];
  List<Camera> _imported = const [];

  /// Thông tin kèm theo của camera đã nhập (theo id).
  final Map<String, CaMeta> meta = {};

  /// Mọi camera để XEM trong danh sách (đã nhập + OSM, bỏ trùng), gồm cả camera chưa hoạt động.
  List<Camera> all = const [];

  /// Camera dùng để CẢNH BÁO (loại camera chưa hoạt động).
  List<Camera> cameras = const [];

  DateTime? updatedAt;
  bool busy = false;
  String? message;

  int get osmCount => _osm.length;
  int get importedCount => _imported.length;
  int get inactiveCount => all.length - cameras.length;

  static bool isImported(Camera c) => c.id.startsWith('ca_imp_');

  CaMeta? metaOf(Camera c) => meta[c.id];

  String? cityOf(Camera c) {
    final s = meta[c.id]?.city?.trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  /// Các thành phố có trong danh sách (A–Z) kèm số camera.
  Map<String, int> cityCounts() {
    final m = <String, int>{};
    for (final c in all) {
      final k = cityOf(c);
      if (k != null) m[k] = (m[k] ?? 0) + 1;
    }
    final keys = m.keys.toList()..sort();
    return {for (final k in keys) k: m[k]!};
  }

  String get status {
    if (busy) return 'Đang tải camera California…';
    if (all.isEmpty) return 'Chưa có dữ liệu camera California offline.';
    final d = updatedAt;
    final when = (d == null || _osm.isEmpty) ? '' : ', OSM tải ngày ${d.day}/${d.month}/${d.year}';
    final off = inactiveCount > 0 ? ', $inactiveCount chưa hoạt động (không cảnh báo)' : '';
    return '${all.length} camera California lưu trong máy (${_osm.length} từ OSM, ${_imported.length} đã nhập)$off$when.';
  }

  Future<File> _file(String name) async {
    final d = await getApplicationSupportDirectory();
    return File('${d.path}/$name');
  }

  bool isActive(Camera c) => meta[c.id]?.active ?? true;

  void _rebuild() {
    if (_imported.isEmpty) {
      all = _osm;
    } else {
      final out = <Camera>[..._imported];
      for (final c in _osm) {
        final dup = _imported.any((i) => i.kind == c.kind && distanceM(i.lat, i.lon, c.lat, c.lon) < 20);
        if (!dup) out.add(c);
      }
      all = out;
    }
    cameras = meta.isEmpty ? all : [for (final c in all) if (isActive(c)) c];
  }

  // ---------------------------------------------------------------- lưu / đọc

  // Mỗi dòng: [id, lat, lon, loại(1 đèn đỏ), tên, vị trí, thành phố, trạng thái, giới hạn, khu vực, đoạn đường, tên đường]
  Future<void> _save(String name, List<Camera> list, {DateTime? at}) async {
    final f = await _file(name);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'v': 2,
        'at': (at ?? DateTime.now()).millisecondsSinceEpoch,
        'cams': [
          for (final c in list)
            () {
              final m = meta[c.id];
              return [
                c.id,
                c.lat,
                c.lon,
                c.kind == CameraKind.redLight ? 1 : 0,
                c.name,
                c.place,
                m?.city,
                m?.status,
                m?.limit,
                m?.district,
                m?.segment,
                m?.street,
              ];
            }(),
        ],
      }),
      flush: true,
    );
    await tmp.rename(f.path);
  }

  Future<List<Camera>> _read(String name, void Function(DateTime)? onAt) async {
    final f = await _file(name);
    if (!await f.exists()) return const [];
    final m = jsonDecode(await f.readAsString()) as Map;
    final at = m['at'];
    if (at is num && onAt != null) onAt(DateTime.fromMillisecondsSinceEpoch(at.toInt()));
    final out = <Camera>[];
    for (final e in (m['cams'] as List).cast<List>()) {
      String? s(int i) => (e.length > i && e[i] != null) ? e[i].toString() : null;
      final id = e[0] as String;
      out.add(Camera(
        id: id,
        lat: (e[1] as num).toDouble(),
        lon: (e[2] as num).toDouble(),
        kind: (e[3] as num) == 1 ? CameraKind.redLight : CameraKind.speed,
        name: s(4),
        place: s(5) ?? s(4),
      ));
      if (name == _userFile && (s(6) != null || s(7) != null || s(8) != null || s(9) != null || s(10) != null || s(11) != null)) {
        meta[id] = CaMeta(city: s(6), status: s(7), limit: s(8), district: s(9), segment: s(10), street: s(11));
      }
    }
    return out;
  }

  Future<void> load() async {
    try {
      _osm = await _read(_osmFile, (d) => updatedAt = d);
    } catch (_) {
      _osm = const [];
    }
    meta.clear();
    try {
      _imported = await _read(_userFile, null);
    } catch (_) {
      _imported = const [];
    }
    _rebuild();
    notifyListeners();
  }

  /// Camera dùng để cảnh báo trong bán kính [radiusM] quanh điểm này (đọc từ bộ nhớ, không cần mạng).
  List<Camera> near(double lat, double lon, double radiusM) {
    if (cameras.isEmpty) return const [];
    final dLat = radiusM / 111320.0;
    final dLon = radiusM / (111320.0 * math.cos(lat * math.pi / 180.0));
    final out = <Camera>[];
    for (final c in cameras) {
      if ((c.lat - lat).abs() > dLat || (c.lon - lon).abs() > dLon) continue;
      if (distanceM(lat, lon, c.lat, c.lon) <= radiusM) out.add(c);
    }
    return out;
  }

  // ---------------------------------------------------------------- tải từ OpenStreetMap

  /// Tải toàn bộ camera California từ OpenStreetMap (Overpass) và lưu vào máy. Lỗi thì giữ nguyên dữ liệu cũ.
  /// Danh sách bạn đã nhập được giữ nguyên.
  Future<void> download() async {
    if (busy) return;
    busy = true;
    message = null;
    notifyListeners();
    try {
      var byArea = true;
      List<dynamic> els;
      try {
        els = await overpassElements(_areaQuery, maxTries: 4, timeout: const Duration(seconds: 170));
      } catch (_) {
        byArea = false;
        els = await overpassElements(_boxQuery, maxTries: 4, timeout: const Duration(seconds: 170));
      }
      final out = <Camera>[];
      final seen = <String>{};
      for (final el in els) {
        if (el is! Map || el['type'] != 'node') continue;
        final la = el['lat'], lo = el['lon'];
        if (la is! num || lo is! num) continue;
        final lat = la.toDouble(), lon = lo.toDouble();
        if (!byArea && !inCalifornia(lat, lon)) continue; // hộp bao có cả Nevada, Oregon, Mexico
        final id = 'osm_${el['id']}';
        if (!seen.add(id)) continue;
        final tags = (el['tags'] as Map?) ?? const {};
        final nm = tags['name']?.toString();
        out.add(Camera(
          id: id,
          lat: lat,
          lon: lon,
          kind: (tags['enforcement']?.toString() ?? '').contains('traffic_signals')
              ? CameraKind.redLight
              : CameraKind.speed,
          name: nm,
          place: nm,
        ));
      }
      if (out.isEmpty) throw Exception('máy chủ không trả về camera nào');

      final now = DateTime.now();
      await _save(_osmFile, out, at: now);
      _osm = out;
      updatedAt = now;
      _rebuild();
      message = 'Đã tải ${out.length} camera từ OpenStreetMap.';
    } catch (e) {
      message = 'Không tải được: ${e.toString().replaceFirst('Exception: ', '')}. Dữ liệu cũ (nếu có) được giữ nguyên.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------- nhập danh sách

  /// Nhập danh sách từ nội dung CSV hoặc JSON `[{"name":"...","lat":37.3,"lon":-121.9,"type":"speed"}]`.
  /// CSV cần cột Latitude và Longitude; nhận thêm các cột City, Street, Segment_or_Location (hoặc Location),
  /// Neighborhood_or_District, Speed_Limit, Status, Name, Type. Dòng không có toạ độ hợp lệ bị bỏ.
  Future<CaImportResult> importText(String text, {bool merge = true}) => _apply(_parse(text), merge);

  Future<CaImportResult> importUrl(String url, {bool merge = true}) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme) throw const FormatException('đường link không hợp lệ');
    final res = await http
        .get(uri, headers: {'User-Agent': 'SpeedWarning/1.5 (Flutter app)'})
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw FormatException('tải link lỗi HTTP ${res.statusCode}');
    return _apply(_parse(utf8.decode(res.bodyBytes, allowMalformed: true)), merge);
  }

  Future<CaImportResult> _apply(_Parsed p, bool merge) async {
    if (p.items.isEmpty) {
      throw const FormatException('không có dòng nào có toạ độ hợp lệ (cần cột Latitude và Longitude)');
    }
    if (!merge) meta.clear();
    final base = merge ? <Camera>[..._imported] : <Camera>[];
    for (final it in p.items) {
      final c = it.cam;
      base.removeWhere((b) {
        final dup = b.kind == c.kind && distanceM(b.lat, b.lon, c.lat, c.lon) < 15;
        if (dup) meta.remove(b.id);
        return dup;
      });
      base.add(c);
      if (it.meta != null) meta[c.id] = it.meta!;
    }
    _imported = base;
    _rebuild();
    await _save(_userFile, _imported);
    notifyListeners();
    return CaImportResult(p.items.length, p.skipped);
  }

  /// Xoá toàn bộ danh sách đã nhập (camera tải từ OSM giữ nguyên).
  Future<void> clearImported() async {
    _imported = const [];
    meta.clear();
    _rebuild();
    try {
      final f = await _file(_userFile);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    notifyListeners();
  }

  static String? _s(String v) {
    final t = v.trim();
    return t.isEmpty ? null : t;
  }

  static _Item? _make({
    required String name,
    required String type,
    required double? lat,
    required double? lon,
    String street = '',
    String segment = '',
    String district = '',
    String city = '',
    String limit = '',
    String status = '',
  }) {
    if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180 || (lat == 0 && lon == 0)) return null;
    final title = name.isNotEmpty ? name : (street.isNotEmpty ? street : segment);
    final place = (street.isNotEmpty && segment.isNotEmpty)
        ? '$street ($segment)'
        : (street.isNotEmpty ? street : (segment.isNotEmpty ? segment : title));
    final red = type.toLowerCase().contains('red') || title.toLowerCase().contains('red light');
    final cam = Camera(
      id: 'ca_imp_${lat.toStringAsFixed(6)}_${lon.toStringAsFixed(6)}',
      lat: lat,
      lon: lon,
      kind: red ? CameraKind.redLight : CameraKind.speed,
      name: title.isEmpty ? null : title,
      place: place.isEmpty ? null : place,
    );
    final hasMeta = [city, street, segment, district, limit, status].any((x) => x.trim().isNotEmpty);
    return _Item(
      cam,
      hasMeta
          ? CaMeta(
              city: _s(city),
              street: _s(street),
              segment: _s(segment),
              district: _s(district),
              limit: _s(limit),
              status: _s(status),
            )
          : null,
    );
  }

  static _Parsed _parse(String input) {
    final text = input.trim().replaceFirst('\uFEFF', '');
    if (text.isEmpty) throw const FormatException('nội dung trống');
    final items = <_Item>[];
    var skipped = 0;

    double? num_(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v.trim()) : null);
    String str(Object? v) => (v ?? '').toString().trim();

    if (text.startsWith('[')) {
      final list = jsonDecode(text) as List;
      for (final e in list) {
        if (e is! Map) {
          skipped++;
          continue;
        }
        final it = _make(
          name: str(e['name']),
          type: str(e['type']),
          lat: num_(e['lat'] ?? e['latitude']),
          lon: num_(e['lon'] ?? e['lng'] ?? e['longitude']),
          street: str(e['street']),
          segment: str(e['segment'] ?? e['location'] ?? e['place']),
          district: str(e['district'] ?? e['neighborhood']),
          city: str(e['city']),
          limit: str(e['limit'] ?? e['speed_limit']),
          status: str(e['status']),
        );
        it == null ? skipped++ : items.add(it);
      }
      return _Parsed(items, skipped);
    }

    final rows = _csv(text);
    if (rows.length < 2) throw const FormatException('file trống hoặc thiếu dòng dữ liệu');
    final head = [for (final h in rows.first) h.trim().toLowerCase()];
    int col(List<String> names) {
      for (final n in names) {
        final i = head.indexOf(n);
        if (i >= 0) return i;
      }
      return -1;
    }

    final cName = col(['name', 'tên', 'title', 'intersection']);
    final cType = col(['type', 'loại', 'kind']);
    final cStreet = col(['street', 'road', 'tên đường']);
    final cSeg = col(['segment_or_location', 'segment', 'location', 'address']);
    final cDist = col(['neighborhood_or_district', 'neighborhood', 'district']);
    final cCity = col(['city', 'thành phố', 'town']);
    final cLimit = col(['speed_limit', 'speedlimit', 'limit']);
    final cStatus = col(['status', 'trạng thái']);
    final cLat = col(['latitude', 'lat', 'y']);
    final cLon = col(['longitude', 'lon', 'lng', 'long', 'x']);
    if (cLat < 0 || cLon < 0) throw const FormatException('thiếu cột Latitude / Longitude');
    String g(List<String> r, int c) => (c >= 0 && c < r.length) ? r[c].trim() : '';

    for (final r in rows.skip(1)) {
      final it = _make(
        name: g(r, cName),
        type: g(r, cType),
        lat: double.tryParse(g(r, cLat)),
        lon: double.tryParse(g(r, cLon)),
        street: g(r, cStreet),
        segment: g(r, cSeg),
        district: g(r, cDist),
        city: g(r, cCity),
        limit: g(r, cLimit),
        status: g(r, cStatus),
      );
      it == null ? skipped++ : items.add(it);
    }
    return _Parsed(items, skipped);
  }

  /// Đọc CSV (dấu phẩy, chấm phẩy hoặc tab; có ngoặc kép).
  static List<List<String>> _csv(String s) {
    final firstLine = s.split('\n').first;
    final commas = ','.allMatches(firstLine).length;
    final semis = ';'.allMatches(firstLine).length;
    final tabs = '\t'.allMatches(firstLine).length;
    final d = (tabs > commas && tabs >= semis) ? '\t' : (semis > commas ? ';' : ',');
    final rows = <List<String>>[];
    var row = <String>[];
    final f = StringBuffer();
    var q = false;
    void endField() {
      row.add(f.toString());
      f.clear();
    }

    void endRow() {
      endField();
      if (row.any((x) => x.trim().isNotEmpty)) rows.add(row);
      row = <String>[];
    }

    for (var i = 0; i < s.length; i++) {
      final c = s[i];
      if (q) {
        if (c == '"') {
          if (i + 1 < s.length && s[i + 1] == '"') {
            f.write('"');
            i++;
          } else {
            q = false;
          }
        } else {
          f.write(c);
        }
      } else if (c == '"') {
        q = true;
      } else if (c == d) {
        endField();
      } else if (c == '\n') {
        endRow();
      } else if (c != '\r') {
        f.write(c);
      }
    }
    if (f.isNotEmpty || row.isNotEmpty) endRow();
    return rows;
  }
}
