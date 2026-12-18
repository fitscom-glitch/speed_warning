import 'package:flutter/material.dart';

import '../tracker.dart';
import '../units.dart';
import 'theme.dart';

/// Mở bảng hành trình (bắt đầu / dừng / đặt lại, quãng đường, thời gian, tốc độ). Vuốt xuống hoặc bấm × để ẩn,
/// hành trình vẫn tiếp tục chạy.
Future<void> showTripSheet(BuildContext context, Tracker tracker) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: ListenableBuilder(
          listenable: tracker,
          builder: (_, __) => TripCard(tracker: tracker, onClose: () => Navigator.pop(ctx)),
        ),
      ),
    ),
  );
}

class TripCard extends StatelessWidget {
  const TripCard({super.key, required this.tracker, required this.onClose});

  final Tracker tracker;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = tracker;
    final u = t.units;
    final hasData = t.tripDistanceM > 0 || t.tripElapsed.inSeconds > 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.route, size: 22, color: AppColors.accent),
            const SizedBox(width: 8),
            const Text('Hành trình', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            if (t.tripActive)
              const Padding(
                padding: EdgeInsets.only(left: 8),
                child: Text('● đang ghi', style: TextStyle(fontSize: 12, color: AppColors.danger)),
              ),
            const Spacer(),
            IconButton(
              onPressed: onClose,
              icon: const Icon(Icons.close),
              tooltip: 'Ẩn',
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: t.toggleTrip,
                style: FilledButton.styleFrom(
                  backgroundColor: t.tripActive ? AppColors.danger : AppColors.accent,
                  foregroundColor: t.tripActive ? Colors.white : Colors.black,
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: Icon(t.tripActive ? Icons.stop : Icons.play_arrow),
                label: Text(t.tripActive ? 'Dừng' : (hasData ? 'Tiếp tục' : 'Bắt đầu')),
              ),
            ),
            if (hasData && !t.tripActive) ...[
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: t.resetTrip,
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                icon: const Icon(Icons.refresh),
                label: const Text('Đặt lại'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            _Stat(label: 'Quãng đường', value: u.tripDistance(t.tripDistanceM)),
            _Stat(label: 'Thời gian', value: fmtDuration(t.tripElapsed)),
            _Stat(label: 'Trung bình', value: '${u.fromMps(t.tripAvgMps).round()} ${u.speedLabel}'),
            _Stat(label: 'Tối đa', value: '${u.fromMps(t.tripMaxMps).round()} ${u.speedLabel}'),
          ],
        ),
      ],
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
            child: Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textDim)),
          ),
        ],
      ),
    );
  }
}
