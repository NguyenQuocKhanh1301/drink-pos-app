# Project Memory — POS Bán Nước (`drink_pos_app`)

> **Mục đích file:** Tóm tắt đầy đủ **kiến trúc, toàn bộ tính năng, 6 workflow chính, mô hình dữ liệu, bản đồ dòng code chính xác và lệnh vận hành**. Phiên làm việc mới chỉ cần đọc file này rồi nhảy thẳng tới đúng file/dòng cần sửa — **không cần đọc lại toàn bộ project**.

---

## 1. Tổng quan & Trạng thái hiện tại (`v22`)

- **Thư mục gốc:** `C:\Users\Pro One Laptop\.gemini\antigravity\scratch\drink_pos_app`
- **GitHub & Live Web:** `https://github.com/NguyenQuocKhanh1301/drink-pos-app` → `https://nguyenquockhanh1301.github.io/drink-pos-app/` (nhánh `gh-pages`, deploy từ `web_preview/`)
- **Kiến trúc Wi-Fi LAN trực tiếp (`v22` — không phụ thuộc Cloudflare):**
  - **PC Server trung tâm (`web_preview/usb_print_server.py`, cổng `8090`):** Phục vụ web/PWA (`web_preview/`), lưu DB tập trung (`pos_shared_db.json`, `pos_account_settings.json`), quét dải `/24` và gửi lệnh in RAW tới máy in (`LAN TCP 9100` hoặc `USB`).
  - **Mọi thiết bị cùng Wi-Fi (`Zinroom_5Ghz`, `192.168.1.x`):** Mở `http://192.168.1.86:8090` (hoặc `https://nguyenquockhanh1301.github.io/drink-pos-app/?v=22` trên PC; trên điện thoại nếu mở HTTPS không nối được bridge thì `maybeRedirectToWifiLanBridge()` tự dò & chuyển sang URL Wi-Fi LAN).
  - *Lưu ý vận hành:* Vì PC đang đóng vai trò máy chủ `8090`, khi tắt laptop thì đồng bộ & in từ thiết bị khác tạm dừng (mỗi máy vẫn lưu tạm `localStorage` và tự gộp lên server khi PC bật lại).

---

## 2. Toàn bộ Tính năng & 6 Workflow Chính (End-to-End)

### Workflow 1: Đăng nhập, Phân quyền (RBAC) & Nạp cấu hình theo tài khoản
1. **Xác thực (`handleLoginSubmit`):** Nhập `username`/`password` (mặc định Admin: **`admin` / `admin123`**). Nếu chưa có user ở local (nhân viên mới tạo từ máy khác), tự gọi `/api/account/settings` để tải danh sách `users`. Chặn nếu `isActive === false`.
2. **Phân quyền giao diện (`render()`, `switchTab()`, `isAdmin()`):**
   - **Admin (`role === 'admin'`):** Truy cập đầy đủ **5 tab**:
     - Tab `0`: **Chọn Món (POS)**
     - Tab `1`: **Thiết Lập Giá** (Menu đồ uống + Topping + Nút reset toàn bộ DB)
     - Tab `2`: **Lịch Sử DB & Audit** (Xem, In, Sửa DB, Xóa từng đơn)
     - Tab `3`: **Báo Cáo Doanh Thu** (Biểu đồ, lọc nhân viên, so sánh 2 kỳ, chi tiết/xóa theo kỳ)
     - Tab `4`: **Quản Lý Nhân Viên** (Tạo/Khóa/Mở/Xóa tài khoản nhân viên)
   - **Nhân viên (`role !== 'admin'`):** Chỉ thấy **2 tab** (`grid-template-columns: repeat(2, 1fr)`):
     - Tab `0`: **Chọn Món (POS)** (+ nút sửa/hủy đơn vừa tạo trong phiên qua **Kiểm toán Plan 1**)
     - Tab `2`: **Lịch Sử DB (Chỉ xem & In)** — hiển thị banner `#staffHistoryReadonlyBanner`, chỉ có nút **In** trên từng đơn; các hàm `openAdminEditDbDialog` / `openAdminDeleteDbDialog` đều khóa bởi `if (!isAdmin()) return;`.
