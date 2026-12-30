import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../geo.dart';
import '../models.dart';

/// Kết quả tra trong kho: [limit] = null nghĩa là "đã hỏi, đoạn này không có dữ liệu giới hạn".
class StoredLimit {
  const StoredLimit(this.limit, [this.street]);
  final SpeedLimit? limit;
  final String? street;
}

/// Một điểm giới hạn đã lưu trong máy.
class StoredPoint {
  StoredPoint(this.lat, this.lon, this.hb, this.limit, this.at, [this.street]);
  final String? street; // tên đường
  final double lat;
  final double lon;
  final int hb; // hướng chạy theo 8 phần (0 = bắc, 2 = đông...), -1 = không rõ
  final SpeedLimit? limit; // null = đã hỏi, đoạn này không có dữ liệu giới hạn
  final int at; // ms

  DateTime get savedAt => DateTime.fromMillisecondsSinceEpoch(at);

  /// Hướng chạy dạng chữ: "Bắc", "Đông Bắc"...
  String get headingText {
    const names = ['Bắc', 'Đông Bắc', 'Đông', 'Đông Nam', 'Nam', 'Tây Nam', 'Tây', 'Tây Bắc'];
    return hb < 0 ? '' : names[hb % 8];
  }
}

/// Kho giới hạn tốc độ lưu lâu dài trong máy (SharedPreferences), tra theo vị trí + hướng chạy.
/// Mỗi lần hỏi được TomTom / OSM (kể cả hỏi trước phía trước xe) đều được ghi lại, nên lần sau chạy lại
/// đoạn đường này app biết ngay giới hạn mà không cần chờ mạng và không tốn thêm lượt gọi.
/// Có dữ liệu: nhớ 30 ngày; "không có dữ liệu": nhớ 2 ngày. Tối đa [_max] điểm (xoá điểm cũ nhất trước).
class LimitStore {
  static const _key = 'limit_store_v1';
  static const _max = 3000;
  static const _ttlData = Duration(days: 30);
  static const _ttlNone = Duration(days: 2);
  static const _cell = 3000.0; // ô lưới ~37 m

  final Map<String, List<StoredPoint>> _grid = {};
  int _count = 0;
  bool _dirty = false;
  Timer? _timer;

  int get count => _count;

