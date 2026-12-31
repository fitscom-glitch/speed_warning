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

## Camera California / San José: danh sách, tìm kiếm, nhập từ file
- **San José** (*Danh sách camera*): có ô tìm kiếm; *Thêm danh sách* nhận file CSV chọn từ máy, link hoặc nội dung dán vào.
- **California** (*Danh sách camera California*): hiện tên đường, đoạn đường, khu vực, thành phố, giới hạn, trạng thái; tìm kiếm, lọc theo loại / thành phố,
  sắp xếp **Gần nhất / Thành phố / Tên đường** (theo thành phố thì có tiêu đề từng thành phố kèm số camera).
  Nhập CSV từ file trên máy, link hoặc dán nội dung. Cột nhận được: Latitude, Longitude (bắt buộc), City, Street, Segment_or_Location (hoặc Location),
  Neighborhood_or_District, Speed_Limit, Status, Name, Type. Camera có Status *Under Construction* (đang thi công, dự kiến, đã gỡ) vẫn xem được trong danh sách
  nhưng **không dùng để cảnh báo**. Camera tải từ OpenStreetMap không có thông tin thành phố nên nằm ở nhóm *Chưa rõ thành phố*.

## Sao lưu & khôi phục toàn bộ dữ liệu
Cài đặt → *Sao lưu & khôi phục*. **Xuất** tạo một file `.zip` gồm cài đặt, API key (tuỳ chọn), camera tự thêm, danh sách San José, camera California, kho giới hạn tốc độ,
bộ đếm lượt dùng API và (tuỳ chọn) gói offline. **Nhập** chọn lại file đó: app cất vào hàng chờ rồi thoát; lần mở app kế tiếp dữ liệu được thay bằng nội dung file
(áp dụng trước khi app đọc dữ liệu nên không bị ghi đè). File sao lưu có chứa API key nếu bạn chọn kèm, đừng chia sẻ cho người khác.

## Màn hình AOD
Nút hình trăng trên thanh trên cùng (hoặc Cài đặt → Hiển thị & bản đồ → *Màn hình AOD*): màn đen, chỉ hiện giờ, tốc độ, giới hạn, camera phía trước và tên đường bằng màu tối;
nội dung dịch chuyển vài điểm ảnh mỗi 20 giây để tránh burn-in; chạm để thoát. Có thể đặt *tự vào AOD sau 1 / 3 / 5 / 10 phút không chạm màn hình* (chỉ khi đang ở trang chính).
**Chế độ HUD (phản chiếu lên kính lái):** đặt điện thoại nằm trên taplô, màn hình hướng lên, rồi bật *Chế độ HUD* (chữ sáng hết cỡ, chỉ tốc độ / giới hạn / camera)
và *Lật ngang* hoặc *Lật dọc* cho ảnh phản chiếu đọc đúng chiều: đỉnh màn hình quay về phía kính lái thì cần **lật dọc**; đỉnh màn hình quay về phía người lái hoặc dùng màn hình ngang thì cần **lật ngang**
(suy ra từ hình học phản xạ, hãy thử thực tế). Trong AOD nhấn giữ màn hình để đổi nhanh: bình thường → ngang → dọc → cả hai.
Giọng nói cảnh báo và GPS chạy như bình thường; màn hình vẫn được giữ sáng như khi dùng app (độ sáng do bạn chỉnh trong Android, app không đổi độ sáng).

## Chống đọc nhầm giới hạn ở đường song song / giao lộ
- Khi nguồn chính (TomTom / Mapbox) định vị đúng đường nhưng không có giới hạn, và nguồn dự phòng (gói offline, OpenStreetMap) lại khớp vào một đường **khác tên**, giới hạn đó bị loại
  (không hiển thị, không lưu vào kho). So tên đường bỏ qua cách viết tắt (Rd / Road, N / North, 1st / First, Hwy 17 / CA-17...) và chỉ coi là khác khi hai tên không chung từ nào.
- Gói offline ưu tiên đường cùng tên với đường đang hiển thị khi chọn đường gần nhất.
- Giới hạn quay lại đúng giá trị vừa bỏ trong 25 giây phải ổn định ≥ 3 lần đọc và ≥ 3 giây mới đổi; thông báo bằng giọng "Giới hạn mới" trễ 3 giây (đổi thoáng qua thì không báo) và cách nhau ≥ 15 giây.
- Lần chạy đầu sau khi cập nhật, các điểm giới hạn nguồn OpenStreetMap đã lưu trong kho bị xoá một lần (chúng có thể mang giới hạn của đường khác) rồi được hỏi lại.

