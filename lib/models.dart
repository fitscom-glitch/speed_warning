enum CameraKind { speed, redLight }

enum SpeedState { ok, near, over }

class Camera {
  final String id;
  final double lat;
  final double lon;
  final CameraKind kind;
  final String? name;

  const Camera({
    required this.id,
    required this.lat,
    required this.lon,
    required this.kind,
    this.name,
  });

  /// Camera chính thức của thành phố San José (id bắt đầu bằng sj_): áp dụng mức phạt AB 645.
  bool get isSanJose => id.startsWith('sj_');
}

class NearbyCamera {
  final Camera camera;
  final double distanceM;
  const NearbyCamera(this.camera, this.distanceM);
}

/// Tốc độ tối đa của đoạn đường, giữ nguyên đơn vị gốc của dữ liệu OSM.
class SpeedLimit {
  const SpeedLimit(this.value, this.mph, {this.estimated = false, this.source = ''});
  final int value;
  final bool mph;

  /// Nguồn dữ liệu: 'TomTom' hoặc 'OpenStreetMap'.
  final String source;

  /// true: OSM chưa ghi maxspeed, giá trị suy ra theo luật mặc định (vd. đường dân cư California 25 mph).
  final bool estimated;

  /// Đổi sang đơn vị hiển thị (làm tròn bội số 5 khi phải quy đổi).
  int inUnit(bool toMph) {
    if (toMph == mph) return value;
    final converted = mph ? value * 1.609344 : value * 0.621371;
    return (converted / 5).round() * 5;
  }

  String get key => '$value${mph ? 'mph' : 'kmh'}${estimated ? 'e' : ''}';
}

class TripPoint {
  const TripPoint(this.lat, this.lon);
  final double lat;
  final double lon;
}
