package com.chadianwangle.app;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;

import org.json.JSONArray;
import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Collections;
import java.util.Comparator;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;

/**
 * 原生 Android AlarmManager 本地定时提醒调度器：
 * - 每日学习提醒（按用户设置的 HH:mm 每天触发，自动续期次日）
 * - 截止前提醒（按 reminderLeadMinutes 为即将截止的最多 16 项未完成任务分别定时）
 * - 隐私合规：用户同意隐私政策前绝不注册任何定时闹钟。
 */
public class ReminderScheduler {
    public static final String ACTION_DAILY = "com.chadianwangle.app.ACTION_DAILY_REMINDER";
    public static final String ACTION_DEADLINE = "com.chadianwangle.app.ACTION_DEADLINE_REMINDER";
    public static final String PREFS_NAME = "chadianwangle_v4";
    public static final String KEY_STATE = "app_state_json";

    private static final int DAILY_REQ_CODE = 10000;
    private static final int DEADLINE_BASE_CODE = 10001;
    private static final int MAX_DEADLINE_ALARMS = 16;

    private static class UpcomingTask {
        String title;
        String course;
        String type;
        long triggerMs;
        long dueMs;
    }

    public static void rescheduleFromPrefs(Context context) {
        SharedPreferences prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);
        String json = prefs.getString(KEY_STATE, "");
        rescheduleFromJson(context, json);
    }

    public static void rescheduleFromJson(Context context, String json) {
        AlarmManager am = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
        if (am == null) return;

        cancelAll(context, am);
        if (json == null || json.trim().isEmpty()) return;

        try {
            JSONObject root = new JSONObject(json);
            JSONObject settings = root.optJSONObject("settings");
            if (settings == null) return;

            String accepted = settings.optString("privacyAcceptedVersion", "");
            if (accepted.isEmpty()) {
                return;
            }

            // 1. 每日提醒
            boolean dailyOn = settings.optBoolean("dailyReminderEnabled", true);
            if (dailyOn) {
                String timeStr = settings.optString("dailyReminderTime", "20:00");
                long nextDailyMs = computeNextDailyMs(timeStr);
                Intent dailyIntent = new Intent(context, ReminderReceiver.class);
                dailyIntent.setAction(ACTION_DAILY);
                PendingIntent pi = PendingIntent.getBroadcast(
                        context,
                        DAILY_REQ_CODE,
                        dailyIntent,
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
                );
                scheduleAlarm(am, nextDailyMs, pi);
            }

            // 2. 任务截止前提醒
            boolean deadlineOn = settings.optBoolean("deadlineReminderEnabled", true);
            int leadMinutes = Math.max(1, Math.min(10080, settings.optInt("reminderLeadMinutes", 60)));
            JSONArray tasks = root.optJSONArray("tasks");
            if (deadlineOn && tasks != null) {
                long now = System.currentTimeMillis();
                List<UpcomingTask> list = new ArrayList<>();
                for (int i = 0; i < tasks.length(); i++) {
                    JSONObject t = tasks.optJSONObject(i);
                    if (t == null) continue;
                    boolean done = t.optBoolean("done", false) || t.optInt("progress", 0) >= 100;
                    if (done) continue;
                    long dueMs = parseIsoMs(t.optString("dueAt", ""));
                    if (dueMs <= now) continue;
                    long triggerMs = dueMs - leadMinutes * 60_000L;
                    if (triggerMs <= now + 15_000L) {
                        // 已经进入提前窗口但尚未截止，不再重复补发旧闹钟
                        continue;
                    }
                    UpcomingTask ut = new UpcomingTask();
                    ut.title = t.optString("title", "学习任务");
                    ut.course = t.optString("course", "");
                    ut.type = t.optString("type", "任务");
                    ut.triggerMs = triggerMs;
                    ut.dueMs = dueMs;
                    list.add(ut);
                }
                Collections.sort(list, Comparator.comparingLong(a -> a.triggerMs));
                int count = Math.min(MAX_DEADLINE_ALARMS, list.size());
                for (int i = 0; i < count; i++) {
                    UpcomingTask ut = list.get(i);
                    Intent intent = new Intent(context, ReminderReceiver.class);
                    intent.setAction(ACTION_DEADLINE);
                    intent.putExtra("title", ut.title);
                    intent.putExtra("course", ut.course);
                    intent.putExtra("type", ut.type);
                    intent.putExtra("leadMinutes", leadMinutes);
                    PendingIntent pi = PendingIntent.getBroadcast(
                            context,
                            DEADLINE_BASE_CODE + i,
                            intent,
                            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
                    );
                    scheduleAlarm(am, ut.triggerMs, pi);
                }
            }
        } catch (Exception ignored) {
        }
    }

    private static void cancelAll(Context context, AlarmManager am) {
        Intent daily = new Intent(context, ReminderReceiver.class);
        daily.setAction(ACTION_DAILY);
        PendingIntent dailyPi = PendingIntent.getBroadcast(
                context, DAILY_REQ_CODE, daily, PendingIntent.FLAG_NO_CREATE | PendingIntent.FLAG_IMMUTABLE);
        if (dailyPi != null) {
            am.cancel(dailyPi);
            dailyPi.cancel();
        }
        for (int i = 0; i < MAX_DEADLINE_ALARMS; i++) {
            Intent dl = new Intent(context, ReminderReceiver.class);
            dl.setAction(ACTION_DEADLINE);
            PendingIntent pi = PendingIntent.getBroadcast(
                    context, DEADLINE_BASE_CODE + i, dl, PendingIntent.FLAG_NO_CREATE | PendingIntent.FLAG_IMMUTABLE);
            if (pi != null) {
                am.cancel(pi);
                pi.cancel();
            }
        }
    }

    private static void scheduleAlarm(AlarmManager am, long triggerMs, PendingIntent pi) {
        try {
            boolean canExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || am.canScheduleExactAlarms();
            if (canExact) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerMs, pi);
            } else {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerMs, pi);
            }
        } catch (SecurityException se) {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerMs, pi);
        } catch (Exception ignored) {
        }
    }

    private static long computeNextDailyMs(String hhmm) {
        int hour = 20, minute = 0;
        try {
            String[] parts = hhmm.split(":");
            if (parts.length >= 2) {
                hour = Math.max(0, Math.min(23, Integer.parseInt(parts[0].trim())));
                minute = Math.max(0, Math.min(59, Integer.parseInt(parts[1].trim())));
            }
        } catch (Exception ignored) {
        }
        Calendar cal = Calendar.getInstance();
        cal.set(Calendar.HOUR_OF_DAY, hour);
        cal.set(Calendar.MINUTE, minute);
        cal.set(Calendar.SECOND, 0);
        cal.set(Calendar.MILLISECOND, 0);
        if (cal.getTimeInMillis() <= System.currentTimeMillis() + 10_000L) {
            cal.add(Calendar.DAY_OF_MONTH, 1);
        }
        return cal.getTimeInMillis();
    }

    public static long parseIsoMs(String iso) {
        if (iso == null || iso.trim().isEmpty()) return -1L;
        String s = iso.trim();
        String[] patterns = new String[]{
                "yyyy-MM-dd'T'HH:mm:ss.SSSXXX",
                "yyyy-MM-dd'T'HH:mm:ssXXX",
                "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
                "yyyy-MM-dd'T'HH:mm:ss'Z'",
                "yyyy-MM-dd'T'HH:mm",
                "yyyy-MM-dd HH:mm"
        };
        for (String p : patterns) {
            try {
                SimpleDateFormat sdf = new SimpleDateFormat(p, Locale.US);
                if (p.endsWith("'Z'")) {
                    sdf.setTimeZone(TimeZone.getTimeZone("UTC"));
                }
                Date d = sdf.parse(s);
                if (d != null) return d.getTime();
            } catch (Exception ignored) {
            }
        }
        return -1L;
    }
}