## Thoát app
- Nút **Home** hoặc chuyển sang app khác: app vẫn chạy nền (GPS, cảnh báo, cửa sổ nổi) để dùng song song với Google Maps.
- **Back / vuốt thoát** ở trang chính: hiện hộp thoại *Thoát ứng dụng?*. Chọn **Thoát** thì đóng cửa sổ nổi, dừng GPS + dịch vụ nền + giọng đọc, nhả khoá màn hình và tắt hẳn tiến trình; chọn **Ở lại** để tiếp tục.

## Cửa sổ nổi (dùng song song với Google Maps)
Khi bạn chuyển sang app khác (Google Maps, màn hình launcher...), app hiện một cửa sổ nhỏ nổi phía trên: tốc độ, biển giới hạn và camera phía trước.
GPS, giọng đọc và cảnh báo vẫn chạy ở app chính nên cảnh báo bằng giọng nói không đổi.
1. **Cài đặt → Hiển thị & bản đồ → Cửa sổ nổi**: bật công tắc, rồi cấp quyền **Hiển thị trên ứng dụng khác** cho app (màn hình hệ thống tự mở).
2. Mở app một lần cho cửa sổ nổi khởi động, sau đó bấm Home hoặc mở Google Maps: cửa sổ hiện ở góc phải trên. Kéo để đổi chỗ, kéo xuống ô ✕ ở đáy màn hình để tắt.
3. Chỉnh kích thước bằng **thanh trượt** trong Cài đặt (cửa sổ được tạo lại khi thả tay); app nhớ kích thước. Cửa sổ có kích thước cố định, hàng dưới luôn hiện camera phía trước (nếu có) hoặc tên đường. Vừa bật công tắc hoặc đổi kích thước thì cửa sổ hiện thử 6 giây ngay trong app (với số liệu đang chạy) rồi tự ẩn; từ đó chỉ hiện khi bạn ra khỏi app. *Đặt lại kích thước mặc định* trong cùng mục.
Kỹ thuật: dùng plugin `flutter_overlay_window` (quyền `SYSTEM_ALERT_WINDOW`, dịch vụ nền `specialUse`; `tool/patch_android.py` tự thêm vào AndroidManifest).
Dịch vụ được bật sẵn khi app đang hiện (cửa sổ ẩn) vì Android 12+ không cho bật dịch vụ nền từ lúc app đã ra nền. Cửa sổ nổi chạy trong bộ máy Flutter thứ hai nên tốn thêm RAM.
Chưa có: chạm vào cửa sổ để mở lại app (mở bằng launcher / đa nhiệm).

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

## Giới hạn tốc độ từ Mapbox (tuỳ chọn)
App gọi **Mapbox Map Matching API** (`mapbox/driving`, `annotations=maxspeed`): gửi vị trí hiện tại và một điểm cách ~30 m về phía trước,
đọc `maxspeed` của điểm đã khớp vào đường. Mapbox thường trả km/h kể cả ở Mỹ, nên ở Mỹ app đổi lại mph (làm tròn bội số 5).
1. Đăng ký tại https://account.mapbox.com → **Tokens** → lấy access token công khai (`pk.…`).
2. Cách 1 (khuyến nghị): mở app → **Cài đặt → Nguồn giới hạn tốc độ → Key Mapbox**, dán token, bấm **Lưu & kiểm tra**.
   Cách 2: GitHub secret `MAPBOX_API_KEY` (workflow truyền vào bằng `--dart-define=MAPBOX_KEY=...`); key nhập trong app được ưu tiên hơn.
3. Chọn **Nguồn hỏi trước** (TomTom hoặc Mapbox). Nguồn được chọn hỏi trước, lỗi / hết hạn mức / không có dữ liệu thì dùng nguồn còn lại,
   cuối cùng là OpenStreetMap.
4. Chọn **Hạn mức Mapbox mỗi tháng** đúng với gói của bạn (tài khoản chưa gắn thẻ: 10.000 yêu cầu Map Matching/tháng). App tự đếm theo tháng,
   giãn nhịp hỏi theo ngân sách còn lại mỗi ngày và dừng ở 95%. Giới hạn tốc độ của Mapbox còn là BETA và Map Matching bị giới hạn 300 yêu cầu/phút.

Lưu ý điều khoản: tài liệu Map Matching của Mapbox yêu cầu kết quả phải hiển thị trên bản đồ Mapbox (thư viện / SDK của Mapbox), trong khi
app này hiển thị bản đồ OpenStreetMap. Hãy tự kiểm tra điều khoản Mapbox cho mục đích dùng của bạn.

