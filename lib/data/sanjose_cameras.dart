import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../geo.dart';
import '../models.dart';
import 'sanjose_list.dart';

/// Camera tốc độ / đèn đỏ chính thức của thành phố San José: lớp ArcGIS công khai
/// "DOT.SpeedSafetyCameras" (geo.sanjoseca.gov) do Sở Giao thông thành phố cập nhật.
/// Tải một lần rồi nhớ 6 giờ; chỉ gọi khi người dùng đang ở khu vực San José.
class SanJoseCameras {
  static const _url =
      'https://geo.sanjoseca.gov/server/rest/services/DOT/DOT_TrafficSignalsParkingOpsLayers/MapServer/26/query';
  static const _ttl = Duration(hours: 6);

  List<Camera> _all = const [];
  DateTime? _loadedAt;
  bool _busy = false;

  SanJoseCameras() {
    // định vị nền: ưu tiên loại camera mà dữ liệu chính thức còn thiếu (vd. camera đèn đỏ)
    list.needed = (e) => useList(e.kind);
  }

  /// Dữ liệu chính thức có thiếu loại camera này không (so với danh sách theo tên đường)?
  /// Thiếu thì dùng thêm camera từ danh sách; đủ (>= 75%) thì bỏ qua để khỏi trùng / báo hai lần.
  bool useList(CameraKind kind) {
    final off = _all.where((c) => c.kind == kind).length;
    final lst = list.entries.where((e) => e.kind == kind).length;
    return off < lst * 0.75;
  }

  /// Camera lấy từ danh sách offline (đã có toạ độ) mà dữ liệu chính thức chưa có (cách bản chính thức > 300 m).
  /// Dòng có sẵn toạ độ luôn được dùng; dòng phải định vị theo tên đường chỉ dùng khi dữ liệu chính thức thiếu loại đó.
  List<Camera> extraFromList() {
    final out = <Camera>[];
    for (final e in list.entries) {
      if (!e.hasCoords && !useList(e.kind)) continue;
      final c = list.cameraOf(e);
      if (c == null) continue;
      if (_all.any((o) => o.kind == c.kind && distanceM(o.lat, o.lon, c.lat, c.lon) < 300)) continue;
      out.add(c);
    }
    return out;
  }

  // --- phát hiện camera mới: so với tập camera đã từng thấy (lưu trong máy)
  static const _knownKey = 'sj_known_v1';
  static const _newKey = 'sj_new_v1';
  static const _newFor = Duration(days: 14);
  final Map<String, int> _newAt = {}; // id camera -> lúc phát hiện (ms)
  bool _stateLoaded = false;

  /// Gọi khi lần tải dữ liệu chính thức có camera chưa từng thấy.
  void Function(List<Camera> fresh)? onNewCameras;

  /// Camera được phát hiện là mới trong 14 ngày qua.
  bool isNew(String id) {
    final t = _newAt[id];
    return t != null && DateTime.now().millisecondsSinceEpoch - t < _newFor.inMilliseconds;
  }

