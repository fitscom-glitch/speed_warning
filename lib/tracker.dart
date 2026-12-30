import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import 'alert_manager.dart';
import 'data/camera_repo.dart';
import 'data/sanjose_cameras.dart';
import 'config.dart';
import 'data/overpass.dart' show overpassReset, overpassStatus;
import 'data/tomtom.dart' show TomTomSpeedLimit;
import 'data/speed_limit_repo.dart';
import 'geo.dart';
import 'models.dart';
import 'settings.dart';
import 'units.dart';

enum LimitLookup { idle, loading, ok, none, error }

/// Gom GPS + tốc độ tối đa + camera + hành trình + cảnh báo; UI chỉ lắng nghe đối tượng này.
class Tracker extends ChangeNotifier {
  Tracker(this.settings) {
    alerts = AlertManager(settings);
    _english = settings.english;
    settings.addListener(_onSettings);
    _syncKeys();
  }

  final AppSettings settings;
  late final AlertManager alerts;
  final limitRepo = SpeedLimitRepository();
  final camRepo = CameraRepository();

  // --- Trạng thái GPS
  bool hasFix = false;
  bool gpsLost = false;
  bool inUs = false;
  bool permissionForever = false;
  String? error;
  Position? pos;
  int posSeq = 0;
  double speedMps = 0;
  double heading = 0;
  double? accuracyM;

  // --- Dữ liệu đường / camera
  SpeedLimit? limit;
  LimitLookup limitLookup = LimitLookup.idle;
  String? limitError;
  NearbyCamera? nextCamera;
  List<Camera> cameras = const []; // camera trong bán kính 4 km (dùng để cảnh báo)
  List<Camera> mapCameras = const []; // mọi camera đã biết (đánh dấu trên bản đồ)
  int camVersion = 0;
  bool updatingCameras = false;

  // thông báo camera mới (màn hình chính hiện thanh thông báo khi noticeSeq tăng)
  List<Camera> newCameras = const [];
  int noticeSeq = 0;

  // điểm giới hạn đã lưu được chọn để xem trên bản đồ
  MapPin? pin;
  int pinSeq = 0;
  DateTime pinAt = DateTime.fromMillisecondsSinceEpoch(0);

  // camera được chọn từ danh sách để xem trên bản đồ
  Camera? focused;
  int focusSeq = 0;
  DateTime focusAt = DateTime.fromMillisecondsSinceEpoch(0);

  // --- Hành trình
  bool tripActive = false;
  final List<TripPoint> tripPoints = [];
  int tripVersion = 0;
  double tripDistanceM = 0;
  double tripMaxMps = 0;
  Duration _tripBase = Duration.zero;
  DateTime? _tripResumeAt;

  // --- Đơn vị / ngưỡng
  bool get mph =>
      settings.unit == SpeedUnit.mph || (settings.unit == SpeedUnit.auto && inUs);
  Units get units => Units(mph);
  double get speed => units.fromMps(speedMps);
  int? get limitValue => limit?.inUnit(mph);

  SpeedState get speedState {
    final l = limitValue;
    if (l == null) return SpeedState.ok;
    if (speed > l + settings.tolerance) return SpeedState.over;
    if (speed > l) return SpeedState.near;
    return SpeedState.ok;
  }

  bool get isOver => speedState == SpeedState.over;

  double get speedMph => speedMps * 2.236936;

  /// Số mph đang vượt giới hạn (âm nếu chạy dưới giới hạn); null nếu chưa có giới hạn.
  double? get overMph {
    final l = limit;
    if (l == null) return null;
    final limitMph = l.mph ? l.value.toDouble() : l.value * 0.621371;
    return speedMph - limitMph;
  }

  Duration get tripElapsed =>
      _tripBase +
      (_tripResumeAt != null ? DateTime.now().difference(_tripResumeAt!) : Duration.zero);

  double get tripAvgMps {
    final s = tripElapsed.inSeconds;
    return s > 0 ? tripDistanceM / s : 0;
  }

  StreamSubscription<Position>? _sub;
  Timer? _watchdog;
  bool _disposed = false;
  bool _english = false;
  bool _inited = false;
  DateTime? _lastFixAt;
  double _lastMps = 0;
  bool _lostAlerted = false;

  Position? _camCenter;
  DateTime _camAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _camBusy = false;

  Position? _limitPos;
  DateTime _limitAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _limitBusy = false;
  DateTime _limitBusySince = DateTime.fromMillisecondsSinceEpoch(0);
  int _limitGen = 0; // số thứ tự lần hỏi: kết quả của lần hỏi cũ bị bỏ khi đã có lần hỏi mới hơn
  bool _wasStopped = true;

  // chẩn đoán giới hạn tốc độ (màn hình Cài đặt → Chẩn đoán giới hạn)
  DateTime? _dgAt;
  int _dgMs = 0;
  String _dgResult = '-';
  int _dgOk = 0;
  int _dgFail = 0;
  double? _limitHeading;
  String? street; // tên đường đang đi
  DateTime _storedHitAt = DateTime.fromMillisecondsSinceEpoch(0);

