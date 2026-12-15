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
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.data.Topic
import com.nga.material.nga_material.data.UserInfo
import com.nga.material.nga_material.ui.components.EmptyView
import com.nga.material.nga_material.ui.components.ErrorRetryView
import com.nga.material.nga_material.ui.components.LoadingView
import com.nga.material.nga_material.ui.components.UserAvatar

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun UserProfileScreen(
    vm: AppViewModel,
    nav: NavController,
    uid: String,
    initialName: String,
) {
    var info by remember { mutableStateOf<UserInfo?>(null) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var refreshTick by remember { mutableStateOf(0) }
    var tab by remember { mutableStateOf(0) }
    var contentLoading by remember { mutableStateOf(false) }
    var topics by remember { mutableStateOf<List<Topic>>(emptyList()) }
    var replies by remember { mutableStateOf<List<Topic>>(emptyList()) }
    var favourites by remember { mutableStateOf<List<Topic>>(emptyList()) }

    val isSelf = vm.defaultAccount?.uid == uid
    val tabs = if (isSelf) listOf("主题", "回复", "收藏", "签名") else listOf("主题", "回复", "签名")
    val signatureIndex = if (isSelf) 3 else 2

    LaunchedEffect(uid, refreshTick) {
        loading = true
        error = null
        runCatchingCancellable { vm.userRepo.getUserInfo(uid) }
            .onSuccess { info = it }
            .onFailure { error = it.message ?: "加载用户信息失败" }
        loading = false
    }

    LaunchedEffect(tab, uid, refreshTick) {
        val authorUid = uid.toIntOrNull() ?: return@LaunchedEffect
        if (tab == signatureIndex) return@LaunchedEffect
        contentLoading = true
        when {
            tab == 0 -> runCatchingCancellable { vm.topicRepo.getTopicList(authorId = authorUid, page = 1) }
                .onSuccess { topics = it.topics }
            tab == 1 -> runCatchingCancellable { vm.topicRepo.getTopicList(authorId = authorUid, page = 1, searchPost = true) }
                .onSuccess { replies = it.topics }
            tab == 2 && isSelf -> runCatchingCancellable { vm.topicRepo.getFavouriteTopicList(1) }
                .onSuccess { favourites = it.topics }
        }
        contentLoading = false
    }

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    IconButton(onClick = { nav.popBackStack() }) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                    }
                },
                title = { Text(info?.username ?: initialName.ifBlank { "用户 UID $uid" }, maxLines = 1) },
                actions = {
                    IconButton(onClick = { refreshTick++ }) {
                        Icon(Icons.Default.Refresh, contentDescription = "刷新")
                    }
                },
            )
        },
    ) { padding ->
        Column(modifier = Modifier.padding(padding).fillMaxSize()) {
            when {
                loading && info == null -> LoadingView()
                error != null && info == null -> ErrorRetryView(error!!, onRetry = { refreshTick++ }, vm = vm)
                else -> {
                    val u = info
                    Card(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(12.dp),
                        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow),
                    ) {
                        Row(
                            modifier = Modifier.padding(14.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            androidx.compose.foundation.layout.Box(
                                modifier = Modifier.clickable {
                                    val url = u?.avatarUrl ?: "https://img4.nga.cn/ngabbs/nga_classic/avatar/$uid"
                                    nav.openPhoto(url)
                                },
                            ) {
                                UserAvatar(
                                    uid = uid,
                                    name = u?.username ?: initialName,
                                    avatarUrl = u?.avatarUrl,
                                    size = 56,
                                )
                            }
                            Spacer(Modifier.width(12.dp))
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    u?.username ?: initialName.ifBlank { "UID $uid" },
                                    fontWeight = FontWeight.Bold,
                                    fontSize = 17.sp,
                                )
                                Text(
                                    "UID $uid" +
                                        (if (u != null && u.postCount > 0) " · 发帖 ${u.postCount}" else "") +
                                        (if (u != null && u.regDate.isNotBlank()) " · 注册 ${u.regDate}" else ""),
                                    fontSize = 11.5.sp,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.padding(top = 2.dp),
                                )
                                if (!u?.signature.isNullOrBlank()) {
                                    Text(
                                        u!!.signature,
                                        fontSize = 12.sp,
                                        maxLines = 2,
                                        modifier = Modifier.padding(top = 4.dp),
                                    )
                                }
                            }
                        }
                    }
                    TabRow(selectedTabIndex = tab) {
                        for ((index, label) in tabs.withIndex()) {
                            Tab(selected = tab == index, onClick = { tab = index }, text = { Text(label) })
                        }
                    }
                    when {
                        contentLoading -> EmptyView("加载中…")
                        tab == signatureIndex -> {
                            val sign = u?.signature
                            if (sign.isNullOrBlank()) {
                                EmptyView("该用户没有签名")
                            } else {
                                Card(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(12.dp),
                                ) {
                                    Text(
                                        sign,
                                        fontSize = 14.sp,
                                        lineHeight = 21.sp,
                                        modifier = Modifier.padding(14.dp),
                                    )
                                }
                            }
                        }
                        else -> {
                            val list = when {
                                tab == 0 -> topics
                                tab == 1 -> replies
                                else -> favourites
                            }
                            if (list.isEmpty()) {
                                EmptyView("暂无内容")
                            } else {
                                LazyColumn(
                                    contentPadding = PaddingValues(12.dp),
                                    verticalArrangement = Arrangement.spacedBy(8.dp),
                                    modifier = Modifier.fillMaxSize(),
                                ) {
                                    items(list.size, key = { list[it].tid ?: it }) { idx ->
                                        val topic = list[idx]
                                        TopicRow(
                                            topic = topic,
                                            listFontScale = vm.settings.listFontScale,
                                            onClick = {
                                                val tid = topic.tid ?: return@TopicRow
                                                vm.recordHistory(tid, topic.fid, topic.subject, topic.author)
                                                if (vm.settings.threadReadMode == "tree") {
                                                    nav.openTree(tid, topic.fid, topic.authorId)
                                                } else {
                                                    nav.openTopic(tid, topic.fid)
                                                }
                                            },
                                            onLongClick = {
                                                val tid = topic.tid ?: return@TopicRow
                                                vm.recordHistory(tid, topic.fid, topic.subject, topic.author)
                                                nav.openTopic(tid, topic.fid)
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
}
