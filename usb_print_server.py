"""Local HTTP + Direct USB Thermal Printer Server for ANTECH AP3120USE.

Supports standard label & receipt paper sizes (50x30, 40x30, 50x40, 35x22, K58, K80),
24-row ESC/POS strip chunking, horizontal offset alignment, and TSPL gap-sensor mode.

Exposes:
  - GET  /api/printer/status
  - POST /api/printer/print
  - POST /api/printer/raw
  - GET  /api/account/settings
  - POST /api/account/settings
  - GET  /api/db/sync
  - POST /api/db/sync
"""

from concurrent.futures import ThreadPoolExecutor
import base64
import ctypes
from ctypes import wintypes
from datetime import datetime
import functools
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
from urllib.parse import parse_qs, urlparse
from urllib.request import Request as UrlRequest, urlopen
import winreg
import zlib

PORT = 8090
WEB_DIR = os.path.dirname(os.path.abspath(__file__))
PREVIEW_PNG_PATH = os.path.join(WEB_DIR, 'last_printed_50x30.png')
ACCOUNT_SETTINGS_PATH = os.path.join(WEB_DIR, 'pos_account_settings.json')
SHARED_DB_PATH = os.path.join(WEB_DIR, 'pos_shared_db.json')
BRIDGE_CONFIG_PATH = os.path.join(WEB_DIR, 'bridge_config.json')
DEFAULT_GDRIVE_SERVER_URL = 'https://script.google.com/macros/s/AKfycbynlrFH1hHk8kFoRZ6wRDiEayYG8w6QlKyzx9XuR0UImyMZ0H6q09-IaKyIGJtQEn5t/exec'
SPEC_SCHEMA_VERSION = 24
SETTINGS_LOCK = threading.Lock()
SHARED_DB_LOCK = threading.Lock()
BRIDGE_PUBLISH_LOCK = threading.Lock()
GDRIVE_SYNC_LOCK = threading.Lock()
_SUBPROCESS_FLAGS = getattr(subprocess, 'CREATE_NO_WINDOW', 0) if os.name == 'nt' else 0

DEFAULT_PRINTER_SETTINGS = {
    'connectionMode': 'NONE',
    'lanIp': '192.168.1.111',
    'lanPort': 9100,
    'iosPrintMethod': 'SHORTCUT',
    'iosShortcutName': 'POSprint',
    'androidWebMethod': 'APK_BRIDGE',
    'autoPrint': True,
    'command': 'TSPL',
    'paperSize': '50x30',
    'tsplInvert': True,
    'customSpecs': None,
}

DOTS_PER_MM = 8  # 203 DPI thermal head (~8 dots/mm)

HARDWARE_SPECS = {
    'model': 'ANTECH AP3120USE',
    'driverName': 'Anviet RP3xx Series',
    'usbVidPid': 'VID_0FE6&PID_811E',
    'dpi': 203,
    'dotsPerMm': DOTS_PER_MM,
    'headWidthMm': 80,
    'supportedWidthsMm': '20 - 82 mm',
    'maxSpeed': '125 - 150 mm/s',
    'supportedCommands': ['ESCPOS', 'TSPL'],
    'stripRows': 24,
}

PAPER_PRESETS = {
    '50x30': {
        'label': 'Tem 50 x 30 mm (Chuẩn Sapo trà sữa)',
        'widthMm': 50,
        'heightMm': 30,
        'contentWMm': 44,
        'contentHMm': 24,
        'leftOffsetMm': 22,
        'feedMm': 8,
        'gapMm': 2,
        'isLabel': True,
    },
    '40x30': {
        'label': 'Tem 40 x 30 mm (Tem nhỏ)',
        'widthMm': 40,
        'heightMm': 30,
        'contentWMm': 34,
        'contentHMm': 14,
        'leftOffsetMm': 27,
        'feedMm': 18,
        'gapMm': 2,
        'isLabel': True,
    },
    '50x40': {
        'label': 'Tem 50 x 40 mm (Tem lớn)',
        'widthMm': 50,
        'heightMm': 40,
        'contentWMm': 44,
        'contentHMm': 24,
        'leftOffsetMm': 22,
        'feedMm': 18,
        'gapMm': 2,
        'isLabel': True,
    },
    '35x22': {
        'label': 'Tem 35 x 22 mm (Tem giá/mã)',
        'widthMm': 35,
        'heightMm': 22,
        'contentWMm': 30,
        'contentHMm': 10,
        'leftOffsetMm': 29,
        'feedMm': 14,
        'gapMm': 2,
        'isLabel': True,
    },
    'K58': {
        'label': 'Bill cuộn 58 mm (K58 liên tục)',
        'widthMm': 58,
        'heightMm': 45,
        'contentWMm': 54,
        'contentHMm': 45,
        'leftOffsetMm': 14,
        'feedMm': 6,
        'gapMm': 0,
        'isLabel': False,
    },
    'K80': {
        'label': 'Bill cuộn 80 mm (K80 liên tục)',
        'widthMm': 72,
        'heightMm': 50,
        'contentWMm': 68,
        'contentHMm': 50,
        'leftOffsetMm': 0,
        'feedMm': 6,
        'gapMm': 0,
        'isLabel': False,
    },
}

USBPRINT_CLASS_GUID = '{28d78fad-5a12-11d1-ae5b-0000f803a8c2}'
GENERIC_WRITE = 0x40000000
FILE_SHARE_READ = 0x00000001
FILE_SHARE_WRITE = 0x00000002
OPEN_EXISTING = 3
INVALID_HANDLE_VALUE = ctypes.c_void_p(-1).value

kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)
user32 = ctypes.WinDLL('user32', use_last_error=True)
gdi32 = ctypes.WinDLL('gdi32', use_last_error=True)

kernel32.CreateFileW.argtypes = [
    wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD,
    ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p
]
kernel32.CreateFileW.restype = wintypes.HANDLE

kernel32.WriteFile.argtypes = [
    wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD,
    ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p
]
kernel32.WriteFile.restype = wintypes.BOOL
kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
kernel32.CloseHandle.restype = wintypes.BOOL


class BITMAPINFOHEADER(ctypes.Structure):
    _fields_ = [
        ('biSize', wintypes.DWORD),
        ('biWidth', wintypes.LONG),
        ('biHeight', wintypes.LONG),
        ('biPlanes', wintypes.WORD),
        ('biBitCount', wintypes.WORD),
        ('biCompression', wintypes.DWORD),
        ('biSizeImage', wintypes.DWORD),
        ('biXPelsPerMeter', wintypes.LONG),
        ('biYPelsPerMeter', wintypes.LONG),
        ('biClrUsed', wintypes.DWORD),
        ('biClrImportant', wintypes.DWORD),
    ]


class BITMAPINFO(ctypes.Structure):
    _fields_ = [
        ('bmiHeader', BITMAPINFOHEADER),
        ('bmiColors', wintypes.DWORD * 3),
    ]


gdi32.CreateCompatibleDC.argtypes = [wintypes.HDC]
gdi32.CreateCompatibleDC.restype = wintypes.HDC
gdi32.DeleteDC.argtypes = [wintypes.HDC]
gdi32.DeleteDC.restype = wintypes.BOOL
gdi32.CreateDIBSection.argtypes = [
    wintypes.HDC, ctypes.POINTER(BITMAPINFO), wintypes.UINT,
    ctypes.POINTER(ctypes.c_void_p), wintypes.HANDLE, wintypes.DWORD
]
gdi32.CreateDIBSection.restype = wintypes.HBITMAP
gdi32.SelectObject.argtypes = [wintypes.HDC, wintypes.HGDIOBJ]
gdi32.SelectObject.restype = wintypes.HGDIOBJ
gdi32.DeleteObject.argtypes = [wintypes.HGDIOBJ]
gdi32.DeleteObject.restype = wintypes.BOOL
gdi32.GetStockObject.argtypes = [ctypes.c_int]
gdi32.GetStockObject.restype = wintypes.HGDIOBJ
gdi32.SetBkMode.argtypes = [wintypes.HDC, ctypes.c_int]
gdi32.SetBkMode.restype = ctypes.c_int
gdi32.SetTextColor.argtypes = [wintypes.HDC, wintypes.DWORD]
gdi32.SetTextColor.restype = wintypes.DWORD
gdi32.CreateFontW.argtypes = [
    ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
    ctypes.c_int, wintypes.DWORD, wintypes.DWORD, wintypes.DWORD,
    wintypes.DWORD, wintypes.DWORD, wintypes.DWORD, wintypes.DWORD,
    wintypes.DWORD, wintypes.LPCWSTR
]
gdi32.CreateFontW.restype = wintypes.HFONT
gdi32.GdiFlush.argtypes = []
gdi32.GdiFlush.restype = wintypes.BOOL

user32.FillRect.argtypes = [wintypes.HDC, ctypes.POINTER(wintypes.RECT), wintypes.HBRUSH]
user32.FillRect.restype = ctypes.c_int
user32.DrawTextW.argtypes = [
    wintypes.HDC, wintypes.LPCWSTR, ctypes.c_int,
    ctypes.POINTER(wintypes.RECT), wintypes.UINT
]
user32.DrawTextW.restype = ctypes.c_int

DT_LEFT = 0x00000000
DT_RIGHT = 0x00000002
DT_WORDBREAK = 0x00000010
DT_CALCRECT = 0x00000400
DT_NOPREFIX = 0x00000800
DT_SINGLELINE = 0x00000020
DT_END_ELLIPSIS = 0x00008000

gdi32.GetTextExtentPoint32W.argtypes = [wintypes.HDC, wintypes.LPCWSTR, ctypes.c_int, ctypes.POINTER(wintypes.SIZE)]
gdi32.GetTextExtentPoint32W.restype = wintypes.BOOL

USB_LOCK = threading.Lock()
TCP_LOCK = threading.Lock()


def get_local_lan_ips():
    """Return local Wi-Fi/LAN IPv4 addresses, prioritizing the active default-route interface."""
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
    """Check whether a LAN/Wi-Fi printer TCP socket (usually port 9100) accepts connections."""
    try:
        with socket.create_connection((host, int(port)), timeout=timeout):
            return True, ''
    except OSError as exc:
        return False, str(exc)


