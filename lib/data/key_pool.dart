import 'package:shared_preferences/shared_preferences.dart';

/// Đếm lượt dùng theo TỪNG key (theo ngày và theo tháng), lưu trong SharedPreferences
/// để mỗi key có hạn mức riêng và không mất số đếm khi mở lại app.
class KeyCounters {
  KeyCounters(this.prefix);

  final String prefix;
  SharedPreferences? _prefs;

  SharedPreferences? get prefs => _prefs;

  /// Gán kho lưu (sau khi nạp xong) thì bỏ các số đếm đã nhớ tạm để đọc lại từ kho.
  set prefs(SharedPreferences? p) {
    _prefs = p;
    _d.clear();
    _m.clear();
  }

  String _day = '';
  String _month = '';
  final Map<String, int> _d = {};
  final Map<String, int> _m = {};

  /// Mã băm ngắn của key (để làm tên khoá lưu, không lưu key thô ở đây).
  static String _id(String k) {
    var h = 0x811c9dc5;
    for (final c in k.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h.toRadixString(36);
  }

  void _roll() {
    final n = DateTime.now();
    final day = '${n.year}-${n.month}-${n.day}';
    final month = '${n.year}-${n.month}';
    if (day != _day) {
      _day = day;
      _d.clear();
    }
    if (month != _month) {
      _month = month;
      _m.clear();
    }
  }

  // Giá trị lưu: "<ngày>|<số lượt hôm nay>|<tháng>|<số lượt tháng này>"
  List<String>? _read(String k) {
    final s = _prefs?.getString('${prefix}_${_id(k)}');
    if (s == null) return null;
    final p = s.split('|');
    return p.length == 4 ? p : null;
  }

  int today(String k) {
    _roll();
    return _d.putIfAbsent(k, () {
      final p = _read(k);
      return (p != null && p[0] == _day) ? (int.tryParse(p[1]) ?? 0) : 0;
    });
  }

  int month(String k) {
    _roll();
    return _m.putIfAbsent(k, () {
      final p = _read(k);
      return (p != null && p[2] == _month) ? (int.tryParse(p[3]) ?? 0) : 0;
    });
  }

  void add(String k) {
    final t = today(k) + 1;
    final m = month(k) + 1;
    _d[k] = t;
    _m[k] = m;
    _prefs?.setString('${prefix}_${_id(k)}', '$_day|$t|$_month|$m');
  }
}

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Danh sách key của một nguồn dữ liệu (TomTom / Mapbox): key đang chọn, tự chuyển key khi hết lượt hoặc lỗi,
/// trạng thái chặn riêng cho từng key. Nếu người dùng chưa nhập key nào thì dùng key đóng gói sẵn trong bản build (nếu có).
abstract class KeyPool {
  List<String> keys = const [];
  int activeIndex = 0;
  bool autoSwitch = true;
  final Map<String, DateTime> _blocked = {};

  /// Key hiệu lực của lần chọn gần nhất (có thể khác key người dùng chọn nếu đã tự chuyển).
  String effective = '';

  String get buildKey;

  /// Key này còn trong hạn mức hay không.
  bool withinQuota(String k);

  List<String> get all => keys.isNotEmpty ? keys : (buildKey.isNotEmpty ? <String>[buildKey] : const <String>[]);

  bool get enabled => all.isNotEmpty;

  bool get usingUserKey => keys.isNotEmpty;

  int get _idx {
    final n = all.length;
    if (n == 0 || activeIndex < 0) return 0;
    return activeIndex >= n ? n - 1 : activeIndex;
  }

  bool isBlocked(String k) {
    final t = _blocked[k];
    return t != null && DateTime.now().isBefore(t);
  }

  DateTime? blockedUntilOf(String k) {
    final t = _blocked[k];
    return (t != null && DateTime.now().isBefore(t)) ? t : null;
  }

  bool usable(String k) => withinQuota(k) && !isBlocked(k);

  void block(String k, Duration d) => _blocked[k] = DateTime.now().add(d);

  /// Bỏ chặn tạm thời (sau lỗi 429 / 401) để người dùng thử lại thủ công. Không vượt được hạn mức.
  void resetBlock() => _blocked.clear();

  /// Còn key nào khác dùng được để thử lại ngay khi key [k] vừa lỗi không.
  bool hasOtherUsable(String k) => autoSwitch && all.any((x) => x != k && usable(x));

  /// Key sẽ dùng cho yêu cầu kế tiếp: key đang chọn, hoặc (nếu bật tự chuyển) key kế tiếp còn dùng được.
  String pick() {
    final a = all;
    if (a.isEmpty) return '';
    final i = _idx;
    var k = a[i];
    if (!usable(k) && autoSwitch) {
      for (var d = 1; d < a.length; d++) {
        final c = a[(i + d) % a.length];
        if (usable(c)) {
          k = c;
          break;
        }
      }
    }
    effective = k;
    return k;
  }

  String get current => pick();

  bool get available {
    final a = all;
    if (a.isEmpty) return false;
    if (autoSwitch) return a.any(usable);
    return usable(a[_idx]);
  }

  DateTime? get blockedUntil => blockedUntilOf(pick());

  /// Cập nhật danh sách key từ cài đặt. Trả về true nếu có gì thay đổi.
  bool setKeys(List<String> ks, int active, bool auto) {
    final listChanged = !_sameList(ks, keys);
    final changed = listChanged || active != activeIndex || auto != autoSwitch;
    keys = List<String>.of(ks);
    activeIndex = active;
    autoSwitch = auto;
    if (listChanged) resetBlock(); // danh sách đổi: bỏ chặn do lỗi của key cũ
    return changed;
  }
}
