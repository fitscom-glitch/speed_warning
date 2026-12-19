import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../geo.dart';
import '../models.dart';
import 'overpass.dart';

/// Một camera trong danh sách theo tên đường / giao lộ (có thể kèm toạ độ).
class SjEntry {
  SjEntry({
    required this.n,
    required this.kind,
    required this.street,
    required this.rel,
    required this.cross,
    this.note,
    this.district,
    this.title,
    this.place,
    this.lat,
    this.lon,
  });

  final int n;
  final CameraKind kind;
  final String street;
  final String rel; // south_of | north_of | east_of | west_of | near | between | at
  final List<String> cross;
  final String? note; // ghi chú gốc, vd. "South of Country Lane"
  final int? district;
  final String? title; // vd. "Saratoga Ave & Los Felice Dr"
  final String? place; // vd. "Saratoga Avenue & Los Felice Drive"
  final double? lat;
  final double? lon;

  String get _k => kind == CameraKind.redLight ? 'r' : 's';
  String get id => 'sj_list_$_k$n';

  /// Chữ ký nội dung: đổi vị trí trong danh sách thì toạ độ đã định vị cũ tự bị bỏ.
  String get sig => '$_k$n|$street|$rel|${cross.join('+')}';

  bool get hasCoords => lat != null && lon != null;

  SjEntry withN(int newN) => SjEntry(
        n: newN,
        kind: kind,
        street: street,
        rel: rel,
        cross: cross,
        note: note,
        district: district,
        title: title,
        place: place,
        lat: lat,
        lon: lon,
      );

  String get display => (title != null && title!.isNotEmpty) ? title! : label;

  String get label {
    final c = cross;
    if (c.isEmpty) return street;
    switch (rel) {
      case 'between':
        return c.length > 1 ? '$street, between ${c[0]} and ${c[1]}' : '$street, near ${c[0]}';
      case 'at':
        return '$street & ${c[0]}';
      default:
        return '$street, ${rel.replaceAll('_', ' ')} ${c[0]}';
    }
  }

  Map<String, dynamic> toJson() => {
        'n': n,
        'kind': kind == CameraKind.redLight ? 'redlight' : 'speed',
        'street': street,
        'rel': rel,
        'cross': cross,
        if (district != null) 'district': district,
        if (note != null) 'note': note,
        if (title != null) 'title': title,
        if (place != null) 'place': place,
        if (lat != null) 'lat': lat,
        if (lon != null) 'lon': lon,
      };

  factory SjEntry.fromJson(Map<String, dynamic> m, int index) {
    final kindRaw = '${m['kind'] ?? m['type'] ?? ''}'.toLowerCase();
    final cross = <String>[
      for (final c in ((m['cross'] as List?) ?? const [])) c.toString(),
    ];
    final lat = (m['lat'] as num?)?.toDouble();
    final lon = (m['lon'] as num?)?.toDouble();
    final street = (m['street'] ?? '').toString();
    final hasXY = lat != null && lon != null;
    if (!hasXY && (street.isEmpty || cross.isEmpty)) {
      throw const FormatException('thiếu toạ độ hoặc tên đường');
    }
    final n = (m['n'] as num?)?.toInt() ?? index + 1;
    return SjEntry(
      n: n,
      kind: kindRaw.contains('red') ? CameraKind.redLight : CameraKind.speed,
      street: street,
      rel: (m['rel'] ?? 'at').toString(),
      cross: cross,
      note: m['note']?.toString(),
      district: (m['district'] as num?)?.toInt(),
      title: (m['title'] ?? m['name'])?.toString(),
      place: m['place']?.toString(),
      lat: lat,
      lon: lon,
    );
  }
}

/// Danh sách vị trí camera của San José, mô tả bằng tên đường / giao lộ (assets/cameras_sanjose_list.json,
/// lấy từ 2 file CSV của thành phố). App đổi ra toạ độ bằng cách tìm điểm giao nhau của hai con đường trong
/// OpenStreetMap (Overpass), lưu kết quả vào máy để chỉ phải làm một lần.
/// Có thể thay bằng danh sách mới: nhập CSV (cùng định dạng, tuỳ chọn thêm cột Latitude / Longitude) hoặc link CSV.
/// Độ chính xác ước chừng vài chục đến ~150 m (đủ để báo trước 300–900 m).
class SanJoseList {
  static const _asset = 'assets/cameras_sanjose_list.json';
  static const _customKey = 'sj_list_custom_v1';
  static const _resolvedKey = 'sj_list_v2';
  static const _bbox = '37.12,-122.05,37.47,-121.55';
  static const _offsetM = 100.0; // "south of X" = cách giao lộ X 100 m về phía nam...

