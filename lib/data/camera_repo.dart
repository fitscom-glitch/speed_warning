import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../geo.dart';
import '../models.dart';
import 'ca_cameras.dart';
import 'overpass.dart';
import 'sanjose_cameras.dart';

/// Camera đo tốc độ / đèn đỏ: gộp dữ liệu OSM (online), nguồn chính thức San José, danh sách theo tên đường,
/// camera do người dùng tự thêm và danh sách trong assets/cameras_ca.json (offline).
class CameraRepository {
  static const _userKey = 'user_cams_v1';
  static const _osmKey = 'osm_cams_v1';
  static const _osmMax = 1500;

  List<Camera> _local = const [];
  List<Camera> _user = const [];
  List<Camera> _osmCache = const []; // camera OSM đã từng tải (hiện cả khi không có mạng)

  /// Nguồn chính thức của thành phố San José (chỉ tải khi đang ở khu vực đó).
  final SanJoseCameras sanJose = SanJoseCameras();

  /// Toàn bộ camera California (OSM) tải về máy, tách riêng với danh sách San José.
  final CaCameras ca = CaCameras();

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
    await _loadOsm();
    await ca.load();
    await sanJose.list.ensureLoaded();
    await sanJose.loadCache();
  }

  // ---------------------------------------------------------------- camera OSM đã tải (lưu để dùng offline)

  Future<void> _loadOsm() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString(_osmKey);
      if (s == null) return;
      final rows = (jsonDecode(s) as List).cast<List>();
      _osmCache = [
        for (final e in rows)
          Camera(
            id: e[0] as String,
            lat: (e[1] as num).toDouble(),
            lon: (e[2] as num).toDouble(),
            kind: (e[3] as num) == 1 ? CameraKind.redLight : CameraKind.speed,
            name: e[4] as String?,
            place: e[4] as String?,
          ),
      ];
    } catch (_) {
      _osmCache = const [];
    }
  }

  Future<void> _rememberOsm(List<Camera> fresh) async {
    final known = {for (final c in _osmCache) c.id};
    final add = [for (final c in fresh) if (!known.contains(c.id)) c];
    if (add.isEmpty) return;
    var all = [..._osmCache, ...add];
    if (all.length > _osmMax) all = all.sublist(all.length - _osmMax);
    _osmCache = all;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
        _osmKey,
        jsonEncode([
          for (final c in all) [c.id, c.lat, c.lon, c.kind == CameraKind.redLight ? 1 : 0, c.name],
        ]),
      );
    } catch (_) {}
  }

  /// Camera đã biết quanh điểm này, không cần mạng (trả về ngay): danh sách offline, dữ liệu chính thức đã lưu,
  /// camera OSM đã tải, camera tự thêm và camera đi kèm app.
  List<Camera> offlineNearby(double lat, double lon, {double radiusM = 4000}) {
    final out = <Camera>[...sanJose.offlineNearby(lat, lon, radiusM)];
    for (final c in [..._user, ..._osmCache, ...ca.near(lat, lon, radiusM), ..._local]) {
      if (distanceM(lat, lon, c.lat, c.lon) > radiusM) continue;
      final dup = out.any((o) => o.kind == c.kind && distanceM(o.lat, o.lon, c.lat, c.lon) < 40);
      if (!dup) out.add(c);
    }
    return out;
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
      final osmFresh = <Camera>[];
      for (final el in elements) {
        if (el['type'] != 'node') continue;
        final tags = (el['tags'] as Map?) ?? const {};
        final enf = tags['enforcement']?.toString() ?? '';
        final nm = tags['name']?.toString();
        final cam = Camera(
          id: 'osm_${el['id']}',
          lat: (el['lat'] as num).toDouble(),
          lon: (el['lon'] as num).toDouble(),
          kind: enf.contains('traffic_signals') ? CameraKind.redLight : CameraKind.speed,
          name: nm,
          place: nm,
        );
        result.add(cam);
        osmFresh.add(cam);
      }
      _rememberOsm(osmFresh);
    } catch (_) {
      // Không có mạng: dùng camera OSM đã tải trước đây
      result.addAll(_near(_osmCache, lat, lon, radiusM.toDouble()));
      for (final c in ca.near(lat, lon, radiusM.toDouble())) {
        if (!result.any((r) => r.kind == c.kind && distanceM(r.lat, r.lon, c.lat, c.lon) < 40)) result.add(c);
      }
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
    // Camera California do bạn nhập (camera OSM đã có trong kết quả mạng ở trên): thêm nếu chưa có camera cùng loại gần đó
    for (final c in ca.near(lat, lon, radiusM.toDouble())) {
      if (!CaCameras.isImported(c)) continue;
      if (!result.any((r) => r.kind == c.kind && distanceM(r.lat, r.lon, c.lat, c.lon) < 40)) result.add(c);
    }
    for (final c in _near(_local, lat, lon, radiusM.toDouble())) {
      final dup = result.any((r) => distanceM(r.lat, r.lon, c.lat, c.lon) < 30);
      if (!dup) result.add(c);
    }
    return result;
  }

  /// Mọi camera đã biết toạ độ (không giới hạn bán kính) để đánh dấu trên bản đồ.
  List<Camera> knownCameras() {
    final out = <Camera>[...sanJose.official, ...sanJose.extraFromList()];
    for (final c in [..._user, ..._osmCache, ..._local]) {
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

  List<CameraEntry> listAll(List<Camera> osmNearby, {double? lat, double? lon}) {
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
    // Danh sách theo tên đường (có ghi chú hướng chạy). Dòng đã có bản chính thức thì bỏ (bản chính thức đã mang tên);
    // dòng chưa định vị chỉ hiện khi dữ liệu chính thức thiếu loại đó (vd. camera đèn đỏ).
    for (final e in sanJose.list.entries) {
      final cam = sanJose.list.cameraOf(e);
      if (cam != null &&
          official.any((o) => o.kind == cam.kind && distanceM(o.lat, o.lon, cam.lat, cam.lon) < 300)) {
        continue;
      }
      if (!e.hasCoords && !sanJose.useList(e.kind)) continue;
      out.add(CameraEntry(
        camera: cam,
        kind: e.kind,
        title: e.display,
        subtitle: e.note,
        source: 'Offline',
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
    for (final c in [..._osmCache, ...osmNearby]) {
      if (!c.id.startsWith('osm_') || dup(c)) continue;
      out.add(CameraEntry(camera: c, kind: c.kind, title: _titleOf(c), source: 'OpenStreetMap'));
    }
    // Camera California đã tải về máy: chỉ liệt kê trong 30 km quanh vị trí hiện tại (tối đa 300) để danh sách gọn
    if (lat != null && lon != null) {
      var n = 0;
      for (final c in ca.near(lat, lon, 30000)) {
        if (n >= 300) break;
        if (dup(c)) continue;
        final m = ca.metaOf(c);
        final sub = [
          if (m?.segment != null && m!.segment!.trim().isNotEmpty) m.segment!.trim(),
          if (ca.cityOf(c) != null) ca.cityOf(c)!,
        ].join(' • ');
        out.add(CameraEntry(
          camera: c,
          kind: c.kind,
          title: m?.street ?? _titleOf(c),
          subtitle: sub.isEmpty ? null : sub,
          source: 'California (offline)',
        ));
        n++;
      }
    }
    return out;
  }
}
