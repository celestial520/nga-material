package com.nga.material.nga_material.ui.screens

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Send
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.data.MessageItem
import com.nga.material.nga_material.ui.components.formatTimestamp
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MessageDetailScreen(vm: AppViewModel, nav: NavController, did: Int) {
    val scope = rememberCoroutineScope()
    val listState = rememberLazyListState()
    var messages by remember { mutableStateOf<List<MessageItem>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var refreshTick by remember { mutableStateOf(0) }
    var input by remember { mutableStateOf("") }
    var sending by remember { mutableStateOf(false) }
    var page by remember { mutableStateOf(1) }
    var nextPage by remember { mutableStateOf(0) }

    val myUid = vm.defaultAccount?.uid

    LaunchedEffect(refreshTick) {
        loading = true
        error = null
        runCatchingCancellable { vm.messageRepo.getMessageDetail(did, 1) }
            .onSuccess {
                messages = it.messages
                page = it.currentPage
                nextPage = it.nextPage
                if (it.messages.isNotEmpty()) {
                    listState.scrollToItem(it.messages.size - 1)
                }
            }
            .onFailure { error = it.message ?: "加载私信详情失败" }
        loading = false
    }

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    IconButton(onClick = { nav.popBackStack() }) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                    }
                },
                title = { Text(messages.lastOrNull()?.subject?.ifBlank { "私信会话" } ?: "私信会话") },
                actions = {
                    IconButton(onClick = { refreshTick++ }) {
                        Icon(Icons.Default.Refresh, contentDescription = "刷新")
                    }
                },
            )
        },
        bottomBar = {
            Surface(tonalElevation = 3.dp) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .imePadding()
                        .padding(horizontal = 8.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    OutlinedTextField(
                        value = input,
                        onValueChange = { input = it },
                        placeholder = { Text("输入回复内容") },
                        modifier = Modifier.weight(1f),
                        maxLines = 4,
                    )
                    IconButton(
                        enabled = !sending && input.isNotBlank(),
                        onClick = {
                            val text = input.trim()
                            if (text.isEmpty()) return@IconButton
                            if (myUid == null) {
                                vm.emit("请先登录账号")
                                return@IconButton
                            }
                            scope.launch {
                                sending = true
                                runCatchingCancellable {
                                    vm.messageRepo.sendMessage(
                                        recipients = emptyList(),
                                        subject = "",
                                        content = text,
                                        mid = did,
                                    )
                                }.onSuccess {
                                    input = ""
                                    vm.emit("回复已发送")
                                    refreshTick++
                                }.onFailure {
                                    vm.emit("发送失败：${it.message}")
                                }
                                sending = false
                            }
                        },
                    ) {
                        Icon(Icons.Default.Send, contentDescription = "发送")
                    }
                }
            }
        },
    ) { padding ->
        Box(modifier = Modifier.padding(padding).fillMaxSize()) {
            when {
                loading && messages.isEmpty() -> Text(
                    "加载中…",
                    modifier = Modifier.align(Alignment.Center),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                error != null && messages.isEmpty() -> Column(
                    modifier = Modifier.align(Alignment.Center),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(error ?: "加载失败")
                }
                messages.isEmpty() -> Text(
                    "暂无消息",
                    modifier = Modifier.align(Alignment.Center),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                else -> LazyColumn(
                    state = listState,
                    contentPadding = PaddingValues(12.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.fillMaxSize(),
                ) {
                    if (nextPage > page) {
                        item {
                            TextButton(
                                modifier = Modifier.fillMaxWidth(),
                                enabled = !loading,
                                onClick = {
                                    scope.launch {
                                        loading = true
                                        runCatchingCancellable { vm.messageRepo.getMessageDetail(did, page + 1) }
                                            .onSuccess { older ->
                                                val seenIds = messages.map { it.id }.toSet()
                                                val prepend = older.messages.filterNot { it.id in seenIds }
                                                messages = prepend + messages
                                                page = older.currentPage
                                                nextPage = older.nextPage
                                            }
                                            .onFailure { vm.emit("加载历史消息失败：${it.message}") }
                                        loading = false
                                    }
                                },
                            ) {
                                Text(if (loading) "正在加载…" else "加载更早消息（第 ${page + 1} 页）", fontSize = 12.sp)
                            }
                        }
                    }
                    items(messages.size, key = { messages[it].id * 31 + it.hashCode() }) { idx ->
                        val msg = messages[idx]
                        val mine = myUid != null && msg.fromUid.toString() == myUid
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = if (mine) Arrangement.End else Arrangement.Start,
                        ) {
                            Column(
                                horizontalAlignment = if (mine) Alignment.End else Alignment.Start,
                                modifier = Modifier.widthIn(max = 300.dp),
                            ) {
                                Card(
                                    colors = CardDefaults.cardColors(
                                        containerColor = if (mine) {
                                            MaterialTheme.colorScheme.primaryContainer
                                        } else {
                                            MaterialTheme.colorScheme.surfaceContainerHigh
                                        },
                                    ),
                                    shape = RoundedCornerShape(14.dp),
                                ) {
                                    Column(modifier = Modifier.padding(10.dp)) {
                                        Text(
                                            text = msg.fromUsername.ifBlank { "UID ${msg.fromUid}" },
                                            fontSize = 10.5.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = MaterialTheme.colorScheme.primary,
                                            modifier = Modifier.clickable(enabled = msg.fromUid > 0) {
                                                nav.openProfile(msg.fromUid.toString(), msg.fromUsername)
                                            },
                                        )
                                        Text(
                                            text = msg.content,
                                            fontSize = 14.sp,
                                            lineHeight = 20.sp,
                                            modifier = Modifier.padding(top = 4.dp),
                                        )
                                    }
                                }
                                Text(
                                    text = formatTimestamp(msg.addTime * 1000L),
                                    fontSize = 10.sp,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.padding(top = 2.dp),
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
