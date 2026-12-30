package com.nga.material.nga_material

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.nga.material/installer"
        private const val ICON_CHANNEL = "com.nga.material/app_icon"
        private const val SHARE_CHANNEL = "com.nga.material/share"
        private const val REQ_SAVE_JSON = 4101
        private const val REQ_PICK_JSON = 4102
        private val ICON_ALIASES = linkedMapOf(
            "icon_n02" to ".AliasIconN02",
            "icon_03" to ".AliasIcon03",
            "icon_67" to ".AliasIcon67",
            "icon_69" to ".AliasIcon69",
        )
    }

    private var pendingFileResult: MethodChannel.Result? = null
    private var pendingSaveContent: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableHighRefreshRate()
    }

    override fun onResume() {
        super.onResume()
        enableHighRefreshRate()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) enableHighRefreshRate()
    }

    /**
     * 请求当前分辨率下支持的最高刷新率（120Hz 等高刷屏默认往往只给 60Hz，LTPO 机型即使开屏在 120Hz 也可能在滚动中降频）。
     * 个别厂商 ROM 会抛异常，统一 runCatching 兜底，失败时保持系统默认行为。
     */
    private fun enableHighRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        runCatching {
            val display = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                this.display
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay
            } ?: return

            val current = display.mode
            val best = display.supportedModes
                .filter {
                    it.physicalWidth == current.physicalWidth &&
                        it.physicalHeight == current.physicalHeight
                }
                .maxByOrNull { it.refreshRate } ?: return

            val attrs = window.attributes
            if (attrs.preferredDisplayModeId == best.modeId &&
                attrs.preferredRefreshRate == best.refreshRate
            ) {
                return
            }

            window.attributes = attrs.apply {
                preferredDisplayModeId = best.modeId
                preferredRefreshRate = best.refreshRate
            }
        }
    }

    private fun setAppIconById(iconId: String): Boolean {
        val targetSuffix = ICON_ALIASES[iconId] ?: return false
        val targetComponent = ComponentName(this, "$packageName$targetSuffix")
        if (packageManager.getComponentEnabledSetting(targetComponent) !=
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        ) {
            packageManager.setComponentEnabledSetting(
                targetComponent,
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP
            )
        }
        for ((id, suffix) in ICON_ALIASES) {
            if (id == iconId) continue
            val otherComponent = ComponentName(this, "$packageName$suffix")
            if (packageManager.getComponentEnabledSetting(otherComponent) !=
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED
            ) {
                packageManager.setComponentEnabledSetting(
                    otherComponent,
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP
                )
            }
        }
        return true
    }

    private fun reconcileAliasOnUpgrade() {
        val compN02 = ComponentName(this, "$packageName.AliasIconN02")
        val stateN02 = packageManager.getComponentEnabledSetting(compN02)
        if (stateN02 != PackageManager.COMPONENT_ENABLED_STATE_DEFAULT) return

        for (id in listOf("icon_03", "icon_67", "icon_69")) {
            val suffix = ICON_ALIASES[id] ?: continue
            val state = packageManager.getComponentEnabledSetting(
                ComponentName(this, "$packageName$suffix")
            )
            if (state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED) {
                setAppIconById(id)
                return
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        reconcileAliasOnUpgrade()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "canRequestPackageInstalls" -> {
                    val allowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                        packageManager.canRequestPackageInstalls()
                    result.success(allowed)
                }
                "openUnknownSourcesSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:$packageName")
                        ).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                    }
                    result.success(true)
                }
                "installApk" -> {
                    val filePath = call.argument<String>("path")
                    if (filePath.isNullOrBlank()) {
                        result.error("INVALID_PATH", "APK 路径为空", null)
                        return@setMethodCallHandler
                    }
                    val file = File(filePath)
                    if (!file.exists()) {
                        result.error("FILE_NOT_FOUND", "APK 文件不存在", null)
                        return@setMethodCallHandler
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        !packageManager.canRequestPackageInstalls()
                    ) {
                        result.success("PERMISSION_REQUIRED")
                        return@setMethodCallHandler
                    }
                    try {
                        val contentUri = FileProvider.getUriForFile(
                            this,
                            "$packageName.fileprovider",
                            file
                        )
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(contentUri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(intent)
                        result.success("OK")
                    } catch (e: Exception) {
                        result.error("INSTALL_FAILED", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ICON_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getAppIcon" -> {
                    val active = ICON_ALIASES.entries.firstOrNull { (_, suffix) ->
                        packageManager.getComponentEnabledSetting(
                            ComponentName(this, "$packageName$suffix")
                        ) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                    }?.key ?: "icon_n02"
                    result.success(active)
                }
                "setAppIcon" -> {
                    val iconId = call.argument<String>("iconId")
                    if (iconId != null && setAppIconById(iconId)) {
                        result.success(true)
                    } else {
                        result.error("INVALID_ICON", "不支持的图标标识", null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "shareImage" -> {
                    val filePath = call.argument<String>("path")
                    if (filePath.isNullOrBlank()) {
                        result.error("INVALID_PATH", "图片路径为空", null)
                        return@setMethodCallHandler
                    }
                    val file = File(filePath)
                    if (!file.exists()) {
                        result.error("FILE_NOT_FOUND", "图片文件不存在", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val contentUri = FileProvider.getUriForFile(
                            this,
                            "$packageName.fileprovider",
                            file
                        )
                        val sendIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "image/png"
                            putExtra(Intent.EXTRA_STREAM, contentUri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        val chooser = Intent.createChooser(sendIntent, "分享卡片").apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(chooser)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SHARE_FAILED", e.message, null)
                    }
                }
                "shareFile" -> {
                    val filePath = call.argument<String>("path")
                    val mimeType = call.argument<String>("mimeType") ?: "application/json"
                    val title = call.argument<String>("title") ?: "分享配置文件"
                    if (filePath.isNullOrBlank()) {
                        result.error("INVALID_PATH", "文件路径为空", null)
                        return@setMethodCallHandler
                    }
                    val file = File(filePath)
                    if (!file.exists()) {
                        result.error("FILE_NOT_FOUND", "文件不存在", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val uri = FileProvider.getUriForFile(
                            this,
                            "$packageName.fileprovider",
                            file
                        )
                        val intent = Intent(Intent.ACTION_SEND).apply {
                            type = mimeType
                            putExtra(Intent.EXTRA_STREAM, uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        val chooser = Intent.createChooser(intent, title).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(chooser)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SHARE_FAILED", e.message, null)
                    }
                }
                "saveJsonFile" -> {
                    val fileName = call.argument<String>("fileName") ?: "nga_material_backup.json"
                    val content = call.argument<String>("content")
                    if (content == null) {
                        result.error("INVALID_CONTENT", "备份内容为空", null)
                        return@setMethodCallHandler
                    }
                    pendingFileResult?.error("CANCELLED", "操作被新请求覆盖", null)
                    pendingFileResult = result
                    pendingSaveContent = content
                    try {
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/json"
                            putExtra(Intent.EXTRA_TITLE, fileName)
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, REQ_SAVE_JSON)
                    } catch (e: Exception) {
                        pendingFileResult = null
                        pendingSaveContent = null
                        result.error("SAVE_FAILED", e.message, null)
                    }
                }
                "pickJsonFile" -> {
                    pendingFileResult?.error("CANCELLED", "操作被新请求覆盖", null)
                    pendingFileResult = result
                    pendingSaveContent = null
                    try {
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(
                                Intent.EXTRA_MIME_TYPES,
                                arrayOf("application/json", "text/plain", "application/octet-stream")
                            )
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, REQ_PICK_JSON)
                    } catch (e: Exception) {
                        pendingFileResult = null
                        result.error("PICK_FAILED", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_SAVE_JSON) {
            val cb = pendingFileResult
            val content = pendingSaveContent
            pendingFileResult = null
            pendingSaveContent = null
            if (cb == null) return
            if (resultCode != Activity.RESULT_OK || data?.data == null || content == null) {
                cb.success(false)
                return
            }
            try {
                contentResolver.openOutputStream(data.data!!, "wt")?.use { out ->
                    out.write(content.toByteArray(Charsets.UTF_8))
                    out.flush()
                }
                cb.success(true)
            } catch (e: Exception) {
                cb.error("WRITE_FAILED", e.message, null)
            }
            return
        }
        if (requestCode == REQ_PICK_JSON) {
            val cb = pendingFileResult
            pendingFileResult = null
            if (cb == null) return
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                cb.success(null)
                return
            }
            try {
                val text = contentResolver.openInputStream(data.data!!)?.use { input ->
                    input.bufferedReader(Charsets.UTF_8).readText()
                }
                cb.success(text)
            } catch (e: Exception) {
                cb.error("READ_FAILED", e.message, null)
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }
}
