import 'package:flutter/material.dart';

import '../data/ca_cameras.dart';
import '../geo.dart';
import '../models.dart';
import '../tracker.dart';
import 'theme.dart';

enum _Filter { all, speed, redLight }

class _Row {
  const _Row(this.cam, this.dist);
  final Camera cam;
  final double? dist;
}

/// Danh sách camera California lưu trong máy (OpenStreetMap + danh sách bạn nhập): xem từng vị trí, tìm kiếm,
/// lọc theo loại, bấm để xem trên bản đồ, nhập thêm danh sách CSV / link và tải / cập nhật từ OpenStreetMap.
class CaCameraListScreen extends StatefulWidget {
  const CaCameraListScreen({super.key, required this.tracker});

  final Tracker tracker;

  @override
  State<CaCameraListScreen> createState() => _CaCameraListScreenState();
}

class _CaCameraListScreenState extends State<CaCameraListScreen> {
  _Filter _filter = _Filter.all;
  final _search = TextEditingController();
  String _query = '';
  String _key = '';
  List<_Row> _rows = const [];

  Tracker get t => widget.tracker;
  CaCameras get ca => t.camRepo.ca;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 6)));
  }

  static String _title(Camera c) {
    final n = c.name?.trim();
    if (n != null && n.isNotEmpty) return n;
    return c.kind == CameraKind.redLight ? 'Camera đèn đỏ' : 'Camera tốc độ';
  }

  /// Lọc + sắp theo khoảng cách; chỉ tính lại khi bộ lọc, dữ liệu hoặc vị trí (~35 m) đổi.
  List<_Row> _compute() {
    final p = t.pos;
    final q = _query.trim().toLowerCase();
    final key = '${_filter.index}|$q|${ca.cameras.length}|${ca.importedCount}|${ca.updatedAt?.millisecondsSinceEpoch}|'
        '${p == null ? '' : '${(p.latitude * 3000).round()},${(p.longitude * 3000).round()}'}';
    if (key == _key) return _rows;
    final out = <_Row>[];
    for (final c in ca.cameras) {
      if (_filter == _Filter.speed && c.kind != CameraKind.speed) continue;
      if (_filter == _Filter.redLight && c.kind != CameraKind.redLight) continue;
      if (q.isNotEmpty) {
        final hay = '${c.name ?? ''} ${c.place ?? ''} ${c.lat.toStringAsFixed(5)},${c.lon.toStringAsFixed(5)}'
            .toLowerCase();
        if (!hay.contains(q)) continue;
      }
      out.add(_Row(c, p == null ? null : distanceM(p.latitude, p.longitude, c.lat, c.lon)));
    }
    out.sort((a, b) {
      final da = a.dist, db = b.dist;
      if (da != null && db != null) return da.compareTo(db);
      return _title(a.cam).compareTo(_title(b.cam));
    });
    _key = key;
    _rows = out;
    return out;
  }

  Future<void> _download() async {
    await t.downloadCaCameras();
    _toast(ca.message ?? '');
  }

  Future<void> _import() async {
    final ctrl = TextEditingController();
    var merge = true;
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Thêm danh sách camera California'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Dán đường link tới file CSV / JSON, hoặc dán nội dung. CSV cần cột Latitude và Longitude, có thể '
                  'thêm Name, Type (speed / red light) và Location (giống file của San José). JSON: '
                  '[{"name":"…","lat":37.3,"lon":-121.9,"type":"speed"}]. Dòng không có toạ độ sẽ bị bỏ.',
                  style: TextStyle(fontSize: 13, color: AppColors.textDim),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  minLines: 4,
                  maxLines: 10,
                  keyboardType: TextInputType.multiline,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'https://… hoặc Name,Type,Latitude,Longitude,Location…',
                  ),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: merge,
                  onChanged: (v) => setS(() => merge = v ?? true),
                  title: const Text('Gộp vào danh sách đã nhập', style: TextStyle(fontSize: 14)),
                  subtitle: const Text(
                    'Bỏ chọn để thay thế danh sách đã nhập (camera tải từ OpenStreetMap giữ nguyên).',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
            FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Thêm')),
          ],
        ),
      ),
    );
    ctrl.dispose();
    final s = text?.trim() ?? '';
    if (s.isEmpty) return;
    _toast('Đang thêm…');
    try {
      final r = s.startsWith('http') ? await ca.importUrl(s, merge: merge) : await ca.importText(s, merge: merge);
      await t.reloadCameras();
      _toast('Đã ${merge ? 'gộp' : 'thay bằng'} ${r.added} camera'
          '${r.skipped > 0 ? ', bỏ ${r.skipped} dòng không có toạ độ hợp lệ' : ''}.');
    } catch (e) {
      _toast('Không nhập được: ${e is FormatException ? e.message : e}');
    }
  }

  Future<void> _clearImported() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xoá danh sách đã nhập?'),
        content: Text('${ca.importedCount} camera bạn đã nhập sẽ bị xoá. Camera tải từ OpenStreetMap giữ nguyên.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Xoá')),
        ],
      ),
    );
    if (ok != true) return;
    await ca.clearImported();
    await t.reloadCameras();
    _toast('Đã xoá danh sách đã nhập.');
  }

  void _open(Camera c) {
    // về màn hình chính rồi đưa camera vào giữa bản đồ
    Navigator.of(context).popUntil((r) => r.isFirst);
    Future.delayed(const Duration(milliseconds: 350), () => t.focusCamera(c));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: t, // tracker chuyển tiếp thông báo của CaCameras
      builder: (context, _) {
        final rows = _compute();
        return Scaffold(
          appBar: AppBar(
            title: const Text('Camera California'),
            actions: [
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'osm') _download();
                  if (v == 'import') _import();
                  if (v == 'clear') _clearImported();
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'osm',
                    enabled: !ca.busy,
                    child: const Text('Tải / cập nhật từ OpenStreetMap'),
                  ),
                  const PopupMenuItem(value: 'import', child: Text('Thêm danh sách (CSV / link)')),
                  PopupMenuItem(
                    value: 'clear',
                    enabled: ca.importedCount > 0,
                    child: const Text('Xoá danh sách đã nhập'),
                  ),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceHi,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(ca.status, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    if (ca.message != null && !ca.busy)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(ca.message!, style: const TextStyle(fontSize: 12, color: AppColors.textDim)),
                      ),
                    if (ca.busy)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: LinearProgressIndicator(),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: ca.busy ? null : _download,
                          icon: const Icon(Icons.cloud_download_outlined),
                          label: Text(ca.osmCount == 0 ? 'Tải từ OpenStreetMap' : 'Cập nhật từ OpenStreetMap'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _import,
                          icon: const Icon(Icons.file_upload_outlined),
                          label: const Text('Thêm danh sách'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                child: TextField(
                  controller: _search,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    isDense: true,
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Tìm theo tên đường, giao lộ hoặc toạ độ',
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () => setState(() {
                              _search.clear();
                              _query = '';
                            }),
                          ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<_Filter>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: _Filter.all, label: Text('Tất cả')),
                          ButtonSegment(value: _Filter.speed, label: Text('Tốc độ')),
                          ButtonSegment(value: _Filter.redLight, label: Text('Đèn đỏ')),
                        ],
                        selected: {_filter},
                        onSelectionChanged: (v) => setState(() => _filter = v.first),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Hiện ${rows.length} / ${ca.cameras.length} camera'
                    '${t.pos == null ? ' (chưa có GPS nên chưa sắp theo khoảng cách)' : ', gần bạn nhất trước'}',
                    style: const TextStyle(fontSize: 12, color: AppColors.textDim),
                  ),
                ),
              ),
              Expanded(
                child: rows.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            ca.cameras.isEmpty
                                ? 'Chưa có camera nào. Bấm "Tải từ OpenStreetMap" hoặc "Thêm danh sách".'
                                : 'Không có camera khớp bộ lọc.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: AppColors.textDim),
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: rows.length,
                        separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.border),
                        itemBuilder: (context, i) {
                          final r = rows[i];
                          final c = r.cam;
                          final red = c.kind == CameraKind.redLight;
                          final place = c.place?.trim();
                          final title = _title(c);
                          final parts = <String>[
                            red ? 'Đèn đỏ' : 'Tốc độ',
                            if (place != null && place.isNotEmpty && place != title) place,
                            CaCameras.isImported(c) ? 'Đã nhập' : 'OpenStreetMap',
                          ];
                          return ListTile(
                            onTap: () => _open(c),
                            leading: CircleAvatar(
                              backgroundColor: red ? const Color(0xFFFF7043) : AppColors.warn,
                              child: Icon(red ? Icons.traffic : Icons.photo_camera, color: Colors.black),
                            ),
                            title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text(
                              '${parts.join(' • ')}\n${c.lat.toStringAsFixed(5)}, ${c.lon.toStringAsFixed(5)}',
                              style: const TextStyle(fontSize: 12, color: AppColors.textDim),
                            ),
                            isThreeLine: true,
                            trailing: r.dist == null
                                ? null
                                : Text(t.units.distance(r.dist!), style: const TextStyle(fontWeight: FontWeight.w700)),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
