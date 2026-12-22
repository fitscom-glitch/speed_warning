import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../models.dart';
import 'key_pool.dart';

/// Kết quả một lần hỏi TomTom: giới hạn (null = đoạn đường không có dữ liệu) và vị trí điểm trên đường mà TomTom khớp được.
class LimitHit {
  const LimitHit(this.limit, this.lat, this.lon, [this.street]);
  final String? street; // tên đường (vd. "Saratoga Avenue", "Junipero Serra Freeway (I-280)")
  final SpeedLimit? limit;
  final double? lat;
  final double? lon;
}

/// Kết quả kiểm tra một key TomTom.
class KeyCheck {
  const KeyCheck({required this.ok, required this.keyRejected, required this.message});
  final bool ok; // key dùng được
  final bool keyRejected; // máy chủ từ chối key (sai / chưa bật quyền)
  final String message;
}

/// Giới hạn tốc độ từ TomTom Reverse Geocoding API (`returnSpeedLimit=true`).
/// Phản hồi: addresses[0].address.speedLimit = "55.00MPH" hoặc "50.00KPH".
/// Gói miễn phí: 2.500 yêu cầu/ngày, nên app tự đếm và dừng ở [dailyCap] để chừa biên an toàn.
class TomTomSpeedLimit extends KeyPool {
  static const int dailyCap = 2400;

  final http.Client _client = http.Client();
  final KeyCounters counters = KeyCounters('ttk');

  @override
  String get buildKey => kTomTomKey;

  @override
  bool withinQuota(String k) => counters.today(k) < dailyCap;

  /// Key sẽ dùng cho yêu cầu kế tiếp.
  String get key => pick();

  /// Số lượt đã dùng hôm nay của key đang dùng.
  int get usedToday => counters.today(current);

  int usedTodayOf(String k) => counters.today(k);

  Future<void> load() async {
    try {
      counters.prefs = await SharedPreferences.getInstance();
    } catch (_) {}
  }

  /// Hệ số "giãn nhịp" theo mức đã dùng trong ngày của key đang dùng: dùng càng nhiều thì app hỏi càng thưa,
  /// để hạn mức (2.500/ngày) không cạn giữa buổi. Nhân vào khoảng cách giữa hai lần hỏi.
  double get pace {
    final u = usedToday;
    if (u < 700) return 1.0;
    if (u < 1400) return 1.6;
    if (u < 2000) return 2.5;
    return 4.0;
  }

  /// Kiểm tra một key bằng một lần hỏi thử (không đổi key đang dùng, không ảnh hưởng trạng thái chặn).
  Future<KeyCheck> verify(String k) async {
    counters.add(k);
    final uri = Uri.https('api.tomtom.com', '/search/2/reverseGeocode/37.3382,-121.8863.json', {
      'key': k,
      'returnSpeedLimit': 'true',
      'radius': '50',
    });
    try {
      final res = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        return const KeyCheck(ok: true, keyRejected: false, message: 'Key hợp lệ, TomTom đang hoạt động.');
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        return KeyCheck(
          ok: false,
          keyRejected: true,
          message: 'TomTom từ chối key (HTTP ${res.statusCode}): key sai, chưa kích hoạt hoặc chưa bật Search API.',
        );
      }
      if (res.statusCode == 429) {
        return const KeyCheck(
          ok: true,
          keyRejected: false,
          message: 'Key đúng nhưng đang quá giới hạn yêu cầu (HTTP 429), thử lại sau.',
        );
      }
      return KeyCheck(ok: false, keyRejected: false, message: 'TomTom trả lỗi HTTP ${res.statusCode}.');
    } catch (e) {
      final t = e.toString().replaceAll(RegExp(r'\s+'), ' ');
      return KeyCheck(
        ok: false,
        keyRejected: false,
        message: 'Không kết nối được TomTom (${t.length > 60 ? t.substring(0, 60) : t}).',
      );
    }
  }

  /// limit = null nếu TomTom không có giới hạn cho đoạn đường này; ném lỗi nếu gọi thất bại.
  Future<LimitHit> fetch(double lat, double lon, {double? heading, bool retry = true}) async {
    final k = pick();
    counters.add(k);
    final params = <String, String>{
      'key': k,
      'returnSpeedLimit': 'true',
      'radius': '50',
    };
    if (heading != null) params['heading'] = heading.round().toString();
    final uri = Uri.https('api.tomtom.com', '/search/2/reverseGeocode/$lat,$lon.json', params);

    final res = await _client.get(uri).timeout(const Duration(seconds: 4));

    if (res.statusCode == 429) {
      block(k, const Duration(minutes: 30));
      // còn key khác dùng được thì thử lại ngay bằng key đó
      if (retry && hasOtherUsable(k)) return fetch(lat, lon, heading: heading, retry: false);
      throw Exception('HTTP 429 (quá giới hạn yêu cầu)');
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      block(k, const Duration(hours: 6));
      if (retry && hasOtherUsable(k)) return fetch(lat, lon, heading: heading, retry: false);
      throw Exception('HTTP ${res.statusCode} (key sai hoặc hết hạn mức)');
    }
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');

    final text = utf8.decode(res.bodyBytes, allowMalformed: true).trimLeft();
    if (!text.startsWith('{')) throw Exception('phản hồi không phải JSON');
    final json = jsonDecode(text) as Map;

    final addrs = json['addresses'] as List?;
    if (addrs == null || addrs.isEmpty) return const LimitHit(null, null, null);
    final first = addrs.first as Map;
    final address = first['address'] as Map?;
    double? snapLat, snapLon;
    final pos = first['position']?.toString().split(',');
    if (pos != null && pos.length == 2) {
      snapLat = double.tryParse(pos[0].trim());
      snapLon = double.tryParse(pos[1].trim());
    }
    return LimitHit(_parse(address?['speedLimit']?.toString()), snapLat, snapLon, _street(address));
  }

  static String? _street(Map? a) {
    if (a == null) return null;
    var s = (a['streetName'] ?? a['street'])?.toString().trim();
    if (s != null && s.isEmpty) s = null;
    final rn = a['routeNumbers'];
    if (rn is List && rn.isNotEmpty) {
      final r = rn.first.toString().trim();
      if (r.isNotEmpty && (s == null || !s.contains(r))) s = s == null ? r : '$s ($r)';
    }
    return s;
  }

  /// "55.00MPH" -> 55 mph ; "50.00KPH" -> 50 km/h
  static SpeedLimit? _parse(String? raw) {
    if (raw == null) return null;
    final m = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*(MPH|KPH)', caseSensitive: false).firstMatch(raw);
    if (m == null) return null;
    final v = double.parse(m.group(1)!).round();
    if (v <= 0) return null;
    return SpeedLimit(v, m.group(2)!.toUpperCase() == 'MPH', source: 'TomTom');
  }
}
