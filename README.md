# Magisk Module: Family Link Lock Cleanup (v1.3.0)

Đây là một Magisk Module hoàn chỉnh dành cho các thiết bị Android đã root (đặc biệt tương thích tốt với MIUI/HyperOS), giúp phụ huynh giám sát & khóa chặt các kẽ hở quanh Google Family Link:
- Chặn trẻ lách luật bằng cửa sổ nổi / bong bóng chat (`SYSTEM_ALERT_WINDOW`) và chạy ngầm / widget (`Bg Block`).
- **Tường lửa Internet cấp Root (Root Internet Firewall)** theo lịch giờ (`iptables` + `ip6tables`).
- **Family Link Policy Monitor & Cảnh báo Gmail**: Tự động đọc database gốc `kids_supervision` mỗi 60 giây, phát hiện mọi thay đổi giới hạn thời gian (gỡ giới hạn, đổi phút, thêm *Luôn cho phép*, đổi tổng giờ/ngày), lưu lịch sử **Cũ → Mới** và gửi email cảnh báo Tiếng Việt tức thì qua Google Apps Script Webhook.

---

## Tính năng nổi bật

- **Khởi động tự động & Nút Action trên Magisk**:
  - Tự khởi động ngầm sau khi thiết bị boot hoàn tất dưới quyền root.
  - Hỗ trợ nút **Action** (`action.sh`) ngay trong ứng dụng Magisk để bật web server (nếu chưa chạy) và mở thẳng trang quản trị `http://127.0.0.1:8080/`.
- **Trang quản trị Web UI bảo mật (Port `8080`)**:
  - Giao diện **Modern SaaS Admin Dashboard** tối giản, chạy **100% offline** (không phụ thuộc CDN/font ngoài), hỗ trợ **chủ đề Sáng / Tối**, 4 thẻ KPI phân màu trực quan và bố cục 2 cột (40/60 trên PC, 1 cột trên điện thoại).
  - Chạy `busybox httpd` tại cổng `8080`, truy cập trực tiếp trên máy con (`http://127.0.0.1:8080`) hoặc từ máy tính/điện thoại khác cùng Wi-Fi (`http://<IP-WiFi-máy-con>:8080`).
  - Mật khẩu truy cập: **`meocon0301`** (tự khóa sau 30 giây không thao tác).
  - Thông báo Toast tiếng Việt trực quan cho mọi thao tác.
- **Ép thời gian tắt màn hình (`Screen Timeout Enforcer`)**:
  - Mặc định ép `screen_off_timeout` về **2 phút** (`120000` ms) và tắt `stay_on_while_plugged_in` để chống trẻ chỉnh màn hình *"Không bao giờ tắt"* trong Cài đặt Xiaomi.
  - Có thể đổi nhanh trên Web UI giữa `1p / 2p / 5p / 15p / 30p / Không ép` (lưu tại `/data/adb/familylock_screen_timeout`).
- **📊 Family Link Policy Monitor & Cảnh báo Gmail (`fl_monitor.sh` + `fl_reader.dex`)**:
  - Đọc trực tiếp database `/data/data/com.google.android.gms/databases/kids_supervision` (hỗ trợ WAL mode) bằng `fl_reader.dex` (~6.6 KB chạy trên `app_process` gốc của Android, không cần cài thêm `sqlite3`).
  - **Lấy tên ứng dụng động 100%** từ `PackageManager` trên máy con (ví dụ: *Zalo*, *PLAY TOGETHER VNG*, *ibisPaint X*, *Thư viện*...).
  - Chỉ đọc DB khi file thực sự thay đổi (`stat` check mỗi 60 giây — gần như 0% CPU/pin).
  - Phát hiện và ghi log lịch sử **Cũ → Mới** cho:
    - `🔴 Gỡ giới hạn` / `🔴 Thêm Luôn cho phép`
    - `🟡 Đổi giới hạn` / `🟡 Đổi tổng giờ/ngày`
    - `🟢 Thêm giới hạn` / `🟢 Bỏ Luôn cho phép`
  - Tự động gửi email HTML bảng 3 cột (**Ứng dụng / Mục | Cũ | Mới**) Tiếng Việt có dấu về Gmail thông qua Google Apps Script Webhook (không lưu mật khẩu Gmail trên máy con).
  - Trên Web UI có 4 tab: **⏱️ Giới hạn** (kèm số phút Family Link báo, số phút **Local thực tế**, cảnh báo lệch/lách nền & công tắc **🔒 Khóa theo Local**), **📱 Local Log** (sáng màn hình Local, bảng đối chiếu tất cả app & nhật ký phiên dùng theo giờ), **📜 Cũ → Mới** (timeline lịch sử thay đổi), và **📧 Gmail** (cấu hình Webhook URL + nút **📧 Gửi mail test**).