3. **Nạp cấu hình theo tài khoản (`applyAccountSettingsForUser`):** Sau đăng nhập, tự nạp lại cấu hình máy in riêng của `@username` (`connectionMode`, `lanIp`, `lanPort`, `paperSize`, `command`, `autoPrint`, `customSpecs`) từ `pos_account_settings.json` qua `/api/account/settings`.

### Workflow 2: Gọi món (POS), Sửa ngay trong Giỏ hàng & Lưu đơn
1. **Chọn món (`renderPosScreen`):** Lọc theo **7 danh mục** (`Cà Phê`, `Cacao`, `Matcha Latte`, `Trà Trái Cây`, `Trà Sữa`, `Sữa Chua`, `Soda` — tổng **70 món mặc định** trong `DEFAULT_DRINKS`), tìm kiếm không dấu (`normalizeVi`, hỗ trợ tự chuẩn hóa `"chan trau"` ↔ `"tran chau"`), nhập **Tên khách** & chọn phương thức thanh toán (**Tiền mặt `CASH`** / **Chuyển khoản `TRANSFER`**).
2. **Tùy chỉnh ly (`openCustomizeSheet(drinkId)`):**
   - Size **`M`** (`basePrice`) / **`L`** (`basePrice + sizeLExtra` nếu `sizeLExtra > 0`)
   - Mức đường: `['100%', '70%', '50%', '30%', '0%']`
   - Mức đá: `['Bình thường', 'Ít đá', 'Không đá']`
   - Topping (**13 loại mặc định** `DEFAULT_TOPPINGS`), Số lượng (`>= 1`).
   - Có 2 lựa chọn: **Thêm vào giỏ (`addSheetToCart`)** hoặc **Lưu & In ngay (`saveSheetImmediately`)**.
3. **Sửa món trực tiếp trong Giỏ trước khi lưu (`openEditCartItemSheet(cartIndex)`):**
   - Bấm vào bất kỳ dòng `.cart-row` nào trong thanh giỏ hàng → mở sheet `ĐANG SỬA MÓN TRONG GIỎ` → đổi món/size/đường/đá/topping/số lượng → bấm **Cập nhật (`saveCartItemEdit`)** hoặc **Xóa khỏi giỏ (`removeCartItemFromSheet`)** ngay tại chỗ.
4. **Thanh toán & Lưu DB (`saveCartToDatabase`):** Gắn chung `customerName` & `paymentMethod` của đơn, đẩy vào `state.salesRecords` + `state.sessionOrderIds`, đồng bộ lên `/api/db/sync` (`pushDb: true`), reset form cho khách tiếp theo, và tự động gọi `printOrderRecords()` nếu `autoPrint === true`.

### Workflow 3: Kiểm toán chống thất thoát (`Kiểm toán Plan 1` cho đơn trong phiên)
- Trong Tab `0` (POS), nút mở **Đơn vừa tạo trong phiên (`openSessionOrdersSheet`)** liệt kê các đơn `ACTIVE` nằm trong `sessionOrderIds`:
  - **Sửa / Đổi món (`openModifyOrderSheet` → `confirmModifyOrder`):**
    1. Bắt buộc chọn/nhập lý do (`ADJUSTMENT_REASONS` hoặc tự nhập).
    2. Đơn gốc giữ nguyên lịch sử, đổi `status = 'ADJUSTED'`, gắn `replacedById = newRec.id`, `adjustmentReason`, `adjustedAt`, `adjustedBy`.
    3. Sinh bản ghi mới (`status = 'ACTIVE'`, `parentRecordId = orig.id`, `amountDiff = newTotal - orig.totalAmount`), thay thế ID trong `sessionOrderIds`.
    4. Ghi nhật ký bất biến vào `state.auditLogs` với `actionType: 'EDIT'`.
  - **Hủy đơn (`openVoidOrderDialog` → `confirmVoidOrder`):**
    1. Chọn lý do bắt buộc → đổi đơn gốc sang `status = 'VOIDED'`, `amountDiff = -orig.totalAmount`.
    2. Ghi nhật ký vào `state.auditLogs` với `actionType: 'VOID'`.
    3. Loại khỏi `sessionOrderIds`, đồng bộ DB ngay (`saveStorage({ pushDb: true })`).

