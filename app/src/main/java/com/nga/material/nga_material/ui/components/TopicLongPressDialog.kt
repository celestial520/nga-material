package com.nga.material.nga_material.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.data.FavoriteFolder
import com.nga.material.nga_material.data.Topic
import kotlinx.coroutines.launch

@Composable
fun TopicLongPressDialog(
    vm: AppViewModel,
    topic: Topic,
    onDismiss: () -> Unit,
    onOpenTopic: () -> Unit,
) {
    val tid = topic.tid ?: return
    val scope = rememberCoroutineScope()
    var folders by remember { mutableStateOf<List<FavoriteFolder>>(emptyList()) }
    var showFolders by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }

    LaunchedEffect(tid) {
        val uid = vm.defaultAccount?.uid
        folders = if (uid != null) {
            runCatching { vm.topicRepo.getFavoriteFolders(uid) }
                .getOrDefault(listOf(FavoriteFolder("0", "默认收藏夹", 0, true)))
        } else {
            listOf(FavoriteFolder("0", "默认收藏夹", 0, true))
        }
    }

    AlertDialog(
        onDismissRequest = { if (!busy) onDismiss() },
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
                    onClick = { showFolders = !showFolders },
                    modifier = Modifier.fillMaxWidth(),
                    enabled = !busy,
                ) {
                    Text("收藏到收藏夹", modifier = Modifier.fillMaxWidth())
                }
                if (showFolders) {
                    for (folder in folders) {
                        TextButton(
                            onClick = {
                                scope.launch {
                                    busy = true
                                    status = "正在收藏…"
                                    runCatching { vm.topicRepo.addFavoriteTopic(tid, folder.id) }
                                        .onSuccess { status = "已收藏到「${folder.name}」" }
                                        .onFailure { status = "收藏失败：${it.message}" }
                                    busy = false
                                }
                            },
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(start = 16.dp),
                            enabled = !busy,
                        ) {
                            Text("· ${folder.name}（${folder.length}）", modifier = Modifier.fillMaxWidth())
                        }
                    }
                }
                TextButton(
                    onClick = {
                        scope.launch {
                            busy = true
                            status = "正在离线保存…"
                            val pages = runCatching {
                                vm.fetchAllTopicPages(
                                    tid = tid,
                                    onProgress = { p, total -> status = "正在保存第 $p/$total 页" },
                                    isCancelled = { false },
                                )
                            }.getOrElse {
                                status = "离线保存失败：${it.message}"
                                busy = false
                                return@launch
                            }
                            val totalPages = pages.firstOrNull()?.totalPage ?: pages.size
                            vm.saveOfflineTopic(
                                tid = tid,
                                fid = topic.fid,
                                subject = topic.subject,
                                author = topic.author,
                                pages = pages,
                                totalPages = totalPages,
                                capped = totalPages > 50,
                            )
                            status = "已离线保存 ${pages.size} 页"
                            busy = false
                        }
                    },
                    modifier = Modifier.fillMaxWidth(),
                    enabled = !busy,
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
                    enabled = !busy,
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
                    enabled = !busy,
                ) {
                    Text("屏蔽主题（完全隐藏）", modifier = Modifier.fillMaxWidth())
                }
                status?.let {
                    Text(
                        it,
                        fontSize = 12.sp,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.padding(top = 6.dp),
                    )
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss, enabled = !busy) { Text("关闭") }
        },
    )
}
