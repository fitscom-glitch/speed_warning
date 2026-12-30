import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

import '../models.dart';
import 'speed_gauge.dart';
import 'theme.dart';

/// Gốc của cửa sổ nổi (chạy trong bộ máy Flutter riêng, xem `overlayMain`).
class OverlayApp extends StatelessWidget {
  const OverlayApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: const OverlayView(),
      );
}

/// Dải nhỏ hiện tốc độ, biển giới hạn và camera phía trước; nhận dữ liệu từ app chính.
///
/// Nội dung luôn co giãn theo cửa sổ (FittedBox lấp đầy cửa sổ), nên phóng to cửa sổ thì chữ và biển to theo.
/// Cửa sổ có tỉ lệ khớp với nội dung: khi có camera phía trước cửa sổ tự cao thêm cho thẻ camera.
///
/// Đổi kích thước bằng tay nắm ở góc dưới bên trái, kéo liên tục và mượt:
/// - Mỗi lần cử động, bề rộng mong muốn được tính từ vị trí ngón tay so với mép phải và mép trên của cửa sổ
///   (hai mép này đứng yên khi cửa sổ neo ở góc trên bên phải), nên không bị "tự đuổi theo chính nó" khi cửa sổ co giãn.
/// - Các yêu cầu đổi kích thước được gộp lại, chỉ gửi yêu cầu mới nhất khi yêu cầu trước đã xong.
/// - Đơn vị của `resizeOverlay` (px hay dp) được học bằng cách đo cửa sổ thật sau khi đổi, không đoán.
/// App chính gửi kèm bề rộng mong muốn (từ Cài đặt); cửa sổ tự điều chỉnh về đúng bề rộng đó.
class OverlayView extends StatefulWidget {
  const OverlayView({super.key});

  @override
  State<OverlayView> createState() => _OverlayViewState();
}

class _OverlayViewState extends State<OverlayView> with WidgetsBindingObserver {
  // Kích thước tự nhiên của nội dung (logical px): cột tốc độ 72 + khe 14 + biển 64, đệm 10 mỗi cạnh.
  static const _natW = 170.0;
  static const _aspectNoCam = 1.75; // phải khớp OverlayBridge.aspectNoCam
  static const _aspectCam = 1.13; // thêm thẻ camera ở dưới

  StreamSubscription<dynamic>? _sub;
  Map<String, dynamic>? _d;
  bool _hasCam = false;

  /// Số px thực tế của cửa sổ ứng với 1 đơn vị trong resizeOverlay (1 = px, dpr = dp). null = chưa đo được.
  double? _unit;

  // Bề rộng mong muốn (px) do app chính gửi; đối chiếu và tự chỉnh nếu cửa sổ lệch quá 6%.
  double _wantW = 0;
  int _reconTries = 0;
  DateTime _lastRecon = DateTime.fromMillisecondsSinceEpoch(0);

  // Đang kéo tay nắm
  bool _resizing = false;
  double _x0 = 0; // khoảng cách từ ngón tay tới mép trái cửa sổ lúc chạm (px)
  double _b0 = 0; // khoảng cách từ ngón tay tới mép dưới cửa sổ lúc chạm (px)
  double _startW = 0;
  double? _pendingW;
  bool _flying = false;

  Completer<bool>? _metricsWaiter;

  ui.FlutterView get _view => WidgetsBinding.instance.platformDispatcher.views.first;
  double get _dpr => _view.devicePixelRatio;
  Size get _screenPx => _view.physicalSize;

  /// Bề rộng cửa sổ hiện tại (px), lấy từ khung nhìn của bộ máy này.
  double get _curW => _view.physicalSize.width;

