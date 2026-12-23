# MEMORY — POS Bán Nước (`v24.31`)

> Đọc file này trước khi làm việc để nắm trọn kiến trúc, quy tắc và tọa độ dòng code chính xác (0 comments) mà không cần đọc lại toàn bộ codebase.

## 0. Quy tắc Bắt buộc
1. **Không tự deploy**: Tuyệt đối không tự `git commit`, `git push`, hay push `gh-pages` trừ khi người dùng yêu cầu rõ.
2. **Kiểm tra Node VM trước khi deploy**: Bắt buộc chạy Node VM mở toàn bộ dialog từ `web_preview/index.html` để bắt lỗi cú pháp/template literal `${...}` ẩn.
3. **Test local trước**: Luôn mở qua `http://127.0.0.1:8090/index.html?dev=<n>`, không test trực tiếp bằng `file:///`.
4. **Restart bridge sau sửa Python**: Sau mọi chỉnh sửa `web_preview/usb_print_server.py`, restart tiến trình Python đang chạy cổng `:8090`.
5. **Phân biệt giao thức in**: `TSPL` cho tem nhãn bóc dán (`50x30`); `ESC/POS` cho bill cuộn liên tục (`58mm`/`80mm`).
6. **Kiểm tra syntax**: Chạy `python -m py_compile` cho `.py` và `node --check` cho JS (copy `.gs` sang `.js` tạm trong `scratch/` trước khi `node --check`).
7. **Schema khổ giấy**: Phải tăng `SPEC_SCHEMA_VERSION` (hiện `= 24`) nếu thay đổi thông số khổ giấy mặc định.
8. **Quy trình deploy (chỉ khi được yêu cầu)** & **Bảo mật**: Bump `CACHE_NAME` trong `sw.js`, rebuild `POS_Ban_Nuoc.apk` nếu sửa HTML/bridge/version, push `main` + `gh-pages`. Tuyệt đối không ghi mật khẩu vào `MEMORY.md`, tài liệu hoặc câu trả lời.

## 1. Kiến trúc & Trạng thái hiện tại
- **Phiên bản**: Web PWA `v24.31` (Service Worker `drink-pos-pwa-v24-31`), Android APK `POS_Ban_Nuoc.apk` `v2.6.4` (`versionCode="12"`), `SPEC_SCHEMA_VERSION = 24`. Deploy: `main` + `gh-pages` (gh-pages phẳng từ `web_preview/`, giữ `bridge_config.json` do bridge tự publish). Root Admin = `admin_l`, `admin` cũ chuyển thành `staff`, có tính năng Đổi mật khẩu (chỉ Admin), Tab 2 Nhân viên chỉ xem & sửa 10 đơn gần nhất (ẩn số ly/doanh thu, cấm xoá).
- **Kiến trúc 3 tầng**:
  - **Client**: `web_preview/index.html` (PWA offline-first `localStorage`, Canvas preview/renderer) & Android WebView APK `MainActivity.java` (`@JavascriptInterface AndroidPosBridge`, `drinkpos://print`).
  - **Local Bridge (`:8090`)**: `web_preview/usb_print_server.py` (DualStack HTTP IPv4/IPv6, Win32 raw USB `VID_0FE6&PID_811E` / TCP `:9100`, GDI bitmap renderer, lưu cục bộ DB & config máy in per-account).
  - **Cloud Sync**: `web_preview/google_drive_server.gs` (Google Apps Script lưu JSON Drive + snapshot 4 tab Google Sheets: `Don_Hang`, `Nhat_Ky_Audit`, `Menu_Gia`, `Nhan_Vien`).

