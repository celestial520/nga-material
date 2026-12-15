package com.nga.material.nga_material.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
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
                    onClick = {
                        vm.addBlockedTopic(tid, topic.subject, "collapse")
                        vm.emit("已屏蔽主题（折叠）")
                        onDismiss()
                    },
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text("屏蔽主题（折叠显示）", modifier = Modifier.fillMaxWidth())
                }
                TextButton(
                    onClick = {
                        vm.addBlockedTopic(tid, topic.subject, "hide")
                        vm.emit("已屏蔽主题（隐藏）")
                        onDismiss()
                    },
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text("屏蔽主题（完全隐藏）", modifier = Modifier.fillMaxWidth())
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("关闭") }
        },
    )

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
