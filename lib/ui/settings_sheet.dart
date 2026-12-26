import 'package:flutter/material.dart';

import '../config.dart';
import '../settings.dart';
import '../tracker.dart';
import 'api_keys_page.dart';
import 'backup_page.dart';
import 'settings_pages.dart';
import 'settings_widgets.dart';

/// Mở màn Cài đặt (trang menu chính). Mỗi mục mở một trang con; vuốt mép màn hình hoặc bấm nút quay lại
/// để về menu trước đó.
void showSettingsSheet(BuildContext context, Tracker tracker) {
  openSettingsPage(context, (_) => SettingsHomePage(tracker: tracker));
}

class SettingsHomePage extends StatelessWidget {
  const SettingsHomePage({super.key, required this.tracker});

  final Tracker tracker;

  static String _unitLabel(SpeedUnit u) {
    switch (u) {
      case SpeedUnit.auto:
        return 'Đơn vị tự động';
      case SpeedUnit.mph:
        return 'mph';
      case SpeedUnit.kmh:
        return 'km/h';
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = tracker.settings;
    final repo = tracker.limitRepo;
    return SettingsScaffold(
      tracker: tracker,
      title: 'Cài đặt',
      builder: (context) => [
        const SizedBox(height: 8),
        SettingsNavTile(
          icon: Icons.volume_up_outlined,
          title: 'Âm thanh & cảnh báo',
          subtitle: '${s.voice ? "Giọng nói bật" : "Giọng nói tắt"} · ${s.english ? "English" : "Tiếng Việt"} · '
              'báo khi vượt +${s.tolerance}',
          onTap: () => openSettingsPage(context, (_) => AlertsPage(tracker: tracker)),
        ),
        SettingsNavTile(
          icon: Icons.map_outlined,
          title: 'Hiển thị & bản đồ',
          subtitle: '${_unitLabel(s.unit)} · bản đồ ${s.showMap ? "bật" : "tắt"}',
          color: const Color(0xFF7C9CFF),
          onTap: () => openSettingsPage(context, (_) => DisplayPage(tracker: tracker)),
        ),
        SettingsNavTile(
          icon: Icons.speed,
          title: 'Giới hạn tốc độ',
          subtitle: 'TomTom ${s.tomtomKeys.length} key · Mapbox ${s.mapboxKeys.length} key · '
              '${s.limitSource == LimitSource.mapbox ? "ưu tiên Mapbox" : "ưu tiên TomTom"}',
          color: const Color(0xFFFFB300),
          onTap: () => openSettingsPage(context, (_) => LimitsPage(tracker: tracker)),
        ),
        SettingsNavTile(
          icon: Icons.vpn_key_outlined,
          title: 'Quản lý API key',
          subtitle: 'TomTom: ${s.tomtomKeys.length} key · Mapbox: ${s.mapboxKeys.length} key · nhập nhiều key, đổi key linh hoạt',
          color: const Color(0xFFFF7043),
          onTap: () => openSettingsPage(context, (_) => ApiKeysHubPage(tracker: tracker)),
        ),
        SettingsNavTile(
          icon: Icons.download_for_offline_outlined,
          title: 'Dữ liệu offline',
          subtitle: repo.offline.hasData ? repo.offline.summary : 'Chưa tải gói offline',
          color: const Color(0xFF3DDC84),
          onTap: () => openSettingsPage(context, (_) => OfflinePage(tracker: tracker)),
        ),
        SettingsNavTile(
          icon: Icons.camera_alt_outlined,
          title: 'Camera tốc độ',
          subtitle: '${s.cameraAlert ? "Cảnh báo bật" : "Cảnh báo tắt"} · OpenStreetMap, San José, danh sách riêng',
          color: const Color(0xFFFF7043),
          onTap: () => openSettingsPage(context, (_) => CameraPage(tracker: tracker)),
        ),
        SettingsNavTile(
          icon: Icons.backup_outlined,
          title: 'Sao lưu & khôi phục',
          subtitle: 'Xuất / nhập toàn bộ dữ liệu ứng dụng ra file',
          color: const Color(0xFF66BB6A),
          onTap: () => openSettingsPage(context, (_) => BackupPage(tracker: tracker)),
        ),
        SettingsNavTile(
          icon: Icons.info_outline,
          title: 'Giới thiệu & nguồn dữ liệu',
          subtitle: 'Phiên bản $kAppVersion (build $kAppBuild)',
          color: const Color(0xFF8A97A8),
          onTap: () => openSettingsPage(context, (_) => AboutPage(tracker: tracker)),
        ),
      ],
    );
  }
}
