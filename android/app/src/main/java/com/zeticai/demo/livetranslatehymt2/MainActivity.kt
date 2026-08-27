package com.zeticai.demo.livetranslatehymt2

import android.os.Bundle
import android.Manifest
import android.content.pm.PackageManager
import ai.moonshine.voice.MicTranscriber
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import androidx.activity.compose.setContent
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zeticai.mlange.core.model.llm.LLMModelMode
import com.zeticai.mlange.core.model.llm.ZeticMLangeLLMModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.Executors
import kotlin.coroutines.EmptyCoroutineContext

private const val translationModelName = "SJ_zetic/Hy-MT2-1.8B"
private const val translationModelVersion = 1

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            MaterialTheme {
                val engine = remember { TranslationEngine(applicationContext) }
                val transcriber = remember { MoonshineStreamingASR(applicationContext) }
                DisposableEffect(engine, transcriber) {
                    onDispose {
                        transcriber.close()
                        engine.close()
                    }
                }
                TranslateScreen(engine = engine, transcriber = transcriber)
            }
        }
    }
}

private data class Language(val code: String, val name: String, val nativeName: String)
private data class TranslationCard(val source: String, val translation: String)

private val translationLanguages = listOf(
    Language("ar", "Arabic", "العربية"), Language("bn", "Bengali", "বাংলা"),
    Language("my", "Burmese", "မြန်မာ"), Language("yue", "Cantonese", "廣東話"),
    Language("km", "Khmer", "ខ្មែរ"), Language("zh", "Chinese", "中文"),
    Language("zh-Hant", "Traditional Chinese", "繁體中文"), Language("cs", "Czech", "Čeština"),
    Language("nl", "Dutch", "Nederlands"), Language("en", "English", "English"),
    Language("fa", "Persian", "فارسی"), Language("tl", "Filipino", "Filipino"),
    Language("fr", "French", "Français"), Language("de", "German", "Deutsch"),
    Language("gu", "Gujarati", "ગુજરાતી"), Language("he", "Hebrew", "עברית"),
    Language("hi", "Hindi", "हिन्दी"), Language("id", "Indonesian", "Bahasa Indonesia"),
    Language("it", "Italian", "Italiano"), Language("ja", "Japanese", "日本語"),
    Language("kk", "Kazakh", "Қазақша"), Language("ko", "Korean", "한국어"),
    Language("ms", "Malay", "Bahasa Melayu"), Language("mr", "Marathi", "मराठी"),
    Language("mn", "Mongolian", "Монгол"), Language("pl", "Polish", "Polski"),
    Language("pt", "Portuguese", "Português"), Language("ru", "Russian", "Русский"),
    Language("es", "Spanish", "Español"), Language("ta", "Tamil", "தமிழ்"),
    Language("te", "Telugu", "తెలుగు"), Language("th", "Thai", "ไทย"),
    Language("bo", "Tibetan", "བོད་སྐད"), Language("tr", "Turkish", "Türkçe"),
    Language("uk", "Ukrainian", "Українська"), Language("ug", "Uyghur", "ئۇيغۇرچە"),
    Language("ur", "Urdu", "اردو"), Language("vi", "Vietnamese", "Tiếng Việt"),
)

