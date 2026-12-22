package com.chadianwangle.app;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;

import org.json.JSONArray;
import org.json.JSONObject;

/**
 * 接收 AlarmManager 定时广播与开机自启广播，在后台展示本地通知并自动续期次日提醒。
 */
public class ReminderReceiver extends BroadcastReceiver {
    public static final String NOTIF_CHANNEL_ID = "chadian_reminders";

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null) return;
        String action = intent.getAction();
        if (Intent.ACTION_BOOT_COMPLETED.equals(action) || Intent.ACTION_MY_PACKAGE_REPLACED.equals(action)) {
            ReminderScheduler.rescheduleFromPrefs(context);
            AutoSyncJobService.restoreFromPrefs(context);
            return;
        }
        if (ReminderScheduler.ACTION_DAILY.equals(action)) {
            handleDailyReminder(context);
            ReminderScheduler.rescheduleFromPrefs(context);
        } else if (ReminderScheduler.ACTION_DEADLINE.equals(action)) {
            String title = intent.getStringExtra("title");
            String course = intent.getStringExtra("course");
            String type = intent.getStringExtra("type");
            int lead = intent.getIntExtra("leadMinutes", 60);
            String heading = (type != null && !type.isEmpty() ? "[" + type + "] " : "") + (title != null ? title : "任务即将截止");
            String body = (course != null && !course.isEmpty() ? course + " · " : "") + "将在约 " + lead + " 分钟后截止";
            postNotification(context, heading, body, (int) (System.currentTimeMillis() & 0x7fffffff));
        }
    }

    private void handleDailyReminder(Context context) {
        SharedPreferences prefs = context.getSharedPreferences(ReminderScheduler.PREFS_NAME, Context.MODE_PRIVATE);
        String json = prefs.getString(ReminderScheduler.KEY_STATE, "");
        int todo = 0;
        int overdue = 0;
        long now = System.currentTimeMillis();
        try {
            if (!json.isEmpty()) {
                JSONObject root = new JSONObject(json);
                JSONArray tasks = root.optJSONArray("tasks");
                if (tasks != null) {
                    for (int i = 0; i < tasks.length(); i++) {
                        JSONObject t = tasks.optJSONObject(i);
                        if (t == null) continue;
                        boolean done = t.optBoolean("done", false) || t.optInt("progress", 0) >= 100;
                        if (!done) {
                            todo++;
                            long due = ReminderScheduler.parseIsoMs(t.optString("dueAt", ""));
                            if (due > 0 && due < now) overdue++;
                        }
                    }
                }
            }
        } catch (Exception ignored) {
        }
        if (todo == 0) return;
        String title = overdue > 0
                ? "差点忘了 · 有 " + overdue + " 项任务已逾期"
                : "差点忘了 · 今日还有 " + todo + " 项待办";
        String body = "打开扇形卡堆转动旋钮，快速推进今天的作业与考试安排。";
        postNotification(context, title, body, 20001);
    }

    public static void ensureChannel(Context context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            NotificationChannel ch = new NotificationChannel(
                    NOTIF_CHANNEL_ID,
                    "任务与截止提醒",
                    NotificationManager.IMPORTANCE_DEFAULT
            );
            ch.setDescription("差点忘了学习任务、截止前提醒与后台同步通知");
            NotificationManager nm = context.getSystemService(NotificationManager.class);
            if (nm != null) nm.createNotificationChannel(ch);
        }
    }

    public static void postNotification(Context context, String title, String body, int id) {
        try {
            ensureChannel(context);
            Intent launch = new Intent(context, MainActivity.class);
            launch.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
            PendingIntent pi = PendingIntent.getActivity(
                    context, id, launch, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            Notification.Builder b = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                    ? new Notification.Builder(context, NOTIF_CHANNEL_ID)
                    : new Notification.Builder(context);
            b.setSmallIcon(R.drawable.ic_launcher)
                    .setContentTitle(title)
                    .setContentText(body)
                    .setContentIntent(pi)
                    .setAutoCancel(true);
            NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
            if (nm != null) nm.notify(id, b.build());
        } catch (Exception ignored) {
        }
    }
}
