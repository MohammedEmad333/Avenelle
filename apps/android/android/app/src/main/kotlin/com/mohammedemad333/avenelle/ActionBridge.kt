package com.mohammedemad333.avenelle

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.URI
import java.util.concurrent.Executors

internal val actionUuid = Regex("[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}")

internal fun checkedHttps(value: String): URI {
    require(value.length in 9..2048 && value.startsWith("https://") &&
        value.all { it.code in 33..126 && it != '\\' })
    val uri = URI(value)
    require(uri.host != null && uri.host.matches(Regex("[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?")) &&
        uri.userInfo == null && uri.port in listOf(-1, 443))
    return uri
}

internal class ActionBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "avenelle/actions")
    private val io = Executors.newSingleThreadExecutor()
    private var permission: MethodChannel.Result? = null
    @Volatile var foreground = false

    init {
        channel.setMethodCallHandler(::handle)
        io.execute { ActionReminders.restore(activity.applicationContext) }
    }

    private fun launcher() = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)

    private fun apps(): Map<String, String> =
        activity.packageManager.queryIntentActivities(launcher(), 0)
            .mapNotNull { result ->
                val info = result.activityInfo
                if (!info.enabled || !info.exported || !info.applicationInfo.enabled ||
                    info.packageName == activity.packageName) null
                else ComponentName(info.packageName, info.name).flattenToShortString() to
                    result.loadLabel(activity.packageManager).toString()
                        .filterNot { Character.isISOControl(it) || Character.getType(it) == Character.FORMAT.toInt() }
                        .take(120)
            }.sortedBy { it.second }.take(250).toMap()

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (!foreground) {
            result.error("inactive", null, null)
            return
        }
        try {
            when (call.method) {
                "apps.list" -> result.success(apps())
                "apps.open" -> {
                    val target = requireNotNull(call.argument<String>("target"))
                    require(target.length <= 256)
                    val component = ComponentName.unflattenFromString(target)
                        ?: throw IllegalArgumentException()
                    if (target !in apps()) throw ActivityNotFoundException()
                    activity.startActivity(launcher().setComponent(component).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    result.success("handoff")
                }
                "web.open" -> {
                    val target = checkedHttps(requireNotNull(call.argument<String>("target")))
                    activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(target.toASCIIString()))
                        .addCategory(Intent.CATEGORY_BROWSABLE))
                    result.success("handoff")
                }
                "notifications.request" -> {
                    if (ActionReminders.allowed(activity)) result.success(true)
                    else if (Build.VERSION.SDK_INT >= 33 && permission == null &&
                        activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        permission = result
                        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7331)
                    } else result.success(false)
                }
                "reminders.exact" -> result.success(ActionReminders.exact(activity))
                "reminders.allowExact" -> {
                    if (Build.VERSION.SDK_INT >= 31) {
                        activity.startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                            Uri.fromParts("package", activity.packageName, null)))
                    }
                    result.success("handoff")
                }
                "reminders.list", "reminders.set", "reminders.cancel", "reminders.revoke" -> {
                    val owner = requireNotNull(call.argument<String>("owner"))
                    require(actionUuid.matches(owner))
                    io.execute {
                        val response = runCatching {
                            check(foreground)
                            when (call.method) {
                                "reminders.list" -> ActionReminders.list(activity, owner)
                                "reminders.set" -> {
                                    val id = requireNotNull(call.argument<String>("id"))
                                    val at = requireNotNull(call.argument<Number>("at")).toLong()
                                    val label = requireNotNull(call.argument<String>("label"))
                                    ActionReminders.schedule(activity, owner, id, at, label, call.argument<Boolean>("arabic") == true)
                                }
                                "reminders.cancel" -> {
                                    val id = requireNotNull(call.argument<String>("id"))
                                    ActionReminders.cancel(activity, owner, id)
                                }
                                else -> ActionReminders.revoke(activity, owner)
                            }
                        }
                        activity.runOnUiThread {
                            response.fold(result::success) {
                                result.error(if (it is NoSuchElementException) "unavailable" else "reminder_failed", null, null)
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        } catch (_: ActivityNotFoundException) {
            result.error("unavailable", null, null)
        } catch (_: SecurityException) {
            result.error("permission_denied", null, null)
        } catch (_: Exception) {
            result.error("invalid_action", null, null)
        }
    }

    fun permissionResult(code: Int) {
        if (code != 7331) return
        permission?.success(ActionReminders.allowed(activity))
        permission = null
    }

    fun close() {
        foreground = false
        permission?.success(false)
        permission = null
        channel.setMethodCallHandler(null)
        io.shutdown()
    }
}
