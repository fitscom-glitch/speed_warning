# Cảnh báo tốc độ (Flutter)

Đồng hồ tốc độ GPS thời gian thực + bản đồ OpenStreetMap + cảnh báo giọng nói
(vượt tốc độ, camera tốc độ / đèn đỏ, đổi giới hạn, mất GPS). Hỗ trợ xoay ngang.

## Build trên GitHub
1. Push toàn bộ thư mục này lên nhánh `main`.
2. Vào tab **Actions → Build Android APK** (tự chạy khi push, hoặc bấm *Run workflow*).
3. Tải artifact **speed-warning-apk** → giải nén → cài `app-release.apk` lên điện thoại
   (bật "Cài từ nguồn không xác định").

### Cập nhật app mà không cần gỡ bản cũ
- Mọi bản build đều ký bằng **một khoá cố định** (`tool/release.jks` + `tool/keystore.properties`), và số phiên bản
  (`versionCode`) tự tăng theo số lần chạy workflow. Vì vậy cài bản mới **đè lên** bản cũ được, giữ nguyên cài đặt.
- **Lần đầu** sau khi chuyển sang khoá này, bạn phải gỡ bản cũ một lần (bản cũ ký bằng khoá debug khác). Từ các lần sau thì không cần.
- Workflow có bước "Kiểm tra APK được ký bằng khoá cố định": nếu APK ký sai khoá thì build báo lỗi đỏ.
- Khoá nằm trong repo nên **chỉ phù hợp app cá nhân**. Nếu repo công khai hoặc muốn giữ khoá riêng tư: tạo khoá mới
  (`keytool -genkeypair -keystore release.jks -alias speedwarning -keyalg RSA -keysize 2048 -validity 36500`),
  mã hoá `base64 -w0 release.jks`, rồi đặt 4 GitHub secret `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`,
  `KEY_PASSWORD`; workflow sẽ dùng chúng thay cho khoá trong repo (và bạn nên xoá `tool/release.jks` khỏi repo).
  **Đừng đánh mất khoá**: mất khoá là không cập nhật đè được nữa.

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
App hỏi lại giới hạn mỗi ~3 giây hoặc ~35 m (nhanh hơn khi vừa rẽ), tra cứu hơi lệch về phía trước để bù độ trễ, nhớ kết quả 30 phút theo từng đoạn đường,
đếm số yêu cầu mỗi ngày và dừng ở 2.400 (xem trong Cài đặt).

## Camera offline (có toạ độ)
- `assets/cameras_sanjose_list.json` là danh sách camera San José **có sẵn toạ độ** (33 camera tốc độ + 4 camera đèn đỏ, từ 2 file
  CSV trong `data_source/`). Danh sách nằm trong app nên **dấu camera hiện trên bản đồ ngay khi mở app, không cần mạng, không cần GPS**,
  và cảnh báo hoạt động cả khi mất mạng.
- Ưu tiên: dữ liệu chính thức online (nếu tải được) → dùng toạ độ chính thức và bổ sung tên đường từ danh sách; không tải được thì
  dùng danh sách offline. Camera chính thức, camera OSM đã tải, camera tự thêm đều được lưu trong máy để hiện offline.
- **Thêm danh sách thủ công**: Danh sách camera → "Thêm danh sách": dán link hoặc nội dung CSV (cột `Name, Type, District,
  Latitude, Longitude, Location, Notes`), mặc định **gộp** vào danh sách hiện tại (camera trùng trong 40 m được thay bằng bản mới).

## Danh sách camera
Nút camera (góc trên bên phải) mở **Danh sách camera**: toàn bộ camera đã biết, sắp theo khoảng cách, lọc theo loại; bấm một
dòng để xem trên bản đồ. Trên bản đồ, camera là các chấm cam / đỏ, bấm vào để xem tên đường và ghi chú.
- **Cập nhật danh sách**: tải lại dữ liệu chính thức San José và định vị lại các dòng chưa có toạ độ.
- **Nhập**: dán link hoặc nội dung file CSV (cột `Name, Type, District, Location, Notes` như file của thành phố;
  có thể thêm `Latitude, Longitude`). Danh sách mới thay danh sách gốc; app đổi tên đường ra toạ độ bằng OpenStreetMap
  một lần rồi lưu vào máy. Menu ⋮ → "Quay về danh sách gốc" để bỏ danh sách đã nhập.
- **Thêm camera tại vị trí hiện tại** (biểu tượng dấu +) cho camera chưa có trong danh sách.
- Gần camera: thẻ camera hiện tên đường / ghi chú và app đọc "Phía trước … có camera …, tại <đường>".

