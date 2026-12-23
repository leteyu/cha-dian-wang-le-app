package com.chadianwangle.app;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;
import android.webkit.CookieManager;

import org.json.JSONArray;
import org.json.JSONObject;

import java.text.ParseException;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.Date;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.TimeZone;

/**
 * 1:1 port of HarmonyOS ChaoxingService.ets structured cookie jar + Index.ets WebView seed/collect lifecycle.
 *
 * Why this exists:
 * - Native HTTP requests (NativeBridge & AutoSyncJobService) read/write ONLY this structured cookie jar,
 *   never mixing dirty WebView cookies or sending duplicate host+domain cookies.
 * - Opening the official security verification WebView clears CookieManager first (waiting for async completion),
 *   then seeds clean structured cookies (host-scoped JSESSIONID/route per host, shared auth on parent domain).
 * - Completing verification collects fresh cookies from WebView back into this jar, merges without clobbering
 *   unrelated subdomains, persists to SharedPreferences, and clears WebView cookies.
 */
public class ChaoxingCookieJar {
    private static final String PREFS_KEY_COOKIES = "cx_cookie_jar_v1";
    private static final String[] STANDARD_PROBES = new String[]{
            "https://mooc1.chaoxing.com/",
            "https://mooc2-ans.chaoxing.com/",
            "https://mooc1-api.chaoxing.com/",
            "https://notice.chaoxing.com/pc/notice/index",
            "https://mobilelearn.chaoxing.com/",
            "https://i.chaoxing.com/base",
            "https://passport2.chaoxing.com/mlogin",
            "https://chaoxing.com/",
            "https://mooc1.xuexitong.com/",
            "https://mooc2-ans.xuexitong.com/",
            "https://mooc1-api.xuexitong.com/",
            "https://notice.xuexitong.com/pc/notice/index",
            "https://mobilelearn.xuexitong.com/",
            "https://i.xuexitong.com/base",
            "https://passport2.xuexitong.com/mlogin",
            "https://xuexitong.com/"
    };

    private static final String[] EXPIRES_PATTERNS = new String[]{
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEE, dd-MMM-yyyy HH:mm:ss zzz",
            "EEE, dd-MMM-yy HH:mm:ss zzz",
            "EEE MMM dd HH:mm:ss yyyy"
    };

    public static final class CookieRecord {
        public final String name;
        public final String value;
        public final String domain; // normalized lowercase without leading dot
        public final String path;
        public final boolean secure;
        public final boolean hostOnly;
        public final long expiresAt; // 0 = session cookie

        public CookieRecord(String name, String value, String domain, String path,
                            boolean secure, boolean hostOnly, long expiresAt) {
            this.name = name;
            this.value = value;
            this.domain = domain;
            this.path = (path != null && !path.isEmpty()) ? path : "/";
            this.secure = secure;
            this.hostOnly = hostOnly;
            this.expiresAt = expiresAt;
        }
    }

    private static volatile ChaoxingCookieJar instance;
    private final SharedPreferences prefs;
    private final List<CookieRecord> cookies = new ArrayList<>();
    private boolean legacyMigrationChecked = false;

    private ChaoxingCookieJar(Context appContext) {
        this.prefs = appContext.getSharedPreferences(ReminderScheduler.PREFS_NAME, Context.MODE_PRIVATE);
        loadFromPrefs();
    }

    public static ChaoxingCookieJar getInstance(Context context) {
        if (instance == null) {
            synchronized (ChaoxingCookieJar.class) {
                if (instance == null) {
                    instance = new ChaoxingCookieJar(context.getApplicationContext());
                }
            }
        }
        return instance;
    }

    public static boolean isTrustedHost(String host) {
        if (host == null) return false;
        String h = host.toLowerCase(Locale.US).replaceAll("^\\.+", "");
        return h.equals("chaoxing.com") || h.endsWith(".chaoxing.com")
                || h.equals("xuexitong.com") || h.endsWith(".xuexitong.com");
    }

    public static String parentDomainForHost(String host) {
        if (host == null) return "chaoxing.com";
        String h = host.toLowerCase(Locale.US).replaceAll("^\\.+", "");
        return (h.equals("xuexitong.com") || h.endsWith(".xuexitong.com")) ? "xuexitong.com" : "chaoxing.com";
    }

