package com.chadianwangle.app;

import android.content.Context;
import android.content.SharedPreferences;
import android.util.Base64;
import android.webkit.CookieManager;
import android.webkit.JavascriptInterface;

import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.Charset;
import java.nio.charset.StandardCharsets;
import java.util.Iterator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import javax.crypto.Cipher;
import javax.crypto.spec.IvParameterSpec;
import javax.crypto.spec.SecretKeySpec;

public class NativeBridge {
    private static final String CX_AES_KEY = "u2oh6Vu^HWe4_AES";
    private static final long CX_REQ_GAP_MS = 450L;
    private static final Object FETCH_RATE_LOCK = new Object();
    private static long lastFetchHopAt = 0L;

    private final MainActivity activity;
    private final SharedPreferences prefs;
    private final ExecutorService executor = Executors.newFixedThreadPool(3);

    public NativeBridge(MainActivity activity) {
        this.activity = activity;
        this.prefs = activity.getSharedPreferences(ReminderScheduler.PREFS_NAME, Context.MODE_PRIVATE);
    }

    @JavascriptInterface
    public String loadState() {
        return prefs.getString(ReminderScheduler.KEY_STATE, "");
    }

    @JavascriptInterface
    public void saveState(String json) {
        final String safe = json != null ? json : "";
        prefs.edit().putString(ReminderScheduler.KEY_STATE, safe).apply();
        executor.execute(() -> ReminderScheduler.rescheduleFromJson(activity.getApplicationContext(), safe));
    }

    @JavascriptInterface
    public void rescheduleReminders() {
        executor.execute(() -> ReminderScheduler.rescheduleFromPrefs(activity.getApplicationContext()));
    }

    @JavascriptInterface
    public void configureAutoSync(boolean enabled, int intervalMinutes) {
        AutoSyncJobService.configure(activity.getApplicationContext(), enabled, intervalMinutes);
    }

    @JavascriptInterface
    public String getLastBgSyncAt() {
        return prefs.getString("last_bg_sync_at", "");
    }

    @JavascriptInterface
    public void hapticTick() {
        activity.performHapticLevel(0);
    }

    @JavascriptInterface
    public void hapticConfirm() {
        activity.performHapticLevel(1);
    }

    @JavascriptInterface
    public void hapticHeavy() {
        activity.performHapticLevel(2);
    }

    @JavascriptInterface
    public void hapticSuccess() {
        activity.performHapticLevel(3);
    }

    @JavascriptInterface
    public void hapticSoft() {
        activity.performHapticLevel(4);
    }

    @JavascriptInterface
    public void setSystemBarTheme(boolean isDark) {
        activity.applySystemBarAppearance(isDark);
    }

    @JavascriptInterface
    public boolean hasChaoxingSession() {
        return ChaoxingCookieJar.getInstance(activity).hasAuthCookies();
    }

    @JavascriptInterface
    public void clearChaoxingSession() {
        activity.runOnUiThread(() -> {
            ChaoxingCookieJar.getInstance(activity).clear();
            try {
                CookieManager cm = CookieManager.getInstance();
                cm.removeAllCookies(null);
                cm.flush();
            } catch (Exception ignored) {
            }
        });
    }

    @JavascriptInterface
    public void webViewFetchAsync(final String reqId, final String urlStr, final String method,
                                  final String headersJson, final String body) {
        activity.runWebViewFetch(reqId, urlStr, method, headersJson, body,
                () -> nativeFetchAsync(reqId, urlStr, method, headersJson, body, false));
    }

    @JavascriptInterface
    public void flushCookies() {
        try {
            CookieManager.getInstance().flush();
        } catch (Exception ignored) {
        }
    }

    @JavascriptInterface
    public void syncJarToWebView() {
        try {
            ChaoxingCookieJar.getInstance(activity).pushToWebView(CookieManager.getInstance());
        } catch (Exception ignored) {
        }
    }

