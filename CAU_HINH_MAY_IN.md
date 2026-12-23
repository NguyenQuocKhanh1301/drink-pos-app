# Cấu Hình Máy In Hệ Thống POS Bán Nước (`SPEC_SCHEMA_VERSION = 24`)

## 1. Thông Số Phần Cứng Máy In (`HARDWARE_SPECS`)

| Thông số | Giá trị chuẩn | Ghi chú |
| :--- | :--- | :--- |
| **Model máy in** | `ANTECH AP3120USE` | Máy in nhiệt tem nhãn / hóa đơn 2 chế độ |
| **Driver Windows** | `Anviet RP3xx Series` | Dùng khi cắm cáp USB vào PC Windows |
| **USB VID / PID** | `VID_0FE6&PID_811E` | GUID lớp USB Print: `{28d78fad-5a12-11d1-ae5b-0000f803a8c2}` |
| **Độ phân giải (DPI)** | `203 × 203 DPI` | Tương đương **`8 dots/mm`** |
| **Khổ đầu in (`headWidthMm`)** | `80 mm` | Hỗ trợ khổ giấy vật lý `20 – 82 mm` |
| **Tốc độ in (`maxSpeed`)** | `125 – 150 mm/s` | Tốc độ kéo giấy tối đa |
| **Ngôn ngữ lệnh hỗ trợ** | `TSPL`, `ESC/POS` | `TSPL` = tem decal bóc dán; `ESC/POS` = bill cuộn liên tục |
| **Chiều cao dải ảnh ESC/POS** | `24 rows` (`stripRows`) | Cắt dải bitmap khi gửi lệnh `GS v 0` |

---

## 2. Cấu Hình Kết Nối Mạng & Local Bridge

