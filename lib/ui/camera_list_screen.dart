import 'package:flutter/material.dart';

import '../geo.dart';
import '../models.dart';
import '../tracker.dart';
import 'ca_camera_list_screen.dart';
import 'pick_text_file.dart';
import 'theme.dart';

enum _Filter { all, speed, redLight }

/// Danh sách camera: xem toàn bộ camera đã biết (kèm khoảng cách), bấm để xem trên bản đồ,
/// cập nhật danh sách mới (tải lại dữ liệu chính thức, nhập CSV / link) và tự thêm camera.
class CameraListScreen extends StatefulWidget {
  const CameraListScreen({super.key, required this.tracker});

  final Tracker tracker;

  @override
  State<CameraListScreen> createState() => _CameraListScreenState();
}

class _CameraListScreenState extends State<CameraListScreen> {
  _Filter _filter = _Filter.all;
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Tracker get t => widget.tracker;

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 5)));
  }

  Future<void> _update() async {
    final msg = await t.updateCameraList();
    _toast(msg);
  }

  Future<void> _import() async {
    final ctrl = TextEditingController();
    var merge = true;
    String? pickedText, pickedName, pickErr;
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Thêm danh sách camera'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Chọn file CSV trên máy, dán đường link hoặc dán nội dung CSV. Cột: Name, Type, District, Latitude, '
                  'Longitude, Location, Notes (như file của thành phố San José). Dòng có Latitude / Longitude '
                  'dùng được ngay, không cần mạng; dòng không có thì app tìm vị trí theo tên đường.',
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
                  minLines: 4,
                  maxLines: 10,
                  keyboardType: TextInputType.multiline,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'https://… hoặc Name,Type,District,Latitude,Longitude,Location,Notes…',
                  ),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: merge,
                  onChanged: (v) => setS(() => merge = v ?? true),
                  title: const Text('Gộp vào danh sách hiện tại', style: TextStyle(fontSize: 14)),
                  subtitle: const Text(
                    'Bỏ chọn để thay thế hoàn toàn danh sách hiện tại.',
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
    if (text == null) return;
    _toast('Đang thêm…');
    final msg = await t.importCameraList(text, merge: merge);
    _toast(msg);
  }

  Future<void> _restore() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quay về danh sách gốc?'),
        content: const Text('Danh sách đã nhập sẽ bị bỏ, dùng lại danh sách đi kèm app.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Đồng ý')),
        ],
      ),
    );
    if (ok != true) return;
    _toast(await t.restoreCameraList());
  }

  Future<void> _addHere() async {
    if (t.pos == null) {
      _toast('Chưa có vị trí GPS.');
      return;
    }
    final ctrl = TextEditingController();
    var kind = CameraKind.speed;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Thêm camera tại vị trí hiện tại'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Tên / vị trí (tuỳ chọn)',
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<CameraKind>(
                segments: const [
                  ButtonSegment(value: CameraKind.speed, label: Text('Tốc độ')),
                  ButtonSegment(value: CameraKind.redLight, label: Text('Đèn đỏ')),
                ],
                selected: {kind},
                onSelectionChanged: (v) => setS(() => kind = v.first),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Thêm')),
          ],
        ),
      ),
    );
    final name = ctrl.text;
    ctrl.dispose();
    if (ok != true) return;
    _toast(await t.addUserCameraHere(kind, name));
  }

  void _open(CameraEntry e) {
    final c = e.camera;
    if (c == null) {
      _toast('Chưa định vị được vị trí này. Bấm "Cập nhật danh sách" để thử lại.');
      return;
    }
    Navigator.of(context).pop();
    // chờ màn hình đóng xong rồi mới mở bản đồ
    Future.delayed(const Duration(milliseconds: 350), () => t.focusCamera(c));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: t,
      builder: (context, _) {
        final p = t.pos;
        var entries = t.cameraEntries();
        final total = entries.length;
        final q = _query.trim().toLowerCase();
        entries = [
          for (final e in entries)
            if ((_filter == _Filter.all ||
                    (_filter == _Filter.speed && e.kind == CameraKind.speed) ||
                    (_filter == _Filter.redLight && e.kind == CameraKind.redLight)) &&
                (q.isEmpty || '${e.title} ${e.subtitle ?? ''} ${e.source}'.toLowerCase().contains(q)))
              e,
        ];
        double? dist(CameraEntry e) {
          final c = e.camera;
          if (c == null || p == null) return null;
          return distanceM(p.latitude, p.longitude, c.lat, c.lon);
        }

        entries.sort((a, b) {
          final da = dist(a), db = dist(b);
          if (da != null && db != null) return da.compareTo(db);
          if (da != null) return -1;
          if (db != null) return 1;
          return a.title.compareTo(b.title);
        });
        final located = entries.where((e) => e.camera != null).length;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Danh sách camera'),
            actions: [
              IconButton(
                tooltip: 'Thêm camera tại vị trí hiện tại',
                icon: const Icon(Icons.add_location_alt_outlined),
                onPressed: _addHere,
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'import') _import();
                  if (v == 'restore') _restore();
                  if (v == 'ca') {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => CaCameraListScreen(tracker: t)),
                    );
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'import', child: Text('Thêm danh sách (CSV / link)')),
                  PopupMenuItem(value: 'restore', child: Text('Quay về danh sách gốc')),
                  PopupMenuItem(value: 'ca', child: Text('Camera California (offline)')),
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
                    Text(
                      '$total camera • $located đã có vị trí trên bản đồ',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      t.camRepo.sanJose.status,
                      style: const TextStyle(fontSize: 12, color: AppColors.textDim),
                    ),
                    const SizedBox(height: 10),
                    // Wrap: màn hình hẹp hoặc chữ lớn thì nút xuống dòng thay vì tràn ra ngoài màn hình
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: t.updatingCameras ? null : _update,
                          icon: t.updatingCameras
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.refresh),
                          label: const Text('Cập nhật danh sách'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _import,
                          icon: const Icon(Icons.upload_file),
                          label: const Text('Thêm danh sách'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: TextField(
                  controller: _search,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    isDense: true,
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Tìm theo tên đường, giao lộ hoặc ghi chú',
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
                      label: const Text('Tốc độ'),
                      selected: _filter == _Filter.speed,
                      onSelected: (_) => setState(() => _filter = _Filter.speed),
                    ),
                    ChoiceChip(
                      label: const Text('Đèn đỏ'),
                      selected: _filter == _Filter.redLight,
                      onSelected: (_) => setState(() => _filter = _Filter.redLight),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: entries.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Chưa có camera nào. Bấm "Cập nhật danh sách" khi đang có mạng.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.textDim),
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 24),
                        itemCount: entries.length,
                        separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.border),
                        itemBuilder: (context, i) => _tile(entries[i], dist(entries[i])),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _tile(CameraEntry e, double? d) {
    final red = e.kind == CameraKind.redLight;
    final color = red ? const Color(0xFFFF7043) : AppColors.warn;
    final located = e.camera != null;
    final sub = [
      if (e.isNew) 'MỚI',
      if (e.subtitle != null && e.subtitle!.isNotEmpty) e.subtitle!,
      e.source,
      if (!located) 'chưa định vị được',
    ].join(' • ');
    return ListTile(
      onTap: () => _open(e),
      leading: CircleAvatar(
        backgroundColor: located ? color : AppColors.border,
        child: Icon(red ? Icons.traffic : Icons.camera_alt, size: 20, color: Colors.black),
      ),
      title: Text(
        e.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: e.isNew ? const TextStyle(fontWeight: FontWeight.w800) : null,
      ),
      subtitle: Text(
        sub,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, color: AppColors.textDim),
      ),
      trailing: e.userId != null
          ? IconButton(
              tooltip: 'Xoá',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => t.removeUserCamera(e.userId!),
            )
          : (d == null
              ? null
              : Text(
                  t.units.distance(d),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                )),
    );
  }
}
