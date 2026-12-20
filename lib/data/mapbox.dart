import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../geo.dart';
import '../models.dart';
import 'tomtom.dart' show KeyCheck, LimitHit;

/// Giới hạn tốc độ từ Mapbox Map Matching API (`annotations=maxspeed`, profile `mapbox/driving`).
/// API cần ít nhất 2 toạ độ nên app gửi điểm cần hỏi và một điểm cách ~30 m về phía trước; giới hạn đọc từ
/// `tracepoints[0].maxspeed` (hoặc phần tử đầu của `legs[0].annotation.maxspeed`).
/// Gói không gắn thẻ: 10.000 yêu cầu Map Matching mỗi tháng (xem docs.mapbox.com/accounts/guides/signup).
/// App tự đếm theo tháng và dừng ở 95% [monthlyCap]; hạn mức chọn được trong Cài đặt.
class MapboxSpeedLimit {
  final http.Client _client = http.Client();
  SharedPreferences? _p;
  String _day = '';
  String _month = '';
  int usedToday = 0;
  int usedMonth = 0;
  DateTime? _blockedUntil;

  /// Key (access token) người dùng nhập trong app (rỗng = dùng key của bản build nếu có).
  String userKey = '';

  /// Hạn mức yêu cầu mỗi tháng do người dùng chọn (khớp gói Mapbox của họ).
  int monthlyCap = 10000;

  String get key => userKey.isNotEmpty ? userKey : kMapboxKey;

  bool get usingUserKey => userKey.isNotEmpty;

  bool get enabled => key.isNotEmpty;

  int get stopAt => (monthlyCap * 0.95).floor();

  DateTime? get blockedUntil => _blockedUntil;

  void resetBlock() => _blockedUntil = null;

  bool get available =>
      enabled &&
      usedMonth < stopAt &&
      (_blockedUntil == null || DateTime.now().isAfter(_blockedUntil!));

  /// Ngân sách của hôm nay = phần hạn mức còn lại chia đều cho số ngày còn lại của tháng.
  double get _dailyBudget {
    final n = DateTime.now();
    final daysLeft = DateTime(n.year, n.month + 1, 0).day - n.day + 1;
    final left = (stopAt - usedMonth + usedToday).clamp(1, stopAt).toDouble();
    return left / daysLeft;
  }

  /// Hệ số "giãn nhịp": dùng càng nhiều so với ngân sách ngày thì app hỏi càng thưa.
  double get pace {
    _rollDay();
    final r = usedToday / _dailyBudget;
    if (r < 0.3) return 1.0;
    if (r < 0.6) return 1.6;
    if (r < 0.85) return 2.5;
    return 4.0;
  }

  Future<void> load() async {
    try {
      _p = await SharedPreferences.getInstance();
      _rollDay();
    } catch (_) {}
  }

  String _today() {
    final n = DateTime.now();
    return '${n.year}-${n.month}-${n.day}';
  }

  String _thisMonth() {
    final n = DateTime.now();
    return '${n.year}-${n.month}';
  }

  void _rollDay() {
    final p = _p;
    final today = _today();
    if (_day != today) {
      _day = today;
      usedToday = (p != null && p.getString('mb_day') == today) ? (p.getInt('mb_count') ?? 0) : 0;
    }
    final month = _thisMonth();
    if (_month != month) {
      _month = month;
      usedMonth = (p != null && p.getString('mb_month') == month) ? (p.getInt('mb_month_count') ?? 0) : 0;
    }
  }

  void _count() {
    _rollDay();
    usedToday++;
    usedMonth++;
    final p = _p;
    if (p != null) {
      p.setString('mb_day', _day);
      p.setInt('mb_count', usedToday);
      p.setString('mb_month', _month);
      p.setInt('mb_month_count', usedMonth);
    }
  }

  static String _fmt(double v) => v.toStringAsFixed(6);

  /// Điểm cách (lat, lon) [m] mét theo hướng [bearing] độ.
  static List<double> _ahead(double lat, double lon, double bearing, double m) {
    final h = bearing * math.pi / 180.0;
    return [
      lat + m * math.cos(h) / 111320.0,
      lon + m * math.sin(h) / (111320.0 * math.cos(lat * math.pi / 180.0)),
    ];
  }

  Uri _uri(String token, double lat, double lon, double? heading) {
    final b = _ahead(lat, lon, heading ?? 0, 30);
    return Uri.https(
      'api.mapbox.com',
      '/matching/v5/mapbox/driving/${_fmt(lon)},${_fmt(lat)};${_fmt(b[1])},${_fmt(b[0])}.json',
      {
        'access_token': token,
        'annotations': 'maxspeed',
        'overview': 'full',
        'geometries': 'geojson',
        'radiuses': '30;30',
      },
    );
  }

