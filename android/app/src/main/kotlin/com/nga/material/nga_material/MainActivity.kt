package com.nga.material.nga_material

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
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
        private val ICON_ALIASES = linkedMapOf(
            "icon_03" to ".AliasIcon03",
            "icon_67" to ".AliasIcon67",
            "icon_69" to ".AliasIcon69",
        )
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
        val comp03 = ComponentName(this, "$packageName.AliasIcon03")
        val state03 = packageManager.getComponentEnabledSetting(comp03)
        if (state03 != PackageManager.COMPONENT_ENABLED_STATE_DEFAULT) return

        val state69 = packageManager.getComponentEnabledSetting(
            ComponentName(this, "$packageName.AliasIcon69")
        )
        if (state69 == PackageManager.COMPONENT_ENABLED_STATE_ENABLED) {
            setAppIconById("icon_69")
            return
        }
        val state67 = packageManager.getComponentEnabledSetting(
            ComponentName(this, "$packageName.AliasIcon67")
        )
        if (state67 == PackageManager.COMPONENT_ENABLED_STATE_ENABLED) {
            setAppIconById("icon_67")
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
                    }?.key ?: "icon_03"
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
    }
}
