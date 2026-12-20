enum CameraKind { speed, redLight }

enum SpeedState { ok, near, over }

class Camera {
  final String id;
  final double lat;
  final double lon;
  final CameraKind kind;
  final String? name;

  /// Vị trí để hiển thị / đọc, vd. "Saratoga Avenue & Los Felice Drive".
  final String? place;

  /// Ghi chú vị trí, vd. "South of Country Lane".
  final String? note;

  const Camera({
    required this.id,
    required this.lat,
    required this.lon,
    required this.kind,
    this.name,
    this.place,
    this.note,
  });

  /// Camera chính thức của thành phố San José (id bắt đầu bằng sj_): áp dụng mức phạt AB 645.
  bool get isSanJose => id.startsWith('sj_');
}

/// Ghim tạm trên bản đồ (xem điểm giới hạn đã lưu).
class MapPin {
  const MapPin(this.lat, this.lon, this.label);
  final double lat;
  final double lon;
  final String label;
}

/// Một dòng trong màn hình "Danh sách camera" (camera = null: chưa định vị được toạ độ).
class CameraEntry {
  const CameraEntry({
    this.camera,
    required this.kind,
    required this.title,
    this.subtitle,
    required this.source,
    this.userId,
    this.isNew = false,
  });

  /// Camera mới được phát hiện trong dữ liệu chính thức (14 ngày gần đây).
  final bool isNew;
  final Camera? camera;
  final CameraKind kind;
  final String title;
  final String? subtitle;

  /// Nguồn: Chính thức / Danh sách / Của bạn / Trong app / OpenStreetMap.
  final String source;

  /// Có giá trị nếu là camera do người dùng tự thêm (xoá được).
  final String? userId;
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

  /// Nguồn dữ liệu: 'TomTom', 'Mapbox' hoặc 'OpenStreetMap'.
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
