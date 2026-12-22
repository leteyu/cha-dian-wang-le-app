package com.chadianwangle.app;

import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * 原生 Android JobScheduler 后台静默同步服务：
 * - App 退到后台或关闭后，仍按用户设定周期（>=30 分钟）静默检查学习通收件箱与新动态
 * - 严格只读：仅检测新通知与会话状态，绝不执行签到、刷课或提交
 * - 发现新通知时弹出本地通知并记录待合并标记，用户打开应用即可看到最新状态。
 */
public class AutoSyncJobService extends JobService {
    private static final int JOB_ID = 4101;
    private static final String KEY_LAST_BG_NOTICE_ID = "last_bg_notice_id";
    private static final String KEY_LAST_BG_SYNC_AT = "last_bg_sync_at";
    private final ExecutorService executor = Executors.newSingleThreadExecutor();

    public static void configure(Context context, boolean enabled, int intervalMinutes) {
        JobScheduler scheduler = (JobScheduler) context.getSystemService(Context.JOB_SCHEDULER_SERVICE);
        if (scheduler == null) return;
        if (!enabled) {
            scheduler.cancel(JOB_ID);
            return;
        }
        long periodMs = Math.max(30L, Math.min(1440L, intervalMinutes)) * 60_000L;
        ComponentName cn = new ComponentName(context, AutoSyncJobService.class);
        JobInfo info = new JobInfo.Builder(JOB_ID, cn)
                .setPeriodic(periodMs)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPersisted(true)
                .build();
        try {
            scheduler.schedule(info);
        } catch (Exception ignored) {
        }
    }

    public static void restoreFromPrefs(Context context) {
        try {
            SharedPreferences prefs = context.getSharedPreferences(ReminderScheduler.PREFS_NAME, Context.MODE_PRIVATE);
            String json = prefs.getString(ReminderScheduler.KEY_STATE, "");
            if (json.isEmpty()) return;
            JSONObject root = new JSONObject(json);
            JSONObject settings = root.optJSONObject("settings");
            if (settings == null || settings.optString("privacyAcceptedVersion", "").isEmpty()) return;
            boolean enabled = settings.optBoolean("autoSyncEnabled", false);
            int interval = settings.optInt("syncIntervalMinutes", 60);
            configure(context, enabled, interval);
        } catch (Exception ignored) {
        }
    }

    @Override
    public boolean onStartJob(final JobParameters params) {
        executor.execute(() -> {
            try {
                runSilentCheck();
            } finally {
                jobFinished(params, false);
            }
        });
        return true;
    }

    @Override
    public boolean onStopJob(JobParameters params) {
        return false;
    }

