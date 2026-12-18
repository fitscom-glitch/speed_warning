import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../geo.dart';
import '../models.dart';
import '../tracker.dart';
import 'theme.dart';
import 'widgets.dart';

// Đảo màu bản đồ OSM sang nền tối (đồng bộ với giao diện).
const ColorFilter _darkFilter = ColorFilter.matrix(<double>[
  -0.2126, -0.7152, -0.0722, 0, 245,
  -0.2126, -0.7152, -0.0722, 0, 248,
  -0.2126, -0.7152, -0.0722, 0, 255,
  0, 0, 0, 1, 0,
]);

Widget _darkTile(BuildContext context, Widget tileWidget, TileImage tile) =>
    ColorFiltered(colorFilter: _darkFilter, child: tileWidget);

/// Bản đồ OpenStreetMap (flutter_map, miễn phí, không cần API key):
/// tự bám vị trí thật, xoay theo hướng xe, hiện camera và đường đã đi.
class MapPanel extends StatefulWidget {
  const MapPanel({super.key, required this.tracker});

  final Tracker tracker;

  @override
  State<MapPanel> createState() => _MapPanelState();
}

class _MapPanelState extends State<MapPanel> with SingleTickerProviderStateMixin {
  final MapController _mc = MapController();
  late final AnimationController _anim;

  bool _ready = false;
  bool _placed = false; // đã đặt camera lần đầu vào vị trí thật chưa
  bool _follow = true;
  bool _headingUp = true;
  double _bearing = 0;
  Timer? _refollow;

  // camera hiện tại (do ta điều khiển) và điểm xuất phát / đích của đoạn chuyển động mượt
  double _lat = 37.3861, _lon = -122.0839, _zoom = 16.5, _rot = 0;
  double _fromLat = 0, _fromLon = 0, _fromZoom = 0, _fromRot = 0;
  double _toLat = 0, _toLon = 0, _toZoom = 0, _toRot = 0;

  int _seenPos = -1;
  int _seenCam = -1;
  int _seenTrip = -1;
  int _seenFocus = 0;
  List<Marker> _camMarkers = const [];
  List<Polyline> _lines = const [];

  Tracker get t => widget.tracker;

  @override
  void initState() {
    super.initState();
    final p = t.pos;
    if (p != null) {
      _lat = p.latitude;
      _lon = p.longitude;
    }
    _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
      ..addListener(_tick);
    _seenCam = t.camVersion;
    _seenTrip = t.tripVersion;
    _seenFocus = t.focusSeq;
    _camMarkers = _buildMarkers();
    _lines = _buildLines();
    t.addListener(_onTick);
  }

  @override
  void dispose() {
    t.removeListener(_onTick);
    _refollow?.cancel();
    _anim.dispose();
    _mc.dispose();
    super.dispose();
  }

  void _onTick() {
    var rebuild = false;
    if (_seenCam != t.camVersion) {
      _seenCam = t.camVersion;
      _camMarkers = _buildMarkers();
      rebuild = true;
    }
    if (_seenTrip != t.tripVersion) {
      _seenTrip = t.tripVersion;
      _lines = _buildLines();
      rebuild = true;
    }
    if (_seenFocus != t.focusSeq) {
      _seenFocus = t.focusSeq;
      final f = t.focused;
      if (f != null) _focusOn(f);
    }
    if (_seenPos != t.posSeq) {
      _seenPos = t.posSeq;
      _followCamera();
    }
    if (rebuild && mounted) setState(() {});
  }

