package com.drinkpos.app;
import android.app.*;
import android.content.*;
import android.hardware.usb.*;
import android.net.Uri;
import android.os.*;
import android.util.Base64;
import android.webkit.*;
import android.widget.Toast;
import org.json.*;
import java.io.OutputStream;
import java.net.*;
import java.util.*;
import java.util.concurrent.*;
public class MainActivity extends Activity {
    private WebView webView;
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (handlePrintIntentIfPresent(getIntent())) { finish(); return; }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) getWindow().setStatusBarColor(0xFF00695C);
        webView = new WebView(this);
        WebSettings s = webView.getSettings();
        s.setJavaScriptEnabled(true); s.setDomStorageEnabled(true); s.setDatabaseEnabled(true);
        s.setAllowFileAccess(true); s.setAllowFileAccessFromFileURLs(true); s.setAllowUniversalAccessFromFileURLs(true);
        s.setLoadWithOverviewMode(true); s.setUseWideViewPort(true);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) s.setMixedContentMode(WebSettings.MIXED_CONTENT_ALWAYS_ALLOW);
        webView.addJavascriptInterface(new AndroidPosBridge(this), "AndroidPosNative");
        webView.setWebViewClient(new WebViewClient());
        webView.setWebChromeClient(new WebChromeClient());
        setContentView(webView);
        webView.loadUrl("file:///android_asset/index.html");
    }
    @Override
    protected void onNewIntent(Intent intent) { super.onNewIntent(intent); if (handlePrintIntentIfPresent(intent)) finish(); }
    private void toastUi(final String msg) {
        runOnUiThread(new Runnable() { @Override public void run() { Toast.makeText(getApplicationContext(), msg, Toast.LENGTH_SHORT).show(); } });
    }
    private boolean handlePrintIntentIfPresent(Intent intent) {
        Uri dataUri = intent != null ? intent.getData() : null;
        if (dataUri == null || !"drinkpos".equalsIgnoreCase(dataUri.getScheme()) || !"print".equalsIgnoreCase(dataUri.getHost())) return false;
        final String mode = dataUri.getQueryParameter("mode") != null ? dataUri.getQueryParameter("mode").trim().toUpperCase(Locale.US) : "LAN_DIRECT";
        final String ip = dataUri.getQueryParameter("ip") != null ? dataUri.getQueryParameter("ip").trim() : "192.168.1.111";
        final String portStr = dataUri.getQueryParameter("port"), b64 = dataUri.getQueryParameter("b64") != null ? dataUri.getQueryParameter("b64") : "";
        int parsedPort = 9100;
        try { if (portStr != null && !portStr.trim().isEmpty()) parsedPort = Integer.parseInt(portStr.trim()); } catch (Exception ignored) {}
        final int port = (parsedPort > 0 && parsedPort <= 65535) ? parsedPort : 9100;
        final AndroidPosBridge bridge = new AndroidPosBridge(this);
        new Thread(new Runnable() {
            @Override public void run() {
                try {
                    JSONObject obj = new JSONObject("USB".equals(mode) ? bridge.sendRawUsbBase64(b64, 4000) : bridge.sendRawTcpBase64(ip, port, b64, 3500));
                    toastUi(obj.optBoolean("ok", false) ? ("POS Bán Nước: Đã in " + ("USB".equals(mode) ? "USB OTG" : (ip + ":" + port))) : ("Lỗi in: " + obj.optString("error", "Không rõ")));
                } catch (Exception ex) { toastUi("Lỗi in: " + ex.getMessage()); }
            }
        }).start();
        return true;
    }
    @Override
    public void onBackPressed() { if (webView != null && webView.canGoBack()) webView.goBack(); else super.onBackPressed(); }
    public static class AndroidPosBridge {
        private static final String ACTION_USB_PERMISSION = "com.drinkpos.app.USB_PERMISSION";
        private final Context appContext;
        public AndroidPosBridge(Context context) { this.appContext = context.getApplicationContext(); }
        private static class UsbPrinterTarget {
            final UsbDevice device; final UsbInterface intf; final UsbEndpoint outEndpoint;
            UsbPrinterTarget(UsbDevice d, UsbInterface i, UsbEndpoint o) { device = d; intf = i; outEndpoint = o; }
        }
        private String jsonError(String err, String devicePath) {
            JSONObject res = new JSONObject();
            try { res.put("ok", false); res.put("error", err != null ? err : "Unknown error"); if (devicePath != null) res.put("devicePath", devicePath); } catch (Exception ignored) {}
            return res.toString();
        }
        private JSONArray toJsonArray(List<String> items) {
            JSONArray arr = new JSONArray();
            for (int i = 0; i < items.size(); i++) arr.put(items.get(i));
            return arr;
        }
        private void requestUsbPerm(UsbManager mgr, UsbDevice dev) {
            mgr.requestPermission(dev, PendingIntent.getBroadcast(appContext, 0, new Intent(ACTION_USB_PERMISSION), PendingIntent.FLAG_UPDATE_CURRENT));
        }
        private void closeQuietly(Socket s) { if (s != null) { try { s.close(); } catch (Exception ignored) {} } }
        private UsbPrinterTarget findUsbPrinterTarget(UsbManager manager) {
            HashMap<String, UsbDevice> list = manager != null ? manager.getDeviceList() : null;
            if (list == null || list.isEmpty()) return null;
            for (UsbDevice dev : list.values()) {
                if (dev == null) continue;
                boolean isAntechVid = dev.getVendorId() == 0x0FE6;
                for (int i = 0; i < dev.getInterfaceCount(); i++) {
                    UsbInterface intf = dev.getInterface(i);
                    if (intf == null || (!isAntechVid && intf.getInterfaceClass() != UsbConstants.USB_CLASS_PRINTER)) continue;
                    for (int j = 0; j < intf.getEndpointCount(); j++) {
                        UsbEndpoint ep = intf.getEndpoint(j);
                        if (ep != null && ep.getType() == UsbConstants.USB_ENDPOINT_XFER_BULK && ep.getDirection() == UsbConstants.USB_DIR_OUT) return new UsbPrinterTarget(dev, intf, ep);
                    }
                }
            }
            return null;
        }
        private String formatUsbDevicePath(UsbDevice dev) {
            return String.format(Locale.US, "VID_%04X&PID_%04X (%s)", dev.getVendorId(), dev.getProductId(), dev.getDeviceName() != null ? dev.getDeviceName() : "usb");
        }
        @JavascriptInterface
        public String checkUsbPrinter() {
            JSONObject res = new JSONObject();
            UsbManager manager = (UsbManager) appContext.getSystemService(Context.USB_SERVICE);
            boolean connected = false, permissionRequested = false;
            String devicePath = "", err = "";
            if (manager == null) err = "Thiết bị không hỗ trợ USB OTG Host";
            else {
                UsbPrinterTarget target = findUsbPrinterTarget(manager);
                if (target == null) err = "Chưa tìm thấy máy in USB cắm qua cáp OTG trên thiết bị này";
                else {
                    devicePath = formatUsbDevicePath(target.device);
                    if (manager.hasPermission(target.device)) connected = true;
                    else { requestUsbPerm(manager, target.device); permissionRequested = true; err = "Đang xin quyền USB OTG, hãy bấm Cho phép trên màn hình rồi thử lại"; }
                }
            }
            try { res.put("ok", true); res.put("connected", connected); res.put("permissionRequested", permissionRequested); res.put("devicePath", devicePath); res.put("error", err); } catch (Exception ignored) {}
            return res.toString();
        }
        @JavascriptInterface
        public String sendRawUsbBase64(String base64Payload, int timeoutMs) {
            int effTimeout = timeoutMs > 0 ? timeoutMs : 3500;
            UsbManager manager = (UsbManager) appContext.getSystemService(Context.USB_SERVICE);
            if (manager == null) return jsonError("Thiết bị không hỗ trợ USB OTG Host", null);
            UsbPrinterTarget target = findUsbPrinterTarget(manager);
            if (target == null) return jsonError("Chưa cắm máy in USB qua cáp OTG trên thiết bị này", null);
            String devicePath = formatUsbDevicePath(target.device);
            if (!manager.hasPermission(target.device)) {
                requestUsbPerm(manager, target.device);
                return jsonError("Chưa cấp quyền USB OTG cho máy in, vui lòng bấm Cho phép rồi in lại", devicePath);
            }
            UsbDeviceConnection conn = null;
            boolean claimed = false;
            try {
                byte[] data = Base64.decode(base64Payload, Base64.DEFAULT);
                conn = manager.openDevice(target.device);
                if (conn == null) throw new IllegalStateException("Không mở được kết nối thiết bị USB");
                claimed = conn.claimInterface(target.intf, true);
                if (!claimed) throw new IllegalStateException("Không chiếm quyền giao tiếp USB interface máy in");
                int offset = 0, totalWritten = 0;
                while (offset < data.length) {
                    int chunkLen = Math.min(16384, data.length - offset);
                    byte[] chunk = (offset == 0 && chunkLen == data.length) ? data : Arrays.copyOfRange(data, offset, offset + chunkLen);
                    int written = conn.bulkTransfer(target.outEndpoint, chunk, chunk.length, effTimeout);
                    if (written < 0) throw new IllegalStateException("Lỗi ghi dữ liệu USB (bulkTransfer=" + written + ")");
                    totalWritten += written; offset += chunkLen;
                }
                JSONObject res = new JSONObject();
                res.put("ok", true); res.put("bytesWritten", totalWritten); res.put("devicePath", devicePath);
                return res.toString();
            } catch (Exception ex) { return jsonError(ex.getMessage() != null ? ex.getMessage() : ex.toString(), devicePath); }
            finally {
                if (conn != null) {
                    if (claimed) { try { conn.releaseInterface(target.intf); } catch (Exception ignored) {} }
                    try { conn.close(); } catch (Exception ignored) {}
                }
            }
        }
        private List<String> discoverLanIpv4s() {
            List<String> ips = new ArrayList<String>();
            try {
                Enumeration<NetworkInterface> ifaces = NetworkInterface.getNetworkInterfaces();
                if (ifaces != null) {
                    for (NetworkInterface iface : Collections.list(ifaces)) {
                        if (!iface.isUp() || iface.isLoopback()) continue;
                        String name = iface.getName() != null ? iface.getName().toLowerCase() : "";
                        for (InetAddress addr : Collections.list(iface.getInetAddresses())) {
                            if (addr instanceof Inet4Address && !addr.isLoopbackAddress() && addr.isSiteLocalAddress()) {
                                String ip = addr.getHostAddress();
                                if (ip != null && !ips.contains(ip)) { if (name.startsWith("wlan")) ips.add(0, ip); else ips.add(ip); }
                            }
                        }
                    }
                }
            } catch (Exception ignored) {}
            return ips;
        }
        @JavascriptInterface
        public String getLocalLanIps() { return toJsonArray(discoverLanIpv4s()).toString(); }
        @JavascriptInterface
        public String checkTcpPrinter(String host, int port, int timeoutMs) {
            JSONObject res = new JSONObject();
            String cleanHost = host != null ? host.trim() : "", err = "";
            int effPort = (port > 0 && port <= 65535) ? port : 9100, effTimeout = timeoutMs > 0 ? timeoutMs : 1500;
            boolean connected = false;
            if (cleanHost.isEmpty()) err = "Chưa nhập địa chỉ IP máy in";
            else {
                Socket sock = null;
                try { sock = new Socket(); sock.connect(new InetSocketAddress(cleanHost, effPort), effTimeout); connected = true; }
                catch (Exception ex) { err = ex.getMessage() != null ? ex.getMessage() : ex.toString(); }
                finally { closeQuietly(sock); }
            }
            try { res.put("ok", true); res.put("connected", connected); res.put("tcpError", err); res.put("localLanIps", toJsonArray(discoverLanIpv4s())); } catch (Exception ignored) {}
            return res.toString();
        }
        @JavascriptInterface
        public String scanSubnetPrinters(final int port, int timeoutMs) {
            JSONObject res = new JSONObject();
            final int effPort = (port > 0 && port <= 65535) ? port : 9100, effTimeout = timeoutMs > 0 ? timeoutMs : 350;
            List<String> ips = discoverLanIpv4s(), found = new ArrayList<String>();
            String selfIp = ips.size() > 0 ? ips.get(0) : "", subnet = "";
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
                            @Override public String call() {
                                Socket s = null;
                                try { s = new Socket(); s.connect(new InetSocketAddress(targetIp, effPort), effTimeout); return targetIp; }
                                catch (Exception ignored) { return null; }
                                finally { closeQuietly(s); }
                            }
                        }));
                    }
                    pool.shutdown();
                    for (int i = 0; i < futures.size(); i++) { try { String hit = futures.get(i).get(); if (hit != null) found.add(hit); } catch (Exception ignored) {} }
                    Collections.sort(found, new Comparator<String>() {
                        @Override public int compare(String a, String b) {
                            try { return Integer.parseInt(a.split("\\.")[3]) - Integer.parseInt(b.split("\\.")[3]); } catch (Exception e) { return a.compareTo(b); }
                        }
                    });
                }
            }
            try {
                res.put("ok", true); res.put("subnet", subnet); res.put("port", effPort);
                JSONArray printersArr = new JSONArray();
                for (int i = 0; i < found.size(); i++) { JSONObject item = new JSONObject(); item.put("ip", found.get(i)); item.put("port", effPort); printersArr.put(item); }
                res.put("printers", printersArr); res.put("localLanIps", toJsonArray(ips));
            } catch (Exception ignored) {}
            return res.toString();
        }
        @JavascriptInterface
        public String sendRawTcpBase64(String host, int port, String base64Payload, int timeoutMs) {
            String cleanHost = host != null ? host.trim() : "";
            if (cleanHost.isEmpty()) return jsonError("Chưa nhập IP máy in", null);
            int effPort = (port > 0 && port <= 65535) ? port : 9100, effTimeout = timeoutMs > 0 ? timeoutMs : 3500;
            Socket sock = null;
            try {
                byte[] data = Base64.decode(base64Payload, Base64.DEFAULT);
                sock = new Socket(); sock.connect(new InetSocketAddress(cleanHost, effPort), effTimeout); sock.setSoTimeout(effTimeout);
                OutputStream os = sock.getOutputStream(); os.write(data); os.flush();
                JSONObject res = new JSONObject();
                res.put("ok", true); res.put("bytesWritten", data.length);
                return res.toString();
            } catch (Exception ex) { return jsonError(ex.getMessage() != null ? ex.getMessage() : ex.toString(), null); }
            finally { closeQuietly(sock); }
        }
    }
}
