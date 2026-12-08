# Project Memory — POS Bán Nước (`drink_pos_app`)

> **Mục đích file:** Tóm tắt đầy đủ **kiến trúc, toàn bộ tính năng, 6 workflow chính, mô hình dữ liệu, bản đồ dòng code chính xác và lệnh vận hành**. Phiên làm việc mới chỉ cần đọc file này rồi nhảy thẳng tới đúng file/dòng cần sửa — **không cần đọc lại toàn bộ project**.

---

## 0. Quy tắc Bắt buộc (đọc trước khi làm bất kỳ việc gì)

1. **Không tự deploy.** Mọi thay đổi code chỉ ở local (`http://localhost:8090/`, LAN `http://<ip-lan>:8090/`) cho tới khi người dùng duyệt xong và yêu cầu deploy. Không commit/push `main` hay `gh-pages` khi chưa được yêu cầu.
2. **Kiểm tra hộp thoại có render được không trước khi deploy.** Lỗi template literal (`${...}` của shell, xuống dòng thật) làm hỏng cả dialog lẫn câu lệnh nhưng `node --check` vẫn có thể qua nếu file bị vỡ lúc khác — hãy chạy thử hàm render bằng Node.
2b. **Test trên local trước, live sau.** Playwright/kiểm thử chạy trên `http://127.0.0.1:8090/index.html?dev=<n>` (tăng `n` để tránh cache), không test trực tiếp link github.io.
3. **Server in là `pythonw.exe` chạy nền.** Sau khi sửa `usb_print_server.py` **phải restart** (dừng `pythonw` rồi chạy lại bằng `Invoke-CimMethod Win32_Process Create`), nếu không server vẫn chạy code cũ. Kiểm tra: `Invoke-RestMethod "http://127.0.0.1:8090/api/printer/status?mode=LAN_DIRECT&lanIp=192.168.1.111&lanPort=9100"` → `paperPresets.'50x30'`.
4. **In tem = TSPL, in hóa đơn = ESC/POS.** Người dùng đã xác nhận: TSPL dùng cho tem (ANTECH), ESC/POS dùng cho hóa đơn. Mọi thay đổi bố cục tem phải kiểm tra **cả 2 bộ render** (canvas client + GDI server) cho khớp nhau.
5. **Trước khi commit**: `python -m py_compile web_preview/usb_print_server.py` và trích `<script>` từ `index.html` chạy `node --check`.
6. **Đổi thông số in mặc định → tăng `SPEC_SCHEMA_VERSION`** (hiện `24`) ở **cả** `index.html` và `usb_print_server.py`, nếu không `customSpecs` cũ trong `localStorage` của máy sẽ ghi đè preset mới.
7. **Deploy (khi được yêu cầu)**: commit & push `main`, cập nhật `HEAD:web_preview` + `.nojekyll` lên `origin/gh-pages`, tăng `CACHE_NAME` trong `sw.js` (hiện `drink-pos-pwa-v24-25`); nếu sửa APK thì copy `web_preview/index.html` → `android_apk_src/assets/index.html` rồi build & ký lại.
8. **Môi trường**: máy Windows, shell chính PowerShell; `claude` CLI **không có trên PATH** (sửa `.claude.json` trực tiếp nếu cần MCP). MCP `playwright` và `chrome-devtools` có cấu hình nhưng hay `CONNECT_TIMEOUT` khi khởi động — dùng ToolSearch để nạp lại, không kết luận là "không có".

---

## 1. Tổng quan & Trạng thái hiện tại (`v24.25`)

