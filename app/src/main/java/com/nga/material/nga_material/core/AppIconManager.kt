package com.nga.material.nga_material.core

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager

/** 桌面图标切换（4 套 Activity Alias）。 */
object AppIconManager {
    private const val PREFS = "nga_material_icon"
    private const val KEY_STYLE = "icon_style"

    data class IconStyle(
        val id: String,
        val alias: String,
        val title: String,
        val subtitle: String,
    )

    val styles = listOf(
        IconStyle("icon_n02", "AliasIconN02", "N02 极简气泡红N", "默认 · 纯白极简"),
        IconStyle("icon_03", "AliasIcon03", "03 极简红蓝掌机", "极简红蓝"),
        IconStyle("icon_67", "AliasIcon67", "67 游戏卡带与掌机", "炭棕掌机卡带"),
        IconStyle("icon_69", "AliasIcon69", "69 微缩3D游戏桌面", "等距 3D 游戏桌"),
    )

    fun styleFromId(id: String?): IconStyle = styles.firstOrNull { it.id == id } ?: styles.first()

    fun currentStyleId(context: Context): String =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY_STYLE, "icon_n02") ?: "icon_n02"

    fun setAppIcon(context: Context, styleId: String, persist: Boolean = true): Boolean {
        return runCatching {
            val target = styleFromId(styleId)
            val pm = context.packageManager
            val pkg = context.packageName
            for (style in styles) {
                val component = ComponentName(pkg, "$pkg.${style.alias}")
                val newState = if (style.id == target.id) {
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                } else {
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                }
                pm.setComponentEnabledSetting(
                    component,
                    newState,
                    PackageManager.DONT_KILL_APP,
                )
            }
            if (persist) {
                context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .edit().putString(KEY_STYLE, target.id).apply()
            }
            true
        }.getOrDefault(false)
    }

    /** 启动时校准：确保系统实际启用的别名与用户选择一致（覆盖升级后也保持一致）。 */
    fun reconcileAliasOnUpgrade(context: Context) {
        runCatching {
            val styleId = currentStyleId(context)
            setAppIcon(context, styleId, persist = false)
        }
    }
}
