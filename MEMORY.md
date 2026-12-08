# MEMORY — POS Bán Nước (`v24.27`)

> Đọc file này trước khi làm việc để nắm trọn kiến trúc, quy tắc và tọa độ dòng code chính xác (0 comments) mà không cần đọc lại toàn bộ codebase.

## 0. Quy tắc Bắt buộc
1. **Không tự deploy**: Tuyệt đối không tự `git commit`, `git push`, hay push `gh-pages` trừ khi người dùng yêu cầu rõ.
2. **Kiểm tra Node VM trước khi deploy**: Bắt buộc chạy Node VM mở toàn bộ dialog từ `web_preview/index.html` để bắt lỗi cú pháp/template literal `${...}` ẩn.
3. **Test local trước**: Luôn mở qua `http://127.0.0.1:8090/index.html?dev=<n>`, không test trực tiếp bằng `file:///`.
4. **Restart bridge sau sửa Python**: Sau mọi chỉnh sửa `web_preview/usb_print_server.py`, restart tiến trình Python đang chạy cổng `:8090`.
5. **Phân biệt giao thức in**: `TSPL` cho tem nhãn bóc dán (`50x30`); `ESC/POS` cho bill cuộn liên tục (`58mm`/`80mm`).
6. **Kiểm tra syntax**: Chạy `python -m py_compile` cho `.py` và `node --check` cho JS (copy `.gs` sang `.js` tạm trong `scratch/` trước khi `node --check`).
7. **Schema khổ giấy**: Phải tăng `SPEC_SCHEMA_VERSION` (hiện `= 24`) nếu thay đổi thông số khổ giấy mặc định.
8. **Quy trình deploy (chỉ khi được yêu cầu)** & **Bảo mật**: Bump `CACHE_NAME` trong `sw.js`, cập nhật `?v=...` trong `index.html`, rebuild `POS_Ban_Nuoc.apk` nếu sửa bridge/version, push `main` + `gh-pages`. Tuyệt đối không ghi mật khẩu vào `MEMORY.md`, codebase hoặc câu trả lời.

## 1. Kiến trúc & Trạng thái hiện tại
- **Phiên bản**: Web PWA `v24.27` (Service Worker `drink-pos-pwa-v24-27`), Android APK `POS_Ban_Nuoc.apk` `v2.6.1` (`versionCode="9"`), `SPEC_SCHEMA_VERSION = 24`. Deploy: `main` + `gh-pages` (gh-pages phẳng từ `web_preview/`, giữ `bridge_config.json` do bridge tự publish; không commit `last_printed_50x30.png`/`bridge_config.json` của main).
- **Kiến trúc 3 tầng**:
  - **Client**: `web_preview/index.html` (PWA offline-first `localStorage`, Canvas preview/renderer) & Android WebView APK `MainActivity.java` (`@JavascriptInterface AndroidPosBridge`, `drinkpos://print`).
  - **Local Bridge (`:8090`)**: `web_preview/usb_print_server.py` (DualStack HTTP IPv4/IPv6, Win32 raw USB `VID_0FE6&PID_811E` / TCP `:9100`, GDI bitmap renderer, lưu cục bộ DB & config máy in per-account).
  - **Cloud Sync**: `web_preview/google_drive_server.gs` (Google Apps Script lưu JSON Drive + snapshot 4 tab Google Sheets: `Don_Hang`, `Nhat_Ky_Audit`, `Menu_Gia`, `Nhan_Vien`).

