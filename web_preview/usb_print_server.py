from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse
from urllib.request import Request as UrlRequest, urlopen
import base64, ctypes, functools, json, os, re, socket, struct, subprocess, sys, tempfile, threading, winreg, zlib
from ctypes import wintypes

PORT = 8090
WEB_DIR = os.path.dirname(os.path.abspath(__file__))
PREVIEW_PNG_PATH = os.path.join(WEB_DIR, 'last_printed_50x30.png')
ACCOUNT_SETTINGS_PATH = os.path.join(WEB_DIR, 'pos_account_settings.json')
SHARED_DB_PATH = os.path.join(WEB_DIR, 'pos_shared_db.json')
BRIDGE_CONFIG_PATH = os.path.join(WEB_DIR, 'bridge_config.json')
DEFAULT_GDRIVE_SERVER_URL = 'https://script.google.com/macros/s/AKfycbynlrFH1hHk8kFoRZ6wRDiEayYG8w6QlKyzx9XuR0UImyMZ0H6q09-IaKyIGJtQEn5t/exec'
SPEC_SCHEMA_VERSION = 24
ROOT_ADMIN_USERNAME = 'admin_l'
DEFAULT_ROOT_ADMIN = {'id': 'admin-l-default', 'username': 'admin_l', 'password': 'linh@1303', 'displayName': 'Quản trị viên', 'role': 'admin', 'isActive': True, 'createdAt': '2026-01-01T00:00:00+07:00'}
SETTINGS_LOCK, SHARED_DB_LOCK = threading.Lock(), threading.Lock()
BRIDGE_PUBLISH_LOCK, GDRIVE_SYNC_LOCK = threading.Lock(), threading.Lock()
_SUBPROCESS_FLAGS = getattr(subprocess, 'CREATE_NO_WINDOW', 0) if os.name == 'nt' else 0
DOTS_PER_MM = 8
DEFAULT_PRINTER_SETTINGS = {'connectionMode': 'NONE', 'lanIp': '192.168.1.111', 'lanPort': 9100, 'iosPrintMethod': 'SHORTCUT', 'iosShortcutName': 'POSprint', 'androidWebMethod': 'APK_BRIDGE', 'autoPrint': True, 'command': 'TSPL', 'paperSize': '50x30', 'tsplInvert': True, 'customSpecs': None}
HARDWARE_SPECS = {'model': 'ANTECH AP3120USE', 'driverName': 'Anviet RP3xx Series', 'usbVidPid': 'VID_0FE6&PID_811E', 'dpi': 203, 'dotsPerMm': DOTS_PER_MM, 'headWidthMm': 80, 'supportedWidthsMm': '20 - 82 mm', 'maxSpeed': '125 - 150 mm/s', 'supportedCommands': ['ESCPOS', 'TSPL'], 'stripRows': 24}
PAPER_PRESETS = {
    '50x30': {'label': 'Tem 50 x 30 mm (Chuẩn Sapo trà sữa)', 'widthMm': 50, 'heightMm': 30, 'contentWMm': 44, 'contentHMm': 24, 'leftOffsetMm': 22, 'feedMm': 8, 'gapMm': 2, 'isLabel': True},
    '40x30': {'label': 'Tem 40 x 30 mm (Tem nhỏ)', 'widthMm': 40, 'heightMm': 30, 'contentWMm': 34, 'contentHMm': 14, 'leftOffsetMm': 27, 'feedMm': 18, 'gapMm': 2, 'isLabel': True},
    '50x40': {'label': 'Tem 50 x 40 mm (Tem lớn)', 'widthMm': 50, 'heightMm': 40, 'contentWMm': 44, 'contentHMm': 24, 'leftOffsetMm': 22, 'feedMm': 18, 'gapMm': 2, 'isLabel': True},
    '35x22': {'label': 'Tem 35 x 22 mm (Tem giá/mã)', 'widthMm': 35, 'heightMm': 22, 'contentWMm': 30, 'contentHMm': 10, 'leftOffsetMm': 29, 'feedMm': 14, 'gapMm': 2, 'isLabel': True},
    'K58': {'label': 'Bill cuộn 58 mm (K58 liên tục)', 'widthMm': 58, 'heightMm': 45, 'contentWMm': 54, 'contentHMm': 45, 'leftOffsetMm': 14, 'feedMm': 6, 'gapMm': 0, 'isLabel': False},
    'K80': {'label': 'Bill cuộn 80 mm (K80 liên tục)', 'widthMm': 72, 'heightMm': 50, 'contentWMm': 68, 'contentHMm': 50, 'leftOffsetMm': 0, 'feedMm': 6, 'gapMm': 0, 'isLabel': False},
}
USBPRINT_CLASS_GUID = '{28d78fad-5a12-11d1-ae5b-0000f803a8c2}'
GENERIC_WRITE, FILE_SHARE_READ, FILE_SHARE_WRITE, OPEN_EXISTING = 0x40000000, 1, 2, 3
INVALID_HANDLE_VALUE = ctypes.c_void_p(-1).value
DT_LEFT, DT_RIGHT, DT_WORDBREAK, DT_SINGLELINE, DT_CALCRECT, DT_NOPREFIX, DT_END_ELLIPSIS = 0x0, 0x2, 0x10, 0x20, 0x400, 0x800, 0x8000
kernel32, user32, gdi32 = ctypes.WinDLL('kernel32', use_last_error=True), ctypes.WinDLL('user32', use_last_error=True), ctypes.WinDLL('gdi32', use_last_error=True)
class BITMAPINFOHEADER(ctypes.Structure):
    _fields_ = [('biSize', wintypes.DWORD), ('biWidth', wintypes.LONG), ('biHeight', wintypes.LONG), ('biPlanes', wintypes.WORD), ('biBitCount', wintypes.WORD), ('biCompression', wintypes.DWORD), ('biSizeImage', wintypes.DWORD), ('biXPelsPerMeter', wintypes.LONG), ('biYPelsPerMeter', wintypes.LONG), ('biClrUsed', wintypes.DWORD), ('biClrImportant', wintypes.DWORD)]
class BITMAPINFO(ctypes.Structure):
    _fields_ = [('bmiHeader', BITMAPINFOHEADER), ('bmiColors', wintypes.DWORD * 3)]
for _fn, _args, _res in [
    (kernel32.CreateFileW, [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p], wintypes.HANDLE),
    (kernel32.WriteFile, [wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p], wintypes.BOOL),
    (kernel32.CloseHandle, [wintypes.HANDLE], wintypes.BOOL),
    (gdi32.CreateCompatibleDC, [wintypes.HDC], wintypes.HDC),
    (gdi32.DeleteDC, [wintypes.HDC], wintypes.BOOL),
    (gdi32.CreateDIBSection, [wintypes.HDC, ctypes.POINTER(BITMAPINFO), wintypes.UINT, ctypes.POINTER(ctypes.c_void_p), wintypes.HANDLE, wintypes.DWORD], wintypes.HBITMAP),
    (gdi32.SelectObject, [wintypes.HDC, wintypes.HGDIOBJ], wintypes.HGDIOBJ),
    (gdi32.DeleteObject, [wintypes.HGDIOBJ], wintypes.BOOL),
    (gdi32.GetStockObject, [ctypes.c_int], wintypes.HGDIOBJ),
    (gdi32.SetBkMode, [wintypes.HDC, ctypes.c_int], ctypes.c_int),
    (gdi32.SetTextColor, [wintypes.HDC, wintypes.DWORD], wintypes.DWORD),
    (gdi32.CreateFontW, [ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, wintypes.DWORD, wintypes.DWORD, wintypes.DWORD, wintypes.DWORD, wintypes.DWORD, wintypes.DWORD, wintypes.DWORD, wintypes.DWORD, wintypes.LPCWSTR], wintypes.HFONT),
    (gdi32.GdiFlush, [], wintypes.BOOL),
    (user32.FillRect, [wintypes.HDC, ctypes.POINTER(wintypes.RECT), wintypes.HBRUSH], ctypes.c_int),
    (user32.DrawTextW, [wintypes.HDC, wintypes.LPCWSTR, ctypes.c_int, ctypes.POINTER(wintypes.RECT), wintypes.UINT], ctypes.c_int),
    (gdi32.GetTextExtentPoint32W, [wintypes.HDC, wintypes.LPCWSTR, ctypes.c_int, ctypes.POINTER(wintypes.SIZE)], wintypes.BOOL),
]:
    _fn.argtypes, _fn.restype = _args, _res
USB_LOCK, TCP_LOCK = threading.Lock(), threading.Lock()
def _read_json_dict(path):
    if not os.path.exists(path):
        return {}
    try:
        with open(path, 'r', encoding='utf-8') as f:
            loaded = json.load(f)
        return loaded if isinstance(loaded, dict) else {}
    except Exception:
        return {}
def _atomic_write_json(path, payload):
    tmp_path = path + '.tmp'
    with open(tmp_path, 'w', encoding='utf-8') as f:
        json.dump(payload, f, ensure_ascii=False, indent=2)
    os.replace(tmp_path, path)
def _safe_int(val, default):
    try:
        return int(str(val).strip()) if val is not None and str(val).strip() != '' else default
    except (TypeError, ValueError):
        return default
def get_local_lan_ips():
    ordered = []
    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.settimeout(0.5)
        try:
            sock.connect(('8.8.8.8', 80))
            primary = sock.getsockname()[0]
            if primary and not primary.startswith('127.'):
                ordered.append(primary)
        finally:
            sock.close()
    except OSError:
        pass
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ip = info[4][0]
            if ip and not ip.startswith('127.') and ip not in ordered:
                ordered.append(ip)
    except OSError:
        pass
    return ordered
