package de.elliottvision.elliott_vision

import com.google.firebase.crashlytics.FirebaseCrashlytics
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal fun installCrashReports(messenger: BinaryMessenger) {
    MethodChannel(messenger, "de.elliottvision/crash_reports").setMethodCallHandler { call, result ->
        if (call.method != "report") {
            result.notImplemented()
        } else {
            runCatching {
                val source = call.argument<String>("source")
                val type = call.argument<String>("type")
                val frames = call.argument<List<Map<String, Any>>>("frames").orEmpty()
                val event = IllegalStateException("$source / $type")
                if (frames.isNotEmpty()) {
                    event.stackTrace = frames.map {
                        StackTraceElement(
                            "elliott_vision", it["function"] as String,
                            it["file"] as String, (it["line"] as Number).toInt()
                        )
                    }.toTypedArray()
                }
                FirebaseCrashlytics.getInstance().recordException(event)
            }.onSuccess { result.success(null) }
             .onFailure { result.error("CRASH_REPORT", "Reporting unavailable", null) }
        }
    }
}
