package com.soundstickerstudio.sound_sticker_studio

import android.content.ClipData
import android.content.Intent
import android.media.MediaMetadataRetriever
import android.net.Uri
import androidx.core.content.FileProvider
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID

@UnstableApi
class MainActivity : FlutterActivity() {
    private var transformer: Transformer? = null
    private var pending: MethodChannel.Result? = null
    private var activeOutput: File? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sound_sticker_studio/local_share")
            .setMethodCallHandler { call, result ->
                if (StickerProbe.handle(this, call, result)) {
                    // Local diagnostic methods.
                } else if (call.method != "shareClip") {
                    result.notImplemented()
                } else if (pending != null) {
                    result.error("BUSY", "توجد عملية تجهيز قيد التنفيذ.", null)
                } else {
                    val path = call.argument<String>("path")
                    val start = call.argument<Number>("startMs")?.toLong()
                    val end = call.argument<Number>("endMs")?.toLong()
                    if (path == null || start == null || end == null ||
                        start < 0 || end - start !in 500L..5000L) {
                        result.error("INVALID", "بيانات المقطع غير صالحة.", null)
                    } else {
                        exportClip(File(path), start, end, result)
                    }
                }
            }
    }

    private fun exportClip(input: File, start: Long, end: Long, result: MethodChannel.Result) {
        pending = result
        try {
            require(input.isFile && input.canRead()) { "تعذر قراءة الفيديو." }
            val retriever = MediaMetadataRetriever()
            val duration: Long
            try {
                retriever.setDataSource(input.absolutePath)
                duration = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                    ?.toLongOrNull() ?: end
            } finally {
                retriever.release()
            }
            val clippedEnd = end.coerceAtMost(duration)
            require(clippedEnd > start) { "بداية المقطع تتجاوز مدة الفيديو." }
            val dir = File(cacheDir, "shared_clips")
            require(dir.isDirectory || dir.mkdirs()) { "تعذر إنشاء مجلد المشاركة." }
            val expiry = System.currentTimeMillis() - 24L * 60L * 60L * 1000L
            dir.listFiles()?.filter { it.isFile && it.lastModified() < expiry }?.forEach { it.delete() }
            val output = File(dir, "Clip-" + UUID.randomUUID() + ".mp4")
            activeOutput = output

            val item = MediaItem.Builder()
                .setUri(Uri.fromFile(input))
                .setClippingConfiguration(MediaItem.ClippingConfiguration.Builder()
                    .setStartPositionMs(start)
                    .setEndPositionMs(clippedEnd)
                    .build())
                .build()
            val edited = EditedMediaItem.Builder(item).setRemoveAudio(false).build()
            val listener = object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    transformer = null
                    val callback = pending ?: return
                    pending = null
                    activeOutput = null
                    try {
                        check(output.isFile && output.length() > 0) { "الملف الناتج فارغ." }
                        val uri = FileProvider.getUriForFile(
                            this@MainActivity, packageName + ".clipprovider", output)
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = "video/mp4"
                            putExtra(Intent.EXTRA_STREAM, uri)
                            clipData = ClipData.newRawUri("Video clip", uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(Intent.createChooser(send, "مشاركة المقطع"))
                        callback.success(null)
                    } catch (e: Exception) {
                        output.delete()
                        callback.error("SHARE", e.message ?: "تعذرت المشاركة.", null)
                    }
                }

                override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                    fail("EXPORT", exportException.message ?: "تعذر تجهيز الفيديو.")
                }
            }
            transformer = Transformer.Builder(this)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .addListener(listener)
                .build()
            transformer!!.start(edited, output.absolutePath)
        } catch (e: Exception) {
            fail("EXPORT", e.message ?: "تعذر تجهيز الفيديو.")
        }
    }

    private fun fail(code: String, message: String) {
        val callback = pending
        pending = null
        transformer = null
        activeOutput?.delete()
        activeOutput = null
        callback?.error(code, message, null)
    }

    override fun onDestroy() {
        transformer?.cancel()
        fail("CANCELLED", "تم إيقاف تجهيز الفيديو.")
        super.onDestroy()
    }
}