    @JavascriptInterface
    public void openChaoxingOverlay(String url, String title, String mode) {
        activity.openChaoxingOverlay(url, title, mode);
    }

    @JavascriptInterface
    public void finishChaoxingOverlayConfirm(boolean ok, String message) {
        activity.finishChaoxingOverlayConfirm(ok, message);
    }

    @JavascriptInterface
    public void openChaoxingLogin(String url, String title, boolean taskMode) {
        activity.openChaoxingOverlay(url, title, taskMode ? "task" : "login");
    }

    @JavascriptInterface
    public void addCalendarEvent(String title, String description, long startMs, long endMs) {
        activity.openCalendarInsert(title, description, startMs, endMs);
    }

    @JavascriptInterface
    public void exportBackup(String json) {
        activity.startExportBackup(json);
    }

    @JavascriptInterface
    public void importBackup() {
        activity.startImportBackup();
    }

    @JavascriptInterface
    public void openExternalUrl(String url) {
        activity.openExternalUrl(url);
    }

    @JavascriptInterface
    public void showNotification(String title, String body) {
        activity.requestNotifPermissionOrNotify(title, body);
    }

    @JavascriptInterface
    public boolean hasNotificationPermission() {
        return activity.hasNotificationPermission();
    }

    @JavascriptInterface
    public void exitApp() {
        activity.runOnUiThread(activity::finishAffinity);
    }

    @JavascriptInterface
    public String encryptChaoxingField(String plain) {
        try {
            byte[] keyBytes = CX_AES_KEY.getBytes(StandardCharsets.UTF_8);
            SecretKeySpec keySpec = new SecretKeySpec(keyBytes, "AES");
            IvParameterSpec ivSpec = new IvParameterSpec(keyBytes);
            Cipher cipher = Cipher.getInstance("AES/CBC/PKCS5Padding");
            cipher.init(Cipher.ENCRYPT_MODE, keySpec, ivSpec);
            byte[] encrypted = cipher.doFinal((plain != null ? plain : "").getBytes(StandardCharsets.UTF_8));
            return Base64.encodeToString(encrypted, Base64.NO_WRAP);
        } catch (Exception e) {
            return "";
        }
    }

    private boolean isTrustedChaoxingHost(String host) {
        if (host == null) return false;
        String h = host.toLowerCase();
        return h.equals("chaoxing.com") || h.endsWith(".chaoxing.com")
                || h.equals("xuexitong.com") || h.endsWith(".xuexitong.com");
    }

    private void paceHop() {
        long waitMs;
        synchronized (FETCH_RATE_LOCK) {
            long now = System.currentTimeMillis();
            long elapsed = now - lastFetchHopAt;
            if (lastFetchHopAt > 0L && elapsed < CX_REQ_GAP_MS) {
                waitMs = CX_REQ_GAP_MS - elapsed;
                lastFetchHopAt = now + waitMs;
            } else {
                waitMs = 0L;
                lastFetchHopAt = now;
            }
        }
        if (waitMs > 0L) {
            try {
                Thread.sleep(waitMs);
            } catch (InterruptedException ignored) {
                Thread.currentThread().interrupt();
            }
        }
    }