- **Thư mục gốc:** `C:\Users\Pro One Laptop\.gemini\antigravity\scratch\drink_pos_app`
- **Máy in thật:** ANTECH AP3120USE, cấu hình mặc định `LAN_DIRECT` `192.168.1.111:9100`, `command: TSPL` (tem). Nếu PC đổi dải mạng (vd. `192.168.0.x`) mà máy in ở `192.168.1.x` thì `/api/printer/status` trả `tcpError: timed out` → cần chỉnh IP/mạng trước khi test in thật.
- **GitHub & Live Web:** `https://github.com/NguyenQuocKhanh1301/drink-pos-app` → `https://nguyenquockhanh1301.github.io/drink-pos-app/` (nhánh `gh-pages`, deploy từ `web_preview/`)
- **Trạng thái v24.25:** Bổ sung trường **Note (`SaleRecord.note`)** khi chọn/sửa món để ghi lưu ý khách hàng, đồng bộ hiển thị/chỉnh sửa qua Giỏ (`#sheetNoteInput`, `.cart-row`), Đơn trong phiên (`openSessionOrdersSheet`), Sửa đơn Plan 1 (`#modNoteInput`), Lịch sử (`renderHistoryScreen`), và Admin DB (`#admEditNote`); đồng thời in đậm có điều kiện **`Note: <nội dung>`** ngay dưới dòng Topping trên cả Canvas client (`renderClientTicketAndPacket`) và GDI server (`usb_print_server.py`) khi `note` khác rỗng (bỏ qua hoàn toàn khi rỗng để giữ nguyên bố cục tem cũ). Kế thừa từ `v24.24`: **Topping có sẵn (`includedToppings`) trên từng món** + **Đổi topping theo chênh lệch giá** (`max(0, giá mới - giá cũ)`) + cấu hình máy in theo tài khoản (`@username`); đã đồng bộ `android_apk_src/assets/index.html` & build lại `POS_Ban_Nuoc.apk` (`v2.5.0`).
- **Kiến trúc Google Drive Cloud Server 24/7 + In Wi-Fi Trực tiếp:**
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
   - **Topping có sẵn & Đổi topping (`v24.24`):** Admin gắn `includedToppings` (`string[]`) trong `openDrinkDialog` (`replaceMenu: true`). Khi gọi món (`openCustomizeSheet`), sửa giỏ (`openEditCartItemSheet`) hoặc sửa đơn Plan 1 (`openModifyOrderSheet`), nếu món có `includedToppings`, hiển thị mục `Topping có sẵn (Đổi loại khác)` (chọn `Giữ nguyên` hoặc đổi sang topping bất kỳ; phụ thu `Math.max(0, newPrice - oldPrice)`), phía dưới vẫn giữ `Topping thêm`. Mục đổi được ghi vào `toppings[]` dạng `'Đổi: <Gốc>→<Mới>'` và hiển thị qua `formatTicketToppingsLine` / `_format_ticket_toppings_line` không có `+ ` ở trước.
   - **Ghi chú món (`SaleRecord.note`, `v24.25`):** Ô nhập `#sheetNoteInput` gọn ngay trong Customize Sheet (`openCustomizeSheet` / `openEditCartItemSheet`), đồng bộ qua `buildRecordFromSheet`, Giỏ (`.cart-row`), Đơn trong phiên (`openSessionOrdersSheet`), Sửa đơn Plan 1 (`openModifyOrderSheet` / `renderModifyOrderSheet` `#modNoteInput` / `confirmModifyOrder`), Lịch sử (`renderHistoryScreen`), và Admin DB (`openAdminEditDbDialog` `#admEditNote` / `saveAdminEditDbDialog`). Khi in tem (cả `renderClientTicketAndPacket` trên Canvas và `render_ticket_bitmap` trên GDI server), chỉ vẽ dòng in đậm `Note: <nội dung>` ngay dưới Topping khi `note` khác rỗng và tự co chữ vừa tem.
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
3. **Cài đặt máy in lưu & đồng bộ riêng theo từng tài khoản (`v24.23`, `web_preview/index.html` & `android_apk_src/`):**
   - Toàn bộ cấu hình máy in (`connectionMode`, `lanIp`, `lanPort`, `command` `ESCPOS`/`TSPL`, `tsplInvert`, `paperSize`, `autoPrint`, `iosPrintMethod`, `iosShortcutName`, `androidWebMethod`, `customSpecs`) lưu riêng theo `@username` (`web_pos_account_settings_v1` / `db.accounts[username]`) và **tự động lưu + đồng bộ 2 chiều** lên Cloud Google Drive & PC Server mỗi khi thay đổi; tài khoản mới mặc định **`NONE` (`Không in`) trên Web/iOS/Desktop**, **`LAN_DIRECT` trên Android APK**, chuẩn **`TSPL` + `tsplInvert: true` + `50x30`**. Đã xóa hoàn toàn nút/chức năng `Đẩy 1 tem / Căn mép`.
   - Khi đăng xuất (`logoutUser`), `flushPendingAccountPrinterSync()` đẩy nốt thay đổi còn chờ rồi reset state về mặc định sạch; khi đăng nhập (`handleLoginSubmit`), nạp cấu hình riêng của tài khoản đó mà không ảnh hưởng các tài khoản khác (kể cả `admin`).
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

