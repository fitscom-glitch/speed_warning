import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import 'tomtom.dart' show KeyCheck;

/// Giới hạn tốc độ từ Mapbox Map Matching API (`annotations=maxspeed`, hiện đang BETA).
/// Gửi 2 điểm sát nhau (vị trí + điểm cách ~12 m theo hướng chạy), Mapbox khớp vào đường và trả `maxspeed`
/// cho từng đoạn: {speed, unit: "mph" | "km/h"}, hoặc {unknown: true} / {none: true}.
/// Gói miễn phí: 100.000 yêu cầu/tháng, nên app tự đếm và dừng ở [monthlyCap].
/// Token (dạng pk....) do người dùng nhập trong Cài đặt, không nằm trong mã nguồn.
class MapboxSpeedLimit {
  static const int monthlyCap = 95000;

  final http.Client _client = http.Client();
  SharedPreferences? _p;
  String _month = '';
  int usedMonth = 0;
  DateTime? _blockedUntil;

  /// Token người dùng nhập (rỗng = không dùng Mapbox).
  String token = '';

  DateTime? get blockedUntil => _blockedUntil;

  bool get enabled => token.isNotEmpty;

  bool get available =>
      enabled &&
      usedMonth < monthlyCap &&
      (_blockedUntil == null || DateTime.now().isAfter(_blockedUntil!));

  void resetBlock() => _blockedUntil = null;

  Future<void> load() async {
    try {
      _p = await SharedPreferences.getInstance();
      _rollMonth();
    } catch (_) {}
  }

  String _thisMonth() {
    final n = DateTime.now();
    return '${n.year}-${n.month}';
  }

  void _rollMonth() {
    final m = _thisMonth();
    if (_month == m) return;
    _month = m;
    final p = _p;
    usedMonth = (p != null && p.getString('mb_month') == m) ? (p.getInt('mb_count') ?? 0) : 0;
  }

  void _count() {
    _rollMonth();
    usedMonth++;
    final p = _p;
    if (p != null) {
      p.setString('mb_month', _month);
      p.setInt('mb_count', usedMonth);
    }
  }

  /// Điểm cách (lat, lon) [meters] mét theo hướng [bearing] độ.
  static List<double> _ahead(double lat, double lon, double bearing, double meters) {
    final h = bearing * math.pi / 180.0;
    return [
      lat + meters * math.cos(h) / 111320.0,
      lon + meters * math.sin(h) / (111320.0 * math.cos(lat * math.pi / 180.0)),
    ];
  }

  Uri _uri(String tok, double lat, double lon, double? heading) {
    final b = _ahead(lat, lon, heading ?? 0, 12);
    final coords = '$lon,$lat;${b[1]},${b[0]}';
    return Uri.https('api.mapbox.com', '/matching/v5/mapbox/driving/$coords', {
      'access_token': tok,
      'annotations': 'maxspeed',
      'overview': 'full', // bắt buộc khi dùng annotations
      'geometries': 'geojson',
      'radiuses': '30;30',
    });
  }

  /// Kiểm tra token bằng một lần hỏi thử (không ảnh hưởng trạng thái chặn).
  Future<KeyCheck> verify(String tok) async {
    _count();
    try {
      final res = await _client.get(_uri(tok, 37.3382, -121.8863, 0)).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        return const KeyCheck(ok: true, keyRejected: false, message: 'Token hợp lệ, Mapbox đang hoạt động.');
      }
      if (res.statusCode == 401) {
        return const KeyCheck(
          ok: false,
          keyRejected: true,
          message: 'Mapbox từ chối token (HTTP 401): token sai hoặc đã bị thu hồi.',
        );
      }
      if (res.statusCode == 403) {
        return const KeyCheck(
          ok: false,
          keyRejected: true,
          message: 'Token không có quyền (HTTP 403): kiểm tra scope hoặc giới hạn URL của token.',
        );
      }
      if (res.statusCode == 429) {
        return const KeyCheck(
          ok: true,
          keyRejected: false,
          message: 'Token đúng nhưng đang quá giới hạn yêu cầu (HTTP 429), thử lại sau.',
        );
      }
      return KeyCheck(ok: false, keyRejected: false, message: 'Mapbox trả lỗi HTTP ${res.statusCode}.');
    } catch (e) {
      final t = e.toString().replaceAll(RegExp(r'\s+'), ' ');
      return KeyCheck(
        ok: false,
        keyRejected: false,
        message: 'Không kết nối được Mapbox (${t.length > 60 ? t.substring(0, 60) : t}).',
      );
    }
  }

  /// Trả về null nếu Mapbox không có giới hạn cho đoạn này; ném lỗi nếu gọi thất bại.
  Future<SpeedLimit?> fetch(double lat, double lon, {double? heading}) async {
    _count();
    final res = await _client.get(_uri(token, lat, lon, heading)).timeout(const Duration(seconds: 8));

    if (res.statusCode == 429) {
      _blockedUntil = DateTime.now().add(const Duration(minutes: 30));
      throw Exception('HTTP 429 (quá giới hạn yêu cầu)');
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      _blockedUntil = DateTime.now().add(const Duration(hours: 6));
      throw Exception('HTTP ${res.statusCode} (token sai hoặc không có quyền)');
    }
    // 422 / NoMatch / NoSegment: không khớp được vào đường nào = không có dữ liệu, không phải lỗi
    if (res.statusCode == 422) return null;
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');

    final text = utf8.decode(res.bodyBytes, allowMalformed: true).trimLeft();
    if (!text.startsWith('{')) throw Exception('phản hồi không phải JSON');
    final json = jsonDecode(text) as Map;
    if (json['code'] != 'Ok') return null;
    return _parse(json);
  }

  /// Lấy giới hạn xuất hiện nhiều nhất trong các đoạn của đường khớp được.
  static SpeedLimit? _parse(Map json) {
    final counts = <String, int>{};
    final samples = <String, SpeedLimit>{};
    final matchings = json['matchings'] as List? ?? const [];
    for (final m in matchings) {
      if (m is! Map) continue;
      for (final leg in (m['legs'] as List? ?? const [])) {
        if (leg is! Map) continue;
        final ann = (leg['annotation'] ?? leg['annotations']) as Map?;
        final list = ann?['maxspeed'] as List?;
        if (list == null) continue;
        for (final e in list) {
          if (e is! Map) continue;
          final sp = e['speed'];
          if (sp is! num || sp <= 0) continue; // unknown / none
          final unit = (e['unit'] ?? 'km/h').toString().toLowerCase();
          final l = SpeedLimit(sp.round(), unit == 'mph', source: 'Mapbox');
          counts[l.key] = (counts[l.key] ?? 0) + 1;
          samples[l.key] = l;
        }
      }
    }
    if (counts.isEmpty) return null;
    String best = counts.keys.first;
    counts.forEach((k, v) {
      if (v > counts[best]!) best = k;
    });
    return samples[best];
  }
}