    @JavascriptInterface
    public void nativeFetchAsync(final String reqId, final String urlStr, final String method,
                                 final String headersJson, final String body, final boolean binary) {
        executor.execute(() -> {
            JSONObject out = new JSONObject();
            try {
                String currentUrl = urlStr != null && urlStr.startsWith("http://")
                        ? "https://" + urlStr.substring(7)
                        : (urlStr != null ? urlStr : "");
                String currentMethod = (method != null && !method.isEmpty()) ? method.toUpperCase() : "GET";
                String currentBody = body != null ? body : "";
                String currentReferer = "";
                String acceptHeader = "*/*";
                String customContentType = "";
                boolean ajaxHeader = false;

                JSONObject extraHeaders = null;
                if (headersJson != null && !headersJson.isEmpty()) {
                    extraHeaders = new JSONObject(headersJson);
                    Iterator<String> keys = extraHeaders.keys();
                    while (keys.hasNext()) {
                        String k = keys.next();
                        String v = extraHeaders.optString(k, "");
                        if (v.isEmpty()) continue;
                        if ("Referer".equalsIgnoreCase(k)) {
                            currentReferer = v;
                        } else if ("Accept".equalsIgnoreCase(k)) {
                            acceptHeader = v;
                        } else if ("Content-Type".equalsIgnoreCase(k)) {
                            customContentType = v;
                        } else if ("X-Requested-With".equalsIgnoreCase(k)) {
                            ajaxHeader = "XMLHttpRequest".equalsIgnoreCase(v);
                        }
                    }
                }

                int statusCode = 0;
                String contentType = "";
                byte[] responseBytes = new byte[0];
                boolean completed = false;

                ChaoxingCookieJar cookieJar = ChaoxingCookieJar.getInstance(activity);

                for (int hop = 0; hop <= 7; hop++) {
                    URL url = new URL(currentUrl);
                    if (!"https".equalsIgnoreCase(url.getProtocol()) || !isTrustedChaoxingHost(url.getHost())) {
                        throw new SecurityException("安全限制：仅允许访问学习通官方 HTTPS 域名");
                    }
                    // Align with HarmonyOS ChaoxingService.requestWithMeta: enforce CX_REQ_GAP_MS on every hop
                    paceHop();

                    HttpURLConnection conn = (HttpURLConnection) url.openConnection();
                    conn.setInstanceFollowRedirects(false);
                    conn.setConnectTimeout(15000);
                    conn.setReadTimeout(20000);
                    conn.setUseCaches(false);
                    conn.setRequestMethod(currentMethod);
                    conn.setRequestProperty("User-Agent", MainActivity.CHAOXING_UA);
                    conn.setRequestProperty("Accept", acceptHeader);
                    conn.setRequestProperty("Accept-Language", "zh-CN,zh;q=0.9,en;q=0.8");

                    String cookies = cookieJar.cookieHeader(currentUrl);
                    if (cookies != null && !cookies.isEmpty()) {
                        conn.setRequestProperty("Cookie", cookies);
                    }
                    if (!currentReferer.isEmpty()) {
                        conn.setRequestProperty("Referer", currentReferer);
                    }
                    // Align with HarmonyOS: X-Requested-With only when caller requested AJAX or current hop is POST
                    if (ajaxHeader || "POST".equalsIgnoreCase(currentMethod)) {
                        conn.setRequestProperty("X-Requested-With", "XMLHttpRequest");
                    }
                    // Pass through any non-managed extra headers cleanly
                    if (extraHeaders != null) {
                        Iterator<String> keys = extraHeaders.keys();
                        while (keys.hasNext()) {
                            String k = keys.next();
                            String v = extraHeaders.optString(k, "");
                            if (v.isEmpty()) continue;
                            if ("Referer".equalsIgnoreCase(k) || "Accept".equalsIgnoreCase(k)
                                    || "Content-Type".equalsIgnoreCase(k) || "X-Requested-With".equalsIgnoreCase(k)
                                    || "User-Agent".equalsIgnoreCase(k) || "Cookie".equalsIgnoreCase(k)) {
                                continue;
                            }
                            conn.setRequestProperty(k, v);
                        }
                    }
                    // Align with HarmonyOS: Content-Type & body ONLY on POST hops (never leaked onto redirected GET)
                    if ("POST".equalsIgnoreCase(currentMethod)) {
                        conn.setRequestProperty("Content-Type",
                                !customContentType.isEmpty() ? customContentType : "application/x-www-form-urlencoded; charset=UTF-8");
                        if (!currentBody.isEmpty()) {
                            conn.setDoOutput(true);
                            try (OutputStream os = conn.getOutputStream()) {
                                os.write(currentBody.getBytes(StandardCharsets.UTF_8));
                            }
                        }
                    }

                    statusCode = conn.getResponseCode();
                    String ct = conn.getHeaderField("Content-Type");
                    contentType = ct != null ? ct : "";

                    Map<String, List<String>> respHeaders = conn.getHeaderFields();
                    if (respHeaders != null) {
                        cookieJar.captureCookies(currentUrl, respHeaders);
                    }

                    if (statusCode == 301 || statusCode == 302 || statusCode == 303 || statusCode == 307 || statusCode == 308) {
                        String loc = conn.getHeaderField("Location");
                        conn.disconnect();
                        if (loc == null || loc.trim().isEmpty()) {
                            throw new IllegalStateException("学习通请求被重定向（HTTP " + statusCode + "），未能跟随到有效地址。");
                        }
                        URL next = new URL(url, loc.trim());
                        String nextStr = next.toString();
                        if (nextStr.startsWith("http://") && isTrustedChaoxingHost(next.getHost())) {
                            nextStr = "https://" + nextStr.substring(7);
                        }
                        URL nextVerified = new URL(nextStr);
                        if (!"https".equalsIgnoreCase(nextVerified.getProtocol())
                                || !isTrustedChaoxingHost(nextVerified.getHost())) {
                            throw new SecurityException("安全限制：重定向到非学习通域名，已阻止");
                        }
                        if (nextStr.equals(currentUrl)) {
                            throw new IllegalStateException("学习通请求被重定向（HTTP " + statusCode + "），未能跟随到有效地址。");
                        }
                        // Align with HarmonyOS ChaoxingService.requestWithMeta: chain Referer to previous hop
                        currentReferer = currentUrl;
                        currentUrl = nextStr;
                        currentMethod = "GET";
                        currentBody = "";
                        continue;
                    }

                    InputStream is = statusCode >= 400 ? conn.getErrorStream() : conn.getInputStream();
                    if (is != null) {
                        ByteArrayOutputStream baos = new ByteArrayOutputStream();
                        byte[] buf = new byte[8192];
                        int n;
                        while ((n = is.read(buf)) != -1) baos.write(buf, 0, n);
                        is.close();
                        responseBytes = baos.toByteArray();
                    }
                    conn.disconnect();
                    completed = true;
                    break;
                }

                if (!completed) {
                    throw new IllegalStateException("学习通请求重定向次数过多，已停止。");
                }

                out.put("ok", true);
                out.put("status", statusCode);
                out.put("finalUrl", currentUrl);
                out.put("contentType", contentType);
                if (binary) {
                    out.put("bodyBase64", Base64.encodeToString(responseBytes, Base64.NO_WRAP));
                    out.put("byteLength", responseBytes.length);
                } else {
                    out.put("body", new String(responseBytes, resolveCharset(contentType)));
                }
            } catch (Exception e) {
                try {
                    out.put("ok", false);
                    out.put("status", 0);
                    out.put("error", e.getMessage() != null ? e.getMessage() : "连不上学习通：网络未连通或校园网尚未认证。");
                } catch (Exception ignored) {
                }
            }
            final String payload = JSONObject.quote(out.toString());
            activity.evalJs("window.__onNativeFetchResult && window.__onNativeFetchResult("
                    + JSONObject.quote(reqId) + ", " + payload + ");");
        });
    }

    private static Charset resolveCharset(String contentType) {
        if (contentType != null && !contentType.isEmpty()) {
            String lower = contentType.toLowerCase(Locale.US);
            int idx = lower.indexOf("charset=");
            if (idx >= 0) {
                String cs = contentType.substring(idx + 8).trim();
                int semi = cs.indexOf(';');
                if (semi >= 0) cs = cs.substring(0, semi).trim();
                cs = cs.replace("\"", "").replace("'", "").trim();
                if (!cs.isEmpty()) {
                    try {
                        return Charset.forName(cs);
                    } catch (Exception ignored) {
                    }
                }
            }
        }
        return StandardCharsets.UTF_8;
    }

    public void shutdown() {
        executor.shutdownNow();
    }
}
