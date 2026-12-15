package com.nga.material.nga_material.ui.screens

import android.content.ContentValues
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Download
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import coil.compose.AsyncImage
import coil.request.ImageRequest
import com.nga.material.nga_material.ui.components.normalizeImageUrl
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@Composable
fun PhotoPreviewScreen(nav: NavController, url: String) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val imageUrl = remember(url) { normalizeImageUrl(url) }
    var scale by remember { mutableStateOf(1f) }
    var offset by remember { mutableStateOf(Offset.Zero) }
    var saving by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(message) {
        if (message != null) {
            kotlinx.coroutines.delay(2500)
            message = null
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
            .pointerInput(Unit) {
                detectTransformGestures { _, pan, zoom, _ ->
                    val nextScale = (scale * zoom).coerceIn(1f, 5f)
                    scale = nextScale
                    offset = if (nextScale <= 1f) {
                        Offset.Zero
                    } else {
                        offset + pan
                    }
                }
            },
    ) {
        AsyncImage(
            model = ImageRequest.Builder(context)
                .data(imageUrl)
                .addHeader("Referer", com.nga.material.nga_material.core.nga.NgaHttpClient.IMAGE_REFERER)
                .addHeader("User-Agent", com.nga.material.nga_material.core.nga.NgaHttpClient.USER_AGENT)
                .crossfade(true)
                .build(),
            contentDescription = "图片预览",
            contentScale = ContentScale.Fit,
            modifier = Modifier
                .fillMaxSize()
                .graphicsLayer {
                    scaleX = scale
                    scaleY = scale
                    translationX = offset.x
                    translationY = offset.y
                },
        )

        IconButton(
            onClick = { nav.popBackStack() },
            modifier = Modifier.align(Alignment.TopStart).padding(top = 36.dp, start = 8.dp),
        ) {
            Icon(Icons.Default.ArrowBack, contentDescription = "返回", tint = Color.White)
        }

        IconButton(
            enabled = !saving,
            onClick = {
                if (saving) return@IconButton
                saving = true
                message = null
                scope.launch {
                    val result = withContext(Dispatchers.IO) {
                        saveImageToGallery(context, imageUrl)
                    }
                    saving = false
                    message = result
                }
            },
            modifier = Modifier.align(Alignment.TopEnd).padding(top = 36.dp, end = 8.dp),
        ) {
            if (saving) {
                CircularProgressIndicator(
                    modifier = Modifier.size(22.dp),
                    color = Color.White,
                    strokeWidth = 2.dp,
                )
            } else {
                Icon(Icons.Default.Download, contentDescription = "保存图片", tint = Color.White)
            }
        }

        if (message != null) {
            Text(
                text = message ?: "",
                color = Color.White,
                fontSize = 13.sp,
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .padding(bottom = 48.dp)
                    .background(Color(0xAA000000))
                    .padding(horizontal = 14.dp, vertical = 8.dp),
            )
        }
    }
}

private fun saveImageToGallery(context: android.content.Context, imageUrl: String): String {
    return try {
        val app = context.applicationContext as? com.nga.material.nga_material.NgaApplication
        val client = app?.imageOkHttpClient ?: okhttp3.OkHttpClient()
        val req = okhttp3.Request.Builder()
            .url(imageUrl)
            .header("User-Agent", com.nga.material.nga_material.core.nga.NgaHttpClient.USER_AGENT)
            .header("Referer", com.nga.material.nga_material.core.nga.NgaHttpClient.IMAGE_REFERER)
            .get()
            .build()
        val (bytes, contentType) = client.newCall(req).execute().use { resp ->
            if (!resp.isSuccessful) return "下载失败：HTTP ${resp.code}"
            val raw = resp.body?.bytes() ?: return "下载失败：空响应"
            raw to resp.header("Content-Type").orEmpty().lowercase(Locale.ROOT)
        }
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
        val outMime: String
        val outExt: String
        val outBytes: ByteArray
        when {
            contentType.contains("gif") || imageUrl.lowercase(Locale.ROOT).contains(".gif") -> {
                outMime = "image/gif"
                outExt = "gif"
                outBytes = bytes
            }
            contentType.contains("webp") || imageUrl.lowercase(Locale.ROOT).contains(".webp") -> {
                outMime = "image/webp"
                outExt = "webp"
                outBytes = bytes
            }
            contentType.contains("jpeg") || contentType.contains("jpg") || opts.outMimeType == "image/jpeg" -> {
                outMime = "image/jpeg"
                outExt = "jpg"
                outBytes = bytes
            }
            contentType.contains("png") || opts.outMimeType == "image/png" -> {
                outMime = "image/png"
                outExt = "png"
                outBytes = bytes
            }
            else -> {
                val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                    ?: return "图片解码失败"
                val buffer = java.io.ByteArrayOutputStream()
                bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, buffer)
                bitmap.recycle()
                outMime = "image/png"
                outExt = "png"
                outBytes = buffer.toByteArray()
            }
        }
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.getDefault()).format(Date())
        val fileName = "nga_$stamp.$outExt"

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Images.Media.MIME_TYPE, outMime)
                put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/NGA Material")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val resolver = context.contentResolver
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: return "保存失败：无法创建文件"
            resolver.openOutputStream(uri)?.use { it.write(outBytes) } ?: return "保存失败：无法写入"
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            "已保存到相册 Pictures/NGA Material"
        } else {
            val dir = File(context.getExternalFilesDir(Environment.DIRECTORY_PICTURES), "NGA Material")
            if (!dir.exists()) dir.mkdirs()
            val file = File(dir, fileName)
            FileOutputStream(file).use { it.write(outBytes) }
            "已保存到 ${file.absolutePath}"
        }
    } catch (e: Exception) {
        "保存失败：${e.message ?: "未知错误"}"
    }
}
