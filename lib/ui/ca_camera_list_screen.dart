import 'package:flutter/material.dart';

import '../data/ca_cameras.dart';
import '../geo.dart';
import '../models.dart';
import '../tracker.dart';
import 'pick_text_file.dart';
import 'theme.dart';

enum _Filter { all, speed, redLight }

enum _Sort { distance, city, street }

class _Row {
  const _Row(this.cam, this.dist, this.city, this.street);
  final Camera cam;
  final double? dist;
  final String? city;
  final String street; // tên đường (hoặc tên camera) dùng để sắp xếp và hiển thị
}

class _Header {
  const _Header(this.city, this.count);
  final String city;
  final int count;
}

const _noCity = 'Chưa rõ thành phố';

/// Danh sách camera California lưu trong máy (OpenStreetMap + danh sách bạn nhập): xem từng vị trí với tên đường,
/// đoạn đường, khu vực, thành phố, giới hạn, trạng thái; tìm kiếm, lọc theo loại / thành phố, sắp xếp theo khoảng cách,
/// thành phố hoặc tên đường; bấm để xem trên bản đồ; nhập thêm danh sách (CSV / link / file) và tải từ OpenStreetMap.
class CaCameraListScreen extends StatefulWidget {
  const CaCameraListScreen({super.key, required this.tracker});

  final Tracker tracker;

  @override
  State<CaCameraListScreen> createState() => _CaCameraListScreenState();
}

class _CaCameraListScreenState extends State<CaCameraListScreen> {
  _Filter _filter = _Filter.all;
  _Sort _sort = _Sort.distance;
  String _city = ''; // '' = mọi thành phố
  bool _hideInactive = false;
  final _search = TextEditingController();
  String _query = '';
  String _key = '';
  List<Object> _items = const [];
  int _shown = 0;

