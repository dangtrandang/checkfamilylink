# Magisk Module: Family Link Lock Cleanup (v1.2.0)

Đây là một Magisk Module hoàn chỉnh dành cho các thiết bị Android đã root (đặc biệt tương thích tốt với MIUI/HyperOS), nhằm ngăn chặn trẻ lách luật của Google Family Link bằng cửa sổ nổi/bong bóng chat (overlay) và bổ sung **Tường lửa Internet cấp Root (Root Internet Firewall)** theo lịch giờ.

---

## Tính năng nổi bật

- **Khởi động tự động & Nút Action trên Magisk**:
  - Tự khởi động ngầm sau khi thiết bị boot hoàn tất dưới quyền root.
  - Hỗ trợ nút **Action** (`action.sh`) ngay trong ứng dụng Magisk để bật web server (nếu chưa chạy) và mở thẳng trang quản trị `http://127.0.0.1:8080/`.
- **Trang quản trị Web UI bảo mật**: Chạy `busybox httpd` tại cổng `8080`.
  - Yêu cầu mật khẩu truy cập: **`meocon0301`** (tự khóa sau 30 giây không thao tác).
  - Thông báo Toast tiếng Việt trực quan mỗi khi bật/tắt quyền mạng, quyền vẽ đè hoặc chế độ tường lửa.
- **Root Internet Firewall (`iptables` + `ip6tables`)**:
  - 3 chế độ điều khiển ngay trên Web UI: **Unlock** (Mở mạng), **Auto Schedule** (Tự khóa theo khung giờ `From` → `To`, hỗ trợ qua đêm như `22:00` → `06:00`), và **Lock Now** (Khóa cứng ngay lập tức).
  - Khi khóa: chặn toàn bộ kết nối mạng (Wi-Fi, 4G/5G, IPv4, IPv6 và phát Wi-Fi Hotspot) của các ứng dụng (`UID >= 10000`), **chỉ cho phép**:
    - `localhost` (`lo`) để truy cập Web UI.
    - Hệ thống lõi (`UID 0–9999`).
    - **Family Link & Google Services** (`familylinkhelper`, `gms`, `gsf`, `captiveportallogin`, `wellbeing`, `vending`, `ext.services`, `configupdater`) để phụ huynh vẫn gửi lệnh khóa/mở khóa từ xa bình thường.
    - Các ứng dụng được gạt công tắc **Net** cho phép riêng (lưu tại `/data/adb/familylock_net_whitelist.txt`).
- **Quản lý toàn bộ ứng dụng (Net & Overlay)**:
  - Tự động quét **tất cả ứng dụng bên thứ 3**, gắn nhãn **`🪟 Overlay`** + trạng thái `🟢 Active` / `🔴 Blocked` cho những app có yêu cầu quyền vẽ đè (`SYSTEM_ALERT_WINDOW`).
  - Mỗi app có công tắc **Net** (cho phép Internet khi Firewall đang khóa) và công tắc **Overlay** (nếu app có quyền vẽ đè). Gõ `overlay` vào ô tìm kiếm để lọc nhanh các app có Overlay.
- **Giám sát thời gian thực (Real-time Enforcer)**:
  - Vòng lặp ngầm mỗi **5 giây** tự động đồng bộ trạng thái Firewall theo lịch, thu hồi quyền vẽ đè (`ignore`) và `force-stop` các app không nằm trong whitelist nếu trẻ tự ý bật lại.
- **Gỡ cài đặt sạch sẽ**: Khi gỡ module qua Magisk, `uninstall.sh` tự động gỡ bỏ các rule `FL_NET_LOCK` / `FL_NET_LOCK_FWD`, khôi phục AppOps về mặc định và xóa toàn bộ file cấu hình tạm.

---

## Cấu trúc thư mục

