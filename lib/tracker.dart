import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import 'alert_manager.dart';
import 'data/camera_repo.dart';
import 'data/speed_limit_repo.dart';
import 'geo.dart';
import 'models.dart';

/// Gom GPS + tốc độ tối đa + camera + cảnh báo; UI chỉ lắng nghe đối tượng này.
class Tracker extends ChangeNotifier {
  final _limitRepo = SpeedLimitRepository();
  final _camRepo = CameraRepository();
  final alerts = AlertManager();

  bool hasFix = false;
  bool inCa = false;
  double speedMph = 0;
  int? limitMph;
  NearbyCamera? nextCamera;
  String? error;
  int toleranceMph = 5;

  bool get isOver => limitMph != null && speedMph > limitMph! + toleranceMph;

  StreamSubscription<Position>? _sub;
  bool _disposed = false;

  List<Camera> _cameras = const [];
  Position? _camCenter;
  DateTime _camAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _camBusy = false;

  Position? _limitPos;
  DateTime _limitAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _limitBusy = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    super.dispose();
  }

  void setTolerance(int mph) {
    toleranceMph = mph;
    notifyListeners();
  }

  void setVoice(bool on) {
    alerts.muted = !on;
    notifyListeners();
  }

  Future<void> start() async {
    await _camRepo.loadLocal();
    await alerts.init();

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
      error = 'Cần cấp quyền vị trí cho ứng dụng.';
      notifyListeners();
      return;
    }
    await Permission.notification.request(); // để hiện thông báo dịch vụ nền

    final settings = AndroidSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
      intervalDuration: Duration(seconds: 1),
      foregroundNotificationConfig: ForegroundNotificationConfig(
        notificationTitle: 'Cảnh báo tốc độ',
        notificationText: 'Đang theo dõi tốc độ và camera',
        enableWakeLock: true,
        setOngoing: true,
      ),
    );
    _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
      _onPosition,
      onError: (Object e) {
        error = 'Lỗi GPS: $e';
        notifyListeners();
      },
    );
  }

  void _onPosition(Position p) {
    error = null;
    hasFix = true;
    final mps = (p.speed.isNaN || p.speed < 0) ? 0.0 : p.speed;
    speedMph = mps * 2.23694;
    if (speedMph < 1) speedMph = 0;
    inCa = inCalifornia(p.latitude, p.longitude);

    _maybeRefreshLimit(p);
    _maybeRefreshCameras(p);
    _updateNextCamera(p, mps);

    alerts.onUpdate(
      speedMph: speedMph,
      limitMph: limitMph,
      toleranceMph: toleranceMph,
      camera: nextCamera,
    );
    notifyListeners();
  }

  // --- Tốc độ tối đa: làm mới khi đi >30 m hoặc quá 15 giây
  void _maybeRefreshLimit(Position p) {
    if (_limitBusy) return;
    final now = DateTime.now();
    final moved = _limitPos == null
        ? double.infinity
        : distanceM(_limitPos!.latitude, _limitPos!.longitude, p.latitude, p.longitude);
    if (moved < 30 && now.difference(_limitAt) < const Duration(seconds: 15)) return;
    _limitBusy = true;
    _limitPos = p;
    _limitAt = now;
    _refreshLimit(p);
  }

  Future<void> _refreshLimit(Position p) async {
    try {
      limitMph = await _limitRepo.fetch(p.latitude, p.longitude);
      notifyListeners();
    } catch (_) {
      // lỗi mạng: giữ giá trị cũ
    } finally {
      _limitBusy = false;
    }
  }

  // --- Camera: tải trong bán kính 4 km, làm mới khi đi >1,5 km hoặc sau 10 phút
  void _maybeRefreshCameras(Position p) {
    if (_camBusy) return;
    final now = DateTime.now();
    final moved = _camCenter == null
        ? double.infinity
        : distanceM(_camCenter!.latitude, _camCenter!.longitude, p.latitude, p.longitude);
    if (moved < 1500 && now.difference(_camAt) < const Duration(minutes: 10)) return;
    _camBusy = true;
    _camCenter = p;
    _camAt = now;
    _refreshCameras(p);
  }

  Future<void> _refreshCameras(Position p) async {
    try {
      _cameras = await _camRepo.fetchNearby(p.latitude, p.longitude);
    } finally {
      _camBusy = false;
    }
  }

  // --- Camera "phía trước": trong ~15 giây đường đi (300–900 m) và lệch hướng <= 50°
  void _updateNextCamera(Position p, double mps) {
    nextCamera = null;
    if (mps < 2) return; // đang đứng yên: không cảnh báo
    final warnDist = (mps * 15).clamp(300.0, 900.0).toDouble();
    NearbyCamera? best;
    for (final c in _cameras) {
      final d = distanceM(p.latitude, p.longitude, c.lat, c.lon);
      if (d > warnDist) continue;
      final b = bearingDeg(p.latitude, p.longitude, c.lat, c.lon);
      if (angleDiffDeg(b, p.heading) > 50) continue;
      if (best == null || d < best.distanceM) best = NearbyCamera(c, d);
    }
    nextCamera = best;
  }
}
