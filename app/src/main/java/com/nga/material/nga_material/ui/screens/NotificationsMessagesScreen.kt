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
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.data.MessageConversation
import com.nga.material.nga_material.data.NotificationData
import com.nga.material.nga_material.data.NotificationItem
import com.nga.material.nga_material.ui.components.EmptyView
import com.nga.material.nga_material.ui.components.SendMessageDialog
import com.nga.material.nga_material.ui.components.formatTimestamp
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NotificationsMessagesScreen(vm: AppViewModel, nav: NavController) {
    val scope = rememberCoroutineScope()
    var tab by remember { mutableStateOf(0) }
    var interactionsOnly by remember { mutableStateOf(true) }
    var notificationData by remember { mutableStateOf<NotificationData?>(null) }
    var conversations by remember { mutableStateOf<List<MessageConversation>>(emptyList()) }
    var msgPage by remember { mutableStateOf(1) }
    var msgNextPage by remember { mutableStateOf(0) }
    var loading by remember { mutableStateOf(true) }
    var loadingMore by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var refreshTick by remember { mutableStateOf(0) }
    var showSendDialog by remember { mutableStateOf(false) }

    val loggedIn = vm.defaultAccount != null

    LaunchedEffect(tab, refreshTick, loggedIn) {
        if (!loggedIn) {
            loading = false
            return@LaunchedEffect
        }
        loading = true
        error = null
        if (tab == 0) {
            runCatchingCancellable { vm.messageRepo.getNotifications() }
                .onSuccess {
                    notificationData = it
                    vm.unreadCount = it.unread
                }
                .onFailure { error = it.message ?: "加载通知失败" }
        } else {
            runCatchingCancellable { vm.messageRepo.getMessageList(1) }
                .onSuccess {
                    conversations = it.conversations
                    msgPage = it.currentPage
                    msgNextPage = it.nextPage
                }
                .onFailure { error = it.message ?: "加载私信失败" }
        }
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
                title = { Text("通知与私信") },
                actions = {
                    if (tab == 1 && loggedIn) {
                        TextButton(onClick = { showSendDialog = true }) { Text("新建私信") }
                    }
                    IconButton(onClick = { refreshTick++ }) {
                        Icon(Icons.Default.Refresh, contentDescription = "刷新")
                    }
                },
            )
        },
    ) { padding ->
        androidx.compose.material3.pulltorefresh.PullToRefreshBox(
            isRefreshing = loading,
            onRefresh = { refreshTick++ },
            modifier = Modifier.padding(padding).fillMaxSize(),
        ) {
        Column(modifier = Modifier.fillMaxSize()) {
            TabRow(selectedTabIndex = tab) {
                Tab(selected = tab == 0, onClick = { tab = 0 }, text = {
                    Text(if (vm.unreadCount > 0) "提醒通知（${vm.unreadCount}）" else "提醒通知")
                })
                Tab(selected = tab == 1, onClick = { tab = 1 }, text = { Text("私信会话") })
            }
            if (!loggedIn) {
                Column(
                    modifier = Modifier.fillMaxSize(),
                    verticalArrangement = Arrangement.Center,
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text("登录后可查看通知与私信", color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Spacer(Modifier.padding(top = 8.dp))
                    Button(onClick = { nav.navigate(Routes.LOGIN) }) { Text("去登录") }
                }
                return@Column
            }
            when {
                loading -> EmptyView("加载中…")
                error != null -> Column(
                    modifier = Modifier.fillMaxSize(),
                    verticalArrangement = Arrangement.Center,
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(error ?: "加载失败")
                    TextButton(onClick = { refreshTick++ }) { Text("重试") }
                }
                tab == 0 -> {
                    val allItems = notificationData?.all ?: emptyList()
                    val items = if (interactionsOnly) {
                        allItems.filter { it.kind != "system" && it.kind != "pm" && it.kind != "message" && it.kind != "sys" }
                    } else allItems
                    Row(
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text("共 ${items.size} 条", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                        TextButton(onClick = { interactionsOnly = !interactionsOnly }) {
                            Text(if (interactionsOnly) "查看全部" else "只看互动")
                        }
                    }
                    if (items.isEmpty()) {
                        EmptyView("暂无通知")
                    } else {
                        LazyColumn(
                            contentPadding = PaddingValues(12.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier.fillMaxSize(),
                        ) {
                            items(items.size, key = { items[it].id + it.hashCode() }) { idx ->
                                val item = items[idx]
                                NotificationCard(
                                    item = item,
                                    onClick = {
                                        if (item.kind == "pm" || item.kind == "message") {
                                            if (item.aboutId > 0) nav.openMessage(item.aboutId) else tab = 1
                                        } else if (item.aboutId > 0) {
                                            val targetPid = when {
                                                item.aboutId2 > 0 -> item.aboutId2
                                                item.aboutId3 > 0 -> item.aboutId3
                                                else -> null
                                            }
                                            nav.openTopic(
                                                tid = item.aboutId,
                                                page = if (item.aboutId4 > 0) item.aboutId4 else 1,
                                                pid = targetPid,
                                            )
                                        } else {
                                            vm.emit(item.text.ifBlank { "系统通知" })
                                        }
                                    },
                                )
                            }
                        }
                    }
                }
                else -> {
                    if (conversations.isEmpty()) {
                        EmptyView("暂无私信会话")
                    } else {
                        LazyColumn(
                            contentPadding = PaddingValues(12.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier.fillMaxSize(),
                        ) {
                            items(conversations.size, key = { conversations[it].mid }) { idx ->
                                val conv = conversations[idx]
                                Card(modifier = Modifier.fillMaxWidth()) {
                                    ListItem(
                                        headlineContent = {
                                            Text(
                                                conv.subject.ifBlank { "（无标题）" },
                                                maxLines = 2,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                        },
                                        supportingContent = {
                                            Text(
                                                listOfNotNull(
                                                    conv.lastFromUsername.ifBlank { conv.fromUsername }.takeIf { it.isNotBlank() },
                                                    "${conv.postsNum} 条",
                                                    formatTimestamp(conv.lastModify * 1000L).takeIf { it.isNotBlank() },
                                                ).joinToString(" · "),
                                                fontSize = 11.sp,
                                            )
                                        },
                                        modifier = Modifier.clickable {
                                            nav.openMessage(conv.mid)
                                        },
                                    )
                                }
                            }
                            if (msgNextPage > msgPage) {
                                item {
                                    TextButton(
                                        modifier = Modifier.fillMaxWidth(),
                                        enabled = !loadingMore,
                                        onClick = {
                                            scope.launch {
                                                loadingMore = true
                                                runCatchingCancellable { vm.messageRepo.getMessageList(msgPage + 1) }
                                                    .onSuccess {
                                                        conversations = conversations + it.conversations
                                                        msgPage = it.currentPage
                                                        msgNextPage = it.nextPage
                                                    }
                                                    .onFailure { vm.emit("加载更多失败：${it.message}") }
                                                loadingMore = false
                                            }
                                        },
                                    ) { Text(if (loadingMore) "加载中…" else "加载更多") }
                                }
                            }
                        }
                    }
                }
            }
        }
        }
    }

    if (showSendDialog) {
        SendMessageDialog(vm = vm, onDismiss = {
            showSendDialog = false
            refreshTick++
        })
    }
}

@Composable
private fun NotificationCard(item: NotificationItem, onClick: () -> Unit) {
    val kindLabel = when (item.kind) {
        "reply" -> "回复"
        "at", "mention" -> "@我"
        "like", "recommend" -> "赞踩"
        "pm", "message" -> "私信"
        "system", "sys" -> "系统"
        else -> item.kind.ifBlank { "通知" }
    }
    Card(modifier = Modifier.fillMaxWidth().clickable(onClick = onClick)) {
        Column(modifier = Modifier.padding(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = "${item.fromName.ifBlank { "系统" }} · $kindLabel",
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.weight(1f),
                )
                Text(
                    formatTimestamp(item.time * 1000L),
                    fontSize = 11.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Spacer(Modifier.width(4.dp))
            Text(
                text = item.text.ifBlank { "查看详情" },
                fontSize = 13.sp,
                maxLines = 3,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(top = 4.dp),
            )
        }
    }
}
