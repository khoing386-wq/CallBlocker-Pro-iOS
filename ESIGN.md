# Ký CallBlocker bằng ESign

## Điều kiện bắt buộc

CallKit Directory Extension và app chính phải dùng chung App Group. ESign chỉ có thể giữ quyền này nếu provisioning profile/certificate của bạn đã cấp App Group:

```text
group.com.callblocker.app
```

Ba bundle ID cần được ký lại:

```text
com.callblocker.app
com.callblocker.app.CallBlockerExtension
com.callblocker.app.CallBlockerSMSFilter
```

## Cách ký trong ESign

1. Tải `CallBlocker-IPA-unsigned.zip` từ GitHub Actions và giải nén lấy IPA.
2. Trong ESign, thêm certificate và provisioning profile của bạn.
3. Bật tùy chọn giữ/inject entitlements nếu ESign hiển thị tùy chọn này.
4. Đảm bảo App Group được thêm vào entitlements của **app chính và cả hai extension**:

```xml
<key>com.apple.security.application-groups</key>
<array>
    <string>group.com.callblocker.app</string>
</array>
```

5. Ký lại toàn bộ IPA, không chỉ `CallBlocker.app`.
6. Xóa bản cũ khỏi iPhone rồi cài IPA đã ký.
7. Vào `Cài đặt > Ứng dụng > Điện thoại > Chặn cuộc gọi & ID`, tắt rồi bật lại `Chặn Cuộc Gọi`.
8. Mở app và bấm `Đồng bộ lại`.

## Kiểm tra sau khi ký trên Mac

```bash
unzip CallBlocker.ipa -d ipa-check
for item in \
  ipa-check/Payload/CallBlocker.app \
  ipa-check/Payload/CallBlocker.app/PlugIns/CallBlockerExtension.appex \
  ipa-check/Payload/CallBlocker.app/PlugIns/CallBlockerSMSFilter.appex; do
  echo "===== $item ====="
  codesign -d --entitlements :- "$item" 2>&1 | grep -A4 application-groups || true
done
```

Cả ba bundle phải in ra `group.com.callblocker.app`. Nếu thiếu ở một bundle, iOS sẽ không cho extension dùng dữ liệu chung và app sẽ báo `App Group chưa sẵn sàng`, đồng thời tiến trình sẽ đứng ở `0 / ...`.

## Giới hạn của ESign

Không thể sửa giới hạn này bằng Swift hoặc bằng cách đổi nút trong app. Nếu certificate/profile của bạn không có App Group capability, ESign không thể tạo một chữ ký hợp lệ cho tính năng CallKit chia sẻ dữ liệu. Khi đó cần tạo App ID/profiles trong Apple Developer có capability App Groups, hoặc dùng profile đã được cấp sẵn capability này.
