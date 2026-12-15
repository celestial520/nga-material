package com.nga.material.nga_material.ui.screens

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.data.Topic
import com.nga.material.nga_material.data.UserInfo
import com.nga.material.nga_material.ui.components.BbBlocksView
import com.nga.material.nga_material.ui.components.EmptyView
import com.nga.material.nga_material.ui.components.ErrorRetryView
import com.nga.material.nga_material.ui.components.LoadingView
import com.nga.material.nga_material.ui.components.SendMessageDialog
import com.nga.material.nga_material.ui.components.TopicLongPressDialog
import com.nga.material.nga_material.ui.components.UserAvatar
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun UserProfileScreen(
    vm: AppViewModel,
    nav: NavController,
    uid: String,
    initialName: String = "",
) {
    val scope = rememberCoroutineScope()
    var resolvedUid by remember(uid) { mutableStateOf(uid.trim()) }
    var info by remember { mutableStateOf<UserInfo?>(null) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var refreshTick by remember { mutableStateOf(0) }
    var tab by remember { mutableStateOf(0) }
    var contentLoading by remember { mutableStateOf(false) }
    var loadingMore by remember { mutableStateOf(false) }

    var topics by remember { mutableStateOf<List<Topic>>(emptyList()) }
    var topicsPage by remember { mutableStateOf(1) }
    var topicsMaxPage by remember { mutableStateOf(1) }

    var replies by remember { mutableStateOf<List<Topic>>(emptyList()) }
    var repliesPage by remember { mutableStateOf(1) }
    var repliesMaxPage by remember { mutableStateOf(1) }

    var favourites by remember { mutableStateOf<List<Topic>>(emptyList()) }
    var favPage by remember { mutableStateOf(1) }
    var favMaxPage by remember { mutableStateOf(1) }

    var longPressTopic by remember { mutableStateOf<Topic?>(null) }
    var showSendPm by remember { mutableStateOf(false) }
    val listState = rememberLazyListState()

    val isSelf = vm.defaultAccount?.uid == resolvedUid && resolvedUid.isNotEmpty()
    val tabs = if (isSelf) listOf("主题", "回复", "收藏", "签名") else listOf("主题", "回复", "签名")
    val signatureIndex = if (isSelf) 3 else 2

    LaunchedEffect(uid, initialName, refreshTick) {
        loading = true
        error = null
        val targetUid = uid.trim()
        val res = runCatchingCancellable {
            if (targetUid.isNotEmpty() && targetUid.toIntOrNull() != null) {
                vm.userRepo.getUserInfo(targetUid)
            } else if (initialName.isNotBlank()) {
                vm.userRepo.getUserInfoByName(initialName)
            } else {
                UserInfo()
            }
        }
        res.onSuccess {
            info = it
            if (it.uid > 0) resolvedUid = it.uid.toString()
        }.onFailure {
            error = it.message ?: "加载用户信息失败"
        }
        loading = false
    }

    LaunchedEffect(tab, resolvedUid, refreshTick) {
        val authorUid = resolvedUid.toIntOrNull() ?: return@LaunchedEffect
        if (tab == signatureIndex) return@LaunchedEffect
        contentLoading = true
        when {
            tab == 0 -> runCatchingCancellable { vm.topicRepo.getTopicList(authorId = authorUid, page = 1) }
                .onSuccess {
                    topics = it.topics.distinctBy { t -> t.tid }
                    topicsPage = 1
                    topicsMaxPage = it.maxPage
                }
            tab == 1 -> runCatchingCancellable { vm.topicRepo.getTopicList(authorId = authorUid, page = 1, searchPost = true) }
                .onSuccess {
                    replies = it.topics.distinctBy { t -> t.tid }
                    repliesPage = 1
                    repliesMaxPage = it.maxPage
                }
            tab == 2 && isSelf -> runCatchingCancellable { vm.topicRepo.getFavouriteTopicList(1) }
                .onSuccess {
                    favourites = it.topics.distinctBy { t -> t.tid }
                    favPage = 1
                    favMaxPage = it.maxPage
                }
        }
        contentLoading = false
    }

    LaunchedEffect(listState, tab, resolvedUid) {
        snapshotFlow {
            val last = listState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0
            val total = listState.layoutInfo.totalItemsCount
            last to total
        }.distinctUntilChanged().collect { (last, total) ->
            val authorUid = resolvedUid.toIntOrNull() ?: return@collect
            if (total == 0 || last < total - 3 || loadingMore || contentLoading || tab == signatureIndex) return@collect
            when {
                tab == 0 && topicsPage < topicsMaxPage -> {
                    loadingMore = true
                    val next = topicsPage + 1
                    runCatchingCancellable { vm.topicRepo.getTopicList(authorId = authorUid, page = next) }
                        .onSuccess {
                            topics = (topics + it.topics).distinctBy { t -> t.tid }
                            topicsPage = next
                            topicsMaxPage = it.maxPage
                        }
                    loadingMore = false
                }
                tab == 1 && repliesPage < repliesMaxPage -> {
                    loadingMore = true
                    val next = repliesPage + 1
                    runCatchingCancellable { vm.topicRepo.getTopicList(authorId = authorUid, page = next, searchPost = true) }
                        .onSuccess {
                            replies = (replies + it.topics).distinctBy { t -> t.tid }
                            repliesPage = next
                            repliesMaxPage = it.maxPage
                        }
                    loadingMore = false
                }
                tab == 2 && isSelf && favPage < favMaxPage -> {
                    loadingMore = true
                    val next = favPage + 1
                    runCatchingCancellable { vm.topicRepo.getFavouriteTopicList(next) }
                        .onSuccess {
                            favourites = (favourites + it.topics).distinctBy { t -> t.tid }
                            favPage = next
                            favMaxPage = it.maxPage
                        }
                    loadingMore = false
                }
            }
        }
    }

    val effectiveName = info?.username?.takeIf { it.isNotBlank() } ?: initialName.ifBlank {
        if (resolvedUid.isNotBlank()) "UID $resolvedUid" else "用户资料"
    }
    val followed = resolvedUid.isNotEmpty() && vm.settings.followedUsers.containsKey(resolvedUid)

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    IconButton(onClick = { nav.popBackStack() }) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                    }
                },
                title = { Text(effectiveName, maxLines = 1) },
                actions = {
                    IconButton(onClick = { refreshTick++ }) {
                        Icon(Icons.Default.Refresh, contentDescription = "刷新")
                    }
                },
            )
        },
    ) { padding ->
        PullToRefreshBox(
            isRefreshing = loading && info != null,
            onRefresh = { refreshTick++ },
            modifier = Modifier.padding(padding).fillMaxSize(),
        ) {
            when {
                loading && info == null -> LoadingView()
                error != null && info == null -> ErrorRetryView(error!!, onRetry = { refreshTick++ }, vm = vm)
                else -> {
                    val u = info
                    Column(modifier = Modifier.fillMaxSize()) {
                        Card(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(12.dp),
                            colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow),
                        ) {
                            Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Box(
                                        modifier = Modifier
                                            .clip(CircleShape)
                                            .clickable {
                                                val url = u?.avatarUrl
                                                    ?: "https://img4.nga.cn/ngabbs/nga_classic/avatar/$resolvedUid"
                                                nav.openPhoto(url)
                                            },
                                    ) {
                                        UserAvatar(
                                            uid = resolvedUid,
                                            name = effectiveName,
                                            avatarUrl = u?.avatarUrl,
                                            size = 56,
                                            cornerRadius = 12,
                                        )
                                    }
                                    Spacer(Modifier.width(12.dp))
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(effectiveName, fontWeight = FontWeight.Bold, fontSize = 17.sp)
                                        val metaParts = buildList {
                                            if (resolvedUid.isNotBlank()) add("UID $resolvedUid")
                                            if (!u?.group.isNullOrBlank()) add(u!!.group)
                                            if (u != null && u.postCount > 0) add("发帖 ${u.postCount}")
                                            if (u?.fame != null) add("威望 ${String.format(Locale.ROOT, "%.1f", u.fame / 10.0)}")
                                            val formattedReg = formatRegDateText(u?.regDate)
                                            if (formattedReg.isNotEmpty()) add("注册 $formattedReg")
                                        }
                                        if (metaParts.isNotEmpty()) {
                                            Text(
                                                metaParts.joinToString(" · "),
                                                fontSize = 11.5.sp,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                                modifier = Modifier.padding(top = 2.dp),
                                            )
                                        }
                                    }
                                }
                                if (resolvedUid.isNotEmpty() && !isSelf) {
                                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                        OutlinedButton(onClick = {
                                            vm.setFollowedUser(resolvedUid, effectiveName, !followed)
                                            vm.emit(if (followed) "已取消关注" else "已关注 $effectiveName")
                                        }) {
                                            Text(if (followed) "已关注" else "+ 关注")
                                        }
                                        OutlinedButton(onClick = { showSendPm = true }) {
                                            Text("发私信")
                                        }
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
                                    Column(
                                        modifier = Modifier
                                            .fillMaxSize()
                                            .verticalScroll(rememberScrollState())
                                            .padding(12.dp),
                                    ) {
                                        Card(modifier = Modifier.fillMaxWidth()) {
                                            BbBlocksView(
                                                raw = sign,
                                                fontScale = vm.settings.fontScale,
                                                lineHeightMult = vm.settings.lineHeight,
                                                onOpenImage = { url -> nav.openPhoto(url) },
                                                onOpenTid = { t -> nav.openTopic(t) },
                                                onOpenFid = { f, t -> nav.openForum(f, "版块 $f", t) },
                                                modifier = Modifier.padding(14.dp),
                                            )
                                        }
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
                                        state = listState,
                                        contentPadding = PaddingValues(12.dp),
                                        verticalArrangement = Arrangement.spacedBy(8.dp),
                                        modifier = Modifier.fillMaxSize(),
                                    ) {
                                        items(list.size, key = { list[it].tid ?: it }) { idx ->
                                            val topic = list[idx]
                                            TopicRow(
                                                topic = topic,
                                                listFontScale = vm.settings.listFontScale,
                                                readTids = vm.history.map { it.tid }.toSet(),
                                                userNotes = vm.settings.userNotes,
                                                showForumName = true,
                                                onClick = {
                                                    val tid = topic.tid ?: return@TopicRow
                                                    vm.recordHistory(tid, topic.fid, topic.subject, topic.author)
                                                    nav.openTopicAuto(tid, topic.fid, topic.authorId, vm.settings.threadReadMode)
                                                },
                                                onLongClick = { longPressTopic = topic },
                                            )
                                        }
                                        if (loadingMore) {
                                            item {
                                                Box(
                                                    modifier = Modifier.fillMaxWidth().padding(vertical = 14.dp),
                                                    contentAlignment = Alignment.Center,
                                                ) {
                                                    CircularProgressIndicator(modifier = Modifier.size(20.dp), strokeWidth = 2.dp)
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
        }
    }

    longPressTopic?.let { t ->
        TopicLongPressDialog(
            vm = vm,
            topic = t,
            onDismiss = { longPressTopic = null },
            onOpenTopic = {
                longPressTopic = null
                t.tid?.let { id ->
                    vm.recordHistory(id, t.fid, t.subject, t.author)
                    nav.openTopicAuto(id, t.fid, t.authorId, vm.settings.threadReadMode)
                }
            },
        )
    }

    if (showSendPm && resolvedUid.isNotEmpty()) {
        SendMessageDialog(vm = vm, initialRecipient = resolvedUid, onDismiss = { showSendPm = false })
    }
}

private fun formatRegDateText(raw: String?): String {
    if (raw.isNullOrBlank()) return ""
    val sec = raw.trim().toLongOrNull()
    if (sec != null && sec > 1_000_000L) {
        val ms = if (sec > 1_000_000_000_000L) sec else sec * 1000L
        return SimpleDateFormat("yyyy-MM-dd", Locale.getDefault()).format(Date(ms))
    }
    return raw.trim()
}
