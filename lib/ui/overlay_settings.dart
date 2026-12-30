import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

import '../settings.dart';
import 'settings_widgets.dart';
import 'theme.dart';

/// Mục cài đặt "Cửa sổ nổi": bật / tắt, cấp quyền "Hiển thị trên ứng dụng khác", chọn cỡ.
class OverlaySettingsGroup extends StatefulWidget {
  const OverlaySettingsGroup({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<OverlaySettingsGroup> createState() => _OverlaySettingsGroupState();
}

class _OverlaySettingsGroupState extends State<OverlaySettingsGroup> with WidgetsBindingObserver {
  bool? _granted; // null: chưa biết

  AppSettings get s => widget.settings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // quay lại từ màn hình cấp quyền của hệ thống thì kiểm tra lại
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    try {
      final g = await FlutterOverlayWindow.isPermissionGranted();
      if (!mounted) return;
      final changed = _granted != g;
      setState(() => _granted = g);
      if (changed && g && s.floatingOverlay) s.update(() {}); // báo cho cầu nối bật cửa sổ nổi
    } catch (_) {}
  }

  Future<void> _request() async {
    try {
      await FlutterOverlayWindow.requestPermission();
    } catch (_) {}
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    return SettingsGroup(
      title: 'Cửa sổ nổi',
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Hiện cửa sổ nổi khi chuyển sang app khác'),
          subtitle: const Text(
            'Hiện tốc độ, giới hạn và camera phía trước nổi trên Google Maps hoặc màn hình chính.',
            style: TextStyle(fontSize: 12),
          ),
          value: s.floatingOverlay,
          onChanged: (v) {
            s.update(() => s.floatingOverlay = v);
            if (v && _granted != true) _request();
          },
        ),
        if (s.floatingOverlay && _granted == false) ...[
          settingsHint(
            'Chưa có quyền "Hiển thị trên ứng dụng khác" nên cửa sổ nổi chưa hiện.',
            color: AppColors.warn,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonal(onPressed: _request, child: const Text('Cấp quyền')),
          ),
        ],
        settingsLabel('Kích thước'),
        settingsHint(
          'Kéo góc dưới bên trái của cửa sổ nổi để phóng to / thu nhỏ; app nhớ kích thước cho lần sau.',
          top: 0,
        ),
        if (s.overlayWidth > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: () => s.update(() => s.overlayWidth = 0),
              child: const Text('Đặt lại kích thước mặc định'),
            ),
          ),
        settingsHint(
          'Kéo cửa sổ để đổi vị trí. Kéo xuống ô ✕ ở đáy màn hình để tắt; cửa sổ sẽ bật lại lần sau khi bạn mở app rồi thoát ra. '
          'Cảnh báo bằng giọng nói vẫn đọc như cũ.',
        ),
      ],
    );
  }
}
