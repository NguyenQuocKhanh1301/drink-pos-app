# POS Bán Nước (`drink_pos_app`)

Ứng dụng POS bán nước đa nền tảng (PWA Web, Android APK & PC Print Bridge) hỗ trợ gọi món, tùy chỉnh Size/Đường/Đá/Topping có sẵn/Đổi topping/Note, kiểm toán Plan 1, báo cáo doanh thu, phân quyền Admin/Nhân viên và in tem nhiệt `50x30` (TSPL / ESC/POS).

## Cấu trúc chính

- `web_preview/index.html`: Toàn bộ giao diện PWA, logic POS, đồng bộ Cloud Google Drive & trình render tem Canvas.
- `web_preview/usb_print_server.py`: Server HTTP (`:8090`), cầu nối in USB / Wi-Fi LAN (`:9100`), render tem GDI và đồng bộ DB cục bộ.
- `web_preview/google_drive_server.gs`: Google Apps Script lưu trữ & đồng bộ 24/7 trên Google Drive + Google Sheets.
- `web_preview/sw.js`, `manifest.json`, `icon.svg`: Cấu hình PWA & Service Worker offline-ready.
- `web_preview/Cai_Quyen_May_In_Windows.bat`, `start_print_server.vbs`: Tiện ích chạy cầu nối in nền trên Windows.
- `android_apk_src/`: Mã nguồn Android WebView (`MainActivity.java`) và `AndroidManifest.xml` đóng gói thành `POS_Ban_Nuoc.apk`.

## Vận hành nhanh

1. Mở trực tiếp tại `http://127.0.0.1:8090/index.html` (khi chạy `pythonw.exe -u web_preview/usb_print_server.py`).
2. Kiểm tra cú pháp: `python -m py_compile web_preview/usb_print_server.py` và `node --check` trên `<script>` của `web_preview/index.html`.
3. Cài đặt trên Android bằng `POS_Ban_Nuoc.apk` (hỗ trợ in thẳng TCP `:9100` & USB OTG).
