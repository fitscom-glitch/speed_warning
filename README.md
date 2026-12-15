# Cảnh báo tốc độ (Flutter) — tập trung California

## Build trên GitHub
1. Tạo repo mới, push toàn bộ thư mục này lên nhánh `main`.
2. Vào tab **Actions → Build Android APK** (tự chạy khi push, hoặc bấm *Run workflow*).
3. Tải artifact **speed-warning-apk** → giải nén → cài `app-release.apk` lên điện thoại
   (bật "Cài từ nguồn không xác định"). APK ký bằng debug key, chỉ để thử nghiệm.

## Dữ liệu
- Tốc độ tối đa: OpenStreetMap `maxspeed` (đơn vị mph, làm tròn bội số 5 nếu OSM ghi km/h).
- Camera: OSM (`highway=speed_camera`, `enforcement=*`) + danh sách riêng `assets/cameras_ca.json`:
  `[{"name":"...", "lat":37.77, "lon":-122.42, "type":"speed"}]` (`type`: `speed` | `redlight`).
- Overpass API công cộng có giới hạn tần suất; bản chính thức nên tự host hoặc dùng nguồn trả phí.
- Dữ liệu OSM theo giấy phép ODbL: cần ghi nguồn "© OpenStreetMap contributors".