@Suppress("LongMethod")
@androidx.compose.runtime.Composable
private fun TranslateScreen(
    engine: TranslationEngine,
    transcriber: MoonshineStreamingASR,
) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    var source by remember { mutableStateOf("") }
    var translation by remember { mutableStateOf("Your translation will appear here") }
    var status by remember { mutableStateOf("Ready for Moonshine Streaming ASR.") }
    var isListening by remember { mutableStateOf(false) }
    var partialTranslationJob by remember { mutableStateOf<Job?>(null) }
    var targetIndex by remember { mutableIntStateOf(translationLanguages.indexOfFirst { it.code == "ko" }) }
    var isTargetMenuOpen by remember { mutableStateOf(false) }
    var isReviewingHistory by remember { mutableStateOf(false) }
    var pendingNewItemCount by remember { mutableIntStateOf(0) }
    val history = remember { mutableStateListOf<TranslationCard>() }
    val historyState = rememberLazyListState()
    val target = translationLanguages[targetIndex]
    val microphonePermission = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { granted ->
        status = if (granted) {
            "Microphone access granted. Tap Start listening."
        } else {
            "Microphone access is required for live translation."
        }
    }

    LaunchedEffect(history.size, isReviewingHistory) {
        if (!isReviewingHistory && history.isNotEmpty()) {
            historyState.animateScrollToItem(history.lastIndex)
        }
    }

    Column(
        modifier = Modifier.fillMaxSize().padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text("Translate", style = MaterialTheme.typography.headlineMedium)
        Text("Speak: English · Translate: ${target.nativeName} · ${target.name}")
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Button(onClick = { isTargetMenuOpen = true }, enabled = !isListening) {
                Text("Change language")
            }
            DropdownMenu(expanded = isTargetMenuOpen, onDismissRequest = { isTargetMenuOpen = false }) {
                translationLanguages.forEachIndexed { index, language ->
                    DropdownMenuItem(
                        text = { Text("${language.nativeName} · ${language.name}") },
                        onClick = {
                            targetIndex = index
                            isTargetMenuOpen = false
                        },
                    )
                }
            }
            Text("${translationLanguages.size} Hy-MT2 languages", modifier = Modifier.padding(top = 12.dp))
        }

        Card(modifier = Modifier.fillMaxWidth().heightIn(max = 220.dp)) {
            Column(
                modifier = Modifier.padding(16.dp).verticalScroll(rememberScrollState()),
            ) {
                Text("CURRENT TRANSLATION", fontSize = 12.sp)
                Text(translation, fontSize = 28.sp, modifier = Modifier.padding(top = 8.dp))
            }
        }

        OutlinedTextField(
            value = source,
            onValueChange = { source = it },
            modifier = Modifier.fillMaxWidth().heightIn(min = 100.dp, max = 180.dp),
            label = { Text("Live source text") },
            supportingText = { Text("Moonshine Streaming ASR updates this while listening.") },
        )
        Button(onClick = {
            if (isListening) {
                isListening = false
                status = "Paused."
                scope.launch(Dispatchers.Default) { transcriber.stop() }
            } else if (ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.RECORD_AUDIO,
                ) != PackageManager.PERMISSION_GRANTED
            ) {
                status = "Microphone access is required for live translation."
                microphonePermission.launch(Manifest.permission.RECORD_AUDIO)
            } else {
                isListening = true
                status = "Loading Moonshine Streaming ASR…"
                startListening(
                    scope = scope,
                    transcriber = transcriber,
                    onPartial = { partial ->
                        source = partial
                        partialTranslationJob?.cancel()
                        partialTranslationJob = scope.launch {
                            delay(500)
                            if (source != partial) return@launch
                            status = "Translating current speech…"
                            engine.translatePartial(partial, target)?.onSuccess {
                                translation = it
                                status = "Listening — current translation updated."
                            }?.onFailure {
                                status = "Translation failed: ${it.localizedMessage}"
                            }
                        }
                    },
                    onConfirmed = { confirmed ->
                        partialTranslationJob?.cancel()
                        engine.invalidatePartialTranslations()
                        source = confirmed
                        status = "Translating confirmed speech…"
                        translateConfirmed(engine, scope, confirmed, target) { result ->
                            result.onSuccess {
                                translation = it
                                history.add(TranslationCard(confirmed, it))
                                if (isReviewingHistory) pendingNewItemCount += 1
                                status = "Listening — translation updated on device."
                            }.onFailure { status = "Translation failed: ${it.localizedMessage}" }
                        }
                    },
                    onProgress = { status = "Loading Moonshine ${it}%" },
                    onError = {
                        isListening = false
                        status = "Moonshine ASR failed: ${it.localizedMessage}"
                    },
                )
            }
        }) { Text(if (isListening) "Pause listening" else "Start listening") }
        Button(
            onClick = {
                if (source.isBlank()) return@Button
                engine.invalidatePartialTranslations()
                status = "Translating on device…"
                translateConfirmed(engine, scope, source, target) { result ->
                    result.onSuccess {
                        translation = it
                        history.add(TranslationCard(source, it))
                        if (isReviewingHistory) pendingNewItemCount += 1
                        status = "Translation updated on device."
                    }.onFailure { status = "Translation failed: ${it.localizedMessage}" }
                }
            },
            enabled = source.isNotBlank() && !engine.isMissingKey,
        ) { Text("Translate confirmed text") }
        Text(status, maxLines = 2, overflow = TextOverflow.Ellipsis)

        Row(modifier = Modifier.fillMaxWidth()) {
            Text("RECENT TRANSLATIONS", fontSize = 12.sp)
            Spacer(Modifier.weight(1f))
            if (pendingNewItemCount > 0) {
                Button(onClick = {
                    isReviewingHistory = false
                    pendingNewItemCount = 0
                }) { Text("New: $pendingNewItemCount") }
            }
        }
        LazyColumn(
            state = historyState,
            modifier = Modifier.fillMaxWidth().weight(1f)
                .pointerInput(Unit) { detectDragGestures { _, _ -> isReviewingHistory = true } },
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            items(history.size) { index ->
                val item = history[index]
                Card(modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.padding(12.dp)) {
                        Text(item.translation, fontSize = 18.sp)
                        Text(item.source, modifier = Modifier.padding(top = 4.dp), fontSize = 14.sp)
                    }
                }
            }
        }
    }
}

