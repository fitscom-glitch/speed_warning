import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../geo.dart';
import '../models.dart';
import 'overpass.dart';
import 'sanjose_cameras.dart';

/// Camera đo tốc độ / đèn đỏ: gộp dữ liệu OSM (online), nguồn chính thức San José, danh sách theo tên đường,
/// camera do người dùng tự thêm và danh sách trong assets/cameras_ca.json (offline).
class CameraRepository {
  static const _userKey = 'user_cams_v1';

  List<Camera> _local = const [];
  List<Camera> _user = const [];

  /// Nguồn chính thức của thành phố San José (chỉ tải khi đang ở khu vực đó).
  final SanJoseCameras sanJose = SanJoseCameras();

  Future<void> loadLocal() async {
    try {
      final raw = await rootBundle.loadString('assets/cameras_ca.json');
      final list = jsonDecode(raw) as List;
      _local = [
        for (final e in list)
          Camera(
            id: 'local_${e['lat']}_${e['lon']}',
            lat: (e['lat'] as num).toDouble(),
            lon: (e['lon'] as num).toDouble(),
            kind: e['type'] == 'redlight' ? CameraKind.redLight : CameraKind.speed,
            name: e['name'] as String?,
            place: e['name'] as String?,
          ),
      ];
    } catch (_) {
      _local = const [];
    }
    await _loadUser();
    await sanJose.list.ensureLoaded();
  }

  // ---------------------------------------------------------------- camera tự thêm