## Bảng thông tin
Dòng trên cùng của bảng thông tin (dưới bản đồ) là **tên đường đang đi** (lấy từ TomTom / OpenStreetMap cùng lúc với giới hạn tốc độ,
và lưu kèm trong máy nên hiện ngay ở đoạn đường đã đi qua). Bảng chỉ còn tốc độ, giới hạn và camera, cao vừa đủ nội dung
(tối đa 60% màn hình), phần còn lại dành cho bản đồ.

## Bản đồ, hành trình, biển giới hạn
- **Bản đồ sáng / tối**: Cài đặt → Bản đồ (Tự động theo điện thoại / Sáng / Tối), hoặc nút mặt trời / mặt trăng ngay trên bản đồ.
- **Nút camera trên bản đồ** (biểu tượng máy ảnh): thu bản đồ để thấy cả bạn và camera gần nhất, báo khoảng cách và số camera
  đang có trên bản đồ (nếu chưa có thì tự cập nhật danh sách).
- **Hành trình** không còn chiếm màn hình chính: bấm biểu tượng tuyến đường cạnh biểu tượng camera để mở bảng Bắt đầu / Dừng /
  Đặt lại; vuốt xuống hoặc bấm × để ẩn (hành trình vẫn chạy, biểu tượng sáng lên khi đang ghi).
- **Chạm vào biển giới hạn tốc độ** để hỏi lại giới hạn ngay (dùng khi báo lỗi cập nhật, hoặc muốn làm mới).
- **Điểm giới hạn đã lưu**: Cài đặt → Nguồn giới hạn tốc độ → "Điểm giới hạn đã lưu": danh sách theo khoảng cách, lọc, bấm để xem
  trên bản đồ, xoá từng điểm hoặc xoá tất cả.

## Tiết kiệm lượt gọi khi đứng yên
- Đứng yên (vd. trong bãi đậu xe) thì app **không hỏi dồn**: chỉ hỏi một lần rồi 5–10 phút mới hỏi lại; vừa bắt đầu chạy là hỏi ngay.
  Đứng yên hoặc đi rất chậm mà TomTom đã trả lời (dù không có giới hạn) thì không gọi thêm OpenStreetMap.
- Chạm biển giới hạn: bỏ chặn tạm thời của TomTom và các máy chủ Overpass rồi hỏi lại ngay; lần hỏi treo quá 15 giây tự bị thay.

## Chẩn đoán giới hạn tốc độ
Cài đặt → "Chẩn đoán giới hạn tốc độ": hiện vị trí / tốc độ, app có đang hỏi không, kết quả và thời gian lần hỏi gần nhất, kho lưu, tình trạng
TomTom (còn dùng được không, đã dùng bao nhiêu lượt, bị chặn đến mấy giờ) và từng máy chủ Overpass. Mỗi lần hỏi giới hạn tối đa 10 giây
(Overpass thử tối đa 2 máy chủ, mỗi máy 4 giây). Khi giới hạn không cập nhật, chụp màn hình này gửi đi để tìm nguyên nhân.

## Giới hạn tốc độ: hỏi trước, lưu lâu dài
- Khi chạy, app hỏi trước giới hạn ở **100, 200, 300, 400, 500 m phía trước** theo hướng xe (chỉ TomTom) và **lưu vào máy**
  (tối đa 3.000 điểm, nhớ 30 ngày). Xe tới nơi thì giới hạn mới hiện ngay, không chờ mạng.
- Chạy lại đoạn đường cũ (tuyến đi làm...) gần như không tốn thêm lượt TomTom.
- **Rẽ sang hướng khác** (>20°): lập lại kế hoạch hỏi trước từ chỗ vừa rẽ, hỏi điểm gần trước; nếu chưa có dữ liệu cho
  đường mới thì hỏi mạng ngay tại vị trí hiện tại.
- Số điểm đã lưu hiện trong Cài đặt, mục "Nguồn giới hạn tốc độ".

## Thông báo camera mới
Mỗi lần tải dữ liệu chính thức của San José (tối đa 6 giờ một lần, hoặc bấm "Cập nhật danh sách"), app so với các camera
đã từng thấy. Có camera mới thì hiện thanh thông báo (có nút "Xem"), đọc bằng giọng nói, và gắn nhãn **MỚI** trong
Danh sách camera trong 14 ngày. Lần tải đầu tiên chỉ ghi nhớ, không báo.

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
