import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../data/key_pool.dart';
import '../data/tomtom.dart' show KeyCheck, TomTomSpeedLimit;
import '../settings.dart';
import '../tracker.dart';
import 'settings_widgets.dart';
import 'theme.dart';

/// Trang chọn nguồn để quản lý key: TomTom hoặc Mapbox.
class ApiKeysHubPage extends StatelessWidget {
  const ApiKeysHubPage({super.key, required this.tracker});

  final Tracker tracker;

  String _sub(KeyPool pool, int n) {
    if (n == 0) return pool.enabled ? 'Đang dùng key của bản build · chưa có key nhập trong app' : 'Chưa có key';
    final idx = pool.all.indexOf(pool.pick()) + 1;
    return '$n key · đang dùng key $idx${pool.autoSwitch ? " · tự chuyển bật" : ""}';
  }

  @override
  Widget build(BuildContext context) {
    final s = tracker.settings;
    return SettingsScaffold(
      tracker: tracker,
      title: 'Quản lý API key',
      builder: (context) => [
        settingsHint(
          'Nhập nhiều key cho mỗi nguồn (mỗi key một hàng), đổi key đang dùng bất cứ lúc nào. '
          'Mỗi key có hạn mức riêng; bật "Tự chuyển key" để app tự dùng key khác khi key đang dùng hết lượt hoặc bị lỗi.',
          top: 12,
          bottom: 12,
        ),
        SettingsNavTile(
          icon: Icons.vpn_key_outlined,
          title: 'Key TomTom',
          subtitle: _sub(tracker.limitRepo.tomtom, s.tomtomKeys.length),
          color: const Color(0xFFFF7043),
          onTap: () => openSettingsPage(context, (_) => ApiKeysPage(tracker: tracker, mapbox: false)),
        ),
        SettingsNavTile(
          icon: Icons.vpn_key_outlined,
          title: 'Key Mapbox',
          subtitle: _sub(tracker.limitRepo.mapbox, s.mapboxKeys.length),
          color: const Color(0xFF7C9CFF),
          onTap: () => openSettingsPage(context, (_) => ApiKeysPage(tracker: tracker, mapbox: true)),
        ),
      ],
    );
  }
}

/// Danh sách key của một nguồn: thêm nhiều key một lần (mỗi key một hàng), chọn key đang dùng,
/// kiểm tra từng key, xem lượt đã dùng, bật / tắt tự chuyển key.
class ApiKeysPage extends StatefulWidget {
  const ApiKeysPage({super.key, required this.tracker, required this.mapbox});

  final Tracker tracker;
  final bool mapbox; // false = TomTom, true = Mapbox

  @override
  State<ApiKeysPage> createState() => _ApiKeysPageState();
}

class _ApiKeysPageState extends State<ApiKeysPage> {
  final Map<String, KeyCheck> _checks = {};
  final Set<String> _checking = {};
  final Set<String> _shown = {};

  Tracker get t => widget.tracker;
  AppSettings get s => t.settings;
  bool get mb => widget.mapbox;
  String get name => mb ? 'Mapbox' : 'TomTom';
  KeyPool get pool => mb ? t.limitRepo.mapbox : t.limitRepo.tomtom;
  List<String> get keys => mb ? s.mapboxKeys : s.tomtomKeys;
  int get active => mb ? s.mapboxActive : s.tomtomActive;
  bool get auto => mb ? s.mapboxAuto : s.tomtomAuto;

