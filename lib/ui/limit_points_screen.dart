import 'package:flutter/material.dart';

import '../data/limit_store.dart';
import '../geo.dart';
import '../tracker.dart';
import 'theme.dart';

enum _Filter { all, data, none }

/// Danh sách điểm giới hạn tốc độ đã lưu trong máy (từ lần chạy trước và từ hỏi trước phía trước xe).
/// Bấm một điểm để xem trên bản đồ; xoá từng điểm hoặc xoá tất cả (app sẽ hỏi lại khi cần).
class LimitPointsScreen extends StatefulWidget {
  const LimitPointsScreen({super.key, required this.tracker});

  final Tracker tracker;

  @override
  State<LimitPointsScreen> createState() => _LimitPointsScreenState();
}

class _Row {
  _Row(this.point, this.distM);
  final StoredPoint point;
  final double? distM;
}

class _LimitPointsScreenState extends State<LimitPointsScreen> {
  _Filter _filter = _Filter.all;
  List<_Row> _rows = const [];

  Tracker get t => widget.tracker;
  LimitStore get store => t.limitRepo.store;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final p = t.pos;
    final rows = [
      for (final s in store.points())
        _Row(s, p == null ? null : distanceM(p.latitude, p.longitude, s.lat, s.lon)),
    ];
    rows.sort((a, b) {
      final da = a.distM, db = b.distM;
      if (da != null && db != null) return da.compareTo(db);
      return b.point.at.compareTo(a.point.at); // chưa có GPS: điểm mới lưu lên trước
    });
    _rows = rows;
  }

  String _age(StoredPoint p) {
    final d = DateTime.now().difference(p.savedAt);
    if (d.inMinutes < 1) return 'vừa lưu';
    if (d.inHours < 1) return '${d.inMinutes} phút trước';
    if (d.inDays < 1) return '${d.inHours} giờ trước';
    return '${d.inDays} ngày trước';
  }

  String _limitText(StoredPoint p) {
    final l = p.limit;
    if (l == null) return 'Không có dữ liệu giới hạn';
    return '${l.value} ${l.mph ? 'mph' : 'km/h'}${l.estimated ? ' (ước tính)' : ''}';
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 4)));
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xoá tất cả điểm đã lưu?'),
        content: const Text(
          'App sẽ hỏi lại giới hạn tốc độ khi bạn chạy qua các đoạn đường này (có thể tốn thêm lượt TomTom / Mapbox).',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Xoá hết')),
        ],
      ),
    );
    if (ok != true) return;
    await store.clear();
    if (!mounted) return;
    setState(_reload);
    _toast('Đã xoá tất cả điểm đã lưu.');
  }

  void _open(_Row r) {
    final p = r.point;
    final label = '${_limitText(p)} • ${p.limit?.source.isNotEmpty == true ? '${p.limit!.source} • ' : ''}${_age(p)}';
    Navigator.of(context).pop();
    Future.delayed(const Duration(milliseconds: 350), () => t.focusPoint(p.lat, p.lon, label));
  }

  @override
  Widget build(BuildContext context) {
    final withData = _rows.where((r) => r.point.limit != null).length;
    final shown = [
      for (final r in _rows)
        if (_filter == _Filter.all ||
            (_filter == _Filter.data && r.point.limit != null) ||
            (_filter == _Filter.none && r.point.limit == null))
          r,
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Điểm giới hạn đã lưu'),
        actions: [
          IconButton(
            tooltip: 'Làm mới',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(_reload),
          ),
          IconButton(
            tooltip: 'Xoá tất cả',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: _rows.isEmpty ? null : _clearAll,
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
                Text(
                  '${_rows.length} điểm • $withData có giới hạn • ${_rows.length - withData} không có dữ liệu',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                  'App lưu giới hạn ở vị trí bạn đi qua và ở 100–500 m phía trước (nhớ 30 ngày; điểm không có dữ '
                  'liệu nhớ 2 ngày, tối đa 3.000 điểm). Chạy lại đoạn đường cũ thì giới hạn hiện ngay, không tốn '
                  'thêm yêu cầu TomTom / Mapbox.',
                  style: TextStyle(fontSize: 12, color: AppColors.textDim),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Tất cả'),
                  selected: _filter == _Filter.all,
                  onSelected: (_) => setState(() => _filter = _Filter.all),
                ),
                ChoiceChip(
                  label: const Text('Có giới hạn'),
                  selected: _filter == _Filter.data,
                  onSelected: (_) => setState(() => _filter = _Filter.data),
                ),
                ChoiceChip(
                  label: const Text('Không có dữ liệu'),
                  selected: _filter == _Filter.none,
                  onSelected: (_) => setState(() => _filter = _Filter.none),
                ),
              ],
            ),
          ),
          Expanded(
            child: shown.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Chưa có điểm nào. Điểm sẽ được lưu khi bạn chạy xe có mạng.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textDim),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: shown.length,
                    separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.border),
                    itemBuilder: (context, i) => _tile(shown[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _tile(_Row r) {
    final p = r.point;
    final l = p.limit;
    final sub = [
      if (p.street != null) p.street!,
      if (r.distM != null) t.units.distance(r.distM!),
      if (l != null && l.source.isNotEmpty) l.source,
      if (p.headingText.isNotEmpty) 'hướng ${p.headingText}',
      _age(p),
    ].join(' • ');
    return ListTile(
      onTap: () => _open(r),
      leading: Container(
        width: 48,
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: l == null ? AppColors.border : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: l == null ? AppColors.textDim : Colors.black, width: 2),
        ),
        child: Text(
          l == null ? '--' : '${l.value}',
          style: TextStyle(
            color: l == null ? AppColors.textDim : Colors.black,
            fontWeight: FontWeight.w800,
            fontSize: 20,
          ),
        ),
      ),
      title: Text(_limitText(p)),
      subtitle: Text(
        '$sub\n${p.lat.toStringAsFixed(5)}, ${p.lon.toStringAsFixed(5)}',
        style: const TextStyle(fontSize: 12, color: AppColors.textDim),
      ),
      isThreeLine: true,
      trailing: IconButton(
        tooltip: 'Xoá điểm này',
        icon: const Icon(Icons.delete_outline),
        onPressed: () {
          store.remove(p);
          setState(_reload);
        },
      ),
    );
  }
}