## 4. Thiết kế Tem In 50×30 & Chuẩn In (`ANTECH AP3120USE`)

- **Model:** `ANTECH AP3120USE` (Driver Windows: `Anviet RP3xx Series`, USB `VID_0FE6&PID_811E`, `203 DPI` = `8 dots/mm`, khổ đầu in `80 mm`, tốc độ `125 - 150 mm/s`, chunk 24 hàng).
- **Kết nối mặc định:** `LAN_DIRECT` → IP `192.168.1.111`, cổng `9100`, chuẩn lệnh **`TSPL` cho tem** (người dùng cấu hình `command: "TSPL"` trong `pos_account_settings.json`).
- **Hình học tem 50x30 (preset `PAPER_PRESETS['50x30']`):**
  - Tem vật lý: **`50 × 30 mm`**. Vùng nội dung: **`44 × 24 mm`** (`352 × 192 dots`) → lề **3 mm mỗi cạnh** khi canh giữa. `feedMm: 8` (4mm lề dưới dư + 2mm gap + 2mm dư), `gapMm: 2`, `isLabel: true`.
  - `leftOffsetMm: 22` là **offset của đầu in ESC/POS 80mm** (nội dung 44mm rơi vào 50mm đầu tem) — **KHÔNG** dùng cho TSPL (TSPL tính từ gốc tem) và **KHÔNG** dùng cho hộp thoại in.
  - Các khổ khác trong `PAPER_PRESETS`: `40x30`, `50x40`, `35x22`, `K58` (cuộn 58mm), `K80` (cuộn 80mm); hỗ trợ cả **`ESCPOS`** và **`TSPL`**.
- **Template tem chuẩn (bắt buộc giữ khi sửa — người dùng đã duyệt):**
  ```
  CÀ CÊ                         17:31 03/12
  ─────────────────────────────────────────
  Khách: Anh Minh                     [TM]
  1x Cà phê kem buôn mê (M)
  Đường 70% • Ít đá
  + Kem Muối
  ─────────────────────────────────────────
  TỔNG (50x30):                    34.000 đ
  ```
  - Header trái `CÀ CÊ`, phải `HH:MM dd/mm` (tem nhiều ly: ` • Ly 1/2`).
  - Dòng khách **riêng một dòng** dạng `Khách: <tên>` (rỗng → `Khách: Khách lẻ`), tag `[TM]` / `[CK]` canh phải.
  - Topping có tiền tố `+ `, rỗng → `Không topping`. Tiêu đề món tự thu cỡ chữ để vừa tối đa 2 dòng.
  - Body dồn sát trên, khoảng trống nằm giữa body và dòng TỔNG; giá căn phải đáy.
