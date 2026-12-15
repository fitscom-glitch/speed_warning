import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'models.dart';

/// Cảnh báo vượt tốc độ và camera: giọng nói + rung + âm báo.
class AlertManager {
  final FlutterTts _tts = FlutterTts();
  bool _vi = true;
  bool muted = false;

  DateTime? _overSince;
  DateTime? _lastSpeedAlert;
  final Map<String, DateTime> _cameraAlerted = {};

  Future<void> init() async {
    try {
      final ok = await _tts.isLanguageAvailable('vi-VN');
      _vi = ok == true || ok == 1;
      await _tts.setLanguage(_vi ? 'vi-VN' : 'en-US'); // đổi ở đây nếu muốn giọng khác
      await _tts.setSpeechRate(0.5);
    } catch (_) {
      _vi = false;
    }
  }

  void onUpdate({
    required double speedMph,
    required int? limitMph,
    required int toleranceMph,
    required NearbyCamera? camera,
  }) {
    final now = DateTime.now();

    // 1) Vượt tốc độ: phải vượt liên tục >= 3 giây, nhắc lại sau 20 giây
    if (limitMph != null && speedMph > limitMph + toleranceMph) {
      _overSince ??= now;
      final sustained = now.difference(_overSince!) >= const Duration(seconds: 3);
      final cooled = _lastSpeedAlert == null ||
          now.difference(_lastSpeedAlert!) >= const Duration(seconds: 20);
      if (sustained && cooled) {
        _lastSpeedAlert = now;
        _alert(_vi
            ? 'Bạn đang chạy quá tốc độ. Giới hạn $limitMph dặm một giờ.'
            : 'Slow down. Speed limit $limitMph.');
      }
    } else {
      _overSince = null;
    }

    // 2) Camera phía trước: báo 1 lần cho mỗi camera, cho phép báo lại sau 5 phút
    if (camera != null) {
      final id = camera.camera.id;
      final last = _cameraAlerted[id];
      if (last == null || now.difference(last) > const Duration(minutes: 5)) {
        _cameraAlerted[id] = now;
        final red = camera.camera.kind == CameraKind.redLight;
        _alert(_vi
            ? (red ? 'Phía trước có camera đèn đỏ.' : 'Phía trước có camera đo tốc độ.')
            : (red ? 'Red light camera ahead.' : 'Speed camera ahead.'));
      }
    }
  }

  void _alert(String text) {
    HapticFeedback.heavyImpact();
    SystemSound.play(SystemSoundType.alert);
    if (!muted) _tts.speak(text);
  }
}
