# Cảnh báo tốc độ (Flutter)

Đồng hồ tốc độ GPS thời gian thực + bản đồ Google + cảnh báo giọng nói
(vượt tốc độ, camera tốc độ / đèn đỏ, đổi giới hạn, mất GPS). Hỗ trợ xoay ngang.

## Build trên GitHub
1. Push toàn bộ thư mục này lên nhánh `main`.
2. Vào tab **Actions → Build Android APK** (tự chạy khi push, hoặc bấm *Run workflow*).
3. Tải artifact **speed-warning-apk** → giải nén → cài `app-release.apk` lên điện thoại
   (bật "Cài từ nguồn không xác định"). APK ký bằng debug key, chỉ để thử nghiệm.

## Bật bản đồ Google (cần API key)
Không có key thì app vẫn chạy đầy đủ nhưng không hiện bản đồ.
1. Vào https://console.cloud.google.com → tạo project → **APIs & Services → Library** →
   bật **Maps SDK for Android** (cần gắn tài khoản thanh toán; Google có hạn mức miễn phí hằng tháng).
2. **Credentials → Create credentials → API key**.
   - Ở mục *Application restrictions* chọn **None** (debug key trên GitHub đổi mỗi lần build nên
     không giới hạn theo SHA-1 được).
   - Ở mục *API restrictions* chọn **Restrict key → Maps SDK for Android** để key không dùng được cho API khác.
3. Trên GitHub: repo → **Settings → Secrets and variables → Actions → New repository secret**,
   tên `MAPS_API_KEY`, dán key vào.
4. Chạy lại workflow. Workflow tự chèn key vào AndroidManifest và bật bản đồ.

## Tính năng
- Tự định vị theo GPS thật ở mọi nơi (không giới hạn California); tự chọn mph (Mỹ) / km/h.
- Bản đồ Google bám theo xe, xoay theo hướng chạy, lớp giao thông, đánh dấu camera.
- Hành trình: Bắt đầu / Dừng / Tiếp tục, vẽ đường đã đi, quãng đường, thời gian, tốc độ TB và tối đa.
- Cảnh báo âm thanh: vượt tốc độ; camera báo xa (kèm khoảng cách) và báo gần; đổi giới hạn tốc độ;
  mất / có lại GPS. Tuỳ chỉnh giọng nói, âm báo, rung, âm lượng, ngôn ngữ (Việt / English).

## Dữ liệu
- Tốc độ tối đa: OpenStreetMap `maxspeed` (mph hoặc km/h tuỳ tag).
- Camera: OSM (`highway=speed_camera`, `enforcement=*`) + danh sách riêng `assets/cameras_ca.json`:
  `[{"name":"...", "lat":37.77, "lon":-122.42, "type":"speed"}]` (`type`: `speed` | `redlight`).
- Overpass API công cộng có giới hạn tần suất; bản chính thức nên tự host hoặc dùng nguồn trả phí.
- Dữ liệu OSM theo giấy phép ODbL: cần ghi nguồn "© OpenStreetMap contributors".
- Chỉ mang tính tham khảo, luôn tuân thủ biển báo thực tế.
