package com.drinkpos.app;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.hardware.usb.UsbConstants;
import android.hardware.usb.UsbDevice;
import android.hardware.usb.UsbDeviceConnection;
import android.hardware.usb.UsbEndpoint;
import android.hardware.usb.UsbInterface;
import android.hardware.usb.UsbManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.util.Base64;
import android.view.Window;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.OutputStream;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.NetworkInterface;
import java.net.Socket;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.Enumeration;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

public class MainActivity extends Activity {
    private WebView webView;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        if (handlePrintIntentIfPresent(getIntent())) {
            finish();
            return;
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            Window window = getWindow();
            window.setStatusBarColor(0xFF00695C);
        }

        webView = new WebView(this);
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setDatabaseEnabled(true);
        settings.setAllowFileAccess(true);
        settings.setAllowFileAccessFromFileURLs(true);
        settings.setAllowUniversalAccessFromFileURLs(true);
        settings.setLoadWithOverviewMode(true);
        settings.setUseWideViewPort(true);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            settings.setMixedContentMode(WebSettings.MIXED_CONTENT_ALWAYS_ALLOW);
        }

        webView.addJavascriptInterface(new AndroidPosBridge(this), "AndroidPosNative");
        webView.setWebViewClient(new WebViewClient());
        webView.setWebChromeClient(new WebChromeClient());
        setContentView(webView);

        webView.loadUrl("file:///android_asset/index.html");
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        if (handlePrintIntentIfPresent(intent)) {
            finish();
        }
    }

    private boolean handlePrintIntentIfPresent(Intent intent) {
        if (intent == null) return false;
        Uri dataUri = intent.getData();
        if (dataUri == null) return false;
        if (!"drinkpos".equalsIgnoreCase(dataUri.getScheme()) || !"print".equalsIgnoreCase(dataUri.getHost())) {
            return false;
        }
        final String mode = dataUri.getQueryParameter("mode") != null ? dataUri.getQueryParameter("mode").trim().toUpperCase(Locale.US) : "LAN_DIRECT";
        final String ip = dataUri.getQueryParameter("ip") != null ? dataUri.getQueryParameter("ip").trim() : "192.168.1.111";
        final String portStr = dataUri.getQueryParameter("port");
        final String b64 = dataUri.getQueryParameter("b64") != null ? dataUri.getQueryParameter("b64") : "";
        int parsedPort = 9100;
        try {
            if (portStr != null && !portStr.trim().isEmpty()) {
                parsedPort = Integer.parseInt(portStr.trim());
            }
        } catch (Exception ignored) {}
        final int port = (parsedPort > 0 && parsedPort <= 65535) ? parsedPort : 9100;
        final AndroidPosBridge bridge = new AndroidPosBridge(this);

        new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    String rawRes = "USB".equals(mode)
                            ? bridge.sendRawUsbBase64(b64, 4000)
                            : bridge.sendRawTcpBase64(ip, port, b64, 3500);
                    JSONObject obj = new JSONObject(rawRes);
                    final String msg = obj.optBoolean("ok", false)
                            ? ("POS Bán Nước: Đã in " + ("USB".equals(mode) ? "USB OTG" : (ip + ":" + port)))
                            : ("Lỗi in: " + obj.optString("error", "Không rõ"));
                    runOnUiThread(new Runnable() {
                        @Override
                        public void run() {
                            Toast.makeText(getApplicationContext(), msg, Toast.LENGTH_SHORT).show();
                        }
                    });
                } catch (final Exception ex) {
                    runOnUiThread(new Runnable() {
                        @Override
                        public void run() {
                            Toast.makeText(getApplicationContext(), "Lỗi in: " + ex.getMessage(), Toast.LENGTH_SHORT).show();
                        }
                    });
                }
            }
        }).start();
        return true;
    }

    @Override
    public void onBackPressed() {
        if (webView != null && webView.canGoBack()) {
            webView.goBack();
        } else {
            super.onBackPressed();
        }
    }

    public static class AndroidPosBridge {
        private static final String ACTION_USB_PERMISSION = "com.drinkpos.app.USB_PERMISSION";
        private final Context appContext;

        public AndroidPosBridge(Context context) {
            this.appContext = context.getApplicationContext();
        }

        private static class UsbPrinterTarget {
            final UsbDevice device;
            final UsbInterface intf;
            final UsbEndpoint outEndpoint;

            UsbPrinterTarget(UsbDevice device, UsbInterface intf, UsbEndpoint outEndpoint) {
                this.device = device;
                this.intf = intf;
                this.outEndpoint = outEndpoint;
            }
        }

        private UsbPrinterTarget findUsbPrinterTarget(UsbManager manager) {
            if (manager == null) return null;
            HashMap<String, UsbDevice> list = manager.getDeviceList();
            if (list == null || list.isEmpty()) return null;
            for (UsbDevice dev : list.values()) {
                if (dev == null) continue;
                boolean isAntechVid = dev.getVendorId() == 0x0FE6;
                int ifCount = dev.getInterfaceCount();
                for (int i = 0; i < ifCount; i++) {
                    UsbInterface intf = dev.getInterface(i);
                    if (intf == null) continue;
                    boolean isPrinterClass = intf.getInterfaceClass() == UsbConstants.USB_CLASS_PRINTER;
                    if (!isAntechVid && !isPrinterClass) continue;
                    int epCount = intf.getEndpointCount();
                    for (int j = 0; j < epCount; j++) {
                        UsbEndpoint ep = intf.getEndpoint(j);
                        if (ep != null
                                && ep.getType() == UsbConstants.USB_ENDPOINT_XFER_BULK
                                && ep.getDirection() == UsbConstants.USB_DIR_OUT) {
                            return new UsbPrinterTarget(dev, intf, ep);
                        }
                    }
                }
            }
            return null;
        }

        private String formatUsbDevicePath(UsbDevice dev) {
            return String.format(
                    Locale.US,
                    "VID_%04X&PID_%04X (%s)",
                    dev.getVendorId(),
                    dev.getProductId(),
                    dev.getDeviceName() != null ? dev.getDeviceName() : "usb"
            );
        }

        @JavascriptInterface
        public String checkUsbPrinter() {
            JSONObject res = new JSONObject();
            UsbManager manager = (UsbManager) appContext.getSystemService(Context.USB_SERVICE);
            boolean connected = false;
            boolean permissionRequested = false;
            String devicePath = "";
            String err = "";
            if (manager == null) {
                err = "Thiết bị không hỗ trợ USB OTG Host";
            } else {
                UsbPrinterTarget target = findUsbPrinterTarget(manager);
                if (target == null) {
                    err = "Chưa tìm thấy máy in USB cắm qua cáp OTG trên thiết bị này";
                } else {
                    devicePath = formatUsbDevicePath(target.device);
                    if (manager.hasPermission(target.device)) {
                        connected = true;
                    } else {
                        PendingIntent pi = PendingIntent.getBroadcast(
                                appContext,
                                0,
                                new Intent(ACTION_USB_PERMISSION),
                                PendingIntent.FLAG_UPDATE_CURRENT
                        );
                        manager.requestPermission(target.device, pi);
                        permissionRequested = true;
                        err = "Đang xin quyền USB OTG, hãy bấm Cho phép trên màn hình rồi thử lại";
                    }
                }
            }
            try {
                res.put("ok", true);
                res.put("connected", connected);
                res.put("permissionRequested", permissionRequested);
                res.put("devicePath", devicePath);
                res.put("error", err);
            } catch (Exception ignored) {
            }
            return res.toString();
        }

        @JavascriptInterface
        public String sendRawUsbBase64(String base64Payload, int timeoutMs) {
            JSONObject res = new JSONObject();
            int effTimeout = timeoutMs > 0 ? timeoutMs : 3500;
            UsbManager manager = (UsbManager) appContext.getSystemService(Context.USB_SERVICE);
            if (manager == null) {
                try {
                    res.put("ok", false);
                    res.put("error", "Thiết bị không hỗ trợ USB OTG Host");
                } catch (Exception ignored) {}
                return res.toString();
            }
            UsbPrinterTarget target = findUsbPrinterTarget(manager);
            if (target == null) {
                try {
                    res.put("ok", false);
                    res.put("error", "Chưa cắm máy in USB qua cáp OTG trên thiết bị này");
                } catch (Exception ignored) {}
                return res.toString();
            }
            String devicePath = formatUsbDevicePath(target.device);
            if (!manager.hasPermission(target.device)) {
                PendingIntent pi = PendingIntent.getBroadcast(
                        appContext,
                        0,
                        new Intent(ACTION_USB_PERMISSION),
                        PendingIntent.FLAG_UPDATE_CURRENT
                );
                manager.requestPermission(target.device, pi);
                try {
                    res.put("ok", false);
                    res.put("error", "Chưa cấp quyền USB OTG cho máy in, vui lòng bấm Cho phép rồi in lại");
                    res.put("devicePath", devicePath);
                } catch (Exception ignored) {}
                return res.toString();
            }

            UsbDeviceConnection conn = null;
            boolean claimed = false;
            try {
                byte[] data = Base64.decode(base64Payload, Base64.DEFAULT);
                conn = manager.openDevice(target.device);
                if (conn == null) {
                    throw new IllegalStateException("Không mở được kết nối thiết bị USB");
                }
                claimed = conn.claimInterface(target.intf, true);
                if (!claimed) {
                    throw new IllegalStateException("Không chiếm quyền giao tiếp USB interface máy in");
                }
                int offset = 0;
                int totalWritten = 0;
                while (offset < data.length) {
                    int chunkLen = Math.min(16384, data.length - offset);
                    byte[] chunk = (offset == 0 && chunkLen == data.length)
                            ? data
                            : Arrays.copyOfRange(data, offset, offset + chunkLen);
                    int written = conn.bulkTransfer(target.outEndpoint, chunk, chunk.length, effTimeout);
                    if (written < 0) {
                        throw new IllegalStateException("Lỗi ghi dữ liệu USB (bulkTransfer=" + written + ")");
                    }
                    totalWritten += written;
                    offset += chunkLen;
                }
                res.put("ok", true);
                res.put("bytesWritten", totalWritten);
                res.put("devicePath", devicePath);
            } catch (Exception ex) {
                try {
                    res.put("ok", false);
                    res.put("error", ex.getMessage() != null ? ex.getMessage() : ex.toString());
                    res.put("devicePath", devicePath);
                } catch (Exception ignored) {}
            } finally {
                if (conn != null) {
                    if (claimed) {
                        try { conn.releaseInterface(target.intf); } catch (Exception ignored) {}
                    }
                    try { conn.close(); } catch (Exception ignored) {}
                }
            }
            return res.toString();
        }
        private List<String> discoverLanIpv4s() {
            List<String> ips = new ArrayList<String>();
            try {
                Enumeration<NetworkInterface> ifaces = NetworkInterface.getNetworkInterfaces();
                if (ifaces != null) {
                    while (ifaces.hasMoreElements()) {
                        NetworkInterface iface = ifaces.nextElement();
                        if (!iface.isUp() || iface.isLoopback()) continue;
                        String name = iface.getName() != null ? iface.getName().toLowerCase() : "";
                        Enumeration<InetAddress> addrs = iface.getInetAddresses();
                        while (addrs.hasMoreElements()) {
                            InetAddress addr = addrs.nextElement();
                            if (addr instanceof Inet4Address && !addr.isLoopbackAddress() && addr.isSiteLocalAddress()) {
                                String ip = addr.getHostAddress();
                                if (ip != null && !ips.contains(ip)) {
                                    if (name.startsWith("wlan")) {
                                        ips.add(0, ip);
                                    } else {
                                        ips.add(ip);
                                    }
                                }
                            }
                        }
                    }
                }
            } catch (Exception ignored) {
            }
            return ips;
        }

        @JavascriptInterface
        public String getLocalLanIps() {
            JSONArray arr = new JSONArray();
            List<String> ips = discoverLanIpv4s();
            for (int i = 0; i < ips.size(); i++) {
                arr.put(ips.get(i));
            }
            return arr.toString();
        }

        @JavascriptInterface
        public String checkTcpPrinter(String host, int port, int timeoutMs) {
            JSONObject res = new JSONObject();
            String cleanHost = host != null ? host.trim() : "";
            int effPort = port > 0 && port <= 65535 ? port : 9100;
            int effTimeout = timeoutMs > 0 ? timeoutMs : 1500;
            boolean connected = false;
            String err = "";
            if (cleanHost.isEmpty()) {
                err = "Chưa nhập địa chỉ IP máy in";
            } else {
                Socket sock = null;
                try {
                    sock = new Socket();
                    sock.connect(new InetSocketAddress(cleanHost, effPort), effTimeout);
                    connected = true;
                } catch (Exception ex) {
                    err = ex.getMessage() != null ? ex.getMessage() : ex.toString();
                } finally {
                    if (sock != null) {
                        try { sock.close(); } catch (Exception ignored) {}
                    }
                }
            }
            try {
                res.put("ok", true);
                res.put("connected", connected);
                res.put("tcpError", err);
                JSONArray arr = new JSONArray();
                List<String> ips = discoverLanIpv4s();
                for (int i = 0; i < ips.size(); i++) arr.put(ips.get(i));
                res.put("localLanIps", arr);
            } catch (Exception ignored) {
            }
            return res.toString();
        }

        @JavascriptInterface
        public String scanSubnetPrinters(final int port, int timeoutMs) {
            JSONObject res = new JSONObject();
            final int effPort = port > 0 && port <= 65535 ? port : 9100;
            final int effTimeout = timeoutMs > 0 ? timeoutMs : 350;
            List<String> ips = discoverLanIpv4s();
            String selfIp = ips.size() > 0 ? ips.get(0) : "";
            String subnet = "";
            List<String> found = new ArrayList<String>();

            if (!selfIp.isEmpty()) {
                String[] parts = selfIp.split("\\.");
                if (parts.length == 4) {
                    final String prefix = parts[0] + "." + parts[1] + "." + parts[2];
                    subnet = prefix + ".*";
                    ExecutorService pool = Executors.newFixedThreadPool(48);
                    List<Future<String>> futures = new ArrayList<Future<String>>();
                    for (int hostNum = 1; hostNum <= 254; hostNum++) {
                        final String targetIp = prefix + "." + hostNum;
                        if (targetIp.equals(selfIp)) continue;
                        futures.add(pool.submit(new Callable<String>() {
                            @Override
                            public String call() {
                                Socket s = null;
                                try {
                                    s = new Socket();
                                    s.connect(new InetSocketAddress(targetIp, effPort), effTimeout);
                                    return targetIp;
                                } catch (Exception ignored) {
                                    return null;
                                } finally {
                                    if (s != null) {
                                        try { s.close(); } catch (Exception ignored) {}
                                    }
                                }
                            }
                        }));
                    }
                    pool.shutdown();
                    for (int i = 0; i < futures.size(); i++) {
                        try {
                            String hit = futures.get(i).get();
                            if (hit != null) found.add(hit);
                        } catch (Exception ignored) {
                        }
                    }
                    Collections.sort(found, new Comparator<String>() {
                        @Override
                        public int compare(String a, String b) {
                            try {
                                String[] pa = a.split("\\.");
                                String[] pb = b.split("\\.");
                                return Integer.parseInt(pa[3]) - Integer.parseInt(pb[3]);
                            } catch (Exception e) {
                                return a.compareTo(b);
                            }
                        }
                    });
                }
            }

            try {
                res.put("ok", true);
                res.put("subnet", subnet);
                res.put("port", effPort);
                JSONArray printersArr = new JSONArray();
                for (int i = 0; i < found.size(); i++) {
                    JSONObject item = new JSONObject();
                    item.put("ip", found.get(i));
                    item.put("port", effPort);
                    printersArr.put(item);
                }
                res.put("printers", printersArr);
                JSONArray lanArr = new JSONArray();
                for (int i = 0; i < ips.size(); i++) lanArr.put(ips.get(i));
                res.put("localLanIps", lanArr);
            } catch (Exception ignored) {
            }
            return res.toString();
        }

        @JavascriptInterface
        public String sendRawTcpBase64(String host, int port, String base64Payload, int timeoutMs) {
            JSONObject res = new JSONObject();
            String cleanHost = host != null ? host.trim() : "";
            int effPort = port > 0 && port <= 65535 ? port : 9100;
            int effTimeout = timeoutMs > 0 ? timeoutMs : 3500;
            if (cleanHost.isEmpty()) {
                try {
                    res.put("ok", false);
                    res.put("error", "Chưa nhập IP máy in");
                } catch (Exception ignored) {}
                return res.toString();
            }
            Socket sock = null;
            try {
                byte[] data = Base64.decode(base64Payload, Base64.DEFAULT);
                sock = new Socket();
                sock.connect(new InetSocketAddress(cleanHost, effPort), effTimeout);
                sock.setSoTimeout(effTimeout);
                OutputStream os = sock.getOutputStream();
                os.write(data);
                os.flush();
                res.put("ok", true);
                res.put("bytesWritten", data.length);
            } catch (Exception ex) {
                try {
                    res.put("ok", false);
                    res.put("error", ex.getMessage() != null ? ex.getMessage() : ex.toString());
                } catch (Exception ignored) {}
            } finally {
                if (sock != null) {
                    try { sock.close(); } catch (Exception ignored) {}
                }
            }
            return res.toString();
        }
    }
}
