import 'dart:async';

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

/// Dải nhỏ hiện tốc độ, biển giới hạn và hàng thông tin phía dưới (camera phía trước, nếu không có thì tên đường);
/// nhận dữ liệu từ app chính.
///
/// Cửa sổ KHÔNG BAO GIỜ đổi kích thước lúc đang chạy: kích thước được đặt một lần khi cửa sổ được tạo (xem
/// `OverlayBridge`), nội dung co giãn lấp đầy cửa sổ. Hàng dưới luôn có chỗ (cao cố định) nên có / hết camera cũng không
/// làm cửa sổ co giãn hay nhảy. (Các bản trước tự đổi kích thước liên tục để khớp nội dung và học đơn vị của plugin;
/// vòng điều khiển đó dao động làm cửa sổ thu nhỏ dần và nhảy lung tung.)
class OverlayView extends StatefulWidget {
  const OverlayView({super.key});

  @override
  State<OverlayView> createState() => _OverlayViewState();
}

class _OverlayViewState extends State<OverlayView> {
  // Kích thước tự nhiên của nội dung (logical px): cột tốc độ 72 + khe 14 + biển 64, đệm 10 mỗi cạnh;
  // hàng dưới rộng 150, cao 46, cách trên 8. Tỉ lệ rộng / cao = 170 / 151 ≈ 1,13 (OverlayBridge.aspect).
  static const _rowW = 150.0;
  static const _rowH = 46.0;

  StreamSubscription<dynamic>? _sub;
  Map<String, dynamic>? _d;

  @override
  void initState() {
    super.initState();
    _sub = FlutterOverlayWindow.overlayListener.listen((e) {
      if (e is! Map || !mounted) return;
      if (e['cmd'] != null) return; // chỉ nhận bản tin số liệu
      setState(() => _d = Map<String, dynamic>.from(e));
    });
    // báo cho app chính biết cửa sổ đã sẵn sàng nhận số liệu (tin gửi sớm hơn có thể đã mất)
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      try {
        await FlutterOverlayWindow.shareData({'cmd': 'ready'});
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Widget _infoRow(Map? cam, String? street) {
    if (cam != null) {
      final red = cam['red'] == true;
      final place = cam['place'] as String?;
      return Container(
        width: _rowW,
        height: _rowH,
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 8),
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
                mainAxisAlignment: MainAxisAlignment.center,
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
      );
    }
    final st = street?.trim();
    return Container(
      width: _rowW,
      height: _rowH,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceHi,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.place, size: 16, color: AppColors.textDim),
          const SizedBox(width: 6),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                (st == null || st.isEmpty) ? '—' : st,
                maxLines: 1,
                style: const TextStyle(color: AppColors.textDim, fontSize: 15, height: 1.2),
              ),
            ),
          ),
        ],
      ),
    );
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
    final street = d?['street'] as String?;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SizedBox.expand(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xF20A0E13),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: state == SpeedState.over ? AppColors.danger : AppColors.border, width: 3),
          ),
          // Positioned.fill: FittedBox bị ràng buộc chặt bằng cửa sổ nên nội dung phóng to / thu nhỏ theo cửa sổ
          child: Stack(
            children: [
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
                        _infoRow(cam, street),
                      ],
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
