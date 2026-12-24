package dev.pavelvault.pavel_vault

import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.Build
import android.view.WindowManager
import android.os.StatFs
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.ArrayDeque
import java.util.UUID

class MainActivity : FlutterFragmentActivity() {
    // Keep unsaved external text only in process memory; never in plaintext preferences.
    // Peeking does not remove a request, so unlocking or changing routes can retry it.
    private val captures = ArrayDeque<Map<String, String>>()
    private var captureChannel: MethodChannel? = null
    private var scanning = false
    private val scanner = registerForActivityResult(ScanContract()) { scan ->
        scanning = false
        val contents = scan.contents
        if (contents != null) {
            if (contents.length <= MAX_QR_LENGTH) {
                enqueue("qr", text = contents)
            } else {
                enqueue("error", text = "Слишком длинная QR-ссылка")
            }
        } else if (scan.originalIntent?.getBooleanExtra("MISSING_CAMERA_PERMISSION", false) == true) {
            enqueue("error", text = "Для сканирования нужно разрешение на использование камеры")
        }
    }

    companion object {
        const val ACTION_QUICK_NOTE = "dev.pavelvault.action.QUICK_NOTE"
        const val ACTION_SCAN_LABEL = "dev.pavelvault.action.SCAN_LABEL"
        private const val MAX_CAPTURE_LENGTH = 65536
        private const val MAX_QR_LENGTH = 4096
        private const val MAX_PENDING = 12
    }

    private fun screenPrivacyPrefs() = getSharedPreferences("vellum_screen_privacy", Context.MODE_PRIVATE)

    private fun applyScreenPrivacy(enabled: Boolean) {
        if (enabled) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(!enabled)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        val enabled = screenPrivacyPrefs().getBoolean("secure_window", false)
        if (enabled) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
        applyScreenPrivacy(enabled)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureIntent(intent)
    }

    private fun enqueue(kind: String, text: String = "", title: String = "") {
        if (captures.size >= MAX_PENDING) {
            // Preserve all previously accepted requests, and indicate that the
            // latest request was rejected instead of silently evicting older text.
            if (captures.size == MAX_PENDING) {
                captures.addLast(mapOf(
                    "id" to UUID.randomUUID().toString(),
                    "kind" to "error",
                    "text" to "Очередь заметок заполнена. Повторите отправку после сохранения.",
                ))
            }
        } else {
            captures.addLast(mapOf(
                "id" to UUID.randomUUID().toString(),
                "kind" to kind,
                "title" to title,
                "text" to text,
            ))
        }
        captureChannel?.invokeMethod("captureAvailable", null)
    }

    private fun captureIntent(value: Intent?) {
        if (value == null) return
        try {
            when (value.action) {
                Intent.ACTION_PROCESS_TEXT -> {
                    val selection = value.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)?.toString()
                    if (!selection.isNullOrBlank()) {
                        if (selection.length <= MAX_CAPTURE_LENGTH) {
                            enqueue("task", text = selection)
                        } else {
                            enqueue("error", text = "Выделенный текст слишком длинный")
                        }
                    }
                }
                Intent.ACTION_SEND -> {
                    if (value.type?.startsWith("text/") == true) {
                        // Only read the text extras supplied by the sharing app.
                        // Do not open attachments, content URIs or external files.
                        val text = value.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString().orEmpty()
                        val title = value.getCharSequenceExtra(Intent.EXTRA_SUBJECT)?.toString().orEmpty()
                        if (text.length > MAX_CAPTURE_LENGTH || title.length > MAX_CAPTURE_LENGTH) {
                            enqueue("error", text = "Текст слишком длинный для быстрой заметки")
                        } else if (text.isNotBlank() || title.isNotBlank()) {
                            enqueue("note", text = text, title = title)
                        }
                    }
                }
                ACTION_QUICK_NOTE -> enqueue("note")
                ACTION_SCAN_LABEL -> enqueue("scan")
                else -> return
            }
        } catch (_: RuntimeException) {
            // An exported Activity can receive malformed parcelled extras.
            // Reject them without logging or opening any supplied content.
            enqueue("error", text = "Не удалось прочитать данные отправителя")
        }
        // Avoid replaying an already captured launch on Activity recreation.
        // Leave unrelated intents (including task notifications) untouched.
        value.action = Intent.ACTION_MAIN
        value.replaceExtras(Bundle())
        value.clipData = null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        captureChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dev.pavelvault/quick_capture",
        )
        captureChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "peekCapture" -> result.success(captures.peekFirst())
                "ackCapture" -> {
                    val id = call.argument<String>("id")
                    if (id != null && captures.peekFirst()?.get("id") == id) {
                        captures.removeFirst()
                        result.success(true)
                    } else {
                        result.success(false)
                    }
                }
                // Preserve the legacy Process Text channel for existing callers.
                "takeProcessText" -> {
                    val selection = captures.firstOrNull { it["kind"] == "task" }
                    if (selection != null) captures.remove(selection)
                    result.success(selection?.get("text"))
                }
                "scanQr" -> {
                    if (!packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)) {
                        result.error("camera_unavailable", "Камера недоступна", null)
                    } else if (scanning) {
                        result.error("scan_busy", "Сканирование уже запущено", null)
                    } else {
                        scanning = true
                        try {
                            scanner.launch(ScanOptions()
                                .setDesiredBarcodeFormats(ScanOptions.QR_CODE)
                                .setPrompt("Наведите камеру на QR-код Vellum")
                                .setBeepEnabled(false)
                                .setBarcodeImageEnabled(false)
                                .setOrientationLocked(false))
                            result.success(null)
                        } catch (exception: Exception) {
                            scanning = false
                            result.error("scan_unavailable", "Не удалось открыть камеру", null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
        captureIntent(intent)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dev.pavelvault/privacy",
        ).setMethodCallHandler { call, result ->
            val prefs = screenPrivacyPrefs()
            val old = prefs.getBoolean("secure_window", false)
            when (call.method) {
                "getSecureWindow" -> {
                    try {
                        applyScreenPrivacy(old)
                        result.success(old)
                    } catch (_: RuntimeException) {
                        result.error("privacy_unavailable", "Не удалось применить защиту экрана", null)
                    }
                }
                "setSecureWindow" -> {
                    val enabled = call.argument<Boolean>("enabled")
                    if (enabled == null) {
                        result.error("invalid_value", "Требуется логическое значение", null)
                    } else if (!prefs.edit().putBoolean("secure_window", enabled).commit()) {
                        result.error("privacy_not_saved", "Не удалось сохранить настройку", null)
                    } else {
                        try {
                            applyScreenPrivacy(enabled)
                            result.success(enabled)
                        } catch (_: RuntimeException) {
                            prefs.edit().putBoolean("secure_window", old).commit()
                            try { applyScreenPrivacy(old) } catch (_: RuntimeException) { }
                            result.error("privacy_unavailable", "Не удалось применить защиту экрана", null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dev.pavelvault/clipboard",
        ).setMethodCallHandler { call, result ->
            if (call.method != "getHtml") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            val item = clipboard.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)
            result.success(item?.htmlText ?: item?.coerceToHtmlText(this))
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dev.pavelvault/storage",
        ).setMethodCallHandler { call, result ->
            if (call.method != "getFreeSpace") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val path = call.argument<String>("path")
            if (path == null) {
                result.error("invalid_path", "Path is required", null)
            } else {
                result.success(StatFs(path).availableBytes)
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        captureChannel?.setMethodCallHandler(null)
        captureChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