    /**
     * Host-specific routing / anti-spider / servlet session cookies must NEVER be smeared across
     * unrelated subdomains (e.g. passport2's JSESSIONID must never overwrite mooc1's JSESSIONID).
     */
    public static boolean isHostScopedCookie(String name) {
        if (name == null) return false;
        String n = name.trim().toLowerCase(Locale.US);
        return n.equals("jsessionid")
                || n.equals("route")
                || n.equals("k8s")
                || n.equals("serverid")
                || n.equals("session")
                || n.equals("acw_tc")
                || n.equals("acw_sc__v2")
                || n.equals("acw_sc__v3")
                || n.startsWith("jsessionid");
    }

    private static boolean domainMatches(String host, String domain, boolean hostOnly) {
        if (host == null || domain == null || host.isEmpty() || domain.isEmpty()) return false;
        String h = host.toLowerCase(Locale.US);
        String d = domain.toLowerCase(Locale.US).replaceAll("^\\.+", "");
        if (hostOnly) {
            return h.equals(d);
        }
        return h.equals(d) || h.endsWith("." + d);
    }

    private static boolean pathMatches(String reqPath, String cookiePath) {
        String rp = (reqPath == null || reqPath.isEmpty()) ? "/" : reqPath;
        String cp = (cookiePath == null || cookiePath.isEmpty()) ? "/" : cookiePath;
        if (rp.equals(cp)) return true;
        if (cp.endsWith("/")) return rp.startsWith(cp);
        return rp.startsWith(cp + "/");
    }

    private static String hostOfUrl(String url) {
        if (url == null || url.isEmpty()) return "";
        try {
            Uri u = Uri.parse(url);
            String h = u.getHost();
            return h != null ? h.toLowerCase(Locale.US) : "";
        } catch (Exception e) {
            return "";
        }
    }

    private static String pathOfUrl(String url) {
        if (url == null || url.isEmpty()) return "/";
        try {
            Uri u = Uri.parse(url);
            String p = u.getPath();
            return (p != null && !p.isEmpty()) ? p : "/";
        } catch (Exception e) {
            return "/";
        }
    }

    private synchronized void ensureLegacyMigration() {
        if (legacyMigrationChecked) return;
        legacyMigrationChecked = true;
        if (!cookies.isEmpty()) return;
        try {
            CookieManager cm = CookieManager.getInstance();
            collectFromWebViewAndMerge(cm, "", "");
        } catch (Exception ignored) {
        }
    }

    public synchronized boolean hasAuthCookies() {
        ensureLegacyMigration();
        pruneExpiredLocked();
        for (CookieRecord c : cookies) {
            if ("UID".equals(c.name) || "_uid".equals(c.name) || "uf".equals(c.name) || "vc3".equals(c.name)) {
                if (c.value != null && !c.value.isEmpty()) {
                    return true;
                }
            }
        }
        return false;
    }

    /**
     * Exact port of HarmonyOS ChaoxingService.cookieHeader(url):
     * filters by domain, path, secure, expiry, and deduplicates by cookie name (most-specific wins)
     * so Chaoxing servers NEVER receive duplicate Cookie pairs.
     */
    public synchronized String cookieHeader(String url) {
        ensureLegacyMigration();
        pruneExpiredLocked();
        String host = hostOfUrl(url);
        if (!isTrustedHost(host)) return "";
        String path = pathOfUrl(url);
        boolean isHttps = url != null && url.toLowerCase(Locale.US).startsWith("https://");

        List<CookieRecord> matched = new ArrayList<>();
        for (CookieRecord c : cookies) {
            if (domainMatches(host, c.domain, c.hostOnly)
                    && pathMatches(path, c.path)
                    && (!c.secure || isHttps)) {
                matched.add(c);
            }
        }
        if (matched.isEmpty()) return "";

        // Most specific first: hostOnly > longer domain > longer path
        Collections.sort(matched, new Comparator<CookieRecord>() {
            @Override
            public int compare(CookieRecord a, CookieRecord b) {
                if (a.hostOnly != b.hostOnly) return a.hostOnly ? -1 : 1;
                int dCmp = Integer.compare(b.domain.length(), a.domain.length());
                if (dCmp != 0) return dCmp;
                return Integer.compare(b.path.length(), a.path.length());
            }
        });

        LinkedHashMap<String, String> dedup = new LinkedHashMap<>();
        for (CookieRecord c : matched) {
            if (!dedup.containsKey(c.name)) {
                dedup.put(c.name, c.value);
            }
        }

        StringBuilder sb = new StringBuilder();
        for (Map.Entry<String, String> e : dedup.entrySet()) {
            if (sb.length() > 0) sb.append("; ");
            sb.append(e.getKey()).append('=').append(e.getValue());
        }
        return sb.toString();
    }