## 2. Mô hình Dữ liệu, Phân Quyền & Đồng bộ Tài khoản
- **`DrinkItem`**: `{id, name, category, basePrice, sizeLExtra, hasToppings, includedToppings?: string[]}` (`70` món / `7` danh mục `MENU_CATEGORIES`, `12` món pre-seed `DEFAULT_INCLUDED_TOPPINGS_BY_DRINK_ID`, `13` topping `DEFAULT_TOPPINGS`).
- **`SaleRecord`**: `{id, timestamp, drinkId, drinkName, category, size: 'L'|'XL', toppings: string[], note?: string, quantity, unitPrice, totalPrice, orderCode, ticketIndex, ticketTotal, createdBy, orderStatus: 'ACTIVE'|'VOIDED', modifiedCount, lastModifiedAt, lastModifiedBy}`.
- **Công thức giá & Size (`computeDrinkOrderPricing`)**: `size === 'XL'` cộng `sizeLExtra`; đổi `includedToppings` cộng `Math.max(0, repPrice - origPrice)` và lưu `'Đổi: <Gốc>→<Mới>'`; topping mua thêm cộng nguyên giá.
- **6 Workflow & Bảo mật Role (`staff` vs `admin`)**:
  1. **Auth, RBAC & Chặn Cloud cho Nhân viên**: Admin thấy 5 tab (`0..4`) + khối `#gdriveSyncCard` (**Cloud Server & Database Google Drive**). Nhân viên chỉ thấy 2 tab (`0` POS, `2` Lịch sử chỉ xem & in) và bị ẩn/chặn hoàn toàn `#gdriveSyncCard`, `migrateAndSwitchGoogleDrive()`, `openGoogleDriveSetupGuide()`, `copyGoogleDriveScriptCode()`.
  2. **Đồng bộ Tài khoản 2 chiều & Chống hồi sinh (`__users_registry__`)**: Chỉ đẩy `users` + `replaceUsers: true` kèm `accounts.__users_registry__` (theo timestamp mới nhất) khi Admin tạo/đổi quyền/khoá/xoá tài khoản (`saveCreateStaffDialog`, `changeUserRole`, `toggleStaffActive`, `deleteStaffUser`). Sync 4 giây chạy cả khi đang ở màn hình Đăng nhập (`_triggerAutoSyncEvent`); `enforceActiveSessionUser()` tự động đăng xuất ngay khi tài khoản bị xoá/khoá hoặc cập nhật UI/ẩn `#gdriveSyncCard` ngay khi hạ quyền `admin → staff`.
  3. **Bán hàng & Giỏ**: Chọn món (`openCustomizeSheet`), `Size L`/`Size XL`, đổi topping, `#sheetNoteInput`, in từng ly `[i/N]`.
  4. **Đổi / Hủy đơn trong phiên (Plan 1)**: `openSessionOrdersSheet` → `openModifyOrderSheet` (`#modNoteInput`, `[ĐÃ SỬA LẦN n]`) / `openVoidOrderDialog` → `OrderAuditLog`.
  5. **Quản trị DB & Báo cáo (Admin)**: Tab 2 sửa/xóa dòng DB (`openAdminEditDbDialog`, `openAdminDeleteDbDialog`); Tab 3 tổng hợp & xóa đơn theo kỳ.
  6. **Cấu hình máy in per-account (`@username`) & Đồng bộ 4 giây**: `localStorage` ↔ `:8090` (`syncServerUrl`/`lanBridgeUrl` trong `getPrintBridgeCandidates`) ↔ Google Drive.

## 3. Chuẩn In Tem `50×30` (ANTECH AP3120USE, 203 DPI) & iPhone Shortcut
- **Geometry mặc định (`SPEC_SCHEMA_VERSION = 24`)**: `widthMm: 50, heightMm: 30, contentWMm: 44, contentHMm: 24` (`352×192 dots`), `gapMm: 2, feedMm: 8, leftOffsetMm: 22` (`leftOffsetMm` chỉ áp dụng ESC/POS).
- **TSPL (`build_tspl_packet`)**: Bắt buộc `SET TEAR ON`; căn giữa `bmp_x = (temW - contentW)//2`, `bmp_y = (temH - contentH)//2`. `formatTicketToppingsLine` giữ `'Đổi: A→B'` không thêm `+ `; `Note:` chỉ in (đậm + `_shrink_font`) khi `note.trim()` khác rỗng.
- **In Wi-Fi :9100 trên iPhone (`triggerIosShortcutPrint` + `openIosShortcutGuideDialog`)**: Gọi trực tiếp `shortcuts://run-shortcut?name=...` (KHÔNG dùng `x-callback-url` tránh nhảy về Safari). Phím tắt `POSprint` gồm 4 bước: `Bảng nhớ tạm` → `Nếu bắt đầu bằng python3` → `a-Shell mini Execute` → `Mở ứng dụng → POS Bán Nước` (để quay thẳng về App trên Màn hình chính).