  /// Mọi điểm còn hạn (chưa sắp xếp).
  List<StoredPoint> points() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return [
      for (final l in _grid.values)
        for (final i in l)
          if (!_expired(i, now)) i,
    ];
  }

  void remove(StoredPoint p) {
    final k = _cellKey((p.lat * _cell).floor(), (p.lon * _cell).floor());
    final list = _grid[k];
    if (list == null) return;
    final before = list.length;
    list.removeWhere((i) => identical(i, p));
    _count -= before - list.length;
    if (list.isEmpty) _grid.remove(k);
    _dirty = true;
    _timer ??= Timer(const Duration(seconds: 20), flush);
  }

  Future<void> clear() async {
    _grid.clear();
    _count = 0;
    _dirty = true;
    await flush();
  }

  static int headingBucket(double? heading) =>
      heading == null ? -1 : ((heading / 45).round() % 8 + 8) % 8;

  static String _cellKey(int a, int b) => '$a,$b';

  bool _expired(StoredPoint i, int now) =>
      now - i.at > (i.limit == null ? _ttlNone : _ttlData).inMilliseconds;

  static bool _hbMatch(int a, int b) {
    if (a < 0 || b < 0) return true;
    final d = (a - b).abs();
    return d <= 1 || d >= 7;
  }

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString(_key);
      if (s == null) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      // Các bản trước có thể đã lưu giới hạn OpenStreetMap của một đường khác (song song / cắt ngang) kèm tên đường đúng.
      // Xoá một lần các điểm nguồn OpenStreetMap; chúng sẽ được hỏi lại và lưu lại đúng cách.
      final purgeOsm = p.getBool('limit_store_osm_purged_1') != true;
      for (final e in jsonDecode(s) as List) {
        final l = e as List;
        // [lat, lon, hb, value, mph(0/1), estimated(0/1), nguồn(0 OSM / 1 TomTom / 2 Mapbox), at(ms), none(0/1)]
        final none = (l[8] as num) == 1;
        final item = StoredPoint(
          (l[0] as num).toDouble(),
          (l[1] as num).toDouble(),
          (l[2] as num).toInt(),
          none
              ? null
              : SpeedLimit(
                  (l[3] as num).toInt(),
                  (l[4] as num) == 1,
                  estimated: (l[5] as num) == 1,
                  source: switch ((l[6] as num).toInt()) {
                    1 => 'TomTom',
                    2 => 'Mapbox',
                    _ => 'OpenStreetMap',
                  },
                ),
          (l[7] as num).toInt(),
          l.length > 9 ? l[9] as String? : null,
        );
        if (_expired(item, now)) continue;
        if (purgeOsm && item.limit != null && item.limit!.source == 'OpenStreetMap') continue;
        _add(item);
      }
      if (purgeOsm) {
        await p.setBool('limit_store_osm_purged_1', true);
        _dirty = true;
        _timer ??= Timer(const Duration(seconds: 20), flush);
      }
    } catch (_) {}
  }

  void _add(StoredPoint i) {
    final k = _cellKey((i.lat * _cell).floor(), (i.lon * _cell).floor());
    (_grid[k] ??= []).add(i);
    _count++;
  }

  /// Tra điểm gần nhất trong [radiusM] mét có cùng hướng chạy (±45°). null = chưa có trong kho.
  StoredLimit? lookup(double lat, double lon, double? heading, {double radiusM = 14}) {
    final hb = headingBucket(heading);
    final now = DateTime.now().millisecondsSinceEpoch;
    final ca = (lat * _cell).floor();
    final cb = (lon * _cell).floor();
    StoredPoint? best;
    var bd = radiusM;
    for (var da = -1; da <= 1; da++) {
      for (var db = -1; db <= 1; db++) {
        final list = _grid[_cellKey(ca + da, cb + db)];
        if (list == null) continue;
        for (final i in list) {
          if (!_hbMatch(hb, i.hb) || _expired(i, now)) continue;
          final d = distanceM(lat, lon, i.lat, i.lon);
          if (d <= bd) {
            bd = d;
            best = i;
          }
        }
      }
    }
    return best == null ? null : StoredLimit(best.limit, best.street);
  }

  /// Ghi một kết quả (vị trí nên là điểm trên đường mà nguồn dữ liệu trả về). Thay các điểm cũ cùng hướng trong [purgeM] mét.
  void put(double lat, double lon, double? heading, SpeedLimit? limit,
      {double purgeM = 12, String? street}) {
    final hb = headingBucket(heading);
    final ca = (lat * _cell).floor();
    final cb = (lon * _cell).floor();
    for (var da = -1; da <= 1; da++) {
      for (var db = -1; db <= 1; db++) {
        final k = _cellKey(ca + da, cb + db);
        final list = _grid[k];
        if (list == null) continue;
        final before = list.length;
        list.removeWhere(
          (i) => _hbMatch(hb, i.hb) && distanceM(lat, lon, i.lat, i.lon) < purgeM,
        );
        _count -= before - list.length;
        if (list.isEmpty) _grid.remove(k);
      }
    }
    _add(StoredPoint(lat, lon, hb, limit, DateTime.now().millisecondsSinceEpoch, street));
    if (_count > _max) _trim();
    _dirty = true;
    _timer ??= Timer(const Duration(seconds: 20), flush);
  }

  void _trim() {
    final all = [for (final l in _grid.values) ...l]..sort((a, b) => a.at.compareTo(b.at));
    final drop = all.take(_count - (_max * 9 ~/ 10)).toSet();
    for (final k in _grid.keys.toList()) {
      _grid[k]!.removeWhere(drop.contains);
      if (_grid[k]!.isEmpty) _grid.remove(k);
    }
    _count = _grid.values.fold(0, (s, l) => s + l.length);
  }

  /// Ghi xuống máy (tự gọi sau 20 giây kể từ lần ghi mới nhất; gọi thêm khi đóng app).
  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    if (!_dirty) return;
    _dirty = false;
    try {
      final p = await SharedPreferences.getInstance();
      final rows = <List<Object?>>[
        for (final l in _grid.values)
          for (final i in l)
            [
              i.lat,
              i.lon,
              i.hb,
              i.limit?.value ?? 0,
              (i.limit?.mph ?? false) ? 1 : 0,
              (i.limit?.estimated ?? false) ? 1 : 0,
              switch (i.limit?.source) {
                'TomTom' => 1,
                'Mapbox' => 2,
                _ => 0,
              },
              i.at,
              i.limit == null ? 1 : 0,
              i.street,
            ],
      ];
      await p.setString(_key, jsonEncode(rows));
    } catch (_) {}
  }
}
