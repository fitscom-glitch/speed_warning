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

/// Dải nhỏ hiện tốc độ, biển giới hạn và camera phía trước; nhận dữ liệu từ app chính.
class OverlayView extends StatefulWidget {
  const OverlayView({super.key});

  @override
  State<OverlayView> createState() => _OverlayViewState();
}

class _OverlayViewState extends State<OverlayView> {
  StreamSubscription<dynamic>? _sub;
  Map<String, dynamic>? _d;

  @override
  void initState() {
    super.initState();
    _sub = FlutterOverlayWindow.overlayListener.listen((e) {
      if (e is Map && mounted) setState(() => _d = Map<String, dynamic>.from(e));
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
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
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              speed == null ? '--' : '$speed',
                              style: TextStyle(
                                color: color,
                                fontSize: 60,
                                fontWeight: FontWeight.w800,
                                height: 1.0,
                              ),
                            ),
                            Text(unit, style: const TextStyle(color: AppColors.textDim, fontSize: 14)),
                          ],
                        ),
                        const SizedBox(width: 16),
                        LimitSign(limit: limit, mph: mph, width: 64, estimated: est),
                      ],
                    ),
                    if (cam != null)
                      Container(
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: red ? const Color(0xFFFF7043) : AppColors.warn,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(red ? Icons.traffic : Icons.camera_alt, size: 20, color: Colors.black),
                            const SizedBox(width: 6),
                            Text(
                              '${red ? 'Đèn đỏ' : 'Camera'} • ${cam['dist']}',
                              style: const TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.w800),
                            ),
                            if (place != null)
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 180),
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Text(
                                    place,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.black, fontSize: 13, fontWeight: FontWeight.w700),
                                  ),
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
        ),
      ),
    );
  }
}