def write_raw_tcp(host, port, data_bytes, timeout=3.0):
    """Send raw ESC/POS or TSPL bytes directly over TCP/IP socket (port 9100)."""
    with TCP_LOCK:
        with socket.create_connection((host, int(port)), timeout=timeout) as sock:
            sock.settimeout(timeout)
            sock.sendall(data_bytes)
            return len(data_bytes)


def _test_open_write(device_path):
    h = kernel32.CreateFileW(
        device_path,
        GENERIC_WRITE,
        FILE_SHARE_READ | FILE_SHARE_WRITE,
        None,
        OPEN_EXISTING,
        0,
        None,
    )
    if h == INVALID_HANDLE_VALUE or not h:
        return False
    kernel32.CloseHandle(h)
    return True


def find_usb_printer_path():
    """Find active USBPRINT device interface path; prioritize VID_0FE6&PID_811E."""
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
                        dev_path = '\\\\?\\' + sub[4:]
                        priority = 0 if 'VID_0FE6&PID_811E' in sub.upper() else 1
                        candidates.append((priority, dev_path))
                except OSError:
                    break
    except OSError:
        return None

    candidates.sort(key=lambda item: (item[0], item[1]), reverse=False)
    vid_matches = [c[1] for c in candidates if c[0] == 0]
    other_matches = [c[1] for c in candidates if c[0] != 0]
    for path in reversed(vid_matches):
        if _test_open_write(path):
            return path
    for path in other_matches:
        if _test_open_write(path):
            return path
    return None


def write_raw_usb(device_path, data_bytes):
    """Write raw ESC/POS or TSPL bytes directly to the USB printer device handle."""
    with USB_LOCK:
        h = kernel32.CreateFileW(
            device_path,
            GENERIC_WRITE,
            FILE_SHARE_READ | FILE_SHARE_WRITE,
            None,
            OPEN_EXISTING,
            0,
            None,
        )
        if h == INVALID_HANDLE_VALUE or not h:
            err = ctypes.get_last_error()
            raise OSError(f'CreateFileW failed (Win32 error {err})')
        try:
            written_total = 0
            buf_size = len(data_bytes)
            c_buf = (ctypes.c_ubyte * buf_size).from_buffer_copy(data_bytes)
            base_ptr = ctypes.addressof(c_buf)
            while written_total < buf_size:
                chunk_len = min(4096, buf_size - written_total)
                written = wintypes.DWORD(0)
                ok = kernel32.WriteFile(
                    h,
                    ctypes.c_void_p(base_ptr + written_total),
                    chunk_len,
                    ctypes.byref(written),
                    None,
                )
                if not ok:
                    err = ctypes.get_last_error()
                    raise OSError(f'WriteFile failed (Win32 error {err})')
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