  List<Marker> _buildMarkers() => [
        for (final c in t.mapCameras)
          Marker(
            point: LatLng(c.lat, c.lon),
            width: 44,
            height: 44,
            rotate: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _showCamera(c),
              child: Center(
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: c.kind == CameraKind.redLight ? const Color(0xFFFF7043) : AppColors.warn,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: Icon(
                    c.kind == CameraKind.redLight ? Icons.traffic : Icons.camera_alt,
                    size: 18,
                    color: Colors.black,
                  ),
                ),
              ),
            ),
          ),
      ];

  // Đưa camera được chọn từ danh sách vào giữa bản đồ, 20 giây sau tự bám lại xe
  void _focusOn(Camera c) {
    if (!_ready) return;
    _refollow?.cancel();
    _anim.stop();
    setState(() => _follow = false);
    _lat = c.lat;
    _lon = c.lon;
    _zoom = 17.5;
    _rot = 0;
    _mc.moveAndRotate(LatLng(_lat, _lon), _zoom, _rot);
    _refollow = Timer(const Duration(seconds: 20), () {
      if (mounted) _recenter();
    });
    _showCamera(c);
  }

  void _showCamera(Camera c) {
    final red = c.kind == CameraKind.redLight;
    final p = t.pos;
    final dist = p == null ? null : distanceM(p.latitude, p.longitude, c.lat, c.lon);
    final place = (c.place ?? c.name?.replaceFirst('San José • ', '') ?? '').trim();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    red ? Icons.traffic : Icons.camera_alt,
                    color: red ? const Color(0xFFFF7043) : AppColors.warn,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    red ? 'Camera đèn đỏ' : 'Camera đo tốc độ',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  if (dist != null)
                    Text(
                      t.units.distance(dist),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                ],
              ),
              if (place.isNotEmpty && place != 'San José')
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(place, style: const TextStyle(fontSize: 16)),
                ),
              if (c.note != null && c.note!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    c.note!,
                    style: const TextStyle(fontSize: 14, color: AppColors.textDim),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Polyline> _buildLines() {
    if (t.tripPoints.length < 2) return const [];
    return [
      Polyline(
        points: [for (final p in t.tripPoints) LatLng(p.lat, p.lon)],
        strokeWidth: 6,
        color: AppColors.accent,
        borderStrokeWidth: 2,
        borderColor: Colors.black54,
      ),
    ];
  }

  // Mỗi nhịp animation: nội suy vị trí / zoom / góc xoay rồi đặt camera
  void _tick() {
    if (!_ready) return;
    final k = _anim.value;
    _lat = _fromLat + (_toLat - _fromLat) * k;
    _lon = _fromLon + (_toLon - _fromLon) * k;
    _zoom = _fromZoom + (_toZoom - _fromZoom) * k;
    _rot = _fromRot + (_toRot - _fromRot) * k;
    _mc.moveAndRotate(LatLng(_lat, _lon), _zoom, _rot);
  }

  void _followCamera() {
    final p = t.pos;
    if (!_ready || p == null || !_follow) return;
    final mps = t.speedMps;
    if (_headingUp && mps > 1.5) _bearing = t.heading;

    final zoom = mps > 22 ? 15.6 : (mps > 11 ? 16.4 : 17.4);
    final wantRot = _headingUp ? -_bearing : 0.0;
    // xoay theo đường ngắn nhất (tránh quay 350° khi chỉ lệch 10°)
    final delta = ((wantRot - _rot + 540) % 360) - 180;

    final far = !_placed ||
        (p.latitude - _lat).abs() > 0.005 ||
        (p.longitude - _lon).abs() > 0.005;
    if (far) {
      _placed = true;
      _anim.stop();
      _lat = p.latitude;
      _lon = p.longitude;
      _zoom = zoom;
      _rot = _rot + delta;
      _mc.moveAndRotate(LatLng(_lat, _lon), _zoom, _rot);
      return;
    }

    _fromLat = _lat;
    _fromLon = _lon;
    _fromZoom = _zoom;
    _fromRot = _rot;
    _toLat = p.latitude;
    _toLon = p.longitude;
    _toZoom = zoom;
    _toRot = _rot + delta;
    _anim.forward(from: 0);
  }

  void _recenter() {
    _refollow?.cancel();
    setState(() => _follow = true);
    _followCamera();
  }

  Marker _meMarker(double lat, double lon) {
    // marker luôn thẳng đứng trên màn hình; mũi tên quay theo (hướng xe + góc xoay bản đồ)
    final angle = (t.heading + _rot) * 3.1415926535 / 180.0;
    return Marker(
      point: LatLng(lat, lon),
      width: 64,
      height: 64,
      rotate: true,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.accent.withAlpha(50),
            ),
          ),
          Transform.rotate(
            angle: angle,
            child: const Icon(Icons.navigation, size: 34, color: AppColors.accent),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = t.pos;
    return Stack(
      children: [
        Positioned.fill(
          child: FlutterMap(
            mapController: _mc,
            options: MapOptions(
              initialCenter: LatLng(_lat, _lon),
              initialZoom: _zoom,
              minZoom: 3,
              maxZoom: 19,
              backgroundColor: AppColors.bg,
              // cho kéo / phóng to, khoá xoay tay (app tự xoay theo hướng xe)
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              onMapReady: () {
                _ready = true;
                final f = t.focused;
                if (f != null && DateTime.now().difference(t.focusAt) < const Duration(seconds: 5)) {
                  _seenFocus = t.focusSeq;
                  _focusOn(f);
                } else {
                  _followCamera();
                }
              },
              onPositionChanged: (camera, hasGesture) {
                if (!hasGesture) return; // chuyển động do app tự điều khiển
                _anim.stop();
                _lat = camera.center.latitude;
                _lon = camera.center.longitude;
                _zoom = camera.zoom;
                _rot = camera.rotation;
                _refollow?.cancel();
                if (_follow) setState(() => _follow = false);
                // 15 giây không chạm thì tự bám lại xe
                _refollow = Timer(const Duration(seconds: 15), () {
                  if (mounted) _recenter();
                });
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.speed_warning',
                maxNativeZoom: 19,
                tileBuilder: _darkTile,
              ),
              PolylineLayer(polylines: _lines),
              MarkerLayer(markers: _camMarkers),
              if (p != null) MarkerLayer(markers: [_meMarker(p.latitude, p.longitude)]),
              RichAttributionWidget(
                alignment: AttributionAlignment.bottomLeft,
                attributions: [TextSourceAttribution('© OpenStreetMap contributors')],
              ),
            ],
          ),
        ),
        Positioned(
          right: 12,
          bottom: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RoundIconButton(
                icon: _headingUp ? Icons.navigation : Icons.explore,
                onTap: () {
                  setState(() => _headingUp = !_headingUp);
                  _followCamera();
                },
              ),
              const SizedBox(height: 10),
              RoundIconButton(
                icon: Icons.my_location,
                active: _follow,
                onTap: _recenter,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
