import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../geo.dart';
import '../models.dart';
import 'overpass.dart';

class _Entry {
  _Entry({
    required this.n,
    required this.kind,
    required this.street,
    required this.rel,
    required this.cross,
    this.note,
  });

  final int n;
  final CameraKind kind;
  final String street;
  final String rel; // south_of | north_of | east_of | west_of | near | between | at
  final List<String> cross;
  final String? note;

  String get key => '${kind == CameraKind.redLight ? 'r' : 's'}$n';
}

/// Danh sách 33 vị trí camera tốc độ + 4 camera đèn đỏ của San José (assets/cameras_sanjose_list.json),
/// mô tả bằng tên đường / giao lộ (chưa có toạ độ). App tự đổi ra toạ độ bằng cách tìm điểm giao nhau
/// của hai con đường trong OpenStreetMap (Overpass), lưu kết quả vào máy để chỉ phải làm một lần.
/// Chỉ là phương án dự phòng khi dữ liệu chính thức của thành phố (ArcGIS) không tải được.
/// Độ chính xác ước chừng vài chục đến ~150 m (đủ để báo trước 300–900 m).
class SanJoseList {
  static const _asset = 'assets/cameras_sanjose_list.json';
  static const _prefKey = 'sj_list_v1';
  static const _bbox = '37.12,-122.05,37.47,-121.55';
  static const _offsetM = 100.0; // "south of X" = cách giao lộ X 100 m về phía nam...

  List<_Entry> _entries = const [];
  final Map<String, List<double>> _resolved = {};
  final Set<String> _failed = {}; // định vị thất bại trong lần chạy này, thử lại khi mở app lần sau
  bool _loaded = false;
  bool _busy = false;
  DateTime? _pausedUntil;

  int get total => _entries.length;
  int get resolvedCount => _resolved.length;

  Future<List<Camera>> nearby(double lat, double lon, double radiusM) async {
    await _init();
    final paused = _pausedUntil != null && DateTime.now().isBefore(_pausedUntil!);
    if (!_busy && !paused && _resolved.length + _failed.length < _entries.length) {
      _resolveAll(); // chạy nền, không chờ
    }
    final out = <Camera>[];
    for (final e in _entries) {
      final p = _resolved[e.key];
      if (p == null) continue;
      if (distanceM(lat, lon, p[0], p[1]) > radiusM) continue;
      out.add(Camera(
        id: 'sj_list_${e.key}',
        lat: p[0],
        lon: p[1],
        kind: e.kind,
        name: 'San José • ${_label(e)}',
      ));
    }
    return out;
  }

