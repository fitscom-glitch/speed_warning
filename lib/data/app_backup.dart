import 'dart:convert';
import 'dart:io' show Directory, File;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';

/// Sao lưu / khôi phục toàn bộ dữ liệu của app thành MỘT file .zip:
///  - `meta.json`: thông tin bản sao lưu;
///  - `prefs.json`: mọi cài đặt và dữ liệu lưu trong SharedPreferences (cài đặt, API key, camera tự thêm, danh sách
///    San José, kho giới hạn tốc độ, bộ đếm lượt dùng...);
///  - `files/...`: các file trong thư mục dữ liệu của app (camera California tải về / đã nhập; tuỳ chọn gói offline).
///
/// Nhập dữ liệu KHÔNG áp dụng ngay (các bộ nhớ đệm trong app sẽ ghi đè lại): file được cất vào hàng chờ, và lần mở app
/// tiếp theo [applyPending] áp dụng trước khi app đọc dữ liệu.
class AppBackup {
  static const _pending = 'restore_pending.zip';
  static const _secretKeys = {'tomtomKey', 'mapboxKey', 'tomtomKeys', 'mapboxKeys'};

  /// Thông báo kết quả khôi phục lúc khởi động (HomePage hiện một lần).
  static String? startupMessage;

  static Future<Directory> _dir() => getApplicationSupportDirectory();

  /// Gói dữ liệu thành file zip (byte). [includeKeys]: kèm API key; [includeOffline]: kèm gói offline (có thể rất nặng).
  static Future<Uint8List> export({required bool includeKeys, required bool includeOffline}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final data = <String, Object?>{};
    for (final k in prefs.getKeys()) {
      if (!includeKeys && _secretKeys.contains(k)) continue;
      final v = prefs.get(k);
      if (v is String) {
        data[k] = {'t': 's', 'v': v};
      } else if (v is bool) {
        data[k] = {'t': 'b', 'v': v};
      } else if (v is int) {
        data[k] = {'t': 'i', 'v': v};
      } else if (v is double) {
        data[k] = {'t': 'd', 'v': v};
      } else if (v is List) {
        data[k] = {'t': 'l', 'v': [for (final e in v) e.toString()]};
      }
    }
    final files = <String, Uint8List>{};
    final root = await _dir();
    if (await root.exists()) {
      await for (final e in root.list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final rel = e.path.substring(root.path.length + 1).replaceAll('\\', '/');
        if (rel.endsWith('.tmp') || rel == _pending) continue;
        if (!includeOffline && rel.contains('/')) continue; // file trong thư mục con = gói offline
        files[rel] = await e.readAsBytes();
      }
    }
    final meta = {
      'app': 'speed_warning',
      'version': kAppVersion,
      'build': kAppBuild,
      'createdAt': DateTime.now().toIso8601String(),
      'includeKeys': includeKeys,
      'includeOffline': includeOffline,
    };
    return compute(_zip, <String, Object?>{'meta': meta, 'prefs': data, 'files': files});
  }

  /// Kiểm tra file zip và cất vào hàng chờ; trả về mô tả ngắn. Ném [FormatException] nếu không phải bản sao lưu của app.
  static Future<String> stage(Uint8List bytes) async {
    final info = await compute(_inspect, bytes);
    if (info['ok'] != true) throw FormatException(info['err'] as String);
    final dir = await _dir();
    await File('${dir.path}/$_pending').writeAsBytes(bytes, flush: true);
    return 'Bản sao lưu ngày ${info['date']}: ${info['prefs']} mục cài đặt / dữ liệu, ${info['files']} file'
        '${info['offline'] == true ? ' (kèm gói offline)' : ''}.';
  }

