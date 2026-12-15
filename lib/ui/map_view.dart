import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../models.dart';
import '../tracker.dart';
import 'theme.dart';
import 'widgets.dart';

const String _darkStyle = r'''
[
{"elementType":"geometry","stylers":[{"color":"#12181f"}]},
{"elementType":"labels.text.fill","stylers":[{"color":"#8a97a8"}]},
{"elementType":"labels.text.stroke","stylers":[{"color":"#0a0e13"}]},
{"featureType":"administrative","elementType":"geometry","stylers":[{"color":"#263241"}]},
{"featureType":"poi","stylers":[{"visibility":"off"}]},
{"featureType":"transit","stylers":[{"visibility":"off"}]},
{"featureType":"road","elementType":"geometry","stylers":[{"color":"#2a3644"}]},
{"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#9aa7b8"}]},
{"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#3b4b5e"}]},
{"featureType":"water","elementType":"geometry","stylers":[{"color":"#0b1118"}]}
]
''';

/// Bản đồ Google: tự bám vị trí thật, xoay theo hướng xe, hiện camera và đường đã đi.
class MapPanel extends StatefulWidget {
  const MapPanel({super.key, required this.tracker});

  final Tracker tracker;

  @override
  State<MapPanel> createState() => _MapPanelState();
}

class _MapPanelState extends State<MapPanel> {
  GoogleMapController? _ctrl;
  bool _follow = true;
  bool _headingUp = true;
  bool _traffic = false;
  double _bearing = 0;
  Timer? _refollow;

  int _seenPos = -1;
  int _seenCam = -1;
  int _seenTrip = -1;
  Set<Marker> _markers = <Marker>{};
  Set<Polyline> _lines = <Polyline>{};

  Tracker get t => widget.tracker;

  @override
  void initState() {
    super.initState();
    _seenCam = t.camVersion;
    _seenTrip = t.tripVersion;
    _markers = _buildMarkers();
    _lines = _buildLines();
    t.addListener(_onTick);
  }

  @override
  void dispose() {
    t.removeListener(_onTick);
    _refollow?.cancel();
    _ctrl?.dispose();
    super.dispose();
  }

  void _onTick() {
    var rebuild = false;
    if (_seenCam != t.camVersion) {
      _seenCam = t.camVersion;
      _markers = _buildMarkers();
      rebuild = true;
    }
    if (_seenTrip != t.tripVersion) {
      _seenTrip = t.tripVersion;
      _lines = _buildLines();
      rebuild = true;
    }
    if (_seenPos != t.posSeq) {
      _seenPos = t.posSeq;
      _followCamera();
    }
    if (rebuild && mounted) setState(() {});
  }

  Set<Marker> _buildMarkers() => {
        for (final c in t.cameras)
          Marker(
            markerId: MarkerId(c.id),
            position: LatLng(c.lat, c.lon),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              c.kind == CameraKind.redLight
                  ? BitmapDescriptor.hueRed
                  : BitmapDescriptor.hueOrange,
            ),
            infoWindow: InfoWindow(
              title: c.kind == CameraKind.redLight ? 'Camera đèn đỏ' : 'Camera đo tốc độ',
              snippet: c.name,
            ),
          ),
      };

  Set<Polyline> _buildLines() {
    if (t.tripPoints.length < 2) return <Polyline>{};
    return {
      Polyline(
        polylineId: const PolylineId('trip'),
        color: AppColors.accent,
        width: 6,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        jointType: JointType.round,
        points: [for (final p in t.tripPoints) LatLng(p.lat, p.lon)],
      ),
    };
  }

  void _followCamera() {
    final c = _ctrl;
    final p = t.pos;
    if (c == null || p == null || !_follow) return;
    final mps = t.speedMps;
    if (_headingUp && mps > 1.5) _bearing = t.heading;
    final zoom = mps > 22 ? 15.3 : (mps > 11 ? 16.2 : 17.2);
    c.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: LatLng(p.latitude, p.longitude),
          zoom: zoom,
          bearing: _headingUp ? _bearing : 0,
          tilt: _headingUp ? 40 : 0,
        ),
      ),
    );
  }

  void _recenter() {
    _refollow?.cancel();
    setState(() => _follow = true);
    _followCamera();
  }

  @override
  Widget build(BuildContext context) {
    final p = t.pos;
    final initial = p != null
        ? LatLng(p.latitude, p.longitude)
        : const LatLng(37.3861, -122.0839);
    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            onPointerDown: (_) {
              _refollow?.cancel();
              if (_follow) setState(() => _follow = false);
            },
            onPointerUp: (_) {
              _refollow?.cancel();
              _refollow = Timer(const Duration(seconds: 15), () {
                if (mounted) _recenter();
              });
            },
            child: GoogleMap(
              initialCameraPosition: CameraPosition(target: initial, zoom: 16.5),
              style: _darkStyle,
              myLocationEnabled: true,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              compassEnabled: false,
              mapToolbarEnabled: false,
              trafficEnabled: _traffic,
              markers: _markers,
              polylines: _lines,
              onMapCreated: (c) {
                _ctrl = c;
                _followCamera();
              },
            ),
          ),
        ),
        Positioned(
          right: 12,
          bottom: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RoundIconButton(
                icon: Icons.traffic,
                active: _traffic,
                onTap: () => setState(() => _traffic = !_traffic),
              ),
              const SizedBox(height: 10),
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
