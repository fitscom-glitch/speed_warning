import 'dart:async';
import 'dart:io' show exit;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'app_exit.dart';
import 'data/app_backup.dart';
import 'overlay_bridge.dart';
import 'settings.dart';
import 'tracker.dart';
import 'ui/camera_list_screen.dart';
import 'ui/dashboard.dart';
import 'ui/trip_sheet.dart';
import 'ui/map_view.dart';
import 'ui/aod_screen.dart';
import 'ui/overlay_view.dart';
import 'ui/settings_sheet.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Cho phép xoay ngang / dọc theo cảm biến
  await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: AppColors.bg,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  // Có bản sao lưu đang chờ (nhập từ Cài đặt → Sao lưu & khôi phục) thì áp dụng TRƯỚC khi nạp cài đặt
  await AppBackup.applyPending();
  final settings = AppSettings();
  await settings.load();
  runApp(SpeedWarningApp(settings: settings));
}

/// Điểm vào của cửa sổ nổi: plugin flutter_overlay_window chạy hàm này trong một bộ máy Flutter riêng.
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OverlayApp());
}

class SpeedWarningApp extends StatelessWidget {
  const SpeedWarningApp({super.key, required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Cảnh báo tốc độ',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: HomePage(settings: settings),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final Tracker tracker = Tracker(widget.settings);
  late final OverlayBridge _overlay = OverlayBridge(tracker, widget.settings);
  int _seenNotice = 0;
  DateTime _lastTouch = DateTime.now(); // lần chạm màn hình gần nhất (để tự vào AOD khi rảnh)
  bool _aodOpen = false;
  Timer? _idle;
  bool _closed = false; // đã thoát hẳn (dọn dẹp xong), tránh dọn dẹp lần hai trong dispose

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    tracker.addListener(_onTracker);
    tracker.start();
    _overlay.start();
    AppExit.handler = _quit;
    _idle = Timer.periodic(const Duration(seconds: 10), (_) => _checkIdle());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final m = AppBackup.startupMessage;
      if (m != null && mounted) {
        AppBackup.startupMessage = null;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 8)));
      }
    });
  }

  // Có camera mới trong dữ liệu chính thức của thành phố: hiện thanh thông báo
  void _onTracker() {
    if (_seenNotice == tracker.noticeSeq) return;
    _seenNotice = tracker.noticeSeq;
    final n = tracker.newCameras.length;
    if (n == 0) return;
    final first = tracker.newCameras.first;
    final where = (first.place ?? first.name?.replaceFirst('San José • ', '') ?? '').trim();
    final text = (n == 1 && where.isNotEmpty && where != 'San José')
        ? 'Có 1 camera mới ở San José: $where'
        : 'Có $n camera mới ở San José';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(text),
          duration: const Duration(seconds: 12),
          action: SnackBarAction(
            label: 'Xem',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => CameraListScreen(tracker: tracker)),
            ),
          ),
        ));
    });
  }

  Future<void> _openAod() async {
    if (_aodOpen || !mounted) return;
    _aodOpen = true;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AodScreen(tracker: tracker)));
    _aodOpen = false;
    _lastTouch = DateTime.now();
  }

  /// Tự vào màn AOD khi không chạm màn hình đủ số phút đã chọn (chỉ khi đang ở trang chính và app đang hiện).
  void _checkIdle() {
    final m = widget.settings.aodAutoMinutes;
    if (m <= 0 || _aodOpen || !mounted) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (DateTime.now().difference(_lastTouch) < Duration(minutes: m)) return;
    _openAod();
  }

  // Back (vuốt thoát) ở trang chính: hỏi xác nhận. Nút Home thì app vẫn chạy nền như cũ để cảnh báo khi dùng app khác.
  Future<void> _confirmQuit() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thoát ứng dụng?'),
        content: const Text('Theo dõi tốc độ, cảnh báo camera và cửa sổ nổi sẽ dừng hẳn.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Ở lại')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Thoát')),
        ],
      ),
    );
    if (ok == true) await _quit();
  }

  /// Thoát hoàn toàn: đóng cửa sổ nổi, dừng GPS + dịch vụ nền + giọng đọc, nhả khoá màn hình rồi tắt tiến trình.
  Future<void> _quit() async {
    _closed = true;
    tracker.removeListener(_onTracker);
    try {
      await _overlay.dispose();
    } catch (_) {}
    try {
      tracker.dispose();
    } catch (_) {}
    try {
      await WakelockPlus.disable();
    } catch (_) {}
    try {
      await SystemNavigator.pop();
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 300));
    exit(0);
  }

  @override
  void dispose() {
    _idle?.cancel();
    if (!_closed) {
      tracker.removeListener(_onTracker);
      _overlay.dispose();
      tracker.dispose();
      WakelockPlus.disable();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([tracker, widget.settings]),
      builder: (context, _) {
        final showMap = widget.settings.showMap;
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _confirmQuit();
          },
          child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _lastTouch = DateTime.now(),
          child: Scaffold(
          body: LayoutBuilder(
            builder: (context, box) {
              final land = box.maxWidth > box.maxHeight;
              void openSettings() => showSettingsSheet(context, tracker);
              void openCameras() => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => CameraListScreen(tracker: tracker)),
                  );

              void openTrip() => showTripSheet(context, tracker);
              void openAod() => _openAod();

              final header = _Header(
                tracker: tracker,
                settings: widget.settings,
                onSettings: openSettings,
                onCameras: openCameras,
                onTrip: openTrip,
                onAod: openAod,
              );

              // Không có bản đồ: bảng đồng hồ chiếm cả màn hình
              if (!showMap) {
                return Stack(
                  children: [
                    Positioned.fill(
                      child: DashboardPanel(
                        tracker: tracker,
                        settings: widget.settings,
                        landscape: land,
                        fullScreen: true,
                        onOpenSettings: openSettings,
                      ),
                    ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: SafeArea(bottom: false, child: header),
                    ),
                  ],
                );
              }

              final panel = DashboardPanel(
                tracker: tracker,
                settings: widget.settings,
                landscape: land,
                fullScreen: false,
                onOpenSettings: openSettings,
              );

              if (land) {
                // Ngang: bản đồ bên trái, đồng hồ bên phải
                return Stack(
                  children: [
                    Row(
                      children: [
                        Expanded(flex: 11, child: MapPanel(tracker: tracker)),
                        Expanded(flex: 9, child: panel),
                      ],
                    ),
                    Positioned(
                      top: 0,
                      left: 0,
                      width: box.maxWidth * 11 / 20,
                      child: SafeArea(
                        bottom: false,
                        right: false,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [header, CameraOverlay(tracker: tracker)],
                        ),
                      ),
                    ),
                  ],
                );
              }

              // Dọc: bản đồ phía trên, đồng hồ phía dưới
              return Stack(
                children: [
                  Column(
                    children: [
                      // bản đồ chiếm phần còn lại; bảng thông tin chỉ cao vừa đủ nội dung (tối đa 60% màn hình)
                      Expanded(child: MapPanel(tracker: tracker)),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: box.maxHeight * 0.6),
                        child: panel,
                      ),
                    ],
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: SafeArea(
                      bottom: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [header, CameraOverlay(tracker: tracker)],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          ),
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.tracker,
    required this.settings,
    required this.onSettings,
    required this.onCameras,
    required this.onTrip,
    required this.onAod,
  });

  final Tracker tracker;
  final AppSettings settings;
  final VoidCallback onSettings;
  final VoidCallback onCameras;
  final VoidCallback onTrip;
  final VoidCallback onAod;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: LayoutBuilder(
        builder: (context, c) {
          // 5 nút tròn + khe; chip GPS lấy phần còn lại (thu nhỏ nếu thiếu chỗ), nút thu nhỏ khi màn hình hẹp
          const gap = 6.0;
          const chipMin = 96.0;
          const n = 5;
          var btn = 46.0;
          if (c.maxWidth < chipMin + n * (btn + gap)) {
            btn = math.max(34.0, (c.maxWidth - chipMin - n * gap) / n);
          }
          return Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: _GpsChip(tracker: tracker),
                  ),
                ),
              ),
              const SizedBox(width: gap),
              RoundIconButton(
                size: btn,
                icon: settings.voice ? Icons.volume_up : Icons.volume_off,
                onTap: () => settings.update(() => settings.voice = !settings.voice),
              ),
              const SizedBox(width: gap),
              RoundIconButton(size: btn, icon: Icons.videocam, onTap: onCameras),
              const SizedBox(width: gap),
              // sáng lên khi đang ghi hành trình
              RoundIconButton(size: btn, icon: Icons.route, onTap: onTrip, active: tracker.tripActive),
              const SizedBox(width: gap),
              RoundIconButton(size: btn, icon: Icons.nightlight_round, onTap: onAod),
              const SizedBox(width: gap),
              RoundIconButton(size: btn, icon: Icons.settings, onTap: onSettings),
            ],
          );
        },
      ),
    );
  }
}

class _GpsChip extends StatelessWidget {
  const _GpsChip({required this.tracker});

  final Tracker tracker;

  @override
  Widget build(BuildContext context) {
    final t = tracker;
    String text;
    Color color;
    if (t.gpsLost) {
      text = 'Mất tín hiệu GPS';
      color = AppColors.danger;
    } else if (!t.hasFix) {
      text = 'Đang định vị…';
      color = AppColors.warn;
    } else {
      final acc = t.accuracyM;
      text = acc == null ? 'GPS' : 'GPS ±${acc.round()} m';
      color = AppColors.ok;
    }
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: const Color(0xE6131A22),
        borderRadius: BorderRadius.circular(23),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
