package com.chadianwangle.app;

import android.Manifest;
import android.annotation.SuppressLint;
import android.app.Activity;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.CalendarContract;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.webkit.CookieManager;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;
import android.widget.Toast;

import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.regex.Pattern;

public class MainActivity extends Activity {
    public static final String CHAOXING_UA =
            "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/125.0.0.0 Mobile Safari/537.36";
    private static final int REQ_EXPORT_BACKUP = 1001;
    private static final int REQ_IMPORT_BACKUP = 1002;
    private static final int REQ_POST_NOTIF = 1003;
    private static final String NOTIF_CHANNEL_ID = "chadian_reminders";
    private static final Pattern VERIFY_BLOCK_PATTERN = Pattern.compile(
            "请输入验证码|请输入图片中的验证码|人机验证|访问频率限制|请求过于频繁|操作异常|完成安全验证|请完成.{0,8}验证|滑动验证|拖动滑块|点击验证|行为验证"
    );
    private static final Pattern VERIFY_9010_PATTERN = Pattern.compile("9010");
    private static final Pattern VERIFY_WORD_PATTERN = Pattern.compile("验证码|验证|操作异常");
    private static final Pattern VERIFY_CONTENT_PATTERN = Pattern.compile(
            "课程|作业|章节|考试|消息|待办|首页|任务点|学习通|我的课程|收件箱|全部课程"
    );

    private FrameLayout rootLayout;
    private WebView appWebView;
    private NativeBridge nativeBridge;

    // Native Chaoxing official WebView overlay
    private LinearLayout cxOverlay;
    private LinearLayout cxHeader;
    private WebView cxWebView;
    private TextView cxBackBtn;
    private TextView cxTitleView;
    private TextView cxSubtitleView;
    private TextView cxRefreshBtn;
    private TextView cxActionBtn;
    private TextView cxBannerView;
    private ProgressBar cxProgressBar;
    private static final Pattern PASSPORT_LOGIN_URL_PATTERN = Pattern.compile(
            "^https?://passport\\d*\\.(?:chaoxing|xuexitong)\\.com/(?:m?login|login|enroll|v5/|views/error)",
            Pattern.CASE_INSENSITIVE
    );

    private String cxOverlayMode = "login"; // login | verify | task
    private String cxInitialUrl = "";
    private String cxCurrentUrl = "";
    private boolean cxOverlayOpen = false;
    private boolean cxOverlayAdopting = false;
    private boolean cxVerifyProbing = false;
    private boolean cxVerifySawChallenge = false;
    private int cxLastHttpStatus = 0;

    // Unified Single-WebView Same-Kernel Background Sync State (Option A)
    private boolean bgFetchActive = false;
    private String bgFetchReqId = "";
    private String bgFetchMode = ""; // GET | POST_PREP | POST_RUN
    private String bgFetchUrl = "";
    private String bgFetchHeadersJson = "";
    private String bgFetchBody = "";
    private int bgFetchStatus = 200;
    private Runnable bgFetchSettleRunnable = null;
    private final Runnable bgFetchTimeoutRunnable = new Runnable() {
        @Override
        public void run() {
            if (bgFetchActive) {
                completeBgFetch(false, 0, bgFetchUrl, "", "", "学习通页面响应超时，请稍后重试。");
            }
        }
    };
    private boolean currentDarkMode = false;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private final Runnable overlayConfirmTimeoutRunnable = new Runnable() {
        @Override
        public void run() {
            if (cxOverlayOpen && cxOverlayAdopting) {
                finishChaoxingOverlayConfirm(false, "确认会话超时，请稍候重试，或点右上角按钮再次确认。");
            }
        }
    };
    private final Runnable overlayWatchRunnable = new Runnable() {
        @Override
        public void run() {
            if (!cxOverlayOpen) {
                return;
            }
            if (!cxOverlayAdopting) {
                if ("verify".equals(cxOverlayMode)) {
                    probeChaoxingVerifyPage();
                } else if ("login".equals(cxOverlayMode)) {
                    checkWebLoginCompletion();
                }
            }
            mainHandler.postDelayed(this, 1600);
        }
    };
    private String pendingExportJson = "";
    private int lastTopInsetPx = 0;
    private int lastBottomInsetPx = 0;
    private int lastImeBottomPx = 0;
    private int lastPushedTopDp = -1;
    private int lastPushedBottomDp = -1;
    private int lastPushedImeDp = -1;