## 2. Mô hình Dữ liệu, Phân Quyền & Đồng bộ Tài khoản
- **`DrinkItem`**: `{id, name, category, basePrice, sizeLExtra, hasToppings, includedToppings?: string[]}` (`70` món / `7` danh mục `MENU_CATEGORIES`, `12` món pre-seed `DEFAULT_INCLUDED_TOPPINGS_BY_DRINK_ID`, `13` topping `DEFAULT_TOPPINGS`).
- **`SaleRecord`**: `{id, timestamp, drinkId, drinkName, category, size: 'L'|'XL', toppings: string[], note?: string, quantity, unitPrice, totalPrice, orderCode, ticketIndex, ticketTotal, createdBy, orderStatus: 'ACTIVE'|'VOIDED', modifiedCount, lastModifiedAt, lastModifiedBy}`.
- **Tính năng `v24.31`**: (1) **Đơn gộp trong Lịch sử DB (chỉ Admin)**: `saveCartToDatabase()` gắn chung `orderGroupId` khi giỏ có >1 món; Admin thấy thẻ `.order-group-card` nổi bật (nền vàng cam nhạt gradient, viền cam đậm `#d97706`, badge `ĐƠN GỘP • N món • M ly`, tổng tiền, khách, thanh toán, tóm tắt món, nút `Xem chi tiết ›`); bấm vào mở popup `openOrderGroupDialog(groupId)` hiện banner tổng + danh sách cuộn từng món chi tiết (`renderHistoryItemCardHtml(r, 'GRP:' + gid)`) với nút In/Sửa/Xoá (`returnFromDbSubDialog` quay lại popup sau khi lưu/huỷ sửa hoặc xoá). (2) **Chọn mỗi topping nhiều lần**: `extraToppingIds` / `toppingIds` chuyển từ `Set` sang map `{[id]: qty}`; cả 3 màn (`renderCustomizeSheet`, `renderModifyOrderSheet`, `renderAdminEditDbDialog`) dùng stepper `- [qty] +` (`renderExtraToppingStepperHtml`); `formatTicketToppingsLine` (JS) & `_format_ticket_toppings_line` (Python) gộp thành `+ Tên xN`. Phần `Đổi:` vẫn giữ 1-1. (3) **Bộ lọc ngày Lịch sử DB (chỉ Admin)** mặc định **"Hôm nay"** (`historyFromDate` / `historyToDate` + nút `Hôm nay` / `Tất cả`). **Nhân viên giữ nguyên 100%** (10 đơn/món gần nhất, không lọc ngày, không gom khối, không xoá). (4) **Ẩn badge đỏ `#historyBadge`** trên nút DB cho cả Admin và Nhân viên.
- **Công thức giá & Size (`computeDrinkOrderPricing`)**: `size === 'XL'` cộng `sizeLExtra`; đổi `includedToppings` cộng `Math.max(0, repPrice - origPrice)` và lưu `'Đổi: <Gốc>→<Mới>'`; topping mua thêm nhân theo số lượng `qty`.
- **6 Workflow & Bảo mật Role (`staff` vs `admin`)**:
  1. **Auth, RBAC, Admin gốc `@admin_l` & Đổi mật khẩu**: `ROOT_ADMIN_USERNAME = 'admin_l'`; `normalizeUsersArrayClient()` & `_normalize_users_list()` tự động hạ tài khoản `admin` cũ xuống `staff` (`demotedToStaff: true`) và giữ `@admin_l` làm Admin gốc. Admin thấy 5 tab (`0..4`), `#gdriveSyncCard` (**Cloud Server & Database Google Drive**), và nút `Đổi MK` (`openChangePasswordDialog`/`saveChangePasswordDialog`) trên mọi tài khoản; Nhân viên chỉ thấy 2 tab (`0, 2`) và bị ẩn/chặn hoàn toàn Cloud Drive, Tab 4 và đổi mật khẩu.
  2. **Đồng bộ Tài khoản 2 chiều & Chống hồi sinh (`__users_registry__`)**: Chỉ đẩy `users` + `replaceUsers: true` kèm `accounts.__users_registry__` khi Admin tạo/đổi quyền/đổi MK/khoá/xoá tài khoản (`saveCreateStaffDialog`, `saveChangePasswordDialog`, `changeUserRole`, `toggleStaffActive`, `deleteStaffUser`). Sync 4s chạy cả ở màn hình Đăng nhập (`_triggerAutoSyncEvent`); `enforceActiveSessionUser()` tự động đăng xuất ngay khi tài khoản bị xoá, khoá, hoặc bị đổi mật khẩu, và ẩn `#gdriveSyncCard` ngay khi hạ quyền `admin → staff`.
  3. **Bán hàng & Giỏ**: Chọn món (`openCustomizeSheet`), `Size L`/`Size XL`, đổi topping, `#sheetNoteInput`, in từng ly `[i/N]`.
  4. **Đổi / Hủy đơn trong phiên (Plan 1)**: `openSessionOrdersSheet` → `openModifyOrderSheet` (`#modNoteInput`, `[ĐÃ SỬA LẦN n]`) / `openVoidOrderDialog` → `OrderAuditLog`.
  5. **Sửa/Xoá DB phải lưu vết (v24.30)**: `openAdminEditDbDialog`/`renderAdminEditDbDialog` chọn món–size–đường–đá–topping **từ menu** (không gõ tay), tự tính giá bằng `computeDrinkOrderPricing` (`priceMode auto/manual`, nút "Dùng giá tự tính"/"Sửa giá tay"); mỗi lần Lưu sinh 1 log `actionType: ADMIN_EDIT` (oldSummary/newSummary/amountDiff/reason/recipe). Xoá 1 đơn hoặc cả kỳ gọi `removeSalesRecordsByIds(idSet, reason)` → sinh log `actionType: DELETE` + thêm id vào `deletedSaleIds`. Cả `ADMIN_EDIT` và `DELETE` **không bị** bộ lọc tombstone xoá (`isAuditLogRetained`, `mergeDatabase` .gs, `_merge_shared_db_locked` Python) và hiện thẻ trong Tab 2 "Sửa/Huỷ/Xoá" + sheet `Nhat_Ky_Audit` (thêm cột "Thời gian tạo đơn gốc").
  6. **Quản trị DB & Báo cáo (Tab 2 & Tab 3)**: Admin ở Tab 2 thấy toàn bộ đơn, `Số ly hiệu lực`, `Doanh thu thực`, và In/Sửa/Xoá; Nhân viên ở Tab 2 chỉ thấy tối đa **10 đơn gần nhất** (`renderHistoryScreen`, badge `updateBadge` tối đa `10`), **ẩn** `Số ly hiệu lực`/`Doanh thu thực`/`.audit-banner`, có quyền **In & Sửa** (`canEditDbRecord` giới hạn trong 10 đơn gần nhất) và **cấm Xoá** (`openAdminDeleteDbDialog` chỉ dành cho Admin). Tab 3 chỉ Admin.
  7. **Cấu hình máy in per-account (`@username`) & Đồng bộ 4 giây**: `localStorage` ↔ `:8090` (`syncServerUrl`/`lanBridgeUrl` trong `getPrintBridgeCandidates`) ↔ Google Drive.