### Workflow 4: Lịch sử DB, Sửa/Xóa của Admin & Báo cáo Doanh thu
1. **Lịch sử DB (`renderHistoryScreen`):**
   - Banner tổng hợp **Số ly hiệu lực** & **Doanh thu thực** (chỉ tính `status === 'ACTIVE'`), kèm banner cảnh báo số lần sửa/hủy & số tiền giảm trừ nếu `auditLogs.length > 0`.
   - Bộ lọc chip: `Tất cả`, `Hiệu lực`, `Sửa/Huỷ`.
   - Nút **In lại (`printRecordById`)** cho cả Admin & Nhân viên; nút **Sửa (`openAdminEditDbDialog`)** & **Xóa (`openAdminDeleteDbDialog` / `confirmAdminDeleteDb`)** chỉ hiện và chạy với Admin (xóa sẽ đẩy ID vào `deletedSaleIds` để đồng bộ xóa trên mọi máy).
2. **Báo cáo Doanh thu (`renderReportsScreen`, chỉ Admin):**
   - Lọc theo khoảng ngày (`fromDate`/`toDate`, nút preset), lọc theo nhân viên (`reportStaffFilter`), gộp theo **Ngày / Tuần (ISO) / Tháng / Năm** (`aggregateReportsInRange`, chỉ tính đơn `ACTIVE`).
   - Chia doanh thu **Tiền mặt (`CASH`) vs Chuyển khoản (`TRANSFER`)**, Top đồ uống bán chạy (`combineTopDrinks`), biểu đồ cột theo kỳ.
   - **So sánh 2 kỳ (`toggleCompareMode`, `renderCompareCard`):** Đối chiếu Doanh thu, Số ly, Số đơn, chênh lệch `%`.
   - Bấm vào từng kỳ (`openPeriodOrdersDialog`) để xem chi tiết, in lại, sửa từng đơn hoặc xóa toàn bộ đơn thuộc kỳ đó (`confirmDeletePeriodRecords`).

### Workflow 5: Quản lý Menu, Topping & Tài khoản Nhân viên (chỉ Admin)
- **Thiết lập giá (`renderMenuPriceScreen`, nút FAB `+ Thêm mới`):**
  - 2 sub-tab: **Món đồ uống** (`openDrinkDialog` / `saveDrinkDialog` / `deleteDrink`) và **Topping** (`openToppingDialog` / `saveToppingDialog` / `deleteTopping`). Khi lưu/xóa sẽ gọi `saveStorage({ replaceMenu: true })` để đồng bộ danh sách menu mới lên toàn hệ thống.
  - Có nút xóa toàn bộ dữ liệu (`resetAllData` với cờ `resetAll: true`).
- **Quản lý Nhân viên (`renderStaffAccountsScreen`, nút FAB `Tạo nhân viên`):**
  - `openCreateStaffDialog` / `saveCreateStaffDialog`, khóa/mở khóa (`toggleStaffActive`), xóa tài khoản (`deleteStaffUser`) — đồng bộ ngay lên server với cờ `replaceUsers: true`.

### Workflow 6: Kết nối Máy in Wi-Fi LAN / USB, Quét Mạng & Đồng bộ 2 chiều
1. **Khởi động & Đồng bộ nền (`bootSync`):**
   - Chạy `discoverRemoteBridgeUrl()` đọc `./bridge_config.json?t=...` → lấy `lanUrl` (mặc định `http://192.168.1.86:8090`) và xóa cache `trycloudflare.com` cũ nếu rỗng.
   - Gọi `syncFullDatabaseWithServer({ initial: true })` và tự động đồng bộ lại mỗi **10 giây** (`setInterval`) khi tab đang mở (`!document.hidden`), hoặc ngay lập tức khi bấm tab / nút **Đồng bộ ngay (`manualFullSyncNow`)**.
