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

  // Kích thước cửa sổ hiện tại (px) và đơn vị mà resizeOverlay đang dùng (1 = px; dpr = dp). Đơn vị được dò lần đầu.
  double _wPx = 0;
  double _unit = 1.0;
  bool _calibrated = false;
  double _dragW = 0;
  double _dragAccum = 0;
  DateTime _lastResize = DateTime.fromMillisecondsSinceEpoch(0);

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
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  double get _aspect => _hasCam ? _aspectCam : _aspectNoCam;

  /// Bề rộng cửa sổ hiện tại (px), lấy từ khung nhìn của bộ máy này.
  double get _curW => _view.physicalSize.width;

  /// Đổi kích thước cửa sổ về (wPx, wPx / tỉ lệ) và nhớ bề rộng.
  Future<void> _resizeTo(double wPx) async {
    final sc = _screenPx;
    var w = wPx.clamp(240.0, sc.width * 0.95).toDouble();
    var h = w / _aspect;
    if (h > sc.height * 0.6) {
      h = sc.height * 0.6;
      w = h * _aspect;
    }
    _wPx = w;
    try {
      await FlutterOverlayWindow.resizeOverlay((w / _unit).round(), (h / _unit).round(), true);
    } catch (_) {}
    if (!_calibrated) _calibrate(w, h);
  }

  /// Khi có / hết camera: giữ nguyên bề rộng, chỉ đổi chiều cao.
  void _applyAspect() {
    final w = _wPx > 0 ? _wPx : _curW;
    _resizeTo(w);
  }

  /// Lần đầu đổi kích thước: đo bề rộng thực tế để biết plugin tính theo px hay dp rồi sửa nếu lệch.
  Future<void> _calibrate(double wantW, double wantH) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted || _calibrated) return;
    final actual = _curW;
    if (actual <= 0) return;
    final r = actual / wantW;
    _calibrated = true;
    if (r > 1.12 && _dpr > 1.12) {
      // cửa sổ to hơn yêu cầu khoảng dpr lần: plugin tính theo dp
      _unit = _dpr;
      try {
        await FlutterOverlayWindow.resizeOverlay((wantW / _unit).round(), (wantH / _unit).round(), true);
      } catch (_) {}
    }
  }

  // ---- kéo góc dưới bên trái để đổi kích thước ----

  void _dragStart(DragStartDetails d) {
    _dragW = _curW;
    _dragAccum = 0;
  }

  void _dragUpdate(DragUpdateDetails d) {
    // cửa sổ neo ở góc trên bên phải: kéo sang trái / xuống dưới thì to ra
    _dragAccum += (-d.delta.dx + d.delta.dy * _aspect) / 2 * _dpr;
    final now = DateTime.now();
    if (now.difference(_lastResize).inMilliseconds < 60) return;
    _lastResize = now;
    _resizeTo(_dragW + _dragAccum);
  }

  Future<void> _dragEnd(DragEndDetails d) async {
    await _resizeTo(_dragW + _dragAccum);
    try {
      await FlutterOverlayWindow.shareData({'cmd': 'size', 'w': _wPx.round()});
    } catch (_) {}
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
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: _dragStart,
                  onPanUpdate: _dragUpdate,
                  onPanEnd: _dragEnd,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: const Icon(Icons.open_in_full, size: 16, color: Color(0xAA8A97A8)),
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
