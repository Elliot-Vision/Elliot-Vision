package de.elliottvision.elliott_vision

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

open class ChartAlertActivity : FlutterActivity() {
    private companion object {
        const val BRIDGE = "de.elliottvision/chart_alerts"
        const val CHANNEL_ID = "chart_alerts"
        const val PERMISSION_REQUEST = 2017
        const val ALERT_ID = "chartAlertId"
    }

    private val manager by lazy { getSystemService(NOTIFICATION_SERVICE) as NotificationManager }
    private var permissionResult: MethodChannel.Result? = null
    private var channel: MethodChannel? = null
    private var listening = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BRIDGE).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeLaunchAlert" -> {
                        listening = true
                        result.success(consumeAlert(intent))
                    }
                    "requestPermission" -> requestAlertPermission(result)
                    "show" -> result.success(showAlert(call))
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        listening = false
        channel?.setMethodCallHandler(null)
        channel = null
        permissionResult?.success(false)
        permissionResult = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (listening) {
            consumeAlert(intent)?.let { channel?.invokeMethod("onTap", it) }
        }
    }

    private fun consumeAlert(intent: Intent): String? {
        val id = intent.getStringExtra(ALERT_ID) ?: return null
        intent.removeExtra(ALERT_ID)
        return id.takeIf { intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0 }
    }

    private fun requestAlertPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            if (permissionResult != null) {
                result.success(false)
                return
            }
            permissionResult = result
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), PERMISSION_REQUEST)
        } else {
            result.success(channelEnabled())
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == PERMISSION_REQUEST) {
            val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            permissionResult?.success(granted && channelEnabled())
            permissionResult = null
        }
    }

    private fun channelEnabled(): Boolean {
        if (!manager.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Chart-Hinweise", NotificationManager.IMPORTANCE_DEFAULT)
            )
            val channel = manager.getNotificationChannel(CHANNEL_ID) ?: return false
            return channel.importance != NotificationManager.IMPORTANCE_NONE
        }
        return true
    }

    @Suppress("DEPRECATION")
    private fun showAlert(call: MethodCall): Boolean {
        val id = call.argument<String>("alertId") ?: return false
        val title = call.argument<String>("title") ?: return false
        val body = call.argument<String>("body") ?: return false
        if (!channelEnabled()) return false

        // Android ignores extras when matching PendingIntents. Distinct actions
        // keep every notification tied to exactly one entry in the history.
        val tap = Intent(this, MainActivity::class.java).apply {
            action = "$packageName.CHART_ALERT.$id"
            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(ALERT_ID, id)
        }
        val pending = PendingIntent.getActivity(
            this, 0, tap, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        val notification = builder.setSmallIcon(R.drawable.ic_chart_alert)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(pending)
            .setOnlyAlertOnce(true)
            .setAutoCancel(true)
            .build()
        return try {
            manager.notify(id, 0, notification)
            true
        } catch (_: SecurityException) {
            // Permission may have been revoked between checking and posting.
            false
        }
    }
}
