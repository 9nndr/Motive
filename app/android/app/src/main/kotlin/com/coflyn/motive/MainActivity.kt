package com.coflyn.motive

import android.Manifest
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// Opens the phone media an AM project names (`content://media/...`) for the renderer.
class MainActivity : FlutterActivity() {
    // File descriptors of the open project's media; closed when the next project opens them.
    private val open = mutableListOf<Int>()
    private var afterPermission: (() -> Unit)? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "motive/media").setMethodCallHandler { call, result ->
            when (call.method) {
                "openAll" -> {
                    val uris = call.arguments as List<*>
                    withPermission { result.success(openAll(uris.filterIsInstance<String>())) }
                }
                else -> result.notImplemented()
            }
        }
    }

    /// Each URI that opens, mapped to a path the renderer can read; the rest are left out.
    private fun openAll(uris: List<String>): Map<String, String> {
        open.forEach { runCatching { ParcelFileDescriptor.adoptFd(it).close() } }
        open.clear()
        return uris.mapNotNull { uri ->
            runCatching { contentResolver.openFileDescriptor(Uri.parse(uri), "r")?.detachFd() }
                .getOrNull()
                ?.let { fd -> open.add(fd); uri to "/proc/self/fd/$fd" }
        }.toMap()
    }

    private fun withPermission(then: () -> Unit) {
        val wanted = if (Build.VERSION.SDK_INT >= 33) {
            arrayOf(Manifest.permission.READ_MEDIA_IMAGES, Manifest.permission.READ_MEDIA_VIDEO, Manifest.permission.READ_MEDIA_AUDIO)
        } else {
            arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        }
        val missing = wanted.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (missing.isEmpty()) return then()
        afterPermission = then
        requestPermissions(missing.toTypedArray(), 1)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        // Denied media simply fail to open; the renderer then lists them as not drawn.
        afterPermission?.invoke()
        afterPermission = null
    }
}