- **`SPEC_SCHEMA_VERSION = 24`** (đồng bộ ở cả `index.html` & `usb_print_server.py`): specs `schemaVersion 23` trên máy cũ tự bị reset về preset mới.
- **Ba đường in và cách xử lý hình học:**
  1. **TSPL (PC LAN_DIRECT qua Python server, APK Android, client TSPL)** — pixel gốc = mép tem: `BITMAP bmpX,bmpY` với `bmpX = (temW - contentW)/2`, `bmpY = (temH - contentH)/2` → `24,24` cho tem 50×30 / 44×24. `SIZE ${widthMm} mm,${heightMm} mm`.
  2. **ESC/POS (hóa đơn)** — đệm `offsetDots` (176 = 22mm) bằng byte 0 phía trước mỗi hàng ảnh để nội dung rơi vào đúng tem trên đầu in 80mm.
  3. **Hộp thoại in hệ thống** (Chrome Android `SYSTEM_PRINT`, iOS AirPrint) — `@page size: <temW>mm <temH>mm`, ảnh `width: contentWMm; height: contentHMm` và **không có margin-left** (khung tự canh giữa bằng flex).

---

## 5. Bản đồ File & Dòng code Chính xác

### A. Cloud Server, Web App & PWA (`web_preview/`) — Bản chính đang chạy thực tế
1. **[`web_preview/google_drive_server.gs`](web_preview/google_drive_server.gs)** (~475 dòng, Google Apps Script):
   - `getOrCreateFolder()`, `getOrCreateDbFile()`, `mergeDatabase()` (LockService, tombstone `deletedSaleIds`, merge `salesRecords`/`auditLogs`/`drinks`/`toppings`/`users`/`accounts`), `syncSpreadsheetSnapshot()` (4 sheet tabs), `doGet()`, `doPost()` (hỗ trợ `sync`, `set_redirect`, `folderUrl`).

2. **[`web_preview/index.html`](web_preview/index.html)** (~6.784 dòng, single-file HTML/CSS/JS):
   - `L1034`: `SPEC_SCHEMA_VERSION = 24`; `L1035`: `IS_NATIVE_APK`, `IS_ANDROID_WEB`
   - `L1267–1274`: **`PAPER_PRESETS`** (50x30 = `contentWMm 44, contentHMm 24, leftOffsetMm 22, feedMm 8, gapMm 2`)
   - `L1276–1355`: **`computeDefaultGeometry()`** — trả về `preset`, `paperKey`, **`widthMm`/`heightMm` top-level** (bắt buộc: trước đây thiếu nên TSPL/@page ra `undefined`), `contentW/contentH`, `offsetDots`, `feedDots`
   - `L5051–5080`: **`printTicketsViaSystemDialog()`** — `@page` đúng khổ tem, ảnh không margin-left, khung `flex` canh giữa (Chrome Android / AirPrint)
   - `L5148–5340`: **`renderClientTicketAndPacket()`** — Canvas render template CÀ CÊ (xem mục 4); nhánh `TSPL`: `SIZE` từ `geom.widthMm`, `BITMAP bmpX,bmpY` canh giữa theo khổ tem
   - `L5573–5800`: **`printOrderRecords()`** — USB (native OTG / WebUSB / loopback), LAN_DIRECT (native APK / iOS Shortcut / Android `APK_BRIDGE` / `SYSTEM_PRINT` / loopback `:8090` fallback)
   - `L6297–6600`: `renderPrinterDialogContent()` — khung **"Xem trước tem 50x30 — vùng in 44 x 24 mm"** (`L6554`, ảnh đặt absolute trong khung `aspect-ratio` 50/30)
   - `L6602+`: thẻ Cloud Server & Google Drive (`migrateAndSwitchGoogleDrive`), `L6770`: `bootSync()` (auto-sync 4s + focus + visibilitychange + online)

