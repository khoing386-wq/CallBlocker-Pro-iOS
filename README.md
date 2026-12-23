# CallBlocker Pro v3.0 (iOS Native — SwiftUI + CallKit + IdentityLookup)

Ứng dụng chặn cuộc gọi rác, nhận diện người gọi, tra cứu rủi ro số lạ và lọc tin nhắn SMS lừa đảo **100% Native iOS (iOS 16+)** — thiết kế gọn nhẹ (zero dependency, biên dịch `-Osize`), bảo mật tuyệt đối (không thu thập danh bạ, không quảng cáo).

## Nâng cấp nổi bật vượt trội Truecaller trên iOS
1. **Kiến trúc Streaming Nhị Phân O(1) RAM cho CallKit (`BinaryCallKitCodec`)**:
   - Đọc trực tiếp file nhị phân đã sắp xếp (`callkit_block.bin`, `callkit_identify.bin`) từng chunk vài KB bên trong `CallDirectoryExtension` (< 2MB RAM peak), hỗ trợ mượt tới **200.000 số** mà không bao giờ bị iOS ngắt do vượt giới hạn RAM 12MB.
2. **Lá Chắn Tin Nhắn SMS / MMS 100% Offline (`CallBlockerSMSFilter` — `IdentityLookup`)**:
   - Tự động chặn SMS lừa đảo giả mạo VNeID, cập nhật sinh trắc học, link rút gọn độc hại, cờ bạc/nổ hũ, tín dụng đen, và SMS từ các số nằm trong danh sách chặn cuộc gọi (tra cứu nhị phân `O(log N)` trực tiếp trên đĩa).
   - Tự động phân loại tin nhắn **Giao dịch** (Tài chính/OTP, Đơn hàng, Nhà mạng, Hành chính công) & **Quảng cáo** (Ưu đãi, Voucher) chuẩn iOS 16+.
   - Tích hợp công cụ **Kiểm thử bộ lọc SMS trực tiếp** ngay trong app.
3. **Tra Cứu Rủi Ro Số Lạ & Tình Báo Viễn Thông Việt Nam (0–100 điểm)**:
   - Nhận diện nhà mạng di động VN (Viettel, VinaPhone, MobiFone, Vietnamobile, Gmobile, iTel, Wintel), mã vùng cố định các tỉnh thành, **tổng đài ảo VoIP** (`024730`, `028730`, `024888`, `028888`, `024999`, `028999`...), và **mã vùng quốc tế Wangiri** (`+224`, `+232`, `+373`, `+375`...).
   - Nút **Dán & Tra cứu không hiện popup phiền toái** (`PasteButton`) và **Báo cáo nhanh tới tổng đài 156 (VNCERT)** bằng 1 chạm.
4. **Bộ Khiên Bảo Vệ 1 Chạm & Bảo Vệ Danh Bạ Cá Nhân**:
   - Danh bạ **Hotline Chính Thức Xác Minh ✓** (Vietcombank, BIDV, Techcombank, MB, MoMo, Viettel, VNPT, MobiFone, Shopee, GHN...).
   - **Bảo Vệ Danh Bạ Cá Nhân**: Khi chặn cả dải 10.000 số tổng đài ảo, hệ thống tự động loại trừ mọi số có trong Danh bạ iPhone để không bao giờ chặn nhầm người quen.
5. **Nguồn Danh Sách Cộng Đồng (HTTPS Remote Feeds) & Nhập/Xuất File**:
   - Đăng ký link danh sách spam công khai (`.txt` / `.csv` / `.json` qua HTTPS, hỗ trợ `ETag` tiết kiệm băng thông).
   - Nhập/xuất file `.csv`, `.txt`, `.json` qua Files / iCloud Drive / AirDrop / Clipboard.

## Cách build file `.ipa` tự động bằng GitHub Actions (không cần máy Mac)
1. Đẩy toàn bộ nội dung thư mục `CallBlocker/` lên repository GitHub (nhánh `main`).
2. Vào tab **Actions** → workflow **Build CallBlocker IPA** sẽ tự động chạy Unit Tests trên iOS Simulator, biên dịch Release tối ưu `-Osize`, ký ad-hoc đầy đủ cả 2 extension (`CallBlockerExtension` + `CallBlockerSMSFilter`) và đóng gói `CallBlocker.ipa`.
3. Tải artifact **CallBlocker-IPA** và cài qua AltStore / SideStore / Sideloadly / TrollStore.

## Kích hoạt sau khi cài `.ipa` trên iPhone
1. **Chặn cuộc gọi & Caller ID**: Mở **Cài đặt → Ứng dụng → Điện thoại → Chặn cuộc gọi & ID** → Bật **Chặn Cuộc Gọi**.
2. **Lọc tin nhắn rác SMS**: Mở **Cài đặt → Ứng dụng → Tin nhắn → Không xác định & Rác** → Bật **Lọc người gửi không xác định** → Chọn **Chặn Cuộc Gọi**.
3. Mở app **Chặn Cuộc Gọi Pro** và bấm nút đồng bộ ở góc phải.
