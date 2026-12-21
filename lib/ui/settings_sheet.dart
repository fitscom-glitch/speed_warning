import 'package:flutter/material.dart';

import '../config.dart';
import '../data/offline_pack.dart';
import '../data/tomtom.dart' show KeyCheck, TomTomSpeedLimit;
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
        // chừa chỗ cho bàn phím khi nhập key
        padding: EdgeInsets.fromLTRB(20, 12, 20, 28 + MediaQuery.of(context).viewInsets.bottom),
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
              _sourceSummary(tracker),
              style: const TextStyle(color: AppColors.textDim, fontSize: 13),
            ),
            const SizedBox(height: 10),
            const Text('Nguồn hỏi trước', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            SegmentedButton<LimitSource>(
              segments: const [
                ButtonSegment(value: LimitSource.tomtom, label: Text('TomTom')),
                ButtonSegment(value: LimitSource.mapbox, label: Text('Mapbox')),
              ],
              selected: {s.limitSource},
              onSelectionChanged: (v) => s.update(() => s.limitSource = v.first),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6, bottom: 12),
              child: Text(
                'Nguồn được chọn hỏi trước; nếu lỗi, hết hạn mức hoặc không có dữ liệu thì dùng nguồn còn lại, '
                'cuối cùng là OpenStreetMap. Chỉ nguồn có key mới được dùng.',
                style: TextStyle(color: AppColors.textDim, fontSize: 12),
              ),
            ),
            _ApiKeyField(
              key: const ValueKey('tomtom-key-field'),
              label: 'Key TomTom',
              saved: s.tomtomKey,
              verify: tracker.limitRepo.tomtom.verify,
              onSave: (k) => s.update(() => s.tomtomKey = k),
              note: 'Key được lưu trong bộ nhớ riêng của app trên máy này và ưu tiên hơn key đóng gói sẵn trong bản build.',
            ),
            const SizedBox(height: 16),
            _ApiKeyField(
              key: const ValueKey('mapbox-key-field'),
              label: 'Key Mapbox (access token)',
              hint: 'Dán token dạng pk.… vào đây',
              saved: s.mapboxKey,
              verify: tracker.limitRepo.mapbox.verify,
              onSave: (k) => s.update(() => s.mapboxKey = k),
              note: 'Lấy ở account.mapbox.com → Tokens (token public pk.… là đủ). Key lưu trong bộ nhớ riêng của app '
                  'trên máy này. Mapbox tính theo yêu cầu Map Matching mỗi tháng.',
            ),
            const SizedBox(height: 10),
            Text(
              'Hạn mức Mapbox mỗi tháng (app tự dừng ở 95%)',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 10000, label: Text('10.000')),
                ButtonSegment(value: 50000, label: Text('50.000')),
                ButtonSegment(value: 100000, label: Text('100.000')),
              ],
              selected: {s.mapboxMonthlyCap},
              onSelectionChanged: (v) => s.update(() => s.mapboxMonthlyCap = v.first),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6, bottom: 4),
              child: Text(
                'Tài khoản Mapbox chưa gắn thẻ chỉ có 10.000 yêu cầu Map Matching mỗi tháng; '
                'chọn mức cao hơn chỉ khi gói của bạn thực sự có.',
                style: TextStyle(color: AppColors.textDim, fontSize: 12),
              ),
            ),
            _switch(
              'Hỏi trước giới hạn phía trước xe',
              s.prefetchAhead,
              (v) => s.prefetchAhead = v,
              s,
              subtitle: 'Hiện biển mới ngay khi tới nơi nhưng tốn thêm lượt TomTom / Mapbox. Tắt để tiết kiệm hạn mức.',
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
            if (tracker.limitRepo.tomtom.enabled && tracker.limitRepo.tomtomError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Lỗi TomTom gần nhất: ${tracker.limitRepo.tomtomError}',
                  style: const TextStyle(color: AppColors.warn, fontSize: 12),
                ),
              ),
            if (tracker.limitRepo.mapbox.enabled && tracker.limitRepo.mapboxError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Lỗi Mapbox gần nhất: ${tracker.limitRepo.mapboxError}',
                  style: const TextStyle(color: AppColors.warn, fontSize: 12),
                ),
              ),
            _title('Dữ liệu offline (giới hạn tốc độ)'),
            _OfflineSection(key: const ValueKey('offline-section'), tracker: tracker),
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
              'Giới hạn tốc độ: TomTom / Mapbox (© Mapbox) / OpenStreetMap; gói offline khu vực San José còn dùng dữ liệu đường phố '
              'của City of San José (data.sanjoseca.gov, CC BY 4.0). '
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

  /// Mô tả ngắn nguồn giới hạn đang dùng và mức đã dùng.
  static String _sourceSummary(Tracker t) {
    final tt = t.limitRepo.tomtom;
    final mb = t.limitRepo.mapbox;
    if (!tt.enabled && !mb.enabled) {
      return 'Chưa có key TomTom hay Mapbox nên đang dùng OpenStreetMap. Nhập key bên dưới để dùng TomTom hoặc Mapbox.';
    }
    final parts = <String>[];
    if (tt.enabled) {
      parts.add('TomTom (${tt.usingUserKey ? "key nhập trong app" : "key của bản build"}): '
          'hôm nay ${tt.usedToday}/${TomTomSpeedLimit.dailyCap} yêu cầu');
    }
    if (mb.enabled) {
      parts.add('Mapbox (${mb.usingUserKey ? "key nhập trong app" : "key của bản build"}): '
          '${mb.usedMonth}/${mb.stopAt} yêu cầu trong tháng');
    }
    return '${parts.join('. ')}. Dự phòng cuối: OpenStreetMap.';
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

/// Ô nhập key (TomTom / Mapbox) ngay trong app: kiểm tra key rồi lưu vào máy (không cần đặt trên GitHub).
class _ApiKeyField extends StatefulWidget {
  const _ApiKeyField({
    super.key,
    required this.label,
    required this.saved,
    required this.verify,
    required this.onSave,
    required this.note,
    this.hint = 'Dán key vào đây',
  });

  final String label;
  final String hint;
  final String note;
  final String saved; // key đang lưu trong cài đặt ('' = chưa có)
  final Future<KeyCheck> Function(String key) verify;
  final void Function(String key) onSave; // '' = xoá key

  @override
  State<_ApiKeyField> createState() => _ApiKeyFieldState();
}

class _ApiKeyFieldState extends State<_ApiKeyField> {
  late final TextEditingController _c = TextEditingController(text: widget.saved);
  bool _hide = true;
  bool _busy = false;
  bool _good = false;
  String? _msg;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Bỏ khoảng trắng, xuống dòng và dấu nháy do copy / dán.
  String _clean(String s) => s.replaceAll(RegExp('[\\s"\']'), '');

  Future<void> _save() async {
    final k = _clean(_c.text);
    FocusScope.of(context).unfocus();
    if (k.isEmpty) {
      _clear();
      return;
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    final r = await widget.verify(k);
    if (!mounted) return;
    if (!r.keyRejected) {
      // key bị từ chối thì không lưu; lỗi mạng thì vẫn lưu để dùng khi có mạng
      _c.text = k;
      widget.onSave(k);
    }
    setState(() {
      _busy = false;
      _good = r.ok;
      _msg = r.keyRejected
          ? r.message
          : (r.ok ? '${r.message} Đã lưu.' : '${r.message} Đã lưu key, sẽ dùng khi có mạng.');
    });
  }

  void _clear() {
    _c.clear();
    widget.onSave('');
    setState(() {
      _good = false;
      _msg = 'Đã xoá key nhập trong app.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasSaved = widget.saved.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _c,
          obscureText: _hide,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            labelText: widget.label,
            hintText: widget.hint,
            suffixIcon: IconButton(
              icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
              onPressed: () => setState(() => _hide = !_hide),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Đang kiểm tra…' : 'Lưu & kiểm tra'),
            ),
            const SizedBox(width: 8),
            if (hasSaved)
              TextButton(onPressed: _busy ? null : _clear, child: const Text('Xoá key')),
          ],
        ),
        if (_msg != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _msg!,
              style: TextStyle(color: _good ? AppColors.ok : AppColors.warn, fontSize: 12),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            widget.note,
            style: const TextStyle(color: AppColors.textDim, fontSize: 11),
          ),
        ),
      ],
    );
  }
}


/// Gói dữ liệu giới hạn tốc độ offline: tải theo khu vực, dừng / tải tiếp, xoá, bật tắt cách dùng.
class _OfflineSection extends StatefulWidget {
  const _OfflineSection({super.key, required this.tracker});

  final Tracker tracker;

  @override
  State<_OfflineSection> createState() => _OfflineSectionState();
}

class _OfflineSectionState extends State<_OfflineSection> {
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
