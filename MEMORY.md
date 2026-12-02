# Project Memory — POS Bán Nước (`drink_pos_app`)

> **Mục đích file:** Tóm tắt đầy đủ **kiến trúc, toàn bộ tính năng, 6 workflow chính, mô hình dữ liệu, bản đồ dòng code chính xác và lệnh vận hành**. Phiên làm việc mới chỉ cần đọc file này rồi nhảy thẳng tới đúng file/dòng cần sửa — **không cần đọc lại toàn bộ project**.

---

## 1. Tổng quan & Trạng thái hiện tại (`v23`)

- **Thư mục gốc:** `C:\Users\Pro One Laptop\.gemini\antigravity\scratch\drink_pos_app`
- **GitHub & Live Web:** `https://github.com/NguyenQuocKhanh1301/drink-pos-app` → `https://nguyenquockhanh1301.github.io/drink-pos-app/` (nhánh `gh-pages`, deploy từ `web_preview/`)
- **Kiến trúc Google Drive Cloud Server 24/7 + In Wi-Fi Trực tiếp (`v23`):**
  - **Google Apps Script Server 24/7 ([`web_preview/google_drive_server.gs`](web_preview/google_drive_server.gs)):**
    - Web App `/exec`: `https://script.google.com/macros/s/AKfycbynlrFH1hHk8kFoRZ6wRDiEayYG8w6QlKyzx9XuR0UImyMZ0H6q09-IaKyIGJtQEn5t/exec`
    - Thư mục Drive (`POS_Ban_Nuoc_Database`): `https://drive.google.com/drive/folders/1SXjIdH7wh4-53CZdn0OXBxWtlHgBR97B`
    - Google Sheets (`POS_Don_Hang_Thong_Ke` 4 tab `Don_Hang`, `Nhat_Ky_Audit`, `Menu_Gia`, `Nhan_Vien`): `https://docs.google.com/spreadsheets/d/1kr279JcSAxT4WYHH_bfUecOjvKg37L06TWtCWoVOg_U/edit`
    - Lưu `pos_shared_db.json` + đồng bộ bảng Google Sheets, chạy 24/7 không phụ thuộc Laptop. Hỗ trợ đổi URL / thư mục Google Drive mới và tự redirect (`redirectGdriveUrl`) từ Drive cũ sang Drive mới.
  - **App Android APK (`POS_Ban_Nuoc.apk`):** Tích hợp sẵn cầu nối native `window.AndroidPosNative` (`MainActivity.java`) + bộ render tem Canvas (`renderClientTicketAndPacket`) → quét mạng `/24` & gửi lệnh in RAW TCP `9100` thẳng tới `192.168.1.111:9100` **không cần bật Laptop**.
  - **PC Server (`web_preview/usb_print_server.py`, cổng `8090`):** Phục vụ web/PWA nội bộ, đồng bộ chéo với Google Drive và làm cầu nối in qua mạng LAN (`9100`) hoặc `USB` cho trình duyệt Web/iOS Safari.

---

## 2. Toàn bộ Tính năng & 6 Workflow Chính (End-to-End)