### Quy tắc tính Báo cáo (v24.30)
- **Một nguồn duy nhất**: `inRangeActiveAll` (đơn `ACTIVE` trong `[Từ ngày 00:00, Đến ngày 23:59:59]`, lọc kỳ nếu có) → KPI, TM/CK, bảng nhân viên, Top món đều tính từ list này; `aggregateReportsInRange` chỉ dùng cho biểu đồ/so sánh và tự tạo bucket khi thiếu (không `continue`).
- **Ngày không hợp lệ** (`Từ > Đến` hoặc input rỗng): `parseLocalDate` trả `Invalid Date`, `aggregateReportsInRange` trả `[]`, UI hiện banner đỏ cảnh báo thay vì số 0 im lặng.
- **Đơn VOIDED luôn bị loại** khỏi mọi con số doanh thu/ly/đơn.
- "Giảm trừ" = tổng `amountDiff < 0` của log `VOID` + `DELETE` (**không** tính `ADMIN_EDIT`, vì đơn sửa vẫn ACTIVE và số mới đã phản ánh trong báo cáo).

## 3. Chuẩn In Tem `50×30` (ANTECH AP3120USE, 203 DPI) & iPhone Shortcut
- **Geometry mặc định (`SPEC_SCHEMA_VERSION = 24`)**: `widthMm: 50, heightMm: 30, contentWMm: 44, contentHMm: 24` (`352×192 dots`), `gapMm: 2, feedMm: 8, leftOffsetMm: 22` (`leftOffsetMm` chỉ áp dụng ESC/POS).
- **TSPL (`build_tspl_packet`)**: Bắt buộc `SET TEAR ON`; căn giữa `bmp_x = (temW - contentW)//2`, `bmp_y = (temH - contentH)//2`. `formatTicketToppingsLine` giữ `'Đổi: A→B'` không thêm `+ `; `Note:` chỉ in (đậm + `_shrink_font`) khi `note.trim()` khác rỗng.
- **In Wi-Fi :9100 trên iPhone (`triggerIosShortcutPrint` + `openIosShortcutGuideDialog`)**: Gọi trực tiếp `shortcuts://run-shortcut?name=...` (KHÔNG dùng `x-callback-url` tránh nhảy về Safari). Phím tắt `POSprint` gồm 4 bước: `Bảng nhớ tạm` → `Nếu bắt đầu bằng python3` → `a-Shell mini Execute` → `Mở ứng dụng → POS Bán Nước` (để quay thẳng về App trên Màn hình chính).