- **📊 Local Usage Tracker & Đối chiếu Bypass (`local_tracker.sh`)**:
  - Tận dụng vòng lặp 5 giây trong `service.sh` để ghi nhận chính xác thời gian mở app trên màn hình (`FG`) và thời gian phát nhạc nền (`MEDIA`), flush xuống file theo ngày mỗi 60 giây.
  - Đối chiếu trực tiếp 3 mốc: **Local Thực Tế** ↔ **Family Link Đếm** ↔ **Giới Hạn Setup** để phát hiện ngay các kiểu lách giờ (chạy nền/widget, cửa sổ nổi, Dual App...), kèm tùy chọn tự `force-stop` khi vượt mốc Local.
- **🛡️ Root Internet Firewall (`iptables` + `ip6tables`)**:
  - 3 chế độ điều khiển ngay trên Web UI: **Unlock** (Mở mạng), **Auto Schedule** (Tự khóa theo khung giờ `From` → `To`, hỗ trợ qua đêm như `22:00` → `06:00`), và **Lock Now** (Khóa cứng ngay lập tức).
  - Khi khóa: chặn toàn bộ kết nối mạng (Wi-Fi, 4G/5G, IPv4, IPv6 và phát Wi-Fi Hotspot) của các ứng dụng (`UID >= 10000`), **chỉ cho phép**:
    - `localhost` (`lo`) để truy cập Web UI.
    - Hệ thống lõi (`UID 0–9999`).
    - **Family Link & Google Services** (`familylinkhelper`, `gms`, `gsf`, `captiveportallogin`, `wellbeing`, `vending`, `ext.services`, `configupdater`) để phụ huynh vẫn gửi lệnh khóa/mở khóa từ xa bình thường.
    - Các ứng dụng được gạt công tắc **Net** cho phép riêng.
- **Quản lý ứng dụng toàn diện (Bg Block, Net & Overlay)**:
  - Tự động quét tất cả ứng dụng bên thứ 3, hỗ trợ công tắc **Bg Block** (chặn chạy ngầm/widget), **Net** (cho phép Internet khi khóa mạng) và **Overlay** (chặn/cho phép vẽ đè cửa sổ nổi).
  - Gõ `overlay` hoặc `bg` vào ô tìm kiếm để lọc nhanh.
- **Giám sát thời gian thực (Real-time Enforcer)**:
  - Vòng lặp ngầm mỗi **5 giây** tự động đồng bộ Firewall theo lịch, thu hồi quyền vẽ đè (`ignore`), chặn phát nhạc/media chạy ngầm khi Family Link khóa máy, và quét thay đổi DB Family Link mỗi **60 giây**.
- **Gỡ cài đặt sạch sẽ**: Khi gỡ module qua Magisk, `uninstall.sh` tự động gỡ bỏ các rule `FL_NET_LOCK` / `FL_NET_LOCK_FWD`, khôi phục AppOps về mặc định và dọn dẹp cấu hình.

---

## Cấu trúc thư mục

```text
checkfamilylink/
├── module.prop            # Thông tin module (v1.3.0) & hướng dẫn nhanh vào Web UI
├── action.sh              # Nút Action trên Magisk: mở thẳng Web UI http://127.0.0.1:8080/
├── net_firewall.sh        # Tường lửa iptables/ip6tables & kiểm tra lịch khóa mạng
├── local_tracker.sh       # Bộ đếm thời gian dùng app thực tế (FG + Media/BG) & log phiên
├── fl_monitor.sh          # Giám sát DB kids_supervision, tính diff Cũ->Mới & gửi Gmail Webhook
├── fl_reader.dex          # Trình đọc SQLite + PackageManager label siêu nhẹ (~6.6 KB)
├── google_apps_script.gs  # Mã nguồn Google Apps Script Webhook gửi email HTML Tiếng Việt
├── service.sh             # Khởi động Web Server và vòng lặp enforcer (5s Overlay/Firewall, 60s Monitor)
├── post-fs-data.sh        # Hook chạy sớm lúc boot (ghi log kiểm tra hệ thống)
├── uninstall.sh           # Gỡ rule tường lửa, khôi phục AppOps và dọn dẹp cấu hình khi gỡ module
├── cleanup.sh             # Script stub tương thích ngược
├── unlock.sh              # Script stub tương thích ngược
├── src/
│   └── FlReader.java      # Source Java biên dịch ra fl_reader.dex
├── webroot/
│   ├── index.html         # Giao diện Web UI Dark Mode (Firewall + Family Link Monitor + App Controls)
│   └── cgi-bin/
│       └── api.sh         # CGI API (app list, Overlay/Net/Bg toggles, Firewall, FL Monitor & Webhook)
├── checkfamilylink.zip    # File ZIP đóng gói sẵn để flash trực tiếp qua Magisk
└── README.md              # Tài liệu hướng dẫn sử dụng tiếng Việt này
```

---

## Hướng dẫn truy cập Web UI & Cấu hình Gmail Webhook

