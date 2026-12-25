import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

import 'models.dart';
import 'settings.dart';
import 'tracker.dart';

/// Cầu nối giữa app chính và cửa sổ nổi ("hiển thị trên ứng dụng khác").
///
/// Cửa sổ nổi chạy trong bộ máy Flutter thứ hai (xem `overlayMain` trong main.dart). GPS, giọng đọc và cảnh báo vẫn
/// chạy ở app chính; app chính chỉ gửi sang cửa sổ nổi vài con số đã làm tròn (tốc độ, giới hạn, camera phía trước).
///
/// Android 12+ không cho bật dịch vụ nền từ lúc app đã ra nền, nên dịch vụ cửa sổ nổi được bật SẴN khi app đang hiện
/// (cửa sổ ẩn), rồi chỉ ẩn / hiện cửa sổ khi app ra nền / quay lại.
class OverlayBridge with WidgetsBindingObserver {
  OverlayBridge(this.tracker, this.settings);

  final Tracker tracker;
  final AppSettings settings;

  // kích thước cửa sổ theo cỡ nhỏ / vừa / lớn (dp); cỡ nhỏ = 2 lần cỡ lớn của các bản trước (400 × 170)
  static const _w = [800, 1000, 1200];
  static const _h = [340, 425, 510];

  /// Kích thước màn hình theo dp.
  static Size _screenDp() {
    final v = WidgetsBinding.instance.platformDispatcher.views.first;
    return v.physicalSize / v.devicePixelRatio;
  }

  bool _background = false; // app đang ở nền (người dùng đang ở app khác)
  bool _visible = false; // cửa sổ nổi đang hiện
  bool _busy = false;
  bool _again = false;
  int _shownSize = -1;
  String _last = '';
  DateTime _lastSend = DateTime.fromMillisecondsSinceEpoch(0);

  void start() {
    if (!Platform.isAndroid) return;
    WidgetsBinding.instance.addObserver(this);
    tracker.addListener(_push);
    settings.addListener(_sync);
    _sync();
  }

  Future<void> dispose() async {
    if (!Platform.isAndroid) return;
    WidgetsBinding.instance.removeObserver(this);
    tracker.removeListener(_push);
    settings.removeListener(_sync);
    try {
      await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _background = true;
      case AppLifecycleState.resumed:
        _background = false;
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        return; // trạng thái chuyển tiếp, bỏ qua
    }
    _sync();
  }

  Future<void> _sync() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        await _syncOnce();
      } while (_again);
    } catch (_) {
      // plugin lỗi thì thôi, app chính vẫn chạy bình thường
    } finally {
      _busy = false;
    }
  }

  Future<void> _syncOnce() async {
    final active = await FlutterOverlayWindow.isActive();
    final granted = await FlutterOverlayWindow.isPermissionGranted();
    if (!settings.floatingOverlay || !granted) {
      if (active) await FlutterOverlayWindow.closeOverlay();
      _visible = false;
      return;
    }

    var running = active;
    if (running && _shownSize != settings.overlaySize) {
      await FlutterOverlayWindow.closeOverlay(); // đổi cỡ: đóng rồi mở lại
      running = false;
    }
    if (!running) {
      if (_background) return; // dịch vụ chỉ bật được khi app đang hiện; người dùng kéo ✕ tắt thì không tự bật lại ở nền
      final v = settings.overlaySize;
      final i = v < 0 ? 0 : (v > 2 ? 2 : v);
      // màn hình nhỏ (điện thoại): thu theo tỉ lệ để cửa sổ không vượt quá 95% bề rộng và 60% chiều cao
      final sc = _screenDp();
      final k = math.min(1.0, math.min(0.95 * sc.width / _w[i], 0.6 * sc.height / _h[i]));
      await FlutterOverlayWindow.showOverlay(
        enableDrag: true,
        overlayTitle: 'Cảnh báo tốc độ',
        overlayContent: 'Cửa sổ nổi đang chạy',
        flag: OverlayFlag.defaultFlag, // cửa sổ không giành bàn phím, chạm ra ngoài vẫn xuống app bên dưới
        alignment: OverlayAlignment.topRight,
        positionGravity: PositionGravity.none,
        width: (_w[i] * k).round(),
        height: (_h[i] * k).round(),
        dismissConfig: const OverlayDismissConfig(),
      );
      _shownSize = settings.overlaySize;
      _visible = true; // vừa mở là đang hiện, bước dưới sẽ ẩn nếu app đang ở trước
    }

    if (_background != _visible) {
      await FlutterOverlayWindow.setOverlayVisible(visible: _background);
      _visible = _background;
    }
    if (_visible) await _pushNow(force: true);
  }

  void _push() {
    if (_visible) _pushNow();
  }

  Future<void> _pushNow({bool force = false}) async {
    final now = DateTime.now();
    if (!force && now.difference(_lastSend).inMilliseconds < 400) return;
    final data = _data();
    final s = jsonEncode(data);
    if (!force && s == _last) return;
    _last = s;
    _lastSend = now;
    try {
      await FlutterOverlayWindow.shareData(data);
    } catch (_) {}
  }

  Map<String, dynamic> _data() {
    final t = tracker;
    final cam = t.nextCamera;
    return {
      'speed': t.hasFix ? t.speed.round() : null,
      'unit': t.units.speedLabel,
      'limit': t.limitValue,
      'mph': t.mph,
      'est': t.limit?.estimated ?? false,
      'state': t.speedState.index,
      'cam': cam == null
          ? null
          : {
              'red': cam.camera.kind == CameraKind.redLight,
              'dist': t.units.distance(cam.distanceM),
              'place': _place(cam.camera),
            },
    };
  }

  static String? _place(Camera c) {
    final raw = c.place ?? c.name?.replaceFirst('San José • ', '');
    if (raw == null) return null;
    final t = raw.trim();
    return (t.isEmpty || t == 'San José') ? null : t;
  }
}