    @SuppressLint("SetJavaScriptEnabled")
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        Window window = getWindow();
        window.setStatusBarColor(Color.TRANSPARENT);
        window.setNavigationBarColor(Color.TRANSPARENT);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            WindowManager.LayoutParams lp = window.getAttributes();
            lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
            window.setAttributes(lp);
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.setDecorFitsSystemWindows(false);
        } else {
            window.getDecorView().setSystemUiVisibility(
                    View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                            | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                            | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
            );
        }

        ensureNotificationChannel();

        rootLayout = new FrameLayout(this);
        rootLayout.setBackgroundColor(Color.parseColor("#F4F6FA"));

        appWebView = new WebView(this);
        appWebView.setLayerType(View.LAYER_TYPE_HARDWARE, null);
        appWebView.setBackgroundColor(Color.TRANSPARENT);
        appWebView.setOverScrollMode(View.OVER_SCROLL_NEVER);
        appWebView.setVerticalScrollBarEnabled(false);
        appWebView.setHorizontalScrollBarEnabled(false);
        WebSettings settings = appWebView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setDatabaseEnabled(true);
        settings.setAllowFileAccess(true);
        settings.setAllowFileAccessFromFileURLs(true);
        settings.setAllowUniversalAccessFromFileURLs(true);
        settings.setMediaPlaybackRequiresUserGesture(false);
        settings.setSupportZoom(false);
        settings.setBuiltInZoomControls(false);
        settings.setTextZoom(100);

        nativeBridge = new NativeBridge(this);
        appWebView.addJavascriptInterface(nativeBridge, "AndroidBridge");
        appWebView.setWebChromeClient(new WebChromeClient());
        appWebView.setWebViewClient(new WebViewClient() {
            @Override
            public void onPageFinished(WebView view, String url) {
                super.onPageFinished(view, url);
                pushSafeAreaInsets();
            }
        });

        rootLayout.addView(appWebView, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
        ));

        buildChaoxingOverlay();
        setContentView(rootLayout);

        rootLayout.setOnApplyWindowInsetsListener((v, insets) -> {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                android.graphics.Insets sys = insets.getInsets(
                        WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout()
                );
                android.graphics.Insets ime = insets.getInsets(WindowInsets.Type.ime());
                lastTopInsetPx = sys.top;
                lastBottomInsetPx = sys.bottom;
                lastImeBottomPx = Math.max(0, ime.bottom - sys.bottom);
            } else {
                lastTopInsetPx = insets.getSystemWindowInsetTop();
                lastBottomInsetPx = insets.getSystemWindowInsetBottom();
                lastImeBottomPx = 0;
            }
            pushSafeAreaInsets();
            updateOverlayInsets();
            return insets;
        });

        applySystemBarAppearance(false);
        appWebView.loadUrl("file:///android_asset/www/index.html");
    }

    @Override
    public void onConfigurationChanged(Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
        if (rootLayout != null) {
            rootLayout.requestApplyInsets();
        }
        pushSafeAreaInsets();
    }

    private void updateOverlayInsets() {
        if (cxOverlay != null) {
            cxOverlay.setPadding(0, lastTopInsetPx, 0, lastBottomInsetPx + lastImeBottomPx);
        }
    }

    private void pushSafeAreaInsets() {
        float density = getResources().getDisplayMetrics().density;
        int topDp = Math.round(lastTopInsetPx / Math.max(1f, density));
        int bottomDp = Math.round(lastBottomInsetPx / Math.max(1f, density));
        int imeDp = Math.round(lastImeBottomPx / Math.max(1f, density));
        if (topDp == lastPushedTopDp && bottomDp == lastPushedBottomDp && imeDp == lastPushedImeDp) {
            return;
        }
        lastPushedTopDp = topDp;
        lastPushedBottomDp = bottomDp;
        lastPushedImeDp = imeDp;
        evalJs("document.documentElement.style.setProperty('--safe-top','" + topDp + "px');"
                + "document.documentElement.style.setProperty('--safe-bottom','" + bottomDp + "px');"
                + "document.documentElement.style.setProperty('--ime-bottom','" + imeDp + "px');"
                + "window.dispatchEvent(new Event('resize'));");
    }

    @SuppressLint("SetJavaScriptEnabled")
    private void buildChaoxingOverlay() {
        cxOverlay = new LinearLayout(this);
        cxOverlay.setOrientation(LinearLayout.VERTICAL);
        cxOverlay.setBackgroundColor(Color.parseColor("#F4F6FA"));
        cxOverlay.setVisibility(View.GONE);
        cxOverlay.setClickable(true);
        cxOverlay.setFocusable(true);

        float density = getResources().getDisplayMetrics().density;
        cxOverlay.setElevation(48f * density);
        int padH = Math.round(12 * density);
        int padV = Math.round(10 * density);

        cxHeader = new LinearLayout(this);
        cxHeader.setOrientation(LinearLayout.HORIZONTAL);
        cxHeader.setGravity(Gravity.CENTER_VERTICAL);
        cxHeader.setPadding(padH, padV, padH, padV);
        cxHeader.setBackgroundColor(Color.parseColor("#F4F6FA"));

        cxBackBtn = makePillButton("返回", Color.parseColor("#E6ECF5"), Color.parseColor("#111622"));
        cxBackBtn.setOnClickListener(v -> closeChaoxingOverlay(false));
        cxHeader.addView(cxBackBtn);

        LinearLayout titleBox = new LinearLayout(this);
        titleBox.setOrientation(LinearLayout.VERTICAL);
        titleBox.setGravity(Gravity.CENTER_HORIZONTAL);

        cxTitleView = new TextView(this);
        cxTitleView.setText("学习通官方登录");
        cxTitleView.setTextColor(Color.parseColor("#111622"));
        cxTitleView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15.5f);
        cxTitleView.setTypeface(null, android.graphics.Typeface.BOLD);
        cxTitleView.setGravity(Gravity.CENTER);
        cxTitleView.setSingleLine(true);
        titleBox.addView(cxTitleView);

        cxSubtitleView = new TextView(this);
        cxSubtitleView.setText("学习通官方页面");
        cxSubtitleView.setTextColor(Color.parseColor("#7B8498"));
        cxSubtitleView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f);
        cxSubtitleView.setGravity(Gravity.CENTER);
        cxSubtitleView.setSingleLine(true);
        titleBox.addView(cxSubtitleView);

        LinearLayout.LayoutParams titleLp = new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
        titleLp.leftMargin = Math.round(8 * density);
        titleLp.rightMargin = Math.round(8 * density);
        cxHeader.addView(titleBox, titleLp);

        cxRefreshBtn = makePillButton("刷新", Color.parseColor("#E6ECF5"), Color.parseColor("#111622"));
        LinearLayout.LayoutParams refLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT
        );
        refLp.rightMargin = Math.round(6 * density);
        cxRefreshBtn.setOnClickListener(v -> {
            if (cxWebView != null && !cxOverlayAdopting) {
                int prevStatus = cxLastHttpStatus;
                cxLastHttpStatus = 0;
                if ("verify".equals(cxOverlayMode)) {
                    setOverlayBanner("正在刷新学习通官方安全验证页面…", false);
                    String reloadTarget = (cxInitialUrl != null && !cxInitialUrl.isEmpty())
                            ? cxInitialUrl
                            : "https://mooc1.chaoxing.com/visit/courses";
                    // If a single-use challenge URL expired (404/405), fall back to official course entry on manual refresh
                    if ((prevStatus == 404 || prevStatus == 405) && !reloadTarget.contains("/visit/courses")) {
                        reloadTarget = reloadTarget.contains("xuexitong.com")
                                ? "https://mooc1.xuexitong.com/visit/courses"
                                : "https://mooc1.chaoxing.com/visit/courses";
                        cxInitialUrl = reloadTarget;
                    }
                    cxWebView.clearCache(true);
                    cxWebView.loadUrl(reloadTarget);
                } else {
                    cxWebView.reload();
                }
            }
        });
        cxHeader.addView(cxRefreshBtn, refLp);

        cxActionBtn = makePillButton("我已登录", Color.parseColor("#2563EB"), Color.WHITE);
        cxActionBtn.setOnClickListener(v -> handleOverlayActionTap());
        cxHeader.addView(cxActionBtn);

        cxOverlay.addView(cxHeader, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        ));

        cxProgressBar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        cxProgressBar.setMax(100);
        cxProgressBar.setProgressTintList(android.content.res.ColorStateList.valueOf(Color.parseColor("#2563EB")));
        cxOverlay.addView(cxProgressBar, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                Math.round(3 * density)
        ));

        cxWebView = new WebView(this);
        cxWebView.setBackgroundColor(Color.WHITE);
        cxWebView.setFocusable(true);
        cxWebView.setFocusableInTouchMode(true);
        WebSettings ws = cxWebView.getSettings();
        ws.setJavaScriptEnabled(true);
        ws.setDomStorageEnabled(true);
        ws.setDatabaseEnabled(true);
        ws.setJavaScriptCanOpenWindowsAutomatically(true);
        ws.setSupportMultipleWindows(false);
        ws.setAllowFileAccess(false);
        ws.setLoadsImagesAutomatically(true);
        ws.setBlockNetworkImage(false);
        ws.setBlockNetworkLoads(false);
        ws.setCacheMode(WebSettings.LOAD_DEFAULT);
        ws.setUserAgentString(CHAOXING_UA);
        ws.setMixedContentMode(WebSettings.MIXED_CONTENT_ALWAYS_ALLOW);
        ws.setUseWideViewPort(true);
        ws.setLoadWithOverviewMode(true);
        ws.setSupportZoom(true);
        ws.setBuiltInZoomControls(true);
        ws.setDisplayZoomControls(false);

        CookieManager cm = CookieManager.getInstance();
        cm.setAcceptCookie(true);
        cm.setAcceptThirdPartyCookies(cxWebView, true);
        cxWebView.addJavascriptInterface(new Object() {
            @android.webkit.JavascriptInterface
            public void onPostDone(final String reqId, final int status, final String finalUrl,
                                   final String contentType, final String bodyText) {
                mainHandler.post(() -> {
                    if (bgFetchActive && reqId != null && reqId.equals(bgFetchReqId)) {
                        completeBgFetch(true, status > 0 ? status : 200, finalUrl, contentType, bodyText, "");
                    }
                });
            }

            @android.webkit.JavascriptInterface
            public void onPostError(final String reqId, final String errMsg) {
                mainHandler.post(() -> {
                    if (bgFetchActive && reqId != null && reqId.equals(bgFetchReqId)) {
                        completeBgFetch(false, 0, bgFetchUrl, "", "",
                                (errMsg != null && !errMsg.isEmpty()) ? errMsg : "学习通同源请求失败");
                    }
                });
            }
        }, "CxBgBridge");

        cxWebView.setWebChromeClient(new WebChromeClient() {
            @Override
            public void onProgressChanged(WebView view, int newProgress) {
                cxProgressBar.setProgress(newProgress);
                cxProgressBar.setVisibility(newProgress >= 100 ? View.INVISIBLE : View.VISIBLE);
            }
        });
        cxWebView.setWebViewClient(new WebViewClient() {
            @Override
            public void onPageStarted(WebView view, String url, android.graphics.Bitmap favicon) {
                super.onPageStarted(view, url, favicon);
                if (bgFetchActive && !cxOverlayOpen) {
                    bgFetchStatus = 200;
                }
                if (bgFetchActive && bgFetchSettleRunnable != null) {
                    mainHandler.removeCallbacks(bgFetchSettleRunnable);
                    bgFetchSettleRunnable = null;
                }
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                String u = request.getUrl().toString();
                if (u.startsWith("http://") || u.startsWith("https://")) {
                    return false;
                }
                return true;
            }

            @Override
            public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
                super.onReceivedError(view, request, error);
                if (request == null || !request.isForMainFrame()) {
                    return;
                }
                if (bgFetchActive && !cxOverlayOpen) {
                    String desc = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && error != null && error.getDescription() != null)
                            ? String.valueOf(error.getDescription()) : "页面加载失败";
                    completeBgFetch(false, 0, bgFetchUrl, "", "", "连不上学习通：" + desc);
                    return;
                }
                if (!cxOverlayOpen) {
                    return;
                }
                String desc = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && error != null && error.getDescription() != null)
                        ? String.valueOf(error.getDescription()) : "页面加载失败";
                setOverlayBanner("官方验证页加载异常（" + desc + "）。可点右上角「刷新」重试，或返回检查网络。", true);
            }

            @Override
            public void onReceivedHttpError(WebView view, WebResourceRequest request, WebResourceResponse errorResponse) {
                super.onReceivedHttpError(view, request, errorResponse);
                if (request == null || !request.isForMainFrame() || errorResponse == null) {
                    return;
                }
                int code = errorResponse.getStatusCode();
                if (bgFetchActive && !cxOverlayOpen) {
                    bgFetchStatus = code;
                    return;
                }
                if (!cxOverlayOpen) {
                    return;
                }
                cxLastHttpStatus = code;
                // CRITICAL: NEVER redirect away on HTTP 403 / 429 — Chaoxing serves the official
                // 【9010】 captcha HTML page with HTTP 403! Only fall back on HTTP 405 (POST-only endpoint).
                if ("verify".equals(cxOverlayMode) && code == 405) {
                    String cur = request.getUrl() != null ? request.getUrl().toString() : "";
                    if (!cur.contains("/visit/courses")) {
                        String fallback = cur.contains("xuexitong.com")
                                ? "https://mooc1.xuexitong.com/visit/courses"
                                : "https://mooc1.chaoxing.com/visit/courses";
                        cxInitialUrl = fallback;
                        cxWebView.loadUrl(fallback);
                    }
                }
            }

            @Override
            public void onPageFinished(WebView view, String url) {
                super.onPageFinished(view, url);
                CookieManager.getInstance().flush();
                if (bgFetchActive && !cxOverlayOpen) {
                    scheduleBgFetchSettle(url);
                    return;
                }
                if (!cxOverlayOpen || url == null || "about:blank".equals(url)) {
                    return;
                }
                cxCurrentUrl = url;
                if (cxSubtitleView != null) {
                    Uri parsed = Uri.parse(url);
                    String h = parsed.getHost();
                    if (h != null && !h.isEmpty()) {
                        cxSubtitleView.setText(h);
                    }
                }
                if ("login".equals(cxOverlayMode) && !cxOverlayAdopting && isLoggedInUrl(url)) {
                    beginOverlayConfirm(false);
                } else if ("verify".equals(cxOverlayMode) && !cxOverlayAdopting) {
                    mainHandler.postDelayed(() -> probeChaoxingVerifyPage(), 450);
                } else if ("task".equals(cxOverlayMode)) {
                    mainHandler.postDelayed(() -> probeTaskPageBanner(), 350);
                }
            }
        });

        cxOverlay.addView(cxWebView, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f
        ));

        // Bottom frosted instruction bar matching HarmonyOS WebLoginSheet layout
        cxBannerView = new TextView(this);
        cxBannerView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f);
        cxBannerView.setLineSpacing(Math.round(3 * density), 1f);
        cxBannerView.setPadding(Math.round(16 * density), Math.round(10 * density),
                Math.round(16 * density), Math.round(12 * density));
        cxBannerView.setBackgroundColor(Color.parseColor("#EDF1F7"));
        cxBannerView.setTextColor(Color.parseColor("#4B5568"));
        cxOverlay.addView(cxBannerView, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        ));

        rootLayout.addView(cxOverlay, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
        ));
        applyOverlayTheme();
    }

    private void applyOverlayTheme() {
        if (cxOverlay == null) return;
        int bg = Color.parseColor(currentDarkMode ? "#0D0F14" : "#F4F6FA");
        int fg = Color.parseColor(currentDarkMode ? "#F4F7FC" : "#111622");
        int pillBg = Color.parseColor(currentDarkMode ? "#1E2330" : "#E6ECF5");
        int bannerBg = Color.parseColor(currentDarkMode ? "#161922" : "#EDF1F7");
        int bannerFg = Color.parseColor(currentDarkMode ? "#B1BACB" : "#4B5568");
        cxOverlay.setBackgroundColor(bg);
        if (cxHeader != null) cxHeader.setBackgroundColor(bg);
        if (cxTitleView != null) cxTitleView.setTextColor(fg);
        if (cxSubtitleView != null) cxSubtitleView.setTextColor(Color.parseColor(currentDarkMode ? "#8A94A8" : "#7B8498"));
        updatePillColors(cxBackBtn, pillBg, fg);
        updatePillColors(cxRefreshBtn, pillBg, fg);
        int actionBg = Color.parseColor("verify".equals(cxOverlayMode)
                ? (currentDarkMode ? "#16A34A" : "#15803D")
                : (currentDarkMode ? "#3B82F6" : "#2563EB"));
        updatePillColors(cxActionBtn, actionBg, Color.WHITE);
        if (cxProgressBar != null) {
            cxProgressBar.setProgressTintList(android.content.res.ColorStateList.valueOf(
                    Color.parseColor(currentDarkMode ? "#60A5FA" : "#2563EB")));
        }
        if (cxBannerView != null) {
            cxBannerView.setBackgroundColor(bannerBg);
            cxBannerView.setTextColor(bannerFg);
        }
    }

    private void updatePillColors(TextView tv, int bgColor, int fgColor) {
        if (tv == null) return;
        float density = getResources().getDisplayMetrics().density;
        tv.setTextColor(fgColor);
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(bgColor);
        bg.setCornerRadius(999 * density);
        tv.setBackground(bg);
    }

    private void setOverlayBanner(String msg, boolean warn) {
        if (cxBannerView == null) return;
        cxBannerView.setText(msg);
        if (warn) {
            cxBannerView.setBackgroundColor(Color.parseColor(currentDarkMode ? "#3B1820" : "#FEECEB"));
            cxBannerView.setTextColor(Color.parseColor(currentDarkMode ? "#F87171" : "#DC2626"));
        } else {
            cxBannerView.setBackgroundColor(Color.parseColor(currentDarkMode ? "#161922" : "#EDF1F7"));
            cxBannerView.setTextColor(Color.parseColor(currentDarkMode ? "#B1BACB" : "#4B5568"));
        }
    }

    private void handleOverlayActionTap() {
        if (!cxOverlayOpen || cxOverlayAdopting) return;
        if ("task".equals(cxOverlayMode)) {
            closeChaoxingOverlay(false);
            return;
        }
        beginOverlayConfirm(true);
    }

    /**
     * Exact port of HarmonyOS Index.ets confirmSecurityVerify() + tryAdoptWebSession():
     * Keeps the overlay OPEN while collecting fresh WebView cookies into ChaoxingCookieJar and
     * verifying the session via JS (probeOnline + portal check). Only closes when confirmed!
     */
    private void beginOverlayConfirm(final boolean manualTrigger) {
        if (!cxOverlayOpen || cxOverlayAdopting || "task".equals(cxOverlayMode)) {
            return;
        }
        String activeUrl = (cxWebView != null && cxWebView.getUrl() != null && !cxWebView.getUrl().isEmpty()
                && !"about:blank".equals(cxWebView.getUrl()))
                ? cxWebView.getUrl()
                : cxCurrentUrl;

        if ("login".equals(cxOverlayMode)) {
            if (activeUrl == null || activeUrl.isEmpty() || isPassportLoginUrl(activeUrl)) {
                if (manualTrigger) {
                    setOverlayBanner("仍停留在官方登录页：请先在下方页面完成登录（含滑块/短信/扫码），页面跳转后再点「我已登录」。", true);
                }
                return;
            }
        }

        CookieManager cm = CookieManager.getInstance();
        boolean collected = ChaoxingCookieJar.getInstance(this)
                .collectFromWebViewAndMerge(cm, activeUrl, cxInitialUrl);
        if (!collected || !ChaoxingCookieJar.getInstance(this).hasAuthCookies()) {
            if (manualTrigger) {
                if ("verify".equals(cxOverlayMode)) {
                    setOverlayBanner("尚未检测到有效学习通会话：请先在下方官方页面完成验证或登录，再点「验证完成」。", true);
                } else {
                    setOverlayBanner("尚未检测到有效学习通登录态：若页面仍有验证步骤，请完成后再点「我已登录」。", true);
                }
            }
            return;
        }

        cxOverlayAdopting = true;
        if (cxActionBtn != null) {
            cxActionBtn.setText("确认中…");
            cxActionBtn.setEnabled(false);
            cxActionBtn.setAlpha(0.72f);
        }
        setOverlayBanner("verify".equals(cxOverlayMode)
                ? "正在确认安全验证结果…"
                : "检测到已离开登录页，正在确认学习通登录态…", false);
        mainHandler.removeCallbacks(overlayConfirmTimeoutRunnable);
        mainHandler.postDelayed(overlayConfirmTimeoutRunnable, 18000);
        evalJs("window.__onChaoxingOverlayConfirm && window.__onChaoxingOverlayConfirm("
                + JSONObject.quote(cxOverlayMode) + ");");
    }

    public void finishChaoxingOverlayConfirm(final boolean ok, final String message) {
        runOnUiThread(() -> {
            mainHandler.removeCallbacks(overlayConfirmTimeoutRunnable);
            if (!cxOverlayOpen) {
                cxOverlayAdopting = false;
                return;
            }
            cxOverlayAdopting = false;
            if (ok) {
                final String mode = cxOverlayMode;
                mainHandler.removeCallbacks(overlayWatchRunnable);
                cxOverlayOpen = false;
                cxVerifyProbing = false;
                cxVerifySawChallenge = false;
                cxLastHttpStatus = 0;
                cxCurrentUrl = "";
                // CRITICAL (Option A): NEVER wipe CookieManager or unload cxWebView after verify/login!
                // Keeping Chromium's live CookieManager (acw_tc / acw_sc__v2 / JSESSIONID / HttpOnly) and
                // warm HTTP/2 pool ensures subsequent sync requests share the exact same verified kernel.
                try {
                    CookieManager.getInstance().flush();
                } catch (Exception ignored) {
                }
                cxOverlay.setVisibility(View.GONE);
                if (appWebView != null) {
                    appWebView.setVisibility(View.VISIBLE);
                }
                evalJs("window.__onChaoxingOverlayAdopted && window.__onChaoxingOverlayAdopted("
                        + JSONObject.quote(mode) + ");");
                return;
            }
            // Confirmation failed: keep overlay OPEN so user can finish captcha/login (exact HarmonyOS behavior)
            if (cxActionBtn != null) {
                cxActionBtn.setEnabled(true);
                cxActionBtn.setAlpha(1f);
                cxActionBtn.setText("verify".equals(cxOverlayMode) ? "验证完成" : "我已登录");
            }
            String fallbackMsg = "verify".equals(cxOverlayMode)
                    ? "尚未确认验证通过。请先在官方页面完成验证，再点「验证完成」。"
                    : "尚未确认登录成功。若页面仍有验证码或验证步骤，请完成后再试。";
            setOverlayBanner((message != null && !message.isEmpty()) ? message : fallbackMsg, true);
        });
    }

    private void checkWebLoginCompletion() {
        if (!cxOverlayOpen || !"login".equals(cxOverlayMode) || cxOverlayAdopting || cxWebView == null) {
            return;
        }
        String liveUrl = cxWebView.getUrl();
        if (liveUrl != null && !liveUrl.isEmpty() && !"about:blank".equals(liveUrl)) {
            cxCurrentUrl = liveUrl;
        }
        if (cxCurrentUrl == null || cxCurrentUrl.isEmpty() || isPassportLoginUrl(cxCurrentUrl)) {
            return;
        }
        if (isLoggedInUrl(cxCurrentUrl)) {
            beginOverlayConfirm(false);
        }
    }

    /**
     * Exact port of HarmonyOS Index.ets probeWebVerifyPage():
     * Read-only inspection of the official Chaoxing page text (never fills or submits any captcha):
     * waits while 9010/captcha prompt is visible, and auto-confirms once the challenge clears and real content appears.
     */
    private void probeChaoxingVerifyPage() {
        if (!cxOverlayOpen || cxWebView == null || cxVerifyProbing || cxOverlayAdopting || !"verify".equals(cxOverlayMode)) {
            return;
        }
        cxVerifyProbing = true;
        final String js = "(function(){try{return JSON.stringify({"
                + "url:String(location.href||''),"
                + "text:String((document.body&&document.body.innerText)||'').slice(0,4000)"
                + "});}catch(e){return '';}})()";
        cxWebView.evaluateJavascript(js, value -> {
            cxVerifyProbing = false;
            if (!cxOverlayOpen || !"verify".equals(cxOverlayMode) || cxOverlayAdopting) {
                return;
            }
            String url = "";
            String text = "";
            try {
                if (value != null && !value.equals("null") && value.length() >= 2) {
                    String decoded = new JSONObject("{\"v\":" + value + "}").optString("v", "");
                    if (!decoded.isEmpty()) {
                        JSONObject obj = new JSONObject(decoded);
                        url = obj.optString("url", "");
                        text = obj.optString("text", "").replace('\n', ' ').trim();
                    }
                }
            } catch (Exception ignored) {
            }

            boolean onLogin = !url.isEmpty() && isPassportLoginUrl(url);
            if (onLogin) {
                setOverlayBanner("学习通要求重新登录，请先在下方官方页面完成登录。", true);
                return;
            }

            boolean stillBlocked = !text.isEmpty() && isVerifyBlockedText(text);
            if (stillBlocked) {
                cxVerifySawChallenge = true;
                setOverlayBanner("请在官方页面完成安全验证。验证通过后会自动继续同步；也可在页面正常显示后点右上角「验证完成」。", false);
                return;
            }

            if (text.isEmpty() && cxLastHttpStatus >= 400) {
                setOverlayBanner("当前验证页返回 HTTP " + cxLastHttpStatus + " 且暂无内容，可点右上角「刷新」重试。", true);
                return;
            }

            if (text.length() < 60) {
                return;
            }

            boolean hasContent = VERIFY_CONTENT_PATTERN.matcher(text).find();
            boolean hasJsonSuccess = text.startsWith("{")
                    && (text.contains("channelList") || text.contains("activeList") || text.contains("\"result\":1"));
            boolean leftInitial = !url.isEmpty() && !cxInitialUrl.isEmpty() && !url.equals(cxInitialUrl);

            // Auto-confirm once we actually observed the 9010/captcha challenge disappear and real content load
            if (cxVerifySawChallenge && (hasContent || hasJsonSuccess || (leftInitial && text.length() >= 200))) {
                setOverlayBanner("检测到官方验证已完成，正在采纳会话…", false);
                beginOverlayConfirm(false);
            } else if (!cxVerifySawChallenge && (hasContent || hasJsonSuccess)) {
                setOverlayBanner("当前页面已正常显示内容。如已无需验证，请直接点右上角「验证完成」恢复同步。", false);
            }
        });
    }

    private void probeTaskPageBanner() {
        if (!cxOverlayOpen || cxWebView == null || !"task".equals(cxOverlayMode)) return;
        final String js = "(function(){try{return String((document.body&&document.body.innerText)||'').slice(0,2000);}catch(e){return '';}})()";
        cxWebView.evaluateJavascript(js, value -> {
            if (!cxOverlayOpen || !"task".equals(cxOverlayMode)) return;
            try {
                if (value != null && !value.equals("null")) {
                    String text = new JSONObject("{\"v\":" + value + "}").optString("v", "");
                    if (isVerifyBlockedText(text)) {
                        setOverlayBanner("学习通要求安全验证：请直接在下方官方页面完成验证，通过后将自动显示任务页。", true);
                    } else {
                        setOverlayBanner("可双指缩放查看页面。完成后点右上角「关闭」返回。", false);
                    }
                }
            } catch (Exception ignored) {
            }
        });
    }

    private boolean isVerifyBlockedText(String text) {
        if (text == null || text.isEmpty()) return false;
        if (VERIFY_BLOCK_PATTERN.matcher(text).find()) return true;
        return VERIFY_9010_PATTERN.matcher(text).find() && VERIFY_WORD_PATTERN.matcher(text).find();
    }

    private boolean isPassportLoginUrl(String url) {
        if (url == null || url.isEmpty()) return false;
        return PASSPORT_LOGIN_URL_PATTERN.matcher(url).find();
    }

    private TextView makePillButton(String text, int bgColor, int fgColor) {
        float density = getResources().getDisplayMetrics().density;
        TextView tv = new TextView(this);
        tv.setText(text);
        tv.setTextColor(fgColor);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        tv.setGravity(Gravity.CENTER);
        tv.setPadding(Math.round(14 * density), Math.round(7 * density), Math.round(14 * density), Math.round(7 * density));
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(bgColor);
        bg.setCornerRadius(999 * density);
        tv.setBackground(bg);
        return tv;
    }

    private boolean isLoggedInUrl(String url) {
        if (url == null || url.isEmpty()) return false;
        if (isPassportLoginUrl(url)) return false;
        Uri uri = Uri.parse(url);
        String host = uri.getHost() != null ? uri.getHost().toLowerCase() : "";
        return host.equals("chaoxing.com") || host.endsWith(".chaoxing.com")
                || host.equals("xuexitong.com") || host.endsWith(".xuexitong.com");
    }

    public boolean hasChaoxingAuthCookies() {
        return ChaoxingCookieJar.getInstance(this).hasAuthCookies();
    }

    public void openChaoxingOverlay(String url, String title, String mode) {
        runOnUiThread(() -> {
            mainHandler.removeCallbacks(overlayWatchRunnable);
            mainHandler.removeCallbacks(overlayConfirmTimeoutRunnable);
            cxOverlayMode = (mode != null && !mode.isEmpty()) ? mode : "login";
            cxInitialUrl = url != null ? url : "";
            cxCurrentUrl = cxInitialUrl;
            cxOverlayOpen = true;
            cxOverlayAdopting = false;
            cxVerifyProbing = false;
            cxVerifySawChallenge = false;
            cxLastHttpStatus = 0;

            CookieManager cm = CookieManager.getInstance();
            cm.setAcceptCookie(true);
            cm.setAcceptThirdPartyCookies(cxWebView, true);

            applyOverlayTheme();
            if (cxActionBtn != null) {
                cxActionBtn.setEnabled(true);
                cxActionBtn.setAlpha(1f);
            }
            if (title != null && !title.isEmpty()) {
                cxTitleView.setText(title);
            } else if ("task".equals(cxOverlayMode)) {
                cxTitleView.setText("学习通任务");
            } else if ("verify".equals(cxOverlayMode)) {
                cxTitleView.setText("学习通安全验证");
            } else {
                cxTitleView.setText("学习通官方登录");
            }
            if (cxSubtitleView != null) {
                cxSubtitleView.setText("verify".equals(cxOverlayMode) ? "学习通安全验证" : ("task".equals(cxOverlayMode) ? "学习通任务页" : "学习通官方登录页"));
            }
            if ("task".equals(cxOverlayMode)) {
                cxActionBtn.setText("关闭");
                setOverlayBanner("可双指缩放查看页面。完成后点右上角「关闭」返回。", false);
            } else if ("verify".equals(cxOverlayMode)) {
                cxActionBtn.setText("验证完成");
                setOverlayBanner("请在官方页面完成安全验证，通过后自动继续同步。若校园网反复触发验证，建议临时切 4G/5G 流量后点「刷新」。", false);
                mainHandler.postDelayed(overlayWatchRunnable, 1600);
            } else {
                cxActionBtn.setText("我已登录");
                setOverlayBanner("请在学习通官方页面完成登录（支持滑块、短信、密码与扫码），登录成功跳转后将自动连接。", false);
                mainHandler.postDelayed(overlayWatchRunnable, 1600);
            }

            updateOverlayInsets();
            if (appWebView != null) {
                appWebView.setVisibility(View.INVISIBLE);
            }
            cxOverlay.setVisibility(View.VISIBLE);
            cxOverlay.bringToFront();
            cxOverlay.requestLayout();
            if (cxWebView != null) {
                if (bgFetchActive) {
                    completeBgFetch(false, 0, bgFetchUrl, "", "", "正在打开学习通官方页面，请完成后重试。");
                }
                cxWebView.setVisibility(View.VISIBLE);
                cxWebView.onResume();
                cxWebView.resumeTimers();
                cxWebView.requestFocus();
            }

            if ("login".equals(cxOverlayMode)) {
                if (cxWebView != null) {
                    cxWebView.stopLoading();
                    cxWebView.clearHistory();
                }
                cm.removeAllCookies(ignored -> {
                    cm.flush();
                    if (cxOverlayOpen && cxWebView != null) {
                        cxWebView.loadUrl(cxInitialUrl);
                    }
                });
            } else {
                // CRITICAL (Option A): Preserve live Chromium CookieManager (WAF acw_tc / acw_sc__v2 / HttpOnly)!
                // Only load cxInitialUrl directly in the same verified WebView session.
                if (cxOverlayOpen && cxWebView != null) {
                    String live = cxWebView.getUrl();
                    boolean alreadyOnTarget = "verify".equals(cxOverlayMode)
                            && live != null && !live.isEmpty() && !"about:blank".equals(live)
                            && (live.equals(cxInitialUrl) || live.contains("antispider"));
                    if (!alreadyOnTarget) {
                        cxWebView.stopLoading();
                        cxWebView.loadUrl(cxInitialUrl);
                    } else {
                        mainHandler.postDelayed(this::probeChaoxingVerifyPage, 250);
                    }
                }
            }
        });
    }

    public void closeChaoxingOverlay(boolean adoptSession) {
        runOnUiThread(() -> {
            if (!cxOverlayOpen) return;
            mainHandler.removeCallbacks(overlayWatchRunnable);
            mainHandler.removeCallbacks(overlayConfirmTimeoutRunnable);
            final String mode = cxOverlayMode;
            cxOverlayOpen = false;
            cxOverlayAdopting = false;
            cxVerifyProbing = false;
            cxVerifySawChallenge = false;
            cxLastHttpStatus = 0;
            cxCurrentUrl = "";
            // Preserve CookieManager cookies on close so same-kernel sync keeps WAF/auth state!
            try {
                CookieManager.getInstance().flush();
            } catch (Exception ignored) {
            }
            cxOverlay.setVisibility(View.GONE);
            if (appWebView != null) {
                appWebView.setVisibility(View.VISIBLE);
            }
            evalJs("window.__onChaoxingOverlayClosed && window.__onChaoxingOverlayClosed(false, "
                    + JSONObject.quote(mode) + ");");
        });
    }

    // ==================== Unified Single-WebView Same-Kernel Sync Transport ====================
    public void runWebViewFetch(final String reqId, final String urlStr, final String method,
                                final String headersJson, final String body, final Runnable fallback) {
        runOnUiThread(() -> {
            if (cxOverlayOpen || cxWebView == null || bgFetchActive) {
                if (fallback != null) fallback.run();
                return;
            }
            String normalized = (urlStr != null && urlStr.startsWith("http://"))
                    ? "https://" + urlStr.substring(7)
                    : (urlStr != null ? urlStr : "");
            if (normalized.isEmpty()) {
                if (fallback != null) fallback.run();
                return;
            }
            String m = (method != null && !method.isEmpty()) ? method.toUpperCase() : "GET";
            try {
                ChaoxingCookieJar.getInstance(this).syncMissingToWebView(CookieManager.getInstance());
            } catch (Exception ignored) {
            }
            cxWebView.onResume();
            cxWebView.resumeTimers();
            bgFetchActive = true;
            bgFetchReqId = reqId != null ? reqId : "";
            bgFetchUrl = normalized;
            bgFetchHeadersJson = headersJson != null ? headersJson : "{}";
            bgFetchBody = body != null ? body : "";
            bgFetchStatus = 200;
            mainHandler.removeCallbacks(bgFetchTimeoutRunnable);
            mainHandler.postDelayed(bgFetchTimeoutRunnable, 15000);

            String referer = "";
            try {
                JSONObject hObj = new JSONObject(bgFetchHeadersJson);
                referer = hObj.optString("Referer", "");
            } catch (Exception ignored) {
            }

            if ("POST".equals(m)) {
                String cur = cxWebView.getUrl();
                String targetHost = Uri.parse(normalized).getHost();
                String curHost = (cur != null && cur.startsWith("https://")) ? Uri.parse(cur).getHost() : "";
                if (targetHost != null && targetHost.equalsIgnoreCase(curHost)) {
                    bgFetchMode = "POST_RUN";
                    executeBgSameOriginPost();
                } else {
                    bgFetchMode = "POST_PREP";
                    String prepUrl = (referer != null && referer.startsWith("https://")
                            && targetHost != null && targetHost.equalsIgnoreCase(Uri.parse(referer).getHost()))
                            ? referer
                            : ("https://" + targetHost + "/");
                    cxWebView.loadUrl(prepUrl);
                }
            } else {
                bgFetchMode = "GET";
                java.util.HashMap<String, String> extra = new java.util.HashMap<>();
                if (referer != null && !referer.isEmpty()) {
                    extra.put("Referer", referer);
                }
                cxWebView.loadUrl(normalized, extra);
            }
        });
    }

    private void scheduleBgFetchSettle(final String finishedUrl) {
        if (bgFetchSettleRunnable != null) {
            mainHandler.removeCallbacks(bgFetchSettleRunnable);
        }
        bgFetchSettleRunnable = () -> {
            bgFetchSettleRunnable = null;
            if (!bgFetchActive || cxOverlayOpen || cxWebView == null) return;
            if ("POST_PREP".equals(bgFetchMode)) {
                String curUrl = cxWebView.getUrl();
                String targetHost = Uri.parse(bgFetchUrl).getHost();
                String curHost = (curUrl != null && curUrl.startsWith("https://")) ? Uri.parse(curUrl).getHost() : "";
                if (targetHost != null && targetHost.equalsIgnoreCase(curHost)) {
                    bgFetchMode = "POST_RUN";
                    executeBgSameOriginPost();
                    return;
                }
                bgFetchMode = "GET";
            }
            if (!"GET".equals(bgFetchMode)) return;
            final String activeReqId = bgFetchReqId;
            final String js = "(function(){try{"
                    + "var ct=String(document.contentType||'');"
                    + "var b=(ct.indexOf('json')>=0||(document.body&&document.body.children.length===1&&document.body.children[0].tagName==='PRE'))"
                    + "?(document.body?document.body.innerText:''):(document.documentElement?document.documentElement.outerHTML:'');"
                    + "return JSON.stringify({url:String(location.href||''),ct:ct,body:b});"
                    + "}catch(e){return '';}})()";
            cxWebView.evaluateJavascript(js, value -> {
                if (!bgFetchActive || !activeReqId.equals(bgFetchReqId)) return;
                String finalUrl = finishedUrl != null ? finishedUrl : bgFetchUrl;
                String ct = "";
                String bodyText = "";
                try {
                    if (value != null && !value.equals("null") && value.length() >= 2) {
                        String decoded = new JSONObject("{\"v\":" + value + "}").optString("v", "");
                        if (!decoded.isEmpty()) {
                            JSONObject obj = new JSONObject(decoded);
                            String u = obj.optString("url", "");
                            if (!u.isEmpty()) finalUrl = u;
                            ct = obj.optString("ct", "");
                            bodyText = obj.optString("body", "");
                        }
                    }
                } catch (Exception ignored) {
                }
                completeBgFetch(true, bgFetchStatus, finalUrl, ct, bodyText, "");
            });
        };
        // 220ms settle window lets Alibaba WAF JS challenge (acw_sc__v2) auto-reload if triggered
        mainHandler.postDelayed(bgFetchSettleRunnable, 220);
    }

    private void executeBgSameOriginPost() {
        if (!bgFetchActive || cxWebView == null) return;
        String accept = "*/*";
        try {
            JSONObject hObj = new JSONObject(bgFetchHeadersJson);
            String a = hObj.optString("Accept", "");
            if (!a.isEmpty()) accept = a;
        } catch (Exception ignored) {
        }
        final String js = "(function(){var reqId=" + JSONObject.quote(bgFetchReqId) + ";"
                + "var url=" + JSONObject.quote(bgFetchUrl) + ";"
                + "var body=" + JSONObject.quote(bgFetchBody) + ";"
                + "var accept=" + JSONObject.quote(accept) + ";"
                + "fetch(url,{method:'POST',credentials:'include',headers:{"
                + "'Accept':accept,"
                + "'Content-Type':'application/x-www-form-urlencoded; charset=UTF-8',"
                + "'X-Requested-With':'XMLHttpRequest'"
                + "},body:body}).then(function(r){"
                + "var st=r.status,fu=r.url||url,ct=r.headers.get('content-type')||'';"
                + "return r.text().then(function(t){window.CxBgBridge&&window.CxBgBridge.onPostDone(reqId,st,fu,ct,t);});"
                + "}).catch(function(e){window.CxBgBridge&&window.CxBgBridge.onPostError(reqId,String(e&&e.message||e));});"
                + "})()";
        cxWebView.evaluateJavascript(js, null);
    }

    private void completeBgFetch(boolean ok, int status, String finalUrl, String contentType,
                                 String bodyText, String errorMsg) {
        final String reqId = bgFetchReqId;
        bgFetchActive = false;
        bgFetchReqId = "";
        bgFetchMode = "";
        mainHandler.removeCallbacks(bgFetchTimeoutRunnable);
        if (bgFetchSettleRunnable != null) {
            mainHandler.removeCallbacks(bgFetchSettleRunnable);
            bgFetchSettleRunnable = null;
        }
        try {
            CookieManager.getInstance().flush();
            if (ok) {
                ChaoxingCookieJar.getInstance(this).collectFromWebViewAndMerge(
                        CookieManager.getInstance(), finalUrl, bgFetchUrl);
            }
        } catch (Exception ignored) {
        }
        if (reqId == null || reqId.isEmpty()) return;
        try {
            JSONObject out = new JSONObject();
            out.put("ok", ok);
            out.put("status", status);
            out.put("finalUrl", finalUrl != null ? finalUrl : "");
            out.put("contentType", contentType != null ? contentType : "");
            out.put("body", bodyText != null ? bodyText : "");
            out.put("bodyText", bodyText != null ? bodyText : "");
            if (!ok) {
                out.put("error", (errorMsg != null && !errorMsg.isEmpty()) ? errorMsg : "请求失败");
            }
            evalJs("window.__onNativeFetchResult && window.__onNativeFetchResult("
                    + JSONObject.quote(reqId) + "," + JSONObject.quote(out.toString()) + ");");
        } catch (Exception ignored) {
        }
    }

    public void applySystemBarAppearance(boolean isDark) {
        runOnUiThread(() -> {
            currentDarkMode = isDark;
            rootLayout.setBackgroundColor(Color.parseColor(isDark ? "#0D0F14" : "#F4F6FA"));
            applyOverlayTheme();
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                WindowInsetsController ctrl = getWindow().getInsetsController();
                if (ctrl != null) {
                    int mask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                            | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                    ctrl.setSystemBarsAppearance(isDark ? 0 : mask, mask);
                }
            } else {
                int flags = getWindow().getDecorView().getSystemUiVisibility();
                if (isDark) {
                    flags &= ~View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
                } else {
                    flags |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
                }
                getWindow().getDecorView().setSystemUiVisibility(flags);
            }
        });
    }

    public void performHaptic(boolean strong) {
        performHapticLevel(strong ? 1 : 0);
    }

    private long lastHapticTickMs = 0L;

    /**
     * Multi-tier Linear-Motor Haptic Engine:
     * 0 = TICK (detent), 1 = CONFIRM (click), 2 = HEAVY (thud), 3 = SUCCESS (double-pulse), 4 = SOFT (feather)
     */
    public void performHapticLevel(int level) {
        if (level == 0 || level == 4) {
            long now = System.currentTimeMillis();
            if (now - lastHapticTickMs < 26L) return;
            lastHapticTickMs = now;
        }
        runOnUiThread(() -> {
            try {
                android.os.Vibrator vib = (android.os.Vibrator) getSystemService(android.content.Context.VIBRATOR_SERVICE);
                if (vib != null && vib.hasVibrator()) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        if (level == 3) {
                            android.os.VibrationEffect eff = android.os.VibrationEffect.startComposition()
                                    .addPrimitive(android.os.VibrationEffect.Composition.PRIMITIVE_CLICK, 0.65f)
                                    .addPrimitive(android.os.VibrationEffect.Composition.PRIMITIVE_CLICK, 0.95f, 52)
                                    .compose();
                            vib.vibrate(eff);
                            return;
                        } else if (level == 0) {
                            vib.vibrate(android.os.VibrationEffect.startComposition()
                                    .addPrimitive(android.os.VibrationEffect.Composition.PRIMITIVE_LOW_TICK, 0.58f)
                                    .compose());
                            return;
                        } else if (level == 4) {
                            vib.vibrate(android.os.VibrationEffect.startComposition()
                                    .addPrimitive(android.os.VibrationEffect.Composition.PRIMITIVE_LOW_TICK, 0.36f)
                                    .compose());
                            return;
                        } else if (level == 1) {
                            vib.vibrate(android.os.VibrationEffect.createPredefined(android.os.VibrationEffect.EFFECT_CLICK));
                            return;
                        } else if (level == 2) {
                            vib.vibrate(android.os.VibrationEffect.createPredefined(android.os.VibrationEffect.EFFECT_HEAVY_CLICK));
                            return;
                        }
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        int effId = level == 3 ? android.os.VibrationEffect.EFFECT_DOUBLE_CLICK
                                : (level == 2 ? android.os.VibrationEffect.EFFECT_HEAVY_CLICK
                                : (level == 1 ? android.os.VibrationEffect.EFFECT_CLICK
                                : android.os.VibrationEffect.EFFECT_TICK));
                        vib.vibrate(android.os.VibrationEffect.createPredefined(effId));
                        return;
                    }
                }
            } catch (Exception ignored) {
                // Fall through to View haptic feedback
            }
            if (rootLayout == null) return;
            int code = level >= 2
                    ? HapticFeedbackConstants.LONG_PRESS
                    : (level == 1 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
                        ? HapticFeedbackConstants.CONFIRM
                        : HapticFeedbackConstants.CLOCK_TICK);
            rootLayout.performHapticFeedback(code, HapticFeedbackConstants.FLAG_IGNORE_GLOBAL_SETTING);
        });
    }

    public void openCalendarInsert(String title, String description, long startMs, long endMs) {
        runOnUiThread(() -> {
            try {
                Intent intent = new Intent(Intent.ACTION_INSERT)
                        .setData(CalendarContract.Events.CONTENT_URI)
                        .putExtra(CalendarContract.Events.TITLE, title)
                        .putExtra(CalendarContract.Events.DESCRIPTION, description)
                        .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, startMs)
                        .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, endMs);
                startActivity(intent);
            } catch (Exception e) {
                Toast.makeText(this, "未找到可用的系统日历应用", Toast.LENGTH_SHORT).show();
            }
        });
    }

    public void startExportBackup(String json) {
        pendingExportJson = json;
        runOnUiThread(() -> {
            Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
            intent.addCategory(Intent.CATEGORY_OPENABLE);
            intent.setType("application/json");
            intent.putExtra(Intent.EXTRA_TITLE, "chadianwangle-backup.json");
            try {
                startActivityForResult(intent, REQ_EXPORT_BACKUP);
            } catch (Exception e) {
                Toast.makeText(this, "无法打开文件选择器", Toast.LENGTH_SHORT).show();
            }
        });
    }

    public void startImportBackup() {
        runOnUiThread(() -> {
            Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            intent.addCategory(Intent.CATEGORY_OPENABLE);
            intent.setType("*/*");
            try {
                startActivityForResult(intent, REQ_IMPORT_BACKUP);
            } catch (Exception e) {
                Toast.makeText(this, "无法打开文件选择器", Toast.LENGTH_SHORT).show();
            }
        });
    }

    public void openExternalUrl(String url) {
        runOnUiThread(() -> {
            try {
                Intent intent = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
                startActivity(intent);
            } catch (Exception e) {
                Toast.makeText(this, "无法打开外部链接", Toast.LENGTH_SHORT).show();
            }
        });
    }

    private void ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            NotificationChannel ch = new NotificationChannel(
                    NOTIF_CHANNEL_ID,
                    "任务与截止提醒",
                    NotificationManager.IMPORTANCE_DEFAULT
            );
            ch.setDescription("差点忘了学习任务与截止提醒通知");
            NotificationManager nm = getSystemService(NotificationManager.class);
            if (nm != null) {
                nm.createNotificationChannel(ch);
            }
        }
    }

    public boolean hasNotificationPermission() {
        if (Build.VERSION.SDK_INT >= 33) {
            return checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED;
        }
        return true;
    }

    public void requestNotifPermissionOrNotify(String title, String body) {
        runOnUiThread(() -> {
            if (Build.VERSION.SDK_INT >= 33) {
                if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                    requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, REQ_POST_NOTIF);
                    return;
                }
            }
            if (title != null && !title.isEmpty()) {
                ReminderReceiver.postNotification(this, title, body, (int) (System.currentTimeMillis() & 0x7fffffff));
            }
        });
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (resultCode != RESULT_OK || data == null || data.getData() == null) {
            return;
        }
        Uri uri = data.getData();
        if (requestCode == REQ_EXPORT_BACKUP) {
            try (OutputStream os = getContentResolver().openOutputStream(uri)) {
                if (os != null) {
                    os.write(pendingExportJson.getBytes(StandardCharsets.UTF_8));
                    os.flush();
                }
                evalJs("window.__onBackupExported && window.__onBackupExported(true);");
            } catch (Exception e) {
                evalJs("window.__onBackupExported && window.__onBackupExported(false);");
            }
        } else if (requestCode == REQ_IMPORT_BACKUP) {
            try (InputStream is = getContentResolver().openInputStream(uri)) {
                if (is != null) {
                    BufferedReader br = new BufferedReader(new InputStreamReader(is, StandardCharsets.UTF_8));
                    StringBuilder sb = new StringBuilder();
                    String line;
                    while ((line = br.readLine()) != null) {
                        sb.append(line).append('\n');
                    }
                    String quoted = JSONObject.quote(sb.toString());
                    evalJs("window.__onBackupImported && window.__onBackupImported(" + quoted + ");");
                }
            } catch (Exception e) {
                Toast.makeText(this, "读取备份文件失败", Toast.LENGTH_SHORT).show();
            }
        }
    }

    public void evalJs(String script) {
        runOnUiThread(() -> {
            if (appWebView != null) {
                appWebView.evaluateJavascript(script, null);
            }
        });
    }

    @Override
    public void onBackPressed() {
        if (cxOverlayOpen) {
            if (cxWebView != null && cxWebView.canGoBack()) {
                cxWebView.goBack();
            } else {
                closeChaoxingOverlay(false);
            }
            return;
        }
        if (appWebView != null) {
            appWebView.evaluateJavascript("window.__onAndroidBack ? window.__onAndroidBack() : false", value -> {
                if (!"true".equals(value)) {
                    finish();
                }
            });
        } else {
            super.onBackPressed();
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (cxWebView != null) {
            cxWebView.onResume();
            cxWebView.resumeTimers();
        }
    }

    @Override
    protected void onDestroy() {
        mainHandler.removeCallbacks(overlayWatchRunnable);
        mainHandler.removeCallbacks(overlayConfirmTimeoutRunnable);
        if (nativeBridge != null) {
            nativeBridge.shutdown();
        }
        super.onDestroy();
    }
}
