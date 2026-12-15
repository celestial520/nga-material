package com.nga.material.nga_material

import android.app.Application
import android.os.Build
import coil.ImageLoader
import coil.ImageLoaderFactory
import coil.decode.GifDecoder
import coil.decode.ImageDecoderDecoder
import coil.disk.DiskCache
import coil.memory.MemoryCache
import com.nga.material.nga_material.core.AppLogger
import com.nga.material.nga_material.core.nga.NgaDomains
import com.nga.material.nga_material.core.nga.NgaHttpClient
import okhttp3.OkHttpClient
import java.util.concurrent.TimeUnit

/**
 * 全局 Application：为全应用 Coil 图片加载统一注入 NGA 防盗链请求头、GIF 解码与磁盘/内存缓存。
 */
class NgaApplication : Application(), ImageLoaderFactory {

    val imageOkHttpClient: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(25, TimeUnit.SECONDS)
            .followRedirects(true)
            .followSslRedirects(true)
            .retryOnConnectionFailure(true)
            .addInterceptor { chain ->
                val req = chain.request()
                val host = req.url.host
                val builder = req.newBuilder()
                if (req.header("User-Agent").isNullOrBlank()) {
                    builder.header("User-Agent", NgaHttpClient.USER_AGENT)
                }
                if (req.header("Referer").isNullOrBlank() &&
                    (NgaDomains.isNgaHost(host) || host.endsWith(".178.com"))
                ) {
                    builder.header("Referer", NgaHttpClient.IMAGE_REFERER)
                }
                val resp = chain.proceed(builder.build())
                if (!resp.isSuccessful) {
                    AppLogger.error("Image", "HTTP ${resp.code} · ${req.url}")
                }
                resp
            }
            .build()
    }

    override fun newImageLoader(): ImageLoader {
        return ImageLoader.Builder(this)
            .okHttpClient { imageOkHttpClient }
            .components {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    add(ImageDecoderDecoder.Factory())
                } else {
                    add(GifDecoder.Factory())
                }
            }
            .memoryCache {
                MemoryCache.Builder(this)
                    .maxSizePercent(0.25)
                    .build()
            }
            .diskCache {
                DiskCache.Builder()
                    .directory(cacheDir.resolve("image_cache"))
                    .maxSizeBytes(150L * 1024 * 1024)
                    .build()
            }
            .respectCacheHeaders(false)
            .crossfade(true)
            .build()
    }
}