2. **Thứ tự tìm cầu nối (`getPrintBridgeCandidates` + `fetchPrintBridge`):**
   - Ưu tiên `window.location.origin` (nếu đang mở cổng `8090` / IP LAN) → `http://localhost:8090` → `http://127.0.0.1:8090` → `state.lanBridgeUrl` (`http://192.168.1.86:8090`).
   - Nếu gặp lỗi HTTP `>= 500` hoặc lỗi mạng trên candidate cũ, tự động loại khỏi `activeBridgeBase` và thử tiếp các địa chỉ sau.
   - Trên di động mở HTTPS bị Mixed Content chặn `fetch`, `maybeRedirectToWifiLanBridge()` dò `last_printed_50x30.png` để chuyển sang `http://192.168.1.86:8090/?v=22`, đồng thời hộp thoại **Kết nối ĐT (`openInstallDialog`)** tạo mã QR Wi-Fi nội bộ + link tải `POS_Ban_Nuoc.apk`.
3. **Quét máy in & In tem (`scanWifiPrinters` & `printOrderRecords`):**
   - 3 chế độ kết nối: `USB`, `IP Wi-Fi (:8090 LAN_BRIDGE)`, `IP LAN (:9100 LAN_DIRECT)`.
   - Bấm **Quét mạng Wi-Fi tìm máy in (:9100)** (`scanWifiPrinters` → `/api/printer/scan`) để server quét nhanh `/24` bằng `ThreadPoolExecutor(64)` và tự điền IP máy in tìm thấy (`192.168.1.111:9100`).
   - Khi in nhiều ly trong 1 đơn (`quantity > 1`), `usb_print_server.py` render từng tem bitmap (`render_ticket_bitmap`), đánh số ly (`idx/total_orders`), xuất `last_printed_50x30.png` xem trước và gửi RAW TCP `9100` hoặc USB.

---

## 3. Mô hình Dữ liệu & Quy tắc Gộp Đồng bộ (`/api/db/sync`)

- **`SaleRecord`:** `id`, `createdAt`, `drinkId`, `drinkName`, `size` (`M`|`L`), `sugarLevel`, `iceLevel`, `toppings[]`, `quantity`, `totalAmount`, `customerName`, `paymentMethod` (`CASH`|`TRANSFER`), `status` (`ACTIVE`|`ADJUSTED`|`VOIDED`), `createdBy`, `createdById`, `parentRecordId`, `replacedById`, `adjustmentReason`, `amountDiff`, `adjustedAt`, `adjustedBy`.
- **`OrderAuditLog`:** `id`, `createdAt`, `actionType` (`EDIT`|`VOID`), `originalRecordId`, `newRecordId`, `oldSummary`, `newSummary`, `oldAmount`, `newAmount`, `amountDiff`, `reason`, `performedBy`.
- **`AppUser`:** `id`, `username`, `password`, `displayName`, `role` (`admin`|`staff`), `isActive`, `createdAt`.
- **Quy tắc Merge trên `usb_print_server.py` (`_merge_shared_db_locked`):**
  - `deletedSaleIds`: Hợp nhất danh sách ID bị xóa (tối đa 2000 ID gần nhất); lọc bỏ toàn bộ `salesRecords` & `auditLogs` liên quan.
  - `salesRecords`: Merge theo `id` qua `_pick_newer_sale_record()` (ưu tiên bản có `adjustedAt` mới hơn hoặc trạng thái không còn `ACTIVE`), sắp xếp giảm dần theo `createdAt`.
  - `drinks` / `toppings`: Chỉ ghi đè khi server đang rỗng hoặc client gửi cờ `replaceMenu: true`.
  - `users`: Admin tạo/sửa/xóa gửi `replaceUsers: true`; client thường chỉ gộp user còn thiếu.
  - `accounts` (`pos_account_settings.json`): Lưu cấu hình máy in tách riêng theo `username` + `updatedAt`.