### Workflow 1: Đăng nhập, Phân quyền (RBAC) & Nạp cấu hình theo tài khoản
1. **Xác thực (`handleLoginSubmit`):** Nhập `username`/`password` (đăng nhập trực tiếp, không hiển thị gợi ý tài khoản/mật khẩu mặc định trên giao diện hay hướng dẫn). Nếu chưa có user ở local (tài khoản mới tạo từ máy khác), tự gọi `/api/account/settings` / Google Drive để tải danh sách `users`. Chặn nếu `isActive === false`.
2. **Phân quyền giao diện (`render()`, `switchTab()`, `isAdmin()`):**
   - **Admin (`role === 'admin'`):** Truy cập đầy đủ **5 tab**:
     - Tab `0`: **Chọn Món (POS)**
     - Tab `1`: **Thiết Lập Giá** (Menu đồ uống + Topping + Nút reset toàn bộ DB)
     - Tab `2`: **Lịch Sử DB & Audit** (Xem, In, Sửa DB, Xóa từng đơn)
     - Tab `3`: **Báo Cáo Doanh Thu** (Biểu đồ, lọc nhân viên, so sánh 2 kỳ, chi tiết/xóa theo kỳ)
     - Tab `4`: **Quản Lý Tài Khoản & Phân Quyền** (Tạo tài khoản `Admin`/`Nhân viên`, chuyển đổi quyền `changeUserRole`, Khóa/Mở/Xóa tài khoản)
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
- **Quản lý Tài khoản & Phân quyền (`renderStaffAccountsScreen`, nút FAB `Tạo tài khoản`):**
  - `openCreateStaffDialog` / `saveCreateStaffDialog` (chọn vai trò `Admin` hoặc `Nhân viên`), `changeUserRole(userId, newRole)` (đổi qua lại `Admin` / `Nhân viên` cho tài khoản không phải `admin` gốc hoặc chính mình), khóa/mở khóa (`toggleStaffActive`), xóa tài khoản (`deleteStaffUser`) — đồng bộ ngay lên Google Drive & server với cờ `replaceUsers: true`.

### Workflow 6: Đồng bộ Google Drive 24/7, Đổi/Di chuyển Drive & In Wi-Fi LAN / Native APK
1. **Khởi động & Đồng bộ 2 chiều (`bootSync` + `syncFullDatabaseWithServer`):**
   - Gọi `discoverRemoteBridgeUrl()` đọc `bridge_config.json` (khi dùng web HTTP/HTTPS) và dùng `DEFAULT_GDRIVE_SERVER_URL` gắn sẵn trong App/APK.
   - Chạy song song **Google Drive (`syncWithGoogleDriveServer`, POST `Content-Type: text/plain;charset=utf-8`)** và **PC LAN (`/api/db/sync`, kèm `clientSyncedGdrive` tránh 2 request cùng giữ Lock Google Script)**, hợp nhất qua `applySyncedDatabasePayload()` **bằng phép merge theo `id` (`pickNewerSaleRecordClient` + `_localMutationSeq`)** để đơn vừa lưu không bao giờ bị request đồng bộ cũ ghi đè. Nếu Google Drive cũ trả `redirectGdriveUrl`, client tự động cập nhật sang URL Google Drive mới và đồng bộ tiếp.
   - Tự động đồng bộ hoàn toàn mỗi **4 giây** (`_triggerAutoSyncEvent`) khi app mở, và tự đồng bộ ngay khi quay lại tab (`focus`/`visibilitychange`), có mạng lại (`online`), mở hộp thoại cài đặt, hoặc thao tác đơn/menu/tài khoản (`Tự động 24/7`, không cần bấm đồng bộ thủ công).
2. **Hiển thị & Thay đổi URL Google Drive / Đồng bộ tài khoản (chỉ Admin):**
   - Trong hộp thoại Cấu hình Máy in (`renderPrinterDialogContent`), cả 2 thẻ **Đồng bộ tài khoản** và **Cloud Server & Database Google Drive (24/7)** (`#gdriveSyncCard`, kèm `openGoogleDriveSetupGuide`/`copyGoogleDriveScriptCode`) chỉ hiển thị với role `Admin` và bị ẩn hoàn toàn ở role `Nhân viên`.
   - Khi cần đổi Drive: Admin nhập `URL Google Drive Server` (`/exec`) hoặc `URL / ID Thư mục Google Drive mới` rồi bấm **Chuyển sang Drive mới (`migrateAndSwitchGoogleDrive`)**:
     1. Kéo bản DB mới nhất từ Google Drive cũ + PC Server.
     2. Đẩy toàn bộ snapshot (`fullMigration: true`, `replaceMenu: true`, `replaceUsers: true`) sang Google Drive mới, xác minh số đơn trùng khớp, tự tạo `pos_shared_db.json` + Google Sheets mới.
     3. Gửi `{ action: 'set_redirect', redirectGdriveUrl: newUrl }` về Google Drive cũ để mọi điện thoại khác tự chuyển theo.
     4. Cập nhật `/api/gdrive/config` trên PC (`bridge_config.json` + tự đẩy `origin/gh-pages`).
