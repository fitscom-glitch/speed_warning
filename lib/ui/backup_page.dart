import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app_exit.dart';
import '../data/app_backup.dart';
import '../tracker.dart';
import 'settings_widgets.dart';
import 'theme.dart';

/// Xuất / nhập toàn bộ dữ liệu ứng dụng (cài đặt, API key, camera, danh sách, kho giới hạn tốc độ, gói offline).
class BackupPage extends StatefulWidget {
  const BackupPage({super.key, required this.tracker});

  final Tracker tracker;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  bool _keys = true;
  bool _offline = false;
  bool _busy = false;
  String? _msg;
  bool _good = true;

  void _say(String m, {bool good = true}) {
    if (!mounted) return;
    setState(() {
      _msg = m;
      _good = good;
    });
  }

  String _fileName() {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return 'speed_warning_backup_${n.year}${two(n.month)}${two(n.day)}_${two(n.hour)}${two(n.minute)}.zip';
  }

  Future<void> _export() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final bytes = await AppBackup.export(includeKeys: _keys, includeOffline: _offline);
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Lưu file sao lưu',
        fileName: _fileName(),
        bytes: bytes,
      );
      if (path == null) {
        _say('Đã huỷ, chưa lưu file nào.', good: false);
      } else {
        _say('Đã xuất ${(bytes.length / 1024).toStringAsFixed(0)} KB ra file sao lưu.');
      }
    } catch (e) {
      _say('Không xuất được: $e', good: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    if (_busy) return;
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
      if (r == null || r.files.isEmpty) return;
      final bytes = r.files.first.bytes;
      if (bytes == null) throw Exception('không đọc được file');
      setState(() {
        _busy = true;
        _msg = null;
      });
      final info = await AppBackup.stage(Uint8List.fromList(bytes));
      if (!mounted) return;
      final quit = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Sẵn sàng khôi phục'),
          content: Text(
            '$info\n\nDữ liệu hiện tại trên máy sẽ được thay bằng bản sao lưu. Cần thoát app để áp dụng; '
            'lần mở app kế tiếp dữ liệu mới được nạp.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Để sau')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Thoát app ngay')),
          ],
        ),
      );
      if (quit == true) {
        await AppExit.quit();
      } else {
        _say('Bản sao lưu đã được nhận. Hãy thoát hẳn app (nút Back ở trang chính) rồi mở lại để áp dụng.');
      }
    } on FormatException catch (e) {
      _say('Không nhập được: ${e.message}', good: false);
    } catch (e) {
      _say('Không nhập được: $e', good: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      tracker: widget.tracker,
      title: 'Sao lưu & khôi phục',
      builder: (context) => [
        SettingsGroup(
          title: 'Xuất dữ liệu',
          children: [
            settingsHint(
              'Gói toàn bộ dữ liệu ứng dụng vào một file .zip: cài đặt, camera bạn tự thêm, danh sách San José, camera '
              'California đã tải / đã nhập, kho giới hạn tốc độ, bộ đếm lượt dùng API.',
              top: 8,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Kèm API key (TomTom, Mapbox)'),
              subtitle: const Text(
                'File sẽ chứa key ở dạng chữ thường. Đừng chia sẻ file này cho người khác.',
                style: TextStyle(fontSize: 12),
              ),
              value: _keys,
              onChanged: (v) => setState(() => _keys = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Kèm gói offline'),
              subtitle: const Text(
                'Dữ liệu đường đã tải để đọc giới hạn khi mất mạng; có thể rất nặng (hàng chục MB trở lên).',
                style: TextStyle(fontSize: 12),
              ),
              value: _offline,
              onChanged: (v) => setState(() => _offline = v),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: _busy ? null : _export,
                icon: const Icon(Icons.file_download_outlined),
                label: Text(_busy ? 'Đang xử lý…' : 'Xuất ra file'),
              ),
            ),
          ],
        ),
        SettingsGroup(
          title: 'Nhập dữ liệu',
          children: [
            settingsHint(
              'Chọn file sao lưu (.zip) đã xuất từ app này. Toàn bộ dữ liệu hiện tại trên máy sẽ được thay bằng nội dung '
              'file; bản sao lưu không kèm API key thì giữ key đang có. Sau khi chọn, app cần thoát hẳn rồi mở lại để áp dụng.',
              top: 8,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: _busy ? null : _import,
                icon: const Icon(Icons.file_upload_outlined),
                label: const Text('Chọn file sao lưu'),
              ),
            ),
            if (_msg != null)
              settingsHint(_msg!, color: _good ? AppColors.accent : AppColors.warn, top: 8, bottom: 8),
          ],
        ),
      ],
    );
  }
}
