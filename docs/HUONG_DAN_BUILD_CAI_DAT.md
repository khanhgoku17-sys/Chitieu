# Build và cài ChiTieu

Máy Windows không chạy được Xcode, nên app được build trên **GitHub Actions (máy macOS miễn phí)**:
mỗi lần đẩy code lên, GitHub tự tạo project bằng XcodeGen, chạy unit test trên simulator và xuất file
`ChiTieu-unsigned.ipa` chưa ký. Bạn tự ký file này bằng chứng chỉ 1 năm của mình.

> Hạn mức miễn phí: repo **public** không giới hạn phút; repo **private** có 2.000 phút/tháng,
> máy macOS tính gấp 10 nên còn khoảng 200 phút, đủ cho khoảng 20–25 lần build.

## 1. Đưa code lên GitHub (làm 1 lần)

1. Tạo repo trống trên github.com (ví dụ `chitieu`, nên để Private).
2. Trong PowerShell:

```powershell
cd "E:\Tool\Quản lý chi tiêu\01_App_iOS"
git remote add origin https://github.com/<tên-bạn>/chitieu.git
git push -u origin main
```

3. Vào tab **Actions** của repo → workflow **Build & Test iOS** → chờ xanh (khoảng 8–12 phút).
4. Mở lần chạy đó → mục **Artifacts** → tải `ChiTieu-unsigned-ipa` (file zip chứa `ChiTieu-unsigned.ipa`).

## 2. Ký và cài lên iPhone

Bạn đã có chứng chỉ 1 năm (file `.p12` + mật khẩu + `.mobileprovision`). Dùng app ký trên máy như
**Feather**, **ESign** hoặc **KSign** (hoặc Sideloadly trên Windows nếu nó hỗ trợ chứng chỉ của bạn):

1. Chuyển `ChiTieu-unsigned.ipa` vào iPhone (AirDrop, iCloud Drive, Tệp…).
2. Mở bằng app ký → nhập chứng chỉ `.p12` + `.mobileprovision`.
3. **Không đổi Bundle ID**: giữ đúng `com.quanly.chitieu`. Nếu app ký có tuỳ chọn “đổi bundle id”/“random bundle id” thì TẮT.
   Đổi bundle id = iOS coi là app khác = mất dữ liệu.
4. Ký → Cài đặt. Lần đầu mở có thể cần vào Cài đặt › Cài đặt chung › Quản lý VPN & Thiết bị để tin cậy.

**Cập nhật bản mới:** ký bản IPA mới với cùng chứng chỉ, cùng bundle id rồi cài đè. Dữ liệu được giữ.
Trước mỗi lần cập nhật nên sao lưu (Cài đặt › Sao lưu & khôi phục).

## 3. Khi chứng chỉ sắp hết hạn

Tab Tổng quan cảnh báo khi chứng chỉ còn dưới 14 ngày (đọc từ `embedded.mobileprovision`).
Lúc đó: sao lưu **Toàn bộ** ra iCloud Drive/Tệp → có chứng chỉ mới → ký lại IPA với **cùng bundle id** → cài đè.
Nếu buộc phải xoá app thì cài lại rồi Khôi phục › Thay thế từ file sao lưu.

## 4. Build trên máy Mac (nếu sau này có)

```bash
brew install xcodegen
cd 01_App_iOS && xcodegen generate
xcodebuild test -project ChiTieu.xcodeproj -scheme ChiTieu -destination 'platform=iOS Simulator,name=iPhone 16'
```
