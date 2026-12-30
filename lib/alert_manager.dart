import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'fines.dart';
import 'models.dart';
import 'settings.dart';
import 'units.dart';

/// Cảnh báo bằng giọng nói + âm báo + rung:
/// vượt tốc độ, camera tốc độ / đèn đỏ (báo xa và báo gần), đổi giới hạn tốc độ, mất/có lại GPS.
class AlertManager {
  AlertManager(this._s);

  final AppSettings _s;
  final FlutterTts _tts = FlutterTts();
  bool _vi = true;
  bool _inited = false;

  DateTime? _overSince;
  DateTime? _lastSpeedAlert;
  DateTime? _lastCamAnnounce;
  DateTime? _lastLimitAlert;
  final Map<String, int> _camStage = {};
  final Map<String, DateTime> _camAt = {};

  Future<void> init() async {
    if (_inited) return;
    _inited = true;
    try {
      await _tts.setSpeechRate(0.5);
      await _tts.setPitch(1.0);
    } catch (_) {}
    try {
      // Dùng luồng âm thanh dẫn đường: tự hạ nhỏ nhạc đang phát khi đọc cảnh báo
      await (_tts as dynamic).setAudioAttributesForNavigation();
    } catch (_) {}
    await applyLanguage();
  }

  Future<void> applyLanguage() async {
    try {
      if (_s.english) {
        _vi = false;
      } else {
        final ok = await _tts.isLanguageAvailable('vi-VN');
        _vi = ok == true || ok == 1;
      }
      await _tts.setLanguage(_vi ? 'vi-VN' : 'en-US');
    } catch (_) {
      _vi = false;
    }
  }

  String _unitWord(bool mph) => _vi
      ? (mph ? 'dặm một giờ' : 'ki lô mét một giờ')
      : (mph ? 'miles per hour' : 'kilometers per hour');

  /// Tên vị trí camera để đọc: "Saratoga Avenue & Los Felice Drive" -> "Saratoga Avenue và Los Felice Drive".
  String? _place(Camera c) {
    final raw = c.place ?? c.name?.replaceFirst('San José • ', '');
    if (raw == null) return null;
    final t = raw.trim();
    if (t.isEmpty || t == 'San José') return null;
    return t.replaceAll('&', _vi ? 'và' : 'and');
  }

  void onUpdate({
    required double speed,
    required int? limit,
    required bool mph,
    required NearbyCamera? camera,
    double? overMph,
    double speedMph = 0,
  }) {
    final now = DateTime.now();

    // 1) Vượt tốc độ: phải vượt liên tục >= 3 giây, nhắc lại sau 20 giây
    if (limit != null && speed > limit + _s.tolerance) {
      _overSince ??= now;
      if (_s.speedAlert) {
        final sustained = now.difference(_overSince!) >= const Duration(seconds: 3);
        final cooled = _lastSpeedAlert == null ||
            now.difference(_lastSpeedAlert!) >= const Duration(seconds: 20);
        if (sustained && cooled) {
          _lastSpeedAlert = now;
          final w = _unitWord(mph);
          _cue(_vi
              ? 'Bạn đang chạy quá tốc độ. Giới hạn $limit $w.'
              : 'You are speeding. The speed limit is $limit $w.');
        }
      }
    } else {
      _overSince = null;
    }

    // 2) Camera phía trước
    if (camera != null && _s.cameraAlert) {
      _camera(camera, speed, limit, mph, now, overMph, speedMph);
    }
  }

