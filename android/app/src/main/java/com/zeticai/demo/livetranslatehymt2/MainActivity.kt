package com.zeticai.demo.livetranslatehymt2

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Looper
import android.os.LocaleList
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import com.zeticai.mlange.core.model.llm.LLMModelMode
import com.zeticai.mlange.core.model.llm.ZeticMLangeLLMModel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.coroutines.EmptyCoroutineContext

private const val translationModelName = "SJ_zetic/Hy-MT2-1.8B"
private const val translationModelVersion = 1

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            MaterialTheme {
                val engine = remember { TranslationEngine(applicationContext) }
                val recognizer = remember { AndroidSpeechStreamingASR(applicationContext) }
                DisposableEffect(engine, recognizer) {
                    onDispose { recognizer.close(); engine.close() }
                }
                TranslateScreen(engine, recognizer)
            }
        }
    }
}

private data class Language(val code: String, val name: String, val nativeName: String)
private data class TranslationCard(val source: String, val translation: String)

private val translationLanguages = listOf(
    Language("ar", "Arabic", "العربية"), Language("bn", "Bengali", "বাংলা"), Language("my", "Burmese", "မြန်မာ"), Language("yue", "Cantonese", "廣東話"), Language("km", "Khmer", "ខ្មែរ"), Language("zh", "Chinese", "中文"), Language("zh-Hant", "Traditional Chinese", "繁體中文"), Language("cs", "Czech", "Čeština"), Language("nl", "Dutch", "Nederlands"), Language("en", "English", "English"), Language("fa", "Persian", "فارسی"), Language("tl", "Filipino", "Filipino"), Language("fr", "French", "Français"), Language("de", "German", "Deutsch"), Language("gu", "Gujarati", "ગુજરાતી"), Language("he", "Hebrew", "עברית"), Language("hi", "Hindi", "हिन्दी"), Language("id", "Indonesian", "Bahasa Indonesia"), Language("it", "Italian", "Italiano"), Language("ja", "Japanese", "日本語"), Language("kk", "Kazakh", "Қазақша"), Language("ko", "Korean", "한국어"), Language("ms", "Malay", "Bahasa Melayu"), Language("mr", "Marathi", "मराठी"), Language("mn", "Mongolian", "Монгол"), Language("pl", "Polish", "Polski"), Language("pt", "Portuguese", "Português"), Language("ru", "Russian", "Русский"), Language("es", "Spanish", "Español"), Language("ta", "Tamil", "தமிழ்"), Language("te", "Telugu", "తెలుగు"), Language("th", "Thai", "ไทย"), Language("bo", "Tibetan", "བོད་སྐད"), Language("tr", "Turkish", "Türkçe"), Language("uk", "Ukrainian", "Українська"), Language("ug", "Uyghur", "ئۇيغۇرچە"), Language("ur", "Urdu", "اردو"), Language("vi", "Vietnamese", "Tiếng Việt"),
)