  double get _aspect => _hasCam ? _aspectCam : _aspectNoCam;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sub = FlutterOverlayWindow.overlayListener.listen((e) {
      if (e is! Map || !mounted) return;
      _onData(Map<String, dynamic>.from(e));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    final c = _metricsWaiter;
    if (c != null && !c.isCompleted) c.complete(true);
  }

  /// Chờ cửa sổ đổi kích thước thật (khung nhìn báo kích thước mới); false nếu quá hạn (vd. cửa sổ đang ẩn).
  Future<bool> _waitMetrics(Duration timeout) {
    final c = Completer<bool>();
    _metricsWaiter = c;
    Timer(timeout, () {
      if (!c.isCompleted) c.complete(false);
    });
    return c.future;
  }

  void _onData(Map<String, dynamic> d) {
    final hasCam = d['cam'] != null;
    final w = d['w'];
    if (w is num && w > 0 && (w.toDouble() - _wantW).abs() > 1) {
      _wantW = w.toDouble();
      _reconTries = 0;
    }
    setState(() => _d = d);
    if (hasCam != _hasCam) {
      _hasCam = hasCam;
      _applyAspect();
    }
    _reconcile();
  }

  /// Giới hạn kích thước: bề rộng 240 px .. 95% màn hình, chiều cao theo tỉ lệ và không quá 60% màn hình.
  ({double w, double h}) _clampSize(double wPx) {
    final sc = _screenPx;
    var w = wPx < 240.0 ? 240.0 : (wPx > sc.width * 0.95 ? sc.width * 0.95 : wPx);
    var h = w / _aspect;
    if (h > sc.height * 0.6) {
      h = sc.height * 0.6;
      w = h * _aspect;
    }
    return (w: w, h: h);
  }

  /// Đặt cửa sổ về bề rộng [wPx] (chiều cao theo tỉ lệ). [learn] = chờ cửa sổ đổi thật rồi đo để học đơn vị.
  Future<void> _applyWidth(double wPx, {required bool drag, bool learn = false}) async {
    final s = _clampSize(wPx);
    final u = _unit ?? _dpr; // chưa biết thì đoán là dp
    final argW = (s.w / u).round();
    final argH = (s.h / u).round();
    if (argW <= 0 || argH <= 0) return;
    final before = _curW;
    final waiter = learn ? _waitMetrics(const Duration(milliseconds: 400)) : null;
    try {
      await FlutterOverlayWindow.resizeOverlay(argW, argH, drag);
    } catch (_) {
      return;
    }
    if (waiter != null) {
      final changed = await waiter;
      final cw = _curW;
      if (changed && before > 0 && (cw - before).abs() > before * 0.03) {
        final learned = cw / argW; // px thực tế trên mỗi đơn vị
        if (learned > 0.4 && learned < 6) _unit = learned;
      }
    }
  }

  /// Khi có / hết camera: giữ nguyên bề rộng, chỉ đổi chiều cao.
  void _applyAspect() {
    if (_resizing) return;
    final w = _curW;
    if (w > 0) _applyWidth(w, drag: true);
  }

  /// Đưa cửa sổ về đúng bề rộng app chính mong muốn (đổi từ Cài đặt, hoặc đơn vị lúc mở cửa sổ bị lệch).
  Future<void> _reconcile() async {
    if (_resizing || _flying || _wantW <= 0) return;
    final cur = _curW;
    if (cur <= 0) return;
    final want = _clampSize(_wantW).w;
    if ((cur - want).abs() / want < 0.06) {
      _reconTries = 0;
      return;
    }
    final now = DateTime.now();
    if (_reconTries >= 4 || now.difference(_lastRecon).inMilliseconds < 1200) return;
    _reconTries++;
    _lastRecon = now;
    await _applyWidth(want, drag: true, learn: true);
  }

  // ---- tay nắm đổi kích thước (góc dưới bên trái) ----

  void _handleDown(PointerDownEvent e) {
    if (_resizing) return;
    final v = _view;
    _resizing = true;
    _startW = _curW;
    _x0 = e.position.dx * _dpr;
    _b0 = v.physicalSize.height - e.position.dy * _dpr;
    _pendingW = null;
    // tắt kéo cửa sổ của plugin trong lúc kéo tay nắm: gửi lại đúng kích thước hiện tại (không đổi gì nếu đã biết đơn vị)
    final u = _unit;
    if (u != null) {
      FlutterOverlayWindow.resizeOverlay(
        (_curW / u).round(),
        (v.physicalSize.height / u).round(),
        false,
      ).catchError((Object _) => null);
    }
    setState(() {});
  }

  void _handleMove(PointerMoveEvent e) {
    if (!_resizing) return;
    final lx = e.position.dx * _dpr;
    final ly = e.position.dy * _dpr;
    final wc = _curW;
    // Mép phải và mép trên đứng yên, nên khoảng cách từ ngón tay tới hai mép này là số đo tuyệt đối:
    // bề rộng mong muốn = (khoảng cách tới mép phải) + (chỗ nắm). Giữ tỉ lệ bằng cách lấy trung bình với suy ra từ chiều cao.
    final fromWidth = (wc - lx) + _x0;
    final fromHeight = (ly + _b0) * _aspect;
    final target = (fromWidth + fromHeight) / 2;
    // làm dịu 40% để vòng điều khiển ổn định kể cả khi đơn vị chưa đo chính xác
    _pendingW = wc + 0.6 * (target - wc);
    if (!_flying) _pump();
  }

  /// Gửi yêu cầu mới nhất; khi một yêu cầu xong mới gửi tiếp yêu cầu mới hơn (không dồn hàng đợi nên không giật).
  Future<void> _pump() async {
    _flying = true;
    var first = true;
    try {
      while (_pendingW != null) {
        final w = _pendingW!;
        _pendingW = null;
        await _applyWidth(w, drag: false, learn: first && _unit == null);
        first = false;
      }
    } finally {
      _flying = false;
    }
  }

  Future<void> _handleUp(PointerEvent e) async {
    if (!_resizing) return;
    _resizing = false;
    _pendingW = null;
    while (_flying) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final w = _curW;
    await _applyWidth(w, drag: true); // bật lại kéo cửa sổ, giữ kích thước hiện tại
    if ((w - _startW).abs() > 8) {
      try {
        await FlutterOverlayWindow.shareData({'cmd': 'size', 'w': _curW.round()});
      } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final speed = d?['speed'] as int?;
    final unit = (d?['unit'] as String?) ?? '';
    final limit = d?['limit'] as int?;
    final mph = (d?['mph'] as bool?) ?? true;
    final est = (d?['est'] as bool?) ?? false;
    final si = (d?['state'] as int?) ?? 0;
    final state = SpeedState.values[(si < 0 || si >= SpeedState.values.length) ? 0 : si];
    final color = stateColor(state);
    final cam = d?['cam'] as Map?;
    final red = cam?['red'] == true;
    final place = cam?['place'] as String?;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SizedBox.expand(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xF20A0E13),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: state == SpeedState.over ? AppColors.danger : AppColors.border, width: 3),
          ),
          child: Stack(
            children: [
              // Positioned.fill cho FittedBox ràng buộc chặt bằng cửa sổ nên nội dung được PHÓNG TO / thu nhỏ theo cửa sổ
              // (đặt trong Center thì ràng buộc lỏng, FittedBox chỉ thu nhỏ chứ không phóng to).
              Positioned.fill(
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            // cột tốc độ có bề rộng cố định (2 chữ số) để nội dung không nhảy khi số đổi
                            SizedBox(
                              width: 72,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      speed == null ? '--' : '$speed',
                                      style: TextStyle(
                                        color: color,
                                        fontSize: 60,
                                        fontWeight: FontWeight.w800,
                                        height: 1.0,
                                      ),
                                    ),
                                  ),
                                  Text(unit, style: const TextStyle(color: AppColors.textDim, fontSize: 14)),
                                ],
                              ),
                            ),
                            const SizedBox(width: 14),
                            LimitSign(limit: limit, mph: mph, width: 64, estimated: est),
                          ],
                        ),
                        if (cam != null)
                          Container(
                            width: _natW - 20, // đúng bề rộng của hàng tốc độ + biển
                            margin: const EdgeInsets.only(top: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: red ? const Color(0xFFFF7043) : AppColors.warn,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                Icon(red ? Icons.traffic : Icons.camera_alt, size: 18, color: Colors.black),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          '${red ? 'Đèn đỏ' : 'Camera'} • ${cam['dist']}',
                                          style: const TextStyle(
                                            color: Colors.black,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w800,
                                            height: 1.2,
                                          ),
                                        ),
                                      ),
                                      if (place != null)
                                        Text(
                                          place,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.black,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            height: 1.25,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              // tay nắm đổi kích thước ở góc dưới bên trái
              Positioned(
                left: 0,
                bottom: 0,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _handleDown,
                  onPointerMove: _handleMove,
                  onPointerUp: _handleUp,
                  onPointerCancel: _handleUp,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.open_in_full,
                          size: 18,
                          color: _resizing ? AppColors.accent : const Color(0xAA8A97A8),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
