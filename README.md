# Cảnh báo tốc độ (Flutter)

Đồng hồ tốc độ GPS thời gian thực + bản đồ OpenStreetMap + cảnh báo giọng nói
(vượt tốc độ, camera tốc độ / đèn đỏ, đổi giới hạn, mất GPS). Hỗ trợ xoay ngang.

## Build trên GitHub
1. Push toàn bộ thư mục này lên nhánh `main`.
2. Vào tab **Actions → Build Android APK** (tự chạy khi push, hoặc bấm *Run workflow*).
3. Tải artifact **speed-warning-apk** → giải nén → cài `app-release.apk` lên điện thoại
   (bật "Cài từ nguồn không xác định"). APK ký bằng debug key, chỉ để thử nghiệm.

## Bản đồ: miễn phí, không cần API key
Dùng `flutter_map` với ô bản đồ OpenStreetMap, không cần cấu hình gì thêm.
Máy chủ ô công cộng của OSM chỉ nên dùng cho mức độ nhẹ (xem tile usage policy của OSM);
nếu phát hành rộng rãi hãy đổi `urlTemplate` trong `lib/ui/map_view.dart` sang nhà cung cấp ô riêng.

## Giới hạn tốc độ từ TomTom (tuỳ chọn, khuyến nghị)
Không có key thì app dùng OpenStreetMap; có key thì ưu tiên TomTom, lỗi hoặc hết hạn mức tự quay về OSM.
1. Đăng ký tại https://developer.tomtom.com → tạo ứng dụng, lấy API key
   (gói miễn phí, không cần thẻ: 2.500 yêu cầu không phải tile mỗi ngày).
2. Trên GitHub: repo → **Settings → Secrets and variables → Actions → New repository secret**,
   tên `TOMTOM_API_KEY`, dán key vào.
3. Chạy lại workflow. Workflow truyền key vào app bằng `--dart-define=TOMTOM_KEY=...`.

Lưu ý: key nằm trong file APK nên đừng chia sẻ APK công khai.
App tự tiết kiệm hạn mức: chỉ hỏi lại khi đã đi đủ xa, nhớ kết quả 10 phút theo từng đoạn đường,
đếm số yêu cầu mỗi ngày và dừng ở 2.400 (xem trong Cài đặt).

## Tính năng
- Tự định vị theo GPS thật ở mọi nơi; tự chọn mph (Mỹ) / km/h.
- Bản đồ bám theo xe, xoay theo hướng chạy, đánh dấu camera, vẽ đường đã đi.
- Hành trình: Bắt đầu / Dừng / Tiếp tục, quãng đường, thời gian, tốc độ trung bình và tối đa.
- Cảnh báo âm thanh: vượt tốc độ; camera báo xa (kèm khoảng cách) và báo gần; đổi giới hạn tốc độ;
  mất / có lại GPS. Tuỳ chỉnh giọng nói, âm báo, rung, âm lượng, ngôn ngữ (Việt / English).

## Dữ liệu
- Giới hạn tốc độ: TomTom Reverse Geocoding (`returnSpeedLimit`) → dự phòng OSM `maxspeed`
  (chọn đường gần nhất; đường dân cư California chưa ghi thì ước tính 25 mph, hiển thị dấu `~`).
- Camera: OSM (`highway=speed_camera`, `enforcement=*`) + danh sách riêng `assets/cameras_ca.json`:
  `[{"name":"...", "lat":37.77, "lon":-122.42, "type":"speed"}]` (`type`: `speed` | `redlight`).
- Camera San José: khi bạn ở khu vực San José, app tự tải lớp dữ liệu công khai
  `DOT.SpeedSafetyCameras` của Sở Giao thông thành phố (geo.sanjoseca.gov, ArcGIS REST), nhớ 6 giờ,
  ưu tiên hơn điểm OSM trùng. Trạng thái tải hiện trong Cài đặt → Camera tốc độ.
- Danh sách vị trí San José (33 camera tốc độ + 4 camera đèn đỏ) nằm trong `assets/cameras_sanjose_list.json`
  (theo tên đường / giao lộ). Nếu dữ liệu chính thức của thành phố không tải được, app tự đổi tên đường ra toạ độ
  bằng điểm giao nhau trong OpenStreetMap, lưu vào máy và dùng làm dự phòng.
- Overpass: nhiều máy chủ dự phòng, máy chủ lỗi tự "nghỉ" rồi thử lại, truy vấn trùng được gộp.
- Dữ liệu OSM theo giấy phép ODbL: cần ghi nguồn "© OpenStreetMap contributors".
- Chỉ mang tính tham khảo, luôn tuân thủ biển báo thực tế.
