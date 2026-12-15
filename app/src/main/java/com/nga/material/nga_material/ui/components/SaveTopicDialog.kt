package com.nga.material.nga_material.ui.components

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.runCatchingCancellable

/**
 * 离线整帖保存进度弹窗：逐页抓取、显示进度，可「停止并保存已抓取」或「取消」。
 * 抓取完成后写入离线库并自动关闭。最多 50 页，超出标记 capped。
 */
@Composable
fun SaveTopicDialog(
    vm: AppViewModel,
    tid: Int,
    fid: Int?,
    subject: String,
    author: String?,
    onDismiss: () -> Unit,
) {
    val stop = remember { mutableStateOf(false) }
    val discard = remember { mutableStateOf(false) }
    val cur = remember { mutableStateOf(0) }
    val total = remember { mutableStateOf(0) }

    LaunchedEffect(tid) {
        val pages = runCatchingCancellable {
            vm.fetchAllTopicPages(
                tid = tid,
                onProgress = { c, t ->
                    cur.value = c
                    total.value = t
                },
                isCancelled = { stop.value || discard.value },
            )
        }.getOrElse { e ->
            vm.emit("离线抓取失败：${e.message ?: "未知错误"}")
            onDismiss()
            return@LaunchedEffect
        }
        if (discard.value) {
            onDismiss()
            return@LaunchedEffect
        }
        val totalPages = pages.firstOrNull()?.totalPage?.takeIf { it > 0 } ?: pages.size
        vm.saveOfflineTopic(
            tid = tid,
            fid = fid,
            subject = subject,
            author = author,
            pages = pages,
            totalPages = totalPages,
            capped = totalPages > 50,
        )
        onDismiss()
    }

    AlertDialog(
        onDismissRequest = {
            discard.value = true
            stop.value = true
            onDismiss()
        },
        title = { Text("保存整帖") },
        text = {
            Column(modifier = Modifier.fillMaxWidth()) {
                val label = if (total.value <= 0) {
                    "正在读取第 1 页…"
                } else {
                    "正在离线抓取第 ${cur.value} / ${total.value} 页…"
                }
                Text(label, fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(10.dp))
                val progress = if (total.value > 0) {
                    (cur.value.toFloat() / total.value.toFloat()).coerceIn(0f, 1f)
                } else 0f
                LinearProgressIndicator(
                    progress = progress,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        },
        confirmButton = {
            TextButton(onClick = { stop.value = true }) { Text("停止并保存已抓取") }
        },
        dismissButton = {
            TextButton(onClick = {
                discard.value = true
                stop.value = true
                onDismiss()
            }) { Text("取消") }
        },
    )
}
