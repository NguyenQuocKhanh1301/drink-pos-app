"""Local HTTP + Direct USB Thermal Printer Server (50x30mm) for ANTECH AP3120USE.

Serves static files from web_preview/ and exposes:
  - GET  /api/printer/status
  - POST /api/printer/print
"""

import ctypes
from ctypes import wintypes
from datetime import datetime
import functools
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import struct
import threading
import winreg
import zlib

PORT = 8090
WEB_DIR = os.path.dirname(os.path.abspath(__file__))
PREVIEW_PNG_PATH = os.path.join(WEB_DIR, 'last_printed_50x30.png')

# 50x30mm @ 203 DPI -> printable raster 384 x 224 px (48 bytes wide)
TICKET_W = 384
TICKET_H = 224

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
DT_NOPREFIX = 0x00000800
DT_END_ELLIPSIS = 0x00008000

USB_LOCK = threading.Lock()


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
    # Prefer the higher USB port index first when multiple ports share VID/PID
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


def _make_font(height, bold=False):
    return gdi32.CreateFontW(
        -height, 0, 0, 0,
        700 if bold else 400,
        0, 0, 0,
        1, 0, 0, 3, 0,  # DEFAULT_CHARSET, NONANTIALIASED_QUALITY (crisp 1-bit thermal)
        'Tahoma',
    )


def _draw_text(hdc, font, text, left, top, right, bottom, flags):
    old = gdi32.SelectObject(hdc, font)
    rect = wintypes.RECT(left, top, right, bottom)
    user32.DrawTextW(hdc, text, -1, ctypes.byref(rect), flags | DT_NOPREFIX)
    gdi32.SelectObject(hdc, old)


