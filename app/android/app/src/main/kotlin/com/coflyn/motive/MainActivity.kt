package com.coflyn.motive

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.app.ActivityManager
import android.os.Build
import android.os.StatFs
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.view.Surface
import androidx.core.content.FileProvider
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry

/// Opens the phone media an AM project names (`content://media/...`) for the renderer, saves
/// exported videos and frames to the gallery, and gives the editor's preview a texture the
/// renderer draws straight into.
class MainActivity : FlutterActivity() {
    // File descriptors of the open project's media; closed when the next project opens them.
    private val open = mutableListOf<Int>()
    private var afterPermission: (() -> Unit)? = null

    // The preview's texture, and the viewer (an `am_viewer_open` pointer) drawing into it.
    private var producer: TextureRegistry.SurfaceProducer? = null
    private var viewer = 0L
    private var width = 1
    private var height = 1

    /// Rust (`render/src/ffi.rs`): draws `viewer`'s preview into `surface`, or stops when null.
    private external fun nativeAttach(viewer: Long, surface: Surface?, width: Int, height: Int): Boolean

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        System.loadLibrary("am_render")
        val surface = MethodChannel(engine.dartExecutor.binaryMessenger, "motive/surface")
        surface.setMethodCallHandler { call, result ->
            when (call.method) {
                "create" -> {
                    releasePreview()
                    val p = engine.renderer.createSurfaceProducer()
                    p.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
                        // The app came back: draw into the new surface and ask for a frame.
                        override fun onSurfaceAvailable() {
                            if (viewer != 0L) nativeAttach(viewer, p.surface, width, height)
                            surface.invokeMethod("redraw", null)
                        }

                        override fun onSurfaceCleanup() {
                            if (viewer != 0L) nativeAttach(viewer, null, 0, 0)
                        }
                    })
                    producer = p
                    result.success(p.id())
                }
                // A new size, or the first one: the producer may hand out a new surface.
                "size" -> {
                    val p = producer ?: return@setMethodCallHandler result.error("size", "no texture", null)
                    viewer = call.argument<Number>("viewer")!!.toLong()
                    width = call.argument<Int>("width")!!
                    height = call.argument<Int>("height")!!
                    p.setSize(width, height)
                    result.success(nativeAttach(viewer, p.surface, width, height))
                }
                "release" -> {
                    releasePreview()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "motive/media").setMethodCallHandler { call, result ->
            when (call.method) {
                "openAll" -> {
                    val uris = call.arguments as List<*>
                    withPermission { result.success(openAll(uris.filterIsInstance<String>())) }
                }
                "saveMedia" -> runCatching {
                    saveMedia(call.argument<String>("path")!!, call.argument<String>("name")!!, call.argument<String>("mime")!!)
                }
                    .onSuccess { result.success(it) }
                    .onFailure { result.error("save", it.message, null) }
                "freeSpace" -> result.success(StatFs(filesDir.path).availableBytes)
                "about" -> result.success(about())
                "share" -> runCatching { share(call.argument<String>("path")!!, call.argument<String>("mime")!!) }
                    .onSuccess { result.success(null) }
                    .onFailure { result.error("share", it.message, null) }
                else -> result.notImplemented()
            }
        }
    }

    /// Stops drawing into the preview's texture and frees it. The viewer may close after this.
    private fun releasePreview() {
        if (viewer != 0L) nativeAttach(viewer, null, 0, 0)
        viewer = 0L
        producer?.release()
        producer = null
    }

    /// Copies an exported video into Movies/Motive, or an image into Pictures/Motive, and returns
    /// its content URI.
    // shortcut: needs Android 10 (RELATIVE_PATH); older phones would need WRITE_EXTERNAL_STORAGE.
    private fun saveMedia(path: String, name: String, mime: String): String {
        check(Build.VERSION.SDK_INT >= 29) { "saving to the gallery needs Android 10" }
        val image = mime.startsWith("image/")
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, if (image) "Pictures/Motive" else "Movies/Motive")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val collection = if (image) MediaStore.Images.Media.EXTERNAL_CONTENT_URI else MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        val uri = contentResolver.insert(collection, values) ?: error("the gallery refused the file")
        try {
            contentResolver.openOutputStream(uri)!!.use { out -> File(path).inputStream().use { it.copyTo(out) } }
            contentResolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            contentResolver.delete(uri, null, null)
            throw e
        }
        return uri.toString()
    }

    /// Opens the system share sheet for an exported file in cache/export.
    private fun share(path: String, mime: String) {
        val uri = FileProvider.getUriForFile(this, "$packageName.files", File(path))
        val send = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(send, null))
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

    /** AM's About table (AboutActivity): the values Motive can read the same way. */
    private fun about(): Map<String, Any> {
        val p = packageManager.getPackageInfo(packageName, 0)
        @Suppress("DEPRECATION")
        val code = if (Build.VERSION.SDK_INT >= 28) p.longVersionCode else p.versionCode.toLong()
        val mem = ActivityManager.MemoryInfo().also {
            (getSystemService(ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(it)
        }
        val fs = StatFs(filesDir.path)
        return mapOf(
            "version" to "${p.versionName} (${String.format("%04d", code)})",
            "device" to "${Build.MANUFACTURER.replaceFirstChar { it.uppercase() }} ${Build.MODEL} (${Build.PRODUCT})",
            "system" to "Android ${Build.VERSION.RELEASE}",
            "ramFree" to mem.availMem, "ramTotal" to mem.totalMem,
            "storageFree" to fs.availableBytes, "storageTotal" to fs.totalBytes,
        )
    }
}