## Giới hạn tốc độ offline (gói dữ liệu trong máy)
Khi mất mạng app vẫn đọc giới hạn tốc độ từ **gói offline** do bạn tải trước (dữ liệu đường OpenStreetMap, chia ô ~2,8 × 2,2 km, nén gzip trong thư mục riêng của app).
- **Tải gói:** Cài đặt → *Dữ liệu offline* → *Tải quanh vị trí hiện tại* (bán kính 10 / 20 / 30 km) hoặc *Tải San José*. Nên dùng Wi-Fi. Có thể *Dừng* và tải tiếp
  (ô đã tải được giữ). Mỗi ô được lấy bằng một truy vấn Overpass, cách nhau ~1 giây để nhẹ tay với máy chủ công cộng. Dung lượng thực tế hiện ngay trong Cài đặt sau khi tải.
- **Tra cứu:** tìm đoạn đường gần nhất (trong 35 m) có xét hướng chạy và đường một chiều, đọc `maxspeed` (hoặc `:forward` / `:backward`) theo chiều đang chạy.
  Đường dân cư California chưa ghi giới hạn được ước tính 25 mph (đánh dấu ước tính); đoạn không có dữ liệu thì không hiện giới hạn.
- **Khi nào dùng:** (1) mất mạng: sau lỗi mạng đầu tiên app chuyển sang gói trong 25 giây rồi thử lại mạng, đọc 1 lần/giây nên đổi biển gần như tức thì;
  (2) nguồn TomTom / Mapbox không có dữ liệu cho đoạn đó: dùng gói thay vì gọi Overpass; (3) tuỳ chọn *Ưu tiên dữ liệu offline*: trong vùng đã tải, đoạn nào OSM có ghi giới hạn
  thì dùng luôn, không tốn lượt TomTom / Mapbox.
- Kết quả từ gói offline không ghi vào kho điểm đã lưu (nguồn hiển thị là *Offline*). Màn *Chẩn đoán* cho biết gói có phủ vị trí hiện tại không và giá trị gói đọc được.
- Gói là ảnh chụp OSM tại thời điểm tải; muốn cập nhật thì xoá rồi tải lại.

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
- Giới hạn tốc độ: TomTom Reverse Geocoding (`returnSpeedLimit`) và / hoặc Mapbox Map Matching (`maxspeed`) → dự phòng OSM `maxspeed`
  (chọn đường gần nhất; đường dân cư California chưa ghi thì ước tính 25 mph, hiển thị dấu `~`).
- Camera: OSM (`highway=speed_camera`, `enforcement=*`) + danh sách riêng `assets/cameras_ca.json`:
  `[{"name":"...", "lat":37.77, "lon":-122.42, "type":"speed"}]` (`type`: `speed` | `redlight`).
- Camera California offline: Cài đặt → Camera tốc độ → *Camera California (offline)* → *Tải camera California* tải toàn bộ camera OSM
  (`highway=speed_camera`, `enforcement=maxspeed|average_speed|traffic_signals`) trong bang về máy (file `ca_cameras.json` trong thư mục riêng của app),
  dùng khi mất mạng. Tách riêng với danh sách San José; trùng vị trí (< 40 m) thì San José được ưu tiên.
  Xem từng vị trí: *Danh sách camera California* (cũng mở được từ menu ⋮ của *Danh sách camera*): tìm theo tên đường / toạ độ, lọc Tốc độ / Đèn đỏ,
  sắp theo khoảng cách, bấm một dòng để xem trên bản đồ. Nhập thêm: menu ⋮ → *Thêm danh sách (CSV / link)* (CSV cần cột Latitude, Longitude; tuỳ chọn Name, Type, Location;
  hoặc JSON `[{"name":"…","lat":37.3,"lon":-121.9,"type":"speed"}]`). Danh sách đã nhập lưu riêng (`ca_cameras_user.json`), không bị xoá khi cập nhật từ OSM.
- Camera San José: khi bạn ở khu vực San José, app tự tải lớp dữ liệu công khai
  `DOT.SpeedSafetyCameras` của Sở Giao thông thành phố (geo.sanjoseca.gov, ArcGIS REST), nhớ 6 giờ,
  ưu tiên hơn điểm OSM trùng. Trạng thái tải hiện trong Cài đặt → Camera tốc độ.
- Danh sách vị trí San José (33 camera tốc độ + 4 camera đèn đỏ) nằm trong `assets/cameras_sanjose_list.json`
  (theo tên đường / giao lộ). Nếu dữ liệu chính thức của thành phố không tải được, app tự đổi tên đường ra toạ độ
  bằng điểm giao nhau trong OpenStreetMap, lưu vào máy và dùng làm dự phòng.
- Overpass: nhiều máy chủ dự phòng, máy chủ lỗi tự "nghỉ" rồi thử lại, truy vấn trùng được gộp.
- Dữ liệu OSM theo giấy phép ODbL: cần ghi nguồn "© OpenStreetMap contributors".
- Chỉ mang tính tham khảo, luôn tuân thủ biển báo thực tế.