3. **[`web_preview/usb_print_server.py`](web_preview/usb_print_server.py)** (~1.963 dòng, Python HTTP + Print + Sync Server):
   - `L44`: `SPEC_SCHEMA_VERSION = 24`; `L76–150`: `PAPER_PRESETS` (50x30 giống `index.html`)
   - `L387–510`: `resolve_paper_geometry()`
   - `L527–540`: **`_measure_text_height()` / `_measure_text_width()`** — helper GDI (lưu ý: `DrawTextW + DT_CALCRECT` **bỏ qua** `DT_WORDBREAK`, phải đo bề rộng bằng `GetTextExtentPoint32W`; sau khi đo **phải `SelectObject(hdc, hbmp)`** để trả bitmap về DC, nếu không chữ body không được vẽ)
   - `L543–800`: **`render_ticket_bitmap()`** (GDI/Tahoma) — template CÀ CÊ, font nhánh `is_sapo_112` (h≤120) / `is_compact` (h≤144) / mặc định; nhánh mặc định dùng cho tem 24mm, tự thu cỡ chữ tiêu đề món để vừa 2 dòng
   - `L807`: `build_escpos_packet()` (đệm `offsetDots`); `L842`: **`build_tspl_packet()`** — `BITMAP bmpX,bmpY` canh giữa theo khổ tem
   - `L1347`: `_merge_shared_db_locked()`; `L1449`: `class PosPrintRequestHandler`; `L1942`: `main()`

4. **Các file cấu hình, PWA & chạy ngầm (`web_preview/`):**
   - [`web_preview/sw.js`](web_preview/sw.js): Service Worker (`CACHE_NAME = 'drink-pos-pwa-v24-25'`; network-first + `cache:'no-store'` cho document; bypass `/api/` & `bridge_config.json`)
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
| `POST` | `/api/printer/raw` | Chuyển tiếp trực tiếp gói byte `rawBase64` tới máy in Wi-Fi `:9100` hoặc USB |
| `GET/POST` | `/api/account/settings` | Đọc / lưu cấu hình máy in riêng cho từng tài khoản (`@admin`, `@nv...`) & sync `users` |
| `GET/POST` | `/api/db/sync` | Đồng bộ 2 chiều DB & tự mirror ngầm lên Google Drive |
| `GET/POST` | `/api/gdrive/config` | Đọc / lưu `gdriveServerUrl`, `gdriveFolderUrl`, đẩy `bridge_config.json` lên `gh-pages` & sync ngay với Drive |

- **Kiểm tra server nền & kết nối máy in:**
  ```powershell
  Get-Process -Name "pythonw" -ErrorAction SilentlyContinue
  Invoke-RestMethod "http://localhost:8090/api/printer/status?mode=LAN_DIRECT&lanIp=192.168.1.111&lanPort=9100"
  ```
- **Test app ở local TRƯỚC khi deploy (quy trình chuẩn của dự án này):**
  ```powershell
  # 1. Chắc chắn server nền đang chạy
  Get-Process -Name pythonw -ErrorAction SilentlyContinue
  # 2. Mở bằng browser (thêm ?dev=<n> để không dính cache PWA)
  #    Máy tính:  http://127.0.0.1:8090/index.html?dev=1
  #    Điện thoại cùng Wi-Fi: http://<ip-lan>:8090/index.html?dev=1
  Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254*' }
  # 3. Test in thật mà KHÔNG cần máy in: dựng TCP listener giả ở cổng 9101 rồi POST /api/printer/print với lanPort=9101
  ```
  Lưu ý: IP LAN của PC hay đổi (`192.168.100.206` → `192.168.0.104`), mỗi lần đổi phải lấy lại bằng `Get-NetIPAddress`. Cấu hình máy in lưu **riêng từng thiết bị** (`localStorage: web_pos_device_printer_cfg_v2`), nên điện thoại phải tự nhập lại IP máy in.
- **Khởi chạy `usb_print_server.py` chạy ngầm độc lập ngoài cửa sổ console (bắt buộc sau mỗi lần sửa file .py):**
  ```powershell
  Get-Process -Name pythonw -ErrorAction SilentlyContinue | Stop-Process -Force
  Start-Sleep -Milliseconds 900
  Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
    CommandLine = '"C:\msys64\mingw64\bin\pythonw.exe" -u "C:\Users\Pro One Laptop\.gemini\antigravity\scratch\drink_pos_app\web_preview\usb_print_server.py"'
    CurrentDirectory = 'C:\Users\Pro One Laptop\.gemini\antigravity\scratch\drink_pos_app\web_preview'
  }
  ```
