package com.mohammedemad333.avenelle

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

internal class VoiceBridge(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "avenelle/voice")
    private val main = Handler(Looper.getMainLooper())
    private val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val speechAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
        .build()
    private var permission: MethodChannel.Result? = null
    private var recognizer: SpeechRecognizer? = null
    private var recognitionId: Int? = null
    private var recognitionStarted = false
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var ttsAttempt = 0
    private var closed = false
    private val ttsWaiters = mutableListOf<(TextToSpeech?) -> Unit>()
    private var speechId: Int? = null
    private var focusRequest: AudioFocusRequest? = null
    private var legacyFocus: AudioManager.OnAudioFocusChangeListener? = null
    var foreground = false

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "permission" -> requestPermission(result)
            "supportsRecognition" -> result.success(supportsRecognition())
            "listen" -> listen(call, result)
            "finishListening" -> {
                if (recognitionStarted) {
                    try {
                        recognizer?.stopListening()
                    } catch (_: RuntimeException) {
                        endRecognition("error", "voiceError")
                    }
                } else {
                    endRecognition("interrupted")
                }
                result.success(null)
            }
            "cancelRecognition" -> {
                endRecognition()
                result.success(null)
            }
            "voices" -> withTts { engine ->
                if (engine == null) fail(result, "voiceUnsupported")
                else result.success(localVoices(engine, call.language()).map {
                    mapOf("id" to it.name, "language" to it.locale.toLanguageTag(),
                        "label" to "${it.locale.getDisplayName(it.locale)} · ${it.name}")
                })
            }
            "speak" -> speak(call, result)
            "stopSpeech" -> {
                endSpeech()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun requestPermission(result: MethodChannel.Result) {
        when {
            !foreground -> fail(result, "voiceInterrupted")
            activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED ->
                result.success(true)
            permission != null -> fail(result, "voiceBusy")
            else -> {
                permission = result
                activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), MICROPHONE_REQUEST)
            }
        }
    }

    fun permissionResult(code: Int, results: IntArray) {
        if (code != MICROPHONE_REQUEST) return
        val pending = permission
        permission = null
        pending?.success(results.firstOrNull() == PackageManager.PERMISSION_GRANTED)
    }

    private fun supportsRecognition(): Boolean =
        Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)

    private fun recognitionIntent(language: String) = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
        .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)

    private fun listen(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Int>("id")
        if (id == null || call.language() !in LANGUAGES) return fail(result, "voiceLanguage")
        if (!foreground) return fail(result, "voiceInterrupted")
        if (recognitionId != null || speechId != null) return fail(result, "voiceBusy")
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED)
            return fail(result, "voiceDenied")
        if (Build.VERSION.SDK_INT < 31 || !supportsRecognition()) return fail(result, "voiceUnsupported")

        val service = try {
            SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
        } catch (_: RuntimeException) {
            return fail(result, "voiceUnsupported")
        }
        recognizer = service
        recognitionId = id
        val requested = call.language()
        try {
            service.setRecognitionListener(listener(id))
            if (Build.VERSION.SDK_INT >= 33) {
                service.checkRecognitionSupport(recognitionIntent(requested), activity.mainExecutor,
                    object : RecognitionSupportCallback {
                        override fun onSupportResult(support: RecognitionSupport) {
                            if (recognitionId != id) return
                            val installed = support.installedOnDeviceLanguages
                            val candidate = installed.firstOrNull { it.equals(requested, ignoreCase = true) }
                                ?: installed.firstOrNull { sameLanguage(it, requested) }
                            if (candidate == null) endRecognition("error", "voiceLanguage")
                            else beginListening(service, candidate)
                        }

                        override fun onError(error: Int) {
                            if (recognitionId == id) endRecognition("error", recognitionError(error))
                        }
                    })
            } else {
                beginListening(service, requested)
            }
        } catch (_: RuntimeException) {
            endRecognition("error", "voiceError")
        }
        result.success(null)
    }

    private fun beginListening(service: SpeechRecognizer, language: String) {
        if (!foreground) {
            endRecognition("interrupted")
            return
        }
        try {
            recognitionStarted = true
            service.startListening(recognitionIntent(language))
        } catch (_: RuntimeException) {
            endRecognition("error", "voiceError")
        }
    }

    private fun listener(id: Int) = object : RecognitionListener {
        override fun onReadyForSpeech(params: Bundle?) {
            if (recognitionId == id) send(id, "listening")
        }

        override fun onBeginningOfSpeech() = Unit
        override fun onRmsChanged(rmsdB: Float) = Unit
        override fun onBufferReceived(buffer: ByteArray?) = Unit
        override fun onEndOfSpeech() {
            if (recognitionId == id) send(id, "transcribing")
        }
        override fun onError(error: Int) {
            // Only the numeric code is logged, never audio or text.
            Log.i("AvenelleVoice", "recognition error $error")
            if (recognitionId == id) endRecognition("error", recognitionError(error))
        }
        override fun onResults(results: Bundle?) {
            if (recognitionId != id) return
            val text = transcript(results)
            if (text.isBlank()) endRecognition("error", "voiceNoMatch")
            else endRecognition("finalText", text)
        }
        override fun onPartialResults(partialResults: Bundle?) {
            if (recognitionId == id) send(id, "partial", transcript(partialResults))
        }
        override fun onEvent(eventType: Int, params: Bundle?) = Unit
    }

    private fun transcript(results: Bundle?): String =
        results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
            ?.take(4000).orEmpty()

    private fun recognitionError(code: Int): String = when (code) {
        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "voiceDenied"
        SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED, SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> "voiceLanguage"
        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "voiceOffline"
        SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "voiceNoMatch"
        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "voiceBusy"
        SpeechRecognizer.ERROR_CANNOT_CHECK_SUPPORT -> "voiceUnsupported"
        else -> "voiceError"
    }

    private fun endRecognition(event: String? = null, value: String = "") {
        val id = recognitionId
        val service = recognizer
        recognizer = null
        recognitionId = null
        recognitionStarted = false
        try {
            if (event != "finalText") service?.cancel()
        } catch (_: RuntimeException) {
            // Service death can race with teardown.
        } finally {
            try {
                service?.destroy()
            } catch (_: RuntimeException) {
                // The Android service is already disconnected.
            }
        }
        if (id != null && event != null) send(id, event, value)
    }

    private fun withTts(onReady: (TextToSpeech?) -> Unit) {
        if (closed) return onReady(null)
        if (ttsReady) return onReady(tts)
        ttsWaiters.add(onReady)
        if (tts != null) return
        val attempt = ++ttsAttempt
        try {
            tts = TextToSpeech(activity.applicationContext) { status ->
                main.post {
                    if (closed || attempt != ttsAttempt) return@post
                    val engine = tts
                    if (status == TextToSpeech.SUCCESS && engine != null) configureTts(engine)
                    drainTts(if (ttsReady) engine else null)
                }
            }
            main.postDelayed({
                if (!closed && !ttsReady && attempt == ttsAttempt) {
                    ++ttsAttempt
                    drainTts(null)
                }
            }, 8000)
        } catch (_: RuntimeException) {
            drainTts(null)
        }
    }

    private fun configureTts(engine: TextToSpeech) {
        ttsReady = engine.setAudioAttributes(speechAttributes) == TextToSpeech.SUCCESS &&
            engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(id: String?) {
                    main.post {
                        val current = speechId
                        if (current != null && id == current.toString()) send(current, "speechStarted")
                    }
                }
                override fun onDone(id: String?) = speechEnded(id, "speechDone")
                override fun onStop(id: String?, interrupted: Boolean) = speechEnded(id, "interrupted")
                @Deprecated("Android requires the legacy callback")
                override fun onError(id: String?) = speechEnded(id, "error", "voiceError")
                override fun onError(id: String?, code: Int) = speechEnded(
                    id, "error", if (code == TextToSpeech.ERROR_NETWORK ||
                        code == TextToSpeech.ERROR_NETWORK_TIMEOUT) "voiceOffline" else "voiceError"
                )
            }) == TextToSpeech.SUCCESS
    }

    private fun drainTts(engine: TextToSpeech?) {
        val waiters = ttsWaiters.toList()
        ttsWaiters.clear()
        if (engine == null) {
            tts?.shutdown()
            tts = null
        }
        waiters.forEach { it(engine) }
    }

    private fun localVoices(engine: TextToSpeech, language: String): List<Voice> =
        engine.voices.orEmpty().filter {
            !it.isNetworkConnectionRequired &&
                it.features?.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) != true &&
                sameLanguage(it.locale.toLanguageTag(), language)
        }.sortedWith(compareByDescending<Voice> { it.locale.toLanguageTag().equals(language, true) }
            .thenByDescending { it.quality }.thenBy { it.name })

    private fun speak(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Int>("id")
        val text = call.argument<String>("text").orEmpty()
        val language = call.language()
        val rate = call.argument<Double>("rate") ?: 1.0
        val pitch = call.argument<Double>("pitch") ?: 1.0
        if (id == null || language !in LANGUAGES) return fail(result, "voiceLanguage")
        if (text.isBlank() || text.length > TextToSpeech.getMaxSpeechInputLength() ||
            rate !in 0.5..1.5 || pitch !in 0.5..1.5) return fail(result, "voiceError")
        if (!foreground) return fail(result, "voiceInterrupted")
        if (recognitionId != null || speechId != null) return fail(result, "voiceBusy")
        speechId = id
        withTts { engine ->
            if (speechId != id || !foreground) return@withTts fail(result, "voiceInterrupted")
            val voices = engine?.let { localVoices(it, language) }.orEmpty()
            val requested = call.argument<String>("voice")
            val voice = if (requested == null) voices.firstOrNull() else voices.firstOrNull { it.name == requested }
            if (engine == null || voice == null) {
                endSpeech()
                return@withTts fail(result, if (engine == null) "voiceUnsupported" else "voiceLanguage")
            }
            if (!requestFocus(id)) {
                endSpeech()
                return@withTts fail(result, "voiceInterrupted")
            }
            if (engine.setVoice(voice) != TextToSpeech.SUCCESS ||
                engine.setSpeechRate(rate.toFloat()) != TextToSpeech.SUCCESS ||
                engine.setPitch(pitch.toFloat()) != TextToSpeech.SUCCESS ||
                engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, id.toString()) != TextToSpeech.SUCCESS) {
                endSpeech()
                return@withTts fail(result, "voiceError")
            }
            result.success(null)
        }
    }

    @Suppress("DEPRECATION")
    private fun requestFocus(id: Int): Boolean {
        val listener = AudioManager.OnAudioFocusChangeListener { change ->
            if (change < 0) main.post {
                if (speechId == id) endSpeech("interrupted")
            }
        }
        val status = if (Build.VERSION.SDK_INT >= 26) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                .setAudioAttributes(speechAttributes)
                .setWillPauseWhenDucked(true)
                .setOnAudioFocusChangeListener(listener, main)
                .build()
            focusRequest = request
            audio.requestAudioFocus(request)
        } else {
            legacyFocus = listener
            audio.requestAudioFocus(listener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
        }
        return status == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    private fun speechEnded(id: String?, event: String, value: String = "") {
        main.post {
            if (id == speechId?.toString() && speechId != null) endSpeech(event, value, stop = false)
        }
    }

    @Suppress("DEPRECATION")
    private fun endSpeech(event: String? = null, value: String = "", stop: Boolean = true) {
        val id = speechId
        speechId = null
        if (stop && id != null) tts?.stop()
        if (Build.VERSION.SDK_INT >= 26) focusRequest?.let { audio.abandonAudioFocusRequest(it) }
        else legacyFocus?.let { audio.abandonAudioFocus(it) }
        focusRequest = null
        legacyFocus = null
        if (id != null && event != null) send(id, event, value)
    }

    fun suspendAudio() {
        foreground = false
        endRecognition("interrupted")
        endSpeech("interrupted")
    }

    fun close() {
        suspendAudio()
        closed = true
        permission?.success(false)
        permission = null
        drainTts(null)
        channel.setMethodCallHandler(null)
    }

    private fun send(id: Int, type: String, value: String = "") {
        channel.invokeMethod("voiceEvent", mapOf("id" to id, "type" to type, "value" to value))
    }

    private fun MethodCall.language() = argument<String>("language").orEmpty()
    private fun sameLanguage(a: String, b: String) =
        Locale.forLanguageTag(a).language == Locale.forLanguageTag(b).language

    private fun fail(result: MethodChannel.Result, code: String) {
        result.error(code, null, null)
    }

    companion object {
        private const val MICROPHONE_REQUEST = 671
        private val LANGUAGES = setOf("ar-SA", "en-US")
    }
}