  Future<void> _init() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await rootBundle.loadString(_asset);
      final list = jsonDecode(raw) as List;
      _entries = [
        for (final m in list)
          _Entry(
            n: (m['n'] as num).toInt(),
            kind: m['kind'] == 'redlight' ? CameraKind.redLight : CameraKind.speed,
            street: m['street'] as String,
            rel: m['rel'] as String,
            cross: [for (final c in (m['cross'] as List)) c as String],
            note: m['note'] as String?,
          ),
      ];
    } catch (_) {}
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString(_prefKey);
      if (s != null) {
        final m = jsonDecode(s) as Map<String, dynamic>;
        m.forEach((k, v) {
          final l = v as List;
          _resolved[k] = [(l[0] as num).toDouble(), (l[1] as num).toDouble()];
        });
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_prefKey, jsonEncode(_resolved));
    } catch (_) {}
  }

  Future<void> _resolveAll() async {
    _busy = true;
    var sinceSave = 0;
    var errors = 0;
    try {
      for (final e in _entries) {
        if (_resolved.containsKey(e.key) || _failed.contains(e.key)) continue;
        try {
          final pt = await _resolve(e);
          errors = 0;
          if (pt != null) {
            _resolved[e.key] = pt;
            sinceSave++;
          } else {
            _failed.add(e.key);
          }
        } catch (_) {
          // lỗi mạng / máy chủ: 3 lần liên tiếp thì tạm nghỉ 10 phút
          errors++;
          if (errors >= 3) {
            _pausedUntil = DateTime.now().add(const Duration(minutes: 10));
            break;
          }
        }
        if (sinceSave >= 5) {
          await _save();
          sinceSave = 0;
        }
        await Future.delayed(const Duration(milliseconds: 1200)); // nhẹ tay với máy chủ công cộng
      }
      await _save();
    } finally {
      _busy = false;
    }
  }

  Future<List<double>?> _resolve(_Entry e) async {
    final sets = <List<List<double>>>[];
    for (final c in e.cross) {
      final pts = await _intersections(e.street, c);
      if (pts.isEmpty) return null;
      sets.add(_clusters(pts));
      await Future.delayed(const Duration(milliseconds: 600));
    }

    if (e.cross.length == 2) {
      // "Between A and B": chọn cặp giao lộ gần nhau nhất rồi lấy điểm giữa
      var best = double.infinity;
      List<double>? mid;
      for (final a in sets[0]) {
        for (final b in sets[1]) {
          final d = distanceM(a[0], a[1], b[0], b[1]);
          if (d < best) {
            best = d;
            mid = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
          }
        }
      }
      if (mid == null || best > 3000) return null;
      return mid;
    }

    // Trùng tên đường nhưng giao nhau ở nhiều nơi xa nhau: không đoán, bỏ qua
    if (sets[0].length != 1) return null;
    return _offset(sets[0].first, e.rel);
  }

  /// Các nút giao của hai con đường (theo tên) trong khu vực San José mở rộng.
  Future<List<List<double>>> _intersections(String a, String b) async {
    final q = '[out:json][timeout:20];'
        'way["highway"]["name"~"${_nameRegex(a)}",i]($_bbox)->.a;'
        'way["highway"]["name"~"${_nameRegex(b)}",i]($_bbox)->.b;'
        'node(w.a)(w.b);out;';
    final els = await overpassElements(q);
    final out = <List<double>>[];
    for (final el in els) {
      if (el is Map && el['lat'] is num && el['lon'] is num) {
        out.add([(el['lat'] as num).toDouble(), (el['lon'] as num).toDouble()]);
      }
    }
    return out;
  }

  /// Gộp các nút giao sát nhau (đường 2 chiều tách đôi, bùng binh...) thành một điểm.
  static List<List<double>> _clusters(List<List<double>> pts) {
    final cl = <List<double>>[]; // [lat, lon, count]
    for (final p in pts) {
      var merged = false;
      for (final c in cl) {
        if (distanceM(c[0], c[1], p[0], p[1]) < 80) {
          c[0] = (c[0] * c[2] + p[0]) / (c[2] + 1);
          c[1] = (c[1] * c[2] + p[1]) / (c[2] + 1);
          c[2] += 1;
          merged = true;
          break;
        }
      }
      if (!merged) cl.add([p[0], p[1], 1]);
    }
    return [for (final c in cl) [c[0], c[1]]];
  }

  static List<double> _offset(List<double> p, String rel) {
    final dLat = _offsetM / 111320.0;
    final dLon = _offsetM / (111320.0 * math.cos(p[0] * math.pi / 180.0));
    switch (rel) {
      case 'south_of':
        return [p[0] - dLat, p[1]];
      case 'north_of':
        return [p[0] + dLat, p[1]];
      case 'east_of':
        return [p[0], p[1] + dLon];
      case 'west_of':
        return [p[0], p[1] - dLon];
      default:
        return [p[0], p[1]]; // near / at
    }
  }

  /// Regex tên đường chấp nhận tiền tố hướng (North/South/East/West), dạng số thứ tự (First = 1st)
  /// và viết tắt (Avenue = Ave ...) như thường gặp trong OSM.
  static String _nameRegex(String s) {
    var words = s.split(' ');
    const dirs = {'North', 'South', 'East', 'West'};
    if (words.length > 1 && dirs.contains(words.first)) words = words.sublist(1);
    const ord = {
      'First': '(First|1st)',
      'Second': '(Second|2nd)',
      'Third': '(Third|3rd)',
      'Fourth': '(Fourth|4th)',
    };
    const suf = {
      'Avenue': '(Avenue|Ave)',
      'Road': '(Road|Rd)',
      'Street': '(Street|St)',
      'Boulevard': '(Boulevard|Blvd)',
      'Drive': '(Drive|Dr)',
      'Lane': '(Lane|Ln)',
      'Court': '(Court|Ct)',
      'Expressway': '(Expressway|Expy)',
    };
    final first = ord[words.first];
    if (first != null) words[0] = first;
    final last = suf[words.last];
    if (words.length > 1 && last != null) words[words.length - 1] = last;
    return '^((North|South|East|West) )?${words.join(' ')}' r'$';
  }

  static String _label(_Entry e) {
    final c = e.cross;
    switch (e.rel) {
      case 'between':
        return '${e.street}, between ${c[0]} and ${c[1]}';
      case 'at':
        final note = e.note == null ? '' : ' (${e.note})';
        return '${e.street} & ${c[0]}$note';
      default:
        return '${e.street}, ${e.rel.replaceAll('_', ' ')} ${c[0]}';
    }
  }
}