## 4. Bản đồ File & Tọa độ Dòng Code Chính xác

### `web_preview/index.html` (`3,445` dòng)
| Dòng | Thành phần / Cụm hàm |
| :--- | :--- |
| `L16–218` | `<style>` (142 CSS rules `L16–159`) & static `<body>` shell (`L162–218`) |
| `L220–382` | Constants, `MENU_CATEGORIES` (7), `DEFAULT_DRINKS` (70), `DEFAULT_TOPPINGS` (13), `computeDrinkOrderPricing`, `DEFAULT_ADMIN` |
| `L383–500` | `state`, `PAPER_PRESETS`, `computeDefaultGeometry`, `isAdmin`, `USERS_REGISTRY_ACCOUNT_KEY` / `extractAuthoritativeUsers` / `scheduleRegistryRepairIfNeeded`, `serializePrinterConfig`, `applyAccountPrinterToState` |
| `L508–754` | `getPrintBridgeCandidates` (`L613`), `enforceActiveSessionUser` (`L628`), `absorbRemoteAccountPayload` (`L657`), `fetchAccountSettingsFromServer` (`L700`), `syncAccountSettingsToServer` (`L719`) |
| `L755–1044` | `syncWithGoogleDriveServer` (`L755`), `applySyncedDatabasePayload` (`L796`), `syncFullDatabaseWithServer` (`L855`), `loadStorage` (`L923`), `saveStorage` (`L994`) |
| `L1045–1373` | `handleLoginSubmit` (`L1045`), `render` (`L1173`), `renderLoginScreen` (`L1240`), Tab 0 POS (`L1257–1356`), Tab 1 Menu (`L1357–1373`) |
| `L1374–1704` | Tab 2 History & Admin DB (`L1374–1494`), Tab 3 Reports (`L1495–1694`), Tab 4 Staff Accounts (`L1607–1620`) |
| `L1705–2068` | Customize & Cart (`L1705–1842`), Plan 1 Audit (`L1843–1958`), Staff Dialog/CRUD (`L1959–2030`), Drink/Topping Dialogs (`L2040–2085`) |
| `L2174–2606` | `buildQrSvg` (`L2174`), `openInstallDialog` (`L2249`), `fetchPrintBridge` (`L2269`), `triggerIosShortcutPrint` (`L2425`), `openIosShortcutGuideDialog` (`L2484`) |
| `L2607–3445` | `renderClientTicketAndPacket` (`L2607`), `checkPrinterStatus` (`L2768`), `printOrderRecords` (`L2909`), `testPrint50x30` (`L3068`), `runIosOneTapPrint` (`L3139`), `renderModeConfigPanelHtml` (`L3277`), `renderPrinterDialogContent` (`L3301`), `migrateAndSwitchGoogleDrive` (`L3354`), `openGoogleDriveSetupGuide` (`L3400`), `openPrinterDialog` (`L3420`), `_triggerAutoSyncEvent` (`L3428`), `bootSync` (`L3432`) |

### `web_preview/usb_print_server.py` (`1,010` dòng), `google_drive_server.gs` (`244` dòng), `MainActivity.java` (`257` dòng)
- **`usb_print_server.py`**:
  - `L9–227`: Constants (`PORT = 8090`, `SPEC_SCHEMA_VERSION = 24`), mạng/USB/TCP helpers, `resolve_paper_geometry` (`L173`).
  - `L228–431`: GDI `render_ticket_bitmap` (`L253`), `save_preview_png` (`L397`), `build_escpos_packet` (`L409`), `build_tspl_packet` (`L425`).
  - `L432–770`: `normalize_printer_settings`, `_normalize_users_list` (`L459`), `_extract_users_from_registry_entry` (`L478`), `_load_account_settings_store_locked` (`L492`), `_merge_accounts_into_store` (`L557`), `_sync_local_db_with_gdrive` (`L584`), `scan_lan_printers` (`L687`), `_merge_shared_db_locked` (`L724`).
  - `L771–1010`: `PosPrintRequestHandler` (`_account_payload` `L800`, `_sync_payload` `L809`, `do_GET` `L826`, `do_POST` `L865`), `DualStackThreadingHTTPServer` (`L986`), `main` (`L994`).