def test_tcp_printer(host, port, timeout=1.5):
    try:
        with socket.create_connection((host, int(port)), timeout=timeout):
            return True, ''
    except OSError as exc:
        return False, str(exc)
def write_raw_tcp(host, port, data_bytes, timeout=3.0):
    with TCP_LOCK:
        with socket.create_connection((host, int(port)), timeout=timeout) as sock:
            sock.settimeout(timeout)
            sock.sendall(data_bytes)
            return len(data_bytes)
def _test_open_write(device_path):
    h = kernel32.CreateFileW(device_path, GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, None, OPEN_EXISTING, 0, None)
    if h == INVALID_HANDLE_VALUE or not h:
        return False
    kernel32.CloseHandle(h)
    return True
def find_usb_printer_path():
    reg_base = rf'SYSTEM\CurrentControlSet\Control\DeviceClasses\{USBPRINT_CLASS_GUID}'
    candidates = []
    try:
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, reg_base) as root:
            idx = 0
            while True:
                try:
                    sub = winreg.EnumKey(root, idx)
                    idx += 1
                    if sub.startswith('##?#USB#'):
                        candidates.append((0 if 'VID_0FE6&PID_811E' in sub.upper() else 1, '\\\\?\\' + sub[4:]))
                except OSError:
                    break
    except OSError:
        return None
    candidates.sort(key=lambda item: (item[0], item[1]))
    for path in reversed([c[1] for c in candidates if c[0] == 0]):
        if _test_open_write(path):
            return path
    for path in [c[1] for c in candidates if c[0] != 0]:
        if _test_open_write(path):
            return path
    return None
def write_raw_usb(device_path, data_bytes):
    with USB_LOCK:
        h = kernel32.CreateFileW(device_path, GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, None, OPEN_EXISTING, 0, None)
        if h == INVALID_HANDLE_VALUE or not h:
            raise OSError(f'CreateFileW failed (Win32 error {ctypes.get_last_error()})')
        try:
            written_total, buf_size = 0, len(data_bytes)
            c_buf = (ctypes.c_ubyte * buf_size).from_buffer_copy(data_bytes)
            base_ptr = ctypes.addressof(c_buf)
            while written_total < buf_size:
                chunk_len, written = min(4096, buf_size - written_total), wintypes.DWORD(0)
                if not kernel32.WriteFile(h, ctypes.c_void_p(base_ptr + written_total), chunk_len, ctypes.byref(written), None):
                    raise OSError(f'WriteFile failed (Win32 error {ctypes.get_last_error()})')
                if written.value == 0:
                    raise OSError('WriteFile wrote 0 bytes')
                written_total += written.value
            return written_total
        finally:
            kernel32.CloseHandle(h)
def format_vnd(amount):
    return f'{int(round(float(amount or 0))):,}'.replace(',', '.') + ' đ'