  /// Kiểm tra một key bằng một lần hỏi thử (không đổi key đang dùng, không ảnh hưởng trạng thái chặn).
  Future<KeyCheck> verify(String k) async {
    _count();
    try {
      final res = await _client.get(_uri(k, 37.3382, -121.8863, 90)).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200 || res.statusCode == 422) {
        return const KeyCheck(ok: true, keyRejected: false, message: 'Key hợp lệ, Mapbox đang hoạt động.');
      }
      if (res.statusCode == 401) {
        return const KeyCheck(
          ok: false,
          keyRejected: true,
          message: 'Mapbox từ chối key (HTTP 401): key sai. Hãy dán access token dạng pk.… từ trang Tokens của Mapbox.',
        );
      }
      if (res.statusCode == 403) {
        return const KeyCheck(
          ok: false,
          keyRejected: true,
          message: 'Mapbox từ chối key (HTTP 403): token bị giới hạn URL / thiếu quyền, hoặc tài khoản có vấn đề.',
        );
      }
      if (res.statusCode == 429) {
        return const KeyCheck(
          ok: true,
          keyRejected: false,
          message: 'Key đúng nhưng đang quá giới hạn yêu cầu (HTTP 429), thử lại sau.',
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

  /// limit = null nếu Mapbox không có giới hạn cho đoạn này; ném lỗi nếu gọi thất bại.
  Future<LimitHit> fetch(double lat, double lon, {double? heading}) async {
    _count();
    final res = await _client.get(_uri(key, lat, lon, heading)).timeout(const Duration(seconds: 4));

    if (res.statusCode == 429) {
      _blockedUntil = DateTime.now().add(const Duration(minutes: 5));
      throw Exception('HTTP 429 (quá giới hạn yêu cầu)');
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      _blockedUntil = DateTime.now().add(const Duration(hours: 6));
      throw Exception('HTTP ${res.statusCode} (key sai hoặc bị từ chối)');
    }
    // 422 InvalidInput / 404: không khớp được đường, coi như không có dữ liệu
    if (res.statusCode == 422) return const LimitHit(null, null, null);
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');

    final text = utf8.decode(res.bodyBytes, allowMalformed: true).trimLeft();
    if (!text.startsWith('{')) throw Exception('phản hồi không phải JSON');
    final json = jsonDecode(text) as Map;

    // NoMatch / NoSegment (HTTP 200): không có đường trong bán kính 30 m
    final tps = json['tracepoints'] as List?;
    final tp = (tps != null && tps.isNotEmpty) ? tps.first : null;
    if (tp is! Map) return const LimitHit(null, null, null);

    double? snapLat, snapLon;
    final loc = tp['location'];
    if (loc is List && loc.length == 2) {
      snapLon = (loc[0] as num).toDouble();
      snapLat = (loc[1] as num).toDouble();
    }
    var street = tp['name']?.toString().trim();
    if (street != null && street.isEmpty) street = null;

    var raw = tp['maxspeed'];
    if (raw == null) {
      final ms = json['matchings'];
      if (ms is List && ms.isNotEmpty) {
        final legs = (ms.first as Map)['legs'];
        if (legs is List && legs.isNotEmpty) {
          final an = ((legs.first as Map)['annotation'] as Map?)?['maxspeed'];
          if (an is List && an.isNotEmpty) raw = an.first;
        }
      }
    }
    return LimitHit(_parse(raw, snapLat ?? lat, snapLon ?? lon), snapLat, snapLon, street);
  }

  /// {speed: 48, unit: "km/h"} -> giới hạn; {unknown: true} / {none: true} -> null.
  /// Mapbox thường trả km/h kể cả ở Mỹ (30 mph = 48 km/h); ở Mỹ đổi lại mph (làm tròn bội số 5) cho khớp biển báo.
  static SpeedLimit? _parse(Object? raw, double lat, double lon) {
    if (raw is! Map) return null;
    final s = raw['speed'];
    if (s is! num || s <= 0) return null;
    final isMph = raw['unit']?.toString().toLowerCase() == 'mph';
    if (isMph) return SpeedLimit(s.round(), true, source: 'Mapbox');
    if (inUnitedStates(lat, lon)) {
      final mph = ((s * 0.621371) / 5).round() * 5;
      if (mph > 0) return SpeedLimit(mph, true, source: 'Mapbox');
    }
    return SpeedLimit(s.round(), false, source: 'Mapbox');
  }
}
