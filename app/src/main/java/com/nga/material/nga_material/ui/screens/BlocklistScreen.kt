package com.nga.material.nga_material.ui.screens

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.CloudDownload
import androidx.compose.material.icons.filled.CloudUpload
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.ui.components.EmptyView
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** 黑名单独立管理页（1:1 对齐 v1.1.22 blocklist_page：屏蔽用户 / 关键词 / 定时屏蔽主题 + 云端同步）。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BlocklistScreen(vm: AppViewModel, nav: NavController) {
    var tab by remember { mutableStateOf(0) }
    var inputText by remember { mutableStateOf("") }

    val blockUsers = vm.settings.blockUsers.toList()
    val blockWords = vm.settings.blockWords.toList()
    val blockedTopics = vm.settings.blockedTopics

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    IconButton(onClick = { nav.popBackStack() }) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                    }
                },
                title = { Text("黑名单管理") },
                actions = {
                    IconButton(onClick = { vm.pullBlockListFromCloud() }) {
                        Icon(Icons.Default.CloudDownload, contentDescription = "从云端拉取")
                    }
                    IconButton(onClick = { vm.pushBlockListToCloud() }) {
                        Icon(Icons.Default.CloudUpload, contentDescription = "同步到云端")
                    }
                },
            )
        },
    ) { padding ->
        Column(modifier = Modifier.padding(padding).fillMaxSize()) {
            TabRow(selectedTabIndex = tab) {
                Tab(selected = tab == 0, onClick = { tab = 0; inputText = "" }, text = { Text("用户 (${blockUsers.size})") })
                Tab(selected = tab == 1, onClick = { tab = 1; inputText = "" }, text = { Text("关键词 (${blockWords.size})") })
                Tab(selected = tab == 2, onClick = { tab = 2; inputText = "" }, text = { Text("主题 (${blockedTopics.size})") })
            }

            if (tab == 0 || tab == 1) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    OutlinedTextField(
                        value = inputText,
                        onValueChange = { inputText = it },
                        label = { Text(if (tab == 0) "输入用户 UID 或用户名" else "输入标题关键词") },
                        singleLine = true,
                        modifier = Modifier.weight(1f),
                    )
                    Spacer(Modifier.width(8.dp))
                    Button(
                        enabled = inputText.isNotBlank(),
                        onClick = {
                            if (tab == 0) vm.addBlockUser(inputText.trim())
                            else vm.addBlockWord(inputText.trim())
                            inputText = ""
                            vm.emit("已添加至黑名单")
                        },
                    ) { Text("添加") }
                }
            }

            when (tab) {
                0 -> {
                    if (blockUsers.isEmpty()) {
                        EmptyView("暂无屏蔽用户")
                    } else {
                        LazyColumn(
                            contentPadding = PaddingValues(12.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier.fillMaxSize(),
                        ) {
                            items(blockUsers.size, key = { blockUsers[it] }) { idx ->
                                val u = blockUsers[idx]
                                Card(
                                    modifier = Modifier.fillMaxWidth().clickable(enabled = u.toIntOrNull() != null) {
                                        nav.openProfile(u)
                                    },
                                ) {
                                    ListItem(
                                        headlineContent = { Text(if (u.toIntOrNull() != null) "UID $u" else u) },
                                        trailingContent = {
                                            IconButton(onClick = { vm.removeBlockUser(u) }) {
                                                Icon(Icons.Default.Delete, contentDescription = "移除")
                                            }
                                        },
                                    )
                                }
                            }
                        }
                    }
                }
                1 -> {
                    if (blockWords.isEmpty()) {
                        EmptyView("暂无屏蔽关键词")
                    } else {
                        LazyColumn(
                            contentPadding = PaddingValues(12.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier.fillMaxSize(),
                        ) {
                            items(blockWords.size, key = { blockWords[it] }) { idx ->
                                val w = blockWords[idx]
                                Card(modifier = Modifier.fillMaxWidth()) {
                                    ListItem(
                                        headlineContent = { Text(w) },
                                        trailingContent = {
                                            IconButton(onClick = { vm.removeBlockWord(w) }) {
                                                Icon(Icons.Default.Delete, contentDescription = "移除")
                                            }
                                        },
                                    )
                                }
                            }
                        }
                    }
                }
                else -> {
                    if (blockedTopics.isEmpty()) {
                        EmptyView("暂无定时屏蔽主题（可在帖子列表长按添加）")
                    } else {
                        LazyColumn(
                            contentPadding = PaddingValues(12.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier.fillMaxSize(),
                        ) {
                            items(blockedTopics.size, key = { blockedTopics[it].tid }) { idx ->
                                val rule = blockedTopics[idx]
                                val expireStr = if (rule.expireAtMs <= 0L) {
                                    "永久"
                                } else {
                                    "至 ${SimpleDateFormat("MM-dd HH:mm", Locale.getDefault()).format(Date(rule.expireAtMs))}"
                                }
                                Card(
                                    modifier = Modifier.fillMaxWidth().clickable {
                                        nav.openTopicAuto(rule.tid, null, null, vm.settings.threadReadMode)
                                    },
                                ) {
                                    ListItem(
                                        headlineContent = { Text(rule.subject.ifBlank { "TID ${rule.tid}" }) },
                                        supportingContent = {
                                            Text(
                                                "方式：${if (rule.mode == "hide") "完全隐藏" else "折叠显示"} · 有效期：$expireStr",
                                                fontSize = 11.5.sp,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            )
                                        },
                                        trailingContent = {
                                            IconButton(onClick = { vm.removeBlockedTopic(rule.tid) }) {
                                                Icon(Icons.Default.Delete, contentDescription = "解除屏蔽")
                                            }
                                        },
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