  void _camera(
    NearbyCamera cam,
    double speed,
    int? limit,
    bool mph,
    DateTime now,
    double? overMph,
    double speedMph,
  ) {
    final id = cam.camera.id;
    final at = _camAt[id];
    if (at != null && now.difference(at) > const Duration(minutes: 5)) {
      _camStage.remove(id);
      _camAt.remove(id);
    }
    final stage = _camStage[id] ?? 0;
    final red = cam.camera.kind == CameraKind.redLight;

    if (stage == 0) {
      // Báo xa: nói rõ loại camera và khoảng cách
      _camStage[id] = 1;
      _camAt[id] = now;
      // hai camera sát nhau (2 chiều cùng một điểm): chỉ báo xa một lần trong 25 giây
      final recent = _lastCamAnnounce != null &&
          now.difference(_lastCamAnnounce!) < const Duration(seconds: 25);
      if (recent) return;
      _lastCamAnnounce = now;
      final d = Units(mph).spokenDistance(cam.distanceM, _vi);
      final what = _vi ? (red ? 'đèn đỏ' : 'đo tốc độ') : (red ? 'red light' : 'speed');
      final place = _place(cam.camera);
      _cue(_vi
          ? 'Phía trước $d có camera $what${place == null ? '' : ', tại $place'}.'
          : 'Caution, $what camera ahead, $d${place == null ? '' : ', at $place'}.');
    } else if (stage == 1) {
      // Báo gần: chỉ nhắc khi cần (đèn đỏ luôn nhắc; camera tốc độ nhắc nếu đang quá giới hạn)
      if (cam.distanceM <= 180) {
        if (red) {
          _camStage[id] = 2;
          final place = _place(cam.camera);
          _cue(
            _vi
                ? 'Sắp tới camera đèn đỏ${place == null ? '' : ' tại $place'}. Hãy chú ý đèn tín hiệu.'
                : 'Red light camera ahead${place == null ? '' : ' at $place'}. Watch the signal.',
            urgent: true,
          );
        } else if (limit != null && speed > limit) {
          _camStage[id] = 2;
          final w = _unitWord(mph);
          // Camera San José (AB 645): nói rõ đang vượt bao nhiêu và mức phạt dự kiến
          final fine = (cam.camera.isSanJose && overMph != null)
              ? Ab645.fineUsd(overMph, speedMph)
              : null;
          final over = overMph?.round() ?? 0;
          final String text;
          if (fine != null) {
            text = _vi
                ? 'Sắp tới camera. Bạn đang vượt $over dặm một giờ, có thể bị phạt $fine đô la. Hãy giảm tốc độ.'
                : 'Speed camera ahead. You are $over miles per hour over, the fine could be $fine dollars. Slow down.';
          } else {
            text = _vi
                ? 'Sắp tới camera. Hãy giảm tốc độ. Giới hạn $limit $w.'
                : 'Speed camera ahead. Slow down. Limit $limit $w.';
          }
          _cue(text, urgent: true);
        } else if (cam.distanceM <= 60) {
          _camStage[id] = 2; // đã đi đúng tốc độ, không cần nhắc
        }
      }
    }
  }

  /// Giới hạn tốc độ vừa đổi (đã xác nhận). Cách nhau ít nhất 6 giây để không đọc dồn khi dữ liệu nhấp nháy.
  void onLimitChanged(int limit, bool mph) {
    if (!_s.limitChangeAlert) return;
    final now = DateTime.now();
    if (_lastLimitAlert != null && now.difference(_lastLimitAlert!) < const Duration(seconds: 15)) return;
    _lastLimitAlert = now;
    final w = _unitWord(mph);
    _cue(
      _vi ? 'Giới hạn tốc độ mới: $limit $w.' : 'New speed limit: $limit $w.',
      soft: true,
    );
  }

  void onGpsLost() {
    if (!_s.gpsAlert) return;
    _cue(_vi ? 'Mất tín hiệu GPS.' : 'GPS signal lost.');
  }

  void onGpsBack() {
    if (!_s.gpsAlert) return;
    _cue(_vi ? 'Đã có lại tín hiệu GPS.' : 'GPS signal restored.', soft: true);
  }

  /// Thành phố vừa thêm camera mới trong dữ liệu chính thức.
  void announceNewCameras(int n) {
    _cue(
      _vi ? 'Có $n camera mới ở San José.' : '$n new camera${n == 1 ? '' : 's'} in San José.',
      soft: true,
    );
  }

  /// Nghe thử trong phần cài đặt.
  Future<void> test() => _cue(
        _vi
            ? 'Đây là cảnh báo thử. Phía trước có camera đo tốc độ.'
            : 'This is a test alert. Speed camera ahead.',
        urgent: true,
      );

  Future<void> _cue(String text, {bool urgent = false, bool soft = false}) async {
    if (!soft) {
      if (_s.vibrate) HapticFeedback.heavyImpact();
      if (_s.beep) SystemSound.play(SystemSoundType.alert);
    }
    if (_s.voice) {
      try {
        if (urgent) await _tts.stop();
        await _tts.setVolume(_s.volume);
        await _tts.speak(text);
      } catch (_) {}
    }
  }

  void dispose() {
    try {
      _tts.stop();
    } catch (_) {}
  }
}