### 1. Truy cập Web UI (Port `8080`)
- **Trên máy con**: Mở **Magisk → Mô-đun → bấm nút Action**, hoặc mở trình duyệt vào `http://127.0.0.1:8080`.
- **Từ điện thoại phụ huynh / PC (cùng Wi-Fi)**: Mở `http://<IP-WiFi-máy-con>:8080` (nên đặt IP tĩnh DHCP Reservation trên Router cho máy con để dùng cố định 1 link).
- Nhập mật khẩu: **`meocon0301`**.

### 2. Cấu hình Google Apps Script (Cảnh báo Gmail)
1. Mở https://script.google.com bằng tài khoản Gmail nhận cảnh báo → **Dự án mới**.
2. Dán toàn bộ nội dung file `google_apps_script.gs` vào trình soạn thảo → **Lưu**.
3. Chọn **Triển khai (Deploy) → Tùy chọn triển khai mới → Ứng dụng web (Web app)**:
   - *Thực thi dưới tên*: **Tôi (Me)**
   - *Ai có quyền truy cập*: **Bất kỳ ai (Anyone)**
4. Copy URL `https://script.google.com/macros/s/.../exec` → dán vào tab **📧 Gmail** trên Web UI → bấm **💾 Lưu cấu hình** → bấm **📧 Gửi mail test**.
   *(Khi cập nhật code Apps Script sau này, vào **Quản lý các tùy chọn triển khai → Chỉnh sửa → chọn Phiên bản mới → Triển khai** để giữ nguyên URL cũ.)*

*Các file dữ liệu bền vững lưu tại `/data/adb/`:*
- *Overlay Whitelist*: `/data/adb/familylock_whitelist.txt`
- *Internet Whitelist*: `/data/adb/familylock_net_whitelist.txt`
- *Background Block List*: `/data/adb/familylock_bg_block.txt`
- *Lịch Firewall*: `/data/adb/familylock_net.conf`
- *Cấu hình Gmail Webhook*: `/data/adb/familylock_webhook.conf`
- *Snapshot & Lịch sử Family Link*: `/data/adb/familylock_policy_current.txt`, `/data/adb/familylock_policy_prev.txt`, `/data/adb/familylock_policy_history.log`, `/data/adb/familylock_app_labels.txt`
- *Log sử dụng Local & phiên trong ngày*: `/data/adb/familylock_local_usage.txt`, `/data/adb/familylock_local_sessions.log`
- *Cờ tự khóa theo mốc Local (`0`/`1`)*: `/data/adb/familylock_local_enforce`
- *Thời gian tắt màn hình ép buộc (ms)*: `/data/adb/familylock_screen_timeout`
- *Tailscale ngầm (tùy chọn, không đóng gói vào ZIP)*: `/data/adb/tailscale/` (`tailscaled`, `tailscale`, `authkey`, `tailscaled.state`)

### 3. Quản trị khi đã gỡ APK Magisk Manager & Truy cập từ xa (Tailscale)
- Sau khi xác nhận module chạy ổn định, có thể gỡ riêng APK `com.topjohnwu.magisk` (`adb uninstall com.topjohnwu.magisk`, **không** dùng Complete Uninstall) — `magiskd` và module vẫn tự chạy sau mỗi lần reboot.
- Cài lại APK Magisk Manager từ PC khi cần quản trị: `adb install Magisk-Manager-backup.apk`
- Cập nhật module thẳng qua ADB: `adb push checkfamilylink.zip /data/local/tmp/` rồi `adb shell "su -c 'magisk --install-module /data/local/tmp/checkfamilylink.zip'"` và reboot.
- **Truy cập Web UI từ xa qua Tailscale (`userspace-networking`):**
  - Đặt 2 binary Linux `arm64` (`tailscaled`, `tailscale`) và file `/data/adb/tailscale/authkey` (chứa key `tskey-auth-...`) trên máy con; `service.sh` sẽ tự khởi chạy ngầm lúc boot (không tạo icon app, không đụng định tuyến/DNS của máy, vẫn thông khi Firewall khóa).
  - Bật **Disable key expiry** trên `login.tailscale.com/admin/machines` và truy cập Web UI qua `http://<IP-Tailscale>:8080`.

---

## Hướng dẫn cài đặt / cập nhật

### Cài đặt qua Magisk
1. Copy file `checkfamilylink.zip` vào điện thoại.
2. Mở **Magisk** (hoặc KernelSU/APatch) → **Mô-đun** → **Cài đặt từ bộ nhớ** → chọn `checkfamilylink.zip`.
3. Khởi động lại (**Reboot**) thiết bị.

### Cập nhật nhanh qua ADB (không cần flash lại)
```bash
adb push webroot/index.html /data/local/tmp/index.html
adb push webroot/cgi-bin/api.sh /data/local/tmp/api.sh
adb shell "su -c 'cp -f /data/local/tmp/index.html /data/adb/modules/familylink-cleanup/webroot/index.html && cp -f /data/local/tmp/api.sh /data/adb/modules/familylink-cleanup/webroot/cgi-bin/api.sh && chmod 755 /data/adb/modules/familylink-cleanup/webroot/cgi-bin/api.sh'"
```