  Future<void> _detectNew(List<Camera> cams) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!_stateLoaded) {
        _stateLoaded = true;
        final ns = p.getString(_newKey);
        if (ns != null) {
          (jsonDecode(ns) as Map).forEach((k, v) => _newAt[k.toString()] = (v as num).toInt());
        }
      }
      final raw = p.getString(_knownKey);
      final known = <List<double>>[]; // [lat, lon, loại(0 tốc độ / 1 đèn đỏ)]
      if (raw != null) {
        for (final e in jsonDecode(raw) as List) {
          final l = e as List;
          known.add([(l[0] as num).toDouble(), (l[1] as num).toDouble(), (l[2] as num).toDouble()]);
        }
      }
      double kindOf(Camera c) => c.kind == CameraKind.redLight ? 1 : 0;
      final fresh = [
        for (final c in cams)
          if (!known.any((q) => q[2] == kindOf(c) && distanceM(q[0], q[1], c.lat, c.lon) < 30)) c,
      ];
      // Tập "đã từng thấy" chỉ tăng thêm (không xoá), nên lần tải thiếu dữ liệu tạm thời không gây báo nhầm về sau.
      for (final c in fresh) {
        known.add([c.lat, c.lon, kindOf(c)]);
      }
      await p.setString(_knownKey, jsonEncode(known));

      // Lần đầu có dữ liệu (chưa có gì để so) hoặc gần như toàn bộ đều "mới" (dữ liệu bị đổi cấu trúc): không báo.
      final reliable = raw != null && fresh.length <= (cams.length ~/ 2).clamp(5, 1000);
      if (reliable && fresh.isNotEmpty) {
        final now = DateTime.now().millisecondsSinceEpoch;
        for (final c in fresh) {
          _newAt[c.id] = now;
        }
        _newAt.removeWhere((_, t) => now - t > _newFor.inMilliseconds);
        await p.setString(_newKey, jsonEncode(_newAt));
        onNewCameras?.call(fresh);
      }
    } catch (_) {}
  }

  /// Danh sách vị trí theo tên đường (dự phòng khi dữ liệu chính thức không tải được).
  final SanJoseList list = SanJoseList();

  String _status = 'Chưa tải (chỉ tải khi ở khu vực San José)';

  /// Trạng thái hiển thị trong Cài đặt.
  String get status => list.total == 0
      ? _status
      : '$_status • danh sách offline ${list.isCustom ? "(đã nhập)" : "(gốc)"}: '
          '${list.resolvedCount}/${list.total} camera có vị trí';

  /// Đã tải xong dữ liệu chính thức ít nhất một lần.
  bool get loaded => _all.isNotEmpty;

  /// Camera chính thức (đã bổ sung tên đường từ danh sách nếu khớp vị trí).
  List<Camera> get official => [for (final c in _all) enrich(c)];

  static bool covers(double lat, double lon) =>
      lat >= 37.05 && lat <= 37.55 && lon >= -122.15 && lon <= -121.50;

  /// Thêm tên giao lộ / ghi chú từ danh sách theo tên đường vào camera chính thức (nếu khớp trong 250 m).
  Camera enrich(Camera c) {
    final e = list.match(c.kind, c.lat, c.lon);
    if (e == null) return c;
    return Camera(
      id: c.id,
      lat: c.lat,
      lon: c.lon,
      kind: c.kind,
      name: 'San José • ${e.display}',
      place: e.place ?? e.display,
      note: e.note,
    );
  }

  /// Tải lại ngay, bất kể đang ở đâu (nút "Cập nhật" / "Tải thử"): dữ liệu chính thức + định vị lại danh sách.
  Future<void> refresh() async {
    _status = 'Đang tải…';
    await list.ensureLoaded();
    await _load();
    list.startResolving(retry: true);
  }

  Future<void> testLoad() => refresh();

  Future<List<Camera>> nearby(double lat, double lon, double radiusM) async {
    if (!covers(lat, lon)) {
      if (_loadedAt == null) {
        final km = (distanceM(lat, lon, 37.3382, -121.8863) / 1000).round();
        _status = 'Chưa tải: bạn đang cách trung tâm San José khoảng $km km '
            '(tự tải khi vào khu vực San José)';
      }
      return const [];
    }
    await list.ensureLoaded();
    final at = _loadedAt;
    if (at == null || DateTime.now().difference(at) > _ttl) {
      await _load();
    }
    list.startResolving(); // định vị nền (một lần, lưu vào máy) để bổ sung tên đường cho camera
    final official = [
      for (final c in _all)
        if (distanceM(lat, lon, c.lat, c.lon) <= radiusM) enrich(c),
    ];
    // Bổ sung từ danh sách offline những camera mà dữ liệu chính thức chưa có (vd. camera đèn đỏ)
    return [
      ...official,
      for (final c in extraFromList())
        if (distanceM(lat, lon, c.lat, c.lon) <= radiusM) c,
    ];
  }

  /// Camera đã biết quanh điểm này, không cần mạng: dữ liệu chính thức đã lưu từ lần trước + danh sách offline.
  List<Camera> offlineNearby(double lat, double lon, double radiusM) {
    if (!covers(lat, lon)) return const [];
    return [
      for (final c in _all)
        if (distanceM(lat, lon, c.lat, c.lon) <= radiusM) enrich(c),
      for (final c in extraFromList())
        if (distanceM(lat, lon, c.lat, c.lon) <= radiusM) c,
    ];
  }

  // --- lưu dữ liệu chính thức lần tải gần nhất để dùng khi không có mạng
  static const _cacheKey = 'sj_official_v1';

  Future<void> loadCache() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString(_cacheKey);
      if (s == null || _all.isNotEmpty) return;
      final rows = (jsonDecode(s) as List).cast<List>();
      _all = [
        for (final e in rows)
          Camera(
            id: e[0] as String,
            lat: (e[1] as num).toDouble(),
            lon: (e[2] as num).toDouble(),
            kind: (e[3] as num) == 1 ? CameraKind.redLight : CameraKind.speed,
            name: e[4] as String?,
          ),
      ];
      _status = 'San José: ${_all.length} camera chính thức (bản lưu trong máy)';
    } catch (_) {}
  }

  Future<void> _saveCache(List<Camera> cams) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
        _cacheKey,
        jsonEncode([
          for (final c in cams) [c.id, c.lat, c.lon, c.kind == CameraKind.redLight ? 1 : 0, c.name],
        ]),
      );
    } catch (_) {}
  }

  Future<void> _load() async {
    if (_busy) return;
    _busy = true;
    if (_all.isEmpty) _status = 'Đang tải…';
    try {
      final uri = Uri.parse(_url).replace(queryParameters: {
        'where': '1=1',
        'outFields': '*',
        'outSR': '4326', // kinh/vĩ độ WGS84
        'returnGeometry': 'true',
        'f': 'json',
      });
      final res = await http
          .get(uri, headers: {'User-Agent': 'SpeedWarning/1.2 (Flutter app)'})
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final text = utf8.decode(res.bodyBytes, allowMalformed: true).trimLeft();
      if (!text.startsWith('{')) throw Exception('phản hồi không phải JSON');
      final json = jsonDecode(text) as Map<String, dynamic>;
      if (json['error'] != null) throw Exception('máy chủ báo lỗi: ${_snip(json['error'].toString())}');

      final cams = _parse(json);
      _all = cams;
      _loadedAt = DateTime.now();
      await _saveCache(cams);
      await _detectNew(cams);
      final n = DateTime.now();
      final hh = n.hour.toString().padLeft(2, '0');
      final mm = n.minute.toString().padLeft(2, '0');
      _status = 'San José: ${cams.length} camera chính thức (tải lúc $hh:$mm)';
    } catch (e) {
      _status = 'San José: lỗi tải dữ liệu chính thức (${_snip(e.toString().replaceFirst('Exception: ', ''))})';
      // chưa có dữ liệu nào: để lần gọi sau (tracker thử lại mỗi 30 giây) tải lại ngay;
      // đã có dữ liệu cũ thì dùng tiếp và thử lại sau 10 phút
      _loadedAt = _all.isEmpty
          ? null
          : DateTime.now().subtract(_ttl).add(const Duration(minutes: 10));
    } finally {
      _busy = false;
    }
  }

  static String _snip(String s) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length > 60 ? '${t.substring(0, 60)}…' : t;
  }

  /// Đọc cả định dạng ArcGIS JSON (attributes + geometry x/y) lẫn GeoJSON (properties + coordinates).
  /// Tên trường chưa biết trước nên nhận diện theo từ khoá:
  /// - loại: có chữ "red light"/"RLR" trong bất kỳ giá trị chữ nào → camera đèn đỏ, còn lại → camera tốc độ
  /// - trạng thái: bỏ điểm đang "proposed / planned / future / pending / removed ..."
  /// - tên: trường có chữ name / location / street / address / intersection
  List<Camera> _parse(Map<String, dynamic> json) {
    final out = <Camera>[];
    final feats = (json['features'] as List?) ?? const [];
    var i = 0;
    for (final f in feats) {
      i++;
      if (f is! Map) continue;
      final attrs = ((f['attributes'] ?? f['properties']) as Map?) ?? const {};
      final pt = _point(f['geometry'] as Map?);
      if (pt == null) continue;
      final lat = pt[0];
      final lon = pt[1];
      if (!covers(lat, lon)) continue; // sai hệ toạ độ hoặc ngoài khu vực

      var skip = false;
      var red = false;
      String? name;
      Object? oid;
      for (final e in attrs.entries) {
        final key = e.key.toString().toLowerCase();
        final v = e.value;
        if (key == 'objectid') oid = v;
        if (v is! String || v.trim().isEmpty) continue;
        final val = v.trim();
        if (RegExp(r'red[\s_-]*light|\brlr\b', caseSensitive: false).hasMatch(val)) red = true;
        if (RegExp(r'status|state|phase|stage').hasMatch(key) &&
            RegExp(r'propos|plan|future|pending|not\s*(yet\s*)?install|remov|decommission|inactive|cancel',
                    caseSensitive: false)
                .hasMatch(val)) {
          skip = true;
        }
        if (name == null && RegExp(r'name|location|street|address|intersection').hasMatch(key)) {
          name = val;
        }
      }
      if (skip) continue;

      final kind = red ? CameraKind.redLight : CameraKind.speed;
      // mỗi điểm có 2 camera (2 chiều) nằm sát nhau: gộp lại để bản đồ gọn và không báo hai lần
      final dup = out.any((c) => c.kind == kind && distanceM(c.lat, c.lon, lat, lon) < 25);
      if (dup) continue;
      out.add(Camera(
        id: 'sj_${oid ?? i}',
        lat: lat,
        lon: lon,
        kind: kind,
        name: name == null ? 'San José' : 'San José • $name',
      ));
    }
    return out;
  }

  /// Trả về [lat, lon] hoặc null.
  static List<double>? _point(Map? g) {
    if (g == null) return null;
    double? x, y;
    if (g['x'] is num && g['y'] is num) {
      x = (g['x'] as num).toDouble();
      y = (g['y'] as num).toDouble();
    } else {
      // GeoJSON Point / ArcGIS multipoint / polyline: lấy toạ độ đầu tiên
      Object? c = g['coordinates'] ?? g['points'] ?? g['paths'];
      while (c is List && c.isNotEmpty && c.first is List) {
        c = c.first;
      }
      if (c is List && c.length >= 2 && c[0] is num && c[1] is num) {
        x = (c[0] as num).toDouble();
        y = (c[1] as num).toDouble();
      }
    }
    if (x == null || y == null) return null;
    if (y < -90 || y > 90 || x < -180 || x > 180) return null;
    return [y, x];
  }
}