    /**
     * Exact port of HarmonyOS ChaoxingService.captureCookies(url, responseHeaders).
     */
    public synchronized void captureCookies(String url, Map<String, List<String>> responseHeaders) {
        if (responseHeaders == null || responseHeaders.isEmpty()) return;
        String host = hostOfUrl(url);
        if (!isTrustedHost(host)) return;

        boolean changed = false;
        long now = System.currentTimeMillis();
        for (Map.Entry<String, List<String>> entry : responseHeaders.entrySet()) {
            if (entry.getKey() == null || !"Set-Cookie".equalsIgnoreCase(entry.getKey()) || entry.getValue() == null) {
                continue;
            }
            for (String rawHeader : entry.getValue()) {
                if (rawHeader == null || rawHeader.trim().isEmpty()) continue;
                if (parseAndUpsertSetCookieLocked(host, rawHeader, now)) {
                    changed = true;
                }
            }
        }
        if (changed) {
            pruneExpiredLocked();
            saveToPrefsLocked();
        }
    }

    private boolean parseAndUpsertSetCookieLocked(String requestHost, String rawHeader, long now) {
        String[] parts = rawHeader.split(";");
        if (parts.length == 0) return false;
        String first = parts[0].trim();
        int eq = first.indexOf('=');
        if (eq <= 0) return false;
        String name = first.substring(0, eq).trim();
        String value = first.substring(eq + 1).trim();
        if (name.isEmpty()) return false;

        String domain = requestHost;
        boolean hostOnly = true;
        String path = "/";
        boolean secure = false;
        long expiresAt = 0L;

        for (int i = 1; i < parts.length; i++) {
            String attr = parts[i].trim();
            if (attr.isEmpty()) continue;
            int aeq = attr.indexOf('=');
            String k = (aeq > 0 ? attr.substring(0, aeq) : attr).trim().toLowerCase(Locale.US);
            String v = (aeq > 0 ? attr.substring(aeq + 1) : "").trim();
            if ("domain".equals(k) && !v.isEmpty()) {
                String cleanDom = v.toLowerCase(Locale.US).replaceAll("^\\.+", "");
                if (!cleanDom.isEmpty()) {
                    domain = cleanDom;
                    hostOnly = false;
                }
            } else if ("path".equals(k) && !v.isEmpty()) {
                path = v;
            } else if ("secure".equals(k)) {
                secure = true;
            } else if ("max-age".equals(k) && !v.isEmpty()) {
                try {
                    long sec = Long.parseLong(v);
                    expiresAt = sec <= 0 ? (now - 1000L) : (now + sec * 1000L);
                } catch (NumberFormatException ignored) {
                }
            } else if ("expires".equals(k) && !v.isEmpty() && expiresAt == 0L) {
                long parsed = parseHttpDate(v);
                if (parsed > 0L) {
                    expiresAt = parsed;
                }
            }
        }

        if (!isTrustedHost(domain) || !domainMatches(requestHost, domain, false)) {
            return false;
        }

        boolean expired = (expiresAt > 0L && expiresAt <= now) || value.isEmpty();
        boolean replaced = false;
        for (int i = cookies.size() - 1; i >= 0; i--) {
            CookieRecord old = cookies.get(i);
            if (old.name.equals(name) && old.domain.equals(domain) && old.path.equals(path)) {
                if (expired) {
                    cookies.remove(i);
                } else {
                    cookies.set(i, new CookieRecord(name, value, domain, path, secure, hostOnly, expiresAt));
                }
                replaced = true;
                break;
            }
        }
        if (!replaced && !expired) {
            cookies.add(new CookieRecord(name, value, domain, path, secure, hostOnly, expiresAt));
        }
        return true;
    }