def resolve_paper_geometry(paper_key, left_offset_mm=None, gap_mm=None, custom_specs=None):
    preset = PAPER_PRESETS.get(paper_key) or PAPER_PRESETS['50x30']
    width_mm = preset['widthMm']
    height_mm = preset['heightMm']
    is_label = preset['isLabel']

    specs = custom_specs if isinstance(custom_specs, dict) else {}
    try:
        dpi = int(specs.get('dpi') or HARDWARE_SPECS['dpi'])
        dpi = max(100, min(600, dpi))
    except (TypeError, ValueError):
        dpi = HARDWARE_SPECS['dpi']
    dots_per_mm = max(4, int(round(dpi / 25.4)))

    try:
        head_width_mm = float(specs.get('headWidthMm') or HARDWARE_SPECS['headWidthMm'])
        head_width_mm = max(20.0, min(120.0, head_width_mm))
    except (TypeError, ValueError):
        head_width_mm = float(HARDWARE_SPECS['headWidthMm'])
    head_width_val = int(head_width_mm) if head_width_mm.is_integer() else round(head_width_mm, 1)

    max_speed = str(specs.get('maxSpeed') or HARDWARE_SPECS['maxSpeed']).strip() or HARDWARE_SPECS['maxSpeed']

    content_w_mm = float(preset['contentWMm'])
    content_h_mm = float(preset['contentHMm'])
    eff_offset_mm = preset['leftOffsetMm'] if left_offset_mm is None else max(0.0, float(left_offset_mm))
    eff_gap_mm = preset['gapMm'] if gap_mm is None else max(0.0, float(gap_mm))

    is_v18_schema = (specs.get('schemaVersion') or 0) == SPEC_SCHEMA_VERSION

    if is_v18_schema and specs.get('contentWMm') is not None:
        try:
            content_w_mm = max(15.0, min(80.0, float(specs['contentWMm'])))
        except (TypeError, ValueError):
            pass
    if is_v18_schema and specs.get('contentHMm') is not None:
        try:
            content_h_mm = max(10.0, min(150.0, float(specs['contentHMm'])))
        except (TypeError, ValueError):
            pass
    if is_v18_schema and specs.get('leftOffsetMm') is not None:
        try:
            eff_offset_mm = max(0.0, min(35.0, float(specs['leftOffsetMm'])))
        except (TypeError, ValueError):
            pass
    if is_v18_schema and specs.get('gapMm') is not None:
        try:
            eff_gap_mm = max(0.0, min(20.0, float(specs['gapMm'])))
        except (TypeError, ValueError):
            pass

    default_feed_mm = max(2.0, (height_mm - content_h_mm) + eff_gap_mm) if is_label else float(preset['feedMm'])
    use_default_feed = specs.get('useDefaultFeed') if is_v18_schema else True

    if use_default_feed is True or not is_v18_schema or specs.get('feedMm') is None:
        eff_feed_mm = default_feed_mm
        use_default_feed_flag = True
    else:
        try:
            eff_feed_mm = max(0.0, min(50.0, float(specs['feedMm'])))
        except (TypeError, ValueError):
            eff_feed_mm = default_feed_mm
        use_default_feed_flag = abs(eff_feed_mm - default_feed_mm) < 0.05 if use_default_feed is None else bool(use_default_feed)

    content_w = max(120, min(640, _round8(content_w_mm * dots_per_mm)))
    content_h = max(80, min(1200, _round8(content_h_mm * dots_per_mm)))
    offset_dots = max(0, min(320, (int(round(eff_offset_mm * dots_per_mm)) // 8) * 8))
    default_feed_dots = max(0, min(500, int(round(default_feed_mm * dots_per_mm))))
    feed_dots = max(0, min(500, int(round(eff_feed_mm * dots_per_mm))))

    # Optional backward compatibility for explicit dot overrides (v18 schema only)
    if is_v18_schema and specs.get('contentW') is not None and specs.get('contentWMm') is None:
        try:
            content_w = _round8(max(120, min(640, int(specs['contentW']))))
            content_w_mm = round(content_w / dots_per_mm, 1)
        except (TypeError, ValueError):
            pass
    if is_v18_schema and specs.get('contentH') is not None and specs.get('contentHMm') is None:
        try:
            content_h = _round8(max(80, min(1200, int(specs['contentH']))))
            content_h_mm = round(content_h / dots_per_mm, 1)
        except (TypeError, ValueError):
            pass
    if is_v18_schema and specs.get('offsetDots') is not None and specs.get('leftOffsetMm') is None:
        try:
            offset_dots = max(0, min(320, (int(specs['offsetDots']) // 8) * 8))
            eff_offset_mm = round(offset_dots / dots_per_mm, 1)
        except (TypeError, ValueError):
            pass
    if is_v18_schema and specs.get('feedDots') is not None and specs.get('feedMm') is None and specs.get('gapMm') is None:
        try:
            feed_dots = max(0, min(500, int(specs['feedDots'])))
        except (TypeError, ValueError):
            pass

    extra_feed_dots = 0 if (use_default_feed_flag or not is_label) else max(0, feed_dots - default_feed_dots)
    fmt_num = lambda v: int(v) if float(v).is_integer() else round(float(v), 1)
    return {
        'paperKey': paper_key if paper_key in PAPER_PRESETS else '50x30',
        'preset': preset,
        'widthMm': width_mm,
        'heightMm': height_mm,
        'contentWMm': fmt_num(content_w_mm),
        'contentHMm': fmt_num(content_h_mm),
        'leftOffsetMm': fmt_num(eff_offset_mm),
        'feedMm': fmt_num(eff_feed_mm),
        'defaultFeedMm': fmt_num(default_feed_mm),
        'useDefaultFeed': use_default_feed_flag,
        'gapMm': fmt_num(eff_gap_mm),
        'isLabel': is_label,
        'dpi': dpi,
        'dotsPerMm': dots_per_mm,
        'headWidthMm': head_width_val,
        'maxSpeed': max_speed,
        'contentW': content_w,
        'contentH': content_h,
        'offsetDots': offset_dots,
        'defaultFeedDots': default_feed_dots,
        'feedDots': feed_dots,
        'extraFeedDots': extra_feed_dots,
    }


def _make_font(height, bold=False):
    return gdi32.CreateFontW(
        -height, 0, 0, 0,
        700 if bold else 400,
        0, 0, 0,
        1, 0, 0, 3, 0,  # DEFAULT_CHARSET, NONANTIALIASED_QUALITY
        'Tahoma',
    )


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
    """Measure single-line pixel width of `text` rendered with `font`."""
    size = wintypes.SIZE(0, 0)
    gdi32.SelectObject(hdc, font)
    ok = gdi32.GetTextExtentPoint32W(hdc, text, len(text), ctypes.byref(size))
    return int(size.cx) if ok else 0


def _format_ticket_toppings_line(toppings):
    if not toppings:
        return 'Không topping'
    swaps = []
    extras = []
    for item in toppings:
        s = str(item or '').strip()
        if not s:
            continue
        if s.startswith('Đổi:'):
            swaps.append(s)
        else:
            extras.append(s)
    if swaps and extras:
        return ', '.join(swaps) + ', + ' + ', '.join(extras)
    if swaps:
        return ', '.join(swaps)
    if extras:
        return '+ ' + ', '.join(extras)
    return 'Không topping'


def render_ticket_bitmap(order, geom, cup_index=1, cup_total=1):
    """Render proportional monochrome ticket bitmap matching selected paper geometry."""
    w = geom['contentW']
    h = geom['contentH']
    paper_key = geom['paperKey']

    hdc = gdi32.CreateCompatibleDC(None)
    bmi = BITMAPINFO()
    bmi.bmiHeader.biSize = ctypes.sizeof(BITMAPINFOHEADER)
    bmi.bmiHeader.biWidth = w
    bmi.bmiHeader.biHeight = -h  # top-down DIB
    bmi.bmiHeader.biPlanes = 1
    bmi.bmiHeader.biBitCount = 32
    bmi.bmiHeader.biCompression = 0

    bits_ptr = ctypes.c_void_p()
    hbmp = gdi32.CreateDIBSection(hdc, ctypes.byref(bmi), 0, ctypes.byref(bits_ptr), None, 0)
    if not hbmp:
        gdi32.DeleteDC(hdc)
        raise RuntimeError('CreateDIBSection failed')

    old_bmp = gdi32.SelectObject(hdc, hbmp)
    white_brush = gdi32.GetStockObject(0)
    black_brush = gdi32.GetStockObject(4)

    try:
        user32.FillRect(hdc, ctypes.byref(wintypes.RECT(0, 0, w, h)), white_brush)
        gdi32.SetBkMode(hdc, 1)
        gdi32.SetTextColor(hdc, 0x00000000)

        scale = min(w / 368.0, h / 200.0)
        scale = max(0.72, min(1.35, scale))
        is_sapo_112 = h <= 120
        is_compact = h <= 144

        if is_sapo_112:
            f_drink_size = 13
            # Sapo FnB 50x30 compact standard: fits within y=0..105 with 7px blank bottom guard
            f_hdr = _make_font(12, bold=True)
            f_small = _make_font(11, bold=False)
            f_cust = _make_font(11, bold=True)
            f_drink = _make_font(13, bold=True)
            f_opt = _make_font(11, bold=False)
            f_total_lbl = _make_font(11, bold=True)
            f_total_val = _make_font(14, bold=True)
        elif is_compact:
            f_drink_size = 14
            f_hdr = _make_font(13, bold=True)
            f_small = _make_font(11, bold=False)
            f_cust = _make_font(12, bold=True)
            f_drink = _make_font(14, bold=True)
            f_opt = _make_font(11, bold=False)
            f_total_lbl = _make_font(12, bold=True)
            f_total_val = _make_font(15, bold=True)
        else:
            f_drink_size = max(16, int(22 * scale))
            f_hdr = _make_font(max(12, int(15 * scale)), bold=True)
            f_small = _make_font(max(11, int(14 * scale)), bold=False)
            f_cust = _make_font(max(13, int(16 * scale)), bold=True)
            f_drink = _make_font(f_drink_size, bold=True)
            f_opt = _make_font(max(12, int(16 * scale)), bold=False)
            f_total_lbl = _make_font(max(12, int(16 * scale)), bold=True)
            f_total_val = _make_font(max(17, int(23 * scale)), bold=True)

        pad_x = 8
        created_at = order.get('createdAt') or ''
        try:
            dt = datetime.fromisoformat(created_at.replace('Z', '+00:00')).astimezone()
            time_str = dt.strftime('%H:%M %d/%m')
        except Exception:
            time_str = datetime.now().strftime('%H:%M %d/%m')

        # Standard Sapo label template:
        #   CÀ CÊ ................ HH:MM dd/mm   (header, rule)
        #   Khách: <name> .............. [TM/CK]
        #   1x Drink (M)
        #   Đường .. • ..đá
        #   + Topping
        #   ---------------------------------------
        #   TỔNG (50x30): ............. 34.000 đ
        cup_suffix = f' • {cup_index}/{cup_total}' if cup_total > 1 else ''
        if is_sapo_112:
            hdr_bottom, cust_gap, cust_h = 14, 1, 13
            opt_line_h = 13
            footer_h = 24
            rule1_h = rule2_h = 1
            top_pad, total_pad = 0, 2
            total_bottom = min(h - 7, h - footer_h + 18)
        elif is_compact:
            hdr_bottom, cust_gap, cust_h = 16, 2, 15
            opt_line_h = 14
            footer_h = 24
            rule1_h = rule2_h = 2
            top_pad, total_pad = 1, 4
            total_bottom = h - 1
        else:
            hdr_bottom = max(21, int(22 * scale))
            cust_gap = 3
            cust_h = max(18, int(20 * scale))
            opt_line_h = max(17, int(19 * scale))
            footer_h = max(30, int(35 * scale))
            rule1_h = rule2_h = 2
            top_pad, total_pad = 1, 7
            total_bottom = h - 1

        _draw_text(hdc, f_hdr, 'CÀ CÊ', pad_x, 0 if is_sapo_112 else (1 if is_compact else 2), w // 2 + 12, hdr_bottom, DT_LEFT)
        _draw_text(hdc, f_small, f'{time_str}{cup_suffix}', w // 2 - 20, 1 if is_sapo_112 else (2 if is_compact else 3), w - pad_x, hdr_bottom, DT_RIGHT)

        rule1_y = hdr_bottom + 1
        user32.FillRect(hdc, ctypes.byref(wintypes.RECT(pad_x, rule1_y, w - pad_x, rule1_y + rule1_h)), black_brush)

        cust_raw = str(order.get('customerName') or '').strip()
        cust_label = f'Khách: {cust_raw}' if cust_raw else 'Khách: Khách lẻ'
        pm_raw = str(order.get('paymentMethod') or 'CASH').upper()
        pm_tag = '[CK]' if pm_raw == 'TRANSFER' else '[TM]'

        cust_top = rule1_y + cust_gap
        pm_w = max(46, int(52 * scale))
        _draw_text(
            hdc, f_cust, cust_label,
            pad_x, cust_top, w - pad_x - pm_w, cust_top + cust_h, DT_LEFT | DT_END_ELLIPSIS
        )
        _draw_text(
            hdc, f_cust, pm_tag,
            w - pad_x - pm_w, cust_top, w - pad_x, cust_top + cust_h, DT_RIGHT
        )

        qty = int(order.get('quantity') or 1)
        drink_name = str(order.get('drinkName') or 'Đồ uống')
        size = str(order.get('size') or 'M')
        drink_text = f'{qty}x {drink_name} ({size})'

        note_raw = str(order.get('note') or '').strip()
        has_note = bool(note_raw)
        opt_line_h_eff = max(11, opt_line_h - 2) if has_note else opt_line_h
        reserve_opts_h = (opt_line_h_eff * 3 + 3) if has_note else (opt_line_h * 2 + 2)

        rule2_y = h - footer_h
        body_top = (cust_top + cust_h + (2 if is_sapo_112 else 4)) if has_note else (cust_top + cust_h + opt_line_h // 2)

        f_drink_eff = f_drink
        f_drink_small = None
        measured_drink_h = _measure_text_height(
            hdc, f_drink, drink_text, w - 2 * pad_x, DT_LEFT | DT_WORDBREAK
        )
        if is_sapo_112 and measured_drink_h > 20:
            f_drink_small = _make_font(12, bold=True)
            f_drink_eff = f_drink_small
            measured_drink_h = _measure_text_height(
                hdc, f_drink_eff, drink_text, w - 2 * pad_x, DT_LEFT | DT_WORDBREAK
            )
        avail_drink = rule2_y - reserve_opts_h - body_top
        # Prefer a compact 2-line drink title that leaves room for sugar/ice + toppings (+ optional Note).
        # DrawTextW under GDI CALCRECT ignores DT_WORDBREAK, so wrap explicitly: the
        # longest word that fits max_width * 2 tells us whether 2 lines are feasible.
        words = drink_text.split()
        widest = max(words, key=len) if words else ''
        shrink = f_drink_size
        min_drink_sz = 13 if has_note else 15
        while shrink > min_drink_sz:
            cand = _make_font(shrink, bold=True)
            cw = _measure_text_width(hdc, cand, widest)
            ch = _measure_text_height(hdc, cand, drink_text, w - 2 * pad_x, DT_LEFT | DT_SINGLELINE)
            if cw <= (w - 2 * pad_x) and ch * 2 + 2 <= avail_drink:
                if f_drink_small is not None:
                    gdi32.DeleteObject(f_drink_small)
                f_drink_small = cand
                f_drink_eff = cand
                measured_drink_h = _measure_text_height(
                    hdc, f_drink_eff, drink_text, w - 2 * pad_x, DT_LEFT | DT_WORDBREAK
                )
                break
            gdi32.DeleteObject(cand)
            shrink -= 1
        # Measuring leaves the last candidate font selected in the DC; restore the DIB
        # so the body rows are drawn into the bitmap, not the screen DC.
        gdi32.SelectObject(hdc, hbmp)
        drink_bottom = min(rule2_y - reserve_opts_h, body_top + measured_drink_h)

        _draw_text(
            hdc, f_drink_eff, drink_text,
            pad_x, body_top, w - pad_x, drink_bottom, DT_LEFT | DT_WORDBREAK
        )
        if f_drink_small is not None:
            gdi32.DeleteObject(f_drink_small)

        sugar = str(order.get('sugarLevel') or '100%')
        ice = str(order.get('iceLevel') or 'Bình thường')
        opt_top = drink_bottom + (1 if has_note else 2)
        _draw_text(
            hdc, f_opt, f'Đường {sugar} • {ice}',
            pad_x, opt_top, w - pad_x, min(rule2_y - 1, opt_top + opt_line_h_eff), DT_LEFT | DT_END_ELLIPSIS
        )

        top_top = opt_top + opt_line_h_eff + (0 if has_note else top_pad)
        top_bottom = min(rule2_y - 1, top_top + opt_line_h_eff) if has_note else (rule2_y - 1)
        if top_top + 10 < rule2_y:
            toppings = order.get('toppings') or []
            top_text = _format_ticket_toppings_line(toppings)
            max_top_w = w - 2 * pad_x
            f_top_eff = f_opt
            f_top_custom = None
            cur_top_w = _measure_text_width(hdc, f_opt, top_text)
            if cur_top_w > max_top_w:
                top_sz = 14 if not is_sapo_112 else 10
                while top_sz >= 10:
                    cand = _make_font(top_sz, bold=False)
                    cw = _measure_text_width(hdc, cand, top_text)
                    if cw <= max_top_w or top_sz == 10:
                        f_top_custom = cand
                        f_top_eff = cand
                        break
                    gdi32.DeleteObject(cand)
                    top_sz -= 1
            gdi32.SelectObject(hdc, hbmp)
            _draw_text(
                hdc, f_top_eff, top_text,
                pad_x, top_top, w - pad_x, top_bottom, DT_LEFT | DT_END_ELLIPSIS
            )
            if f_top_custom is not None:
                gdi32.DeleteObject(f_top_custom)

        if has_note:
            note_top = top_top + opt_line_h_eff
            if note_top + 9 <= rule2_y:
                note_text = f'Note: {note_raw}'
                max_note_w = w - 2 * pad_x
                base_note_sz = 10 if is_sapo_112 else (11 if is_compact else max(11, int(15 * scale)))
                f_note_eff = None
                note_sz = base_note_sz
                while note_sz >= 10:
                    cand = _make_font(note_sz, bold=True)
                    cw = _measure_text_width(hdc, cand, note_text)
                    if cw <= max_note_w or note_sz == 10:
                        f_note_eff = cand
                        break
                    gdi32.DeleteObject(cand)
                    note_sz -= 1
                gdi32.SelectObject(hdc, hbmp)
                if f_note_eff is not None:
                    _draw_text(
                        hdc, f_note_eff, note_text,
                        pad_x, note_top, w - pad_x, rule2_y - 1, DT_LEFT | DT_END_ELLIPSIS
                    )
                    gdi32.DeleteObject(f_note_eff)

        user32.FillRect(hdc, ctypes.byref(wintypes.RECT(pad_x, rule2_y, w - pad_x, rule2_y + rule2_h)), black_brush)
        _draw_text(
            hdc, f_total_lbl, f'TỔNG ({paper_key}):',
            pad_x, rule2_y + total_pad, w // 2, total_bottom, DT_LEFT
        )
        _draw_text(
            hdc, f_total_val, format_vnd(order.get('totalAmount', 0)),
            w // 2 - 20, rule2_y + (2 if is_sapo_112 else (3 if is_compact else 4)), w - pad_x, total_bottom, DT_RIGHT
        )

        gdi32.GdiFlush()
        buf = (ctypes.c_ubyte * (w * h * 4)).from_address(bits_ptr.value)
        raw_bgra = bytes(buf)

        for font in (f_hdr, f_small, f_cust, f_drink, f_opt, f_total_lbl, f_total_val):
            gdi32.DeleteObject(font)
    finally:
        gdi32.SelectObject(hdc, old_bmp)
        gdi32.DeleteObject(hbmp)
        gdi32.DeleteDC(hdc)

    row_bytes = w // 8
    mono = bytearray(row_bytes * h)
    rgb_rows = []
    for y in range(h):
        row_start = y * w * 4
        png_row = bytearray([0])
        for bx in range(row_bytes):
            byte_val = 0
            for bit in range(8):
                px = bx * 8 + bit
                off = row_start + px * 4
                lum = (raw_bgra[off] + raw_bgra[off + 1] + raw_bgra[off + 2]) // 3
                if lum < 170:
                    byte_val |= (1 << (7 - bit))
                    png_row.extend((0, 0, 0))
                else:
                    png_row.extend((255, 255, 255))
            mono[y * row_bytes + bx] = byte_val
        rgb_rows.append(bytes(png_row))

    return bytes(mono), b''.join(rgb_rows), w, h


def save_preview_png(rgb_scanlines, w, h, out_path):
    def chunk(tag, data):
        return (
            struct.pack('>I', len(data))
            + tag
            + data
            + struct.pack('>I', zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    ihdr = struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)
    idat = zlib.compress(rgb_scanlines, level=6)
    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', idat) + chunk(b'IEND', b'')
    with open(out_path, 'wb') as f:
        f.write(png)


def _feed_dots_escpos(dots):
    chunks = []
    rem = max(0, int(dots))
    while rem > 0:
        step = min(240, rem)
        chunks.append(b'\x1b\x4a' + bytes([step]))  # ESC J n (advance exactly n dots)
        rem -= step
    return b''.join(chunks)


def build_escpos_packet(mono_bytes, geom):
    """Build chunked 24-row GS v 0 strips with horizontal margin offset and exact label feed."""
    content_row_bytes = geom['contentW'] // 8
    offset_bytes = geom['offsetDots'] // 8
    total_row_bytes = offset_bytes + content_row_bytes
    h = geom['contentH']

    pad_left = b'\x00' * offset_bytes
    out = [b'\x1b\x40']  # ESC @ initialize once

    strip_height = 24
    for y in range(0, h, strip_height):
        cur_h = min(strip_height, h - y)
        strip = bytearray()
        for row_idx in range(y, y + cur_h):
            start = row_idx * content_row_bytes
            strip.extend(pad_left)
            strip.extend(mono_bytes[start:start + content_row_bytes])

        out.append(b'\x1d\x76\x30\x00')
        out.append(struct.pack('<HH', total_row_bytes, cur_h))
        out.append(bytes(strip))

    if geom['isLabel']:
        # Trigger printer hardware default label FEED (GS FF = 0x1D 0x0C) to advance
        # across the inter-label Gap and position the tear line at the tear bar.
        out.append(b'\x1d\x0c')
        if not geom.get('useDefaultFeed', True) and geom.get('extraFeedDots', 0) > 0:
            out.append(_feed_dots_escpos(geom['extraFeedDots']))
    else:
        out.append(b'\x1b\x64\x03\x1d\x56\x42\x00')

    return b''.join(out)


def build_tspl_packet(mono_bytes, geom, invert=True):
    """Build native TSPL packet using exact paper width, height, and gap.

    `invert` controls bit polarity: the GDI bitmap uses bit 1 = black, while TSPL
    raster polarity varies between clones. Exposed per-device so a printer that
    outputs a blank label can be flipped without a code change.

    Labelled media gets SET TEAR ON so the printer parks the label edge at the tear
    bar; without it the motor stops right after the printed rows and the label is
    left half-fed (the next label also overlaps by the missing gap).
    """
    content_row_bytes = geom['contentW'] // 8
    h = geom['contentH']
    bitmap = bytes(((b ^ 0xFF) if invert else b) for b in mono_bytes)
    gap_mm = int(round(geom['gapMm']))
    # TSPL coordinates are relative to the label origin, so center the content
    # block inside the label instead of reusing the ESC/POS head-relative offset.
    dpm = geom.get('dotsPerMm') or 8
    bmp_x = max(0, (int(round(geom['widthMm'] * dpm)) - geom['contentW']) // 2)
    bmp_y = max(0, (int(round(geom['heightMm'] * dpm)) - h) // 2)
    head = (
        f"SIZE {geom['widthMm']} mm,{geom['heightMm']} mm\r\n"
        f"GAP {gap_mm} mm,0 mm\r\n"
    )
    if geom['isLabel'] and geom['gapMm'] > 0:
        head += 'SET TEAR ON\r\n'
    head += (
        'DIRECTION 1\r\n'
        'REFERENCE 0,0\r\n'
        'CLS\r\n'
        f"BITMAP {bmp_x},{bmp_y},{content_row_bytes},{h},0,"
    )
    cmd_head = head.encode('ascii')
    return cmd_head + bitmap + b'\r\nPRINT 1,1\r\n'


def normalize_printer_settings(raw, fallback=None):
    """Normalize per-account printer configuration dictionary."""
    base = dict(fallback or DEFAULT_PRINTER_SETTINGS)
    if not isinstance(raw, dict):
        return base

    mode = str(raw.get('connectionMode') or base.get('connectionMode', 'NONE')).upper()
    if mode == 'LAN_BRIDGE':
        mode = 'LAN_DIRECT'
    if mode not in ('NONE', 'USB', 'LAN_DIRECT'):
        mode = base.get('connectionMode', 'NONE')

    lan_ip = str(raw.get('lanIp') if raw.get('lanIp') is not None else base.get('lanIp', '192.168.1.111')).strip()
    if not lan_ip:
        lan_ip = '192.168.1.111'

    default_port = 9100
    try:
        raw_port = raw.get('lanPort') if raw.get('lanPort') is not None else base.get('lanPort', default_port)
        lan_port = int(raw_port)
        if lan_port <= 0 or lan_port > 65535 or lan_port == PORT:
            lan_port = default_port
    except (TypeError, ValueError):
        lan_port = default_port

    ios_method = str(raw.get('iosPrintMethod') or base.get('iosPrintMethod', 'SHORTCUT')).upper()
    ios_print_method = 'AIRPRINT' if ios_method == 'AIRPRINT' else 'SHORTCUT'
    ios_shortcut_name = str(raw.get('iosShortcutName') or base.get('iosShortcutName') or 'POSprint').strip() or 'POSprint'

    android_raw = str(raw.get('androidWebMethod') or base.get('androidWebMethod', 'APK_BRIDGE')).upper()
    android_web_method = 'SYSTEM_PRINT' if android_raw == 'SYSTEM_PRINT' else 'APK_BRIDGE'

    cmd = str(raw.get('command') or base.get('command', 'TSPL')).upper()
    if cmd not in ('ESCPOS', 'TSPL'):
        cmd = 'TSPL'

    paper_size = str(raw.get('paperSize') or base.get('paperSize', '50x30'))
    if paper_size not in PAPER_PRESETS:
        paper_size = '50x30'

    auto_print = raw.get('autoPrint')
    if auto_print is None:
        auto_print = base.get('autoPrint', True)

    tspl_invert = (raw.get('tsplInvert') is not False) if ('tsplInvert' in raw and raw.get('tsplInvert') is not None) else bool(base.get('tsplInvert', True))

    custom_specs = raw.get('customSpecs')
    if not (isinstance(custom_specs, dict) and custom_specs.get('schemaVersion') == SPEC_SCHEMA_VERSION):
        custom_specs = None

    return {
        'connectionMode': mode,
        'lanIp': lan_ip,
        'lanPort': lan_port,
        'iosPrintMethod': ios_print_method,
        'iosShortcutName': ios_shortcut_name,
        'androidWebMethod': android_web_method,
        'autoPrint': bool(auto_print),
        'command': cmd,
        'paperSize': paper_size,
        'tsplInvert': bool(tspl_invert),
        'customSpecs': custom_specs,
    }


def _normalize_users_list(raw_users):
    """Validate serialized POS user list so accounts stay well-formed across devices."""
    if not isinstance(raw_users, list):
        return None
    cleaned = []
    seen = set()
    for item in raw_users:
        if not isinstance(item, dict):
            continue
        uname = str(item.get('username') or '').strip().lower()
        if not uname or uname in seen:
            continue
        seen.add(uname)
        role = 'admin' if item.get('role') == 'admin' or uname == 'admin' else 'staff'
        cleaned.append({
            'id': str(item.get('id') or f'u-{uname}'),
            'username': uname,
            'password': str(item.get('password') or ''),
            'displayName': str(item.get('displayName') or uname).strip() or uname,
            'role': role,
            'isActive': bool(item.get('isActive', True)),
            'createdAt': str(item.get('createdAt') or datetime.now().isoformat()),
        })
    return cleaned


def _save_account_settings_store_locked(store):
    tmp_path = ACCOUNT_SETTINGS_PATH + '.tmp'
    with open(tmp_path, 'w', encoding='utf-8') as f:
        json.dump(store, f, ensure_ascii=False, indent=2)
    os.replace(tmp_path, ACCOUNT_SETTINGS_PATH)


def _load_account_settings_store_locked():
    now_iso = datetime.now().isoformat()
    default_store = {
        'schemaVersion': 19,
        'defaultPrinter': dict(DEFAULT_PRINTER_SETTINGS),
        'accounts': {
            'admin': {
                'printer': dict(DEFAULT_PRINTER_SETTINGS),
                'updatedAt': now_iso,
            }
        },
        'users': [],
    }
    if not os.path.exists(ACCOUNT_SETTINGS_PATH):
        _save_account_settings_store_locked(default_store)
        return default_store

    try:
        with open(ACCOUNT_SETTINGS_PATH, 'r', encoding='utf-8') as f:
            loaded = json.load(f)
        if not isinstance(loaded, dict):
            return default_store
    except Exception:
        return default_store

    default_printer = normalize_printer_settings(loaded.get('defaultPrinter'), DEFAULT_PRINTER_SETTINGS)
    raw_accounts = loaded.get('accounts')
    accounts = {}
    if isinstance(raw_accounts, dict):
        for uname, entry in raw_accounts.items():
            clean_u = str(uname or '').strip().lower()
            if not clean_u:
                continue
            printer_raw = entry.get('printer') if isinstance(entry, dict) else entry
            accounts[clean_u] = {
                'printer': normalize_printer_settings(printer_raw, DEFAULT_PRINTER_SETTINGS),
                'updatedAt': str(entry.get('updatedAt') or '') if isinstance(entry, dict) else '',
            }
    if 'admin' not in accounts:
        accounts['admin'] = {'printer': dict(DEFAULT_PRINTER_SETTINGS), 'updatedAt': now_iso}

    users = _normalize_users_list(loaded.get('users')) or []
    return {
        'schemaVersion': SPEC_SCHEMA_VERSION,
        'defaultPrinter': default_printer,
        'accounts': accounts,
        'users': users,
    }


def get_bridge_config():
    """Return local bridge_config.json merged with active Wi-Fi LAN IP & Google Drive config."""
    data = {}
    if os.path.exists(BRIDGE_CONFIG_PATH):
        try:
            with open(BRIDGE_CONFIG_PATH, 'r', encoding='utf-8') as f:
                loaded = json.load(f)
            if isinstance(loaded, dict):
                data = loaded
        except Exception:
            data = {}
    lan_ips = get_local_lan_ips()
    if lan_ips and not data.get('lanUrl'):
        data['lanUrl'] = f'http://{lan_ips[0]}:{PORT}'
    if not data.get('gdriveServerUrl') and DEFAULT_GDRIVE_SERVER_URL:
        data['gdriveServerUrl'] = DEFAULT_GDRIVE_SERVER_URL
    data.setdefault('gdriveServerUrl', '')
    data.setdefault('gdriveFolderUrl', '')
    data.setdefault('gdriveSheetUrl', '')
    return data


def _write_bridge_config_file(payload):
    tmp_path = BRIDGE_CONFIG_PATH + '.tmp'
    with open(tmp_path, 'w', encoding='utf-8') as f:
        json.dump(payload, f, ensure_ascii=False, indent=2)
    os.replace(tmp_path, BRIDGE_CONFIG_PATH)


def _save_wifi_bridge_config(port=PORT, gdrive_override=None):
    """Persist Wi-Fi LAN + Google Drive configuration atomically to bridge_config.json."""
    existing = {}
    if os.path.exists(BRIDGE_CONFIG_PATH):
        try:
            with open(BRIDGE_CONFIG_PATH, 'r', encoding='utf-8') as f:
                loaded = json.load(f)
            if isinstance(loaded, dict):
                existing = loaded
        except Exception:
            existing = {}

    lan_ips = get_local_lan_ips()
    lan_ip = lan_ips[0] if lan_ips else '127.0.0.1'
    with SETTINGS_LOCK:
        acct_store = _load_account_settings_store_locked()
    default_printer = acct_store.get('defaultPrinter') or DEFAULT_PRINTER_SETTINGS
    printer_ip = str(default_printer.get('lanIp') or '192.168.1.111').strip()
    printer_port = int(default_printer.get('lanPort') or 9100)

    g_url = str(existing.get('gdriveServerUrl') or DEFAULT_GDRIVE_SERVER_URL or '').strip()
    g_folder = str(existing.get('gdriveFolderUrl') or '').strip()
    g_sheet = str(existing.get('gdriveSheetUrl') or '').strip()
    if isinstance(gdrive_override, dict):
        if 'gdriveServerUrl' in gdrive_override:
            g_url = str(gdrive_override.get('gdriveServerUrl') or '').strip()
        if 'gdriveFolderUrl' in gdrive_override:
            g_folder = str(gdrive_override.get('gdriveFolderUrl') or '').strip()
        if 'gdriveSheetUrl' in gdrive_override:
            g_sheet = str(gdrive_override.get('gdriveSheetUrl') or '').strip()

    payload = {
        'httpsBridgeUrl': '',
        'lanUrl': f'http://{lan_ip}:{port}',
        'lanIp': lan_ip,
        'lanPort': port,
        'printerIp': printer_ip,
        'printerPort': printer_port,
        'mode': 'gdrive_plus_wifi_lan' if g_url else 'wifi_lan_direct',
        'gdriveServerUrl': g_url,
        'gdriveFolderUrl': g_folder,
        'gdriveSheetUrl': g_sheet,
        'updatedAt': datetime.now().astimezone().isoformat(timespec='seconds'),
    }
    _write_bridge_config_file(payload)
    return payload


def _merge_accounts_into_store(acct_store, incoming_accounts, force=False):
    """Merge per-account printer settings by updatedAt timestamp without cross-account leakage."""
    if not isinstance(incoming_accounts, dict):
        return False
    accounts = acct_store.get('accounts')
    if not isinstance(accounts, dict):
        accounts = {}
    changed = False
    for uname, entry in incoming_accounts.items():
        clean_u = str(uname or '').strip().lower()
        if not clean_u or not isinstance(entry, dict):
            continue
        raw_printer = entry.get('printer') if isinstance(entry.get('printer'), dict) else entry
        in_ts = str(entry.get('updatedAt') or raw_printer.get('updatedAt') or '')
        ex_entry = accounts.get(clean_u)
        ex_ts = str((ex_entry or {}).get('updatedAt') or '')
        if force or not ex_entry or (in_ts and in_ts > ex_ts):
            next_entry = {
                'printer': normalize_printer_settings(raw_printer, DEFAULT_PRINTER_SETTINGS),
                'updatedAt': in_ts or datetime.now().isoformat(),
            }
            if ex_entry != next_entry:
                accounts[clean_u] = next_entry
                changed = True
    acct_store['accounts'] = accounts
    return changed


def _sync_local_db_with_gdrive(gdrive_url='', folder_url='', full_migration=False):
    """Mirror local pos_shared_db.json + pos_account_settings.json with Google Drive Apps Script."""
    cfg = get_bridge_config()
    target_url = str(gdrive_url or cfg.get('gdriveServerUrl') or '').strip()
    if not target_url.startswith('https://script.google.com/'):
        return None
    target_folder = str(folder_url or cfg.get('gdriveFolderUrl') or '').strip()
    with GDRIVE_SYNC_LOCK:
        try:
            with SHARED_DB_LOCK:
                db = _load_shared_db_locked()
            with SETTINGS_LOCK:
                acct_store = _load_account_settings_store_locked()
            body = {
                'action': 'sync',
                'folderUrl': target_folder,
                'fullMigration': bool(full_migration),
                'replaceMenu': bool(full_migration),
                'replaceUsers': bool(full_migration),
                'salesRecords': db.get('salesRecords', []),
                'auditLogs': db.get('auditLogs', []),
                'deletedSaleIds': db.get('deletedSaleIds', []),
                'drinks': db.get('drinks', []),
                'toppings': db.get('toppings', []),
                'users': acct_store.get('users', []),
                'accounts': acct_store.get('accounts', {}),
            }
            if full_migration:
                body['defaultPrinter'] = acct_store.get('defaultPrinter', DEFAULT_PRINTER_SETTINGS)
            req = UrlRequest(
                target_url,
                data=json.dumps(body, ensure_ascii=False).encode('utf-8'),
                headers={'Content-Type': 'text/plain;charset=utf-8'},
                method='POST',
            )
            with urlopen(req, timeout=22) as resp:
                raw_text = resp.read().decode('utf-8', errors='replace')
            remote = json.loads(raw_text)
            if not isinstance(remote, dict) or not remote.get('ok'):
                return None

            if remote.get('redirectGdriveUrl') and remote['redirectGdriveUrl'] != target_url:
                new_url = str(remote['redirectGdriveUrl']).strip()
                if new_url.startswith('https://script.google.com/'):
                    _save_wifi_bridge_config(
                        port=PORT,
                        gdrive_override={'gdriveServerUrl': new_url},
                    )
                    _publish_bridge_config_to_gh_pages()
                    return _sync_local_db_with_gdrive(new_url, target_folder, full_migration=full_migration)

            with SHARED_DB_LOCK:
                _merge_shared_db_locked(remote)
            with SETTINGS_LOCK:
                store = _load_account_settings_store_locked()
                changed_acct = False
                if isinstance(remote.get('users'), list) and remote['users']:
                    ex_users = {str(u.get('username') or '').lower(): u for u in store.get('users', []) if isinstance(u, dict)}
                    for u in remote['users']:
                        uk = str((u or {}).get('username') or '').lower()
                        if uk and uk not in ex_users:
                            ex_users[uk] = u
                            changed_acct = True
                    if changed_acct:
                        store['users'] = list(ex_users.values())
                if isinstance(remote.get('accounts'), dict):
                    if _merge_accounts_into_store(store, remote['accounts'], force=False):
                        changed_acct = True
                if changed_acct:
                    _save_account_settings_store_locked(store)

            if remote.get('gdriveFolderUrl') or remote.get('sheetUrl'):
                _save_wifi_bridge_config(
                    port=PORT,
                    gdrive_override={
                        'gdriveServerUrl': target_url,
                        'gdriveFolderUrl': str(remote.get('gdriveFolderUrl') or target_folder),
                        'gdriveSheetUrl': str(remote.get('sheetUrl') or ''),
                    },
                )
            return remote
        except Exception as exc:
            print(f'[gdrive-sync] sync skipped/error: {exc}', flush=True)
            return None


def _run_git_hidden(repo_dir, args, env=None, timeout=25):
    return subprocess.run(
        ['git', '-C', repo_dir, *args],
        capture_output=True,
        text=True,
        encoding='utf-8',
        errors='replace',
        env=env,
        timeout=timeout,
        creationflags=_SUBPROCESS_FLAGS,
    )


def _publish_bridge_config_to_gh_pages():
    """Update bridge_config.json on origin/gh-pages via an isolated temp git index."""
    repo_dir = os.path.dirname(WEB_DIR)
    if not os.path.isdir(os.path.join(repo_dir, '.git')) or not os.path.exists(BRIDGE_CONFIG_PATH):
        return
    with BRIDGE_PUBLISH_LOCK:
        try:
            fetch_res = _run_git_hidden(repo_dir, ['fetch', 'origin', 'gh-pages'], timeout=20)
            if fetch_res.returncode != 0:
                print(f'[bridge-publish] git fetch failed: {fetch_res.stderr.strip()}', flush=True)
                return
            blob_res = _run_git_hidden(repo_dir, ['hash-object', '-w', BRIDGE_CONFIG_PATH])
            if blob_res.returncode != 0:
                print(f'[bridge-publish] git hash-object failed: {blob_res.stderr.strip()}', flush=True)
                return
            blob_sha = blob_res.stdout.strip()
            with tempfile.TemporaryDirectory(prefix='pos_gh_idx_') as tmp_dir:
                env = os.environ.copy()
                env['GIT_INDEX_FILE'] = os.path.join(tmp_dir, 'index')
                if _run_git_hidden(repo_dir, ['read-tree', 'origin/gh-pages'], env=env).returncode != 0:
                    return
                upd = _run_git_hidden(
                    repo_dir,
                    ['update-index', '--add', '--cacheinfo', f'100644,{blob_sha},bridge_config.json'],
                    env=env,
                )
                if upd.returncode != 0:
                    return
                tree_res = _run_git_hidden(repo_dir, ['write-tree'], env=env)
                if tree_res.returncode != 0:
                    return
                new_tree = tree_res.stdout.strip()
            old_tree_res = _run_git_hidden(repo_dir, ['rev-parse', 'origin/gh-pages^{tree}'])
            if old_tree_res.returncode == 0 and old_tree_res.stdout.strip() == new_tree:
                print('[bridge-publish] origin/gh-pages bridge_config.json already up to date.', flush=True)
                return
            commit_res = _run_git_hidden(
                repo_dir,
                ['commit-tree', new_tree, '-p', 'origin/gh-pages', '-m', 'Auto-update Wi-Fi LAN bridge config'],
            )
            if commit_res.returncode != 0:
                print(f'[bridge-publish] git commit-tree failed: {commit_res.stderr.strip()}', flush=True)
                return
            commit_sha = commit_res.stdout.strip()
            push_res = _run_git_hidden(
                repo_dir,
                ['push', 'origin', f'{commit_sha}:refs/heads/gh-pages'],
                timeout=30,
            )
            if push_res.returncode == 0:
                print(f'[bridge-publish] Updated origin/gh-pages bridge_config.json ({commit_sha[:7]})', flush=True)
            else:
                print(f'[bridge-publish] git push failed: {push_res.stderr.strip()}', flush=True)
        except Exception as exc:
            print(f'[bridge-publish] unexpected error: {exc}', flush=True)


def _update_wifi_lan_bridge_config(port=PORT):
    """Save active Wi-Fi LAN URL and publish to origin/gh-pages when LAN IP changes."""
    try:
        prev = {}
        if os.path.exists(BRIDGE_CONFIG_PATH):
            try:
                with open(BRIDGE_CONFIG_PATH, 'r', encoding='utf-8') as f:
                    prev = json.load(f) or {}
            except Exception:
                prev = {}
        cfg = _save_wifi_bridge_config(port=port)
        print(f'[wifi-lan] Local Wi-Fi POS URL: {cfg["lanUrl"]} -> Printer {cfg["printerIp"]}:{cfg["printerPort"]}', flush=True)
        changed = (
            prev.get('lanUrl') != cfg.get('lanUrl')
            or prev.get('httpsBridgeUrl', '') != ''
            or prev.get('gdriveServerUrl', '') != cfg.get('gdriveServerUrl', '')
            or prev.get('mode') != cfg.get('mode')
        )
        if changed:
            _publish_bridge_config_to_gh_pages()
        if cfg.get('gdriveServerUrl'):
            threading.Thread(target=_sync_local_db_with_gdrive, daemon=True).start()
    except Exception as exc:
        print(f'[wifi-lan] Failed to update bridge_config.json: {exc}', flush=True)


def scan_lan_printers(port=9100, timeout=0.35):
    """Scan active /24 Wi-Fi subnet TCP port 9100 for network thermal printers."""
    lan_ips = get_local_lan_ips()
    if not lan_ips:
        return '', []
    base_ip = lan_ips[0]
    parts = base_ip.split('.')
    if len(parts) != 4:
        return '', []
    prefix = '.'.join(parts[:3])
    hosts = [f'{prefix}.{i}' for i in range(1, 255) if f'{prefix}.{i}' != base_ip]

    def _probe(ip):
        ok, _ = test_tcp_printer(ip, port, timeout=timeout)
        return {'ip': ip, 'port': port} if ok else None

    found = []
    with ThreadPoolExecutor(max_workers=64) as pool:
        for res in pool.map(_probe, hosts):
            if res is not None:
                found.append(res)
    found.sort(key=lambda item: int(item['ip'].split('.')[-1]))
    return f'{prefix}.*', found


def _save_shared_db_locked(db):
    tmp_path = SHARED_DB_PATH + '.tmp'
    with open(tmp_path, 'w', encoding='utf-8') as f:
        json.dump(db, f, ensure_ascii=False, indent=2)
    os.replace(tmp_path, SHARED_DB_PATH)


def _load_shared_db_locked():
    now_iso = datetime.now().isoformat()
    default_db = {
        'schemaVersion': SPEC_SCHEMA_VERSION,
        'revision': 0,
        'updatedAt': now_iso,
        'drinks': [],
        'toppings': [],
        'salesRecords': [],
        'auditLogs': [],
        'deletedSaleIds': [],
    }
    if not os.path.exists(SHARED_DB_PATH):
        _save_shared_db_locked(default_db)
        return default_db
    try:
        with open(SHARED_DB_PATH, 'r', encoding='utf-8') as f:
            loaded = json.load(f)
        if not isinstance(loaded, dict):
            return default_db
    except Exception:
        return default_db

    return {
        'schemaVersion': SPEC_SCHEMA_VERSION,
        'revision': int(loaded.get('revision') or 0),
        'updatedAt': str(loaded.get('updatedAt') or now_iso),
        'drinks': loaded.get('drinks') if isinstance(loaded.get('drinks'), list) else [],
        'toppings': loaded.get('toppings') if isinstance(loaded.get('toppings'), list) else [],
        'salesRecords': loaded.get('salesRecords') if isinstance(loaded.get('salesRecords'), list) else [],
        'auditLogs': loaded.get('auditLogs') if isinstance(loaded.get('auditLogs'), list) else [],
        'deletedSaleIds': loaded.get('deletedSaleIds') if isinstance(loaded.get('deletedSaleIds'), list) else [],
    }


def _pick_newer_sale_record(existing, incoming):
    st_ex = str(existing.get('status') or 'ACTIVE').upper()
    st_in = str(incoming.get('status') or 'ACTIVE').upper()
    adj_ex = str(existing.get('adjustedAt') or '')
    adj_in = str(incoming.get('adjustedAt') or '')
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
    db = _load_shared_db_locked()
    now_iso = datetime.now().isoformat()
    changed = False

    deleted_set = set(str(x) for x in (db.get('deletedSaleIds') or []) if x)
    incoming_deleted = payload.get('deletedSaleIds')
    if isinstance(incoming_deleted, list):
        for x in incoming_deleted:
            if x:
                sx = str(x)
                if sx not in deleted_set:
                    deleted_set.add(sx)
                    changed = True

    if isinstance(payload.get('drinks'), list):
        if payload.get('replaceMenu') is True or not db['drinks']:
            if payload['drinks'] != db['drinks']:
                db['drinks'] = payload['drinks']
                changed = True

    if isinstance(payload.get('toppings'), list):
        if payload.get('replaceMenu') is True or not db['toppings']:
            if payload['toppings'] != db['toppings']:
                db['toppings'] = payload['toppings']
                changed = True

    if payload.get('resetAll') is True:
        db['drinks'] = []
        db['toppings'] = []
        db['salesRecords'] = []
        db['auditLogs'] = []
        changed = True
    else:
        sales_by_id = {}
        for rec in (db.get('salesRecords') or []):
            if isinstance(rec, dict) and rec.get('id'):
                rid = str(rec['id'])
                if rid not in deleted_set:
                    sales_by_id[rid] = rec
        if isinstance(payload.get('salesRecords'), list):
            for rec in payload['salesRecords']:
                if not isinstance(rec, dict) or not rec.get('id'):
                    continue
                rid = str(rec['id'])
                if rid in deleted_set:
                    continue
                if rid not in sales_by_id:
                    sales_by_id[rid] = rec
                    changed = True
                else:
                    picked = _pick_newer_sale_record(sales_by_id[rid], rec)
                    if picked != sales_by_id[rid]:
                        sales_by_id[rid] = picked
                        changed = True

        # If server has deleted IDs previously active, remove them cleanly
        next_sales = sorted(
            sales_by_id.values(),
            key=lambda r: str(r.get('createdAt') or ''),
            reverse=True,
        )
        if next_sales != db['salesRecords']:
            db['salesRecords'] = next_sales
            changed = True

        logs_by_id = {}
        for log in (db.get('auditLogs') or []):
            if isinstance(log, dict) and log.get('id'):
                orig_id = str(log.get('originalRecordId') or '')
                new_id = str(log.get('newRecordId') or '')
                if orig_id not in deleted_set and new_id not in deleted_set:
                    logs_by_id[str(log['id'])] = log
        if isinstance(payload.get('auditLogs'), list):
            for log in payload['auditLogs']:
                if not isinstance(log, dict) or not log.get('id'):
                    continue
                lid = str(log['id'])
                orig_id = str(log.get('originalRecordId') or '')
                new_id = str(log.get('newRecordId') or '')
                if orig_id in deleted_set or new_id in deleted_set:
                    continue
                if lid not in logs_by_id:
                    logs_by_id[lid] = log
                    changed = True
        next_logs = sorted(
            logs_by_id.values(),
            key=lambda l: str(l.get('createdAt') or ''),
            reverse=True,
        )
        if next_logs != db['auditLogs']:
            db['auditLogs'] = next_logs
            changed = True

    db['deletedSaleIds'] = list(deleted_set)[-2000:]
    if changed:
        db['revision'] = int(db.get('revision') or 0) + 1
        db['updatedAt'] = now_iso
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
        self.send_header(
            'Access-Control-Allow-Headers',
            'Content-Type, Accept, Origin, X-Requested-With, Access-Control-Request-Private-Network',
        )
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

    def _read_json_body(self):
        length = int(self.headers.get('Content-Length') or '0')
        raw = self.rfile.read(length)
        return json.loads(raw.decode('utf-8')) if raw else {}

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header('Content-Length', '0')
        self.end_headers()

    def do_GET(self):
        parsed = urlparse(self.path)
        clean_path = parsed.path
        if clean_path == '/api/account/settings':
            qs = parse_qs(parsed.query)
            username = str((qs.get('username') or [''])[0]).strip().lower()
            with SETTINGS_LOCK:
                store = _load_account_settings_store_locked()
            accounts = store.get('accounts', {})
            entry = accounts.get(username) if username else None
            printer_cfg = entry['printer'] if isinstance(entry, dict) else dict(DEFAULT_PRINTER_SETTINGS)
            updated_at = entry.get('updatedAt', '') if isinstance(entry, dict) else ''
            self._send_json(200, {
                'ok': True,
                'username': username,
                'hasSavedAccount': bool(username and username in accounts),
                'printer': printer_cfg,
                'updatedAt': updated_at,
                'defaultPrinter': DEFAULT_PRINTER_SETTINGS,
                'accounts': accounts,
                'users': store.get('users', []),
            })
            return

        if clean_path == '/api/gdrive/config':
            bridge_cfg = get_bridge_config()
            self._send_json(200, {
                'ok': True,
                'gdriveServerUrl': str(bridge_cfg.get('gdriveServerUrl') or ''),
                'gdriveFolderUrl': str(bridge_cfg.get('gdriveFolderUrl') or ''),
                'gdriveSheetUrl': str(bridge_cfg.get('gdriveSheetUrl') or ''),
                'lanUrl': str(bridge_cfg.get('lanUrl') or ''),
            })
            return

        if clean_path == '/api/db/sync':
            with SHARED_DB_LOCK:
                db = _load_shared_db_locked()
            with SETTINGS_LOCK:
                acct_store = _load_account_settings_store_locked()
            bridge_cfg = get_bridge_config()
            lan_ips = get_local_lan_ips()
            lan_url = str(bridge_cfg.get('lanUrl') or (f'http://{lan_ips[0]}:{PORT}' if lan_ips else f'http://localhost:{PORT}'))
            self._send_json(200, {
                'ok': True,
                'revision': db.get('revision', 0),
                'updatedAt': db.get('updatedAt', ''),
                'drinks': db.get('drinks', []),
                'toppings': db.get('toppings', []),
                'salesRecords': db.get('salesRecords', []),
                'auditLogs': db.get('auditLogs', []),
                'deletedSaleIds': db.get('deletedSaleIds', []),
                'users': acct_store.get('users', []),
                'accounts': acct_store.get('accounts', {}),
                'defaultPrinter': acct_store.get('defaultPrinter', DEFAULT_PRINTER_SETTINGS),
                'httpsBridgeUrl': str(bridge_cfg.get('httpsBridgeUrl') or ''),
                'lanUrl': lan_url,
                'gdriveServerUrl': str(bridge_cfg.get('gdriveServerUrl') or ''),
                'gdriveFolderUrl': str(bridge_cfg.get('gdriveFolderUrl') or ''),
                'gdriveSheetUrl': str(bridge_cfg.get('gdriveSheetUrl') or ''),
            })
            return

        if clean_path == '/api/printer/scan':
            qs = parse_qs(parsed.query)
            port_raw = str((qs.get('port') or ['9100'])[0]).strip()
            try:
                scan_port = int(port_raw) if port_raw else 9100
            except ValueError:
                scan_port = 9100
            subnet, printers = scan_lan_printers(port=scan_port)
            self._send_json(200, {
                'ok': True,
                'subnet': subnet,
                'port': scan_port,
                'printers': printers,
                'localLanIps': get_local_lan_ips(),
            })
            return

        if clean_path == '/api/printer/status':
            qs = parse_qs(parsed.query)
            mode = str((qs.get('mode') or ['USB'])[0]).upper()
            lan_ip = str((qs.get('lanIp') or [''])[0]).strip()
            lan_port_raw = str((qs.get('lanPort') or ['9100'])[0]).strip()
            try:
                lan_port = int(lan_port_raw) if lan_port_raw else 9100
            except ValueError:
                lan_port = 9100

            dev_path = find_usb_printer_path()
            usb_connected = bool(dev_path)
            tcp_connected = False
            tcp_error = ''
            if mode == 'LAN_DIRECT' and lan_ip:
                tcp_connected, tcp_error = test_tcp_printer(lan_ip, lan_port)

            connected = tcp_connected if mode == 'LAN_DIRECT' else usb_connected
            bridge_cfg = get_bridge_config()
            lan_ips = get_local_lan_ips()
            lan_url = str(bridge_cfg.get('lanUrl') or (f'http://{lan_ips[0]}:{PORT}' if lan_ips else f'http://localhost:{PORT}'))
            self._send_json(200, {
                'ok': True,
                'connected': connected,
                'usbConnected': usb_connected,
                'tcpConnected': tcp_connected,
                'tcpError': tcp_error,
                'connectionMode': mode,
                'printerModel': 'ANTECH AP3120USE',
                'devicePath': dev_path or '',
                'localLanIps': lan_ips,
                'lanUrl': lan_url,
                'bridgePort': PORT,
                'httpsBridgeUrl': str(bridge_cfg.get('httpsBridgeUrl') or ''),
                'gdriveServerUrl': str(bridge_cfg.get('gdriveServerUrl') or ''),
                'gdriveFolderUrl': str(bridge_cfg.get('gdriveFolderUrl') or ''),
                'gdriveSheetUrl': str(bridge_cfg.get('gdriveSheetUrl') or ''),
                'hardwareSpecs': HARDWARE_SPECS,
                'paperPresets': PAPER_PRESETS,
                'paperSize': '50x30',
                'defaultCommand': 'TSPL',
            })
            return
        super().do_GET()

    def do_POST(self):
        clean_path = urlparse(self.path).path
        if clean_path == '/api/gdrive/config':
            try:
                payload = self._read_json_body()
            except Exception as exc:
                self._send_json(400, {'ok': False, 'error': f'Invalid JSON: {exc}'})
                return
            override = {
                'gdriveServerUrl': str(payload.get('gdriveServerUrl') or '').strip(),
                'gdriveFolderUrl': str(payload.get('gdriveFolderUrl') or '').strip(),
                'gdriveSheetUrl': str(payload.get('gdriveSheetUrl') or '').strip(),
            }
            saved_cfg = _save_wifi_bridge_config(port=PORT, gdrive_override=override)
            threading.Thread(target=_publish_bridge_config_to_gh_pages, daemon=True).start()
            remote_res = None
            if payload.get('syncNow') is not False and saved_cfg.get('gdriveServerUrl'):
                remote_res = _sync_local_db_with_gdrive(
                    saved_cfg['gdriveServerUrl'],
                    saved_cfg.get('gdriveFolderUrl', ''),
                    full_migration=bool(payload.get('fullMigration')),
                )
                saved_cfg = get_bridge_config()
            self._send_json(200, {
                'ok': True,
                'gdriveServerUrl': str(saved_cfg.get('gdriveServerUrl') or ''),
                'gdriveFolderUrl': str(saved_cfg.get('gdriveFolderUrl') or ''),
                'gdriveSheetUrl': str(saved_cfg.get('gdriveSheetUrl') or ''),
                'synced': bool(remote_res and remote_res.get('ok')),
            })
            return

        if clean_path == '/api/db/sync':
            try:
                payload = self._read_json_body()
            except Exception as exc:
                self._send_json(400, {'ok': False, 'error': f'Invalid JSON: {exc}'})
                return

            with SHARED_DB_LOCK:
                prev_db = _load_shared_db_locked()
                prev_rev = int(prev_db.get('revision') or 0)
                db = _merge_shared_db_locked(payload)
                db_changed = int(db.get('revision') or 0) != prev_rev

            changed_users = False
            changed_accounts = False
            with SETTINGS_LOCK:
                acct_store = _load_account_settings_store_locked()
                incoming_users = _normalize_users_list(payload.get('users'))
                if incoming_users is not None:
                    if payload.get('replaceUsers') is True or not acct_store.get('users'):
                        if incoming_users != acct_store.get('users'):
                            acct_store['users'] = incoming_users
                            changed_users = True
                    else:
                        existing_by_u = {
                            str(u.get('username') or '').lower(): u
                            for u in (acct_store.get('users') or [])
                            if isinstance(u, dict) and u.get('username')
                        }
                        for u in incoming_users:
                            uname_k = str(u.get('username') or '').lower()
                            if uname_k and uname_k not in existing_by_u:
                                existing_by_u[uname_k] = u
                                changed_users = True
                        if changed_users:
                            acct_store['users'] = list(existing_by_u.values())
                if isinstance(payload.get('accounts'), dict):
                    if _merge_accounts_into_store(acct_store, payload['accounts'], force=bool(payload.get('fullMigration'))):
                        changed_accounts = True
                if changed_users or changed_accounts:
                    _save_account_settings_store_locked(acct_store)

            bridge_cfg = get_bridge_config()
            lan_ips = get_local_lan_ips()
            lan_url = str(bridge_cfg.get('lanUrl') or (f'http://{lan_ips[0]}:{PORT}' if lan_ips else f'http://localhost:{PORT}'))
            self._send_json(200, {
                'ok': True,
                'revision': db.get('revision', 0),
                'updatedAt': db.get('updatedAt', ''),
                'drinks': db.get('drinks', []),
                'toppings': db.get('toppings', []),
                'salesRecords': db.get('salesRecords', []),
                'auditLogs': db.get('auditLogs', []),
                'deletedSaleIds': db.get('deletedSaleIds', []),
                'users': acct_store.get('users', []),
                'accounts': acct_store.get('accounts', {}),
                'defaultPrinter': acct_store.get('defaultPrinter', DEFAULT_PRINTER_SETTINGS),
                'httpsBridgeUrl': str(bridge_cfg.get('httpsBridgeUrl') or ''),
                'lanUrl': lan_url,
                'gdriveServerUrl': str(bridge_cfg.get('gdriveServerUrl') or ''),
                'gdriveFolderUrl': str(bridge_cfg.get('gdriveFolderUrl') or ''),
                'gdriveSheetUrl': str(bridge_cfg.get('gdriveSheetUrl') or ''),
            })
            if bridge_cfg.get('gdriveServerUrl') and not payload.get('_fromGdriveMirror') and not payload.get('clientSyncedGdrive') and (db_changed or changed_users or changed_accounts):
                threading.Thread(target=_sync_local_db_with_gdrive, daemon=True).start()
            return

        if clean_path == '/api/account/settings':
            try:
                payload = self._read_json_body()
            except Exception as exc:
                self._send_json(400, {'ok': False, 'error': f'Invalid JSON: {exc}'})
                return

            username = str(payload.get('username') or '').strip().lower()
            now_iso = datetime.now().isoformat()
            changed_settings = False
            with SETTINGS_LOCK:
                store = _load_account_settings_store_locked()
                actor_user = next(
                    (
                        u for u in (store.get('users') or [])
                        if isinstance(u, dict) and str(u.get('username') or '').strip().lower() == username
                    ),
                    None,
                )
                is_actor_admin = (username == 'admin') or bool(actor_user and actor_user.get('role') == 'admin')
                if username:
                    raw_printer = payload.get('printer')
                    if isinstance(raw_printer, dict):
                        updated_at = str(payload.get('updatedAt') or raw_printer.get('updatedAt') or now_iso)
                        prev_entry = store['accounts'].get(username)
                        prev_ts = str((prev_entry or {}).get('updatedAt') or '')
                        if not prev_entry or updated_at >= prev_ts:
                            norm_printer = normalize_printer_settings(raw_printer, DEFAULT_PRINTER_SETTINGS)
                            next_entry = {
                                'printer': norm_printer,
                                'updatedAt': updated_at,
                            }
                            if prev_entry != next_entry:
                                store['accounts'][username] = next_entry
                                changed_settings = True

                incoming_users = _normalize_users_list(payload.get('users'))
                if incoming_users is not None and (is_actor_admin or not store.get('users')):
                    if incoming_users != store.get('users'):
                        store['users'] = incoming_users
                        changed_settings = True

                if changed_settings:
                    _save_account_settings_store_locked(store)

            bridge_cfg = get_bridge_config()
            if changed_settings and bridge_cfg.get('gdriveServerUrl') and not payload.get('clientSyncedGdrive'):
                threading.Thread(target=_sync_local_db_with_gdrive, daemon=True).start()

            entry = store['accounts'].get(username) if username else None
            self._send_json(200, {
                'ok': True,
                'username': username,
                'hasSavedAccount': bool(username and username in store['accounts']),
                'printer': entry['printer'] if isinstance(entry, dict) else dict(DEFAULT_PRINTER_SETTINGS),
                'updatedAt': entry.get('updatedAt', '') if isinstance(entry, dict) else '',
                'defaultPrinter': DEFAULT_PRINTER_SETTINGS,
                'accounts': store['accounts'],
                'users': store.get('users', []),
            })
            return

        if clean_path not in ('/api/printer/print', '/api/printer/raw'):
            self._send_json(404, {'ok': False, 'error': 'Not found'})
            return

        try:
            payload = self._read_json_body()
        except Exception as exc:
            self._send_json(400, {'ok': False, 'error': f'Invalid JSON: {exc}'})
            return

        connection_mode = str(payload.get('connectionMode') or 'USB').upper()
        lan_ip = str(payload.get('lanIp') or '').strip()
        try:
            lan_port = int(payload.get('lanPort') or (9100 if connection_mode == 'LAN_DIRECT' else PORT))
        except (TypeError, ValueError):
            lan_port = 9100 if connection_mode == 'LAN_DIRECT' else PORT

        dev_path = ''
        if connection_mode == 'LAN_DIRECT':
            if not lan_ip:
                self._send_json(400, {
                    'ok': False,
                    'error': 'Chưa nhập địa chỉ IP Wi-Fi / LAN của máy in (cổng 9100).',
                })
                return
            target = f'tcp://{lan_ip}:{lan_port}'
        else:
            dev_path = find_usb_printer_path() or ''
            if not dev_path:
                self._send_json(503, {
                    'ok': False,
                    'error': 'Không tìm thấy máy in ANTECH qua cổng USB. Kiểm tra nguồn và cáp USB.',
                })
                return
            target = dev_path

        def send_packet(packet_bytes):
            if connection_mode == 'LAN_DIRECT':
                return write_raw_tcp(lan_ip, lan_port, packet_bytes)
            return write_raw_usb(dev_path, packet_bytes)

        if clean_path == '/api/printer/raw':
            try:
                raw_b64 = str(payload.get('rawBase64') or '').strip()
                if not raw_b64:
                    self._send_json(400, {'ok': False, 'error': 'Thiếu dữ liệu rawBase64 để in'})
                    return
                raw_bytes = base64.b64decode(raw_b64)
                bytes_written = send_packet(raw_bytes)
                self._send_json(200, {
                    'ok': True,
                    'action': 'raw',
                    'connectionMode': connection_mode,
                    'target': target,
                    'bytesWritten': bytes_written,
                })
            except Exception as exc:
                self._send_json(500, {'ok': False, 'error': str(exc)})
            return

        command = str(payload.get('command') or 'TSPL').upper()
        paper_key = str(payload.get('paperSize') or '50x30')
        left_offset = payload.get('leftOffsetMm')
        gap_mm = payload.get('gapMm')
        custom_specs = payload.get('customSpecs')
        geom = resolve_paper_geometry(paper_key, left_offset, gap_mm, custom_specs)

        orders = payload.get('orders') or []
        if not orders:
            self._send_json(400, {'ok': False, 'error': 'Danh sách đơn cần in đang trống'})
            return

        total_bytes = 0
        tickets_printed = 0
        try:
            total_orders = len(orders)
            for idx, order in enumerate(orders, start=1):
                mono, png_rows, pw, ph = render_ticket_bitmap(order, geom, idx, total_orders)
                save_preview_png(png_rows, pw, ph, PREVIEW_PNG_PATH)
                packet = (
                    build_tspl_packet(mono, geom, invert=bool(payload.get('tsplInvert', True)))
                    if command == 'TSPL'
                    else build_escpos_packet(mono, geom)
                )
                total_bytes += send_packet(packet)
                tickets_printed += 1

            eff_specs = {
                **HARDWARE_SPECS,
                'dpi': geom['dpi'],
                'dotsPerMm': geom['dotsPerMm'],
                'headWidthMm': geom['headWidthMm'],
                'maxSpeed': geom['maxSpeed'],
            }
            self._send_json(200, {
                'ok': True,
                'printerModel': 'ANTECH AP3120USE',
                'connectionMode': connection_mode,
                'target': target,
                'devicePath': dev_path,
                'command': command,
                'paperSize': geom['paperKey'],
                'contentWMm': geom['contentWMm'],
                'contentHMm': geom['contentHMm'],
                'leftOffsetMm': geom['leftOffsetMm'],
                'feedMm': geom['feedMm'],
                'defaultFeedMm': geom['defaultFeedMm'],
                'useDefaultFeed': geom['useDefaultFeed'],
                'gapMm': geom['gapMm'],
                'dpi': geom['dpi'],
                'headWidthMm': geom['headWidthMm'],
                'maxSpeed': geom['maxSpeed'],
                'hardwareSpecs': eff_specs,
                'contentDots': f"{geom['contentW']}x{geom['contentH']}",
                'offsetDots': geom['offsetDots'],
                'feedDots': geom['feedDots'],
                'ticketsPrinted': tickets_printed,
                'bytesWritten': total_bytes,
                'previewPng': 'last_printed_50x30.png',
            })
        except Exception as exc:
            self._send_json(500, {'ok': False, 'error': str(exc)})


class ReusableThreadingHTTPServer(ThreadingHTTPServer):
    allow_reuse_address = True
    daemon_threads = True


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
        log_path = os.path.join(WEB_DIR, 'print_server.log')
        log_f = open(log_path, 'a', encoding='utf-8', buffering=1)
        if sys.stdout is None:
            sys.stdout = log_f
        if sys.stderr is None:
            sys.stderr = log_f
    handler = functools.partial(PosPrintRequestHandler, directory=WEB_DIR)
    try:
        server = DualStackThreadingHTTPServer(('::', PORT), handler)
        bind_desc = f'http://[::]:{PORT}'
    except Exception:
        server = ReusableThreadingHTTPServer(('0.0.0.0', PORT), handler)
        bind_desc = f'http://0.0.0.0:{PORT}'
    threading.Thread(target=_update_wifi_lan_bridge_config, args=(PORT,), daemon=True).start()
    print(f'POS USB Print Server running on {bind_desc} (dir={WEB_DIR})', flush=True)
    server.serve_forever()


if __name__ == '__main__':
    main()