def render_50x30_bitmap(order, cup_index=1, cup_total=1):
    """Render a 384x224 monochrome buffer + RGBA bytes using Win32 GDI."""
    hdc = gdi32.CreateCompatibleDC(None)
    bmi = BITMAPINFO()
    bmi.bmiHeader.biSize = ctypes.sizeof(BITMAPINFOHEADER)
    bmi.bmiHeader.biWidth = TICKET_W
    bmi.bmiHeader.biHeight = -TICKET_H  # top-down DIB
    bmi.bmiHeader.biPlanes = 1
    bmi.bmiHeader.biBitCount = 32
    bmi.bmiHeader.biCompression = 0

    bits_ptr = ctypes.c_void_p()
    hbmp = gdi32.CreateDIBSection(hdc, ctypes.byref(bmi), 0, ctypes.byref(bits_ptr), None, 0)
    if not hbmp:
        gdi32.DeleteDC(hdc)
        raise RuntimeError('CreateDIBSection failed')

    old_bmp = gdi32.SelectObject(hdc, hbmp)
    white_brush = gdi32.GetStockObject(0)  # WHITE_BRUSH
    black_brush = gdi32.GetStockObject(4)  # BLACK_BRUSH

    try:
        full_rect = wintypes.RECT(0, 0, TICKET_W, TICKET_H)
        user32.FillRect(hdc, ctypes.byref(full_rect), white_brush)
        gdi32.SetBkMode(hdc, 1)  # TRANSPARENT
        gdi32.SetTextColor(hdc, 0x00000000)

        f_hdr = _make_font(16, bold=True)
        f_small = _make_font(15, bold=False)
        f_drink = _make_font(23, bold=True)
        f_opt = _make_font(17, bold=False)
        f_total_lbl = _make_font(17, bold=True)
        f_total_val = _make_font(24, bold=True)

        created_at = order.get('createdAt') or ''
        try:
            dt = datetime.fromisoformat(created_at.replace('Z', '+00:00')).astimezone()
            time_str = dt.strftime('%H:%M %d/%m')
        except Exception:
            time_str = datetime.now().strftime('%H:%M %d/%m')

        cup_suffix = f' • Ly {cup_index}/{cup_total}' if cup_total > 1 else ''
        _draw_text(hdc, f_hdr, 'POS BÁN NƯỚC', 6, 4, 175, 28, DT_LEFT)
        _draw_text(hdc, f_small, f'{time_str}{cup_suffix}', 170, 5, TICKET_W - 6, 28, DT_RIGHT)

        user32.FillRect(hdc, ctypes.byref(wintypes.RECT(6, 29, TICKET_W - 6, 31)), black_brush)

        qty = int(order.get('quantity') or 1)
        drink_name = str(order.get('drinkName') or 'Đồ uống')
        size = str(order.get('size') or 'M')
        _draw_text(
            hdc, f_drink, f'{qty}x {drink_name} ({size})',
            6, 35, TICKET_W - 6, 92, DT_LEFT | DT_WORDBREAK
        )

        sugar = str(order.get('sugarLevel') or '100%')
        ice = str(order.get('iceLevel') or 'Bình thường')
        _draw_text(
            hdc, f_opt, f'Đường {sugar} • {ice}',
            6, 94, TICKET_W - 6, 118, DT_LEFT | DT_END_ELLIPSIS
        )

        toppings = order.get('toppings') or []
        top_text = '+ ' + ', '.join(str(t) for t in toppings) if toppings else 'Không topping'
        _draw_text(
            hdc, f_opt, top_text,
            6, 119, TICKET_W - 6, 166, DT_LEFT | DT_WORDBREAK
        )

        user32.FillRect(hdc, ctypes.byref(wintypes.RECT(6, 171, TICKET_W - 6, 173)), black_brush)
        _draw_text(hdc, f_total_lbl, 'TỔNG TIỀN (50x30):', 6, 182, 175, 214, DT_LEFT)
        _draw_text(hdc, f_total_val, format_vnd(order.get('totalAmount', 0)), 175, 178, TICKET_W - 6, 216, DT_RIGHT)

        gdi32.GdiFlush()
        buf = (ctypes.c_ubyte * (TICKET_W * TICKET_H * 4)).from_address(bits_ptr.value)
        raw_bgra = bytes(buf)

        for font in (f_hdr, f_small, f_drink, f_opt, f_total_lbl, f_total_val):
            gdi32.DeleteObject(font)
    finally:
        gdi32.SelectObject(hdc, old_bmp)
        gdi32.DeleteObject(hbmp)
        gdi32.DeleteDC(hdc)

    # Convert BGRA buffer to packed 1-bit MSB-first rows (1 = black, 0 = white)
    row_bytes = TICKET_W // 8
    mono = bytearray(row_bytes * TICKET_H)
    rgb_rows = []
    for y in range(TICKET_H):
        row_start = y * TICKET_W * 4
        png_row = bytearray([0])  # filter type 0
        for bx in range(row_bytes):
            byte_val = 0
            for bit in range(8):
                px = bx * 8 + bit
                off = row_start + px * 4
                lum = (raw_bgra[off] + raw_bgra[off + 1] + raw_bgra[off + 2]) // 3
                is_black = lum < 170
                if is_black:
                    byte_val |= (1 << (7 - bit))
                    png_row.extend((0, 0, 0))
                else:
                    png_row.extend((255, 255, 255))
            mono[y * row_bytes + bx] = byte_val
        rgb_rows.append(bytes(png_row))

    return bytes(mono), b''.join(rgb_rows)


