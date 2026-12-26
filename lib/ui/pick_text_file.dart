import 'dart:convert';
import 'dart:io' show File;

import 'package:file_picker/file_picker.dart';

class PickedText {
  const PickedText(this.name, this.text);
  final String name;
  final String text;
}

/// Chọn một file văn bản (CSV / JSON / TXT) trên máy và đọc nội dung. Trả null nếu người dùng huỷ.
Future<PickedText?> pickTextFile() async {
  // FileType.any: một số máy không gán đúng loại cho .csv nên bộ lọc theo đuôi có thể ẩn mất file
  final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
  if (r == null || r.files.isEmpty) return null;
  final f = r.files.first;
  final bytes = f.bytes ?? (f.path != null ? await File(f.path!).readAsBytes() : null);
  if (bytes == null) throw Exception('không đọc được file');
  if (bytes.length > 20 * 1024 * 1024) throw Exception('file quá lớn (> 20 MB)');
  return PickedText(f.name, utf8.decode(bytes, allowMalformed: true));
}