  Future<void> _loadUser() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString(_userKey);
      if (s == null) return;
      final list = jsonDecode(s) as List;
      _user = [
        for (final e in list)
          Camera(
            id: e['id'] as String,
            lat: (e['lat'] as num).toDouble(),
            lon: (e['lon'] as num).toDouble(),
            kind: e['type'] == 'redlight' ? CameraKind.redLight : CameraKind.speed,
            name: e['name'] as String?,
            place: e['name'] as String?,
          ),
      ];
    } catch (_) {
      _user = const [];
    }
  }

  Future<void> _saveUser() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
        _userKey,
        jsonEncode([
          for (final c in _user)
            {
              'id': c.id,
              'lat': c.lat,
              'lon': c.lon,
              'type': c.kind == CameraKind.redLight ? 'redlight' : 'speed',
              'name': c.name,
            },
        ]),
      );
    } catch (_) {}
  }

  List<Camera> get userCameras => _user;

  Future<void> addUser(double lat, double lon, CameraKind kind, String name) async {
    final label = name.trim().isEmpty
        ? (kind == CameraKind.redLight ? 'Camera đèn đỏ (tự thêm)' : 'Camera tốc độ (tự thêm)')
        : name.trim();
    _user = [
      ..._user,
      Camera(
        id: 'user_${DateTime.now().millisecondsSinceEpoch}',
        lat: lat,
        lon: lon,
        kind: kind,
        name: label,
        place: label,
      ),
    ];
    await _saveUser();
  }

  Future<void> removeUser(String id) async {
    _user = [for (final c in _user) if (c.id != id) c];
    await _saveUser();
  }

  // ---------------------------------------------------------------- truy vấn

  List<Camera> _near(List<Camera> src, double lat, double lon, double radiusM) =>
      src.where((c) => distanceM(lat, lon, c.lat, c.lon) <= radiusM).toList();

  Future<List<Camera>> fetchNearby(double lat, double lon, {int radiusM = 4000}) async {
    final result = <Camera>[];
    // San José chạy song song với Overpass (Overpass có thể mất vài chục giây khi máy chủ bận)
    final sjFuture = sanJose
        .nearby(lat, lon, radiusM.toDouble())
        .catchError((_) => <Camera>[]);
    try {
      final q = '[out:json][timeout:15];('
          'node(around:$radiusM,$lat,$lon)["highway"="speed_camera"];'
          'node(around:$radiusM,$lat,$lon)["enforcement"~"maxspeed|average_speed|traffic_signals"];'
          ');out;';
      final elements = await overpassElements(q);
      for (final el in elements) {
        if (el['type'] != 'node') continue;
        final tags = (el['tags'] as Map?) ?? const {};
        final enf = tags['enforcement']?.toString() ?? '';
        final nm = tags['name']?.toString();
        result.add(Camera(
          id: 'osm_${el['id']}',
          lat: (el['lat'] as num).toDouble(),
          lon: (el['lon'] as num).toDouble(),
          kind: enf.contains('traffic_signals') ? CameraKind.redLight : CameraKind.speed,
          name: nm,
          place: nm,
        ));
      }
    } catch (_) {
      // Không có mạng: vẫn dùng danh sách local bên dưới
    }
    // Dữ liệu chính thức của thành phố được ưu tiên: thay thế điểm OSM trùng (<40 m)
    try {
      for (final c in await sjFuture) {
        result.removeWhere((r) => distanceM(r.lat, r.lon, c.lat, c.lon) < 40);
        result.add(c);
      }
    } catch (_) {}
    // Camera người dùng tự thêm: ưu tiên cao nhất
    for (final c in _near(_user, lat, lon, radiusM.toDouble())) {
      result.removeWhere((r) => distanceM(r.lat, r.lon, c.lat, c.lon) < 40);
      result.add(c);
    }
    for (final c in _near(_local, lat, lon, radiusM.toDouble())) {
      final dup = result.any((r) => distanceM(r.lat, r.lon, c.lat, c.lon) < 30);
      if (!dup) result.add(c);
    }
    return result;
  }

  /// Mọi camera đã biết toạ độ (không giới hạn bán kính) để đánh dấu trên bản đồ.
  List<Camera> knownCameras() {
    final out = <Camera>[...sanJose.official];
    final listCams = [
      for (final e in sanJose.list.entries)
        if (sanJose.list.cameraOf(e) != null) sanJose.list.cameraOf(e)!,
    ];
    for (final c in [...listCams, ..._user, ..._local]) {
      final dup = out.any((o) => o.kind == c.kind && distanceM(o.lat, o.lon, c.lat, c.lon) < 150);
      if (!dup) out.add(c);
    }
    return out;
  }

  /// Gộp camera ở gần (vừa tải) với mọi camera đã biết, bỏ trùng.
  List<Camera> mergeForMap(List<Camera> nearby) {
    final out = <Camera>[...nearby];
    for (final c in knownCameras()) {
      final dup = out.any((o) => distanceM(o.lat, o.lon, c.lat, c.lon) < 40);
      if (!dup) out.add(c);
    }
    return out;
  }

  // ---------------------------------------------------------------- danh sách cho màn hình "Danh sách camera"

  static String _titleOf(Camera c) {
    final n = c.name;
    if (n != null && n.isNotEmpty) return n.replaceFirst('San José • ', '');
    return c.kind == CameraKind.redLight ? 'Camera đèn đỏ' : 'Camera tốc độ';
  }

  List<CameraEntry> listAll(List<Camera> osmNearby) {
    final out = <CameraEntry>[];
    final official = sanJose.official;
    for (final c in official) {
      out.add(CameraEntry(
        camera: c,
        kind: c.kind,
        title: _titleOf(c),
        subtitle: c.note,
        source: 'Chính thức',
        isNew: sanJose.isNew(c.id),
      ));
    }
    // Dữ liệu chính thức thiếu / chưa tải: hiện cả danh sách theo tên đường (kể cả dòng chưa định vị được)
    final fallbackMode = official.length < 20;
    for (final e in sanJose.list.entries) {
      final cam = sanJose.list.cameraOf(e);
      if (cam != null &&
          official.any((o) => o.kind == cam.kind && distanceM(o.lat, o.lon, cam.lat, cam.lon) < 250)) {
        continue; // đã có bản chính thức
      }
      if (cam == null && !fallbackMode) continue;
      out.add(CameraEntry(
        camera: cam,
        kind: e.kind,
        title: e.display,
        subtitle: e.note,
        source: 'Danh sách',
      ));
    }
    for (final c in _user) {
      out.add(CameraEntry(
        camera: c,
        kind: c.kind,
        title: _titleOf(c),
        source: 'Của bạn',
        userId: c.id,
      ));
    }
    bool dup(Camera c) => out.any((o) {
          final oc = o.camera;
          return oc != null && o.kind == c.kind && distanceM(oc.lat, oc.lon, c.lat, c.lon) < 40;
        });
    for (final c in _local) {
      if (dup(c)) continue;
      out.add(CameraEntry(camera: c, kind: c.kind, title: _titleOf(c), source: 'Trong app'));
    }
    for (final c in osmNearby) {
      if (!c.id.startsWith('osm_') || dup(c)) continue;
      out.add(CameraEntry(camera: c, kind: c.kind, title: _titleOf(c), source: 'OpenStreetMap'));
    }
    return out;
  }
}
