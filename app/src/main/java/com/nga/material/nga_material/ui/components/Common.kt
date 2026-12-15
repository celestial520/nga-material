package com.nga.material.nga_material.ui.components

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.nga.material.nga_material.AppViewModel
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@Composable
fun LoadingView(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        CircularProgressIndicator()
    }
}

@Composable
fun ErrorRetryView(
    message: String,
    onRetry: () -> Unit,
    modifier: Modifier = Modifier,
    vm: AppViewModel? = null,
) {
    val context = LocalContext.current
    Column(
        modifier = modifier.fillMaxSize(),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            text = message.ifBlank { "加载失败" },
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(Modifier.height(12.dp))
        Button(onClick = onRetry) { Text("重试") }
        Spacer(Modifier.height(8.dp))
        OutlinedButton(
            onClick = {
                val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                cm?.setPrimaryClip(ClipData.newPlainText("错误信息", message))
                vm?.emit("已复制错误信息")
            },
        ) { Text("复制错误信息") }
    }
}

@Composable
fun EmptyView(text: String, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Text(text, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** 格式化字节数为可读大小（如 12.4 MB / 480 KB）。 */
fun formatBytes(bytes: Long): String {
    if (bytes <= 0L) return "0 B"
    val kb = bytes / 1024.0
    if (kb < 1024.0) return String.format("%.1f KB", kb)
    val mb = kb / 1024.0
    if (mb < 1024.0) return String.format("%.1f MB", mb)
    return String.format("%.2f GB", mb / 1024.0)
}

/** 格式化下载速度为可读串（如 3.2 MB/s / 480 KB/s）。 */
fun formatSpeed(bytesPerSec: Long): String =
    if (bytesPerSec <= 0L) "0 KB/s" else "${formatBytes(bytesPerSec)}/s"

/** 清洗 GitHub release.body 的 Markdown 符号，便于原生 Text 展示。 */
fun cleanReleaseNotes(raw: String): String = raw
    .lineSequence()
    .map { line ->
        line.replace(Regex("^#{1,6}\\s*"), "")
            .replace("**", "")
            .replace("`", "")
            .replace(Regex("^\\[([^]]+)\\]\\(([^)]+)\\)"), "$1 ($2)")
    }
    .joinToString("\n")
    .trim()

fun formatTimestamp(ms: Long): String {
    if (ms <= 0L) return ""
    val sdf = SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.getDefault())
    return sdf.format(Date(ms))
}

fun formatSeconds(seconds: Long): String {
    if (seconds <= 0L) return ""
    val sdf = SimpleDateFormat("yyyy年M月d日", Locale.getDefault())
    return sdf.format(Date(seconds * 1000L))
}

fun formatPostDate(raw: String?): String {
    if (raw.isNullOrBlank()) return ""
    val num = raw.trim().toLongOrNull()
    if (num != null && num > 1_000_000_000L) return formatSeconds(num)
    return raw
}

/** 将秒级时间戳格式化为「刚刚 / N分钟前 / N小时前 / 昨天 HH:mm / MM-dd HH:mm」。 */
fun formatRelativeTime(seconds: Long?): String {
    if (seconds == null || seconds <= 0L) return ""
    val now = System.currentTimeMillis() / 1000L
    val diff = now - seconds
    if (diff < 0L) return formatSeconds(seconds)
    if (diff < 60L) return "刚刚"
    if (diff < 3600L) return "${diff / 60L}分钟前"
    if (diff < 86400L) return "${diff / 3600L}小时前"
    val cal = java.util.Calendar.getInstance()
    val then = java.util.Calendar.getInstance().apply { timeInMillis = seconds * 1000L }
    val hm = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(seconds * 1000L))
    val dayDiff = (cal.get(java.util.Calendar.DAY_OF_YEAR) - then.get(java.util.Calendar.DAY_OF_YEAR))
    if (dayDiff == 1 && cal.get(java.util.Calendar.YEAR) == then.get(java.util.Calendar.YEAR)) {
        return "昨天 $hm"
    }
    return SimpleDateFormat("MM-dd HH:mm", Locale.getDefault()).format(Date(seconds * 1000L))
}

/**
 * 解析 NGA titlefont：前段为颜色码（red/blue/green/orange/silver 等），
 * 后段可含 B（加粗）、I（斜体）、U（下划线）。
 */
data class TitleFontStyle(
    val colorName: String? = null,
    val bold: Boolean = false,
    val italic: Boolean = false,
    val underline: Boolean = false,
)

fun parseTitleFont(raw: String?): TitleFontStyle {
    if (raw.isNullOrBlank()) return TitleFontStyle()
    val parts = raw.split("|")
    val color = parts.firstOrNull()?.trim()?.takeIf { it.isNotEmpty() }
    val flags = parts.getOrNull(1)?.trim().orEmpty()
    return TitleFontStyle(
        colorName = color,
        bold = flags.contains("B", ignoreCase = true),
        italic = flags.contains("I", ignoreCase = true),
        underline = flags.contains("U", ignoreCase = true),
    )
}

/**
 * 规范化 NGA 图片地址 —— 严格对标 v1.1.22 normalizeImageUrl。
 * 修复帖子图片不显示：旧域名替换为有效 CDN，相对路径补全。
 */
fun normalizeImageUrl(url: String): String {
    var stripped = url.trim()
    if (stripped.isEmpty()) return stripped
    if (stripped.startsWith("//")) stripped = "https:$stripped"

    // 统一旧域名（在补全路径之前处理 absolute URL）
    stripped = stripped
        .replace("img.ngacn.cc", "img.nga.178.com")
        .replace("img4.ngacn.cc", "img4.nga.cn")

    if (stripped.startsWith("http://") || stripped.startsWith("https://")) return stripped

    if (stripped.startsWith("./")) stripped = stripped.removePrefix("./")
    if (stripped.startsWith("mon_")) return "https://img.nga.178.com/attachments/$stripped"
    if (stripped.startsWith("/attachments/")) return "https://img.nga.178.com$stripped"
    if (stripped.startsWith("/")) return "https://bbs.nga.cn$stripped"
    return "https://img.nga.178.com/attachments/$stripped"
}
