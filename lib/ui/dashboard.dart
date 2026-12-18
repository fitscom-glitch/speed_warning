import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

import '../fines.dart';
import '../models.dart';
import '../settings.dart';
import '../tracker.dart';
import '../units.dart';
import 'speed_gauge.dart';
import 'theme.dart';

/// Bảng đồng hồ: tốc độ, giới hạn, camera phía trước, hành trình.
class DashboardPanel extends StatelessWidget {
  const DashboardPanel({
    super.key,
    required this.tracker,
    required this.settings,
    required this.landscape,
    required this.fullScreen,
    required this.onOpenSettings,
  });

  final Tracker tracker;
  final AppSettings settings;
  final bool landscape;
  final bool fullScreen; // true: không có bản đồ, bảng chiếm cả màn hình
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final t = tracker;
    final over = t.isOver;
    final pad = MediaQuery.of(context).padding;

    final BorderRadius radius = fullScreen
        ? BorderRadius.zero
        : (landscape
            ? const BorderRadius.horizontal(left: Radius.circular(28))
            : const BorderRadius.vertical(top: Radius.circular(28)));

    final top = 14.0 + (fullScreen ? pad.top + 62 : (landscape ? pad.top : 0));
    final left = 16.0 + ((fullScreen || !landscape) ? pad.left : 0);
    final right = 16.0 + pad.right;
    final bottom = 16.0 + pad.bottom;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: radius,
        border: Border.all(
          color: over ? AppColors.danger : AppColors.border,
          width: over ? 3 : 1,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final innerW = c.maxWidth - left - right;
          final innerH = c.maxHeight - top - bottom;
          final wide = landscape && c.maxWidth >= 640;
          final gauge = _gaugeSize(innerW, innerH, wide);

          final speedBlock = _SpeedBlock(tracker: t, gauge: gauge, width: wide ? innerW / 2 : innerW);
          final infoBlock = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _CameraCard(
                cam: t.nextCamera,
                units: t.units,
                overMph: t.overMph,
                speedMph: t.speedMph,
              ),
              const SizedBox(height: 12),
              _TripCard(tracker: t),
            ],
          );

          return SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.fromLTRB(left, top, right, bottom),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (t.error != null) _ErrorCard(tracker: t),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: speedBlock),
                      const SizedBox(width: 16),
                      Expanded(child: infoBlock),
                    ],
                  )
                else ...[
                  speedBlock,
                  const SizedBox(height: 14),
                  infoBlock,
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  double _gaugeSize(double w, double h, bool wide) {
    double s;
    if (wide) {
      s = math.min((w - 16) / 2 * 0.64, h - 50);
    } else if (landscape) {
      s = math.min(w * 0.58, h * 0.55);
    } else {
      s = w * 0.58;
    }
    return math.max(150.0, math.min(s, 270.0));
  }
}

class _SpeedBlock extends StatelessWidget {
  const _SpeedBlock({required this.tracker, required this.gauge, required this.width});

  final Tracker tracker;
  final double gauge;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = tracker;
    final signW = math.max(78.0, math.min(104.0, width - gauge - 12));
    final err = (t.limitValue == null &&
            t.limitLookup == LimitLookup.error &&
            t.limitError != null)
        ? t.limitError
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            SpeedGauge(
              size: gauge,
              speed: t.speed,
              units: t.units,
              limit: t.limitValue,
              state: t.speedState,
              hasFix: t.hasFix,
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LimitSign(
                  limit: t.limitValue,
                  mph: t.mph,
                  width: signW,
                  estimated: t.limit?.estimated ?? false,
                ),
                const SizedBox(height: 12),
                _StatusChip(tracker: t, width: signW + 16),
                if (t.limit != null && t.limit!.source.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      t.limit!.source,
                      style: const TextStyle(fontSize: 10, color: AppColors.textDim),
                    ),
                  ),
              ],
            ),
          ],
        ),
        if (err != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              err,
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: AppColors.textDim),
            ),
          ),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.tracker, required this.width});

  final Tracker tracker;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = tracker;
    String text;
    Color color;
    if (!t.hasFix) {
      text = 'Đang chờ GPS';
      color = AppColors.warn;
    } else if (t.limitValue == null) {
      switch (t.limitLookup) {
        case LimitLookup.error:
          text = 'Lỗi tải dữ liệu';
          color = AppColors.warn;
          break;
        case LimitLookup.none:
          text = 'OSM chưa có giới hạn';
          color = AppColors.textDim;
          break;
        case LimitLookup.idle:
        case LimitLookup.loading:
        case LimitLookup.ok:
          text = 'Đang tải giới hạn…';
          color = AppColors.textDim;
          break;
      }
    } else if (t.isOver) {
      text = 'QUÁ TỐC ĐỘ';
      color = AppColors.danger;
    } else if (t.speedState == SpeedState.near) {
      text = 'Sát giới hạn';
      color = AppColors.warn;
    } else if (t.limit?.estimated ?? false) {
      text = 'Ước tính';
      color = AppColors.textDim;
    } else {
      text = 'Trong giới hạn';
      color = AppColors.ok;
    }
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: color.withAlpha(40),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(140)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
    );
  }
}

