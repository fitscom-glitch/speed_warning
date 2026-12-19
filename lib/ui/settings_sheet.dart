import 'package:flutter/material.dart';

import '../config.dart';
import '../settings.dart';
import '../tracker.dart';
import 'camera_list_screen.dart';
import 'limit_diag_screen.dart';
import 'limit_points_screen.dart';
import 'theme.dart';

void showSettingsSheet(BuildContext context, Tracker tracker) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 620),
    builder: (_) => _SettingsBody(tracker: tracker),
  );
}

class _SettingsBody extends StatelessWidget {
  const _SettingsBody({required this.tracker});

  final Tracker tracker;

  @override
  Widget build(BuildContext context) {
    final s = tracker.settings;
    return ListenableBuilder(
      listenable: Listenable.merge([s, tracker]),
      builder: (context, _) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text('Cài đặt', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),

            _title('Đơn vị tốc độ'),
            SegmentedButton<SpeedUnit>(
              segments: const [
                ButtonSegment(value: SpeedUnit.auto, label: Text('Tự động')),
                ButtonSegment(value: SpeedUnit.mph, label: Text('mph')),
                ButtonSegment(value: SpeedUnit.kmh, label: Text('km/h')),
              ],
              selected: {s.unit},
              onSelectionChanged: (v) => s.update(() => s.unit = v.first),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Tự động: dùng mph khi ở Mỹ, km/h ở nơi khác.',
                style: TextStyle(color: AppColors.textDim, fontSize: 12),
              ),
            ),

            _title('Ngưỡng báo vượt tốc độ: +${s.tolerance} ${tracker.units.speedLabel}'),
            Slider(
              value: s.tolerance.toDouble(),
              min: 0,
              max: 15,
              divisions: 15,
              label: '+${s.tolerance}',
              onChanged: (v) => s.update(() => s.tolerance = v.round()),
            ),

            _title('Âm thanh'),
            _switch('Giọng nói', s.voice, (v) => s.voice = v, s),
            _switch('Âm báo', s.beep, (v) => s.beep = v, s),
            _switch('Rung', s.vibrate, (v) => s.vibrate = v, s),
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.volume_down, color: AppColors.textDim),
                Expanded(
                  child: Slider(
                    value: s.volume,
                    min: 0.2,
                    max: 1.0,
                    onChanged: (v) => s.update(() => s.volume = v),
                  ),
                ),
                const Icon(Icons.volume_up, color: AppColors.textDim),
              ],
            ),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Tiếng Việt')),
                ButtonSegment(value: true, label: Text('English')),
              ],
              selected: {s.english},
              onSelectionChanged: (v) => s.update(() => s.english = v.first),
            ),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: tracker.alerts.test,
              icon: const Icon(Icons.play_circle_outline),
              label: const Text('Nghe thử cảnh báo'),
            ),

            _title('Loại cảnh báo'),
            _switch('Vượt tốc độ', s.speedAlert, (v) => s.speedAlert = v, s),
            _switch('Camera tốc độ / đèn đỏ', s.cameraAlert, (v) => s.cameraAlert = v, s),
            _switch('Đổi giới hạn tốc độ', s.limitChangeAlert, (v) => s.limitChangeAlert = v, s),
            _switch('Mất / có lại tín hiệu GPS', s.gpsAlert, (v) => s.gpsAlert = v, s),

            _title('Bản đồ'),
            _switch('Hiện bản đồ (OpenStreetMap)', s.showMap, (v) => s.showMap = v, s),
            const SizedBox(height: 6),
            SegmentedButton<MapTheme>(
              segments: const [
                ButtonSegment(value: MapTheme.auto, label: Text('Tự động'), icon: Icon(Icons.brightness_auto)),
                ButtonSegment(value: MapTheme.light, label: Text('Sáng'), icon: Icon(Icons.light_mode)),
                ButtonSegment(value: MapTheme.dark, label: Text('Tối'), icon: Icon(Icons.dark_mode)),
              ],
              selected: {s.mapTheme},
              onSelectionChanged: (v) => s.update(() => s.mapTheme = v.first),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Tự động: bản đồ sáng / tối theo chế độ sáng / tối của điện thoại. '
                'Cũng đổi nhanh được bằng nút mặt trời / mặt trăng trên bản đồ.',
                style: TextStyle(color: AppColors.textDim, fontSize: 12),
              ),
            ),

            _title('Nguồn giới hạn tốc độ'),
            Text(
              kTomTomKey.isEmpty
                  ? 'Bản build này chưa có TOMTOM_API_KEY nên đang dùng OpenStreetMap.'
                  : 'Ưu tiên TomTom, dự phòng OpenStreetMap. Hôm nay đã dùng '
                      '${tracker.limitRepo.tomtom.usedToday} yêu cầu TomTom '
                      '(hạn mức miễn phí 2.500/ngày, app tự dừng ở 2.400).',
              style: const TextStyle(color: AppColors.textDim, fontSize: 13),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  onPressed: () {
                    final nav = Navigator.of(context);
                    nav.pop(); // đóng Cài đặt
                    nav.push(MaterialPageRoute<void>(
                      builder: (_) => LimitPointsScreen(tracker: tracker),
                    ));
                  },
                  icon: const Icon(Icons.pin_drop_outlined),
                  label: Text('Điểm giới hạn đã lưu (${tracker.limitRepo.store.count})'),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    nav.push(MaterialPageRoute<void>(
                      builder: (_) => LimitDiagScreen(tracker: tracker),
                    ));
                  },
                  icon: const Icon(Icons.bug_report_outlined),
                  label: const Text('Chẩn đoán giới hạn tốc độ'),
                ),
              ),
            ),
            if (kTomTomKey.isNotEmpty && tracker.limitRepo.tomtomError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Lỗi TomTom gần nhất: ${tracker.limitRepo.tomtomError}',
                  style: const TextStyle(color: AppColors.warn, fontSize: 12),
                ),
              ),
            _title('Camera tốc độ'),
            const Text(
              'Camera lấy từ OpenStreetMap, danh sách riêng trong app và dữ liệu chính thức '
              'của thành phố San José (tự cập nhật khi bạn ở khu vực này).',
              style: TextStyle(color: AppColors.textDim, fontSize: 13),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'San José (luật AB 645): camera chỉ ghi nhận khi vượt giới hạn từ 11 mph. '
                'Phạt dân sự \$50 (11–15 mph), \$100 (16–25), \$200 (từ 26), \$500 (từ 100 mph tốc độ thực), '
                'không trừ điểm bằng lái. Lần đầu 11–15 mph chỉ cảnh báo; 60 ngày đầu chỉ gửi thư cảnh báo.',
                style: TextStyle(color: AppColors.textDim, fontSize: 12),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tracker.camRepo.sanJose.status,
                style: const TextStyle(color: AppColors.accent, fontSize: 12),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () {
                      final nav = Navigator.of(context);
                      nav.pop(); // đóng Cài đặt
                      nav.push(MaterialPageRoute<void>(
                        builder: (_) => CameraListScreen(tracker: tracker),
                      ));
                    },
                    icon: const Icon(Icons.list_alt),
                    label: const Text('Danh sách camera'),
                  ),
                  OutlinedButton.icon(
                    onPressed: tracker.testSanJose,
                    icon: const Icon(Icons.cloud_download_outlined),
                    label: const Text('Tải thử camera San José'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Bản đồ, camera và dữ liệu dự phòng: © OpenStreetMap contributors. '
              'Giới hạn tốc độ: TomTom / OpenStreetMap. '
              'Chỉ mang tính tham khảo, hãy luôn tuân thủ biển báo thực tế.',
              style: TextStyle(color: AppColors.textDim, fontSize: 12),
            ),
            const SizedBox(height: 8),
            const Text(
              'Phiên bản $kAppVersion (build $kAppBuild)',
              style: TextStyle(color: AppColors.textDim, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 8),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.accent,
            letterSpacing: 0.4,
          ),
        ),
      );

  Widget _switch(
    String title,
    bool value,
    void Function(bool) apply,
    AppSettings s, {
    String? subtitle,
  }) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle, style: const TextStyle(fontSize: 12)),
        value: value,
        onChanged: (v) => s.update(() => apply(v)),
      );
}