  // hỏi trước giới hạn ở 100–500 m phía trước theo hướng chạy
  bool _planActive = false;
  double _planLat = 0;
  double _planLon = 0;
  double _planHeading = 0;
  bool _prefetchBusy = false;
  DateTime _prefetchAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _prefetchPause = DateTime.fromMillisecondsSinceEpoch(0);
  String? _candKey;
  int _candHits = 0;
  final List<List<double>> _trail = []; // vài vị trí gần nhất (vĩ độ, kinh độ) để khớp quỹ đạo vào đúng con đường
  DateTime? _candSince; // lần đầu thấy giới hạn ứng viên này
  double _candLat = 0, _candLon = 0;
  double _limitSetHeading = 0; // hướng chạy lúc nhận giới hạn hiện tại
  int _guardHeld = 0; // số lần bộ lọc đường song song giữ lại giới hạn cũ
  String? _guardLast;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    settings.removeListener(_onSettings);
    camRepo.ca.removeListener(notifyListeners);
    _announce?.cancel();
    _sub?.cancel();
    _watchdog?.cancel();
    limitRepo.store.flush();
    alerts.dispose();
    super.dispose();
  }

  /// Nút "Tải thử camera San José" trong Cài đặt.
  Future<void> testSanJose() async {
    final f = camRepo.sanJose.testLoad();
    notifyListeners();
    await f;
    notifyListeners();
  }

  void _onSettings() {
    if (_english != settings.english) {
      _english = settings.english;
      alerts.applyLanguage();
    }
    // người dùng vừa nhập / đổi / xoá key TomTom hoặc Mapbox, hoặc đổi nguồn ưu tiên: áp dụng ngay
    // và hỏi lại giới hạn tại vị trí hiện tại
    if (_syncKeys()) retryLimit();
  }

  /// Chép key và lựa chọn nguồn từ cài đặt sang các bộ gọi API. Trả về true nếu có gì vừa thay đổi.
  bool _syncKeys() {
    var changed = false;

    final tt = limitRepo.tomtom;
    if (tt.setKeys(settings.tomtomKeys, settings.tomtomActive, settings.tomtomAuto)) {
      limitRepo.tomtomError = null; // danh sách / key đang chọn đổi: bỏ lỗi của key cũ
      changed = true;
    }

    final mb = limitRepo.mapbox;
    if (mb.setKeys(settings.mapboxKeys, settings.mapboxActive, settings.mapboxAuto)) {
      limitRepo.mapboxError = null;
      changed = true;
    }
    mb.monthlyCap = settings.mapboxMonthlyCap;

    limitRepo.useOffline = settings.useOffline;
    limitRepo.offlineFirst = settings.offlineFirst;

    if (limitRepo.preferred != settings.limitSource) {
      limitRepo.preferred = settings.limitSource;
      changed = true;
    }
    return changed;
  }

  // ---------------------------------------------------------------- GPS

  Future<void> start() async {
    if (!_inited) {
      _inited = true;
      await camRepo.loadLocal();
      camRepo.ca.addListener(notifyListeners); // tiến độ tải camera California hiện trong Cài đặt
      camRepo.sanJose.list.onChanged = _onCamListChanged;
      camRepo.sanJose.onNewCameras = _onNewCameras;
      // đánh dấu ngay mọi camera đã biết (danh sách offline, bản lưu trong máy) — không cần mạng, không cần GPS
      _rebuildMapCameras();
      camVersion++;
      notifyListeners();
      await limitRepo.init();
      await alerts.init();
    }
    _watchdog ??= Timer.periodic(const Duration(seconds: 4), (_) => _checkGps());

    error = null;
    permissionForever = false;

    if (!await Geolocator.isLocationServiceEnabled()) {
      error = 'Hãy bật GPS (Vị trí) trên điện thoại.';
      notifyListeners();
      return;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      permissionForever = perm == LocationPermission.deniedForever;
      error = 'Cần cấp quyền vị trí cho ứng dụng.';
      notifyListeners();
      return;
    }
    await Permission.notification.request(); // để hiện thông báo dịch vụ nền

    // Vị trí gần nhất để bản đồ có chỗ hiển thị ngay
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null && pos == null) {
        pos = last;
        posSeq++;
        inUs = inUnitedStates(last.latitude, last.longitude);
      }
    } catch (_) {}

    final locationSettings = AndroidSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
      intervalDuration: const Duration(seconds: 1),
      foregroundNotificationConfig: const ForegroundNotificationConfig(
        notificationTitle: 'Cảnh báo tốc độ',
        notificationText: 'Đang theo dõi tốc độ và camera',
        enableWakeLock: true,
        setOngoing: true,
      ),
    );
    await _sub?.cancel();
    _sub = Geolocator.getPositionStream(locationSettings: locationSettings).listen(
      _onPosition,
      onError: (Object e) {
        error = 'Lỗi GPS: $e';
        notifyListeners();
      },
    );
    notifyListeners();
  }

  void _checkGps() {
    final at = _lastFixAt;
    if (!hasFix || at == null) return;
    final stale = DateTime.now().difference(at) > const Duration(seconds: 8);
    if (stale && !gpsLost) {
      gpsLost = true;
      // chỉ báo bằng giọng nói nếu đang di chuyển (đứng yên có thể không có cập nhật)
      if (_lastMps > 3) {
        _lostAlerted = true;
        alerts.onGpsLost();
      }
      notifyListeners();
    }
  }

  void _onPosition(Position p) {
    _lastFixAt = DateTime.now();
    if (gpsLost) {
      gpsLost = false;
      if (_lostAlerted) alerts.onGpsBack();
      _lostAlerted = false;
    }
    error = null;
    hasFix = true;
    pos = p;
    posSeq++;
    accuracyM = p.accuracy;

    final mps = (p.speed.isNaN || p.speed < 0) ? 0.0 : p.speed;
    _lastMps = mps;
    speedMps = mps < 0.5 ? 0.0 : mps;
    if (!p.heading.isNaN && p.heading >= 0 && mps > 1.5) heading = p.heading;
    inUs = inUnitedStates(p.latitude, p.longitude);

    _pushTrail(p);
    unawaited(limitRepo.offline.warm(p.latitude, p.longitude)); // nạp ô gói offline quanh xe
    _useStoredLimit(p, mps);
    _maybeRefreshLimit(p, mps);
    _maybePrefetch(p, mps);
    _maybeRefreshCameras(p);
    _updateNextCamera(p, mps);
    _recordTrip(p, mps);

    alerts.onUpdate(
      speed: speed,
      limit: limitValue,
      mph: mph,
      camera: nextCamera,
      overMph: overMph,
      speedMph: speedMph,
    );
    notifyListeners();
  }

  // ---------------------------------------------------------------- Hành trình

  void toggleTrip() {
    if (tripActive) {
      _tripBase = tripElapsed;
      _tripResumeAt = null;
      tripActive = false;
    } else {
      _tripResumeAt = DateTime.now();
      tripActive = true;
      final p = pos;
      if (p != null && tripPoints.isEmpty) {
        tripPoints.add(TripPoint(p.latitude, p.longitude));
        tripVersion++;
      }
    }
    notifyListeners();
  }

  void resetTrip() {
    tripPoints.clear();
    tripVersion++;
    tripDistanceM = 0;
    tripMaxMps = 0;
    _tripBase = Duration.zero;
    _tripResumeAt = tripActive ? DateTime.now() : null;
    notifyListeners();
  }

  void _recordTrip(Position p, double mps) {
    if (!tripActive) return;
    if (mps > tripMaxMps) tripMaxMps = mps;
    if (p.accuracy > 50) return;
    if (tripPoints.isEmpty) {
      tripPoints.add(TripPoint(p.latitude, p.longitude));
      tripVersion++;
      return;
    }
    final last = tripPoints.last;
    final d = distanceM(last.lat, last.lon, p.latitude, p.longitude);
    if (d >= 8) {
      tripDistanceM += d;
      tripPoints.add(TripPoint(p.latitude, p.longitude));
      tripVersion++;
    }
  }

  // ---------------------------------------------------------------- Tốc độ tối đa

  // Hỏi lại giới hạn tốc độ để bắt kịp biển báo mới, nhưng tiết kiệm hạn mức TomTom (miễn phí 2.500 yêu cầu/ngày):
  // mỗi ~80 m (hoặc ~5 giây đường đi), nhanh hơn khi vừa rẽ sang đường khác; dùng càng nhiều trong ngày thì
  // càng thưa (xem TomTomSpeedLimit.pace). Việc báo trước biển mới do "hỏi trước phía trước xe" đảm nhiệm.
  // Đứng yên thì không hỏi lại; chưa có dữ liệu thì thử lại sau 4 giây, đã có thì làm mới sau 2 phút.
  void _maybeRefreshLimit(Position p, double mps) {
    final now = DateTime.now();
    // vừa từ đứng yên (vd. bãi đậu xe) chuyển sang chạy: hỏi ngay
    final starting = _wasStopped && mps > 2.5;
    if (mps < 1.0) {
      _wasStopped = true;
    } else if (mps > 2.5) {
      _wasStopped = false;
    }
    // lần hỏi trước treo quá 20 giây thì coi như hỏng, cho phép hỏi lại
    if (_limitBusy && now.difference(_limitBusySince) < const Duration(seconds: 20)) return;
    final since = now.difference(_limitAt);
    final pace = limitRepo.pace;
    if (since < const Duration(milliseconds: 3000)) return;
    // đang dùng giới hạn đã lưu cho đúng vị trí này: không cần hỏi mạng, chỉ kiểm tra lại mỗi 90 giây
    if (now.difference(_storedHitAt) < const Duration(seconds: 3) && since < const Duration(seconds: 90)) {
      return;
    }
    final moved = _limitPos == null
        ? double.infinity
        : distanceM(_limitPos!.latitude, _limitPos!.longitude, p.latitude, p.longitude);
    final turned = (_limitHeading != null && mps > 3) ? angleDiffDeg(heading, _limitHeading!) : 0.0;
    final needMove = math.max(80.0, mps * 5) * pace;
    final due = moved >= needMove || (turned > 35 && moved >= 10) || starting;
    if (!due) {
      // Đứng yên: không hỏi dồn dập (trước đây cứ 4 giây một lần khi chưa có giới hạn, làm cạn hạn mức TomTom
      // và bị Overpass chặn). Đang chạy mà chưa có giới hạn: thử lại mỗi 8 giây.
      final Duration retry;
      if (mps < 1.5) {
        retry = limit != null ? const Duration(minutes: 10) : const Duration(minutes: 5);
      } else {
        retry = limit != null ? const Duration(minutes: 2) : const Duration(seconds: 8);
      }
      if (since < retry) return;
    }
    _limitBusy = true;
    _limitBusySince = now;
    _limitPos = p;
    _limitAt = now;
    _limitHeading = mps > 3 ? heading : null;
    _refreshLimit(p, mps);
  }

  /// Điểm cách (lat, lon) [meters] mét theo hướng [bearing] độ.
  static List<double> _project(double lat, double lon, double bearing, double meters) {
    final h = bearing * math.pi / 180.0;
    final dLat = meters * math.cos(h) / 111320.0;
    final dLon = meters * math.sin(h) / (111320.0 * math.cos(lat * math.pi / 180.0));
    return [lat + dLat, lon + dLon];
  }

  /// Điểm tra cứu: nhích về phía trước theo hướng chạy (~1,2 giây đường đi, tối đa 30 m)
  /// để bù độ trễ của mạng, giới hạn mới hiện ra sớm hơn.
  List<double> _lookupPoint(Position p, double mps) {
    if (mps < 4) return [p.latitude, p.longitude];
    return _project(p.latitude, p.longitude, heading, math.min(mps * 1.2, 30.0));
  }

  /// Giới hạn đã lưu trong máy (từ lần chạy trước hoặc từ hỏi trước phía trước xe): có là đổi ngay,
  /// không chờ mạng, nên khi xe vừa tới biển báo mới là hiện luôn.
  /// Ghi nhớ vị trí gần nhất (cách nhau >= 5 m, bỏ điểm GPS kém) để khớp quỹ đạo vào đúng con đường.
  void _pushTrail(Position p) {
    if (p.accuracy > 25) return;
    if (_trail.isNotEmpty) {
      final l = _trail.last;
      if (distanceM(l[0], l[1], p.latitude, p.longitude) < 5) return;
    }
    _trail.add([p.latitude, p.longitude]);
    if (_trail.length > 7) _trail.removeAt(0);
  }

  void _useStoredLimit(Position p, double mps) {
    final hit = limitRepo.store.lookup(p.latitude, p.longitude, mps > 2 ? heading : null);
    if (hit?.limit == null) {
      // chưa có điểm đã lưu: mất mạng (hoặc bật ưu tiên offline) thì đọc luôn từ gói offline, không chờ mạng
      final o = limitRepo.offlineNow(p.latitude, p.longitude, mps > 2 ? heading : null,
          speedMps: mps, accuracyM: p.accuracy, trail: mps > 3 ? List.of(_trail) : null);
      if (o != null) {
        if (o.street != null) street = o.street;
        limitLookup = LimitLookup.ok;
        limitError = null;
        _applyLimit(o.limit);
        return;
      }
    }
    if (hit == null) return;
    if (hit.street != null) street = hit.street;
    final l = hit.limit;
    if (l == null) return;
    _storedHitAt = DateTime.now();
    limitLookup = LimitLookup.ok;
    limitError = null;
    _applyLimit(l);
  }

  /// Hỏi trước giới hạn ở 100, 200, 300 m phía trước theo hướng chạy và lưu lại.
  /// Mỗi lần chỉ hỏi một điểm chưa có trong kho; đi hết mỗi 100 m thì thêm một điểm mới (rẻ hơn hỏi liên tục).
  /// Bước hỏi giãn ra khi đã dùng nhiều lượt trong ngày, và ngừng hẳn khi gần hết hạn mức.
  /// Rẽ sang hướng khác (>20°) thì lập lại kế hoạch từ vị trí hiện tại, hỏi điểm gần trước.
  void _maybePrefetch(Position p, double mps) {
    if (!settings.prefetchAhead || !limitRepo.canPrefetch || _prefetchBusy || _limitBusy) return;
    if (mps < 4 || limitLookup == LimitLookup.loading) return;
    final now = DateTime.now();
    if (now.isBefore(_prefetchPause) || now.difference(_prefetchAt) < const Duration(milliseconds: 800)) {
      return;
    }
    if (!_planActive || angleDiffDeg(heading, _planHeading) > 35) {
      _planActive = true;
      _planLat = p.latitude;
      _planLon = p.longitude;
      _planHeading = heading;
    }
    final along = distanceM(_planLat, _planLon, p.latitude, p.longitude);
    if (along > 3000) {
      _planActive = false; // lệch quá xa kế hoạch cũ (vd. GPS nhảy): lập lại ở lần sau
      return;
    }
    // bước 100 m, nhìn trước 300 m; càng dùng nhiều trong ngày thì bước càng dài (nhìn trước càng ít điểm)
    final step = 100.0 * limitRepo.pace;
    final kFrom = (along / step).floor() + 1;
    final kTo = ((along + 300) / step).floor();
    for (var k = kFrom; k <= kTo; k++) {
      final d = k * step;
      if (d - along < 40) continue; // sắp tới nơi, không cần hỏi trước nữa
      final pt = _project(_planLat, _planLon, _planHeading, d);
      if (limitRepo.store.lookup(pt[0], pt[1], _planHeading, radiusM: 16) != null) continue;
      _prefetchBusy = true;
      _prefetchAt = now;
      limitRepo.prefetch(pt[0], pt[1], _planHeading).catchError((_) {
        _prefetchPause = DateTime.now().add(const Duration(seconds: 10));
      }).whenComplete(() {
        _prefetchBusy = false;
      });
      return;
    }
  }

  Future<void> _refreshLimit(Position p, double mps, {bool manual = false}) async {
    final gen = ++_limitGen;
    if (limit == null) {
      limitLookup = LimitLookup.loading;
      notifyListeners();
    }
    final t0 = DateTime.now();
    try {
      final pt = _lookupPoint(p, mps);
      final l = await limitRepo
          .fetch(
            pt[0],
            pt[1],
            heading: mps > 2 ? heading : null,
            // đứng yên / đi rất chậm: không dồn hỏi OpenStreetMap khi TomTom đã trả lời (trừ khi người dùng bấm thử lại)
            osmFallback: manual || mps > 2.5,
            speedMps: mps,
            accuracyM: accuracyM,
            trail: mps > 3 ? List.of(_trail) : null,
          )
          // tối đa 10 giây một lần hỏi, để không giữ app chờ quá lâu khi mạng / máy chủ chậm
          .timeout(const Duration(seconds: 10), onTimeout: () => throw Exception('hết thời gian chờ (10 giây)'));
      _dgAt = DateTime.now();
      _dgMs = _dgAt!.difference(t0).inMilliseconds;
      _dgOk++;
      _dgResult = l == null ? 'không có giới hạn cho đoạn này' : '${l.value} ${l.mph ? "mph" : "km/h"} (${l.source})';
      if (gen != _limitGen) return; // đã có lần hỏi mới hơn
      limitLookup = l == null ? LimitLookup.none : LimitLookup.ok;
      limitError = null;
      street = limitRepo.lastStreet;
      _applyLimit(l);
    } catch (e) {
      _dgAt = DateTime.now();
      _dgMs = _dgAt!.difference(t0).inMilliseconds;
      _dgFail++;
      _dgResult = 'LỖI';
      if (gen != _limitGen) return;
      // lỗi mạng / máy chủ: giữ giá trị cũ, báo lỗi lên màn hình, thử lại sau
      limitLookup = LimitLookup.error;
      limitError = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (gen == _limitGen) _limitBusy = false;
      notifyListeners();
    }
  }

  /// Chỉ đổi giới hạn khi kết quả mới đủ tin cậy (tránh nhấp nháy): lần đầu có dữ liệu hoặc kết quả
  /// từ TomTom thì nhận ngay, nguồn OpenStreetMap cần 2 lần đọc liên tiếp giống nhau.
  String? _prevKey; // khoá của giới hạn vừa bị thay thế gần nhất
  DateTime? _prevAt;
  Timer? _announce;

  void _applyLimit(SpeedLimit? l) {
    final newKey = l?.key ?? '-';
    final curKey = limit?.key ?? '-';
    if (newKey == curKey) {
      _candKey = null;
      _candHits = 0;
      _candSince = null;
      return;
    }
    if (_candKey == newKey) {
      _candHits++;
    } else {
      _candKey = newKey;
      _candHits = 1;
      _candSince = DateTime.now();
      _candLat = pos?.latitude ?? 0;
      _candLon = pos?.longitude ?? 0;
    }
    var need = (limit == null || (l != null && (l.source == 'TomTom' || l.source == 'Mapbox'))) ? 1 : 2;

    // Quay lại đúng giá trị vừa bỏ trong vòng 25 giây: dấu hiệu đọc nhảy qua lại giữa hai đường (song song / giao lộ).
    // Khi đó phải thấy ổn định >= 3 lần đọc và >= 3 giây mới đổi.
    final flipBack = _prevKey == newKey && _prevAt != null && DateTime.now().difference(_prevAt!) < const Duration(seconds: 25);
    if (flipBack) {
      need = math.max(need, 3);
      final secs = _candSince == null ? 0 : DateTime.now().difference(_candSince!).inSeconds;
      if (_candHits < need || secs < 3) return;
    }

    // Bộ lọc đường song song: giới hạn mới lệch nhiều so với giới hạn cũ và tốc độ xe đang chạy khớp giới hạn
    // cũ hơn hẳn (không rẽ) thì nhiều khả năng là đọc nhầm sang đường nhỏ / đường cao tốc bên cạnh.
    // Khi đó phải thấy ổn định >= 6 giây và đi >= 100 m mới đổi (đổi đường thật sẽ thoả điều kiện này rất nhanh).
    if (l != null && _suspectOtherRoad(l)) {
      final secs = _candSince == null ? 0 : DateTime.now().difference(_candSince!).inSeconds;
      final moved = pos == null ? 0.0 : distanceM(_candLat, _candLon, pos!.latitude, pos!.longitude);
      need = math.max(need, 4);
      if (_candHits < need || secs < 6 || moved < 100) {
        _guardHeld++;
        _guardLast = '${l.value} ${l.mph ? "mph" : "km/h"} (${l.source}) trong khi đang chạy '
            '${speedMph.round()} mph, giới hạn hiện tại ${limit?.value ?? "-"}';
        return;
      }
    }

    if (_candHits >= need) {
      final old = limit;
      _prevKey = old?.key;
      _prevAt = DateTime.now();
      limit = l;
      _limitSetHeading = heading;
      _candKey = null;
      _candHits = 0;
      _candSince = null;
      if (old != null && l != null) {
        // báo bằng giọng nói sau 3 giây nếu giới hạn mới vẫn còn đó (đổi thoáng qua thì không báo)
        _announce?.cancel();
        final k = l.key;
        _announce = Timer(const Duration(seconds: 3), () {
          if (!_disposed && limit?.key == k) alerts.onLimitChanged(l.inUnit(mph), mph);
        });
      }
    }
  }

  /// true nếu giới hạn [l] có vẻ thuộc một con đường khác với con đường xe đang chạy.
  bool _suspectOtherRoad(SpeedLimit l) {
    final sp = speedMph;
    final newMph = l.mph ? l.value.toDouble() : l.value * 0.621371;
    final old = limit;
    if (old == null) {
      // chưa có giới hạn nào: đang chạy nhanh mà giới hạn mới thấp hơn tốc độ xe tới >=25 mph thì chưa tin ngay
      return sp >= 45 && newMph <= sp - 25;
    }
    if (sp < 25) return false; // chạy chậm: không đủ căn cứ để nghi
    final oldMph = old.mph ? old.value.toDouble() : old.value * 0.621371;
    if ((newMph - oldMph).abs() < 15) return false; // chênh nhỏ: không đáng nghi
    if (angleDiffDeg(heading, _limitSetHeading) > 25) return false; // đã rẽ: đổi đường thật
    final devNew = (sp - newMph).abs();
    final devOld = (sp - oldMph).abs();
    return devNew >= devOld + 15; // tốc độ xe khớp giới hạn cũ hơn hẳn
  }

  // ---------------------------------------------------------------- Camera

  // Tải trong bán kính 4 km, làm mới khi đi >1,5 km hoặc sau 10 phút
  void _maybeRefreshCameras(Position p) {
    if (_camBusy) return;
    final now = DateTime.now();
    final moved = _camCenter == null
        ? double.infinity
        : distanceM(_camCenter!.latitude, _camCenter!.longitude, p.latitude, p.longitude);
    // đang ở khu vực San José mà chưa tải được dữ liệu chính thức: thử lại sau 30 giây
    final needSj = SanJoseCameras.covers(p.latitude, p.longitude) &&
        !camRepo.sanJose.loaded &&
        now.difference(_camAt) >= const Duration(seconds: 30);
    if (!needSj && moved < 1500 && now.difference(_camAt) < const Duration(minutes: 10)) return;
    _camBusy = true;
    _camCenter = p;
    _camAt = now;
    _refreshCameras(p);
  }

  Future<void> _refreshCameras(Position p) async {
    try {
      // cảnh báo được ngay bằng dữ liệu đã có trong máy, trong lúc chờ tải thêm từ mạng
      cameras = camRepo.offlineNearby(p.latitude, p.longitude);
      cameras = await camRepo.fetchNearby(p.latitude, p.longitude);
      _rebuildMapCameras();
      camVersion++;
      notifyListeners();
    } finally {
      _camBusy = false;
    }
  }

  void _rebuildMapCameras() {
    mapCameras = camRepo.mergeForMap(cameras);
  }

  // Dữ liệu chính thức có camera mới: báo trên màn hình + đọc bằng giọng nói
  void _onNewCameras(List<Camera> fresh) {
    newCameras = [for (final c in fresh) camRepo.sanJose.enrich(c)];
    noticeSeq++;
    alerts.announceNewCameras(fresh.length);
    _onCamListChanged();
  }

  // Có thêm toạ độ mới (định vị nền xong một dòng) hoặc danh sách đổi
  void _onCamListChanged() {
    // camera vừa định vị xong cũng phải được cảnh báo, không chỉ hiện trên bản đồ
    final p = pos;
    if (p != null) {
      final add = [
        for (final c in camRepo.sanJose.extraFromList())
          if (distanceM(p.latitude, p.longitude, c.lat, c.lon) <= 4000 &&
              !cameras.any((o) => o.kind == c.kind && distanceM(o.lat, o.lon, c.lat, c.lon) < 300))
            c,
      ];
      if (add.isNotEmpty) cameras = [...cameras, ...add];
    }
    _rebuildMapCameras();
    camVersion++;
    notifyListeners();
  }

  /// Làm mới camera quanh vị trí hiện tại ngay (sau khi nhập hoặc tải danh sách camera mới).
  Future<void> reloadCameras() => _refreshCamerasNow();

  /// Tải toàn bộ camera California từ OpenStreetMap về máy rồi làm mới camera quanh vị trí hiện tại.
  Future<void> downloadCaCameras() async {
    await camRepo.ca.download();
    await _refreshCamerasNow();
  }

  Future<void> _refreshCamerasNow() async {
    final p = pos;
    if (p != null) {
      try {
        cameras = await camRepo.fetchNearby(p.latitude, p.longitude);
      } catch (_) {}
      _camCenter = p;
      _camAt = DateTime.now();
    }
    _rebuildMapCameras();
    camVersion++;
    notifyListeners();
  }

  // ---------------------------------------------------------------- Danh sách camera

  /// Danh sách camera cho màn hình "Danh sách camera".
  List<CameraEntry> cameraEntries() => camRepo.listAll(cameras, lat: pos?.latitude, lon: pos?.longitude);

  /// Cập nhật danh sách mới: tải lại dữ liệu chính thức San José + định vị lại danh sách theo tên đường.
  Future<String> updateCameraList() async {
    if (updatingCameras) return 'Đang cập nhật…';
    updatingCameras = true;
    notifyListeners();
    try {
      await camRepo.sanJose.refresh();
      await _refreshCamerasNow();
      return camRepo.sanJose.status;
    } catch (e) {
      return 'Lỗi cập nhật: $e';
    } finally {
      updatingCameras = false;
      notifyListeners();
    }
  }

  /// Nhập danh sách mới: dán nội dung CSV hoặc đường link tới file CSV.
  Future<String> importCameraList(String input, {bool merge = true}) async {
    final s = input.trim();
    if (s.isEmpty) return 'Chưa có nội dung để nhập.';
    try {
      final list = camRepo.sanJose.list;
      final n = s.startsWith('http')
          ? await list.importUrl(s, merge: merge)
          : await list.importCsv(s, merge: merge);
      await _refreshCamerasNow();
      return merge
          ? 'Đã gộp $n camera vào danh sách. Dòng chưa có toạ độ sẽ được định vị theo tên đường (vài phút, chỉ một lần).'
          : 'Đã thay danh sách bằng $n camera. Dòng chưa có toạ độ sẽ được định vị theo tên đường (vài phút, chỉ một lần).';
    } catch (e) {
      final msg = e is FormatException ? e.message : e.toString();
      return 'Không nhập được: $msg';
    }
  }

  Future<String> restoreCameraList() async {
    await camRepo.sanJose.list.restoreDefault();
    await _refreshCamerasNow();
    return 'Đã quay về danh sách gốc của app.';
  }

  /// Thêm camera tại đúng vị trí hiện tại (khi bạn vừa đi ngang một camera chưa có trong danh sách).
  Future<String> addUserCameraHere(CameraKind kind, String name) async {
    final p = pos;
    if (p == null) return 'Chưa có vị trí GPS.';
    await camRepo.addUser(p.latitude, p.longitude, kind, name);
    await _refreshCamerasNow();
    return 'Đã thêm camera tại vị trí hiện tại.';
  }

  Future<void> removeUserCamera(String id) async {
    await camRepo.removeUser(id);
    await _refreshCamerasNow();
  }

  /// Mở bản đồ và ghim một điểm (vd. điểm giới hạn đã lưu) vào giữa màn hình.
  void focusPoint(double lat, double lon, String label) {
    if (!settings.showMap) settings.update(() => settings.showMap = true);
    pin = MapPin(lat, lon, label);
    pinSeq++;
    pinAt = DateTime.now();
    notifyListeners();
  }

  /// Chạm vào biển giới hạn: hỏi lại giới hạn ngay tại vị trí hiện tại (bỏ qua chu kỳ chờ và kho đã lưu).
  void retryLimit() {
    final p = pos;
    if (p == null) return;
    final now = DateTime.now();
    // đang có lần hỏi chạy dưới 15 giây thì chờ; treo lâu hơn thì cho hỏi lại (lần mới thay lần cũ)
    if (_limitBusy && now.difference(_limitBusySince) < const Duration(seconds: 15)) return;
    limitRepo.resetBlocks();
    overpassReset();
    _limitBusy = true;
    _limitBusySince = now;
    _limitPos = p;
    _limitAt = now;
    _limitHeading = _lastMps > 3 ? heading : null;
    limitLookup = LimitLookup.loading;
    limitError = null;
    notifyListeners();
    _refreshLimit(p, _lastMps, manual: true);
  }

  /// Văn bản chẩn đoán việc cập nhật giới hạn tốc độ (hiện trong Cài đặt, có thể sao chép gửi đi).
  String limitDiagnostics() {
    String hms(DateTime d) =>
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}';
    final now = DateTime.now();
    final p = pos;
    final tt = limitRepo.tomtom;
    final b = StringBuffer();
    b.writeln('Phiên bản $kAppVersion (build $kAppBuild)');
    b.writeln('Bây giờ: ${hms(now)}');
    if (p == null) {
      b.writeln('Vị trí: chưa có GPS');
    } else {
      b.writeln('Vị trí: ${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)} (±${p.accuracy.round()} m)');
      b.writeln('Tốc độ: ${_lastMps.toStringAsFixed(1)} m/s, hướng ${heading.round()}°');
    }
    b.writeln('Giới hạn đang hiện: ${limit == null ? "--" : "${limit!.value} ${limit!.mph ? "mph" : "km/h"} (${limit!.source})"}');
    b.writeln('Tên đường: ${street ?? "-"}');
    b.writeln('Trạng thái: ${limitLookup.name}${limitError != null ? " • $limitError" : ""}');
    b.writeln(_limitBusy
        ? 'Đang hỏi: CÓ (đã ${now.difference(_limitBusySince).inSeconds} giây)'
        : 'Đang hỏi: không');
    b.writeln('Lần hỏi gần nhất: ${_limitPos == null ? "-" : hms(_limitAt)} (cách đây ${now.difference(_limitAt).inSeconds} giây)');
    b.writeln('Kết quả lần gần nhất: ${_dgAt == null ? "-" : "${hms(_dgAt!)}, mất $_dgMs ms, $_dgResult"}');
    b.writeln('Số lần hỏi trong phiên này: thành công $_dgOk, lỗi $_dgFail');
    b.writeln('Kho lưu: ${limitRepo.store.count} điểm');
    if (p != null) {
      final hit = limitRepo.store.lookup(p.latitude, p.longitude, _lastMps > 2 ? heading : null);
      b.writeln('Điểm đã lưu tại vị trí này: ${hit == null ? "không có" : (hit.limit == null ? "có, không có giới hạn" : "có, ${hit.limit!.value} ${hit.limit!.mph ? "mph" : "km/h"}")}');
    }
    b.writeln('Bộ lọc đường song song: đã giữ lại giới hạn cũ $_guardHeld lần${_guardLast == null ? "" : " (gần nhất: $_guardLast)"}');
    b.writeln('Hỏi trước phía trước: ${limitRepo.canPrefetch ? "bật" : "tắt (TomTom / Mapbox không dùng được)"}${_prefetchBusy ? ", đang hỏi" : ""}');
    final pk = limitRepo.offline;
    b.writeln('Gói offline: ${pk.hasData ? pk.summary : "chưa tải"}'
        '${limitRepo.useOffline ? "" : " (đang TẮT)"}${limitRepo.offlineFirst ? ", ưu tiên offline" : ""}');
    if (p != null && pk.hasData) {
      final oh = pk.lookup(p.latitude, p.longitude, _lastMps > 2 ? heading : null,
          speedMps: _lastMps, accuracyM: p.accuracy, trail: _lastMps > 3 ? List.of(_trail) : null);
      b.writeln('Gói offline tại vị trí này: ${!pk.covers(p.latitude, p.longitude) ? "ngoài vùng đã tải" : (oh == null ? "ô chưa nạp / không có đường trong 35 m" : (oh.limit == null ? "có đường, chưa ghi giới hạn" : "${oh.limit!.value} ${oh.limit!.mph ? "mph" : "km/h"}${oh.limit!.estimated ? " (ước tính)" : ""}${oh.fromCity ? " [dữ liệu thành phố San José]" : " [OpenStreetMap]"}"))}');
    }
    b.writeln('Mạng: ${limitRepo.netBad ? "vừa lỗi, đang dùng gói offline nếu có" : "bình thường"}');
    b.writeln('Nguồn ưu tiên: ${limitRepo.preferred == LimitSource.mapbox ? "Mapbox" : "TomTom"}');
    b.writeln('TomTom: ${tt.enabled ? (tt.usingUserKey ? "${tt.keys.length} key nhập trong app, đang dùng key ${tt.all.indexOf(tt.current) + 1}" : "có key (của bản build)") : "KHÔNG có key"}, ${tt.available ? "dùng được" : "KHÔNG dùng được"}, '
        'đã dùng ${tt.usedToday}/${TomTomSpeedLimit.dailyCap} hôm nay'
        '${tt.blockedUntil != null && tt.blockedUntil!.isAfter(now) ? ", bị chặn đến ${hms(tt.blockedUntil!)}" : ""}');
    if (limitRepo.tomtomError != null) b.writeln('Lỗi TomTom gần nhất: ${limitRepo.tomtomError}');
    final mb = limitRepo.mapbox;
    b.writeln('Mapbox: ${mb.enabled ? (mb.usingUserKey ? "${mb.keys.length} key nhập trong app, đang dùng key ${mb.all.indexOf(mb.current) + 1}" : "có key (của bản build)") : "KHÔNG có key"}, ${mb.available ? "dùng được" : "KHÔNG dùng được"}, '
        'đã dùng ${mb.usedMonth}/${mb.stopAt} trong tháng (hôm nay ${mb.usedToday})'
        '${mb.blockedUntil != null && mb.blockedUntil!.isAfter(now) ? ", bị chặn đến ${hms(mb.blockedUntil!)}" : ""}');
    if (limitRepo.mapboxError != null) b.writeln('Lỗi Mapbox gần nhất: ${limitRepo.mapboxError}');
    b.writeln('Overpass (OpenStreetMap):');
    for (final line in overpassStatus()) {
      b.writeln('  $line');
    }
    return b.toString();
  }

  /// Mở bản đồ và đưa camera này vào giữa màn hình.
  void focusCamera(Camera c) {
    if (!settings.showMap) settings.update(() => settings.showMap = true);
    focused = c;
    focusSeq++;
    focusAt = DateTime.now();
    notifyListeners();
  }

  // Camera "phía trước": trong ~15 giây đường đi (300–900 m) và lệch hướng <= 50°
  void _updateNextCamera(Position p, double mps) {
    nextCamera = null;
    if (mps < 2) return; // đang đứng yên: không cảnh báo
    final warnDist = (mps * 15).clamp(300.0, 900.0).toDouble();
    NearbyCamera? best;
    for (final c in cameras) {
      final d = distanceM(p.latitude, p.longitude, c.lat, c.lon);
      if (d > warnDist) continue;
      final b = bearingDeg(p.latitude, p.longitude, c.lat, c.lon);
      if (angleDiffDeg(b, heading) > 50) continue;
      if (best == null || d < best.distanceM) best = NearbyCamera(c, d);
    }
    nextCamera = best;
  }
}
