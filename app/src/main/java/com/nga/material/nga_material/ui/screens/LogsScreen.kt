package com.nga.material.nga_material.ui.screens

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.DeleteSweep
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.AppLogger
import com.nga.material.nga_material.core.LogEntry
import com.nga.material.nga_material.ui.components.EmptyView
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** 诊断日志中心：查看 / 复制 / 清空 AppLogger 环形缓冲中的异常日志。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LogsScreen(vm: AppViewModel, nav: NavController) {
    val context = LocalContext.current
    // 用版本号作为触发重组的 key，保证写入/清空后列表刷新。
    var version by remember { mutableStateOf(0) }
    val entries = remember(version) { AppLogger.entries().asReversed() }

    fun copy(text: String) {
        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        cm?.setPrimaryClip(ClipData.newPlainText("NGA 日志", text))
        vm.emit("已复制日志")
    }

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    IconButton(onClick = { nav.popBackStack() }) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                    }
                },
                title = { Text("诊断日志") },
                actions = {
                    IconButton(
                        enabled = entries.isNotEmpty(),
                        onClick = { copy(AppLogger.exportAll()) },
                    ) {
                        Icon(Icons.Default.ContentCopy, contentDescription = "复制全部")
                    }
                    IconButton(
                        enabled = entries.isNotEmpty(),
                        onClick = {
                            AppLogger.clear()
                            version++
                            vm.emit("已清空日志")
                        },
                    ) {
                        Icon(Icons.Default.DeleteSweep, contentDescription = "清空日志")
                    }
                },
            )
        },
    ) { padding ->
        if (entries.isEmpty()) {
            EmptyView("暂无异常日志，出现报错后可在此或报错页直接复制")
        } else {
            LazyColumn(
                modifier = Modifier.fillMaxSize().padding(padding),
                contentPadding = androidx.compose.foundation.layout.PaddingValues(12.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                item {
                    Text(
                        "环形缓冲 ${entries.size}/${AppLogger.MAX_ENTRIES} 条（最新在前，已自动脱敏 Cookie）",
                        fontSize = 11.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                items(entries, key = { it.id }) { entry ->
                    LogEntryCard(entry = entry, onClick = { copy(AppLogger.formatEntry(entry)) })
                }
            }
        }
    }
}

@Composable
private fun LogEntryCard(entry: LogEntry, onClick: () -> Unit) {
    val scheme = MaterialTheme.colorScheme
    val (bg, fg) = when (entry.level.uppercase()) {
        "ERROR" -> scheme.errorContainer to scheme.onErrorContainer
        "WARN" -> scheme.tertiaryContainer to scheme.onTertiaryContainer
        else -> scheme.secondaryContainer to scheme.onSecondaryContainer
    }
    val time = remember(entry.timestampMs) {
        SimpleDateFormat("HH:mm:ss.SSS", Locale.getDefault()).format(Date(entry.timestampMs))
    }
    Card(
        colors = CardDefaults.cardColors(containerColor = scheme.surfaceContainerLow),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.padding(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    entry.level.uppercase(),
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    color = fg,
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .background(bg)
                        .padding(horizontal = 6.dp, vertical = 2.dp),
                )
                Spacer(Modifier.width(8.dp))
                Text(
                    "${entry.tag} · $time",
                    fontSize = 11.sp,
                    color = scheme.onSurfaceVariant,
                    modifier = Modifier.weight(1f),
                )
                IconButton(onClick = onClick) {
                    Icon(
                        Icons.Default.ContentCopy,
                        contentDescription = "复制此条",
                        modifier = Modifier.size(18.dp),
                        tint = scheme.onSurfaceVariant,
                    )
                }
            }
            Spacer(Modifier.height(4.dp))
            Text(entry.message, fontSize = 13.sp)
            if (entry.detail.isNotEmpty()) {
                Spacer(Modifier.height(6.dp))
                Text(
                    entry.detail,
                    fontSize = 11.sp,
                    color = scheme.onSurfaceVariant,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .background(scheme.surfaceContainerHighest)
                        .padding(8.dp),
                )
            }
        }
    }
}
