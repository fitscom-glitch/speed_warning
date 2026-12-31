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
/// chạy ở app chính; app chính chỉ gửi sang cửa sổ nổi vài con số đã làm tròn (tốc độ, giới hạn, camera phía trước, tên đường).
///
/// Kích thước cửa sổ chỉ được đặt MỘT LẦN lúc tạo (px); đổi kích thước từ Cài đặt thì đóng rồi tạo lại cửa sổ. Không đổi
/// kích thước lúc đang chạy (plugin không cho biết đơn vị của resizeOverlay, các bản tự chỉnh làm cửa sổ co giãn lung tung).
///
/// Android 12+ không cho bật dịch vụ nền từ lúc app đã ra nền, nên dịch vụ cửa sổ nổi được bật SẴN khi app đang hiện
/// (cửa sổ ẩn), rồi chỉ ẩn / hiện cửa sổ khi app ra nền / quay lại.
class OverlayBridge with WidgetsBindingObserver {
  OverlayBridge(this.tracker, this.settings);

  final Tracker tracker;
  final AppSettings settings;

  /// Tỉ lệ rộng / cao của cửa sổ; phải khớp với bố cục trong overlay_view.dart (170 / 151).
  static const aspect = 1.13;

  bool _background = false; // app đang ở nền (người dùng đang ở app khác)
  bool? _visible; // cửa sổ nổi đang hiện? null = chưa biết (cửa sổ còn sót từ lần chạy trước, cần đặt lại)
  bool _busy = false;
  bool _again = false;
  bool _running = false; // dịch vụ cửa sổ nổi đang chạy (dù cửa sổ đang ẩn hay hiện): luôn gửi dữ liệu sang đó
  bool? _wasEnabled; // lần đồng bộ trước đã bật cửa sổ nổi chưa (null = chưa đồng bộ lần nào)
  DateTime? _previewUntil; // vừa bật / đổi kích thước: hiện thử vài giây dù app đang ở trước
  Timer? _previewTimer;
  final List<Timer> _bursts = [];
  StreamSubscription<dynamic>? _sub;
  int _shownWidth = -1; // giá trị settings.overlayWidth lúc mở cửa sổ (đổi nguồn gốc khác thì mở lại)
  String _last = '';
  DateTime _lastSend = DateTime.fromMillisecondsSinceEpoch(0);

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
    _previewTimer?.cancel();
    for (final t in _bursts) {
      t.cancel();
    }
    _running = false;
    try {
      await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  /// Cửa sổ nổi vừa khởi động xong và báo "sẵn sàng": gửi ngay số liệu hiện tại (tin gửi trước đó có thể đã mất vì
  /// cửa sổ chưa kịp lắng nghe, mà số liệu không đổi thì sẽ không có tin mới -> cửa sổ cứ hiện "--").
  void _onMessage(dynamic e) {
    if (e is Map && e['cmd'] == 'ready' && _running) _pushNow(force: true);
  }

  bool get _previewActive => _previewUntil != null && DateTime.now().isBefore(_previewUntil!);

  void _startPreview() {
    _previewUntil = DateTime.now().add(const Duration(seconds: 6));
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 6200), _sync);
  }

  /// Sau khi tạo cửa sổ: gửi lại số liệu vài lần (cửa sổ cần chút thời gian để lắng nghe).
  void _scheduleBurst() {
    for (final t in _bursts) {
      t.cancel();
    }
    _bursts.clear();
    for (final ms in const [400, 1200, 2500, 5000]) {
      _bursts.add(Timer(Duration(milliseconds: ms), () => _pushNow(force: true)));
    }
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
    var h = w / aspect;
    if (h > sc.height * 0.6) {
      h = sc.height * 0.6;
      w = h * aspect;
    }
    return (w: w.round(), h: h.round());
  }

  Future<void> _syncOnce() async {
    final active = await FlutterOverlayWindow.isActive();
    final granted = await FlutterOverlayWindow.isPermissionGranted();
    final enabled = settings.floatingOverlay && granted;
    // vừa bật (hoặc vừa cấp quyền xong): hiện thử vài giây để thấy cửa sổ hoạt động ngay trong app
    if (_wasEnabled == false && enabled) _startPreview();
    _wasEnabled = enabled;
    if (!enabled) {
      if (active) await FlutterOverlayWindow.closeOverlay();
      _running = false;
      _visible = false;
      _previewUntil = null;
      return;
    }

    var running = active;
    // Cửa sổ còn chạy từ lần mở app trước (hoặc vừa đổi kích thước trong Cài đặt): tạo lại cho đúng kích thước và đúng
    // trạng thái ẩn / hiện (cửa sổ cũ có thể đang hiện đè lên chính app). Chỉ làm khi app đang hiện, vì dịch vụ cửa sổ
    // nổi không bật lại được từ nền.
    if (running && _shownWidth != settings.overlayWidth && !_background) {
      final resized = _shownWidth >= 0; // đổi kích thước từ Cài đặt (khác với lần mở app đầu tiên)
      await FlutterOverlayWindow.closeOverlay();
      running = false;
      _visible = null;
      if (resized) _startPreview(); // hiện thử cửa sổ với kích thước mới
    }
    if (!running) {
      if (_background) {
        _running = false;
        return; // dịch vụ chỉ bật được khi app đang hiện; người dùng kéo ✕ tắt thì không tự bật lại ở nền
      }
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
      _scheduleBurst();
    }
    _running = true;

    final want = _background || _previewActive;
    if (_visible != want) {
      await FlutterOverlayWindow.setOverlayVisible(visible: want);
      _visible = want;
    }
    // luôn gửi số liệu, cả khi cửa sổ đang ẩn, để lúc hiện lên đã có số liệu thay vì "--"
    await _pushNow(force: true);
  }

  void _push() {
    if (_running) _pushNow();
  }

  Future<void> _pushNow({bool force = false}) async {
    final now = DateTime.now();
    if (!force && now.difference(_lastSend).inMilliseconds < 400) return;
    final data = _data();
    final s = jsonEncode(data);
    // số liệu không đổi thì thôi, nhưng cứ 3 giây gửi lại một lần để cửa sổ mới tạo / vừa hiện chắc chắn có số liệu
    if (!force && s == _last && now.difference(_lastSend) < const Duration(seconds: 3)) return;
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
      'street': t.street,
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