---

## 4. Thông số Phần cứng & Chuẩn In (`ANTECH AP3120USE`)

- **Model:** `ANTECH AP3120USE` (Driver Windows: `Anviet RP3xx Series`, USB `VID_0FE6&PID_811E`, `203 DPI` = `8 dots/mm`, khổ đầu in `80 mm`, tốc độ `125 - 150 mm/s`, chunk 24 hàng `ESC *`).
- **Kết nối mặc định:** `LAN_DIRECT` → IP **`192.168.1.111`**, cổng **`9100`**, chuẩn lệnh **`ESCPOS`**.
- **Khổ tem mặc định (`50x30` chuẩn Sapo trà sữa):**
  - Vùng in: **`44 × 14 mm`** (`352 × 112 dots`, giữ chữ trong `y <= 105px` để vừa gọn 1 tem).
  - Lề trái: **`22 mm`** (`176 dots`) | Bước đẩy: **`18 mm` (`FEED mặc định • GS FF`)** | Khe hở: **`2 mm`**.
  - Các khổ khác trong `PAPER_PRESETS`: `40x30`, `50x40`, `35x22`, `K58` (cuộn 58mm), `K80` (cuộn 80mm); hỗ trợ cả **`ESCPOS`** và **`TSPL`**.
- **`SPEC_SCHEMA_VERSION = 22`** (đồng bộ ở cả `index.html` & `usb_print_server.py`): Tự động reset `customSpecs` lỗi thời ở trình duyệt cũ.

---

## 5. Bản đồ File & Dòng code Chính xác

### A. Web App & PWA (`web_preview/`) — Bản chính đang chạy thực tế
1. **[`web_preview/index.html`](web_preview/index.html)** (~5.377 dòng, single-file HTML/CSS/JS):
   - `L994–1141`: `STORAGE_KEYS`, `SPEC_SCHEMA_VERSION = 22`, `MENU_CATEGORIES` (7), `DEFAULT_DRINKS` (70), `DEFAULT_TOPPINGS` (13), `ADJUSTMENT_REASONS`, `DEFAULT_ADMIN`
   - `L1149–1369`: `state`, `PAPER_PRESETS`, `computeDefaultGeometry()`, `serializePrinterConfig()`, `applyPrinterConfigObject()`
   - `L1370–1709`: `discoverRemoteBridgeUrl()`, `getPrintBridgeCandidates()`, `fetchAccountSettingsFromServer()`, `syncAccountSettingsToServer()`, `syncFullDatabaseWithServer()`, `applyAccountSettingsForUser()`
   - `L1710–1875`: `loadStorage()`, `saveStorage()`, `resetAllData()`, format tiền/ngày, `showSnackbar()`
   - `L1876–1942`: Auth & RBAC (`handleLoginSubmit`, `logoutUser`, `switchTab`)
   - `L1943–2072`: Engine Báo cáo (`getPeriodMeta`, `aggregateReportsInRange`, `combineTopDrinks`)
   - `L2073–2234`: `render()` (AppBar, phân quyền 5 tab vs 2 tab) & `renderLoginScreen()`
   - `L2235–2537`: Tab `0` — `renderPosScreen()` (lọc danh mục, tìm kiếm, chọn khách & PT thanh toán, thanh giỏ hàng)
   - `L2538–2624`: Tab `1` — `renderMenuPriceScreen()` (chỉ Admin)
   - `L2625–2913`: Tab `2` — `renderHistoryScreen()` (In cho tất cả; `openAdminEditDbDialog`, `openAdminDeleteDbDialog` chỉ Admin)
   - `L2914–3510`: Tab `3` & `4` — `renderReportsScreen()`, `renderCompareCard()`, `renderStaffAccountsScreen()`, chi tiết/xóa đơn theo kỳ
   - `L3511–3815`: Bottom sheet chọn món (`openCustomizeSheet`), **sửa món ngay trong giỏ** (`openEditCartItemSheet`, `saveCartItemEdit`, `removeCartItemFromSheet`), lưu giỏ (`saveCartToDatabase`)
   - `L3816–4109`: **Kiểm toán Plan 1** (`openSessionOrdersSheet`, `openModifyOrderSheet`, `confirmModifyOrder`, `openVoidOrderDialog`, `confirmVoidOrder`)
   - `L4110–4303`: CRUD Nhân viên (`openCreateStaffDialog`), CRUD Đồ uống & Topping (`openDrinkDialog`, `openToppingDialog`)
   - `L4304–4540`: Bộ sinh SVG QR Code thuần JS (`buildQrSvg`) & `openInstallDialog()` (QR Wi-Fi LAN + Link HTTPS + APK)
   - `L4541–5377`: `maybeRedirectToWifiLanBridge()`, `fetchPrintBridge()`, `checkPrinterStatus()`, `printOrderRecords()`, `scanWifiPrinters()`, `renderModeConfigPanelHtml()`, `renderPrinterDialogContent()`, `manualFullSyncNow()`, `bootSync()` (interval `10s`)