3. **Cài đặt máy in độc lập từng thiết bị (`v24.0`, `web_preview/index.html` & `android_apk_src/`):**
   - Cấu hình máy in lưu **cố định trên từng thiết bị** (`localStorage` key `web_pos_device_printer_cfg_v2`), **không đồng bộ** qua tài khoản, Google Drive hay PC Server; cả Admin và Nhân viên đều tự chọn chế độ trên máy của mình.
   - Chỉ gồm 3 chế độ chọn thủ công: **`NONE` (`Không in` — mặc định trên Web/iOS/Desktop mới mở)**, **`LAN_DIRECT` (`Wi-Fi / LAN (:9100)` — mặc định trên Android APK)**, **`USB` (`Cáp USB`)** — đã bỏ hoàn toàn chế độ trung gian `LAN_BRIDGE` (`:8090`) và nút/link chuyển hướng PC.
   - **Trên Android APK (`POS_Ban_Nuoc.apk`):** `LAN_DIRECT` gọi `window.AndroidPosNative` (`checkTcpPrinter`, `scanSubnetPrinters`, `sendRawTcpBase64` TCP `9100`); `USB` gọi `window.AndroidPosNative` (`checkUsbPrinter`, `sendRawUsbBase64` USB Host OTG `UsbManager`); đồng thời hỗ trợ URL scheme `drinkpos://print` khi người dùng mở POS bằng trình duyệt Chrome / Tab ẩn danh trên điện thoại Android (`IS_ANDROID_WEB`).
   - **Trên iPhone / iPad (`IS_IOS_DEVICE`, kể cả Chrome `CriOS`):** Chế độ `Wi-Fi / LAN (:9100)` hỗ trợ `SHORTCUT` (`shortcuts://x-callback-url/run-shortcut?name=POSPrint` + `a-Shell mini` bắn thẳng TCP `9100`, kèm `openIosShortcutGuideDialog`) và `AIRPRINT` (`printTicketsViaSystemDialog` qua `@page` đúng kích thước tem).
   - **Trên Windows / Mac Browser (kể cả Tab ẩn danh):** `USB` hỗ trợ **WebUSB** (`pairWebUsbPrinter`, `sendWebUsbBytes`) hoặc loopback `127.0.0.1:8090` (ưu tiên `127.0.0.1` trước `localhost`, timeout `5000ms` tự động / `15000ms` khi bấm `requestBrowserLocalAccess` để trình duyệt giữ popup cấp quyền Mạng cục bộ); máy Windows mới chưa cài Python có thể tải bộ kích hoạt 1 chạm **`Cai_Quyen_May_In_Windows.bat`** (PowerShell `.NET TcpListener` Dual-Stack gửi `rawBase64` sang TCP `9100`).
   - Hộp thoại **Cài ĐT (`openInstallDialog`)** chỉ hiển thị QR/link Web Cloud (`https://nguyenquockhanh1301.github.io/drink-pos-app/`) và tải `POS_Ban_Nuoc.apk`.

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
- **`SPEC_SCHEMA_VERSION = 23`** (đồng bộ ở cả `index.html` & `usb_print_server.py`): Tự động reset `customSpecs` lỗi thời ở trình duyệt cũ.

---

## 5. Bản đồ File & Dòng code Chính xác

### A. Cloud Server, Web App & PWA (`web_preview/`) — Bản chính đang chạy thực tế
1. **[`web_preview/google_drive_server.gs`](web_preview/google_drive_server.gs)** (~475 dòng, Google Apps Script):
   - `getOrCreateFolder()`, `getOrCreateDbFile()`, `mergeDatabase()` (LockService, tombstone `deletedSaleIds`, merge `salesRecords`/`auditLogs`/`drinks`/`toppings`/`users`/`accounts`), `syncSpreadsheetSnapshot()` (4 sheet tabs), `doGet()`, `doPost()` (hỗ trợ `sync`, `set_redirect`, `folderUrl`).

