# Hướng dẫn ký và cài bằng ESign

## Vì sao bản cũ vẫn hiện App Group chưa sẵn sàng?

App Group không được cấp bởi source code hoặc chỉ bởi certificate. Provisioning profile dùng để ký **cả app chính và hai extension** phải cho phép App Group:

```text
group.com.callblocker.app
```

Nếu ESign ký lại mà profile không có App Group, app vẫn mở được nhưng Call Directory Extension không thể đọc dữ liệu. Khi đó màn hình sẽ đứng ở `0 / ...`.

## Cách ký đúng bằng ESign

1. Tải artifact `CallBlocker-ESign-ready` từ GitHub Actions.
2. Giải nén lấy `CallBlocker-ESign-ready.ipa`.
3. Trong ESign, chọn chứng chỉ và provisioning profile có App Group `group.com.callblocker.app`.
4. Bật tùy chọn giữ/inject entitlements nếu ESign hiển thị tùy chọn này.
5. Nếu ESign yêu cầu entitlements, dùng file `Signing/ESign-AppGroup.entitlements`.
6. Ký lại toàn bộ IPA, bao gồm app chính và hai `.appex`; không chỉ ký `CallBlocker.app`.
7. Gỡ bản cũ khỏi iPhone rồi cài bản mới.
8. Vào **Cài đặt → Ứng dụng → Điện thoại → Chặn cuộc gọi & ID**, tắt rồi bật lại **Chặn Cuộc Gọi**.

## Kiểm tra sau khi ký trên Mac

```bash
unzip CallBlocker-ESign-ready.ipa -d check
codesign -d --entitlements :- check/Payload/CallBlocker.app
codesign -d --entitlements :- check/Payload/CallBlocker.app/PlugIns/CallBlockerExtension.appex
codesign -d --entitlements :- check/Payload/CallBlocker.app/PlugIns/CallBlockerSMSFilter.appex
```

Cả ba output phải có:

```text
group.com.callblocker.app
```

## Quan trọng

Không thể nhúng certificate cá nhân vào repository. Workflow tạo IPA đã chuẩn bị sẵn; ESign vẫn phải ký bằng certificate/profile của bạn. Certificate/profile phải được tạo cho các bundle ID:

```text
com.callblocker.app
com.callblocker.app.CallBlockerExtension
com.callblocker.app.CallBlockerSMSFilter
```
