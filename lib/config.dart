/// Key TomTom, CI truyền vào bằng --dart-define=TOMTOM_KEY=... (lấy từ GitHub secret TOMTOM_API_KEY).
/// Để trống thì app chỉ dùng OpenStreetMap.
const String kTomTomKey = String.fromEnvironment('TOMTOM_KEY');

/// Access token Mapbox, CI truyền vào bằng --dart-define=MAPBOX_KEY=... (lấy từ GitHub secret MAPBOX_API_KEY).
/// Tuỳ chọn: người dùng cũng nhập được ngay trong Cài đặt của app.
const String kMapboxKey = String.fromEnvironment('MAPBOX_KEY');

/// Phiên bản app; số build do CI truyền vào (--dart-define=APP_BUILD=...) và cũng là versionCode của APK.
const String kAppVersion = '1.4.0';
const String kAppBuild = String.fromEnvironment('APP_BUILD', defaultValue: 'dev');