def _round8(val):
    return max(8, (int(round(val)) // 8) * 8)
def _num(val, lo, hi, default, cast=float):
    if val is None:
        return default
    try:
        return max(lo, min(hi, cast(val)))
    except (TypeError, ValueError):
        return default
def resolve_paper_geometry(paper_key, left_offset_mm=None, gap_mm=None, custom_specs=None):
    preset = PAPER_PRESETS.get(paper_key) or PAPER_PRESETS['50x30']
    width_mm, height_mm, is_label = preset['widthMm'], preset['heightMm'], preset['isLabel']
    specs = custom_specs if isinstance(custom_specs, dict) else {}
    dpi = _num(specs.get('dpi') or HARDWARE_SPECS['dpi'], 100, 600, HARDWARE_SPECS['dpi'], int)
    dots_per_mm = max(4, int(round(dpi / 25.4)))
    head_width_mm = _num(specs.get('headWidthMm') or HARDWARE_SPECS['headWidthMm'], 20.0, 120.0, float(HARDWARE_SPECS['headWidthMm']))
    head_width_val = int(head_width_mm) if head_width_mm.is_integer() else round(head_width_mm, 1)
    max_speed = str(specs.get('maxSpeed') or HARDWARE_SPECS['maxSpeed']).strip() or HARDWARE_SPECS['maxSpeed']
    content_w_mm, content_h_mm = float(preset['contentWMm']), float(preset['contentHMm'])
    eff_offset_mm = preset['leftOffsetMm'] if left_offset_mm is None else max(0.0, float(left_offset_mm))
    eff_gap_mm = preset['gapMm'] if gap_mm is None else max(0.0, float(gap_mm))
    is_v18 = (specs.get('schemaVersion') or 0) == SPEC_SCHEMA_VERSION
    if is_v18:
        content_w_mm = _num(specs.get('contentWMm'), 15.0, 80.0, content_w_mm)
        content_h_mm = _num(specs.get('contentHMm'), 10.0, 150.0, content_h_mm)
        eff_offset_mm = _num(specs.get('leftOffsetMm'), 0.0, 35.0, eff_offset_mm)
        eff_gap_mm = _num(specs.get('gapMm'), 0.0, 20.0, eff_gap_mm)
    default_feed_mm = max(2.0, (height_mm - content_h_mm) + eff_gap_mm) if is_label else float(preset['feedMm'])
    use_default_feed = specs.get('useDefaultFeed') if is_v18 else True
    if use_default_feed is True or not is_v18 or specs.get('feedMm') is None:
        eff_feed_mm, use_default_feed_flag = default_feed_mm, True
    else:
        eff_feed_mm = _num(specs.get('feedMm'), 0.0, 50.0, default_feed_mm)
        use_default_feed_flag = abs(eff_feed_mm - default_feed_mm) < 0.05 if use_default_feed is None else bool(use_default_feed)
    content_w = max(120, min(640, _round8(content_w_mm * dots_per_mm)))
    content_h = max(80, min(1200, _round8(content_h_mm * dots_per_mm)))
    offset_dots = max(0, min(320, (int(round(eff_offset_mm * dots_per_mm)) // 8) * 8))
    default_feed_dots = max(0, min(500, int(round(default_feed_mm * dots_per_mm))))
    feed_dots = max(0, min(500, int(round(eff_feed_mm * dots_per_mm))))
    if is_v18:
        if specs.get('contentW') is not None and specs.get('contentWMm') is None:
            content_w = _round8(_num(specs.get('contentW'), 120, 640, content_w, int))
            content_w_mm = round(content_w / dots_per_mm, 1)
        if specs.get('contentH') is not None and specs.get('contentHMm') is None:
            content_h = _round8(_num(specs.get('contentH'), 80, 1200, content_h, int))
            content_h_mm = round(content_h / dots_per_mm, 1)
        if specs.get('offsetDots') is not None and specs.get('leftOffsetMm') is None:
            offset_dots = (_num(specs.get('offsetDots'), 0, 320, offset_dots, int) // 8) * 8
            eff_offset_mm = round(offset_dots / dots_per_mm, 1)
        if specs.get('feedDots') is not None and specs.get('feedMm') is None and specs.get('gapMm') is None:
            feed_dots = _num(specs.get('feedDots'), 0, 500, feed_dots, int)
    extra_feed_dots = 0 if (use_default_feed_flag or not is_label) else max(0, feed_dots - default_feed_dots)
    fmt = lambda v: int(v) if float(v).is_integer() else round(float(v), 1)
    return {
        'paperKey': paper_key if paper_key in PAPER_PRESETS else '50x30',
        'preset': preset, 'widthMm': width_mm, 'heightMm': height_mm,
        'contentWMm': fmt(content_w_mm), 'contentHMm': fmt(content_h_mm),
        'leftOffsetMm': fmt(eff_offset_mm), 'feedMm': fmt(eff_feed_mm),
        'defaultFeedMm': fmt(default_feed_mm), 'useDefaultFeed': use_default_feed_flag,
        'gapMm': fmt(eff_gap_mm), 'isLabel': is_label, 'dpi': dpi, 'dotsPerMm': dots_per_mm,
        'headWidthMm': head_width_val, 'maxSpeed': max_speed,
        'contentW': content_w, 'contentH': content_h, 'offsetDots': offset_dots,
        'defaultFeedDots': default_feed_dots, 'feedDots': feed_dots, 'extraFeedDots': extra_feed_dots,
    }
def _make_font(height, bold=False):
    return gdi32.CreateFontW(-height, 0, 0, 0, 700 if bold else 400, 0, 0, 0, 1, 0, 0, 3, 0, 'Tahoma')
def _draw_text(hdc, font, text, left, top, right, bottom, flags):
    old = gdi32.SelectObject(hdc, font)
    rect = wintypes.RECT(left, top, right, bottom)
    user32.DrawTextW(hdc, text, -1, ctypes.byref(rect), flags | DT_NOPREFIX)
    gdi32.SelectObject(hdc, old)
def _measure_text_height(hdc, font, text, max_width, flags):
    old = gdi32.SelectObject(hdc, font)
    rect = wintypes.RECT(0, 0, max_width, 0)
    user32.DrawTextW(hdc, text, -1, ctypes.byref(rect), flags | DT_NOPREFIX | DT_CALCRECT)
    gdi32.SelectObject(hdc, old)
    return max(12, rect.bottom - rect.top)
def _measure_text_width(hdc, font, text):
    size = wintypes.SIZE(0, 0)
    gdi32.SelectObject(hdc, font)
    return int(size.cx) if gdi32.GetTextExtentPoint32W(hdc, text, len(text), ctypes.byref(size)) else 0
def _format_ticket_toppings_line(toppings):
    if not toppings:
        return 'Không topping'
    swaps, extra_map = [], {}
    for x in toppings:
        s = str(x or '').strip()
        if not s:
            continue
        if s.startswith('Đổi:'):
            swaps.append(s)
            continue
        m = re.match(r'^(.+?)\s+[xX×](\d+)$', s)
        if m and int(m.group(2)) > 0:
            name, qty = m.group(1).strip(), int(m.group(2))
        else:
            name, qty = s, 1
        key = name.lower()
        if key in extra_map:
            extra_map[key][1] += qty
        else:
            extra_map[key] = [name, qty]
    extras = [f'{n} x{q}' if q > 1 else n for n, q in extra_map.values()]
    if swaps and extras:
        return ', '.join(swaps) + ', + ' + ', '.join(extras)
    return ', '.join(swaps) if swaps else ('+ ' + ', '.join(extras) if extras else 'Không topping')
def render_ticket_bitmap(order, geom, cup_index=1, cup_total=1):
    w, h, paper_key = geom['contentW'], geom['contentH'], geom['paperKey']
    hdc = gdi32.CreateCompatibleDC(None)
    bmi = BITMAPINFO()
    bmi.bmiHeader.biSize = ctypes.sizeof(BITMAPINFOHEADER)
    bmi.bmiHeader.biWidth, bmi.bmiHeader.biHeight = w, -h
    bmi.bmiHeader.biPlanes, bmi.bmiHeader.biBitCount, bmi.bmiHeader.biCompression = 1, 32, 0
    bits_ptr = ctypes.c_void_p()
    hbmp = gdi32.CreateDIBSection(hdc, ctypes.byref(bmi), 0, ctypes.byref(bits_ptr), None, 0)
    if not hbmp:
        gdi32.DeleteDC(hdc)
        raise RuntimeError('CreateDIBSection failed')
    old_bmp = gdi32.SelectObject(hdc, hbmp)
    white_brush, black_brush = gdi32.GetStockObject(0), gdi32.GetStockObject(4)
    def _shrink_font(start_sz, min_sz, bold, text, max_w):
        sz = start_sz
        while sz >= min_sz:
            cand = _make_font(sz, bold=bold)
            if _measure_text_width(hdc, cand, text) <= max_w or sz == min_sz:
                return cand
            gdi32.DeleteObject(cand)
            sz -= 1
        return None
    try:
        user32.FillRect(hdc, ctypes.byref(wintypes.RECT(0, 0, w, h)), white_brush)
        gdi32.SetBkMode(hdc, 1)
        gdi32.SetTextColor(hdc, 0x00000000)
        scale = max(0.72, min(1.35, min(w / 368.0, h / 200.0)))
        is_sapo_112, is_compact = h <= 120, h <= 144
        if is_sapo_112:
            f_drink_size, hdr_s, sml_s, cust_s, opt_s, tot_ls, tot_vs = 13, 12, 11, 11, 11, 11, 14
            hdr_bottom, cust_gap, cust_h, opt_line_h, footer_h, rule1_h, rule2_h, top_pad, total_pad, total_bottom = 14, 1, 13, 13, 24, 1, 1, 0, 2, min(h - 7, h - 24 + 18)
        elif is_compact:
            f_drink_size, hdr_s, sml_s, cust_s, opt_s, tot_ls, tot_vs = 14, 13, 11, 12, 11, 12, 15
            hdr_bottom, cust_gap, cust_h, opt_line_h, footer_h, rule1_h, rule2_h, top_pad, total_pad, total_bottom = 16, 2, 15, 14, 24, 2, 2, 1, 4, h - 1
        else:
            f_drink_size = max(16, int(22 * scale))
            hdr_s, sml_s, cust_s = max(12, int(15 * scale)), max(11, int(14 * scale)), max(13, int(16 * scale))
            opt_s, tot_ls, tot_vs = max(12, int(16 * scale)), max(12, int(16 * scale)), max(17, int(23 * scale))
            hdr_bottom, cust_gap, cust_h, opt_line_h, footer_h, rule1_h, rule2_h, top_pad, total_pad, total_bottom = max(21, int(22 * scale)), 3, max(18, int(20 * scale)), max(17, int(19 * scale)), max(30, int(35 * scale)), 2, 2, 1, 7, h - 1
        f_hdr, f_small, f_cust = _make_font(hdr_s, True), _make_font(sml_s, False), _make_font(cust_s, True)
        f_drink, f_opt, f_total_lbl, f_total_val = _make_font(f_drink_size, True), _make_font(opt_s, False), _make_font(tot_ls, True), _make_font(tot_vs, True)
        pad_x, created_at = 8, (order.get('createdAt') or '')
        try:
            time_str = datetime.fromisoformat(created_at.replace('Z', '+00:00')).astimezone().strftime('%H:%M %d/%m')
        except Exception:
            time_str = datetime.now().strftime('%H:%M %d/%m')
        cup_suffix = f' • {cup_index}/{cup_total}' if cup_total > 1 else ''
        _draw_text(hdc, f_hdr, 'CÀ CÊ', pad_x, 0 if is_sapo_112 else (1 if is_compact else 2), w // 2 + 12, hdr_bottom, DT_LEFT)
        _draw_text(hdc, f_small, f'{time_str}{cup_suffix}', w // 2 - 20, 1 if is_sapo_112 else (2 if is_compact else 3), w - pad_x, hdr_bottom, DT_RIGHT)
        rule1_y = hdr_bottom + 1
        user32.FillRect(hdc, ctypes.byref(wintypes.RECT(pad_x, rule1_y, w - pad_x, rule1_y + rule1_h)), black_brush)
        cust_raw = str(order.get('customerName') or '').strip()
        cust_label = f'Khách: {cust_raw}' if cust_raw else 'Khách: Khách lẻ'
        pm_tag = '[CK]' if str(order.get('paymentMethod') or 'CASH').upper() == 'TRANSFER' else '[TM]'
        cust_top, pm_w = rule1_y + cust_gap, max(46, int(52 * scale))
        _draw_text(hdc, f_cust, cust_label, pad_x, cust_top, w - pad_x - pm_w, cust_top + cust_h, DT_LEFT | DT_END_ELLIPSIS)
        _draw_text(hdc, f_cust, pm_tag, w - pad_x - pm_w, cust_top, w - pad_x, cust_top + cust_h, DT_RIGHT)
        drink_text = f"{int(order.get('quantity') or 1)}x {str(order.get('drinkName') or 'Đồ uống')} ({str(order.get('size') or 'L')})"
        note_raw = str(order.get('note') or '').strip()
        has_note = bool(note_raw)
        opt_line_h_eff = max(11, opt_line_h - 2) if has_note else opt_line_h
        reserve_opts_h = (opt_line_h_eff * 3 + 3) if has_note else (opt_line_h * 2 + 2)
        rule2_y = h - footer_h
        body_top = (cust_top + cust_h + (2 if is_sapo_112 else 4)) if has_note else (cust_top + cust_h + opt_line_h // 2)
        f_drink_eff, f_drink_small = f_drink, None
        measured_drink_h = _measure_text_height(hdc, f_drink, drink_text, w - 2 * pad_x, DT_LEFT | DT_WORDBREAK)
        if is_sapo_112 and measured_drink_h > 20:
            f_drink_small = _make_font(12, bold=True)
            f_drink_eff = f_drink_small
            measured_drink_h = _measure_text_height(hdc, f_drink_eff, drink_text, w - 2 * pad_x, DT_LEFT | DT_WORDBREAK)
        avail_drink = rule2_y - reserve_opts_h - body_top
        words = drink_text.split()
        widest = max(words, key=len) if words else ''
        shrink, min_drink_sz = f_drink_size, (13 if has_note else 15)
        while shrink > min_drink_sz:
            cand = _make_font(shrink, bold=True)
            cw = _measure_text_width(hdc, cand, widest)
            ch = _measure_text_height(hdc, cand, drink_text, w - 2 * pad_x, DT_LEFT | DT_SINGLELINE)
            if cw <= (w - 2 * pad_x) and ch * 2 + 2 <= avail_drink:
                if f_drink_small is not None:
                    gdi32.DeleteObject(f_drink_small)
                f_drink_small = f_drink_eff = cand
                measured_drink_h = _measure_text_height(hdc, f_drink_eff, drink_text, w - 2 * pad_x, DT_LEFT | DT_WORDBREAK)
                break
            gdi32.DeleteObject(cand)
            shrink -= 1
        gdi32.SelectObject(hdc, hbmp)
        drink_bottom = min(rule2_y - reserve_opts_h, body_top + measured_drink_h)
        _draw_text(hdc, f_drink_eff, drink_text, pad_x, body_top, w - pad_x, drink_bottom, DT_LEFT | DT_WORDBREAK)
        if f_drink_small is not None:
            gdi32.DeleteObject(f_drink_small)
        opt_top = drink_bottom + (1 if has_note else 2)
        sugar, ice = str(order.get('sugarLevel') or '100%'), str(order.get('iceLevel') or 'Bình thường')
        _draw_text(hdc, f_opt, f'Đường {sugar} • {ice}', pad_x, opt_top, w - pad_x, min(rule2_y - 1, opt_top + opt_line_h_eff), DT_LEFT | DT_END_ELLIPSIS)
        top_top = opt_top + opt_line_h_eff + (0 if has_note else top_pad)
        top_bottom = min(rule2_y - 1, top_top + opt_line_h_eff) if has_note else (rule2_y - 1)
        if top_top + 10 < rule2_y:
            top_text = _format_ticket_toppings_line(order.get('toppings') or [])
            max_top_w, f_top_eff, f_top_custom = w - 2 * pad_x, f_opt, None
            if _measure_text_width(hdc, f_opt, top_text) > max_top_w:
                f_top_custom = _shrink_font(14 if not is_sapo_112 else 10, 10, False, top_text, max_top_w)
                if f_top_custom is not None:
                    f_top_eff = f_top_custom
            gdi32.SelectObject(hdc, hbmp)
            _draw_text(hdc, f_top_eff, top_text, pad_x, top_top, w - pad_x, top_bottom, DT_LEFT | DT_END_ELLIPSIS)
            if f_top_custom is not None:
                gdi32.DeleteObject(f_top_custom)
        if has_note:
            note_top = top_top + opt_line_h_eff
            if note_top + 9 <= rule2_y:
                note_text = f'Note: {note_raw}'
                base_note_sz = 10 if is_sapo_112 else (11 if is_compact else max(11, int(15 * scale)))
                f_note_eff = _shrink_font(base_note_sz, 10, True, note_text, w - 2 * pad_x)
                gdi32.SelectObject(hdc, hbmp)
                if f_note_eff is not None:
                    _draw_text(hdc, f_note_eff, note_text, pad_x, note_top, w - pad_x, rule2_y - 1, DT_LEFT | DT_END_ELLIPSIS)
                    gdi32.DeleteObject(f_note_eff)
        user32.FillRect(hdc, ctypes.byref(wintypes.RECT(pad_x, rule2_y, w - pad_x, rule2_y + rule2_h)), black_brush)
        _draw_text(hdc, f_total_lbl, f'TỔNG ({paper_key}):', pad_x, rule2_y + total_pad, w // 2, total_bottom, DT_LEFT)
        _draw_text(hdc, f_total_val, format_vnd(order.get('totalAmount', 0)), w // 2 - 20, rule2_y + (2 if is_sapo_112 else (3 if is_compact else 4)), w - pad_x, total_bottom, DT_RIGHT)
        gdi32.GdiFlush()
        raw_bgra = bytes((ctypes.c_ubyte * (w * h * 4)).from_address(bits_ptr.value))
        for font in (f_hdr, f_small, f_cust, f_drink, f_opt, f_total_lbl, f_total_val):
            gdi32.DeleteObject(font)
    finally:
        gdi32.SelectObject(hdc, old_bmp)
        gdi32.DeleteObject(hbmp)
        gdi32.DeleteDC(hdc)
    row_bytes, mono, rgb_rows = w // 8, bytearray((w // 8) * h), []
    for y in range(h):
        row_start, png_row = y * w * 4, bytearray([0])
        for bx in range(row_bytes):
            byte_val = 0
            for bit in range(8):
                off = row_start + (bx * 8 + bit) * 4
                if (raw_bgra[off] + raw_bgra[off + 1] + raw_bgra[off + 2]) // 3 < 170:
                    byte_val |= (1 << (7 - bit))
                    png_row.extend((0, 0, 0))
                else:
                    png_row.extend((255, 255, 255))
            mono[y * row_bytes + bx] = byte_val
        rgb_rows.append(bytes(png_row))
    return bytes(mono), b''.join(rgb_rows), w, h
def save_preview_png(rgb_scanlines, w, h, out_path):
    chunk = lambda tag, data: struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data) & 0xFFFFFFFF)
    ihdr = struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)
    with open(out_path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', zlib.compress(rgb_scanlines, level=6)) + chunk(b'IEND', b''))
def _feed_dots_escpos(dots):
    chunks, rem = [], max(0, int(dots))
    while rem > 0:
        step = min(240, rem)
        chunks.append(b'\x1b\x4a' + bytes([step]))
        rem -= step
    return b''.join(chunks)
def build_escpos_packet(mono_bytes, geom):
    content_row_bytes, offset_bytes = geom['contentW'] // 8, geom['offsetDots'] // 8
    total_row_bytes, h, pad_left, out = offset_bytes + content_row_bytes, geom['contentH'], b'\x00' * offset_bytes, [b'\x1b\x40']
    for y in range(0, h, 24):
        cur_h, strip = min(24, h - y), bytearray()
        for row_idx in range(y, y + cur_h):
            start = row_idx * content_row_bytes
            strip.extend(pad_left + mono_bytes[start:start + content_row_bytes])
        out.extend((b'\x1d\x76\x30\x00', struct.pack('<HH', total_row_bytes, cur_h), bytes(strip)))
    if geom['isLabel']:
        out.append(b'\x1d\x0c')
        if not geom.get('useDefaultFeed', True) and geom.get('extraFeedDots', 0) > 0:
            out.append(_feed_dots_escpos(geom['extraFeedDots']))
    else:
        out.append(b'\x1b\x64\x03\x1d\x56\x42\x00')
    return b''.join(out)
def build_tspl_packet(mono_bytes, geom, invert=True):
    content_row_bytes, h = geom['contentW'] // 8, geom['contentH']
    bitmap = bytes(((b ^ 0xFF) if invert else b) for b in mono_bytes)
    gap_mm, dpm = int(round(geom['gapMm'])), geom.get('dotsPerMm') or 8
    bmp_x, bmp_y = max(0, (int(round(geom['widthMm'] * dpm)) - geom['contentW']) // 2), max(0, (int(round(geom['heightMm'] * dpm)) - h) // 2)
    head = f"SIZE {geom['widthMm']} mm,{geom['heightMm']} mm\r\nGAP {gap_mm} mm,0 mm\r\n" + ('SET TEAR ON\r\n' if geom['isLabel'] and geom['gapMm'] > 0 else '') + f"DIRECTION 1\r\nREFERENCE 0,0\r\nCLS\r\nBITMAP {bmp_x},{bmp_y},{content_row_bytes},{h},0,"
    return head.encode('ascii') + bitmap + b'\r\nPRINT 1,1\r\n'
def normalize_printer_settings(raw, fallback=None):
    base = dict(fallback or DEFAULT_PRINTER_SETTINGS)
    if not isinstance(raw, dict):
        return base
    mode = str(raw.get('connectionMode') or base.get('connectionMode', 'NONE')).upper()
    mode = 'LAN_DIRECT' if mode == 'LAN_BRIDGE' else (mode if mode in ('NONE', 'USB', 'LAN_DIRECT') else base.get('connectionMode', 'NONE'))
    lan_ip = str(raw.get('lanIp') if raw.get('lanIp') is not None else base.get('lanIp', '192.168.1.111')).strip() or '192.168.1.111'
    lan_port = _safe_int(raw.get('lanPort') if raw.get('lanPort') is not None else base.get('lanPort', 9100), 9100)
    if lan_port <= 0 or lan_port > 65535 or lan_port == PORT:
        lan_port = 9100
    ios_method = 'AIRPRINT' if str(raw.get('iosPrintMethod') or base.get('iosPrintMethod', 'SHORTCUT')).upper() == 'AIRPRINT' else 'SHORTCUT'
    ios_shortcut = str(raw.get('iosShortcutName') or base.get('iosShortcutName') or 'POSprint').strip() or 'POSprint'
    android_method = 'SYSTEM_PRINT' if str(raw.get('androidWebMethod') or base.get('androidWebMethod', 'APK_BRIDGE')).upper() == 'SYSTEM_PRINT' else 'APK_BRIDGE'
    cmd = str(raw.get('command') or base.get('command', 'TSPL')).upper()
    if cmd not in ('ESCPOS', 'TSPL'):
        cmd = 'TSPL'
    paper_size = str(raw.get('paperSize') or base.get('paperSize', '50x30'))
    if paper_size not in PAPER_PRESETS:
        paper_size = '50x30'
    auto_print = base.get('autoPrint', True) if raw.get('autoPrint') is None else raw.get('autoPrint')
    tspl_invert = (raw.get('tsplInvert') is not False) if ('tsplInvert' in raw and raw.get('tsplInvert') is not None) else bool(base.get('tsplInvert', True))
    cs = raw.get('customSpecs')
    custom_specs = cs if (isinstance(cs, dict) and cs.get('schemaVersion') == SPEC_SCHEMA_VERSION) else None
    return {
        'connectionMode': mode, 'lanIp': lan_ip, 'lanPort': lan_port, 'iosPrintMethod': ios_method, 'iosShortcutName': ios_shortcut,
        'androidWebMethod': android_method, 'autoPrint': bool(auto_print), 'command': cmd, 'paperSize': paper_size, 'tsplInvert': bool(tspl_invert), 'customSpecs': custom_specs,
    }
def _normalize_users_list(raw_users):
    if not isinstance(raw_users, list):
        return None
    cleaned, seen = [], set()
    for item in raw_users:
        if not isinstance(item, dict):
            continue
        uname = str(item.get('username') or '').strip().lower()
        if not uname or uname in seen:
            continue
        seen.add(uname)
        disp = str(item.get('displayName') or uname).strip() or uname
        demoted = bool(item.get('demotedToStaff'))
        is_active = bool(item.get('isActive', True))
        if uname == ROOT_ADMIN_USERNAME:
            role, is_active = 'admin', True
        elif uname == 'admin' and not demoted:
            role, demoted = 'staff', True
            if disp == 'Quản trị viên' or disp == 'admin':
                disp = 'Nhân viên (admin)'
        else:
            role = 'admin' if item.get('role') == 'admin' else 'staff'
        entry = {
            'id': str(item.get('id') or f'u-{uname}'), 'username': uname, 'password': str(item.get('password') or ''),
            'displayName': disp, 'role': role, 'isActive': is_active,
            'createdAt': str(item.get('createdAt') or datetime.now().isoformat()),
        }
        if demoted:
            entry['demotedToStaff'] = True
        cleaned.append(entry)
    if cleaned and ROOT_ADMIN_USERNAME not in seen:
        cleaned.insert(0, dict(DEFAULT_ROOT_ADMIN))
    return cleaned
_USERS_REGISTRY_KEY = '__users_registry__'
def _extract_users_from_registry_entry(entry):
    if not isinstance(entry, dict):
        return None, ''
    inner = entry.get('printer') if isinstance(entry.get('printer'), dict) else entry
    raw_users = inner.get('users') if isinstance(inner, dict) else None
    norm = _normalize_users_list(raw_users)
    ts = str(entry.get('updatedAt') or (inner.get('updatedAt') if isinstance(inner, dict) else '') or '')
    return (norm if norm else None), ts
def _make_users_registry_entry(users, updated_at=None):
    ts = str(updated_at or datetime.now().isoformat())
    norm = _normalize_users_list(users) or []
    return {'printer': {'users': norm, 'updatedAt': ts}, 'updatedAt': ts}
def _save_account_settings_store_locked(store):
    _atomic_write_json(ACCOUNT_SETTINGS_PATH, store)
def _load_account_settings_store_locked():
    now_iso = datetime.now().isoformat()
    default_store = {'schemaVersion': 19, 'defaultPrinter': dict(DEFAULT_PRINTER_SETTINGS), 'accounts': {ROOT_ADMIN_USERNAME: {'printer': dict(DEFAULT_PRINTER_SETTINGS), 'updatedAt': now_iso}}, 'users': []}
    if not os.path.exists(ACCOUNT_SETTINGS_PATH):
        _save_account_settings_store_locked(default_store)
        return default_store
    loaded = _read_json_dict(ACCOUNT_SETTINGS_PATH)
    if not loaded:
        return default_store
    default_printer = normalize_printer_settings(loaded.get('defaultPrinter'), DEFAULT_PRINTER_SETTINGS)
    accounts = {}
    if isinstance(loaded.get('accounts'), dict):
        for uname, entry in loaded['accounts'].items():
            clean_u = str(uname or '').strip().lower()
            if not clean_u:
                continue
            if clean_u == _USERS_REGISTRY_KEY:
                reg_users, reg_ts = _extract_users_from_registry_entry(entry)
                if reg_users:
                    accounts[_USERS_REGISTRY_KEY] = _make_users_registry_entry(reg_users, reg_ts)
                continue
            printer_raw = entry.get('printer') if isinstance(entry, dict) else entry
            accounts[clean_u] = {'printer': normalize_printer_settings(printer_raw, DEFAULT_PRINTER_SETTINGS), 'updatedAt': str(entry.get('updatedAt') or '') if isinstance(entry, dict) else ''}
    if ROOT_ADMIN_USERNAME not in accounts:
        accounts[ROOT_ADMIN_USERNAME] = {'printer': dict(DEFAULT_PRINTER_SETTINGS), 'updatedAt': now_iso}
    loaded_users = _normalize_users_list(loaded.get('users')) or []
    reg_users, _ = _extract_users_from_registry_entry(accounts.get(_USERS_REGISTRY_KEY))
    if reg_users and not loaded_users:
        loaded_users = reg_users
    return {'schemaVersion': SPEC_SCHEMA_VERSION, 'defaultPrinter': default_printer, 'accounts': accounts, 'users': loaded_users}
def get_bridge_config():
    data, lan_ips = _read_json_dict(BRIDGE_CONFIG_PATH), get_local_lan_ips()
    if lan_ips and not data.get('lanUrl'):
        data['lanUrl'] = f'http://{lan_ips[0]}:{PORT}'
    if not data.get('gdriveServerUrl') and DEFAULT_GDRIVE_SERVER_URL:
        data['gdriveServerUrl'] = DEFAULT_GDRIVE_SERVER_URL
    for k in ('gdriveServerUrl', 'gdriveFolderUrl', 'gdriveSheetUrl'):
        data.setdefault(k, '')
    return data
def _write_bridge_config_file(payload):
    _atomic_write_json(BRIDGE_CONFIG_PATH, payload)
def _save_wifi_bridge_config(port=PORT, gdrive_override=None):
    existing, lan_ips = _read_json_dict(BRIDGE_CONFIG_PATH), get_local_lan_ips()
    lan_ip = lan_ips[0] if lan_ips else '127.0.0.1'
    with SETTINGS_LOCK:
        acct_store = _load_account_settings_store_locked()
    default_printer = acct_store.get('defaultPrinter') or DEFAULT_PRINTER_SETTINGS
    g_url = str(existing.get('gdriveServerUrl') or DEFAULT_GDRIVE_SERVER_URL or '').strip()
    g_folder, g_sheet = str(existing.get('gdriveFolderUrl') or '').strip(), str(existing.get('gdriveSheetUrl') or '').strip()
    if isinstance(gdrive_override, dict):
        if 'gdriveServerUrl' in gdrive_override:
            g_url = str(gdrive_override.get('gdriveServerUrl') or '').strip()
        if 'gdriveFolderUrl' in gdrive_override:
            g_folder = str(gdrive_override.get('gdriveFolderUrl') or '').strip()
        if 'gdriveSheetUrl' in gdrive_override:
            g_sheet = str(gdrive_override.get('gdriveSheetUrl') or '').strip()
    payload = {
        'httpsBridgeUrl': '', 'lanUrl': f'http://{lan_ip}:{port}', 'lanIp': lan_ip, 'lanPort': port,
        'printerIp': str(default_printer.get('lanIp') or '192.168.1.111').strip(), 'printerPort': int(default_printer.get('lanPort') or 9100),
        'mode': 'gdrive_plus_wifi_lan' if g_url else 'wifi_lan_direct',
        'gdriveServerUrl': g_url, 'gdriveFolderUrl': g_folder, 'gdriveSheetUrl': g_sheet,
        'updatedAt': datetime.now().astimezone().isoformat(timespec='seconds'),
    }
    _write_bridge_config_file(payload)
    return payload
def _merge_accounts_into_store(acct_store, incoming_accounts, force=False):
    if not isinstance(incoming_accounts, dict):
        return False
    accounts = acct_store.get('accounts') if isinstance(acct_store.get('accounts'), dict) else {}
    changed = False
    for uname, entry in incoming_accounts.items():
        clean_u = str(uname or '').strip().lower()
        if not clean_u or not isinstance(entry, dict):
            continue
        if clean_u == _USERS_REGISTRY_KEY:
            reg_users, in_ts = _extract_users_from_registry_entry(entry)
            ex_entry = accounts.get(_USERS_REGISTRY_KEY)
            if reg_users and (force or not ex_entry or (in_ts and in_ts > str((ex_entry or {}).get('updatedAt') or ''))):
                next_reg = _make_users_registry_entry(reg_users, in_ts or datetime.now().isoformat())
                if ex_entry != next_reg:
                    accounts[_USERS_REGISTRY_KEY], changed = next_reg, True
                if acct_store.get('users') != reg_users:
                    acct_store['users'], changed = reg_users, True
            continue
        raw_printer = entry.get('printer') if isinstance(entry.get('printer'), dict) else entry
        in_ts, ex_entry = str(entry.get('updatedAt') or raw_printer.get('updatedAt') or ''), accounts.get(clean_u)
        if force or not ex_entry or (in_ts and in_ts > str((ex_entry or {}).get('updatedAt') or '')):
            next_entry = {'printer': normalize_printer_settings(raw_printer, DEFAULT_PRINTER_SETTINGS), 'updatedAt': in_ts or datetime.now().isoformat()}
            if ex_entry != next_entry:
                accounts[clean_u], changed = next_entry, True
    acct_store['accounts'] = accounts
    return changed
def _sync_local_db_with_gdrive(gdrive_url='', folder_url='', full_migration=False, replace_users=False):
    cfg = get_bridge_config()
    target_url = str(gdrive_url or cfg.get('gdriveServerUrl') or '').strip()
    if not target_url.startswith('https://script.google.com/'):
        return None
    target_folder = str(folder_url or cfg.get('gdriveFolderUrl') or '').strip()
    push_users = bool(full_migration or replace_users)
    with GDRIVE_SYNC_LOCK:
        try:
            with SHARED_DB_LOCK:
                db = _load_shared_db_locked()
            with SETTINGS_LOCK:
                acct_store = _load_account_settings_store_locked()
            out_accounts = dict(acct_store.get('accounts') or {})
            if push_users and acct_store.get('users') and _USERS_REGISTRY_KEY not in out_accounts:
                out_accounts[_USERS_REGISTRY_KEY] = _make_users_registry_entry(acct_store.get('users'))
            body = {
                'action': 'sync', 'folderUrl': target_folder, 'fullMigration': bool(full_migration),
                'replaceMenu': bool(full_migration), 'replaceUsers': push_users,
                'salesRecords': db.get('salesRecords', []), 'auditLogs': db.get('auditLogs', []),
                'deletedSaleIds': db.get('deletedSaleIds', []), 'drinks': db.get('drinks', []),
                'toppings': db.get('toppings', []), 'accounts': out_accounts,
            }
            if push_users:
                body['users'] = acct_store.get('users', [])
            if full_migration:
                body['defaultPrinter'] = acct_store.get('defaultPrinter', DEFAULT_PRINTER_SETTINGS)
            req = UrlRequest(target_url, data=json.dumps(body, ensure_ascii=False).encode('utf-8'), headers={'Content-Type': 'text/plain;charset=utf-8'}, method='POST')
            with urlopen(req, timeout=22) as resp:
                remote = json.loads(resp.read().decode('utf-8', errors='replace'))
            if not isinstance(remote, dict) or not remote.get('ok'):
                return None
            if remote.get('redirectGdriveUrl') and remote['redirectGdriveUrl'] != target_url:
                new_url = str(remote['redirectGdriveUrl']).strip()
                if new_url.startswith('https://script.google.com/'):
                    _save_wifi_bridge_config(port=PORT, gdrive_override={'gdriveServerUrl': new_url})
                    _publish_bridge_config_to_gh_pages()
                    return _sync_local_db_with_gdrive(new_url, target_folder, full_migration=full_migration, replace_users=replace_users)
            with SHARED_DB_LOCK:
                _merge_shared_db_locked(remote)
            with SETTINGS_LOCK:
                store, changed_acct = _load_account_settings_store_locked(), False
                if isinstance(remote.get('accounts'), dict) and _merge_accounts_into_store(store, remote['accounts'], force=False):
                    changed_acct = True
                rem_reg_users, _ = _extract_users_from_registry_entry((remote.get('accounts') or {}).get(_USERS_REGISTRY_KEY) if isinstance(remote.get('accounts'), dict) else None)
                if not rem_reg_users and not push_users and isinstance(remote.get('users'), list) and remote['users']:
                    remote_has_root = any(isinstance(u, dict) and str(u.get('username') or '').strip().lower() == ROOT_ADMIN_USERNAME for u in remote['users'])
                    existing_root = next((u for u in (store.get('users') or []) if str(u.get('username') or '').strip().lower() == ROOT_ADMIN_USERNAME), None)
                    norm_remote_users = _normalize_users_list(remote['users'])
                    if norm_remote_users and not remote_has_root and existing_root:
                        norm_remote_users = [existing_root if u.get('username') == ROOT_ADMIN_USERNAME else u for u in norm_remote_users]
                    if norm_remote_users and norm_remote_users != store.get('users'):
                        store['users'], changed_acct = norm_remote_users, True
                if changed_acct:
                    _save_account_settings_store_locked(store)
            if remote.get('gdriveFolderUrl') or remote.get('sheetUrl'):
                _save_wifi_bridge_config(port=PORT, gdrive_override={'gdriveServerUrl': target_url, 'gdriveFolderUrl': str(remote.get('gdriveFolderUrl') or target_folder), 'gdriveSheetUrl': str(remote.get('sheetUrl') or '')})
            return remote
        except Exception as exc:
            print(f'[gdrive-sync] sync skipped/error: {exc}', flush=True)
            return None
def _run_git_hidden(repo_dir, args, env=None, timeout=25):
    return subprocess.run(['git', '-C', repo_dir, *args], capture_output=True, text=True, encoding='utf-8', errors='replace', env=env, timeout=timeout, creationflags=_SUBPROCESS_FLAGS)
def _publish_bridge_config_to_gh_pages():
    repo_dir = os.path.dirname(WEB_DIR)
    if not os.path.isdir(os.path.join(repo_dir, '.git')) or not os.path.exists(BRIDGE_CONFIG_PATH):
        return
    with BRIDGE_PUBLISH_LOCK:
        try:
            fetch_res = _run_git_hidden(repo_dir, ['fetch', 'origin', 'gh-pages'], timeout=20)
            if fetch_res.returncode != 0:
                return print(f'[bridge-publish] git fetch failed: {fetch_res.stderr.strip()}', flush=True)
            blob_res = _run_git_hidden(repo_dir, ['hash-object', '-w', BRIDGE_CONFIG_PATH])
            if blob_res.returncode != 0:
                return print(f'[bridge-publish] git hash-object failed: {blob_res.stderr.strip()}', flush=True)
            blob_sha = blob_res.stdout.strip()
            with tempfile.TemporaryDirectory(prefix='pos_gh_idx_') as tmp_dir:
                env = {**os.environ, 'GIT_INDEX_FILE': os.path.join(tmp_dir, 'index')}
                if _run_git_hidden(repo_dir, ['read-tree', 'origin/gh-pages'], env=env).returncode != 0:
                    return
                if _run_git_hidden(repo_dir, ['update-index', '--add', '--cacheinfo', f'100644,{blob_sha},bridge_config.json'], env=env).returncode != 0:
                    return
                tree_res = _run_git_hidden(repo_dir, ['write-tree'], env=env)
                if tree_res.returncode != 0:
                    return
                new_tree = tree_res.stdout.strip()
            old_tree_res = _run_git_hidden(repo_dir, ['rev-parse', 'origin/gh-pages^{tree}'])
            if old_tree_res.returncode == 0 and old_tree_res.stdout.strip() == new_tree:
                return print('[bridge-publish] origin/gh-pages bridge_config.json already up to date.', flush=True)
            commit_res = _run_git_hidden(repo_dir, ['commit-tree', new_tree, '-p', 'origin/gh-pages', '-m', 'Auto-update Wi-Fi LAN bridge config'])
            if commit_res.returncode != 0:
                return print(f'[bridge-publish] git commit-tree failed: {commit_res.stderr.strip()}', flush=True)
            commit_sha = commit_res.stdout.strip()
            push_res = _run_git_hidden(repo_dir, ['push', 'origin', f'{commit_sha}:refs/heads/gh-pages'], timeout=30)
            print(f'[bridge-publish] Updated origin/gh-pages bridge_config.json ({commit_sha[:7]})' if push_res.returncode == 0 else f'[bridge-publish] git push failed: {push_res.stderr.strip()}', flush=True)
        except Exception as exc:
            print(f'[bridge-publish] unexpected error: {exc}', flush=True)
def _update_wifi_lan_bridge_config(port=PORT):
    try:
        prev, cfg = _read_json_dict(BRIDGE_CONFIG_PATH), _save_wifi_bridge_config(port=port)
        print(f'[wifi-lan] Local Wi-Fi POS URL: {cfg["lanUrl"]} -> Printer {cfg["printerIp"]}:{cfg["printerPort"]}', flush=True)
        if any(prev.get(k, '') != cfg.get(k, '') for k in ('lanUrl', 'httpsBridgeUrl', 'gdriveServerUrl', 'mode')):
            _publish_bridge_config_to_gh_pages()
        if cfg.get('gdriveServerUrl'):
            threading.Thread(target=_sync_local_db_with_gdrive, daemon=True).start()
    except Exception as exc:
        print(f'[wifi-lan] Failed to update bridge_config.json: {exc}', flush=True)
def scan_lan_printers(port=9100, timeout=0.35):
    lan_ips = get_local_lan_ips()
    if not lan_ips or len(lan_ips[0].split('.')) != 4:
        return '', []
    base_ip = lan_ips[0]
    prefix = '.'.join(base_ip.split('.')[:3])
    hosts = [f'{prefix}.{i}' for i in range(1, 255) if f'{prefix}.{i}' != base_ip]
    def _probe(ip):
        return {'ip': ip, 'port': port} if test_tcp_printer(ip, port, timeout=timeout)[0] else None
    with ThreadPoolExecutor(max_workers=64) as pool:
        found = [res for res in pool.map(_probe, hosts) if res is not None]
    found.sort(key=lambda item: int(item['ip'].split('.')[-1]))
    return f'{prefix}.*', found
def _save_shared_db_locked(db):
    _atomic_write_json(SHARED_DB_PATH, db)
def _load_shared_db_locked():
    now_iso = datetime.now().isoformat()
    default_db = {'schemaVersion': SPEC_SCHEMA_VERSION, 'revision': 0, 'updatedAt': now_iso, 'drinks': [], 'toppings': [], 'salesRecords': [], 'auditLogs': [], 'deletedSaleIds': []}
    if not os.path.exists(SHARED_DB_PATH):
        _save_shared_db_locked(default_db)
        return default_db
    loaded = _read_json_dict(SHARED_DB_PATH)
    if not loaded:
        return default_db
    return {'schemaVersion': SPEC_SCHEMA_VERSION, 'revision': int(loaded.get('revision') or 0), 'updatedAt': str(loaded.get('updatedAt') or now_iso), **{k: (loaded.get(k) if isinstance(loaded.get(k), list) else []) for k in ('drinks', 'toppings', 'salesRecords', 'auditLogs', 'deletedSaleIds')}}
def _pick_newer_sale_record(existing, incoming):
    st_ex, st_in = str(existing.get('status') or 'ACTIVE').upper(), str(incoming.get('status') or 'ACTIVE').upper()
    adj_ex, adj_in = str(existing.get('adjustedAt') or ''), str(incoming.get('adjustedAt') or '')
    if adj_in and adj_in > adj_ex:
        return incoming
    if adj_ex and adj_ex > adj_in:
        return existing
    if st_ex == 'ACTIVE' and st_in != 'ACTIVE':
        return incoming
    if st_in == 'ACTIVE' and st_ex != 'ACTIVE':
        return existing
    return incoming if len(json.dumps(incoming, ensure_ascii=False)) >= len(json.dumps(existing, ensure_ascii=False)) else existing
def _merge_shared_db_locked(payload):
    db, now_iso, changed = _load_shared_db_locked(), datetime.now().isoformat(), False
    deleted_set = set(str(x) for x in (db.get('deletedSaleIds') or []) if x)
    if isinstance(payload.get('deletedSaleIds'), list):
        for x in payload['deletedSaleIds']:
            if x and str(x) not in deleted_set:
                deleted_set.add(str(x))
                changed = True
    for k in ('drinks', 'toppings'):
        if isinstance(payload.get(k), list) and (payload.get('replaceMenu') is True or not db[k]) and payload[k] != db[k]:
            db[k], changed = payload[k], True
    if payload.get('resetAll') is True:
        db['drinks'], db['toppings'], db['salesRecords'], db['auditLogs'], changed = [], [], [], [], True
    else:
        sales_by_id = {str(r['id']): r for r in (db.get('salesRecords') or []) if isinstance(r, dict) and r.get('id') and str(r['id']) not in deleted_set}
        if isinstance(payload.get('salesRecords'), list):
            for rec in payload['salesRecords']:
                if not isinstance(rec, dict) or not rec.get('id') or str(rec['id']) in deleted_set:
                    continue
                rid = str(rec['id'])
                if rid not in sales_by_id:
                    sales_by_id[rid], changed = rec, True
                else:
                    picked = _pick_newer_sale_record(sales_by_id[rid], rec)
                    if picked != sales_by_id[rid]:
                        sales_by_id[rid], changed = picked, True
        next_sales = sorted(sales_by_id.values(), key=lambda r: str(r.get('createdAt') or ''), reverse=True)
        if next_sales != db['salesRecords']:
            db['salesRecords'], changed = next_sales, True
        logs_by_id = {str(l['id']): l for l in (db.get('auditLogs') or []) if isinstance(l, dict) and l.get('id') and (str(l.get('actionType') or '').upper() == 'DELETE' or (str(l.get('originalRecordId') or '') not in deleted_set and str(l.get('newRecordId') or '') not in deleted_set))}
        if isinstance(payload.get('auditLogs'), list):
            for log in payload['auditLogs']:
                if not isinstance(log, dict) or not log.get('id'):
                    continue
                lid = str(log['id'])
                if str(log.get('actionType') or '').upper() != 'DELETE' and (str(log.get('originalRecordId') or '') in deleted_set or str(log.get('newRecordId') or '') in deleted_set):
                    continue
                if lid not in logs_by_id:
                    logs_by_id[lid], changed = log, True
        next_logs = sorted(logs_by_id.values(), key=lambda l: str(l.get('createdAt') or ''), reverse=True)
        if next_logs != db['auditLogs']:
            db['auditLogs'], changed = next_logs, True
    db['deletedSaleIds'] = list(deleted_set)[-2000:]
    if changed:
        db['revision'], db['updatedAt'] = int(db.get('revision') or 0) + 1, now_iso
        _save_shared_db_locked(db)
    return db
class PosPrintRequestHandler(SimpleHTTPRequestHandler):
    def log_message(self, format, *args):
        try:
            super().log_message(format, *args)
        except Exception:
            pass
    def end_headers(self):
        origin = self.headers.get('Origin') or '*'
        self.send_header('Access-Control-Allow-Origin', origin)
        if origin != '*':
            self.send_header('Vary', 'Origin')
        self.send_header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
        self.send_header('Access-Control-Allow-Headers', 'Content-Type, Accept, Origin, X-Requested-With, Access-Control-Request-Private-Network')
        self.send_header('Access-Control-Allow-Private-Network', 'true')
        self.send_header('Access-Control-Max-Age', '86400')
        super().end_headers()
    def _send_json(self, code, payload):
        body = json.dumps(payload, ensure_ascii=False).encode('utf-8')
        self.send_response(code)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def _err(self, code, msg):
        self._send_json(code, {'ok': False, 'error': msg})
    def _read_json_body(self):
        raw = self.rfile.read(int(self.headers.get('Content-Length') or '0'))
        return json.loads(raw.decode('utf-8')) if raw else {}
    def _account_payload(self, username, store):
        accounts = store.get('accounts', {})
        entry = accounts.get(username) if username else None
        return {
            'ok': True, 'username': username, 'hasSavedAccount': bool(username and username in accounts),
            'printer': entry['printer'] if isinstance(entry, dict) else dict(DEFAULT_PRINTER_SETTINGS),
            'updatedAt': entry.get('updatedAt', '') if isinstance(entry, dict) else '',
            'defaultPrinter': DEFAULT_PRINTER_SETTINGS, 'accounts': accounts, 'users': store.get('users', []),
        }
    def _sync_payload(self, db, acct_store):
        bridge_cfg, lan_ips = get_bridge_config(), get_local_lan_ips()
        lan_url = str(bridge_cfg.get('lanUrl') or (f'http://{lan_ips[0]}:{PORT}' if lan_ips else f'http://localhost:{PORT}'))
        return {
            'ok': True, 'revision': db.get('revision', 0), 'updatedAt': db.get('updatedAt', ''),
            'drinks': db.get('drinks', []), 'toppings': db.get('toppings', []),
            'salesRecords': db.get('salesRecords', []), 'auditLogs': db.get('auditLogs', []),
            'deletedSaleIds': db.get('deletedSaleIds', []), 'users': acct_store.get('users', []),
            'accounts': acct_store.get('accounts', {}), 'defaultPrinter': acct_store.get('defaultPrinter', DEFAULT_PRINTER_SETTINGS),
            'httpsBridgeUrl': str(bridge_cfg.get('httpsBridgeUrl') or ''), 'lanUrl': lan_url,
            'gdriveServerUrl': str(bridge_cfg.get('gdriveServerUrl') or ''),
            'gdriveFolderUrl': str(bridge_cfg.get('gdriveFolderUrl') or ''), 'gdriveSheetUrl': str(bridge_cfg.get('gdriveSheetUrl') or ''),
        }, bridge_cfg
    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header('Content-Length', '0')
        self.end_headers()
    def do_GET(self):
        parsed = urlparse(self.path)
        clean_path, qs = parsed.path, parse_qs(parsed.query)
        if clean_path == '/api/account/settings':
            username = str((qs.get('username') or [''])[0]).strip().lower()
            with SETTINGS_LOCK:
                store = _load_account_settings_store_locked()
            return self._send_json(200, self._account_payload(username, store))
        if clean_path == '/api/gdrive/config':
            cfg = get_bridge_config()
            return self._send_json(200, {'ok': True, 'gdriveServerUrl': str(cfg.get('gdriveServerUrl') or ''), 'gdriveFolderUrl': str(cfg.get('gdriveFolderUrl') or ''), 'gdriveSheetUrl': str(cfg.get('gdriveSheetUrl') or ''), 'lanUrl': str(cfg.get('lanUrl') or '')})
        if clean_path == '/api/db/sync':
            with SHARED_DB_LOCK:
                db = _load_shared_db_locked()
            with SETTINGS_LOCK:
                acct_store = _load_account_settings_store_locked()
            return self._send_json(200, self._sync_payload(db, acct_store)[0])
        if clean_path == '/api/printer/scan':
            scan_port = _safe_int((qs.get('port') or ['9100'])[0], 9100)
            subnet, printers = scan_lan_printers(port=scan_port)
            return self._send_json(200, {'ok': True, 'subnet': subnet, 'port': scan_port, 'printers': printers, 'localLanIps': get_local_lan_ips()})
        if clean_path == '/api/printer/status':
            mode, lan_ip, lan_port = str((qs.get('mode') or ['USB'])[0]).upper(), str((qs.get('lanIp') or [''])[0]).strip(), _safe_int((qs.get('lanPort') or ['9100'])[0], 9100)
            dev_path = find_usb_printer_path()
            usb_connected = bool(dev_path)
            tcp_connected, tcp_error = test_tcp_printer(lan_ip, lan_port) if (mode == 'LAN_DIRECT' and lan_ip) else (False, '')
            bridge_cfg, lan_ips = get_bridge_config(), get_local_lan_ips()
            lan_url = str(bridge_cfg.get('lanUrl') or (f'http://{lan_ips[0]}:{PORT}' if lan_ips else f'http://localhost:{PORT}'))
            return self._send_json(200, {
                'ok': True, 'connected': tcp_connected if mode == 'LAN_DIRECT' else usb_connected,
                'usbConnected': usb_connected, 'tcpConnected': tcp_connected, 'tcpError': tcp_error,
                'connectionMode': mode, 'printerModel': 'ANTECH AP3120USE', 'devicePath': dev_path or '',
                'localLanIps': lan_ips, 'lanUrl': lan_url, 'bridgePort': PORT,
                'httpsBridgeUrl': str(bridge_cfg.get('httpsBridgeUrl') or ''),
                'gdriveServerUrl': str(bridge_cfg.get('gdriveServerUrl') or ''),
                'gdriveFolderUrl': str(bridge_cfg.get('gdriveFolderUrl') or ''), 'gdriveSheetUrl': str(bridge_cfg.get('gdriveSheetUrl') or ''),
                'hardwareSpecs': HARDWARE_SPECS, 'paperPresets': PAPER_PRESETS, 'paperSize': '50x30', 'defaultCommand': 'TSPL',
            })
        super().do_GET()
    def do_POST(self):
        clean_path = urlparse(self.path).path
        if clean_path not in ('/api/gdrive/config', '/api/db/sync', '/api/account/settings', '/api/printer/print', '/api/printer/raw'):
            return self._err(404, 'Not found')
        try:
            payload = self._read_json_body()
        except Exception as exc:
            return self._err(400, f'Invalid JSON: {exc}')
        if clean_path == '/api/gdrive/config':
            override = {k: str(payload.get(k) or '').strip() for k in ('gdriveServerUrl', 'gdriveFolderUrl', 'gdriveSheetUrl')}
            saved_cfg = _save_wifi_bridge_config(port=PORT, gdrive_override=override)
            threading.Thread(target=_publish_bridge_config_to_gh_pages, daemon=True).start()
            remote_res = None
            if payload.get('syncNow') is not False and saved_cfg.get('gdriveServerUrl'):
                remote_res = _sync_local_db_with_gdrive(saved_cfg['gdriveServerUrl'], saved_cfg.get('gdriveFolderUrl', ''), full_migration=bool(payload.get('fullMigration')))
                saved_cfg = get_bridge_config()
            return self._send_json(200, {'ok': True, 'gdriveServerUrl': str(saved_cfg.get('gdriveServerUrl') or ''), 'gdriveFolderUrl': str(saved_cfg.get('gdriveFolderUrl') or ''), 'gdriveSheetUrl': str(saved_cfg.get('gdriveSheetUrl') or ''), 'synced': bool(remote_res and remote_res.get('ok'))})
        if clean_path == '/api/db/sync':
            with SHARED_DB_LOCK:
                prev_rev = int(_load_shared_db_locked().get('revision') or 0)
                db = _merge_shared_db_locked(payload)
                db_changed = int(db.get('revision') or 0) != prev_rev
            changed_users, changed_accounts = False, False
            push_users = payload.get('replaceUsers') is True
            with SETTINGS_LOCK:
                acct_store = _load_account_settings_store_locked()
                incoming_users = _normalize_users_list(payload.get('users'))
                if incoming_users is not None:
                    if push_users or not acct_store.get('users'):
                        if incoming_users != acct_store.get('users'):
                            acct_store['users'], changed_users = incoming_users, True
                        if push_users:
                            acct_store.setdefault('accounts', {})[_USERS_REGISTRY_KEY] = _make_users_registry_entry(incoming_users)
                            changed_accounts = True
                if isinstance(payload.get('accounts'), dict) and _merge_accounts_into_store(acct_store, payload['accounts'], force=bool(payload.get('fullMigration'))):
                    changed_accounts = True
                if changed_users or changed_accounts:
                    _save_account_settings_store_locked(acct_store)
            resp_data, bridge_cfg = self._sync_payload(db, acct_store)
            self._send_json(200, resp_data)
            if bridge_cfg.get('gdriveServerUrl') and not payload.get('_fromGdriveMirror') and not payload.get('clientSyncedGdrive') and (db_changed or changed_users or changed_accounts):
                threading.Thread(target=_sync_local_db_with_gdrive, kwargs={'replace_users': bool(push_users and changed_users)}, daemon=True).start()
            return
        if clean_path == '/api/account/settings':
            username, now_iso, changed_settings, users_changed = str(payload.get('username') or '').strip().lower(), datetime.now().isoformat(), False, False
            with SETTINGS_LOCK:
                store = _load_account_settings_store_locked()
                actor_user = next((u for u in (store.get('users') or []) if isinstance(u, dict) and str(u.get('username') or '').strip().lower() == username), None)
                is_actor_admin = (username == ROOT_ADMIN_USERNAME) or bool(actor_user and actor_user.get('role') == 'admin')
                if username and username != _USERS_REGISTRY_KEY and isinstance(payload.get('printer'), dict):
                    raw_printer = payload['printer']
                    updated_at = str(payload.get('updatedAt') or raw_printer.get('updatedAt') or now_iso)
                    prev_entry = store['accounts'].get(username)
                    if not prev_entry or updated_at >= str((prev_entry or {}).get('updatedAt') or ''):
                        next_entry = {'printer': normalize_printer_settings(raw_printer, DEFAULT_PRINTER_SETTINGS), 'updatedAt': updated_at}
                        if prev_entry != next_entry:
                            store['accounts'][username], changed_settings = next_entry, True
                incoming_users = _normalize_users_list(payload.get('users'))
                if incoming_users is not None and (payload.get('replaceUsers') is True or not store.get('users')) and (is_actor_admin or not store.get('users')) and incoming_users != store.get('users'):
                    store['users'], users_changed, changed_settings = incoming_users, True, True
                    if payload.get('replaceUsers') is True:
                        store.setdefault('accounts', {})[_USERS_REGISTRY_KEY] = _make_users_registry_entry(incoming_users, now_iso)
                if isinstance(payload.get('accounts'), dict) and _merge_accounts_into_store(store, payload['accounts'], force=False):
                    changed_settings = True
                if changed_settings:
                    _save_account_settings_store_locked(store)
            bridge_cfg = get_bridge_config()
            if changed_settings and bridge_cfg.get('gdriveServerUrl') and not payload.get('clientSyncedGdrive'):
                threading.Thread(target=_sync_local_db_with_gdrive, kwargs={'replace_users': bool(users_changed and payload.get('replaceUsers') is True)}, daemon=True).start()
            return self._send_json(200, self._account_payload(username, store))
        connection_mode = str(payload.get('connectionMode') or 'USB').upper()
        lan_ip = str(payload.get('lanIp') or '').strip()
        lan_port = _safe_int(payload.get('lanPort'), 9100 if connection_mode == 'LAN_DIRECT' else PORT)
        dev_path = ''
        if connection_mode == 'LAN_DIRECT':
            if not lan_ip:
                return self._err(400, 'Chưa nhập địa chỉ IP Wi-Fi / LAN của máy in (cổng 9100).')
            target = f'tcp://{lan_ip}:{lan_port}'
        else:
            dev_path = find_usb_printer_path() or ''
            if not dev_path:
                return self._err(503, 'Không tìm thấy máy in ANTECH qua cổng USB. Kiểm tra nguồn và cáp USB.')
            target = dev_path
        send_packet = lambda b: write_raw_tcp(lan_ip, lan_port, b) if connection_mode == 'LAN_DIRECT' else write_raw_usb(dev_path, b)
        if clean_path == '/api/printer/raw':
            try:
                raw_b64 = str(payload.get('rawBase64') or '').strip()
                if not raw_b64:
                    return self._err(400, 'Thiếu dữ liệu rawBase64 để in')
                return self._send_json(200, {'ok': True, 'action': 'raw', 'connectionMode': connection_mode, 'target': target, 'bytesWritten': send_packet(base64.b64decode(raw_b64))})
            except Exception as exc:
                return self._err(500, str(exc))
        command = str(payload.get('command') or 'TSPL').upper()
        geom = resolve_paper_geometry(str(payload.get('paperSize') or '50x30'), payload.get('leftOffsetMm'), payload.get('gapMm'), payload.get('customSpecs'))
        orders = payload.get('orders') or []
        if not orders:
            return self._err(400, 'Danh sách đơn cần in đang trống')
        total_bytes, tickets_printed = 0, 0
        try:
            total_orders = len(orders)
            for idx, order in enumerate(orders, start=1):
                mono, png_rows, pw, ph = render_ticket_bitmap(order, geom, idx, total_orders)
                save_preview_png(png_rows, pw, ph, PREVIEW_PNG_PATH)
                packet = build_tspl_packet(mono, geom, invert=bool(payload.get('tsplInvert', True))) if command == 'TSPL' else build_escpos_packet(mono, geom)
                total_bytes += send_packet(packet)
                tickets_printed += 1
            eff_specs = {**HARDWARE_SPECS, 'dpi': geom['dpi'], 'dotsPerMm': geom['dotsPerMm'], 'headWidthMm': geom['headWidthMm'], 'maxSpeed': geom['maxSpeed']}
            self._send_json(200, {
                'ok': True, 'printerModel': 'ANTECH AP3120USE', 'connectionMode': connection_mode, 'target': target,
                'devicePath': dev_path, 'command': command, 'paperSize': geom['paperKey'],
                'contentWMm': geom['contentWMm'], 'contentHMm': geom['contentHMm'], 'leftOffsetMm': geom['leftOffsetMm'],
                'feedMm': geom['feedMm'], 'defaultFeedMm': geom['defaultFeedMm'], 'useDefaultFeed': geom['useDefaultFeed'],
                'gapMm': geom['gapMm'], 'dpi': geom['dpi'], 'headWidthMm': geom['headWidthMm'], 'maxSpeed': geom['maxSpeed'],
                'hardwareSpecs': eff_specs, 'contentDots': f"{geom['contentW']}x{geom['contentH']}",
                'offsetDots': geom['offsetDots'], 'feedDots': geom['feedDots'],
                'ticketsPrinted': tickets_printed, 'bytesWritten': total_bytes, 'previewPng': 'last_printed_50x30.png',
            })
        except Exception as exc:
            self._err(500, str(exc))
class ReusableThreadingHTTPServer(ThreadingHTTPServer):
    allow_reuse_address, daemon_threads = True, True
class DualStackThreadingHTTPServer(ReusableThreadingHTTPServer):
    address_family = socket.AF_INET6
    def server_bind(self):
        try:
            self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
        except Exception:
            pass
        return super().server_bind()
def main():
    if sys.stdout is None or sys.stderr is None:
        log_f = open(os.path.join(WEB_DIR, 'print_server.log'), 'a', encoding='utf-8', buffering=1)
        if sys.stdout is None:
            sys.stdout = log_f
        if sys.stderr is None:
            sys.stderr = log_f
    handler = functools.partial(PosPrintRequestHandler, directory=WEB_DIR)
    try:
        server, bind_desc = DualStackThreadingHTTPServer(('::', PORT), handler), f'http://[::]:{PORT}'
    except Exception:
        server, bind_desc = ReusableThreadingHTTPServer(('0.0.0.0', PORT), handler), f'http://0.0.0.0:{PORT}'
    threading.Thread(target=_update_wifi_lan_bridge_config, args=(PORT,), daemon=True).start()
    print(f'POS USB Print Server running on {bind_desc} (dir={WEB_DIR})', flush=True)
    server.serve_forever()
if __name__ == '__main__':
    main()
