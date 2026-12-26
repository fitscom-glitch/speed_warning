import 'dart:io' show exit;

/// Cho các màn hình khác gọi "thoát hẳn app" (HomePage đăng ký hàm dọn dẹp + tắt tiến trình).
class AppExit {
  static Future<void> Function()? handler;

  static Future<void> quit() async {
    final h = handler;
    if (h != null) {
      await h();
    } else {
      exit(0);
    }
  }
}
