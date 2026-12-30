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
/// Cửa sổ có tỉ lệ khớp với nội dung (không thừa viền đen): khi có camera phía trước cửa sổ tự cao thêm cho thẻ camera.
/// Kéo góc dưới bên trái để phóng to / thu nhỏ (giữ tỉ lệ); bề rộng mới được gửi về app chính để nhớ.
class OverlayView extends StatefulWidget {
  const OverlayView({super.key});

  @override
  State<OverlayView> createState() => _OverlayViewState();
}

class _OverlayViewState extends State<OverlayView> {
  // Kích thước tự nhiên của nội dung (logical px): cột tốc độ 72 + khe 14 + biển 64, đệm 10 mỗi cạnh.
  static const _natW = 170.0;
  static const _aspectNoCam = 1.75; // phải khớp OverlayBridge.aspectNoCam
  static const _aspectCam = 1.13; // thêm thẻ camera ở dưới

  StreamSubscription<dynamic>? _sub;
  Map<String, dynamic>? _d;
  bool _hasCam = false;

  // Kích thước cửa sổ hiện tại (px) và đơn vị mà resizeOverlay đang dùng (1 = px; dpr = dp). Đơn vị được dò lúc khởi động.
  double _wPx = 0;
  double _unit = 1.0;
  bool _calibrated = false;

  // Đang kéo tay nắm đổi kích thước
  bool _resizing = false;
  double _startW = 0;
  double _acc = 0;

  ui.FlutterView get _view => WidgetsBinding.instance.platformDispatcher.views.first;
  double get _dpr => _view.devicePixelRatio;
  Size get _screenPx => _view.physicalSize;

  @override
  void initState() {
    super.initState();
    _sub = FlutterOverlayWindow.overlayListener.listen((e) {
      if (e is! Map || !mounted) return;
      final d = Map<String, dynamic>.from(e);
      final hasCam = d['cam'] != null;
      setState(() => _d = d);
      if (hasCam != _hasCam) {
        _hasCam = hasCam;
        _applyAspect();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _calibrateAtStart());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  double get _aspect => _hasCam ? _aspectCam : _aspectNoCam;

  /// Bề rộng cửa sổ hiện tại (px), lấy từ khung nhìn của bộ máy này.
  double get _curW => _view.physicalSize.width;

  /// Đổi kích thước cửa sổ về (wPx, wPx / tỉ lệ). [drag] = false tạm tắt chế độ kéo cửa sổ của plugin (đang kéo tay nắm).
  Future<void> _resizeTo(double wPx, {bool drag = true}) async {
    final sc = _screenPx;
    var w = wPx.clamp(240.0, sc.width * 0.95).toDouble();
    var h = w / _aspect;
    if (h > sc.height * 0.6) {
      h = sc.height * 0.6;
      w = h * _aspect;
    }
    _wPx = w;
    try {
      await FlutterOverlayWindow.resizeOverlay((w / _unit).round(), (h / _unit).round(), drag);
    } catch (_) {}
  }

  /// Khi có / hết camera: giữ nguyên bề rộng, chỉ đổi chiều cao.
  void _applyAspect() {
    if (_resizing) return;
    _resizeTo(_wPx > 0 ? _wPx : _curW);
  }

  /// Lúc khởi động (cửa sổ đang ẩn): yêu cầu đúng kích thước hiện tại rồi đo lại để biết plugin tính theo px hay dp.
  /// Nếu cửa sổ to hơn yêu cầu khoảng dpr lần thì plugin tính theo dp: đổi đơn vị và yêu cầu lại.
  Future<void> _calibrateAtStart() async {
    final view = _view;
    final w = view.physicalSize.width, h = view.physicalSize.height;
    if (w <= 0 || h <= 0) return;
    try {
      await FlutterOverlayWindow.resizeOverlay(w.round(), h.round(), true);
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    final r = _curW / w;
    _calibrated = true;
    if (r > 1.12 && _dpr > 1.12) {
      _unit = _dpr;
      try {
        await FlutterOverlayWindow.resizeOverlay((w / _unit).round(), (h / _unit).round(), true);
      } catch (_) {}
    }
  }

  // ---- tay nắm đổi kích thước (góc dưới bên trái) ----
  // Không đổi kích thước liên tục lúc kéo (cửa sổ dịch chuyển dưới ngón tay làm số đo sai và nhảy lung tung):
  // chạm vào tay nắm thì tắt chế độ kéo cửa sổ, đo quãng ngón tay kéo, thả tay mới đổi kích thước một lần.

  Future<void> _handleDown(PointerDownEvent e) async {
    if (!_calibrated) return;
    _resizing = true;
    _startW = _curW;
    _acc = 0;
    // tắt kéo cửa sổ của plugin trong lúc kéo tay nắm (giữ nguyên kích thước hiện tại)
    await _resizeTo(_startW, drag: false);
    if (mounted) setState(() {});
  }

  void _handleMove(PointerMoveEvent e) {
    if (!_resizing) return;
    // kéo sang trái / xuống dưới thì to ra (cửa sổ neo ở góc trên bên phải)
    _acc += (-e.delta.dx + e.delta.dy * _aspect) / 2 * _dpr;
    if (mounted) setState(() {});
  }

  Future<void> _handleUp(PointerEvent e) async {
    if (!_resizing) return;
    final target = _startW + _acc;
    _resizing = false;
    _acc = 0;
    await _resizeTo(target); // bật lại kéo cửa sổ
    if ((target - _startW).abs() > 8) {
      try {
        await FlutterOverlayWindow.shareData({'cmd': 'size', 'w': _wPx.round()});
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
              Center(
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
              if (_resizing)
                Positioned(
                  top: 6,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Text(
                      _acc >= 0 ? 'Thả tay để phóng to' : 'Thả tay để thu nhỏ',
                      style: const TextStyle(color: AppColors.accent, fontSize: 11),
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