    /**
     * Exact port of HarmonyOS Index.ets openSecurityVerifyPage() + seedWebViewCookies():
     * 1) Clears WebView CookieManager completely and WAITS for Android's async callback.
     * 2) Injects structured session cookies cleanly:
     *    - Host-scoped cookies (JSESSIONID/route/acw_tc/...) onto their exact host ONLY.
     *    - Shared Chaoxing/Xuexitong auth cookies onto parent domain (.chaoxing.com / .xuexitong.com)
     *      so every subdomain receives them with ZERO duplicate host+domain pairs.
     * 3) Flushes CookieManager and invokes onReady on the UI thread.
     */
    public void seedIntoWebView(final CookieManager cm, final Runnable onReady) {
        final List<CookieRecord> snap;
        synchronized (this) {
            ensureLegacyMigration();
            pruneExpiredLocked();
            snap = new ArrayList<>(cookies);
        }
        cm.setAcceptCookie(true);
        cm.removeAllCookies(ignored -> {
            // Track parent-level shared cookies so we write each shared cookie cleanly once per parent domain
            for (CookieRecord c : snap) {
                if (c.name.isEmpty() || c.value.isEmpty() || !isTrustedHost(c.domain)) continue;
                String parent = parentDomainForHost(c.domain);
                boolean keepHostScoped = isHostScopedCookie(c.name) || (c.hostOnly && !c.domain.equals(parent));
                if (keepHostScoped) {
                    String target = "https://" + c.domain + "/";
                    String header = c.name + "=" + c.value + "; Path=" + c.path + (c.secure ? "; Secure" : "");
                    cm.setCookie(target, header);
                } else {
                    String target = "https://" + parent + "/";
                    String header = c.name + "=" + c.value + "; Domain=." + parent + "; Path=/" + (c.secure ? "; Secure" : "");
                    cm.setCookie(target, header);
                }
            }
            cm.flush();
            if (onReady != null) {
                onReady.run();
            }
        });
    }

    /**
     * Non-destructive cookie sync into WebView CookieManager (NEVER wipes existing WAF cookies like acw_tc / acw_sc__v2).
     * Ensures QR / Password / SMS logins or cold restarts have valid auth cookies in Chromium WebView.
     */
    public synchronized void pushToWebView(CookieManager cm) {
        if (cm == null) return;
        ensureLegacyMigration();
        pruneExpiredLocked();
        if (cookies.isEmpty()) return;
        cm.setAcceptCookie(true);
        for (CookieRecord c : cookies) {
            if (c.name.isEmpty() || c.value.isEmpty() || !isTrustedHost(c.domain)) continue;
            String parent = parentDomainForHost(c.domain);
            boolean keepHostScoped = isHostScopedCookie(c.name) || (c.hostOnly && !c.domain.equals(parent));
            if (keepHostScoped) {
                String target = "https://" + c.domain + "/";
                String header = c.name + "=" + c.value + "; Path=" + c.path + (c.secure ? "; Secure" : "");
                cm.setCookie(target, header);
            } else {
                String target = "https://" + parent + "/";
                String header = c.name + "=" + c.value + "; Domain=." + parent + "; Path=/" + (c.secure ? "; Secure" : "");
                cm.setCookie(target, header);
            }
        }
        cm.flush();
    }

    public synchronized void syncMissingToWebView(CookieManager cm) {
        if (cm == null || !hasAuthCookies()) return;
        String[] checkUrls = new String[]{"https://i.chaoxing.com/base", "https://i.xuexitong.com/base"};
        for (String u : checkUrls) {
            String raw = cm.getCookie(u);
            if (raw != null && (raw.contains("UID=") || raw.contains("_uid=") || raw.contains("vc3=") || raw.contains("uf="))) {
                return;
            }
        }
        pushToWebView(cm);
    }

