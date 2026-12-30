import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../tracker.dart';
import 'theme.dart';

/// Màn hình AOD / HUD (Always-On Display): nền đen hoàn toàn, chữ tối và ít điểm sáng để tiết kiệm pin / tránh burn-in trên
/// màn OLED, vẫn đọc được tốc độ, giới hạn và camera phía trước từ xa. Chạm vào bất kỳ đâu để thoát.
/// Nội dung dịch chuyển vài điểm ảnh (chống burn-in). Giọng nói cảnh báo vẫn chạy như bình thường.
///
/// Chế độ HUD (phản chiếu lên kính lái): đặt điện thoại nằm trên taplô, màn hình hướng lên; bật lật ngang và / hoặc lật dọc để
/// ảnh phản chiếu đọc đúng chiều, và bật "chữ sáng rõ" (chỉ giữ tốc độ, giới hạn, camera; màu sáng hết cỡ). Nhấn giữ màn hình
/// để đổi nhanh kiểu lật: bình thường → lật ngang → lật dọc → lật cả hai.
class AodScreen extends StatefulWidget {
  const AodScreen({super.key, required this.tracker});

  final Tracker tracker;

  @override
  State<AodScreen> createState() => _AodScreenState();
}

class _AodScreenState extends State<AodScreen> {
  Timer? _tick;
  Offset _shift = Offset.zero;
  final _rnd = math.Random();
  DateTime _now = DateTime.now();

  Tracker get t => widget.tracker;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _tick = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      setState(() {
        _now = DateTime.now();
        _shift = Offset(_rnd.nextDouble() * 40 - 20, _rnd.nextDouble() * 40 - 20);
      });
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  /// Đổi nhanh kiểu lật bằng cách nhấn giữ: bình thường → ngang → dọc → cả hai.
  void _cycleFlip() {
    final st = t.settings;
    final cur = (st.aodFlipH ? 1 : 0) + (st.aodFlipV ? 2 : 0);
    final next = (cur + 1) % 4;
    st.update(() {
      st.aodFlipH = (next & 1) != 0;
      st.aodFlipV = (next & 2) != 0;
    });
    HapticFeedback.selectionClick();
  }

  /// Màu tốc độ: AOD thường dùng màu tối; HUD dùng màu sáng hết cỡ để phản chiếu đủ nét.
  Color _speedColor(SpeedState s, bool hud) {
    if (hud) {
      return switch (s) {
        SpeedState.over => AppColors.danger,
        SpeedState.near => AppColors.warn,
        _ => Colors.white,
      };
    }
    switch (s) {
      case SpeedState.over:
        return AppColors.danger;
      case SpeedState.near:
        return AppColors.warn.withAlpha(210);
      default:
        return AppColors.accent.withAlpha(150);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).maybePop(),
        onLongPress: _cycleFlip,
        child: SafeArea(
          child: ListenableBuilder(
            listenable: Listenable.merge([t, t.settings]),
            builder: (context, _) {
              final st = t.settings;
              final hud = st.aodHud;
              final speed = t.hasFix ? '${t.speed.round()}' : '--';
              final limit = t.limitValue;
              final cam = t.nextCamera;
              final red = cam?.camera.kind == CameraKind.redLight;
              final over = t.speedState == SpeedState.over;
              final hh = _now.hour.toString().padLeft(2, '0');
              final mm = _now.minute.toString().padLeft(2, '0');
              final content = Center(
                child: Transform.translate(
                  offset: _shift,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!hud) ...[
                            Text('$hh:$mm', style: const TextStyle(color: Color(0xFF4A5560), fontSize: 36, height: 1.0)),
                            const SizedBox(height: 24),
                          ],
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    speed,
                                    style: TextStyle(
                                      color: _speedColor(t.speedState, hud),
                                      fontSize: 200,
                                      fontWeight: FontWeight.w300,
                                      height: 1.0,
                                    ),
                                  ),
                                  Text(
                                    t.units.speedLabel,
                                    style: TextStyle(
                                      color: hud ? Colors.white : const Color(0xFF4A5560),
                                      fontSize: 30,
                                      height: 1.2,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(width: 48),
                              // biển giới hạn dạng khung viền mờ, không tô trắng để đỡ sáng
                              Container(
                                width: 120,
                                height: 120,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: over ? AppColors.danger : (hud ? Colors.white : const Color(0xFF8A8F96)),
                                    width: hud ? 6 : 4,
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'LIMIT',
                                      style: TextStyle(
                                        color: hud ? Colors.white : const Color(0xFF6B737C),
                                        fontSize: 18,
                                        height: 1.0,
                                      ),
                                    ),
                                    Text(
                                      limit == null ? '--' : '${t.limit?.estimated == true ? '~' : ''}$limit',
                                      style: TextStyle(
                                        color: hud ? Colors.white : const Color(0xFFB8BEC6),
                                        fontSize: 64,
                                        fontWeight: FontWeight.w600,
                                        height: 1.1,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (cam != null) ...[
                            const SizedBox(height: 28),
                            Text(
                              '${red ? 'Đèn đỏ' : 'Camera'} • ${t.units.distance(cam.distanceM)}',
                              style: TextStyle(
                                color: hud ? AppColors.warn : AppColors.warn.withAlpha(220),
                                fontSize: 40,
                                fontWeight: FontWeight.w700,
                                height: 1.0,
                              ),
                            ),
                          ],
                          if (!hud && t.street != null && t.street!.trim().isNotEmpty) ...[
                            const SizedBox(height: 18),
                            Text(
                              t.street!.trim(),
                              style: const TextStyle(color: Color(0xFF4A5560), fontSize: 24, height: 1.0),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
              // lật ngang / dọc cho ảnh phản chiếu trên kính lái đọc đúng chiều
              return Transform(
                alignment: Alignment.center,
                transform: Matrix4.diagonal3Values(st.aodFlipH ? -1.0 : 1.0, st.aodFlipV ? -1.0 : 1.0, 1.0),
                child: content,
              );
            },
          ),
        ),
      ),
    );
  }
}
