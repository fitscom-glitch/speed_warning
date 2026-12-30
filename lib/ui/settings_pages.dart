import 'package:flutter/material.dart';

import '../config.dart';
import '../data/offline_pack.dart';
import '../data/tomtom.dart' show TomTomSpeedLimit;
import '../settings.dart';
import '../tracker.dart';
import 'api_keys_page.dart';
import 'camera_list_screen.dart';
import 'limit_diag_screen.dart';
import 'ca_camera_list_screen.dart';
import 'limit_points_screen.dart';
import 'aod_screen.dart';
import 'overlay_settings.dart';
import 'settings_widgets.dart';
import 'theme.dart';

// ------------------------------------------------------------------ Âm thanh & cảnh báo

class AlertsPage extends StatelessWidget {
  const AlertsPage({super.key, required this.tracker});

  final Tracker tracker;

  @override
  Widget build(BuildContext context) {
    final s = tracker.settings;
    return SettingsScaffold(
      tracker: tracker,
      title: 'Âm thanh & cảnh báo',
      builder: (context) => [
        SettingsGroup(
          title: 'Âm thanh',
          children: [
            settingsSwitch('Giọng nói', s.voice, (v) => s.voice = v, s),
            settingsSwitch('Âm báo', s.beep, (v) => s.beep = v, s),
            settingsSwitch('Rung', s.vibrate, (v) => s.vibrate = v, s),
            settingsLabel('Âm lượng'),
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
            settingsLabel('Ngôn ngữ giọng nói'),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Tiếng Việt')),
                ButtonSegment(value: true, label: Text('English')),
              ],
              selected: {s.english},
              onSelectionChanged: (v) => s.update(() => s.english = v.first),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: tracker.alerts.test,
                icon: const Icon(Icons.play_circle_outline),
                label: const Text('Nghe thử cảnh báo'),
              ),
            ),
            const SizedBox(height: 6),
          ],
        ),
        SettingsGroup(
          title: 'Loại cảnh báo',
          children: [
            settingsSwitch('Vượt tốc độ', s.speedAlert, (v) => s.speedAlert = v, s),
            settingsSwitch('Camera tốc độ / đèn đỏ', s.cameraAlert, (v) => s.cameraAlert = v, s),
            settingsSwitch('Đổi giới hạn tốc độ', s.limitChangeAlert, (v) => s.limitChangeAlert = v, s),
            settingsSwitch('Mất / có lại tín hiệu GPS', s.gpsAlert, (v) => s.gpsAlert = v, s),
          ],
        ),
        SettingsGroup(
          title: 'Ngưỡng báo vượt tốc độ',
          children: [
            settingsLabel('Báo khi vượt quá +${s.tolerance} ${tracker.units.speedLabel}'),
            Slider(
              value: s.tolerance.toDouble(),
              min: 0,
              max: 15,
              divisions: 15,
              label: '+${s.tolerance}',
              onChanged: (v) => s.update(() => s.tolerance = v.round()),
            ),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ Hiển thị & bản đồ

class DisplayPage extends StatelessWidget {
  const DisplayPage({super.key, required this.tracker});

  final Tracker tracker;

  @override
  Widget build(BuildContext context) {
    final s = tracker.settings;
    return SettingsScaffold(
      tracker: tracker,
      title: 'Hiển thị & bản đồ',
      builder: (context) => [
        SettingsGroup(
          title: 'Đơn vị tốc độ',
          children: [
            const SizedBox(height: 4),
            SegmentedButton<SpeedUnit>(
              segments: const [
                ButtonSegment(value: SpeedUnit.auto, label: Text('Tự động')),
                ButtonSegment(value: SpeedUnit.mph, label: Text('mph')),
                ButtonSegment(value: SpeedUnit.kmh, label: Text('km/h')),
              ],
              selected: {s.unit},
              onSelectionChanged: (v) => s.update(() => s.unit = v.first),
            ),
            settingsHint('Tự động: dùng mph khi ở Mỹ, km/h ở nơi khác.'),
          ],
        ),
        SettingsGroup(
          title: 'Bản đồ',
          children: [
            settingsSwitch('Hiện bản đồ (OpenStreetMap)', s.showMap, (v) => s.showMap = v, s),
            settingsLabel('Giao diện bản đồ'),
            SegmentedButton<MapTheme>(
              segments: const [
                ButtonSegment(value: MapTheme.auto, label: Text('Tự động'), icon: Icon(Icons.brightness_auto)),
                ButtonSegment(value: MapTheme.light, label: Text('Sáng'), icon: Icon(Icons.light_mode)),
                ButtonSegment(value: MapTheme.dark, label: Text('Tối'), icon: Icon(Icons.dark_mode)),
              ],
              selected: {s.mapTheme},
              onSelectionChanged: (v) => s.update(() => s.mapTheme = v.first),
            ),
            settingsHint(
              'Tự động: bản đồ sáng / tối theo chế độ sáng / tối của điện thoại. '
              'Cũng đổi nhanh được bằng nút mặt trời / mặt trăng trên bản đồ.',
            ),
          ],
        ),
        OverlaySettingsGroup(settings: s),
        SettingsGroup(
          title: 'Màn hình AOD',
          children: [
            settingsHint(
              'Màn đen tiết kiệm pin cho màn OLED: chỉ hiện giờ, tốc độ, giới hạn và camera phía trước, tự dịch chuyển vài '
              'điểm ảnh để tránh burn-in. Chạm vào màn hình để thoát; cảnh báo bằng giọng nói vẫn chạy như bình thường. '
              'Cũng mở được bằng nút trăng ở thanh trên cùng.',
              top: 8,
            ),
            settingsLabel('Tự vào AOD sau (phút không chạm màn hình)'),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Tắt')),
                ButtonSegment(value: 1, label: Text('1')),
                ButtonSegment(value: 3, label: Text('3')),
                ButtonSegment(value: 5, label: Text('5')),
                ButtonSegment(value: 10, label: Text('10')),
              ],
              selected: {const [0, 1, 3, 5, 10].contains(s.aodAutoMinutes) ? s.aodAutoMinutes : 0},
              onSelectionChanged: (v) => s.update(() => s.aodAutoMinutes = v.first),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Chế độ HUD: chữ sáng rõ'),
              subtitle: const Text(
                'Chỉ hiện tốc độ, giới hạn và camera bằng màu sáng hết cỡ để ảnh phản chiếu lên kính lái đủ nét.',
                style: TextStyle(fontSize: 12),
              ),
              value: s.aodHud,
              onChanged: (v) => s.update(() => s.aodHud = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Lật ngang (gương)'),
              subtitle: const Text(
                'Dùng khi đặt điện thoại nằm ngang trên taplô, đỉnh màn hình quay về phía người lái, hoặc khi dùng màn hình ngang.',
                style: TextStyle(fontSize: 12),
              ),
              value: s.aodFlipH,
              onChanged: (v) => s.update(() => s.aodFlipH = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Lật dọc'),
              subtitle: const Text(
                'Dùng khi đặt điện thoại nằm trên taplô, màn hình hướng lên, đỉnh màn hình quay về phía kính lái.',
                style: TextStyle(fontSize: 12),
              ),
              value: s.aodFlipV,
              onChanged: (v) => s.update(() => s.aodFlipV = v),
            ),
            settingsHint(
              'Mở AOD rồi nhấn giữ màn hình để đổi nhanh kiểu lật (bình thường, ngang, dọc, cả hai) cho đến khi ảnh phản '
              'chiếu đọc đúng chiều. Nên tăng độ sáng màn hình trong Android khi dùng HUD ban ngày.',
              top: 0,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => AodScreen(tracker: tracker)),
                ),
                icon: const Icon(Icons.nightlight_round),
                label: const Text('Mở AOD / HUD ngay'),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ Giới hạn tốc độ

class LimitsPage extends StatelessWidget {
  const LimitsPage({super.key, required this.tracker});

  final Tracker tracker;

  /// Mô tả ngắn nguồn giới hạn đang dùng và mức đã dùng.
  static String _sourceSummary(Tracker t) {
    final tt = t.limitRepo.tomtom;
    final mb = t.limitRepo.mapbox;
    if (!tt.enabled && !mb.enabled) {
      return 'Chưa có key TomTom hay Mapbox nên đang dùng OpenStreetMap. Thêm key ở mục Quản lý API key.';
    }
    final parts = <String>[];
    if (tt.enabled) {
      parts.add('TomTom (${tt.usingUserKey ? "${tt.keys.length} key nhập trong app" : "key của bản build"}): '
          'key đang dùng hôm nay ${tt.usedToday}/${TomTomSpeedLimit.dailyCap} yêu cầu');
    }
    if (mb.enabled) {
      parts.add('Mapbox (${mb.usingUserKey ? "${mb.keys.length} key nhập trong app" : "key của bản build"}): '
          'key đang dùng ${mb.usedMonth}/${mb.stopAt} yêu cầu trong tháng');
    }
    return '${parts.join('. ')}. Dự phòng cuối: OpenStreetMap.';
  }

  @override
  Widget build(BuildContext context) {
    final s = tracker.settings;
    final repo = tracker.limitRepo;
    return SettingsScaffold(
      tracker: tracker,
      title: 'Giới hạn tốc độ',
      builder: (context) => [
        SettingsGroup(
          title: 'Nguồn dữ liệu',
          children: [
            settingsHint(_sourceSummary(tracker), top: 8),
            settingsLabel('Nguồn hỏi trước'),
            SegmentedButton<LimitSource>(
              segments: const [
                ButtonSegment(value: LimitSource.tomtom, label: Text('TomTom')),
                ButtonSegment(value: LimitSource.mapbox, label: Text('Mapbox')),
              ],
              selected: {s.limitSource},
              onSelectionChanged: (v) => s.update(() => s.limitSource = v.first),
            ),
            settingsHint(
              'Nguồn được chọn hỏi trước; nếu lỗi, hết hạn mức hoặc không có dữ liệu thì dùng nguồn còn lại, '
              'cuối cùng là OpenStreetMap. Chỉ nguồn có key mới được dùng.',
              bottom: 8,
            ),
            settingsSwitch(
              'Hỏi trước giới hạn phía trước xe',
              s.prefetchAhead,
              (v) => s.prefetchAhead = v,
              s,
              subtitle: 'Hiện biển mới ngay khi tới nơi nhưng tốn thêm lượt TomTom / Mapbox. Tắt để tiết kiệm hạn mức.',
            ),
          ],
        ),
        const SizedBox(height: 14),
        SettingsNavTile(
          icon: Icons.vpn_key_outlined,
          title: 'Quản lý API key',
          subtitle: 'TomTom: ${s.tomtomKeys.length} key · Mapbox: ${s.mapboxKeys.length} key',
          color: const Color(0xFFFF7043),
          onTap: () => openSettingsPage(context, (_) => ApiKeysHubPage(tracker: tracker)),
        ),
        SettingsNavTile(
          icon: Icons.pin_drop_outlined,
          title: 'Điểm giới hạn đã lưu',
          subtitle: '${repo.store.count} điểm trong kho (nhớ 30 ngày)',
          color: const Color(0xFF7C9CFF),
          onTap: () => openSettingsPage(context, (_) => LimitPointsScreen(tracker: tracker)),
        ),
        SettingsNavTile(
          icon: Icons.bug_report_outlined,
          title: 'Chẩn đoán giới hạn tốc độ',
          subtitle: 'Xem nguồn, lỗi, lượt dùng và vị trí hiện tại',
          color: const Color(0xFF8A97A8),
          onTap: () => openSettingsPage(context, (_) => LimitDiagScreen(tracker: tracker)),
        ),
        if (repo.tomtom.enabled && repo.tomtomError != null)
          settingsHint('Lỗi TomTom gần nhất: ${repo.tomtomError}', color: AppColors.warn),
        if (repo.mapbox.enabled && repo.mapboxError != null)
          settingsHint('Lỗi Mapbox gần nhất: ${repo.mapboxError}', color: AppColors.warn),
      ],
    );
  }
}

// ------------------------------------------------------------------ Dữ liệu offline

class OfflinePage extends StatelessWidget {
  const OfflinePage({super.key, required this.tracker});

  final Tracker tracker;

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      tracker: tracker,
      title: 'Dữ liệu offline',
      builder: (context) => [
        SettingsGroup(
          children: [
            OfflineSection(key: const ValueKey('offline-section'), tracker: tracker),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ Camera tốc độ

class CameraPage extends StatelessWidget {
  const CameraPage({super.key, required this.tracker});

  final Tracker tracker;

  @override
  Widget build(BuildContext context) {
    final s = tracker.settings;
    return SettingsScaffold(
      tracker: tracker,
      title: 'Camera tốc độ',
      builder: (context) => [
        SettingsGroup(
          title: 'Cảnh báo',
          children: [
            settingsSwitch('Cảnh báo camera tốc độ / đèn đỏ', s.cameraAlert, (v) => s.cameraAlert = v, s),
          ],
        ),
        SettingsGroup(
          title: 'Nguồn camera',
          children: [
            settingsHint(
              'Camera lấy từ OpenStreetMap, danh sách riêng trong app và dữ liệu chính thức '
              'của thành phố San José (tự cập nhật khi bạn ở khu vực này).',
              top: 8,
            ),
            settingsHint(tracker.camRepo.sanJose.status, color: AppColors.accent),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => openSettingsPage(context, (_) => CameraListScreen(tracker: tracker)),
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
            const SizedBox(height: 8),
          ],
        ),
        SettingsGroup(
          title: 'Camera California (offline)',
          children: [
            settingsHint(
              'Tải một lần toàn bộ camera tốc độ / đèn đỏ đã có trên OpenStreetMap trong bang California về máy để vẫn '
              'cảnh báo khi mất mạng; xem từng vị trí và nhập thêm danh sách CSV / link trong "Danh sách camera California". '
              'Danh sách San José ở trên vẫn tách riêng và được ưu tiên khi trùng vị trí.',
              top: 8,
            ),
            settingsHint(tracker.camRepo.ca.status, color: AppColors.accent),
            if (tracker.camRepo.ca.message != null) settingsHint(tracker.camRepo.ca.message!),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => openSettingsPage(context, (_) => CaCameraListScreen(tracker: tracker)),
                  icon: const Icon(Icons.list_alt),
                  label: const Text('Danh sách camera California'),
                ),
                OutlinedButton.icon(
                  onPressed: tracker.camRepo.ca.busy ? null : tracker.downloadCaCameras,
                  icon: const Icon(Icons.cloud_download_outlined),
                  label: Text(tracker.camRepo.ca.osmCount == 0 ? 'Tải từ OpenStreetMap' : 'Cập nhật từ OpenStreetMap'),
                ),
              ],
            ),
            settingsHint(
              'Dữ liệu © OpenStreetMap contributors (ODbL). Chỉ gồm camera cộng đồng đã ghi trên bản đồ nên có thể thiếu '
              'so với thực tế; điểm "đề xuất" chưa lắp không được tính. Cần mạng một lần để tải.',
              bottom: 8,
            ),
          ],
        ),
        SettingsGroup(
          title: 'San José (luật AB 645)',
          children: [
            settingsHint(
              'Camera chỉ ghi nhận khi vượt giới hạn từ 11 mph. '
              'Phạt dân sự \$50 (11–15 mph), \$100 (16–25), \$200 (từ 26), \$500 (từ 100 mph tốc độ thực), '
              'không trừ điểm bằng lái. Lần đầu 11–15 mph chỉ cảnh báo; 60 ngày đầu chỉ gửi thư cảnh báo.',
              top: 8,
              bottom: 8,
            ),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ Giới thiệu

class AboutPage extends StatelessWidget {
  const AboutPage({super.key, required this.tracker});

  final Tracker tracker;

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      tracker: tracker,
      title: 'Giới thiệu & nguồn dữ liệu',
      builder: (context) => [
        SettingsGroup(
          title: 'Nguồn dữ liệu',
          children: [
            settingsHint(
              'Bản đồ, camera và dữ liệu dự phòng: © OpenStreetMap contributors. '
              'Giới hạn tốc độ: TomTom / Mapbox (© Mapbox) / OpenStreetMap; gói offline khu vực San José còn dùng dữ liệu đường phố '
              'của City of San José (data.sanjoseca.gov, CC BY 4.0). '
              'Chỉ mang tính tham khảo, hãy luôn tuân thủ biển báo thực tế.',
              top: 8,
              bottom: 8,
            ),
          ],
        ),
        SettingsGroup(
          title: 'Phiên bản',
          children: [
            settingsHint('Phiên bản $kAppVersion (build $kAppBuild)', top: 8, bottom: 4),
            settingsHint('Tác giả: Trung Nguyễn', top: 0, bottom: 8),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ Gói offline (chuyển từ màn Cài đặt cũ)

/// Gói dữ liệu giới hạn tốc độ offline: tải theo khu vực, dừng / tải tiếp, xoá, bật tắt cách dùng.
class OfflineSection extends StatefulWidget {
  const OfflineSection({super.key, required this.tracker});

  final Tracker tracker;

  @override
  State<OfflineSection> createState() => _OfflineSectionState();
}

class _OfflineSectionState extends State<OfflineSection> {
  int _radiusKm = 10;
  String? _hint;

  // Hộp bao thành phố San José (xấp xỉ)
  static const _sjS = 37.12, _sjW = -122.05, _sjN = 37.47, _sjE = -121.57;

  Future<bool> _confirm(String title, String body, String ok) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _start(List<List<int>> tiles, String what) async {
    final pack = widget.tracker.limitRepo.offline;
    final ok = await _confirm(
      'Tải gói offline?',
      'Sẽ tải $what: ${tiles.length} ô dữ liệu đường (khu vực San José lấy từ dữ liệu đường phố của thành phố kèm OpenStreetMap, '
      'nơi khác lấy từ OpenStreetMap). Nên dùng Wi-Fi và cắm sạc; '
      'có thể mất vài phút đến vài chục phút. Ô đã tải trước đó được bỏ qua, bạn có thể dừng và tải tiếp bất cứ lúc nào.',
      'Tải',
    );
    if (!ok || !mounted) return;
    setState(() => _hint = null);
    pack.download(tiles); // chạy nền trong app, tiến độ hiện bên dưới
  }

  void _aroundMe() {
    final p = widget.tracker.pos;
    if (p == null) {
      setState(() => _hint = 'Chưa có vị trí GPS. Chờ GPS có tín hiệu rồi thử lại.');
      return;
    }
    final tiles = OfflinePack.tilesForRadius(p.latitude, p.longitude, _radiusKm.toDouble());
    _start(tiles, 'bán kính $_radiusKm km quanh vị trí hiện tại');
  }

  void _sanJose() {
    _start(OfflinePack.tilesForBox(_sjS, _sjW, _sjN, _sjE), 'toàn bộ thành phố San José');
  }

  Future<void> _delete() async {
    final pack = widget.tracker.limitRepo.offline;
    final ok = await _confirm('Xoá gói offline?', 'Toàn bộ dữ liệu offline đã tải sẽ bị xoá khỏi máy.', 'Xoá');
    if (ok) await pack.clear();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tracker;
    final s = t.settings;
    final pack = t.limitRepo.offline;
    return ListenableBuilder(
      listenable: pack,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(pack.summary, style: const TextStyle(color: AppColors.textDim, fontSize: 13)),
          const SizedBox(height: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Dùng dữ liệu offline khi mất mạng'),
            subtitle: const Text(
              'Mất mạng thì đọc giới hạn từ gói đã tải (theo hướng chạy), không chờ hết thời gian chờ.',
              style: TextStyle(fontSize: 12),
            ),
            value: s.useOffline,
            onChanged: (v) => s.update(() => s.useOffline = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Ưu tiên dữ liệu offline'),
            subtitle: const Text(
              'Trong vùng đã tải, đoạn nào gói có ghi giới hạn (dữ liệu thành phố San José hoặc OpenStreetMap) thì dùng luôn, không gọi TomTom / Mapbox '
              '(tiết kiệm lượt, nhưng có thể kém chính xác hơn).',
              style: TextStyle(fontSize: 12),
            ),
            value: s.offlineFirst,
            onChanged: (v) => s.update(() => s.offlineFirst = v),
          ),
          const SizedBox(height: 6),
          const Text('Bán kính khi tải quanh vị trí hiện tại', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 10, label: Text('10 km')),
              ButtonSegment(value: 20, label: Text('20 km')),
              ButtonSegment(value: 30, label: Text('30 km')),
            ],
            selected: {_radiusKm},
            onSelectionChanged: pack.downloading ? null : (v) => setState(() => _radiusKm = v.first),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: pack.downloading ? null : _aroundMe,
                icon: const Icon(Icons.my_location),
                label: const Text('Tải quanh vị trí hiện tại'),
              ),
              OutlinedButton.icon(
                onPressed: pack.downloading ? null : _sanJose,
                icon: const Icon(Icons.download_for_offline_outlined),
                label: const Text('Tải San José'),
              ),
              if (pack.hasData && !pack.downloading)
                TextButton.icon(
                  onPressed: _delete,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Xoá gói'),
                ),
            ],
          ),
          if (pack.downloading)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LinearProgressIndicator(value: pack.total == 0 ? null : (pack.done + pack.failed) / pack.total),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Đang tải ${pack.done + pack.failed}/${pack.total} ô'
                          '${pack.failed > 0 ? " (${pack.failed} lỗi)" : ""}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      TextButton(onPressed: pack.cancel, child: const Text('Dừng')),
                    ],
                  ),
                ],
              ),
            ),
          if (!pack.downloading && pack.message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(pack.message!, style: const TextStyle(color: AppColors.accent, fontSize: 12)),
            ),
          if (_hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_hint!, style: const TextStyle(color: AppColors.warn, fontSize: 12)),
            ),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Khu vực San José: dữ liệu đường phố của thành phố (City of San José Open Data, CC BY 4.0), được ưu tiên khi trùng. '
              'Nơi khác: OpenStreetMap (© OpenStreetMap contributors), đúng bằng những gì cộng đồng đã ghi trên bản đồ. '
              'Đường dân cư California chưa ghi giới hạn được ước tính 25 mph. Đoạn nào chưa có dữ liệu thì app báo không có '
              'giới hạn thay vì đoán. Tải lại gói định kỳ để cập nhật.',
              style: TextStyle(color: AppColors.textDim, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}
