import 'dart:convert';
import 'package:http/http.dart' as http;

const _endpoints = [
  'https://overpass-api.de/api/interpreter',
  'https://overpass.kumi.systems/api/interpreter',
  'https://overpass.private.coffee/api/interpreter',
];

/// Chạy một truy vấn Overpass (OpenStreetMap), thử lần lượt các máy chủ.
Future<List<dynamic>> overpassElements(String query) async {
  Object? lastError;
  for (final ep in _endpoints) {
    try {
      final res = await http
          .post(
            Uri.parse(ep),
            headers: {'User-Agent': 'SpeedWarningCA/1.0'},
            body: {'data': query},
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
        return (json['elements'] as List?) ?? const [];
      }
      lastError = 'HTTP ${res.statusCode}';
    } catch (e) {
      lastError = e;
    }
  }
  throw Exception('Overpass lỗi: $lastError');
}