@androidx.compose.runtime.Composable
private fun TranslateScreen(engine: TranslationEngine, recognizer: AndroidSpeechStreamingASR) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val deviceLocale = remember { LocaleList.getAdjustedDefault()[0] ?: Locale.getDefault() }
    val defaultSource = remember { appLanguageFor(deviceLocale) }
    val usedFallback = remember { !catalogueContains(deviceLocale) }
    var source by remember { mutableStateOf("") }
    var translation by remember { mutableStateOf("Your translation will appear here") }
    var status by remember { mutableStateOf(defaultLanguageStatus(defaultSource, usedFallback)) }
    var isListening by remember { mutableStateOf(false) }
    var partialJob by remember { mutableStateOf<Job?>(null) }
    var sourceIndex by remember { mutableIntStateOf(translationLanguages.indexOf(defaultSource).coerceAtLeast(0)) }
    var targetIndex by remember { mutableIntStateOf(translationLanguages.indexOfFirst { it.code == "ko" }) }
    var sourceMenu by remember { mutableStateOf(false) }
    var targetMenu by remember { mutableStateOf(false) }
    var isReviewingHistory by remember { mutableStateOf(false) }
    var pendingNewItemCount by remember { mutableIntStateOf(0) }
    val history = remember { mutableStateListOf<TranslationCard>() }
    val historyState = rememberLazyListState()
    val sourceLanguage = translationLanguages[sourceIndex]
    val targetLanguage = translationLanguages[targetIndex]
    val microphonePermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        status = if (granted) "Microphone access granted. Tap Start listening." else "Microphone access is required for live translation."
    }

    LaunchedEffect(history.size, isReviewingHistory) {
        if (!isReviewingHistory && history.isNotEmpty()) historyState.animateScrollToItem(history.lastIndex)
    }

    Column(
        modifier = Modifier.fillMaxSize().background(Color.White).systemBarsPadding().padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text("Translate", style = MaterialTheme.typography.headlineMedium, color = Color.Black)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            LanguageMenu("Speak", sourceLanguage, sourceMenu, { sourceMenu = true }, { sourceMenu = false }) { language ->
                sourceIndex = translationLanguages.indexOf(language)
                sourceMenu = false
                recognizer.stop()
                isListening = false
                source = ""
                status = "Speech language changed to ${language.name}."
            }
            LanguageMenu("Translate", targetLanguage, targetMenu, { targetMenu = true }, { targetMenu = false }) { language ->
                targetIndex = translationLanguages.indexOf(language)
                targetMenu = false
                engine.invalidatePartialTranslations()
                status = "Translation language changed to ${language.name}."
            }
        }
        Text("Speech recognition availability and on-device processing depend on this device and its installed services.", color = Color.DarkGray, fontSize = 12.sp)

        Card(modifier = Modifier.fillMaxWidth().heightIn(max = 220.dp)) {
            Column(Modifier.padding(16.dp).verticalScroll(rememberScrollState())) {
                Text("CURRENT TRANSLATION", fontSize = 12.sp, color = Color.DarkGray)
                Text(translation, fontSize = 28.sp, color = Color.Black, modifier = Modifier.padding(top = 8.dp))
            }
        }
        OutlinedTextField(
            value = source,
            onValueChange = { source = it },
            modifier = Modifier.fillMaxWidth().heightIn(min = 100.dp, max = 180.dp),
            label = { Text("Live source text") },
            supportingText = { Text("Android SpeechRecognizer updates this while listening.") },
        )
        Button(onClick = {
            if (isListening) {
                partialJob?.cancel(); recognizer.stop(); isListening = false; status = "Paused."
            } else if (ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                status = "Microphone access is required for live translation."
                microphonePermission.launch(Manifest.permission.RECORD_AUDIO)
            } else {
                isListening = true
                status = "Checking ${sourceLanguage.name} speech recognition…"
                recognizer.start(
                    language = sourceLanguage,
                    onSupport = { supported ->
                        status = if (supported) "Listening in ${sourceLanguage.name}." else "${sourceLanguage.name} is not supported by this device's speech service."
                        if (!supported) isListening = false
                    },
                    onPartial = { partial ->
                        source = partial
                        partialJob?.cancel()
                        partialJob = scope.launch {
                            delay(500)
                            if (source == partial) engine.translatePartial(partial, targetLanguage)?.onSuccess {
                                translation = it; status = "Listening — current translation updated."
                            }?.onFailure { status = "Translation failed: ${it.localizedMessage}" }
                        }
                    },
                    onConfirmed = { confirmed ->
                        partialJob?.cancel(); engine.invalidatePartialTranslations(); source = confirmed
                        translateConfirmed(engine, scope, confirmed, targetLanguage) { result -> result.onSuccess {
                            translation = it; history.add(TranslationCard(confirmed, it)); if (isReviewingHistory) pendingNewItemCount += 1; status = "Listening — translation updated."
                        }.onFailure { status = "Translation failed: ${it.localizedMessage}" } }
                    },
                    onError = { message -> isListening = false; status = message },
                )
            }
        }) { Text(if (isListening) "Pause listening" else "Start listening") }
        Text(status, color = Color.DarkGray, maxLines = 2, overflow = TextOverflow.Ellipsis)

        Row(Modifier.fillMaxWidth()) {
            Text("RECENT TRANSLATIONS", fontSize = 12.sp, color = Color.DarkGray)
            Spacer(Modifier.weight(1f))
            if (pendingNewItemCount > 0) Button(onClick = { isReviewingHistory = false; pendingNewItemCount = 0 }) { Text("New: $pendingNewItemCount") }
        }
        LazyColumn(state = historyState, modifier = Modifier.fillMaxWidth().weight(1f).pointerInput(Unit) { detectDragGestures { _, _ -> isReviewingHistory = true } }, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(history.size) { index ->
                val item = history[index]
                Card(Modifier.fillMaxWidth()) { Column(Modifier.padding(12.dp)) {
                    Text(item.translation, fontSize = 18.sp, color = Color.Black)
                    Text(item.source, modifier = Modifier.padding(top = 4.dp), fontSize = 14.sp, color = Color.DarkGray)
                } }
            }
        }
    }
}