  /// Gọi ở đầu `main()` trước khi nạp cài đặt: nếu có bản sao lưu đang chờ thì áp dụng.
  static Future<void> applyPending() async {
    try {
      final dir = await _dir();
      final f = File('${dir.path}/$_pending');
      if (!await f.exists()) return;
      final bytes = await f.readAsBytes();
      await f.delete(); // xoá trước để lỗi không lặp lại mỗi lần mở app
      final j = await compute(_unzip, bytes);
      final meta = Map<String, dynamic>.from(j['meta'] as Map);
      final prefsData = Map<String, dynamic>.from(j['prefs'] as Map);
      final files = Map<String, dynamic>.from(j['files'] as Map);

      final prefs = await SharedPreferences.getInstance();
      // bản sao lưu không kèm API key thì giữ key hiện có trên máy
      final keep = <String, Object>{};
      if (meta['includeKeys'] != true) {
        for (final k in _secretKeys) {
          final v = prefs.get(k);
          if (v is String) keep[k] = v;
          if (v is List) keep[k] = [for (final e in v) e.toString()];
        }
      }
      await prefs.clear();
      for (final e in prefsData.entries) {
        final m = e.value as Map;
        final v = m['v'];
        switch (m['t']) {
          case 's':
            await prefs.setString(e.key, v as String);
          case 'b':
            await prefs.setBool(e.key, v as bool);
          case 'i':
            await prefs.setInt(e.key, (v as num).toInt());
          case 'd':
            await prefs.setDouble(e.key, (v as num).toDouble());
          case 'l':
            await prefs.setStringList(e.key, [for (final x in (v as List)) x.toString()]);
        }
      }
      for (final e in keep.entries) {
        final v = e.value;
        if (v is String) await prefs.setString(e.key, v);
        if (v is List<String>) await prefs.setStringList(e.key, v);
      }

      // file dữ liệu: xoá dữ liệu cũ cùng loại rồi ghi lại từ bản sao lưu
      await for (final e in dir.list()) {
        if (e is File && (e.path.endsWith('.json') || e.path.endsWith('.txt'))) await e.delete();
        if (e is Directory && meta['includeOffline'] == true) await e.delete(recursive: true);
      }
      for (final e in files.entries) {
        final rel = e.key;
        if (rel.contains('..')) continue;
        final out = File('${dir.path}/$rel');
        await out.parent.create(recursive: true);
        await out.writeAsBytes(e.value as List<int>, flush: true);
      }
      startupMessage = 'Đã khôi phục dữ liệu từ bản sao lưu (${prefsData.length} mục cài đặt / dữ liệu, ${files.length} file).';
    } catch (e) {
      startupMessage = 'Không khôi phục được bản sao lưu: $e';
    }
  }
}

// ---- chạy ở isolate khác ----

Uint8List _zip(Map<String, Object?> job) {
  final a = Archive();
  void add(String name, List<int> bytes) => a.addFile(ArchiveFile(name, bytes.length, bytes));
  add('meta.json', utf8.encode(jsonEncode(job['meta'])));
  add('prefs.json', utf8.encode(jsonEncode(job['prefs'])));
  (job['files'] as Map).forEach((k, v) => add('files/$k', v as List<int>));
  final out = ZipEncoder().encode(a);
  return Uint8List.fromList(out ?? const <int>[]);
}

Map<String, Object?> _inspect(Uint8List bytes) {
  try {
    final a = ZipDecoder().decodeBytes(bytes);
    ArchiveFile? meta, prefs;
    var files = 0;
    for (final f in a) {
      if (!f.isFile) continue;
      if (f.name == 'meta.json') meta = f;
      if (f.name == 'prefs.json') prefs = f;
      if (f.name.startsWith('files/')) files++;
    }
    if (meta == null || prefs == null) return {'ok': false, 'err': 'không phải file sao lưu của ứng dụng'};
    final m = jsonDecode(utf8.decode(meta.content as List<int>)) as Map;
    if (m['app'] != 'speed_warning') return {'ok': false, 'err': 'không phải file sao lưu của ứng dụng'};
    final p = jsonDecode(utf8.decode(prefs.content as List<int>)) as Map;
    final at = DateTime.tryParse((m['createdAt'] ?? '').toString());
    return {
      'ok': true,
      'prefs': p.length,
      'files': files,
      'offline': m['includeOffline'] == true,
      'date': at == null ? '?' : '${at.day}/${at.month}/${at.year} ${at.hour}:${at.minute.toString().padLeft(2, '0')}',
    };
  } catch (e) {
    return {'ok': false, 'err': 'file zip hỏng hoặc không đọc được'};
  }
}

Map<String, Object?> _unzip(Uint8List bytes) {
  final a = ZipDecoder().decodeBytes(bytes);
  Map<String, dynamic>? meta, prefs;
  final files = <String, Uint8List>{};
  for (final f in a) {
    if (!f.isFile) continue;
    final data = f.content as List<int>;
    if (f.name == 'meta.json') meta = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
    if (f.name == 'prefs.json') prefs = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
    if (f.name.startsWith('files/')) files[f.name.substring(6)] = Uint8List.fromList(data);
  }
  if (meta == null || prefs == null) throw const FormatException('thiếu meta.json / prefs.json');
  return {'meta': meta, 'prefs': prefs, 'files': files};
}