    /**
     * Exact port of HarmonyOS Index.ets collectWebCookies() + ChaoxingService.adoptBrowserCookies():
     * Reads all Chaoxing/Xuexitong cookies from WebView CookieManager (including the exact verified URL),
     * preserves host-scoped cookies on their exact host and shared auth/clearance cookies on parent domain,
     * merges into the structured jar (never clobbering unrelated cookies), and persists to SharedPreferences.
     */
    public synchronized boolean collectFromWebViewAndMerge(CookieManager cm, String currentUrl, String initialUrl) {
        if (cm == null) return false;
        try {
            cm.flush();
        } catch (Exception ignored) {
        }

        Set<String> probeUrls = new LinkedHashSet<>();
        if (currentUrl != null && isTrustedHost(hostOfUrl(currentUrl))) {
            probeUrls.add(currentUrl);
            probeUrls.add("https://" + hostOfUrl(currentUrl) + "/");
        }
        if (initialUrl != null && isTrustedHost(hostOfUrl(initialUrl))) {
            probeUrls.add(initialUrl);
            probeUrls.add("https://" + hostOfUrl(initialUrl) + "/");
        }
        Collections.addAll(probeUrls, STANDARD_PROBES);

        List<CookieRecord> collected = new ArrayList<>();
        Set<String> seenKeys = new LinkedHashSet<>();

        for (String probe : probeUrls) {
            String host = hostOfUrl(probe);
            if (!isTrustedHost(host)) continue;
            String raw;
            try {
                raw = cm.getCookie(probe);
            } catch (Exception e) {
                continue;
            }
            if (raw == null || raw.trim().isEmpty()) continue;

            String parent = parentDomainForHost(host);
            for (String pair : raw.split(";")) {
                String trimmed = pair.trim();
                int eq = trimmed.indexOf('=');
                if (eq <= 0) continue;
                String name = trimmed.substring(0, eq).trim();
                String value = trimmed.substring(eq + 1).trim();
                if (name.isEmpty() || value.isEmpty()) continue;

                boolean hostScoped = isHostScopedCookie(name) && !host.equals(parent);
                String domain = hostScoped ? host : parent;
                String key = name + "|" + domain + "|/";
                if (seenKeys.contains(key)) continue;
                seenKeys.add(key);
                collected.add(new CookieRecord(name, value, domain, "/", false, hostScoped, 0L));
            }
        }

        if (collected.isEmpty()) {
            return false;
        }

        // Merge: preserve existing non-conflicting cookies, overwrite updated ones (HarmonyOS ChaoxingService.ets:315-333)
        for (CookieRecord item : collected) {
            boolean replaced = false;
            for (int i = 0; i < cookies.size(); i++) {
                CookieRecord old = cookies.get(i);
                if (old.name.equals(item.name) && old.domain.equals(item.domain) && old.path.equals(item.path)) {
                    cookies.set(i, item);
                    replaced = true;
                    break;
                }
            }
            if (!replaced) {
                cookies.add(item);
            }
        }
        pruneExpiredLocked();
        saveToPrefsLocked();
        return true;
    }

    public synchronized void clear() {
        cookies.clear();
        legacyMigrationChecked = true;
        prefs.edit().remove(PREFS_KEY_COOKIES).apply();
        try {
            CookieManager cm = CookieManager.getInstance();
            cm.removeAllCookies(null);
            cm.flush();
        } catch (Exception ignored) {
        }
    }

    private void pruneExpiredLocked() {
        long now = System.currentTimeMillis();
        for (int i = cookies.size() - 1; i >= 0; i--) {
            CookieRecord c = cookies.get(i);
            if (c.expiresAt > 0L && c.expiresAt <= now) {
                cookies.remove(i);
            }
        }
    }

    private void loadFromPrefs() {
        cookies.clear();
        String raw = prefs.getString(PREFS_KEY_COOKIES, "");
        if (raw == null || raw.isEmpty()) return;
        long now = System.currentTimeMillis();
        try {
            JSONArray arr = new JSONArray(raw);
            for (int i = 0; i < arr.length(); i++) {
                JSONObject o = arr.optJSONObject(i);
                if (o == null) continue;
                String name = o.optString("n", "");
                String value = o.optString("v", "");
                String domain = o.optString("d", "");
                String path = o.optString("p", "/");
                boolean secure = o.optBoolean("s", false);
                boolean hostOnly = o.optBoolean("h", false);
                long exp = o.optLong("e", 0L);
                if (name.isEmpty() || value.isEmpty() || !isTrustedHost(domain)) continue;
                if (exp > 0L && exp <= now) continue;
                cookies.add(new CookieRecord(name, value, domain, path, secure, hostOnly, exp));
            }
        } catch (Exception ignored) {
        }
    }

    private void saveToPrefsLocked() {
        try {
            JSONArray arr = new JSONArray();
            for (CookieRecord c : cookies) {
                JSONObject o = new JSONObject();
                o.put("n", c.name);
                o.put("v", c.value);
                o.put("d", c.domain);
                o.put("p", c.path);
                o.put("s", c.secure);
                o.put("h", c.hostOnly);
                o.put("e", c.expiresAt);
                arr.put(o);
            }
            prefs.edit().putString(PREFS_KEY_COOKIES, arr.toString()).apply();
        } catch (Exception ignored) {
        }
    }

    private static long parseHttpDate(String raw) {
        String s = raw.trim();
        for (String pat : EXPIRES_PATTERNS) {
            try {
                SimpleDateFormat sdf = new SimpleDateFormat(pat, Locale.US);
                sdf.setTimeZone(TimeZone.getTimeZone("GMT"));
                Date d = sdf.parse(s);
                if (d != null) return d.getTime();
            } catch (ParseException ignored) {
            }
        }
        return 0L;
    }
}