- **Debug bố cục tem mà không cần in:** render ra PNG rồi mở xem
  ```bash
  python -I -c "import importlib.util;spec=importlib.util.spec_from_file_location('srv','usb_print_server.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);g=m.resolve_paper_geometry('50x30',None,None,None);o={'drinkName':'Cà phê kem buôn mê','size':'M','sugarLevel':'70%','iceLevel':'Ít đá','toppings':['Kem Muối'],'quantity':1,'totalAmount':34000,'customerName':'Anh Minh','paymentMethod':'CASH','createdAt':'2026-12-03T17:31:00+07:00'};mono,png,w,h=m.render_ticket_bitmap(o,g,1,1);m.save_preview_png(png,w,h,'preview.png')"
  ```
- **Kiểm tra cú pháp trước khi commit:**
  - Backend: `python -m py_compile web_preview/usb_print_server.py`
  - Frontend: trích xuất thẻ `<script>` từ `web_preview/index.html` ra file `.js` tạm rồi chạy `node --check`
- **Deploy GitHub Pages (chỉ khi người dùng yêu cầu):** Commit & push `main`, đồng thời cập nhật `HEAD:web_preview` + `.nojekyll` lên `origin/gh-pages` (nhớ tăng `CACHE_NAME` trong `sw.js`; nếu thay đổi thông số in mặc định cần tăng `SPEC_SCHEMA_VERSION`; nếu sửa APK nhớ copy `web_preview/index.html` vào `android_apk_src/assets/index.html` rồi build & ký lại `POS_Ban_Nuoc.apk`).

---

## 6b. Giới hạn nền tảng khi in từ điện thoại (ĐÃ NGHIÊN CỨU — đừng thử lại)

**Không có cách nào để trang web tự mở TCP tới `:9100`.** Đây là ranh giới bảo mật của trình duyệt, không sửa được bằng JavaScript.

| Nền tảng | Raw TCP từ web | Cơ chế khả thi duy nhất |
|---|---|---|
| Chrome Android | ❌ Không | Web thuần không có API TCP; phải qua app native (APK `drinkpos://print`) |
| Safari iOS | ❌ Không | Shortcuts + a-Shell (`python3 -c` one-liner), hoặc app có `UIPrintServiceExtension` |
| Desktop Chrome | ❌ Không | Helper loopback `:8090` (đã có) hoặc WebUSB |

- Máy in **ANTECH AP3120USE chỉ mở cổng 9100** (đã quét: không 80/443/631/515) → **hộp thoại in hệ thống KHÔNG BAO GIỜ thấy máy in này**. Chọn `SYSTEM_PRINT` = chắc chắn không in được. Đã kiểm chứng bằng scan thực tế.
- `Direct Sockets` API chỉ có trên Isolated Web App (desktop), không có trên Android.
- `chrome.sockets.tcp` (Chrome Apps) đã bị khai tử 2025.

**Sapo tổ chức thế nào (nghiên cứu help.sapo.vn):**
- Desktop/browser: dùng **hộp thoại in của OS** + cài driver máy in (tạo Standard TCP/IP Port trong Windows). Tài liệu của họ **không hề dùng cổng 9100**.
- App di động Sapo: **app native của chính Sapo** tự mở socket — cấu hình `Thêm → Cấu hình → Thiết lập máy in → Máy in WiFi/LAN → Thêm máy in → nhập IP`.
- Bluetooth: chỉ app Android, iOS **chưa hỗ trợ** (theo tài liệu Sapo).
- **Bài học:** Sapo không có mẹo nào cho web thuần — họ có app native. Muốn in độc lập từ thiết bị thì **bắt buộc phải có một app trên máy** đứng giữa.

