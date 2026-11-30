# Drink POS App (Ứng Dụng Mobile Bán Nước - Flutter)

Ứng dụng Mobile hỗ trợ nhân viên quán nước chọn món, tùy chỉnh đồ uống (Size M/L, đường, đá, topping), thiết lập giá tiền, lưu lịch sử bán hàng (`ngày giờ`, `tên món`, `số tiền`) vào Cloud Database (**Supabase**) kèm chế độ lưu dự phòng trên máy (`Local Mode`), và xem **Báo cáo doanh thu theo Tuần, Tháng, Quý**.

## 1. Cấu trúc thư mục

- `lib/main.dart`: Khởi tạo ứng dụng và thanh điều hướng 4 màn hình chính.
- `lib/config/cloud_config.dart`: Cấu hình thông tin kết nối Cloud Database (`SUPABASE_URL`, `SUPABASE_ANON_KEY`).
- `lib/models/`:
  - `drink.dart`: Model món nước (`id`, `name`, `basePrice`, `sizeLExtra`, `isActive`).
  - `topping.dart`: Model topping (`id`, `name`, `price`).
  - `sale_record.dart`: Model bản ghi bán hàng (`createdAt`, `drinkName`, `size`, `sugarLevel`, `iceLevel`, `toppings`, `quantity`, `totalAmount`).
  - `report_models.dart`: Tổng hợp báo cáo doanh thu và sản lượng theo từng Tuần, Tháng và Quý (`ReportAggregator`).
- `lib/services/database_service.dart`: Đồng bộ dữ liệu thời gian thực với Supabase và lưu cache cục bộ.
- `lib/screens/`:
  - `pos_order_screen.dart`: Màn hình nhân viên chọn món, chọn Size/Đường/Đá/Topping và bấm lưu đơn.
  - `menu_price_screen.dart`: Màn hình thiết lập giá tiền cho từng món nước và từng loại topping.
  - `sales_history_screen.dart`: Màn hình xem danh sách bản ghi đã lưu trong Database và tổng kết doanh thu.
  - `reports_screen.dart`: Màn hình báo cáo doanh thu theo từng Tuần, Tháng, Quý kèm biểu đồ cột và Top món bán chạy.
- `supabase_schema.sql`: Script SQL khởi tạo 3 bảng `drinks`, `toppings`, `sales_records` và 3 SQL Views báo cáo trên Supabase.
- `web_preview/`: Bản giao diện Mobile PWA hoàn chỉnh (`index.html`, `manifest.json`, `sw.js`, `icon.svg`) để cài đặt và dùng thử ngay trên điện thoại qua mạng Wi-Fi.
- `.github/workflows/build_apk.yml`: Quy trình GitHub Actions tự động biên dịch file `app-release.apk` trên đám mây.

## 2. Cách cài đặt & dùng thử nhanh trên điện thoại (PWA qua Wi-Fi)

1. Chạy máy chủ tại thư mục `web_preview` (lắng nghe toàn bộ mạng LAN):
   ```powershell
   python -m http.server 8090 --directory web_preview
   ```
2. Đảm bảo điện thoại kết nối cùng mạng **Wi-Fi** với máy tính, mở trình duyệt trên điện thoại và truy cập địa chỉ:
   `http://192.168.100.206:8090` (hoặc bấm nút **"Cài lên ĐT"** trên màn hình máy tính để quét mã QR).
3. Chọn **Thêm vào màn hình chính (Add to Home Screen)** trên Chrome (Android) hoặc Safari (iPhone) để cài app chạy tràn màn hình.

## 3. Cách xuất file Android `.apk`

### Cách A: Tự động trên GitHub Cloud (không cần cài Flutter/Android SDK trên máy)
1. Khởi tạo git và đẩy thư mục dự án lên một repository GitHub (nhánh `main` hoặc `master`).
2. GitHub Actions sẽ tự động chạy workflow `.github/workflows/build_apk.yml`.
3. Vào tab **Actions** trên GitHub → chọn lần chạy thành công → tải xuống artifact **`drink-pos-app-release-apk`** chứa file `app-release.apk` để cài lên Android.

### Cách B: Biên dịch trực tiếp trên máy (khi đã cài Flutter SDK, JDK 17 & Android SDK)
```powershell
cd "C:\Users\Pro One Laptop\.gemini\antigravity\scratch\drink_pos_app"
flutter create --platforms=android .
flutter pub get
flutter test
flutter build apk --release
```
File APK sẽ được xuất tại `build/app/outputs/flutter-apk/app-release.apk`.
