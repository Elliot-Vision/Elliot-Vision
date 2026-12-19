package de.elliottvision.elliott_vision

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Runs in the app process. The headless engine only reads a snapshot. All
 * commits go to a separate inbox on the main thread, never the portfolio. */
class QuoteJob : JobService() {
    companion object {
        private const val JOB = 7024
        private const val CONTROL = "de.elliottvision/background"
        private const val WORK = "de.elliottvision/check"
        private var visible = false
        private var active: QuoteJob? = null

        private fun inbox(context: Context) =
            context.getSharedPreferences("ev_check_inbox", Context.MODE_PRIVATE)

        fun setVisible(value: Boolean) {
            visible = value
            if (value) active?.finish()
        }

        fun connect(context: Context, messenger: BinaryMessenger): MethodChannel {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            val prefs = inbox(context)
            return MethodChannel(messenger, CONTROL).apply {
                setMethodCallHandler { call, result ->
                    when (call.method) {
                        "pending" -> result.success(prefs.getString("book", null))
                        "ack" -> {
                            if (prefs.getString("book", null) == call.arguments) {
                                prefs.edit().remove("book").apply()
                            }
                            result.success(null)
                        }
                        "schedule" -> {
                            if (call.arguments != true) {
                                active?.finish()
                                scheduler.cancel(JOB)
                                result.success(true)
                            } else if (scheduler.getPendingJob(JOB) != null) {
                                result.success(true)
                            } else {
                                val job = JobInfo.Builder(JOB, ComponentName(context, QuoteJob::class.java))
                                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                                    .setPeriodic(15 * 60 * 1000L)
                                    .setPersisted(true)
                                    .build()
                                result.success(runCatching {
                                    scheduler.schedule(job) == JobScheduler.RESULT_SUCCESS
                                }.getOrDefault(false))
                            }
                        }
                        else -> result.notImplemented()
                    }
                }
            }
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var bridge: MethodChannel? = null
    private var job: JobParameters? = null
    private val timeout = Runnable { finish() }

    override fun onStartJob(params: JobParameters): Boolean {
        if (visible || active != null) return false
        job = params
        active = this
        try {
            val instance = FlutterEngine(applicationContext)
            engine = instance
            bridge = MethodChannel(instance.dartExecutor.binaryMessenger, WORK).apply {
                setMethodCallHandler { call, result ->
                    if (visible || job !== params) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    when (call.method) {
                        "input" -> result.success(listOf(filesDir.absolutePath, inbox(this@QuoteJob).getString("book", null)))
                        "done" -> {
                            val book = call.argument<String>("book")
                            // Save the new reference before sending any notification.
                            if (book != null && inbox(this@QuoteJob).edit().putString("book", book).commit()) {
                                val delivery = AlertDelivery(this@QuoteJob)
                                call.argument<List<Map<String,String>>>("alerts")?.forEach { alert ->
                                    delivery.show(alert.getValue("id"), alert.getValue("title"), alert.getValue("body"))
                                }
                            }
                            result.success(null)
                            handler.post { if (job === params) finish() }
                        }
                        else -> result.notImplemented()
                    }
                }
            }
            handler.postDelayed(timeout, 110000L)
            val bundle = FlutterInjector.instance().flutterLoader().findAppBundlePath()
            instance.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(bundle, "checkQuotes"))
            return true
        } catch (_: RuntimeException) {
            dispose()
            return false
        }
    }

    override fun onStopJob(params: JobParameters): Boolean {
        dispose()
        return false
    }

    private fun finish() {
        val params = job ?: return
        dispose()
        jobFinished(params, false)
    }

    private fun dispose() {
        handler.removeCallbacks(timeout)
        bridge?.setMethodCallHandler(null)
        bridge = null
        engine?.destroy()
        engine = null
        job = null
        if (active === this) active = null
    }
}