2. **[`web_preview/index.html`](web_preview/index.html)** (~6.015 dòng, single-file HTML/CSS/JS):
   - `L994–1150`: `STORAGE_KEYS`, `DEFAULT_GDRIVE_SERVER_URL`, `SPEC_SCHEMA_VERSION = 23`, `MENU_CATEGORIES` (7), `DEFAULT_DRINKS` (70), `DEFAULT_TOPPINGS` (13), `ADJUSTMENT_REASONS`, `DEFAULT_ADMIN`
   - `L1150–1385`: `state`, `PAPER_PRESETS`, `computeDefaultGeometry()`, `serializePrinterConfig()`, `applyPrinterConfigObject()`
   - `L1386–1845`: `_applyBridgeConfigMetadata()`, `discoverRemoteBridgeUrl()`, `getPrintBridgeCandidates()`, `fetchAccountSettingsFromServer()`, `syncAccountSettingsToServer()`, `syncWithGoogleDriveServer()`, `applySyncedDatabasePayload()`, `syncFullDatabaseWithServer()`, `applyAccountSettingsForUser()`
   - `L1845–2010`: `loadStorage()`, `saveStorage()`, `resetAllData()`, format tiền/ngày, `showSnackbar()`
   - `L2010–2080`: Auth & RBAC (`handleLoginSubmit`, `logoutUser`, `switchTab`)
   - `L2080–2210`: Engine Báo cáo (`getPeriodMeta`, `aggregateReportsInRange`, `combineTopDrinks`)
   - `L2210–3650`: `render()`, `renderLoginScreen()`, `renderPosScreen()`, `renderMenuPriceScreen()`, `renderHistoryScreen()`, `renderReportsScreen()`, `renderStaffAccountsScreen()`
   - `L3650–4450`: Bottom sheet chọn món & **sửa món trong giỏ** (`openEditCartItemSheet`, `saveCartItemEdit`), **Kiểm toán Plan 1** (`openModifyOrderSheet`, `confirmModifyOrder`, `confirmVoidOrder`), CRUD Nhân viên / Menu
   - `L4450–4675`: Bộ sinh QR Code (`buildQrSvg`), `openInstallDialog()` (QR Wi-Fi + Link HTTPS + APK)
   - `L4675–5200`: `fetchPrintBridge()`, `hasNativeAndroidPrinter()`, `renderClientTicketAndPacket()` (Canvas + ESC/POS + TSPL), `checkPrinterStatus()`, `printOrderRecords()`, `feedOneLabel()`, `scanWifiPrinters()`
   - `L5200–6029`: `renderModeConfigPanelHtml()`, `renderPrinterDialogContent()`, thẻ **Cloud Server & Google Drive** (`migrateAndSwitchGoogleDrive`, `openGoogleDriveSetupGuide`), `_triggerAutoSyncEvent()`, `bootSync()` (auto-sync `4s` + `focus` + `visibilitychange` + `online`)

3. **[`web_preview/usb_print_server.py`](web_preview/usb_print_server.py)** (~1.845 dòng, Python HTTP + Print + Sync Server):
   - `L35–165`: `PORT = 8090`, `DEFAULT_GDRIVE_SERVER_URL`, `SPEC_SCHEMA_VERSION = 23`, `HARDWARE_SPECS`, `PAPER_PRESETS`
   - `L240–370`: `get_local_lan_ips()`, `test_tcp_printer()`, `write_raw_tcp()`, USB raw I/O
   - `L380–795`: `resolve_paper_geometry()`, `render_ticket_bitmap()`, `build_escpos_packet()`, `build_tspl_packet()`
   - `L930–1240`: `get_bridge_config()`, `_save_wifi_bridge_config()`, `_sync_local_db_with_gdrive()`, `_publish_bridge_config_to_gh_pages()`, `scan_lan_printers()`
   - `L1245–1415`: `_merge_shared_db_locked()`
   - `L1420–1825`: `PosPrintRequestHandler` (`/api/gdrive/config`, `/api/db/sync`, `/api/printer/scan`, `/api/printer/status`, `/api/account/settings`, `/api/printer/print`, `/api/printer/feed`)
   - `L1831–1845`: `main()`