2. **[`web_preview/usb_print_server.py`](web_preview/usb_print_server.py)** (~1.660 dòng, Python HTTP + Print + Sync Server):
   - `L34–160`: `PORT = 8090`, đường dẫn JSON/PNG, `SPEC_SCHEMA_VERSION = 22`, `HARDWARE_SPECS`, `PAPER_PRESETS`
   - `L237–368`: `get_local_lan_ips()`, `test_tcp_printer()`, `write_raw_tcp()`, USB raw Windows API (`find_usb_printer_path()`, `write_raw_usb()`)
   - `L378–792`: `resolve_paper_geometry()`, `render_ticket_bitmap()` (Windows GDI), `save_preview_png()`, `build_escpos_packet()`, `build_tspl_packet()`
   - `L793–929`: `normalize_printer_settings()`, quản lý lưu trữ `pos_account_settings.json`
   - `L930–1085`: `get_bridge_config()`, `_save_wifi_bridge_config()`, `_publish_bridge_config_to_gh_pages()`, `scan_lan_printers()`
   - `L1086–1245`: Quản lý `pos_shared_db.json` & thuật toán gộp `_merge_shared_db_locked()`
   - `L1246–1642`: `PosPrintRequestHandler` (headers CORS + `Access-Control-Allow-Private-Network: true`, `do_GET`, `do_POST`)
   - `L1644–1660`: `main()` — chạy `ReusableThreadingHTTPServer` (`0.0.0.0:8090`) + khởi tạo thread cập nhật `bridge_config.json`

3. **Các file cấu hình, PWA & chạy ngầm (`web_preview/`):**
   - [`web_preview/sw.js`](web_preview/sw.js): Service Worker (`CACHE_NAME = 'drink-pos-pwa-v22'`, Network-first, bypass `/api/` & `bridge_config.json`)
   - [`web_preview/bridge_config.json`](web_preview/bridge_config.json): Cấu hình Wi-Fi LAN (`lanUrl`, `printerIp: "192.168.1.111"`, `mode: "wifi_lan_direct"`)
   - [`web_preview/start_print_server.vbs`](web_preview/start_print_server.vbs): Chạy ngầm `C:\msys64\mingw64\bin\pythonw.exe -u usb_print_server.py` (đã copy vào Startup Windows: `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\POS_Print_Server.vbs`)
   - File runtime cục bộ (đã `.gitignore`): `pos_shared_db.json`, `pos_account_settings.json`, `print_server.log`, `last_printed_50x30.png`