**Thiết kế đã chọn cho dự án này (tới `v24.13`):**
- **Android**: mở link POS trong **Chrome ngoài** (in-app browser Zalo/Facebook chặn intent/share → có `IS_IN_APP_BROWSER` + nút mở Chrome). Web gọi `drinkpos://print` sang APK riêng.
- **iOS**: PWA (Thêm vào MH chính) + Phím tắt `POSprint` + a-Shell.
  - POS chép **cả câu lệnh** vào bảng nhớ tạm rồi mở `shortcuts://run-shortcut?name=POSprint` (URL ngắn).
  - Code Python được **nhúng base64 ngay trong câu lệnh** (`python3 -c "import base64;exec(base64.b64decode('…').decode())" "POSPRINT|ip|port|data"`) → **không cần tạo file**, không phụ thuộc thư mục làm việc.
  - Phím tắt chỉ 3 tác vụ: **Lấy bảng nhớ tạm → Nếu (bắt đầu bằng `python3`) → Execute (ô trên cùng = biến Bảng ghi nhớ, `Open the app…` = Yes)**. Không dùng Match Text.
  - UI chỉ có **1 nút lớn "Kết nối & In thử 1 tem"**; phần kỹ thuật nằm trong mục thu gọn "Cài đặt lần đầu".
  - Hàm chính: `buildIosPrintCommand()`, `IOS_PY_SOURCE`, `triggerIosShortcutPrint()`.
- **iOS ĐÃ KIỂM CHỨNG CHẠY THẬT (2026-12-06)**: in tem thành công trên iPhone với cấu hình
  `Bảng nhớ tạm → Nếu (bắt đầu bằng "python3") → Execute (biến Bảng ghi nhớ, Open the app = Yes)`.
  **Không đổi lại** sang file script / `$HOME` / `~/Documents` — đã thử và đều lỗi.
  Câu lệnh do `buildIosPrintCommand()` sinh ra; code Python nằm ở `IOS_PY_SOURCE` (base64 nhúng).
- **PWA tự cập nhật**: `sw.js` network-first + `cache:'no-store'` cho document; `register(..., {updateViaCache:'none'})`; kiểm tra update khi load / mỗi 5 phút / khi tab hiện lại; reload 1 lần khi worker mới kích hoạt.
- `SPEC_SCHEMA_VERSION = 24`.

---

## 7. Nhật ký Lỗi đã Gặp & Cách tránh (rút kinh nghiệm)