```text
checkfamilylink/
├── module.prop         # Thông tin module (v1.2.0)
├── action.sh           # Nút Action trên Magisk: mở thẳng Web UI http://127.0.0.1:8080/
├── net_firewall.sh     # Tường lửa iptables/ip6tables & kiểm tra lịch khóa mạng
├── service.sh          # Khởi động Web Server và vòng lặp enforcer 5s (Overlay + Firewall)
├── post-fs-data.sh     # Hook chạy sớm lúc boot (ghi log kiểm tra hệ thống)
├── uninstall.sh        # Gỡ rule tường lửa, khôi phục AppOps và dọn dẹp cấu hình khi gỡ module
├── cleanup.sh          # Script stub tương thích ngược
├── unlock.sh           # Script stub tương thích ngược
├── webroot/
│   ├── index.html      # Giao diện Web UI Dark Mode (Firewall + danh sách app Net/Overlay)
│   └── cgi-bin/
│       └── api.sh      # CGI API (quét app, bật/tắt Overlay, Net Whitelist, Firewall Schedule)
└── README.md           # Tài liệu hướng dẫn sử dụng tiếng Việt này
```

---

## Hướng dẫn sử dụng Giao diện quản trị (Web UI)

Để cho phép hoặc cấm một ứng dụng (ví dụ: Zalo) sử dụng bong bóng chat / cửa sổ nổi:

1. **Truy cập trang quản trị**:
   Mở trình duyệt Chrome trên điện thoại của trẻ và truy cập địa chỉ: `http://localhost:8080`
2. **Xác thực mật khẩu**:
   Nhập mật khẩu truy cập: **`meocon0301`**
3. **Quản lý ứng dụng**:
   - Web UI sẽ hiển thị danh sách các app yêu cầu quyền vẽ đè.
   - Gạt công tắc sang **Bật** (xanh) để đưa app đó vào Whitelist (Cho phép app sử dụng bong bóng chat/cửa sổ nổi bình thường).
   - Gạt công tắc sang **Tắt** (xám) để cấm app sử dụng bong bóng chat/cửa sổ nổi. Tiến trình ngầm sẽ tự động khóa và tắt app nếu trẻ cố tình bật lại.

*Cấu hình được lưu tại `/data/adb/`:*
- *Overlay Whitelist: `/data/adb/familylock_whitelist.txt`*
- *Internet Whitelist: `/data/adb/familylock_net_whitelist.txt`*
- *Lịch Firewall: `/data/adb/familylock_net.conf`*

---

## Hướng dẫn cập nhật file nhanh (Không cần Flash lại module)

Khi bạn muốn cập nhật giao diện `index.html` hoặc API `api.sh` mà không muốn mất thời gian đóng gói ZIP và cài đặt lại từ đầu:

1. Copy file từ máy tính vào thư mục tạm của điện thoại qua ADB:
   ```bash
   adb push webroot/index.html /data/local/tmp/index_new.html
   adb push webroot/cgi-bin/api.sh /data/local/tmp/api_new.sh
   ```
2. Chạy lệnh copy đè vào thư mục module Magisk bằng quyền root:
   ```bash
   adb shell "/sbin/su -c 'cp /data/local/tmp/index_new.html /data/adb/modules/familylink-cleanup/webroot/index.html && cp /data/local/tmp/api_new.sh /data/adb/modules/familylink-cleanup/webroot/cgi-bin/api.sh && chmod 755 /data/adb/modules/familylink-cleanup/webroot/cgi-bin/api.sh'"
   ```
3. Mở Chrome trên điện thoại và **tải lại trang (Reload)**. Thay đổi sẽ có hiệu lực ngay lập tức.

---

## Hướng dẫn cài đặt thủ công lần đầu

1. Nén toàn bộ thư mục `checkfamilylink` thành file ZIP (đảm bảo file `module.prop` nằm ở thư mục gốc của file ZIP):
   ```bash
   zip -r FamilyLinkLockCleanup.zip *
   ```
2. Sao chép file `FamilyLinkLockCleanup.zip` vào điện thoại.
3. Mở ứng dụng **Magisk** (hoặc KernelSU/APatch).
4. Vào mục **Modules** -> Chọn **Cài đặt từ bộ nhớ** -> Chọn file `FamilyLinkLockCleanup.zip`.
5. Đợi quá trình cài đặt hoàn tất và nhấn **Khởi động lại (Reboot)** thiết bị.