@androidx.compose.runtime.Composable
private fun LanguageMenu(label: String, selected: Language, expanded: Boolean, onOpen: () -> Unit, onDismiss: () -> Unit, onSelect: (Language) -> Unit) {
    Column {
        Button(onClick = onOpen) { Text("$label: ${selected.nativeName}") }
        DropdownMenu(expanded = expanded, onDismissRequest = onDismiss) {
            translationLanguages.forEach { language -> DropdownMenuItem(text = { Text("${language.nativeName} · ${language.name}") }, onClick = { onSelect(language) }) }
        }
    }
}

private fun catalogueContains(locale: Locale) = translationLanguages.any { it.code == locale.toLanguageTag() || it.code == locale.language }
private fun appLanguageFor(locale: Locale): Language = translationLanguages.firstOrNull { it.code == locale.toLanguageTag() || it.code == locale.language } ?: translationLanguages.first { it.code == "en" }
private fun defaultLanguageStatus(language: Language, usedFallback: Boolean) = if (usedFallback) "Device language is outside the app catalogue; speak language falls back to English." else "Speak language defaults to device language: ${language.name}."

private fun translateConfirmed(engine: TranslationEngine, scope: CoroutineScope, source: String, target: Language, onResult: (Result<String>) -> Unit) {
    scope.launch { onResult(engine.translateConfirmed(source, target)) }
}

private class AndroidSpeechStreamingASR(private val context: Context) : RecognitionListener {
    private var recognizer: SpeechRecognizer? = null
    private val handler = android.os.Handler(Looper.getMainLooper())
    private var listeningIntent: Intent? = null
    private var active = false
    private var session = 0L
    private var onPartial: ((String) -> Unit)? = null
    private var onConfirmed: ((String) -> Unit)? = null
    private var onErrorMessage: ((String) -> Unit)? = null