- **`google_drive_server.gs`**: `getOrCreateFolder` (`L18`), `getOrCreateDbFile` (`L36`), `mergeAccountSettings` (`L87`), `mergeDatabase` (`L108`), `syncSpreadsheetSnapshot` (`L188`), `doGet` (`L218`), `doPost` (`L224`).
- **`android_apk_src/src/com/drinkpos/app/MainActivity.java`**: `handlePrintIntentIfPresent` (`L41`, `drinkpos://print`), `AndroidPosBridge` (`L60`).

## 5. Vận hành Bridge (`:8090`), Kiểm tra & Build APK
- **API `:8090`**: `GET/POST /api/account/settings`, `GET/POST /api/db/sync`, `GET/POST /api/gdrive/config`, `GET /api/printer/scan`, `GET /api/printer/status`, `POST /api/printer/print`, `POST /api/printer/raw`.
- **Kiểm tra trước khi giao**: `python -m py_compile web_preview/usb_print_server.py` | copy `.gs` sang `.js` tạm để `node --check` | chạy Node VM check mở hết dialog & test sync/rollback | build APK: toolchain tại `brain/<conv>/scratch/android_tools` (`aapt` → dùng lại `android_apk_src/bin/classes.dex` nếu Java không đổi, else ecj+`dx` không Java 8 lambda → `zipalign -f 4` → `java -jar apksigner.jar sign` với `drinkpos-release.jks`), copy `assets/index.html` từ `web_preview/index.html` trước khi build.

## 6. Bảng Lỗi Đặc thù & Cách tránh
| Lỗi / Bẫy | Cách tránh |
| :--- | :--- |
| Tài khoản đã xoá sống lại khi reload / do live `.gs` cũ | Chỉ gửi `users` khi `replaceUsers: true`; lưu registry chuẩn tại `accounts.__users_registry__` với timestamp mới nhất và auto-repair `db.users` nếu lệch. |
| Nhân viên thấy link Google Drive / Sheets | Chỉ render `#gdriveSyncCard` khi `isAdmin()`; chặn đầu hàm `migrateAndSwitchGoogleDrive`/`openGoogleDriveSetupGuide`; auto-ẩn ngay trong `enforceActiveSessionUser` nếu hạ quyền. |
| In trên iPhone xong bị bật về Safari | Trong `triggerIosShortcutPrint`, chỉ dùng `shortcuts://run-shortcut?name=...` (bỏ `x-callback-url` / `x-success`) và thêm tác vụ `Mở ứng dụng → POS Bán Nước` ở cuối Phím tắt. |
| GDI `render_ticket_bitmap` mất nét/rác ảnh | Sau `_shrink_font`, bắt buộc gọi lại `SelectObject(hdc, hbmp)` trước khi đọc DIB bits. |
| Máy AP3120USE không dừng đúng mép xé `50x30` | `build_tspl_packet` luôn bật `SET TEAR ON`, `gapMm: 2`; `BITMAP` căn giữa `(temW - contentW)//2, (temH - contentH)//2` (không dùng `leftOffsetMm: 22` cho TSPL). |
| In thừa `+ ` trước `'Đổi: A→B'` hoặc `Note:` rỗng | Giữ `'Đổi: A→B'` không thêm `+ `; chỉ vẽ `Note:` khi `note.trim()` khác rỗng. |
| Build APK fail `dx --dex` / `node --check` lỗi `.gs` | Không dùng Java 8 lambda trong `MainActivity.java`; copy `.gs` sang `.js` tạm trước `node --check`. |
| Lỗi `${...}` / PowerShell / `.bat` / Bảo mật | Chạy Node VM test mở mọi dialog; PowerShell dùng pipe heredoc; giữ `:___POWERSHELL_BELOW___` (0 `REM`); không lưu/hiện mật khẩu & không tự deploy. |