### B. Flutter & Android APK (`lib/`, `android_apk_src/`, `test/`)
- **Lưu ý môi trường:** Máy này **không cài Flutter SDK** (`flutter test` không chạy cục bộ được). File `POS_Ban_Nuoc.apk` (ở gốc repo & `web_preview/POS_Ban_Nuoc.apk`) được build từ wrapper WebView Android trong `android_apk_src/` (đóng gói `android_apk_src/assets/index.html`, căn chỉnh & ký bằng `zipalign`/`apksigner`).
- Mã nguồn Flutter & test đối xứng:
  - `lib/main.dart` (`DrinkPosApp`, `MainShellPage`), `lib/config/cloud_config.dart`
  - `lib/models/`: `app_user.dart`, `drink.dart`, `topping.dart`, `sale_record.dart`, `order_audit_log.dart`, `report_models.dart` (`ReportAggregator`)
  - `lib/screens/`: `login_screen.dart`, `pos_order_screen.dart`, `menu_price_screen.dart`, `sales_history_screen.dart`, `reports_screen.dart`, `staff_accounts_screen.dart`
  - `lib/services/`: `database_service.dart`, `printer_service.dart`
  - `test/pos_logic_test.dart`, `supabase_schema.sql`, `.github/workflows/build_apk.yml`

---

## 6. API Endpoints (`0.0.0.0:8090`) & Lệnh Vận hành Nhanh

| Method | Endpoint | Chức năng |
|---|---|---|
| `GET` | `/api/printer/status?mode=...&lanIp=...&lanPort=...` | Kiểm tra USB / TCP `9100`, trả `localLanIps`, `lanUrl`, `hardwareSpecs`, `paperPresets` |
| `GET` | `/api/printer/scan?port=9100` | Quét mạng Wi-Fi `/24` tìm máy in mở cổng `9100` |
| `POST` | `/api/printer/print` | Render tem bitmap theo `paperSize`/`customSpecs` & gửi gói ESC/POS hoặc TSPL tới máy in |
| `POST` | `/api/printer/feed` | Đẩy 1 tem căn mép (`GS FF` hoặc TSPL `FORMFEED`) |
| `GET/POST` | `/api/account/settings` | Đọc / lưu cấu hình máy in riêng cho từng tài khoản (`@admin`, `@nv...`) & sync `users` |
| `GET/POST` | `/api/db/sync` | Đồng bộ 2 chiều `salesRecords`, `auditLogs`, `deletedSaleIds`, `drinks`, `toppings`, `users`, `accounts` |

- **Kiểm tra server nền & kết nối máy in:**
  ```powershell
  Get-Process -Name "pythonw" -ErrorAction SilentlyContinue
  Invoke-RestMethod "http://localhost:8090/api/printer/status?mode=LAN_DIRECT&lanIp=192.168.1.111&lanPort=9100"
  ```
- **Khởi chạy `usb_print_server.py` chạy ngầm độc lập ngoài cửa sổ console:**
  ```powershell
  Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
    CommandLine = '"C:\msys64\mingw64\bin\pythonw.exe" -u "C:\Users\Pro One Laptop\.gemini\antigravity\scratch\drink_pos_app\web_preview\usb_print_server.py"'
    CurrentDirectory = 'C:\Users\Pro One Laptop\.gemini\antigravity\scratch\drink_pos_app\web_preview'
  }
  ```
- **Kiểm tra cú pháp trước khi commit:**
  - Backend: `python -m py_compile web_preview/usb_print_server.py`
  - Frontend: trích xuất thẻ `<script>` từ `web_preview/index.html` ra file `.js` tạm rồi chạy `node --check`
- **Deploy GitHub Pages:** Commit & push `main`, đồng thời cập nhật `HEAD:web_preview` + `.nojekyll` lên `origin/gh-pages` (nhớ tăng `CACHE_NAME` trong `sw.js`; nếu thay đổi thông số in mặc định cần tăng `SPEC_SCHEMA_VERSION`; nếu sửa APK nhớ copy `web_preview/index.html` vào `android_apk_src/assets/index.html` rồi build & ký lại `POS_Ban_Nuoc.apk`).
