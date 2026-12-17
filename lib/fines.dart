/// Mức phạt camera tốc độ theo luật California AB 645 (chương trình thí điểm, áp dụng ở San José).
/// Phạt dân sự gửi cho chủ xe, không trừ điểm bằng lái:
///  - dưới 11 mph so với giới hạn: không ghi nhận
///  - 11–15 mph: $50 (lần vi phạm đầu tiên chỉ cảnh báo)
///  - 16–25 mph: $100
///  - từ 26 mph: $200
///  - tốc độ từ 100 mph: $500
/// Trong 60 ngày đầu sau khi camera cuối cùng hoạt động, chỉ gửi thư cảnh báo.
class Ab645 {
  static const int triggerMph = 11;

  /// [overMph]: số mph vượt giới hạn; [speedMph]: tốc độ thực tế. Trả về null nếu không bị ghi nhận.
  static int? fineUsd(double overMph, double speedMph) {
    if (speedMph >= 100) return 500;
    final o = overMph.round();
    if (o < triggerMph) return null;
    if (o < 16) return 50;
    if (o < 26) return 100;
    return 200;
  }
}