class _CameraCard extends StatelessWidget {
  const _CameraCard({
    required this.cam,
    required this.units,
    required this.overMph,
    required this.speedMph,
  });

  final NearbyCamera? cam;
  final Units units;
  final double? overMph;
  final double speedMph;

  // Camera San José (AB 645): hiện mức phạt dự kiến theo tốc độ đang chạy
  String _fineLine() {
    final o = overMph;
    final fine = o == null ? null : Ab645.fineUsd(o, speedMph);
    if (o != null && fine != null) {
      return '+${o.round()} mph so với giới hạn → có thể bị phạt \$$fine';
    }
    return 'Camera ghi nhận từ +11 mph: phạt \$50–\$500';
  }

  // Vị trí camera để hiện: ưu tiên tên giao lộ, bỏ tiền tố "San José • "
  static String? _placeLine(Camera c) {
    final raw = c.place ?? c.name?.replaceFirst('San José • ', '');
    if (raw == null) return null;
    final t = raw.trim();
    return (t.isEmpty || t == 'San José') ? null : t;
  }

  @override
  Widget build(BuildContext context) {
    final c = cam;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: c == null
          ? Container(
              key: const ValueKey('idle'),
              constraints: const BoxConstraints(minHeight: 68),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: AppColors.surfaceHi,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
              ),
              child: const Row(
                children: [
                  Icon(Icons.videocam_off_outlined, color: AppColors.textDim),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Không có camera phía trước',
                      style: TextStyle(color: AppColors.textDim, fontSize: 15),
                    ),
                  ),
                ],
              ),
            )
          : _active(c),
    );
  }

  Widget _active(NearbyCamera c) {
    final red = c.camera.kind == CameraKind.redLight;
    final color = red ? const Color(0xFFFF7043) : AppColors.warn;
    return Container(
      key: ValueKey(c.camera.id),
      constraints: const BoxConstraints(minHeight: 68),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(red ? Icons.traffic : Icons.camera_alt, size: 32, color: Colors.black),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  red ? 'Camera đèn đỏ' : 'Camera đo tốc độ',
                  style: const TextStyle(
                    color: Colors.black,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (_placeLine(c.camera) != null)
                  Text(
                    _placeLine(c.camera)!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.black,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                if (c.camera.note != null && c.camera.note!.isNotEmpty)
                  Text(
                    c.camera.note!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.black87, fontSize: 12),
                  ),
                if (c.camera.isSanJose && !red)
                  Text(
                    _fineLine(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.black,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
          Text(
            units.distance(c.distanceM),
            style: const TextStyle(
              color: Colors.black,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _TripCard extends StatelessWidget {
  const _TripCard({required this.tracker});

  final Tracker tracker;

  @override
  Widget build(BuildContext context) {
    final t = tracker;
    final u = t.units;
    final hasData = t.tripDistanceM > 0 || t.tripElapsed.inSeconds > 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceHi,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.route, size: 20, color: AppColors.accent),
              const SizedBox(width: 8),
              const Text(
                'Hành trình',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              if (hasData && !t.tripActive)
                IconButton(
                  onPressed: t.resetTrip,
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Đặt lại',
                  visualDensity: VisualDensity.compact,
                ),
              FilledButton.icon(
                onPressed: t.toggleTrip,
                style: FilledButton.styleFrom(
                  backgroundColor: t.tripActive ? AppColors.danger : AppColors.accent,
                  foregroundColor: t.tripActive ? Colors.white : Colors.black,
                ),
                icon: Icon(t.tripActive ? Icons.stop : Icons.play_arrow),
                label: Text(t.tripActive ? 'Dừng' : (hasData ? 'Tiếp tục' : 'Bắt đầu')),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _Stat(label: 'Quãng đường', value: u.tripDistance(t.tripDistanceM)),
              _Stat(label: 'Thời gian', value: fmtDuration(t.tripElapsed)),
              _Stat(
                label: 'Trung bình',
                value: '${u.fromMps(t.tripAvgMps).round()} ${u.speedLabel}',
              ),
              _Stat(
                label: 'Tối đa',
                value: '${u.fromMps(t.tripMaxMps).round()} ${u.speedLabel}',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: const TextStyle(fontSize: 11, color: AppColors.textDim),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.tracker});

  final Tracker tracker;

  @override
  Widget build(BuildContext context) {
    final t = tracker;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: AppColors.warn.withAlpha(36),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.warn.withAlpha(120)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: AppColors.warn),
          const SizedBox(width: 10),
          Expanded(child: Text(t.error!, style: const TextStyle(fontSize: 14))),
          TextButton(
            onPressed: () {
              if (t.permissionForever) {
                openAppSettings();
              } else {
                t.start();
              }
            },
            child: Text(t.permissionForever ? 'Mở cài đặt' : 'Thử lại'),
          ),
        ],
      ),
    );
  }
}