  List<SjEntry> _entries = const [];
  final Map<String, List<double>> _resolved = {}; // theo SjEntry.sig
  final Set<String> _failed = {}; // định vị thất bại trong lần chạy này
  bool _loaded = false;
  bool _busy = false;
  bool _custom = false;
  DateTime? _pausedUntil;
  Future<void>? _running;

  /// Dòng nào đang thật sự cần toạ độ (dữ liệu chính thức thiếu loại đó)? Được định vị trước.
  bool Function(SjEntry e)? needed;

  /// Gọi mỗi khi có thêm toạ độ mới hoặc danh sách đổi (để cập nhật bản đồ / màn hình danh sách).
  void Function()? onChanged;

  List<SjEntry> get entries => _entries;
  int get total => _entries.length;
  int get resolvedCount => _entries.where((e) => coordOf(e) != null).length;
  bool get busy => _busy;

  /// true: đang dùng danh sách do người dùng nhập, false: danh sách gốc trong app.
  bool get isCustom => _custom;

  List<double>? coordOf(SjEntry e) => e.hasCoords ? [e.lat!, e.lon!] : _resolved[e.sig];

  Camera? cameraOf(SjEntry e) {
    final c = coordOf(e);
    if (c == null) return null;
    return Camera(
      id: e.id,
      lat: c[0],
      lon: c[1],
      kind: e.kind,
      name: 'San José • ${e.display}',
      place: e.place ?? e.display,
      note: e.note,
    );
  }

  /// Dòng danh sách gần nhất (cùng loại) trong vòng [maxM] mét quanh điểm này, dùng để bổ sung tên cho camera chính thức.
  SjEntry? match(CameraKind kind, double lat, double lon, {double maxM = 250}) {
    SjEntry? best;
    var bd = maxM;
    for (final e in _entries) {
      if (e.kind != kind) continue;
      final c = coordOf(e);
      if (c == null) continue;
      final d = distanceM(lat, lon, c[0], c[1]);
      if (d <= bd) {
        bd = d;
        best = e;
      }
    }
    return best;
  }

  Future<List<Camera>> nearby(double lat, double lon, double radiusM) async {
    await ensureLoaded();
    startResolving(); // chạy nền, không chờ
    final out = <Camera>[];
    for (final e in _entries) {
      final c = cameraOf(e);
      if (c == null) continue;
      if (distanceM(lat, lon, c.lat, c.lon) > radiusM) continue;
      out.add(c);
    }
    return out;
  }

  // ---------------------------------------------------------------- nạp / lưu

  List<SjEntry> _fromList(List list) {
    final out = <SjEntry>[];
    for (var i = 0; i < list.length; i++) {
      final m = list[i];
      if (m is! Map) continue;
      try {
        out.add(SjEntry.fromJson(Map<String, dynamic>.from(m), i));
      } catch (_) {}
    }
    return out;
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    SharedPreferences? p;
    try {
      p = await SharedPreferences.getInstance();
    } catch (_) {}
    List<SjEntry>? entries;
    final customRaw = p?.getString(_customKey);
    if (customRaw != null) {
      try {
        entries = _fromList(jsonDecode(customRaw) as List);
        if (entries.isEmpty) entries = null;
      } catch (_) {
        entries = null;
      }
    }
    _custom = entries != null;
    entries ??= await _bundled();
    _entries = entries;
    try {
      final s = p?.getString(_resolvedKey);
      if (s != null) {
        final m = jsonDecode(s) as Map<String, dynamic>;
        m.forEach((k, v) {
          final l = v as List;
          _resolved[k] = [(l[0] as num).toDouble(), (l[1] as num).toDouble()];
        });
      }
    } catch (_) {}
  }