  void _store(List<String> ks, int act) {
    s.update(() {
      if (mb) {
        s.mapboxKeys = ks;
        s.mapboxActive = act;
      } else {
        s.tomtomKeys = ks;
        s.tomtomActive = act;
      }
    });
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  static String _mask(String k, bool show) {
    if (show) return k;
    if (k.length <= 10) return '••••${k.substring(k.length > 2 ? k.length - 2 : 0)}';
    return '${k.substring(0, 4)}••••${k.substring(k.length - 4)}';
  }

  Future<KeyCheck> _verifyCall(String k) => mb ? t.limitRepo.mapbox.verify(k) : t.limitRepo.tomtom.verify(k);

  Future<void> _verify(String k) async {
    if (_checking.contains(k)) return;
    setState(() => _checking.add(k));
    final r = await _verifyCall(k);
    if (!mounted) return;
    setState(() {
      _checking.remove(k);
      _checks[k] = r;
    });
  }

  Future<void> _verifyList(List<String> list) async {
    for (final k in list) {
      if (!mounted) return;
      await _verify(k);
    }
  }

  String _usage(String k) {
    if (mb) {
      final m = t.limitRepo.mapbox;
      return '${m.usedMonthOf(k)}/${m.stopAt} yêu cầu tháng này';
    }
    return '${t.limitRepo.tomtom.usedTodayOf(k)}/${TomTomSpeedLimit.dailyCap} yêu cầu hôm nay';
  }

  Future<void> _addDialog() async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _AddKeysDialog(name: name),
    );
    if (text == null || !mounted) return;
    _add(text);
  }

  /// Tách các key trong ô nhập (mỗi key một hàng, cũng chấp nhận cách nhau bằng dấu cách / phẩy / chấm phẩy).
  void _add(String text) {
    final existing = List<String>.of(keys);
    final fresh = <String>[];
    var dup = 0;
    var secret = 0;
    for (final raw in text.split(RegExp(r'[\s,;]+'))) {
      final k = raw.replaceAll(RegExp('["\']'), '').trim();
      if (k.isEmpty) continue;
      if (mb && k.startsWith('sk.')) {
        secret++; // token bí mật của Mapbox không được đưa vào app
        continue;
      }
      if (existing.contains(k) || fresh.contains(k)) {
        dup++;
        continue;
      }
      fresh.add(k);
    }
    if (fresh.isEmpty) {
      _toast(dup + secret == 0 ? 'Không có key nào để thêm.' : 'Không thêm key nào (trùng $dup, token bí mật $secret).');
      return;
    }
    _store([...existing, ...fresh], active);
    final extra = [
      if (dup > 0) 'bỏ qua $dup key trùng',
      if (secret > 0) 'bỏ qua $secret token bí mật sk.',
    ];
    _toast('Đã thêm ${fresh.length} key${extra.isEmpty ? "" : " (${extra.join(", ")})"}. Đang kiểm tra…');
    _verifyList(fresh);
  }

  Future<void> _remove(int i) async {
    final k = keys[i];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Xoá key này?'),
        content: Text(_mask(k, false)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Xoá')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final ks = List<String>.of(keys);
    ks.removeAt(i);
    var act = active;
    if (i < act) act--;
    if (act >= ks.length) act = ks.length - 1;
    if (act < 0) act = 0;
    _checks.remove(k);
    _shown.remove(k);
    _store(ks, act);
  }

  Widget _row(int i, String k, String cur) {
    final isActive = i == active; // key người dùng chọn
    final isCur = k == cur; // key thực sự đang dùng (có thể khác nếu đã tự chuyển)
    final chk = _checks[k];
    final until = pool.blockedUntilOf(k);
    final out = !pool.withinQuota(k);
    String status;
    Color color;
    if (_checking.contains(k)) {
      status = 'Đang kiểm tra…';
      color = AppColors.textDim;
    } else if (out) {
      status = mb ? 'Hết hạn mức tháng' : 'Hết lượt hôm nay';
      color = AppColors.warn;
    } else if (until != null) {
      final hh = until.hour.toString().padLeft(2, '0');
      final mm = until.minute.toString().padLeft(2, '0');
      status = 'Bị chặn tạm đến $hh:$mm';
      color = AppColors.warn;
    } else if (chk != null && chk.keyRejected) {
      status = 'Bị từ chối: ${chk.message}';
      color = AppColors.danger;
    } else if (chk != null && chk.ok) {
      status = 'Hợp lệ';
      color = AppColors.ok;
    } else if (chk != null) {
      status = chk.message;
      color = AppColors.warn;
    } else {
      status = 'Chưa kiểm tra';
      color = AppColors.textDim;
    }
    final show = _shown.contains(k);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: isCur ? AppColors.accent.withAlpha(22) : AppColors.surfaceHi,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: isCur ? AppColors.accent : AppColors.border),
        ),
        child: InkWell(
          onTap: () => _store(List<String>.of(keys), i),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 2, 10),
            child: Row(
              children: [
                Icon(
                  isActive ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: isActive ? AppColors.accent : AppColors.textDim,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text('${i + 1}.', style: const TextStyle(color: AppColors.textDim)),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              _mask(k, show),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                            ),
                          ),
                          if (isCur) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.accent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'Đang dùng',
                                style: TextStyle(color: Colors.black, fontSize: 10, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(status, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: color)),
                      Text(_usage(k), style: const TextStyle(fontSize: 11, color: AppColors.textDim)),
                      if (isActive && !isCur)
                        const Text(
                          'Key ưu tiên của bạn đang không dùng được, app đã tự chuyển sang key khác.',
                          style: TextStyle(fontSize: 11, color: AppColors.warn),
                        ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, color: AppColors.textDim),
                  onSelected: (v) {
                    switch (v) {
                      case 'use':
                        _store(List<String>.of(keys), i);
                        break;
                      case 'check':
                        _verify(k);
                        break;
                      case 'show':
                        setState(() {
                          if (show) {
                            _shown.remove(k);
                          } else {
                            _shown.add(k);
                          }
                        });
                        break;
                      case 'copy':
                        Clipboard.setData(ClipboardData(text: k));
                        _toast('Đã sao chép key.');
                        break;
                      case 'delete':
                        _remove(i);
                        break;
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'use', child: Text('Dùng key này')),
                    const PopupMenuItem(value: 'check', child: Text('Kiểm tra key')),
                    PopupMenuItem(value: 'show', child: Text(show ? 'Ẩn key' : 'Hiện key')),
                    const PopupMenuItem(value: 'copy', child: Text('Sao chép')),
                    const PopupMenuItem(value: 'delete', child: Text('Xoá')),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      tracker: t,
      title: 'Key $name',
      builder: (context) {
        final cur = pool.pick();
        final n = keys.length;
        return [
          SettingsGroup(
            children: [
              settingsHint(
                n > 0
                    ? 'Chạm vào một key để chọn dùng. Mỗi key có số lượt đã dùng riêng.'
                    : (pool.enabled
                        ? 'Chưa có key nhập trong app, đang dùng key đóng gói sẵn trong bản build. Thêm key để dùng key của bạn.'
                        : 'Chưa có key. Bấm "Thêm key" để nhập; có thể dán nhiều key, mỗi key một hàng.'),
                top: 8,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tự chuyển key'),
                subtitle: const Text(
                  'Khi key đang dùng hết lượt, bị chặn hoặc bị lỗi, app tự dùng key kế tiếp trong danh sách. '
                  'Sang ngày / tháng mới tự quay lại key bạn chọn.',
                  style: TextStyle(fontSize: 12),
                ),
                value: auto,
                onChanged: (v) => s.update(() {
                  if (mb) {
                    s.mapboxAuto = v;
                  } else {
                    s.tomtomAuto = v;
                  }
                }),
              ),
              if (mb) ...[
                settingsLabel('Hạn mức mỗi tháng của MỖI key (app tự dừng ở 95%)'),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 10000, label: Text('10.000')),
                    ButtonSegment(value: 50000, label: Text('50.000')),
                    ButtonSegment(value: 100000, label: Text('100.000')),
                  ],
                  selected: {s.mapboxMonthlyCap},
                  onSelectionChanged: (v) => s.update(() => s.mapboxMonthlyCap = v.first),
                ),
                settingsHint(
                  'Tài khoản Mapbox chưa gắn thẻ chỉ có 10.000 yêu cầu Map Matching mỗi tháng; '
                  'chọn mức cao hơn chỉ khi gói của bạn thực sự có.',
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _addDialog,
                    icon: const Icon(Icons.add),
                    label: const Text('Thêm key'),
                  ),
                  OutlinedButton.icon(
                    onPressed: n == 0 ? null : () => _verifyList(List<String>.of(keys)),
                    icon: const Icon(Icons.fact_check_outlined),
                    label: const Text('Kiểm tra tất cả'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
            ],
          ),
          if (n > 0)
            SettingsGroup(
              title: 'Danh sách key ($n)',
              children: [
                const SizedBox(height: 6),
                for (var i = 0; i < n; i++) _row(i, keys[i], cur),
              ],
            ),
          settingsHint(
            mb
                ? 'Lấy token ở account.mapbox.com → Tokens (token public bắt đầu bằng pk. là đủ; không dùng token bí mật sk.). '
                    'Key lưu trong bộ nhớ riêng của app trên máy này.'
                : 'Lấy key ở developer.tomtom.com (gói miễn phí 2.500 yêu cầu mỗi ngày cho mỗi key). '
                    'Key lưu trong bộ nhớ riêng của app trên máy này.',
            top: 12,
          ),
        ];
      },
    );
  }
}

/// Hộp thoại nhập nhiều key một lần (mỗi key một hàng).
class _AddKeysDialog extends StatefulWidget {
  const _AddKeysDialog({required this.name});

  final String name;

  @override
  State<_AddKeysDialog> createState() => _AddKeysDialogState();
}

class _AddKeysDialogState extends State<_AddKeysDialog> {
  final TextEditingController _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      scrollable: true,
      title: Text('Thêm key ${widget.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Dán một hoặc nhiều key, mỗi key một hàng. Key trùng sẽ được bỏ qua và key mới sẽ được kiểm tra ngay.',
            style: TextStyle(color: AppColors.textDim, fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            autofocus: true,
            minLines: 4,
            maxLines: 8,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: 'key-1\nkey-2\nkey-3',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
        FilledButton(onPressed: () => Navigator.pop(context, _c.text), child: const Text('Thêm')),
      ],
    );
  }
}