    fun start(language: Language, onSupport: (Boolean) -> Unit, onPartial: (String) -> Unit, onConfirmed: (String) -> Unit, onError: (String) -> Unit) {
        active = true
        val requestedSession = ++session
        this.onPartial = onPartial; this.onConfirmed = onConfirmed; onErrorMessage = onError
        if (!SpeechRecognizer.isRecognitionAvailable(context)) { onError("Speech recognition is unavailable on this device."); return }
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, language.code)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        }
        listeningIntent = intent
        recognizer?.destroy()
        val requestedRecognizer = SpeechRecognizer.createSpeechRecognizer(context).also { it.setRecognitionListener(this) }
        recognizer = requestedRecognizer
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            recognizer?.checkRecognitionSupport(intent, context.mainExecutor, object : RecognitionSupportCallback {
                override fun onSupportResult(recognitionSupport: RecognitionSupport) {
                    guardCurrentSession(requestedSession, requestedRecognizer) {
                        onSupport(true)
                        requestedRecognizer.startListening(intent)
                    }
                }
                override fun onError(error: Int) {
                    guardCurrentSession(requestedSession, requestedRecognizer) { onSupport(false) }
                }
            })
        } else {
            onSupport(true); recognizer?.startListening(intent)
        }
    }

    fun stop() { active = false; session += 1; handler.removeCallbacksAndMessages(null); recognizer?.stopListening() }
    fun close() { stop(); recognizer?.destroy(); recognizer = null }
    override fun onReadyForSpeech(params: Bundle?) = Unit
    override fun onBeginningOfSpeech() = Unit
    override fun onRmsChanged(rmsdB: Float) = Unit
    override fun onBufferReceived(buffer: ByteArray?) = Unit
    override fun onEndOfSpeech() = Unit
    override fun onError(error: Int) { active = false; onErrorMessage?.invoke("Speech recognition error ($error). Try again.") }
    override fun onResults(results: Bundle?) {
        resultText(results)?.let { onConfirmed?.invoke(it) }
        if (active) handler.postDelayed({ listeningIntent?.let { recognizer?.startListening(it) } }, 200)
    }
    override fun onPartialResults(partialResults: Bundle?) { resultText(partialResults)?.let { onPartial?.invoke(it) } }
    override fun onEvent(eventType: Int, params: Bundle?) = Unit
    private fun resultText(bundle: Bundle?): String? = bundle?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim()?.takeIf { it.isNotEmpty() }
    private fun guardCurrentSession(requestedSession: Long, requestedRecognizer: SpeechRecognizer, action: () -> Unit) {
        if (active && session == requestedSession && recognizer === requestedRecognizer) action()
    }
}

private class TranslationEngine(private val context: Context) {
    private var model: ZeticMLangeLLMModel? = null
    private val modelDispatcher = Executors.newSingleThreadExecutor { Thread(it, "live-translate-hymt2") }.asCoroutineDispatcher()
    private val partialVersion = AtomicLong(0)
    private val closed = AtomicBoolean(false)
    fun invalidatePartialTranslations() { partialVersion.incrementAndGet() }
    suspend fun translatePartial(source: String, target: Language): Result<String>? {
        val version = partialVersion.incrementAndGet()
        return withContext(modelDispatcher) { runCatching { translateLocked(source, target) }.takeIf { version == partialVersion.get() } }
    }
    suspend fun translateConfirmed(source: String, target: Language): Result<String> = withContext(modelDispatcher) { runCatching { translateLocked(source, target) } }
    private fun translateLocked(source: String, target: Language): String {
        check(!closed.get()) { "Translation engine is closed." }
        require(BuildConfig.MLANGE_PERSONAL_KEY.isNotBlank()) { "Set MLANGE_PERSONAL_KEY in ~/.gradle/gradle.properties." }
        val loaded = model ?: ZeticMLangeLLMModel(context, BuildConfig.MLANGE_PERSONAL_KEY, translationModelName, translationModelVersion, LLMModelMode.RUN_AUTO).also { model = it }
        loaded.cleanUp()
        check(loaded.run("Translate the following text into ${target.name}. Only output the translation.\n\n$source").status == 0) { "Translation model rejected the request." }
        return buildString { while (length < 4_000) { val token = loaded.waitForNextToken(); if (token.status != 0 || token.isFinal || token.token.isEmpty()) break; append(token.token) } }.trim().ifEmpty { error("Translation model returned no text.") }
    }
    fun close() { if (closed.compareAndSet(false, true)) modelDispatcher.dispatch(EmptyCoroutineContext, Runnable { runCatching { model?.deinit() }; model = null; modelDispatcher.close() }) }
}
