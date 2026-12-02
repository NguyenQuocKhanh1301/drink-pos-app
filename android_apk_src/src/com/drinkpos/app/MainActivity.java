package com.drinkpos.app;

import android.app.Activity;
import android.os.Build;
import android.os.Bundle;
import android.util.Base64;
import android.view.Window;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.OutputStream;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.NetworkInterface;
import java.net.Socket;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.Enumeration;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

public class MainActivity extends Activity {
    private WebView webView;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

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

        webView.addJavascriptInterface(new AndroidPosBridge(), "AndroidPosNative");
        webView.setWebViewClient(new WebViewClient());
        webView.setWebChromeClient(new WebChromeClient());
        setContentView(webView);

        webView.loadUrl("file:///android_asset/index.html");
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
