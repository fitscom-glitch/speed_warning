import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'models.dart';
import 'tracker.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SpeedWarningApp());
}

class SpeedWarningApp extends StatelessWidget {
  const SpeedWarningApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Cảnh báo tốc độ',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true),
        home: const HomePage(),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final tracker = Tracker();

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    tracker.start();
  }

  @override
  void dispose() {
    tracker.dispose();
    WakelockPlus.disable();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: tracker,
      builder: (context, _) {
        final bg = tracker.isOver ? const Color(0xFFB71C1C) : const Color(0xFF101418);
        return Scaffold(
          backgroundColor: bg,
          body: SafeArea(
            child: Column(
              children: [
                _topBar(),
                Expanded(child: Center(child: _center())),
                _cameraBanner(),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _topBar() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            Chip(
              avatar: const Icon(Icons.place, size: 18),
              label: Text(tracker.inCa ? 'California' : 'Ngoài California'),
            ),
            const Spacer(),
            IconButton(onPressed: _openSettings, icon: const Icon(Icons.settings)),
          ],
        ),
      );

  Widget _center() => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (tracker.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16, left: 24, right: 24),
              child: Text(
                tracker.error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.amber, fontSize: 16),
              ),
            ),
          Text(
            tracker.hasFix ? tracker.speedMph.round().toString() : '--',
            style: const TextStyle(fontSize: 140, fontWeight: FontWeight.bold, height: 1),
          ),
          const Text('mph', style: TextStyle(fontSize: 24, color: Colors.white70)),
          const SizedBox(height: 32),
          _limitSign(),
        ],
      );

  Widget _limitSign() => Container(
        width: 120,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.black, width: 4),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'SPEED\nLIMIT',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: Colors.black, fontSize: 16, fontWeight: FontWeight.bold, height: 1),
            ),
            Text(
              tracker.limitMph?.toString() ?? '--',
              style: const TextStyle(
                  color: Colors.black, fontSize: 56, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      );

  Widget _cameraBanner() {
    final c = tracker.nextCamera;
    if (c == null) return const SizedBox(height: 24);
    final red = c.camera.kind == CameraKind.redLight;
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.amber.shade700,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.camera_alt, size: 36, color: Colors.black),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  red ? 'Camera đèn đỏ phía trước' : 'Camera đo tốc độ phía trước',
                  style: const TextStyle(
                      color: Colors.black, fontSize: 18, fontWeight: FontWeight.bold),
                ),
                Text(_fmtDist(c.distanceM),
                    style: const TextStyle(color: Colors.black, fontSize: 16)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _fmtDist(double m) {
    final ft = m * 3.28084;
    if (ft < 1000) return '${((ft / 50).round() * 50)} ft';
    return '${(m / 1609.34).toStringAsFixed(1)} mi';
  }

  void _openSettings() {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => ListenableBuilder(
        listenable: tracker,
        builder: (context, _) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                title: const Text('Cảnh báo bằng giọng nói'),
                value: !tracker.alerts.muted,
                onChanged: tracker.setVoice,
              ),
              ListTile(
                title: Text('Báo khi vượt giới hạn +${tracker.toleranceMph} mph'),
                subtitle: Slider(
                  value: tracker.toleranceMph.toDouble(),
                  min: 0,
                  max: 10,
                  divisions: 10,
                  label: '+${tracker.toleranceMph}',
                  onChanged: (v) => tracker.setTolerance(v.round()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
