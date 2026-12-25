import 'dart:convert';
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../geo.dart';
import '../models.dart';
import 'overpass.dart';

/// Toàn bộ camera tốc độ / đèn đỏ của bang California đã có trên OpenStreetMap, tải một lần về máy để dùng offline.
///
/// Tách riêng với danh sách San José (dữ liệu chính thức + danh sách theo tên đường): khi hai nguồn trùng vị trí
/// (< 40 m) thì San José được ưu tiên. Dữ liệu OSM theo giấy phép ODbL (© OpenStreetMap contributors).
class CaCameras extends ChangeNotifier {
  static const _fileName = 'ca_cameras.json';
  static const _kinds = 'maxspeed|average_speed|traffic_signals';

  // Ranh giới bang theo quan hệ hành chính US-CA; nếu máy chủ không xử lý được thì dùng hộp bao rồi lọc lại
  static const _areaQuery = '[out:json][timeout:150];'
      'area["ISO3166-2"="US-CA"][admin_level=4]->.ca;'
      '(node(area.ca)["highway"="speed_camera"];node(area.ca)["enforcement"~"$_kinds"];);out;';
  static const _boxQuery = '[out:json][timeout:150];'
      '(node["highway"="speed_camera"](32.4,-124.6,42.1,-114.0);'
      'node["enforcement"~"$_kinds"](32.4,-124.6,42.1,-114.0););out;';

  List<Camera> cameras = const [];
  DateTime? updatedAt;
  bool busy = false;
  String? message;

  String get status {
    if (busy) return 'Đang tải camera California…';
    if (cameras.isEmpty) return 'Chưa có dữ liệu camera California offline.';
    final d = updatedAt;
    final when = d == null ? '' : ', tải ngày ${d.day}/${d.month}/${d.year}';
    return '${cameras.length} camera California lưu trong máy$when.';
  }

  Future<File> _file() async {
    final d = await getApplicationSupportDirectory();
    return File('${d.path}/$_fileName');
  }

  Future<void> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final m = jsonDecode(await f.readAsString()) as Map;
      final rows = (m['cams'] as List).cast<List>();
      cameras = [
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
      final at = m['at'];
      if (at is num) updatedAt = DateTime.fromMillisecondsSinceEpoch(at.toInt());
    } catch (_) {
      cameras = const [];
    }
    notifyListeners();
  }

  /// Camera trong bán kính [radiusM] quanh điểm này (đọc từ bộ nhớ, không cần mạng).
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

  /// Tải toàn bộ camera California từ OpenStreetMap (Overpass) và lưu vào máy. Lỗi thì giữ nguyên dữ liệu cũ.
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
      final f = await _file();
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'v': 1,
          'at': now.millisecondsSinceEpoch,
          'cams': [
            for (final c in out) [c.id, c.lat, c.lon, c.kind == CameraKind.redLight ? 1 : 0, c.name],
          ],
        }),
        flush: true,
      );
      await tmp.rename(f.path);
      cameras = out;
      updatedAt = now;
      message = 'Đã tải ${out.length} camera California.';
    } catch (e) {
      message = 'Không tải được: ${e.toString().replaceFirst('Exception: ', '')}. Dữ liệu cũ (nếu có) được giữ nguyên.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}
