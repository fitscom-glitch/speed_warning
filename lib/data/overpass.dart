import 'dart:convert';

import 'package:flutter/foundation.dart' show compute;
import 'package:http/http.dart' as http;

/// Một máy chủ Overpass + trạng thái "tạm nghỉ" khi vừa lỗi (circuit breaker).
class _Endpoint {
  _Endpoint(this.url) : host = Uri.parse(url).host;
  final String url;
  final String host;
  DateTime? downUntil;
  int fails = 0;

  bool get isUp => downUntil == null || DateTime.now().isAfter(downUntil!);

  void markOk() {
    fails = 0;
    downUntil = null;
  }

  /// Lỗi liên tiếp thì nghỉ lâu hơn: 20 s, 40 s, 80 s … tối đa 5 phút (hoặc theo Retry-After).
  void markFailed({Duration? retryAfter}) {
    fails++;
    var secs = 20 * (1 << (fails > 5 ? 4 : fails - 1));
    if (secs > 300) secs = 300;
    final backoff = Duration(seconds: secs);
    final wait = (retryAfter != null && retryAfter > backoff) ? retryAfter : backoff;
    downUntil = DateTime.now().add(wait);
  }
}

final List<_Endpoint> _endpoints = [
  _Endpoint('https://overpass-api.de/api/interpreter'),
  _Endpoint('https://overpass.kumi.systems/api/interpreter'),
  _Endpoint('https://overpass.private.coffee/api/interpreter'),
  _Endpoint('https://overpass.openstreetmap.fr/api/interpreter'),
];

// Dùng chung một client (giữ kết nối, đỡ bắt tay TLS lại mỗi lần).
final http.Client _client = http.Client();

// Truy vấn giống hệt nhau đang chạy thì dùng chung kết quả, không gửi lần hai.
final Map<String, Future<List<dynamic>>> _inflight = {};

String _snip(String s) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > 40 ? '${t.substring(0, 40)}…' : t;
}

Map<String, dynamic> _decode(String s) => jsonDecode(s) as Map<String, dynamic>;

/// Chạy một truy vấn Overpass (OpenStreetMap).
/// - Máy chủ đang "nghỉ" (vừa lỗi) bị bỏ qua, trừ khi tất cả đều đang nghỉ.
/// - Phản hồi không phải JSON (trang HTML báo bận/chặn) hoặc JSON có `remark` lỗi bị coi là thất bại,
///   app chuyển sang máy chủ kế tiếp thay vì văng FormatException.
/// - Nếu tất cả đều lỗi, ném Exception gom lý do của từng máy chủ.
///
/// [maxTries] / [timeout]: số máy chủ thử tối đa và thời gian chờ mỗi máy chủ (truy vấn giới hạn tốc độ dùng
/// giá trị nhỏ để không giữ app chờ quá lâu).
Future<List<dynamic>> overpassElements(
  String query, {
  int maxTries = 4,
  Duration timeout = const Duration(seconds: 6),
}) {
  final running = _inflight[query];
  if (running != null) return running;
  // Lưu ý: callback KHÔNG được trả về giá trị của remove() (chính là Future f), nếu không f sẽ chờ chính nó mãi mãi.
  final f = _run(query, maxTries, timeout).whenComplete(() {
    _inflight.remove(query);
  });
  _inflight[query] = f;
  return f;
}

Future<List<dynamic>> _run(String query, int maxTries, Duration timeout) async {
  final up = _endpoints.where((e) => e.isUp).toList();
  final down = _endpoints.where((e) => !e.isUp).toList()
    ..sort((a, b) => a.downUntil!.compareTo(b.downUntil!));
  final order = [...up, ...down];

  final errors = <String>[];
  var tries = 0;
  for (final ep in order) {
    if (tries >= maxTries) break;
    tries++;
    try {
      final res = await _client
          .post(
            Uri.parse(ep.url),
            headers: {'User-Agent': 'SpeedWarning/1.2 (Flutter app)'},
            body: {'data': query},
          )
          .timeout(timeout);

      if (res.statusCode != 200) {
        final ra = int.tryParse(res.headers['retry-after'] ?? '');
        ep.markFailed(retryAfter: ra == null ? null : Duration(seconds: ra));
        errors.add('${ep.host}: HTTP ${res.statusCode}');
        continue;
      }

      final text = utf8.decode(res.bodyBytes, allowMalformed: true).trimLeft();
      if (!text.startsWith('{')) {
        ep.markFailed();
        errors.add('${ep.host}: không phải JSON (${_snip(text)})');
        continue;
      }

      // JSON lớn (vùng nhiều camera) giải mã ở isolate khác để không giật giao diện
      final json = text.length > 60000 ? await compute(_decode, text) : _decode(text);

      final remark = json['remark']?.toString();
      if (remark != null && remark.toLowerCase().contains('error')) {
        ep.markFailed();
        errors.add('${ep.host}: ${_snip(remark)}');
        continue;
      }

      ep.markOk();
      // máy chủ tốt nhất lên đầu danh sách cho lần sau
      _endpoints.remove(ep);
      _endpoints.insert(0, ep);
      return (json['elements'] as List?) ?? const [];
    } catch (e) {
      ep.markFailed();
      errors.add('${ep.host}: ${_snip(e.toString())}');
    }
  }
  throw Exception(errors.join(' | '));
}


/// Bỏ trạng thái "tạm nghỉ" của mọi máy chủ Overpass và các truy vấn đang chờ (khi người dùng chủ động thử lại).
void overpassReset() {
  for (final e in _endpoints) {
    e.fails = 0;
    e.downUntil = null;
  }
  _inflight.clear();
}


/// Trạng thái từng máy chủ Overpass (để chẩn đoán).
List<String> overpassStatus() {
  final now = DateTime.now();
  return [
    for (final e in _endpoints)
      e.isUp
          ? '${e.host}: hoạt động${e.fails > 0 ? " (lỗi ${e.fails} lần trước đó)" : ""}'
          : '${e.host}: tạm nghỉ còn ${e.downUntil!.difference(now).inSeconds}s (lỗi ${e.fails} lần liên tiếp)',
  ];
}