## 4. Bản đồ File & Tọa độ Dòng Code Chính xác

### `web_preview/index.html` (`3,814` dòng)
| Dòng | Thành phần / Cụm hàm |
| :--- | :--- |
| `L16–234` | `<style>` (gồm `.order-group-*`, `.order-group-popup-*`, `.top-stepper-*`) & static `<body>` shell (`#historyBadge` ẩn) |
| `L236–416` | Constants, `MENU_CATEGORIES` (7), `DEFAULT_DRINKS` (70), `DEFAULT_TOPPINGS` (13), `parseToppingEntryQty` / `formatTicketToppingsLine` (`L319`), `computeDrinkOrderPricing` (`L370`), `renderExtraToppingStepperHtml` (`L396`), `ROOT_ADMIN_USERNAME`, `normalizeUsersArrayClient` |
| `L1084` | `updateBadge()` (luôn ẩn `#historyBadge`) |
| `L1482–1640` | `returnFromDbSubDialog` (`L1482`), `openOrderGroupDialog` (`L1495`), `renderHistoryItemCardHtml` (`L1510`), `renderHistoryScreen` (`L1521`, Admin filter ngày + thẻ đơn gộp mở popup), `openAdminEditDbDialog` (`L1617`) |
| `L2071–2215` | `renderCustomizeSheet` (`L2071`), `saveCartToDatabase` (`L2153`, gắn `orderGroupId`), `renderModifyOrderSheet` (`L2193`) |

### `web_preview/usb_print_server.py` (`1,048` dòng), `google_drive_server.gs` (`244` dòng), `MainActivity.java` (`257` dòng)
- **`usb_print_server.py`**:
  - `L1–229`: Imports (gồm `re`), Constants (`PORT = 8090`, `SPEC_SCHEMA_VERSION = 24`, `ROOT_ADMIN_USERNAME = 'admin_l'`), mạng/USB/TCP helpers, `resolve_paper_geometry`.
  - `L230–450`: `_format_ticket_toppings_line` (`L247`, gộp `xN`), GDI `render_ticket_bitmap`, `save_preview_png`, `build_escpos_packet`, `build_tspl_packet`.
  - `L434–791`: `normalize_printer_settings`, `_normalize_users_list` (`L461`), `_load_account_settings_store_locked` (`L509`), `_merge_accounts_into_store` (`L574`), `_sync_local_db_with_gdrive` (`L601`), `scan_lan_printers`, `_merge_shared_db_locked`.
  - `L792–1031`: `PosPrintRequestHandler` (`do_GET`, `do_POST`), `DualStackThreadingHTTPServer`, `main`.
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