def save_preview_png(rgb_scanlines, out_path):
    def chunk(tag, data):
        return (
            struct.pack('>I', len(data))
            + tag
            + data
            + struct.pack('>I', zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    ihdr = struct.pack('>IIBBBBB', TICKET_W, TICKET_H, 8, 2, 0, 0, 0)
    idat = zlib.compress(rgb_scanlines, level=6)
    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', idat) + chunk(b'IEND', b'')
    with open(out_path, 'wb') as f:
        f.write(png)


def build_escpos_50x30(mono_bytes):
    row_bytes = TICKET_W // 8
    header = (
        b'\x1b\x40'  # ESC @ Initialize
        + b'\x1d\x76\x30\x00'  # GS v 0 m=0 normal
        + struct.pack('<HH', row_bytes, TICKET_H)
    )
    footer = b'\x1b\x64\x03\x1d\x56\x42\x00'  # feed 3 lines & cut if supported
    return header + mono_bytes + footer


def build_tspl_50x30(mono_bytes):
    row_bytes = TICKET_W // 8
    # TSPL BITMAP expects 0 = black dot, 1 = white background
    inv = bytes((b ^ 0xFF) for b in mono_bytes)
    cmd_head = (
        f'SIZE 50 mm,30 mm\r\n'
        f'GAP 2 mm,0 mm\r\n'
        f'DIRECTION 1\r\n'
        f'REFERENCE 0,0\r\n'
        f'CLS\r\n'
        f'BITMAP 8,8,{row_bytes},{TICKET_H},0,'
    ).encode('ascii')
    return cmd_head + inv + b'\r\nPRINT 1,1\r\n'


class PosPrintRequestHandler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
        self.send_header('Access-Control-Allow-Headers', 'Content-Type')
        super().end_headers()

    def _send_json(self, code, payload):
        body = json.dumps(payload, ensure_ascii=False).encode('utf-8')
        self.send_response(code)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self):
        self.send_response(204)
        self.end_headers()

    def do_GET(self):
        clean_path = self.path.split('?')[0]
        if clean_path == '/api/printer/status':
            dev_path = find_usb_printer_path()
            self._send_json(200, {
                'ok': True,
                'connected': bool(dev_path),
                'printerModel': 'ANTECH AP3120USE',
                'devicePath': dev_path or '',
                'paperSize': '50x30mm',
                'defaultCommand': 'ESCPOS',
            })
            return
        super().do_GET()

    def do_POST(self):
        clean_path = self.path.split('?')[0]
        if clean_path != '/api/printer/print':
            self._send_json(404, {'ok': False, 'error': 'Not found'})
            return

        try:
            length = int(self.headers.get('Content-Length') or '0')
            raw = self.rfile.read(length)
            payload = json.loads(raw.decode('utf-8')) if raw else {}
        except Exception as exc:
            self._send_json(400, {'ok': False, 'error': f'Invalid JSON: {exc}'})
            return

        dev_path = find_usb_printer_path()
        if not dev_path:
            self._send_json(503, {
                'ok': False,
                'error': 'Không tìm thấy máy in ANTECH qua cổng USB. Kiểm tra nguồn và cáp USB.',
            })
            return

        command = str(payload.get('command') or 'ESCPOS').upper()
        orders = payload.get('orders') or []
        if not orders:
            self._send_json(400, {'ok': False, 'error': 'Danh sách đơn cần in đang trống'})
            return

        total_bytes = 0
        tickets_printed = 0
        try:
            total_orders = len(orders)
            for idx, order in enumerate(orders, start=1):
                mono, png_rows = render_50x30_bitmap(order, idx, total_orders)
                save_preview_png(png_rows, PREVIEW_PNG_PATH)
                packet = build_tspl_50x30(mono) if command == 'TSPL' else build_escpos_50x30(mono)
                total_bytes += write_raw_usb(dev_path, packet)
                tickets_printed += 1

            self._send_json(200, {
                'ok': True,
                'printerModel': 'ANTECH AP3120USE',
                'devicePath': dev_path,
                'command': command,
                'paperSize': '50x30mm',
                'ticketsPrinted': tickets_printed,
                'bytesWritten': total_bytes,
                'previewPng': 'last_printed_50x30.png',
            })
        except Exception as exc:
            self._send_json(500, {'ok': False, 'error': str(exc)})


def main():
    handler = functools.partial(PosPrintRequestHandler, directory=WEB_DIR)
    server = ThreadingHTTPServer(('0.0.0.0', PORT), handler)
    print(f'POS USB Print Server running on http://0.0.0.0:{PORT} (dir={WEB_DIR})', flush=True)
    server.serve_forever()


if __name__ == '__main__':
    main()