| Hạng mục | Giá trị hiện tại | Mô tả |
| :--- | :--- | :--- |
| **IP máy in Wi-Fi / LAN (`lanIp`)** | `192.168.1.111` | Địa chỉ IP tĩnh của máy in trong mạng nội bộ |
| **Cổng máy in (`lanPort`)** | `9100` | Giao thức RAW TCP Socket (`tcp://192.168.1.111:9100`) |
| **Cổng Local Print Bridge (`PORT`)** | `8090` | Server Python [usb_print_server.py](file:///C:/Users/Pro%20One%20Laptop/.gemini/antigravity/scratch/drink_pos_app/web_preview/usb_print_server.py) (DualStack IPv4/IPv6) |
| **URL Local trên máy chủ PC** | `http://127.0.0.1:8090` | URL LAN gần nhất trong [bridge_config.json](file:///C:/Users/Pro%20One%20Laptop/.gemini/antigravity/scratch/drink_pos_app/web_preview/bridge_config.json): `http://192.168.10.226:8090` |

### 3 Chế độ kết nối (`connectionMode` — lưu riêng theo từng `@username`)
- **`LAN_DIRECT`**: Kết nối trực tiếp tới máy in qua Wi-Fi / LAN TCP cổng `9100`.
- **`USB`**: Kết nối trực tiếp qua cáp USB (Win32 Raw USB trên Windows, USB OTG trên APK Android, hoặc WebUSB trên Chrome/Edge máy tính).
- **`NONE`**: Không in trên thiết bị/tài khoản này (chỉ lưu đơn & đồng bộ Cloud).

---

## 3. Cấu Hình Chuẩn Tem Trà Sữa `50x30` (Mặc Định)

```json
{
  "schemaVersion": 24,
  "connectionMode": "LAN_DIRECT",
  "lanIp": "192.168.1.111",
  "lanPort": 9100,
  "command": "TSPL",
  "paperSize": "50x30",
  "tsplInvert": true,
  "autoPrint": true,
  "iosPrintMethod": "SHORTCUT",
  "iosShortcutName": "POSprint",
  "androidWebMethod": "APK_BRIDGE",
  "customSpecs": null
}
```

### Kích thước hình học chi tiết của khổ `50x30` ở `203 DPI` (`8 dots/mm`)
- **Khổ tem vật lý (`widthMm × heightMm`)**: `50 × 30 mm` (`400 × 240 dots`)
- **Vùng in thực tế (`contentWMm × contentHMm`)**: `44 × 24 mm` (**`352 × 192 dots`**, bội số của 8)
- **Tọa độ căn giữa TSPL (`bmp_x, bmp_y`)**: `(24, 24)` dots (`3 mm` lề mỗi cạnh)
- **Khe hở giữa 2 tem (`gapMm`)**: `2 mm` (`16 dots`)
- **Bước đẩy giấy mặc định (`defaultFeedMm` / `feedMm`)**: `8 mm` (`64 dots`, bằng `(30 - 24) + 2 mm`)
- **Lề trái ESC/POS (`leftOffsetMm`)**: `22 mm` (`176 dots` = `22 bytes` đệm trắng bên trái — **chỉ áp dụng khi dùng `ESC/POS`**, không áp dụng cho `TSPL`)
- **Đảo bit TSPL (`tsplInvert`)**: `true` (bật mặc định; nếu in ra tem trắng trơn thì tắt, nếu ra đen kịt thì bật lại)

---

## 4. Bảng Toàn Bộ Khổ Giấy Hỗ Trợ (`PAPER_PRESETS`)

| Mã khổ | Tên hiển thị | Khổ giấy (mm) | Vùng in (mm) | Vùng in (dots) | Lề trái ESC/POS | Bước đẩy (`feedMm`) | Khe hở (`gapMm`) | Loại giấy |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`50x30`** | Tem 50 x 30 mm (Chuẩn Sapo trà sữa) | `50 × 30` | `44 × 24` | `352 × 192` | `22 mm` | `8 mm` | `2 mm` | Tem nhãn (`TSPL`) |
| **`40x30`** | Tem 40 x 30 mm (Tem nhỏ) | `40 × 30` | `34 × 14` | `272 × 112` | `27 mm` | `18 mm` | `2 mm` | Tem nhãn (`TSPL`) |
| **`50x40`** | Tem 50 x 40 mm (Tem lớn) | `50 × 40` | `44 × 24` | `352 × 192` | `22 mm` | `18 mm` | `2 mm` | Tem nhãn (`TSPL`) |
| **`35x22`** | Tem 35 x 22 mm (Tem giá/mã) | `35 × 22` | `30 × 10` | `240 × 80` | `29 mm` | `14 mm` | `2 mm` | Tem nhãn (`TSPL`) |
| **`K58`** | Bill cuộn 58 mm (K58 liên tục) | `58 × 45` | `54 × 45` | `432 × 360` | `14 mm` | `6 mm` | `0 mm` | Bill cuộn (`ESC/POS`) |
| **`K80`** | Bill cuộn 80 mm (K80 liên tục) | `72 × 50` | `68 × 50` | `544 × 400` | `0 mm` | `6 mm` | `0 mm` | Bill cuộn (`ESC/POS`) |

> [!IMPORTANT]
> Giới hạn an toàn khi chỉnh tay thông số (`customSpecs`): `DPI` `100–600`, khổ đầu in `20–120 mm`, vùng in rộng `15–80 mm` (`120–640 dots`), vùng in cao `10–150 mm` (`80–1200 dots`), lề trái `0–35 mm` (`0–320 dots`), bước đẩy `0–50 mm` (`0–500 dots`), khe hở `0–20 mm`.

---

## 5. Cấu Trúc Gói Lệnh In Raw (`TSPL` & `ESC/POS`)

### 5.1. Lệnh `TSPL` (Chuẩn cho tem bóc dán `50x30`)
```text
SIZE 50 mm,30 mm
GAP 2 mm,0 mm
SET TEAR ON
DIRECTION 1
REFERENCE 0,0
CLS
BITMAP 24,24,44,192,0,<67584_bit_bitmap_bytes>
PRINT 1,1
```
- `SET TEAR ON` kết hợp `GAP 2 mm,0 mm` giúp máy ANTECH AP3120USE tự nhận rãnh tem và đẩy đúng mép răng cưa xé giấy.
- `44` là số byte mỗi dòng ngang (`352 dots / 8 = 44 bytes`), `192` là chiều cao tính theo dots.

### 5.2. Lệnh `ESC/POS`
- Khởi tạo máy: `ESC @` (`1B 40`).
- Cắt ảnh thành từng dải cao tối đa `24 dots`, chèn `offsetDots / 8` byte `0x00` bên trái rồi gửi raster `GS v 0` (`1D 76 30 00 <widthBytes_uint16LE> <stripHeight_uint16LE>`).
- Kết thúc tem nhãn (`isLabel = true`): gửi `GS FF` (`1D 0C`) để tìm khe tem (kèm `ESC J <n>` nếu chỉnh tay `extraFeedDots > 0`).
- Kết thúc bill cuộn (`isLabel = false`): đẩy 3 dòng và cắt giấy `1B 64 03 1D 56 42 00`.

---

## 6. Cấu Hình In Theo Thiết Bị

### A. Máy tính Windows
- Chạy [Cai_Quyen_May_In_Windows.bat](file:///C:/Users/Pro%20One%20Laptop/.gemini/antigravity/scratch/drink_pos_app/web_preview/Cai_Quyen_May_In_Windows.bat) (cài đặt lần đầu 1 chạm) hoặc [start_print_server.vbs](file:///C:/Users/Pro%20One%20Laptop/.gemini/antigravity/scratch/drink_pos_app/web_preview/start_print_server.vbs) để chạy nền `usb_print_server.py` ở cổng `8090`.
- Hỗ trợ in cả qua cáp **USB** (`VID_0FE6&PID_811E`) lẫn **Wi-Fi / LAN** (`192.168.1.111:9100`), hoặc ghép trực tiếp qua **WebUSB** trên Chrome/Edge.

### B. Điện thoại / Máy tính bảng Android
- **Khuyên dùng**: Cài [POS_Ban_Nuoc.apk](file:///C:/Users/Pro%20One%20Laptop/.gemini/antigravity/scratch/drink_pos_app/POS_Ban_Nuoc.apk) — dùng `AndroidPosBridge` in thẳng ra `192.168.1.111:9100` hoặc cáp **USB OTG** độc lập không cần bật PC.
- **Mở từ Chrome Android**: Chọn `androidWebMethod = APK_BRIDGE` (gọi scheme `drinkpos://print?...` sang APK) hoặc `SYSTEM_PRINT`.

### C. iPhone / iPad (iOS — In thẳng Wi-Fi `:9100`)
- App gọi URL: `shortcuts://run-shortcut?name=POSprint` (đã bỏ `x-callback-url` để không bị bật sang Safari).
- Cài app **a-Shell mini** (hoặc **a-Shell**) trên App Store và tạo Phím tắt tên đúng **`POSprint`** (phân biệt chữ hoa/thường) gồm **4 tác vụ**:
  1. **Bảng nhớ tạm** (*Get Clipboard*)
  2. **Nếu** (*If*) → *Bảng ghi nhớ* **bắt đầu bằng** `python3`
  3. Bên trong nhánh Nếu: **Execute** của *a-Shell mini* (ô lệnh chọn biến *Bảng ghi nhớ*; `Open the app to execute the commands?` → **Yes**; tắt *Keep going after an error* và *Hiển thị khi chạy*)
  4. Ngay dưới Execute (bên trong nhánh Nếu): **Mở ứng dụng** (*Open App*) → chọn **`POS Bán Nước`** (để in xong quay thẳng về App trên Màn hình chính).

---

## 7. Trạng Thái Cấu Hình Đang Lưu Theo Từng Tài Khoản

Dữ liệu đọc từ `web_preview/pos_account_settings.json` trên máy hiện tại:

| Tài khoản | Chế độ (`connectionMode`) | Địa chỉ IP : Port | Lệnh in (`command`) | Khổ giấy | Tự động in | Tên Shortcut iOS | Ghi chú kiểm tra |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| *(Mặc định server)* | `LAN_DIRECT` | `192.168.1.111:9100` | `TSPL` | `50x30` | Bật | `POSprint` | Chuẩn tem decal |
| `@admin_l` | `NONE` | `192.168.1.111:9100` | `TSPL` | `50x30` | Bật | `POSprint` | Đang để **Không in** (`NONE`) |
| `@admin_k` | `LAN_DIRECT` | `192.168.1.111:9100` | `TSPL` | `50x30` | Bật | `POSprint` | Chuẩn |
| `@admin` | `LAN_DIRECT` | `192.168.1.111:9100` | `TSPL` | `50x30` | Bật | `POSPrint` | Lưu ý chữ `P` hoa ở `POSPrint` trên iPhone |
| `@huong` | `LAN_DIRECT` | `192.168.1.111:9100` | `TSPL` | `50x30` | Bật | `POSprint` | Chuẩn |
| `@huongln` | `LAN_DIRECT` | `192.168.1.111:9100` | `TSPL` | `50x30` | Bật | `POSprint` | Chuẩn |
| `@nva` | `LAN_DIRECT` | `192.168.1.111:9100` | `TSPL` | `50x30` | Bật | `POSprint` | Chuẩn |
| `@nvb` | `LAN_DIRECT` | `192.168.1.111:9100` | `TSPL` | `50x30` | Bật | `POSprint` | Chuẩn |
| `@oanh` | `LAN_DIRECT` | `192.168.1.111:9100` | `TSPL` | `50x30` | Bật | `POSprint` | Chuẩn |
| `@thy` | `LAN_DIRECT` | `192.168.1.111:9100` | `TSPL` | `50x30` | Bật | `POSprint` | Chuẩn |
| `@vi` | `LAN_DIRECT` | `192.168.1.111:9100` | `TSPL` | `50x30` | Bật | `POSprint` | Chuẩn |
| `@xanhxao` | `LAN_DIRECT` | `192.168.1.111:9100` | `TSPL` | `50x30` | Bật | `POSprint` | Chuẩn |
| `@nv01` | `LAN_DIRECT` | `192.168.1.111:9100` | **`ESCPOS`** | `50x30` | Bật | `POSprint` | Đang để `ESCPOS` (nên đổi sang `TSPL` nếu in tem dán) |
| `@nv1` | `LAN_DIRECT` | `192.168.1.111:9100` | **`ESCPOS`** | `50x30` | Bật | `POSprint` | Đang để `ESCPOS` (nên đổi sang `TSPL` nếu in tem dán) |
