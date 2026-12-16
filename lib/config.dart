/// Key TomTom, CI truyền vào bằng --dart-define=TOMTOM_KEY=... (lấy từ GitHub secret TOMTOM_API_KEY).
/// Để trống thì app chỉ dùng OpenStreetMap.
const String kTomTomKey = String.fromEnvironment('TOMTOM_KEY');