    private void runSilentCheck() {
        SharedPreferences prefs = getSharedPreferences(ReminderScheduler.PREFS_NAME, Context.MODE_PRIVATE);
        String json = prefs.getString(ReminderScheduler.KEY_STATE, "");
        if (json.isEmpty()) return;
        boolean notifyNew = true;
        try {
            JSONObject root = new JSONObject(json);
            JSONObject settings = root.optJSONObject("settings");
            if (settings == null || settings.optString("privacyAcceptedVersion", "").isEmpty()) return;
            if (!settings.optBoolean("autoSyncEnabled", false)) return;
            notifyNew = settings.optBoolean("notifyNewTasksEnabled", true);
        } catch (Exception e) {
            return;
        }

        ChaoxingCookieJar cookieJar = ChaoxingCookieJar.getInstance(this);
        String[][] hosts = new String[][]{
                {"https://notice.chaoxing.com/pc/notice/getNoticeList", "https://notice.chaoxing.com/pc/notice/index", "https://notice.chaoxing.com"},
                {"https://notice.xuexitong.com/pc/notice/getNoticeList", "https://notice.xuexitong.com/pc/notice/index", "https://notice.xuexitong.com"}
        };
        for (String[] target : hosts) {
            String cookies = cookieJar.cookieHeader(target[0]);
            if (cookies == null || (!cookies.contains("UID=") && !cookies.contains("_uid=") && !cookies.contains("uf=") && !cookies.contains("vc3="))) {
                continue;
            }

            HttpURLConnection conn = null;
            try {
                URL url = new URL(target[0]);
                conn = (HttpURLConnection) url.openConnection();
                conn.setInstanceFollowRedirects(false);
                conn.setRequestMethod("POST");
                conn.setConnectTimeout(15000);
                conn.setReadTimeout(20000);
                conn.setUseCaches(false);
                conn.setRequestProperty("User-Agent", MainActivity.CHAOXING_UA);
                conn.setRequestProperty("Accept", "application/json, text/plain, */*");
                conn.setRequestProperty("Accept-Language", "zh-CN,zh;q=0.9,en;q=0.8");
                conn.setRequestProperty("Cookie", cookies);
                conn.setRequestProperty("Referer", target[1]);
                conn.setRequestProperty("X-Requested-With", "XMLHttpRequest");
                conn.setRequestProperty("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8");
                conn.setDoOutput(true);
                String form = "type=0&notice_type=0&lastValue=&sort=0&folderUUID=&kw=&startTime=&endTime=&gKw=&gName=&year=&tag=&fidsCode=&filterSenderPuids=&filterTags=";
                try (OutputStream os = conn.getOutputStream()) {
                    os.write(form.getBytes(StandardCharsets.UTF_8));
                }
                int code = conn.getResponseCode();
                java.util.Map<String, java.util.List<String>> respHdrs = conn.getHeaderFields();
                if (respHdrs != null) {
                    cookieJar.captureCookies(target[0], respHdrs);
                }
                if (code == 202 || code == 403 || code == 429) {
                    return; // Respect rate-limit / security block immediately without retrying mirror
                }
                if (code != 200) continue;

                InputStream is = conn.getInputStream();
                ByteArrayOutputStream baos = new ByteArrayOutputStream();
                byte[] buf = new byte[4096];
                int n;
                while ((n = is.read(buf)) != -1) baos.write(buf, 0, n);
                is.close();

                String body = new String(baos.toByteArray(), StandardCharsets.UTF_8).trim();
                if (!body.startsWith("{")) continue;
                JSONObject payload = new JSONObject(body);
                boolean bad = (payload.has("status") && !payload.optBoolean("status", true))
                        || "0".equals(payload.optString("result", ""));
                String errMsg = payload.optString("msg", payload.optString("errorMsg", payload.optString("message", "")));
                if (bad && (errMsg.contains("登录") || errMsg.toLowerCase(Locale.US).contains("login"))) {
                    continue;
                }
                JSONObject noticesObj = payload.optJSONObject("notices");
                JSONArray list = noticesObj != null ? noticesObj.optJSONArray("list") : payload.optJSONArray("list");
                String nowIso = new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).format(new Date());
                prefs.edit().putString(KEY_LAST_BG_SYNC_AT, nowIso).apply();

                if (list != null && list.length() > 0) {
                    JSONObject first = list.optJSONObject(0);
                    if (first != null) {
                        String topId = first.optString("id", first.optString("noticeId", first.optString("nid", "")));
                        String prevId = prefs.getString(KEY_LAST_BG_NOTICE_ID, "");
                        if (!topId.isEmpty() && !topId.equals(prevId)) {
                            prefs.edit().putString(KEY_LAST_BG_NOTICE_ID, topId).apply();
                            if (!prevId.isEmpty() && notifyNew) {
                                String title = first.optString("title", "学习通有新通知").replaceAll("<[^>]+>", "").trim();
                                ReminderReceiver.postNotification(
                                        this,
                                        "学习通新动态",
                                        title.isEmpty() ? "打开「差点忘了」同步最新课程任务" : title,
                                        20099
                                );
                            }
                        }
                    }
                }
                return;
            } catch (Exception ignored) {
            } finally {
                if (conn != null) conn.disconnect();
            }
        }
    }

    @Override
    public void onDestroy() {
        executor.shutdownNow();
        super.onDestroy();
    }
}
