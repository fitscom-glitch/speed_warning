import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;

import '../geo.dart';
import '../models.dart';
import 'overpass.dart';
import 'sanjose_cameras.dart';

/// Camera đo tốc độ / đèn đỏ: gộp dữ liệu OSM (online) với danh sách tự thêm
/// trong assets/cameras_ca.json (offline, ví dụ vị trí do các thành phố công bố).
class CameraRepository {
  List<Camera> _local = const [];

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
          ),
      ];
    } catch (_) {
      _local = const [];
    }
  }

  List<Camera> _localNear(double lat, double lon, double radiusM) =>
      _local.where((c) => distanceM(lat, lon, c.lat, c.lon) <= radiusM).toList();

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
        result.add(Camera(
          id: 'osm_${el['id']}',
          lat: (el['lat'] as num).toDouble(),
          lon: (el['lon'] as num).toDouble(),
          kind: enf.contains('traffic_signals') ? CameraKind.redLight : CameraKind.speed,
          name: tags['name']?.toString(),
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
    for (final c in _localNear(lat, lon, radiusM.toDouble())) {
      final dup = result.any((r) => distanceM(r.lat, r.lon, c.lat, c.lon) < 30);
      if (!dup) result.add(c);
    }
    return result;
  }
}
