import 'dart:async';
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
/// Người dùng kéo góc cửa sổ để đổi kích thước: cửa sổ nổi báo bề rộng mới về đây để lưu vào cài đặt.
///
/// Android 12+ không cho bật dịch vụ nền từ lúc app đã ra nền, nên dịch vụ cửa sổ nổi được bật SẴN khi app đang hiện
/// (cửa sổ ẩn), rồi chỉ ẩn / hiện cửa sổ khi app ra nền / quay lại.
class OverlayBridge with WidgetsBindingObserver {
  OverlayBridge(this.tracker, this.settings);

  final Tracker tracker;
  final AppSettings settings;

  /// Tỉ lệ rộng / cao của cửa sổ khi không có camera; phải khớp với bố cục trong overlay_view.dart.
  static const aspectNoCam = 1.75;

  bool _background = false; // app đang ở nền (người dùng đang ở app khác)
  bool _visible = false; // cửa sổ nổi đang hiện
  bool _busy = false;
  bool _again = false;
  int _shownWidth = -1; // giá trị settings.overlayWidth lúc mở cửa sổ (đổi nguồn gốc khác thì mở lại)
  String _last = '';
  DateTime _lastSend = DateTime.fromMillisecondsSinceEpoch(0);
  StreamSubscription<dynamic>? _sub;

  /// Kích thước màn hình theo px (plugin nhận kích thước cửa sổ theo px).
  static Size _screenPx() => WidgetsBinding.instance.platformDispatcher.views.first.physicalSize;

  void start() {
    if (!Platform.isAndroid) return;
    WidgetsBinding.instance.addObserver(this);
    tracker.addListener(_push);
    settings.addListener(_sync);
    _sub = FlutterOverlayWindow.overlayListener.listen(_onMessage);
    _sync();
  }

  Future<void> dispose() async {
    if (!Platform.isAndroid) return;
    WidgetsBinding.instance.removeObserver(this);
    tracker.removeListener(_push);
    settings.removeListener(_sync);
    await _sub?.cancel();
    _sub = null;
    try {
      await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  /// Tin nhắn từ cửa sổ nổi: người dùng vừa kéo góc đổi kích thước -> lưu bề rộng mới.
  void _onMessage(dynamic e) {
    if (e is! Map || e['cmd'] != 'size') return;
    final w = e['w'];
    if (w is! num || w <= 0) return;
    _shownWidth = w.round(); // cửa sổ đã có đúng kích thước này, không cần mở lại
    settings.update(() => settings.overlayWidth = w.round());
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

  /// Kích thước cửa sổ lúc mở (px): bề rộng người dùng đã chọn hoặc mặc định (nửa bề rộng màn hình, 400–800 px),
  /// chiều cao theo tỉ lệ nội dung; không vượt 95% bề rộng và 60% chiều cao màn hình.
  ({int w, int h}) _initialSize() {
    final sc = _screenPx();
    var w = settings.overlayWidth > 0
        ? settings.overlayWidth.toDouble()
        : math.min(800.0, math.max(400.0, sc.width * 0.5));
    w = math.min(w, sc.width * 0.95);
    var h = w / aspectNoCam;
    if (h > sc.height * 0.6) {
      h = sc.height * 0.6;
      w = h * aspectNoCam;
    }
    return (w: w.round(), h: h.round());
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
    if (running && _shownWidth != settings.overlayWidth) {
      // đổi kích thước từ Cài đặt: không đóng / mở lại; gửi bề rộng mới sang cửa sổ, cửa sổ tự chỉnh và nội dung co giãn theo
      _shownWidth = settings.overlayWidth;
      _last = '';
    }
    if (!running) {
      if (_background) return; // dịch vụ chỉ bật được khi app đang hiện; người dùng kéo ✕ tắt thì không tự bật lại ở nền
      final size = _initialSize();
      await FlutterOverlayWindow.showOverlay(
        enableDrag: true,
        overlayTitle: 'Cảnh báo tốc độ',
        overlayContent: 'Cửa sổ nổi đang chạy',
        flag: OverlayFlag.defaultFlag, // cửa sổ không giành bàn phím, chạm ra ngoài vẫn xuống app bên dưới
        alignment: OverlayAlignment.topRight,
        positionGravity: PositionGravity.none,
        width: size.w,
        height: size.h,
        dismissConfig: const OverlayDismissConfig(),
      );
      _shownWidth = settings.overlayWidth;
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
      'w': _initialSize().w, // bề rộng mong muốn (px) của cửa sổ; cửa sổ nổi tự đối chiếu và chỉnh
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
