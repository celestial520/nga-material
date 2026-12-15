package com.nga.material.nga_material.ui.components

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.data.Topic

@Composable
fun TopicLongPressDialog(
    vm: AppViewModel,
    topic: Topic,
    onDismiss: () -> Unit,
    onOpenTopic: () -> Unit,
) {
    val tid = topic.tid ?: return
    var showFolderSheet by remember { mutableStateOf(false) }
    var showSaveDialog by remember { mutableStateOf(false) }
    var showBlockConfig by remember { mutableStateOf(false) }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(topic.subject.take(60), fontSize = 16.sp) },
        text = {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 420.dp)
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                TextButton(onClick = onOpenTopic, modifier = Modifier.fillMaxWidth()) {
                    Text("打开帖子", modifier = Modifier.fillMaxWidth())
                }
                TextButton(
                    onClick = {
                        if (vm.defaultAccount == null) {
                            vm.emit("请先登录账号")
                        } else {
                            showFolderSheet = true
                        }
                    },
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text("收藏到收藏夹", modifier = Modifier.fillMaxWidth())
                }
                TextButton(
                    onClick = { showSaveDialog = true },
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text("离线保存整帖", modifier = Modifier.fillMaxWidth())
                }
                TextButton(
                    onClick = { showBlockConfig = true },
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text("屏蔽此贴 / 屏蔽作者", modifier = Modifier.fillMaxWidth())
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("关闭") }
        },
    )

    if (showBlockConfig) {
        var mode by remember { mutableStateOf("collapse") }
        val durations = listOf(
            "1 小时" to 3600_000L,
            "24 小时" to 24 * 3600_000L,
            "7 天" to 7 * 24 * 3600_000L,
            "30 天" to 30 * 24 * 3600_000L,
            "永久" to 0L,
        )
        var selectedDurationIdx by remember { mutableStateOf(2) }
        var alsoBlockAuthor by remember { mutableStateOf(false) }

        AlertDialog(
            onDismissRequest = { showBlockConfig = false },
            title = { Text("屏蔽主题") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("显示方式", fontSize = 12.sp, fontWeight = FontWeight.Medium)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        FilterChip(
                            selected = mode == "collapse",
                            onClick = { mode = "collapse" },
                            label = { Text("折叠为一行") },
                        )
                        FilterChip(
                            selected = mode == "hide",
                            onClick = { mode = "hide" },
                            label = { Text("完全隐藏") },
                        )
                    }
                    Text("屏蔽时长", fontSize = 12.sp, fontWeight = FontWeight.Medium)
                    Row(
                        modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        durations.forEachIndexed { idx, (label, _) ->
                            FilterChip(
                                selected = selectedDurationIdx == idx,
                                onClick = { selectedDurationIdx = idx },
                                label = { Text(label) },
                            )
                        }
                    }
                    if (!topic.author.isNullOrBlank() || (topic.authorId ?: 0) > 0) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Checkbox(checked = alsoBlockAuthor, onCheckedChange = { alsoBlockAuthor = it })
                            Text(
                                "同时屏蔽作者 ${topic.author.orEmpty().ifBlank { "UID ${topic.authorId}" }}",
                                fontSize = 13.sp,
                                color = MaterialTheme.colorScheme.onSurface,
                            )
                        }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    val dur = durations[selectedDurationIdx].second
                    vm.addBlockedTopic(tid, topic.subject, mode, dur)
                    if (alsoBlockAuthor) {
                        val uidKey = topic.authorId?.takeIf { it > 0 }?.toString()
                            ?: topic.author.orEmpty().trim()
                        if (uidKey.isNotEmpty()) vm.addBlockUser(uidKey)
                    }
                    vm.emit("已添加屏蔽规则（${durations[selectedDurationIdx].first}）")
                    showBlockConfig = false
                    onDismiss()
                }) { Text("确认屏蔽") }
            },
            dismissButton = {
                TextButton(onClick = { showBlockConfig = false }) { Text("取消") }
            },
        )
    }

    if (showFolderSheet) {
        FavoriteFolderSheet(vm = vm, tid = tid, onDismiss = { showFolderSheet = false })
    }

    if (showSaveDialog) {
        SaveTopicDialog(
            vm = vm,
            tid = tid,
            fid = topic.fid,
            subject = topic.subject,
            author = topic.author,
            onDismiss = { showSaveDialog = false },
        )
    }
}
