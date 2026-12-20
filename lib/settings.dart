import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SpeedUnit { auto, mph, kmh }

/// Giao diện bản đồ: theo chế độ sáng/tối của điện thoại, luôn sáng, luôn tối.
enum MapTheme { auto, light, dark }

/// Cài đặt người dùng, lưu bằng SharedPreferences.
class AppSettings extends ChangeNotifier {
  SpeedUnit unit = SpeedUnit.auto;
  int tolerance = 5; // ngưỡng báo vượt tốc độ (theo đơn vị đang hiển thị)
  bool voice = true;
  bool beep = true;
  bool vibrate = true;
  bool speedAlert = true;
  bool cameraAlert = true;
  bool limitChangeAlert = true;
  bool gpsAlert = true;
  bool english = false; // false: tiếng Việt, true: English
  bool showMap = true;

  /// Hỏi trước giới hạn tốc độ ở 100–300 m phía trước xe (hiện biển mới ngay, nhưng tốn thêm lượt TomTom).
  bool prefetchAhead = true;
  MapTheme mapTheme = MapTheme.dark;
  double volume = 1.0;

  /// Key TomTom do người dùng nhập trong app (ưu tiên hơn key đóng gói sẵn trong bản build).
  String tomtomKey = '';

  /// Token Mapbox (pk....) do người dùng nhập: nguồn giới hạn tốc độ thứ hai, sau TomTom.
  String mapboxToken = '';

  SharedPreferences? _p;

  Future<void> load() async {
    try {
      final p = _p = await SharedPreferences.getInstance();
      final u = p.getInt('unit') ?? 0;
      unit = SpeedUnit.values[(u < 0 || u >= SpeedUnit.values.length) ? 0 : u];
      tolerance = p.getInt('tolerance') ?? tolerance;
      voice = p.getBool('voice') ?? voice;
      beep = p.getBool('beep') ?? beep;
      vibrate = p.getBool('vibrate') ?? vibrate;
      speedAlert = p.getBool('speedAlert') ?? speedAlert;
      cameraAlert = p.getBool('cameraAlert') ?? cameraAlert;
      limitChangeAlert = p.getBool('limitChangeAlert') ?? limitChangeAlert;
      gpsAlert = p.getBool('gpsAlert') ?? gpsAlert;
      english = p.getBool('english') ?? english;
      showMap = p.getBool('showMap') ?? showMap;
      prefetchAhead = p.getBool('prefetchAhead') ?? prefetchAhead;
      final mt = p.getInt('mapTheme') ?? MapTheme.dark.index;
      mapTheme = MapTheme.values[(mt < 0 || mt >= MapTheme.values.length) ? MapTheme.dark.index : mt];
      volume = p.getDouble('volume') ?? volume;
      tomtomKey = (p.getString('tomtomKey') ?? '').trim();
      mapboxToken = (p.getString('mapboxToken') ?? '').trim();
    } catch (_) {
      // dùng giá trị mặc định
    }
  }

  void update(void Function() change) {
    change();
    notifyListeners();
    _save();
  }

  Future<void> _save() async {
    final p = _p;
    if (p == null) return;
    try {
      await p.setInt('unit', unit.index);
      await p.setInt('tolerance', tolerance);
      await p.setBool('voice', voice);
      await p.setBool('beep', beep);
      await p.setBool('vibrate', vibrate);
      await p.setBool('speedAlert', speedAlert);
      await p.setBool('cameraAlert', cameraAlert);
      await p.setBool('limitChangeAlert', limitChangeAlert);
      await p.setBool('gpsAlert', gpsAlert);
      await p.setBool('english', english);
      await p.setBool('showMap', showMap);
      await p.setBool('prefetchAhead', prefetchAhead);
      await p.setInt('mapTheme', mapTheme.index);
      await p.setDouble('volume', volume);
      await p.setString('tomtomKey', tomtomKey);
      await p.setString('mapboxToken', mapboxToken);
    } catch (_) {}
  }
}