  Future<List<SjEntry>> _bundled() async {
    try {
      final raw = await rootBundle.loadString(_asset);
      return _fromList(jsonDecode(raw) as List);
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveResolved() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_resolvedKey, jsonEncode(_resolved));
    } catch (_) {}
  }

  // ---------------------------------------------------------------- nhập danh sách mới

  /// Thay danh sách hiện tại bằng nội dung CSV (cột Name, Type, District, Location, Notes như file của thành phố;
  /// thêm cột Latitude, Longitude nếu đã biết toạ độ). Trả về số camera đọc được.
  Future<int> importCsv(String text, {bool merge = false}) async {
    await ensureLoaded();
    return _apply(parseCsv(text), merge: merge);
  }

  /// Tải danh sách từ một đường link (CSV, hoặc JSON cùng định dạng với assets/cameras_sanjose_list.json).
  Future<int> importUrl(String url, {bool merge = false}) async {
    await ensureLoaded();
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme) throw const FormatException('đường link không hợp lệ');
    final res = await http
        .get(uri, headers: {'User-Agent': 'SpeedWarning/1.3 (Flutter app)'})
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw FormatException('tải link lỗi HTTP ${res.statusCode}');
    final text = utf8.decode(res.bodyBytes, allowMalformed: true).trimLeft();
    if (text.startsWith('[')) {
      final es = _fromList(jsonDecode(text) as List);
      if (es.isEmpty) throw const FormatException('không có dòng hợp lệ trong JSON');
      return _apply(es, merge: merge);
    }
    return _apply(parseCsv(text), merge: merge);
  }

  /// Gộp [add] vào [base]: camera trùng (cùng loại và cách nhau < 40 m, hoặc cùng vị trí theo tên đường) được thay
  /// bằng bản mới, camera mới được thêm vào với số thứ tự tiếp theo.
  List<SjEntry> _mergeEntries(List<SjEntry> base, List<SjEntry> add) {
    final out = List<SjEntry>.of(base);
    final maxN = {CameraKind.speed: 0, CameraKind.redLight: 0};
    for (final e in out) {
      if (e.n > maxN[e.kind]!) maxN[e.kind] = e.n;
    }
    for (final e in add) {
      final i = out.indexWhere((o) =>
          o.kind == e.kind &&
          ((o.hasCoords && e.hasCoords && distanceM(o.lat!, o.lon!, e.lat!, e.lon!) < 40) || o.sig == e.sig));
      if (i >= 0) {
        out[i] = e.withN(out[i].n);
      } else {
        maxN[e.kind] = maxN[e.kind]! + 1;
        out.add(e.withN(maxN[e.kind]!));
      }
    }
    return out;
  }

  /// [merge] = true: gộp vào danh sách hiện tại; false: thay thế hoàn toàn. Trả về số camera đọc được.
  Future<int> _apply(List<SjEntry> es, {required bool merge}) async {
    if (es.isEmpty) throw const FormatException('không đọc được camera nào');
    _entries = merge ? _mergeEntries(_entries, es) : es;
    _custom = true;
    _failed.clear();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_customKey, jsonEncode([for (final e in _entries) e.toJson()]));
    } catch (_) {}
    onChanged?.call();
    startResolving(retry: true);
    return es.length;
  }

  /// Quay về danh sách gốc đi kèm app.
  Future<void> restoreDefault() async {
    await ensureLoaded();
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_customKey);
    } catch (_) {}
    _entries = await _bundled();
    _custom = false;
    _failed.clear();
    onChanged?.call();
    startResolving(retry: true);
  }

  // ---------------------------------------------------------------- đọc CSV

  static List<List<String>> _csv(String text) {
    final s = text.replaceFirst('\uFEFF', '');
    final rows = <List<String>>[];
    var row = <String>[];
    final f = StringBuffer();
    var q = false;
    void endRow() {
      row.add(f.toString());
      f.clear();
      if (row.any((x) => x.trim().isNotEmpty)) rows.add(row);
      row = <String>[];
    }

    for (var i = 0; i < s.length; i++) {
      final c = s[i];
      if (q) {
        if (c == '"') {
          if (i + 1 < s.length && s[i + 1] == '"') {
            f.write('"');
            i++;
          } else {
            q = false;
          }
        } else {
          f.write(c);
        }
      } else if (c == '"') {
        q = true;
      } else if (c == ',') {
        row.add(f.toString());
        f.clear();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < s.length && s[i + 1] == '\n') i++;
        endRow();
      } else {
        f.write(c);
      }
    }
    endRow();
    return rows;
  }

  static const _suffix = {
    'ave': 'Avenue',
    'st': 'Street',
    'rd': 'Road',
    'blvd': 'Boulevard',
    'dr': 'Drive',
    'ln': 'Lane',
    'ct': 'Court',
    'pl': 'Place',
    'expy': 'Expressway',
    'hwy': 'Highway',
    'pkwy': 'Parkway',
    'cir': 'Circle',
    'ter': 'Terrace',
  };
  static const _dirAbbr = {'n': 'North', 's': 'South', 'e': 'East', 'w': 'West'};

  /// "S 3rd St" -> "South 3rd Street" (viết tắt hướng ở đầu và loại đường ở cuối).
  static String _norm(String s) {
    final w = s.replaceAll('.', '').trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    if (w.isEmpty) return '';
    if (w.length > 1) {
      final d = _dirAbbr[w.first.toLowerCase()];
      if (d != null) w[0] = d;
      final sf = _suffix[w.last.toLowerCase()];
      if (sf != null) w[w.length - 1] = sf;
    }
    return w.join(' ');
  }

  static String _stripDir(String s) {
    final w = s.split(' ');
    if (w.length > 2 && const {'North', 'South', 'East', 'West'}.contains(w.first)) {
      return w.sublist(1).join(' ');
    }
    return s;
  }

  static final _reNorth = RegExp(r'^(north|south|east|west)\s+of\s+(.+?)(?:\s+at\s+.*)?$', caseSensitive: false);
  static final _reBetween = RegExp(r'^between\s+(.+?)\s+and\s+(.+)$', caseSensitive: false);
  static final _reNear = RegExp(r'^near\s+(.+)$', caseSensitive: false);

  /// Đọc file CSV của thành phố: Name, Type, District, Location, Notes (+ tuỳ chọn Latitude, Longitude).
  static List<SjEntry> parseCsv(String text) {
    final rows = _csv(text);
    if (rows.length < 2) throw const FormatException('file trống hoặc thiếu dòng dữ liệu');
    final head = [for (final h in rows.first) h.trim().toLowerCase()];
    int col(List<String> names) {
      for (final n in names) {
        final i = head.indexOf(n);
        if (i >= 0) return i;
      }
      return -1;
    }

    final cName = col(['name', 'tên']);
    final cType = col(['type', 'loại']);
    final cDist = col(['district']);
    final cLoc = col(['location', 'address']);
    final cNotes = col(['notes', 'note']);
    final cLat = col(['latitude', 'lat']);
    final cLon = col(['longitude', 'lon', 'lng']);
    final hasXY = cLat >= 0 && cLon >= 0;
    if (cLoc < 0 && !hasXY) {
      throw const FormatException('thiếu cột Location (hoặc Latitude / Longitude)');
    }
    String g(List<String> r, int c) => (c >= 0 && c < r.length) ? r[c].trim() : '';

    final out = <SjEntry>[];
    final counters = {CameraKind.speed: 0, CameraKind.redLight: 0};
    for (final r in rows.skip(1)) {
      final name = g(r, cName);
      final type = g(r, cType).toLowerCase();
      final loc = g(r, cLoc);
      final notes = g(r, cNotes);
      final kind = (type.contains('red') || name.toLowerCase().contains('red-light'))
          ? CameraKind.redLight
          : CameraKind.speed;
      counters[kind] = counters[kind]! + 1;
      final nm = RegExp(r'#\s*(\d+)').firstMatch(name);
      final n = nm != null ? int.parse(nm.group(1)!) : counters[kind]!;

      double? lat, lon;
      if (hasXY) {
        lat = double.tryParse(g(r, cLat));
        lon = double.tryParse(g(r, cLon));
        if (lat == null || lon == null) lat = lon = null;
      }

      final locc = loc.split(RegExp(r',\s*San Jos[eé]'))[0].trim();
      final parts = locc
          .split(RegExp(r'\s*[&/]\s*'))
          .map((x) => x.trim())
          .where((x) => x.isNotEmpty)
          .toList();
      final street = parts.isEmpty ? '' : _stripDir(_norm(parts[0].replaceFirst(RegExp(r'^\d+\s+'), '')));
      final second = parts.length > 1 ? _norm(parts[1]) : '';

      var rel = 'at';
      var cross = <String>[];
      // "South of Country Lane (35 mph)" -> bỏ phần "(35 mph)" khi phân tích vị trí
      final core = notes.replaceFirst(RegExp(r'\s*\(\s*\d+\s*mph\s*\)\s*$', caseSensitive: false), '');
      final mNorth = _reNorth.firstMatch(core);
      final mBetween = _reBetween.firstMatch(core);
      final mNear = _reNear.firstMatch(core);
      if (mNorth != null) {
        rel = '${mNorth.group(1)!.toLowerCase()}_of';
        cross = [_norm(mNorth.group(2)!)];
      } else if (mBetween != null) {
        rel = 'between';
        cross = [_norm(mBetween.group(1)!), _norm(mBetween.group(2)!)];
      } else if (mNear != null) {
        rel = 'near';
        cross = [_norm(mNear.group(1)!)];
      } else if (second.isNotEmpty) {
        cross = [second];
      }
      if (lat == null && (street.isEmpty || cross.isEmpty)) continue; // không đủ thông tin để định vị

      final title = name.contains(':') ? name.split(':').skip(1).join(':').trim() : name;
      final dm = RegExp(r'(\d+)').firstMatch(g(r, cDist));
      out.add(SjEntry(
        n: n,
        kind: kind,
        street: street,
        rel: rel,
        cross: cross,
        note: notes.isEmpty ? null : notes,
        district: dm == null ? null : int.parse(dm.group(1)!),
        title: title.isEmpty ? null : title,
        place: locc.contains('&') ? locc : (title.isEmpty ? (locc.isEmpty ? null : locc) : title),
        lat: lat,
        lon: lon,
      ));
    }
    if (out.isEmpty) throw const FormatException('không dòng nào đủ thông tin vị trí');
    return out;
  }

  // ---------------------------------------------------------------- định vị theo tên đường

  bool get _pending => _entries.any((e) => coordOf(e) == null && !_failed.contains(e.sig));

  /// Bắt đầu định vị nền các dòng còn thiếu toạ độ ([retry]: thử lại cả những dòng từng thất bại).
  void startResolving({bool retry = false}) {
    if (retry) {
      _failed.clear();
      _pausedUntil = null;
    }
    if (_busy) return;
    final paused = _pausedUntil != null && DateTime.now().isBefore(_pausedUntil!);
    if (paused || !_pending) return;
    _running = _resolveAll();
  }

  /// Chờ lượt định vị đang chạy (nếu có) xong.
  Future<void> waitResolving() async {
    final r = _running;
    if (r != null) await r;
  }

  Future<void> _resolveAll() async {
    _busy = true;
    var sinceSave = 0;
    var errors = 0;
    try {
      final todo = List<SjEntry>.of(_entries);
      int rank(SjEntry e) => ((needed?.call(e) ?? true) ? 0 : 2) + (e.kind == CameraKind.redLight ? 0 : 1);
      todo.sort((a, b) => rank(a).compareTo(rank(b)));
      for (final e in todo) {
        if (coordOf(e) != null || _failed.contains(e.sig)) continue;
        try {
          final pt = await _resolve(e);
          errors = 0;
          if (pt != null) {
            _resolved[e.sig] = pt;
            sinceSave++;
            onChanged?.call();
          } else {
            _failed.add(e.sig);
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
          await _saveResolved();
          sinceSave = 0;
        }
        await Future.delayed(const Duration(milliseconds: 1200)); // nhẹ tay với máy chủ công cộng
      }
      await _saveResolved();
    } finally {
      _busy = false;
      onChanged?.call();
    }
  }

  Future<List<double>?> _resolve(SjEntry e) async {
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

  /// Regex tên đường chấp nhận tiền tố hướng (North/South/East/West), số thứ tự (First = 1st, 3rd = Third)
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
      'Fifth': '(Fifth|5th)',
      'Sixth': '(Sixth|6th)',
      'Seventh': '(Seventh|7th)',
      'Eighth': '(Eighth|8th)',
      'Ninth': '(Ninth|9th)',
      'Tenth': '(Tenth|10th)',
      '1st': '(First|1st)',
      '2nd': '(Second|2nd)',
      '3rd': '(Third|3rd)',
      '4th': '(Fourth|4th)',
      '5th': '(Fifth|5th)',
      '6th': '(Sixth|6th)',
      '7th': '(Seventh|7th)',
      '8th': '(Eighth|8th)',
      '9th': '(Ninth|9th)',
      '10th': '(Tenth|10th)',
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
}
