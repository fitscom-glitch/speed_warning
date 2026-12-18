/// Key TomTom, CI truyền vào bằng --dart-define=TOMTOM_KEY=... (lấy từ GitHub secret TOMTOM_API_KEY).
/// Để trống thì app chỉ dùng OpenStreetMap.
const String kTomTomKey = String.fromEnvironment('TOMTOM_KEY');

/// Phiên bản app; số build do CI truyền vào (--dart-define=APP_BUILD=...) và cũng là versionCode của APK.
const String kAppVersion = '1.3.1';
const String kAppBuild = String.fromEnvironment('APP_BUILD', defaultValue: 'dev');
