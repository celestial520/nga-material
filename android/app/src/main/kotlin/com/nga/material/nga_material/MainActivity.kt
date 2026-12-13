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
        private const val ALIAS_SUFFIX_67 = ".AliasIcon67"
        private const val ALIAS_SUFFIX_69 = ".AliasIcon69"
    }

    private fun setAppIconAlias(enableSuffix: String, disableSuffix: String) {
        val enableComponent = ComponentName(this, "$packageName$enableSuffix")
        val disableComponent = ComponentName(this, "$packageName$disableSuffix")
        if (packageManager.getComponentEnabledSetting(enableComponent) !=
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        ) {
            packageManager.setComponentEnabledSetting(
                enableComponent,
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP
            )
        }
        if (packageManager.getComponentEnabledSetting(disableComponent) !=
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        ) {
            packageManager.setComponentEnabledSetting(
                disableComponent,
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP
            )
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
                    val alias69 = ComponentName(this, "$packageName$ALIAS_SUFFIX_69")
                    val is69 = packageManager.getComponentEnabledSetting(alias69) ==
                        PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                    result.success(if (is69) "icon_69" else "icon_67")
                }
                "setAppIcon" -> {
                    when (call.argument<String>("iconId")) {
                        "icon_67" -> {
                            setAppIconAlias(ALIAS_SUFFIX_67, ALIAS_SUFFIX_69)
                            result.success(true)
                        }
                        "icon_69" -> {
                            setAppIconAlias(ALIAS_SUFFIX_69, ALIAS_SUFFIX_67)
                            result.success(true)
                        }
                        else -> result.error("INVALID_ICON", "不支持的图标标识", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