private fun startListening(
    scope: CoroutineScope,
    transcriber: MoonshineStreamingASR,
    onPartial: (String) -> Unit,
    onConfirmed: (String) -> Unit,
    onProgress: (Int) -> Unit,
    onError: (Throwable) -> Unit,
) {
    scope.launch(Dispatchers.Default) {
        runCatching {
            transcriber.start(
                onPartial = onPartial,
                onConfirmed = onConfirmed,
                onProgress = onProgress,
            )
        }.onFailure(onError)
    }
}

private class MoonshineStreamingASR(context: android.content.Context) {
    private var onPartial: ((String) -> Unit)? = null
    private var onConfirmed: ((String) -> Unit)? = null
    private var onProgress: ((Int) -> Unit)? = null
    private val transcriber = MicTranscriber(context)
        .language("en")
        .onText { text -> onPartial?.invoke(text) }
        .onLine { line -> line.text?.takeIf(String::isNotBlank)?.let { onConfirmed?.invoke(it) } }
        .onProgress { progress, _ -> onProgress?.invoke((progress * 100).toInt()) }

    fun start(
        onPartial: (String) -> Unit,
        onConfirmed: (String) -> Unit,
        onProgress: (Int) -> Unit,
    ) {
        this.onPartial = onPartial
        this.onConfirmed = onConfirmed
        this.onProgress = onProgress
        transcriber.load()
        transcriber.start()
    }

    fun stop() {
        transcriber.stop()
    }

    fun close() {
        transcriber.close()
    }
}

private fun translateConfirmed(
    engine: TranslationEngine,
    scope: CoroutineScope,
    source: String,
    target: Language,
    onResult: (Result<String>) -> Unit,
) {
    scope.launch {
        onResult(engine.translateConfirmed(source, target))
    }
}

private class TranslationEngine(private val context: android.content.Context) {
    private var model: ZeticMLangeLLMModel? = null
    private val modelDispatcher = Executors.newSingleThreadExecutor {
        Thread(it, "live-translate-hymt2")
    }.asCoroutineDispatcher()
    private val partialVersion = AtomicLong(0)
    private val closed = AtomicBoolean(false)
    val isMissingKey: Boolean get() = BuildConfig.MLANGE_PERSONAL_KEY.isBlank()

    fun invalidatePartialTranslations() {
        partialVersion.incrementAndGet()
    }

    suspend fun translatePartial(source: String, target: Language): Result<String>? {
        check(!closed.get()) { "Translation engine is closed." }
        val requestVersion = partialVersion.incrementAndGet()
        return withContext(modelDispatcher) {
                if (requestVersion != partialVersion.get()) return@withContext null
                val result = runCatching { translateLocked(source, target) }
                result.takeIf { requestVersion == partialVersion.get() }
        }
    }

    suspend fun translateConfirmed(source: String, target: Language): Result<String> {
        check(!closed.get()) { "Translation engine is closed." }
        return withContext(modelDispatcher) {
                runCatching { translateLocked(source, target) }
        }
    }

    private fun translateLocked(source: String, target: Language): String {
            require(!isMissingKey) { "Set MLANGE_PERSONAL_KEY in ~/.gradle/gradle.properties." }
            val loaded = model ?: ZeticMLangeLLMModel(
                context,
                BuildConfig.MLANGE_PERSONAL_KEY,
                translationModelName,
                translationModelVersion,
                LLMModelMode.RUN_AUTO,
            ).also { model = it }
            loaded.cleanUp()
            val prompt = "Translate the following text into ${target.name}. Only output the translation.\n\n$source"
            check(loaded.run(prompt).status == 0) { "Translation model rejected the request." }
            return buildString {
                while (length < 4_000) {
                    val token = loaded.waitForNextToken()
                    if (token.status != 0 || token.isFinal || token.token.isEmpty()) break
                    append(token.token)
                }
            }.trim().ifEmpty { error("Translation model returned no text.") }
    }

    fun close() {
        if (!closed.compareAndSet(false, true)) return
        modelDispatcher.dispatch(EmptyCoroutineContext, Runnable {
            runCatching { model?.deinit() }
            model = null
            modelDispatcher.close()
        })
    }
}