  Tracker get t => widget.tracker;
  CaCameras get ca => t.camRepo.ca;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted || msg.isEmpty) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 6)));
  }

  static String _titleOf(Camera c, CaMeta? m) {
    final s = m?.street?.trim();
    if (s != null && s.isNotEmpty) return s;
    final n = c.name?.trim();
    if (n != null && n.isNotEmpty) return n;
    return c.kind == CameraKind.redLight ? 'Camera đèn đỏ' : 'Camera tốc độ';
  }

  /// Lọc + sắp xếp (+ nhóm theo thành phố); chỉ tính lại khi bộ lọc, dữ liệu hoặc vị trí (~35 m) đổi.
  List<Object> _compute() {
    final p = t.pos;
    final q = _query.trim().toLowerCase();
    final key = '${_filter.index}|${_sort.index}|$_city|$_hideInactive|$q|${ca.all.length}|${ca.importedCount}|'
        '${ca.updatedAt?.millisecondsSinceEpoch}|'
        '${p == null ? '' : '${(p.latitude * 3000).round()},${(p.longitude * 3000).round()}'}';
    if (key == _key) return _items;

    final rows = <_Row>[];
    for (final c in ca.all) {
      final m = ca.metaOf(c);
      final city = ca.cityOf(c);
      if (_filter == _Filter.speed && c.kind != CameraKind.speed) continue;
      if (_filter == _Filter.redLight && c.kind != CameraKind.redLight) continue;
      if (_hideInactive && !ca.isActive(c)) continue;
      if (_city.isNotEmpty && city != _city) continue;
      if (q.isNotEmpty) {
        final hay = '${c.name ?? ''} ${c.place ?? ''} ${m?.street ?? ''} ${m?.segment ?? ''} ${m?.district ?? ''} '
                '${city ?? ''} ${m?.status ?? ''} ${m?.limit ?? ''} ${c.lat.toStringAsFixed(5)},${c.lon.toStringAsFixed(5)}'
            .toLowerCase();
        if (!hay.contains(q)) continue;
      }
      rows.add(_Row(
        c,
        p == null ? null : distanceM(p.latitude, p.longitude, c.lat, c.lon),
        city,
        _titleOf(c, m),
      ));
    }

    int byDist(_Row a, _Row b) {
      final da = a.dist, db = b.dist;
      if (da != null && db != null) return da.compareTo(db);
      return a.street.toLowerCase().compareTo(b.street.toLowerCase());
    }

    final items = <Object>[];
    if (_sort == _Sort.city) {
      final groups = <String, List<_Row>>{};
      for (final r in rows) {
        (groups[r.city ?? _noCity] ??= <_Row>[]).add(r);
      }
      final names = groups.keys.toList()
        ..sort((a, b) {
          if (a == _noCity) return 1; // "chưa rõ" xuống cuối
          if (b == _noCity) return -1;
          return a.toLowerCase().compareTo(b.toLowerCase());
        });
      for (final n in names) {
        final g = groups[n]!..sort(byDist);
        items.add(_Header(n, g.length));
        items.addAll(g);
      }
    } else if (_sort == _Sort.street) {
      rows.sort((a, b) {
        final c = a.street.toLowerCase().compareTo(b.street.toLowerCase());
        return c != 0 ? c : byDist(a, b);
      });
      items.addAll(rows);
    } else {
      rows.sort(byDist);
      items.addAll(rows);
    }
    _key = key;
    _items = items;
    _shown = rows.length;
    return items;
  }

  Future<void> _download() async {
    await t.downloadCaCameras();
    _toast(ca.message ?? '');
  }

  Future<void> _import() async {
    final ctrl = TextEditingController();
    var merge = true;
    String? pickedText, pickedName, pickErr;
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
                  'Chọn file CSV / JSON trên máy, dán đường link hoặc dán nội dung. CSV cần cột Latitude và Longitude; '
                  'nhận thêm City, Street, Segment_or_Location (hoặc Location), Neighborhood_or_District, Speed_Limit, '
                  'Status, Name, Type. Camera có Status "Under Construction" vẫn xem được nhưng không dùng để cảnh báo. '
                  'JSON: [{"name":"…","lat":37.3,"lon":-121.9,"type":"speed","city":"…"}]. Dòng không có toạ độ sẽ bị bỏ.',
                  style: TextStyle(fontSize: 13, color: AppColors.textDim),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      final r = await pickTextFile();
                      if (r != null) {
                        setS(() {
                          pickedText = r.text;
                          pickedName = r.name;
                          pickErr = null;
                        });
                      }
                    } catch (e) {
                      setS(() => pickErr = 'Không đọc được file: $e');
                    }
                  },
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Chọn file trên máy'),
                ),
                if (pickedName != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('Đã chọn: $pickedName',
                              style: const TextStyle(fontSize: 13, color: AppColors.accent)),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setS(() {
                            pickedText = null;
                            pickedName = null;
                          }),
                        ),
                      ],
                    ),
                  ),
                if (pickErr != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(pickErr!, style: const TextStyle(fontSize: 12, color: AppColors.warn)),
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  enabled: pickedText == null,
                  minLines: 3,
                  maxLines: 8,
                  keyboardType: TextInputType.multiline,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'hoặc dán https://… / nội dung CSV, JSON',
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
            FilledButton(onPressed: () => Navigator.pop(ctx, pickedText ?? ctrl.text), child: const Text('Thêm')),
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
    if (_city.isNotEmpty && !ca.cityCounts().containsKey(_city)) _city = '';
    await t.reloadCameras();
    _toast('Đã xoá danh sách đã nhập.');
  }

  void _open(Camera c) {
    // về màn hình chính rồi đưa camera vào giữa bản đồ
    Navigator.of(context).popUntil((r) => r.isFirst);
    Future.delayed(const Duration(milliseconds: 350), () => t.focusCamera(c));
  }

  Color _statusColor(CaMeta? m) {
    final s = (m?.status ?? '').toLowerCase();
    if (m != null && !m.active) return AppColors.textDim;
    if (s.contains('issuing') || s.contains('ticket')) return AppColors.danger;
    return AppColors.warn;
  }

  Widget _tile(_Row r) {
    final c = r.cam;
    final m = ca.metaOf(c);
    final red = c.kind == CameraKind.redLight;
    final inactive = m != null && !m.active;
    final seg = [
      if (m?.segment != null && m!.segment!.trim().isNotEmpty) m.segment!.trim(),
      if (m?.district != null && m!.district!.trim().isNotEmpty) m.district!.trim(),
    ].join(' • ');
    final info = [
      if (r.city != null) r.city!,
      red ? 'Đèn đỏ' : 'Tốc độ',
      if (m?.limit != null) m!.limit!,
      CaCameras.isImported(c) ? 'Đã nhập' : 'OpenStreetMap',
    ].join(' • ');
    final st = m?.statusLabel;
    return InkWell(
      onTap: () => _open(c),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Opacity(
              opacity: inactive ? 0.5 : 1,
              child: CircleAvatar(
                backgroundColor: red ? const Color(0xFFFF7043) : AppColors.warn,
                child: Icon(red ? Icons.traffic : Icons.photo_camera, color: Colors.black),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.street,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, color: inactive ? AppColors.textDim : null),
                  ),
                  if (seg.isNotEmpty)
                    Text(seg, style: const TextStyle(fontSize: 13, color: AppColors.textDim)),
                  Text(info, style: const TextStyle(fontSize: 12, color: AppColors.textDim)),
                  if (st != null)
                    Text(
                      inactive ? '$st — không dùng để cảnh báo' : st,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _statusColor(m)),
                    ),
                  Text(
                    '${c.lat.toStringAsFixed(5)}, ${c.lon.toStringAsFixed(5)}',
                    style: const TextStyle(fontSize: 11, color: AppColors.textDim),
                  ),
                ],
              ),
            ),
            if (r.dist != null)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(t.units.distance(r.dist!), style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _header(_Header h) => Container(
        width: double.infinity,
        color: AppColors.surfaceHi,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.location_city, size: 18, color: AppColors.accent),
            const SizedBox(width: 8),
            Expanded(child: Text(h.city, style: const TextStyle(fontWeight: FontWeight.w800))),
            Text('${h.count}', style: const TextStyle(color: AppColors.textDim)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: t, // tracker chuyển tiếp thông báo của CaCameras
      builder: (context, _) {
        final items = _compute();
        final cities = ca.cityCounts();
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
                  const PopupMenuItem(value: 'import', child: Text('Thêm danh sách (CSV / link / file)')),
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
                    hintText: 'Tìm theo thành phố, tên đường, khu vực hoặc toạ độ',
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
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<_Sort>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: _Sort.distance, label: Text('Gần nhất'), icon: Icon(Icons.near_me, size: 16)),
                      ButtonSegment(value: _Sort.city, label: Text('Thành phố'), icon: Icon(Icons.location_city, size: 16)),
                      ButtonSegment(value: _Sort.street, label: Text('Tên đường'), icon: Icon(Icons.sort_by_alpha, size: 16)),
                    ],
                    selected: {_sort},
                    onSelectionChanged: (v) => setState(() => _sort = v.first),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 0,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(
                      label: const Text('Tất cả'),
                      selected: _filter == _Filter.all,
                      onSelected: (_) => setState(() => _filter = _Filter.all),
                    ),
                    ChoiceChip(
                      label: const Text('Tốc độ'),
                      selected: _filter == _Filter.speed,
                      onSelected: (_) => setState(() => _filter = _Filter.speed),
                    ),
                    ChoiceChip(
                      label: const Text('Đèn đỏ'),
                      selected: _filter == _Filter.redLight,
                      onSelected: (_) => setState(() => _filter = _Filter.redLight),
                    ),
                    if (cities.isNotEmpty)
                      PopupMenuButton<String>(
                        tooltip: 'Lọc theo thành phố',
                        onSelected: (v) => setState(() => _city = v),
                        itemBuilder: (_) => [
                          const PopupMenuItem(value: '', child: Text('Tất cả thành phố')),
                          for (final e in cities.entries)
                            PopupMenuItem(value: e.key, child: Text('${e.key} (${e.value})')),
                        ],
                        child: Chip(
                          avatar: const Icon(Icons.location_city, size: 16),
                          label: Text(_city.isEmpty ? 'Thành phố: tất cả' : _city),
                        ),
                      ),
                    if (ca.inactiveCount > 0)
                      FilterChip(
                        label: const Text('Ẩn camera chưa hoạt động'),
                        selected: _hideInactive,
                        onSelected: (v) => setState(() => _hideInactive = v),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Hiện $_shown / ${ca.all.length} camera'
                    '${t.pos == null ? ' (chưa có GPS nên chưa tính khoảng cách)' : ''}',
                    style: const TextStyle(fontSize: 12, color: AppColors.textDim),
                  ),
                ),
              ),
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            ca.all.isEmpty
                                ? 'Chưa có camera nào. Bấm "Tải từ OpenStreetMap" hoặc "Thêm danh sách".'
                                : 'Không có camera khớp bộ lọc.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: AppColors.textDim),
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.border),
                        itemBuilder: (context, i) {
                          final it = items[i];
                          return it is _Header ? _header(it) : _tile(it as _Row);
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
