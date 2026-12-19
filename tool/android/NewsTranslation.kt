package de.elliottvision.elliott_vision

import com.google.android.gms.tasks.Task
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.nl.languageid.LanguageIdentification
import com.google.mlkit.nl.languageid.LanguageIdentificationOptions
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.TranslatorOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Both recognition and translation run locally. Share one in-flight model
 * download across articles and avoid loading either engine at app startup. */
class NewsTranslation(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "de.elliottvision/news_translation")
    private val detector = lazy {
        LanguageIdentification.getClient(
            LanguageIdentificationOptions.Builder().setConfidenceThreshold(0.5f).build()
        )
    }
    private val translator = lazy {
        Translation.getClient(
            TranslatorOptions.Builder()
                .setSourceLanguage(TranslateLanguage.ENGLISH)
                .setTargetLanguage(TranslateLanguage.GERMAN)
                .build()
        )
    }
    private var download: Task<Void>? = null
    private var closed = false

    init {
        channel.setMethodCallHandler { call, result ->
            val title = call.arguments as? String
            when {
                call.method != "translate" -> result.notImplemented()
                title.isNullOrBlank() || title.length > 420 -> result.success(null)
                else -> translate(title, result)
            }
        }
    }

    private fun prepareModel(): Task<Void> {
        val existing = download
        if (existing != null && (!existing.isComplete || existing.isSuccessful)) {
            return existing
        }
        val conditions = DownloadConditions.Builder().requireWifi().build()
        return translator.value.downloadModelIfNeeded(conditions).also { download = it }
    }

    private fun translate(text: String, result: MethodChannel.Result) {
        try {
            detector.value.identifyLanguage(text)
                .onSuccessTask<String> { language ->
                    if (closed || language != "en") {
                        Tasks.forResult("")
                    } else {
                        prepareModel().onSuccessTask {
                            if (closed) Tasks.forCanceled<String>()
                            else translator.value.translate(text)
                        }
                    }
                }
                .addOnCompleteListener { task ->
                    if (!closed) {
                        if (task.isSuccessful) result.success(task.result.takeIf { it.isNotBlank() })
                        else result.error("unavailable", null, null)
                    }
                }
        } catch (_: RuntimeException) {
            result.error("unavailable", null, null)
        }
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        download = null
        if (translator.isInitialized()) translator.value.close()
        if (detector.isInitialized()) detector.value.close()
    }
}
