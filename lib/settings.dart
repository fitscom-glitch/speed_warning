import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SpeedUnit { auto, mph, kmh }

/// Giao diện bản đồ: theo chế độ sáng/tối của điện thoại, luôn sáng, luôn tối.
enum MapTheme { auto, light, dark }

/// Nguồn giới hạn tốc độ được hỏi trước (nguồn còn lại là dự phòng, cuối cùng là OpenStreetMap).
enum LimitSource { tomtom, mapbox }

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

  /// Danh sách key TomTom do người dùng nhập trong app (ưu tiên hơn key đóng gói sẵn trong bản build).
  List<String> tomtomKeys = [];
  int tomtomActive = 0; // vị trí key đang chọn trong danh sách
  bool tomtomAuto = true; // tự chuyển key khác khi key đang dùng hết lượt / bị lỗi

  /// Danh sách key (access token) Mapbox do người dùng nhập trong app.
  List<String> mapboxKeys = [];
  int mapboxActive = 0;
  bool mapboxAuto = true;

  /// Hạn mức yêu cầu Mapbox mỗi tháng (app tự dừng ở 95%).
  int mapboxMonthlyCap = 10000;

  /// Nguồn ưu tiên khi có key của cả TomTom và Mapbox.
  LimitSource limitSource = LimitSource.tomtom;

  /// Dùng gói offline khi mất mạng (và làm dự phòng trước khi hỏi OpenStreetMap qua mạng).
  bool useOffline = true;

  /// Luôn tra gói offline trước (chỉ nhận giá trị có ghi trên đường, không nhận ước tính); tiết kiệm lượt TomTom / Mapbox
  /// nhưng dữ liệu OpenStreetMap có thể kém chính xác hơn.
  bool offlineFirst = false;

  /// Cửa sổ nổi (hiển thị trên ứng dụng khác) khi chuyển sang app khác, vd. Google Maps.
  bool floatingOverlay = false;
  int overlayWidth = 0; // bề rộng cửa sổ nổi (px) do người dùng kéo góc; 0 = mặc định theo màn hình

  /// Tự vào màn AOD sau chừng này phút không chạm màn hình (0 = tắt).
  int aodAutoMinutes = 0;

  /// AOD / HUD phản chiếu lên kính lái: lật ngang (gương) và / hoặc lật dọc; chữ sáng rõ để phản chiếu đủ nét.
  bool aodFlipH = false;
  bool aodFlipV = false;
  bool aodHud = false;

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
      tomtomKeys = _loadKeys(p, 'tomtomKeys', 'tomtomKey');
      tomtomActive = p.getInt('tomtomActive') ?? 0;
      tomtomAuto = p.getBool('tomtomAuto') ?? true;
      mapboxKeys = _loadKeys(p, 'mapboxKeys', 'mapboxKey');
      mapboxActive = p.getInt('mapboxActive') ?? 0;
      mapboxAuto = p.getBool('mapboxAuto') ?? true;
      mapboxMonthlyCap = p.getInt('mapboxMonthlyCap') ?? mapboxMonthlyCap;
      final ls = p.getInt('limitSource') ?? 0;
      limitSource = LimitSource.values[(ls < 0 || ls >= LimitSource.values.length) ? 0 : ls];
      useOffline = p.getBool('useOffline') ?? useOffline;
      offlineFirst = p.getBool('offlineFirst') ?? offlineFirst;
      floatingOverlay = p.getBool('floatingOverlay') ?? floatingOverlay;
      overlayWidth = p.getInt('overlayWidth') ?? overlayWidth;
      aodAutoMinutes = p.getInt('aodAutoMinutes') ?? aodAutoMinutes;
      aodFlipH = p.getBool('aodFlipH') ?? aodFlipH;
      aodFlipV = p.getBool('aodFlipV') ?? aodFlipV;
      aodHud = p.getBool('aodHud') ?? aodHud;
    } catch (_) {
      // dùng giá trị mặc định
    }
  }

  /// Đọc danh sách key; nếu chưa có danh sách thì chuyển key đơn của phiên bản cũ (nếu có) thành danh sách một key.
  static List<String> _loadKeys(SharedPreferences p, String listKey, String oldKey) {
    final l = p.getStringList(listKey);
    if (l != null) {
      return [
        for (final k in l)
          if (k.trim().isNotEmpty) k.trim(),
      ];
    }
    final old = (p.getString(oldKey) ?? '').trim();
    return old.isEmpty ? <String>[] : <String>[old];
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
      await p.setStringList('tomtomKeys', tomtomKeys);
      await p.setInt('tomtomActive', tomtomActive);
      await p.setBool('tomtomAuto', tomtomAuto);
      await p.setStringList('mapboxKeys', mapboxKeys);
      await p.setInt('mapboxActive', mapboxActive);
      await p.setBool('mapboxAuto', mapboxAuto);
      await p.setInt('mapboxMonthlyCap', mapboxMonthlyCap);
      await p.setInt('limitSource', limitSource.index);
      await p.setBool('useOffline', useOffline);
      await p.setBool('offlineFirst', offlineFirst);
      await p.setBool('floatingOverlay', floatingOverlay);
      await p.setInt('overlayWidth', overlayWidth);
      await p.setInt('aodAutoMinutes', aodAutoMinutes);
      await p.setBool('aodFlipH', aodFlipH);
      await p.setBool('aodFlipV', aodFlipV);
      await p.setBool('aodHud', aodHud);
    } catch (_) {}
  }
}