4. **Các file cấu hình, PWA & chạy ngầm (`web_preview/`):**
   - [`web_preview/sw.js`](web_preview/sw.js): Service Worker (`CACHE_NAME = 'drink-pos-pwa-v24-2'`, Network-first, bypass `/api/` & `bridge_config.json`)
   - [`web_preview/Cai_Quyen_May_In_Windows.bat`](web_preview/Cai_Quyen_May_In_Windows.bat): Bộ kích hoạt máy in 1 chạm cho máy Windows mới không cần cài Python (`127.0.0.1:8090`, gửi `rawBase64` tới `:9100`, tự bật cùng Windows)
   - [`web_preview/bridge_config.json`](web_preview/bridge_config.json): Lưu `lanUrl`, `gdriveServerUrl`, `gdriveFolderUrl`, `gdriveSheetUrl`, `printerIp: "192.168.1.111"`, `mode: "gdrive_plus_wifi_lan"`
   - [`web_preview/start_print_server.vbs`](web_preview/start_print_server.vbs): Chạy ngầm `C:\msys64\mingw64\bin\pythonw.exe -u usb_print_server.py` (đã copy vào Startup Windows: `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\POS_Print_Server.vbs`)
   - File runtime cục bộ (đã `.gitignore`): `pos_shared_db.json`, `pos_account_settings.json`, `print_server.log`, `last_printed_50x30.png`

### B. Android Native APK Wrapper (`android_apk_src/`) & Flutter (`lib/`, `test/`)
- **[`android_apk_src/src/com/drinkpos/app/MainActivity.java`](android_apk_src/src/com/drinkpos/app/MainActivity.java)**: WebView đóng gói `android_apk_src/assets/index.html` + `@JavascriptInterface AndroidPosBridge` (`window.AndroidPosNative` với `getLocalLanIps`, `checkTcpPrinter`, `scanSubnetPrinters`, `sendRawTcpBase64` cho Wi-Fi `:9100` và `checkUsbPrinter`, `sendRawUsbBase64` cho USB Host OTG) + URL Scheme `drinkpos://print` cho Chrome/Tab ẩn danh trên Android. Build & ký V1+V2 bằng `ecj` + `dx` + `aapt` + `zipalign` + `apksigner` (`drinkpos-release.jks`) thành `POS_Ban_Nuoc.apk` & `web_preview/POS_Ban_Nuoc.apk`.
- **Lưu ý Flutter:** Máy này **không cài Flutter SDK** (`flutter test` không chạy cục bộ được). Code Flutter tham chiếu nằm tại `lib/main.dart`, `lib/models/`, `lib/screens/`, `lib/services/`, `test/pos_logic_test.dart`, `supabase_schema.sql`, `.github/workflows/build_apk.yml`.

---

## 6. API Endpoints (`0.0.0.0:8090`) & Lệnh Vận hành Nhanh

| Method | Endpoint | Chức năng |
|---|---|---|
| `GET` | `/api/printer/status?mode=...&lanIp=...&lanPort=...` | Kiểm tra USB / TCP `9100`, trả `localLanIps`, `lanUrl`, `gdriveServerUrl`, `hardwareSpecs`, `paperPresets` |
| `GET` | `/api/printer/scan?port=9100` | Quét mạng Wi-Fi `/24` tìm máy in mở cổng `9100` |
| `POST` | `/api/printer/print` | Render tem bitmap theo `paperSize`/`customSpecs` & gửi gói ESC/POS hoặc TSPL tới máy in |
| `POST` | `/api/printer/feed` | Đẩy 1 tem căn mép (`GS FF` hoặc TSPL `FORMFEED`) |
| `GET/POST` | `/api/account/settings` | Đọc / lưu cấu hình máy in riêng cho từng tài khoản (`@admin`, `@nv...`) & sync `users` |
| `GET/POST` | `/api/db/sync` | Đồng bộ 2 chiều DB & tự mirror ngầm lên Google Drive |
| `GET/POST` | `/api/gdrive/config` | Đọc / lưu `gdriveServerUrl`, `gdriveFolderUrl`, đẩy `bridge_config.json` lên `gh-pages` & sync ngay với Drive |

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