| Triệu chứng | Nguyên nhân thật | Cách sửa |
|---|---|---|
| Tem in ra lệch phải, mất mép (nội dung chỉ thấy từ 22→50mm) | `printTicketsViaSystemDialog` gắn `margin-left: 22mm` trong khung đã `justify-content: center` | Bỏ `margin-left`, để flex canh giữa |
| TSPL in ra tràn/cắt mép phải | Dùng `offsetDots = 176` (offset đầu in ESC/POS) làm toạ độ X của `BITMAP` — TSPL tính từ mép tem | `BITMAP (temW-contentW)/2, (temH-contentH)/2` |
| Gói TSPL gửi `SIZE undefined mm,undefined mm`; `@page size: undefinedmm` | `computeDefaultGeometry()` chỉ trả `preset`, không trả `widthMm`/`heightMm` top-level | Thêm `widthMm`/`heightMm`/`paperKey` vào object trả về |
| Đổi preset nhưng tem vẫn ra kích thước cũ | `customSpecs` cũ (`schemaVersion 23`) trong `localStorage`/`pos_account_settings.json` ghi đè preset | Tăng `SPEC_SCHEMA_VERSION` (→24) ở cả 2 file |
| Nội dung tem dồn lên trên, trống nửa dưới | Bố cục canvas dùng mốc cố định cho tem 14mm | Bố cục theo chiều cao thật; preset 44×24 canh giữa tem 50×30 |
| Tiêu đề món biến mất sau khi thêm đo chữ | `_measure_text_width` gọi `SelectObject` nhưng không trả bitmap về DC → `DrawText` vẽ vào DC màn hình | `SelectObject(hdc, hbmp)` sau khi đo |
| Thu nhỏ chữ vô hạn / lỗi `OverflowError` font handle | Khởi tạo `shrink` bằng **font handle** thay vì **cỡ chữ** (`f_drink_size`) | Giữ riêng biến `f_drink_size` (số) cho vòng lặp |
| `_measure_text_height` luôn trả 1 dòng dù chữ dài | GDI `DrawTextW + DT_CALCRECT` **bỏ qua** `DT_WORDBREAK` | Đo bề rộng từng từ bằng `GetTextExtentPoint32W` rồi tự quyết định wrap |
| iOS báo “không thấy tệp POSPrint” | Shortcut gọi `python3 pos_print.py`, chạy ở thư mục khác nơi tạo file | Dùng lệnh `python3 -c "..."` một dòng, không tạo file (v24.4) |
| Bấm In trên Android báo “đã mở hộp thoại” mà không in | Chọn `SYSTEM_PRINT`; máy in chỉ có cổng 9100, không IPP/AirPrint | Chọn APK bridge hoặc app Android có hỗ trợ Raw TCP 9100; web thuần không mở socket được |
| Tem bị đẩy ra nửa chừng, các tem in chồng lên nhau | Thiếu `SET TEAR ON`: máy in chỉ đẩy đúng chiều cao ảnh in (24mm) thay vì bước tem 32mm | Thêm `SET TEAR ON` sau `SIZE`/`GAP` cho media có khe hở (đã áp dụng ở v24.9, cả client và server) |
| Shortcuts báo "Thao tác mất quá nhiều thời gian" khi in iPhone | Nhét base64 cả tem (~17KB) vào URL `run-shortcut` | Chuyển sang bảng nhớ tạm + URL ngắn (v24.11) |
| Không tìm thấy action "Get Clipboard" / "Match Text" trên iOS | Tên tiếng Việt khác và không phải bản iOS nào cũng hiện Match Text | Bỏ Match Text, dùng `Nếu: bắt đầu bằng POSPRINT\|`; tên có thể là *Bảng tạm* |
| Web vẫn hiện bản cũ sau khi reload | GitHub Pages trả `Cache-Control: max-age=600` cho `index.html` | SW dùng `cache:'no-store'` cho document (v24.10) |
| iPhone báo `can't open file .../pos_print.py [Errno 2]` | Shortcut chạy trong sandbox AppGroup, không phải thư mục chứa file | Gọi bằng đường dẫn tuyệt đối, hoặc tốt hơn: nhúng code vào lệnh (v24.21) |
| a-Shell không cho tạo file ở `$HOME`; viết vào `~/Documents` cũng lỗi | a-Shell chặn ghi ở `$HOME`, phải `mkdir -p ~/Documents` | Bỏ hẳn file — nhúng Python base64 trong câu lệnh (v24.21) |
| Hướng dẫn 3 bước không mở được, lệnh in ra `undefined/Documents/...` | **`${HOME}` nằm trong template literal JS** → JS tìm biến `HOME` (không tồn tại) và ném ReferenceError | Không đặt `${…}` của shell trong template literal JS; nếu cần thì dùng `String.fromCharCode(10)` / nối chuỗi |
| `].join('` + xuống dòng thật + `')` làm vỡ file JS | Dùng phím tạo xuống dòng thật trong chuỗi thay vì `
` | Viết `join(String.fromCharCode(10))` hoặc escape `
` |
| `claude` không chạy trong PowerShell | CLI không có trên PATH (chạy qua extension VS Code) | Sửa trực tiếp `%USERPROFILE%\.claude.json` (`mcpServers`) thay vì `claude mcp add` |
