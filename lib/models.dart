enum CameraKind { speed, redLight }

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
}

class NearbyCamera {
  final Camera camera;
  final double distanceM;
  const NearbyCamera(this.camera, this.distanceM);
}
