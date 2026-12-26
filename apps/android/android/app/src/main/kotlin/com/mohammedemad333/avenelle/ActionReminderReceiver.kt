package com.mohammedemad333.avenelle

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import org.json.JSONObject
import java.util.concurrent.Executors

class ActionReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        val application = context.applicationContext
        worker.execute {
            try {
                if (intent.action == Intent.ACTION_BOOT_COMPLETED ||
                    intent.action == ActionReminders.EXACT_ALLOWED) ActionReminders.restore(application)
                else if (intent.action == ActionReminders.DUE) {
                    intent.data?.lastPathSegment?.let { ActionReminders.deliver(application, it) }
                }
            } finally {
                pending.finish()
            }
        }
    }

    private companion object {
        val worker = Executors.newSingleThreadExecutor()
    }
}

/** Keys of reminders that are over, oldest first. */
internal fun finishedReminders(rows: Map<String, *>): List<String> =
    rows.mapNotNull { (key, raw) ->
        val row = JSONObject(raw as String)
        if (row.getString("status") in setOf("pending", "delivering")) null else key to row.getLong("at")
    }.sortedBy { it.second }.map { it.first }

/** The title is needed here only until the reminder is over. */
private fun JSONObject.withoutLabel(): JSONObject = apply { remove("label") }

internal object ActionReminders {
    const val DUE = "com.mohammedemad333.avenelle.ACTION_REMINDER"
    const val EXACT_ALLOWED = "android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED"
    private const val CHANNEL = "avenelle_reminders"
    private const val YEAR_MS = 366L * 24 * 60 * 60 * 1000

    private fun store(context: Context) = context.getSharedPreferences("action_reminders", Context.MODE_PRIVATE)
    private fun manager(context: Context) = requireNotNull(context.getSystemService(NotificationManager::class.java))
    private fun alarm(context: Context) = requireNotNull(context.getSystemService(AlarmManager::class.java))
    private fun key(owner: String, id: String): String {
        require(actionUuid.matches(owner) && actionUuid.matches(id))
        return "$owner.$id"
    }

    fun allowed(context: Context): Boolean {
        val notifications = manager(context)
        return (Build.VERSION.SDK_INT < 33 ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) &&
            notifications.areNotificationsEnabled() &&
            (Build.VERSION.SDK_INT < 26 ||
                notifications.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)
    }

    private fun intent(context: Context, key: String) = PendingIntent.getBroadcast(
        context, 0, Intent(context, ActionReminderReceiver::class.java).setAction(DUE)
            .setData(Uri.Builder().scheme("avenelle-reminder").authority("due").appendPath(key).build()),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun write(context: Context, key: String, row: JSONObject) {
        check(store(context).edit().putString(key, row.toString()).commit())
    }

    /** Whether Android lets reminders arrive on time instead of a few minutes late. */
    fun exact(context: Context): Boolean =
        Build.VERSION.SDK_INT < 31 || alarm(context).canScheduleExactAlarms()

    private fun arm(context: Context, key: String, at: Long) {
        if (exact(context)) {
            try {
                alarm(context).setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent(context, key))
                return
            } catch (_: SecurityException) {
                // The permission was withdrawn meanwhile: a late reminder beats none.
            }
        }
        alarm(context).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent(context, key))
    }

    /** Makes room when full: finished rows would otherwise block new reminders for good. */
    private fun dropFinished(context: Context) {
        val rows = store(context).all
        if (rows.size < 150) return
        val edit = store(context).edit()
        finishedReminders(rows).take(50).forEach { edit.remove(it) }
        check(edit.commit())
    }

    @Synchronized fun schedule(context: Context, owner: String, id: String, at: Long, label: String, arabic: Boolean): String {
        val now = System.currentTimeMillis()
        require(at > now && at <= now + YEAR_MS && label.isNotBlank() && label.length <= 240 && allowed(context))
        val key = key(owner, id)
        val existing = store(context).getString(key, null)
        if (existing == null) {
            dropFinished(context)
            check(store(context).all.size < 150)
        }
        val row = JSONObject().put("at", at).put("label", label).put("arabic", arabic).put("status", "pending")
        write(context, key, row)
        try {
            arm(context, key, at)
        } catch (error: Exception) {
            write(context, key, row.put("status", "failed"))
            throw error
        }
        return "scheduled"
    }

    @Synchronized fun cancel(context: Context, owner: String, id: String): String {
        val key = key(owner, id)
        val value = store(context).getString(key, null) ?: throw NoSuchElementException()
        write(context, key, JSONObject(value).put("status", "cancelled").withoutLabel())
        alarm(context).cancel(intent(context, key))
        manager(context).cancel(key, 1)
        return "cancelled"
    }

    @Synchronized fun revoke(context: Context, owner: String): String {
        val preferences = store(context)
        val rows = preferences.all.filterKeys { it.startsWith("$owner.") }
        val edit = preferences.edit()
        for ((key, value) in rows) {
            edit.putString(key, JSONObject(value as String).put("status", "cancelled").withoutLabel().toString())
        }
        check(edit.commit())
        for (key in rows.keys) {
            alarm(context).cancel(intent(context, key))
            manager(context).cancel(key, 1)
        }
        return "cancelled"
    }

    @Synchronized fun list(context: Context, owner: String): List<Map<String, Any>> =
        store(context).all.filterKeys { it.startsWith("$owner.") }.map { (key, raw) ->
            val row = JSONObject(raw as String)
            mapOf("id" to key.substringAfter('.'), "at" to row.getLong("at"), "status" to row.getString("status"))
        }.sortedBy { it["at"] as Long }

    @Synchronized fun restore(context: Context) {
        for ((key, raw) in store(context).all) {
            runCatching {
                val row = JSONObject(raw as String)
                if (row.getString("status") == "pending") arm(context, key, row.getLong("at"))
            }
        }
    }

    @Synchronized fun deliver(context: Context, key: String) {
        runCatching {
            val value = store(context).getString(key, null) ?: return
            val row = JSONObject(value)
            if (row.getString("status") != "pending" || row.getLong("at") > System.currentTimeMillis()) return
            if (!allowed(context)) {
                write(context, key, row.put("status", "permission_denied").withoutLabel())
                return
            }
            // Claim before posting. An interrupted delivery is visible and is never blindly retried.
            write(context, key, row.put("status", "delivering"))
            val manager = manager(context)
            val arabic = row.getBoolean("arabic")
            val generic = if (arabic) "تذكير من أفينيل" else "Avenelle reminder"
            // Reminders saved before titles were kept here have none.
            val label = row.optString("label").ifBlank { null }
            val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            if (Build.VERSION.SDK_INT >= 26) {
                manager.createNotificationChannel(NotificationChannel(CHANNEL, "Avenelle reminders", NotificationManager.IMPORTANCE_DEFAULT))
            }
            fun builder(title: String) = (if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, CHANNEL)
                else @Suppress("DEPRECATION") Notification.Builder(context))
                .setContentTitle(title).setSmallIcon(android.R.drawable.ic_popup_reminder)
                .setContentIntent(open).setAutoCancel(true)
            val shown = builder(label ?: generic).setVisibility(Notification.VISIBILITY_PRIVATE)
                // Shown instead on a lock screen that hides private content.
                .setPublicVersion(builder(generic).build())
            if (label != null) {
                shown.setContentText(generic).setStyle(Notification.BigTextStyle().setBigContentTitle(label).bigText(generic))
            }
            manager.notify(key, 1, shown.build())
            write(context, key, row.put("status", "posted").withoutLabel())
        }
    }
}
