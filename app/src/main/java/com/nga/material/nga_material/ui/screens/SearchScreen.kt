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
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.FilterChip
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.data.Forum
import com.nga.material.nga_material.data.Topic
import com.nga.material.nga_material.ui.components.EmptyView
import com.nga.material.nga_material.ui.components.ErrorRetryView
import com.nga.material.nga_material.ui.components.LoadingView
import com.nga.material.nga_material.ui.components.TopicLongPressDialog
import kotlinx.coroutines.flow.distinctUntilChanged

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SearchScreen(
    vm: AppViewModel,
    nav: NavController,
    initialFid: Int? = null,
    initialForumName: String = "",
) {
    val listState = rememberLazyListState()
    var query by remember { mutableStateOf("") }
    var forumMode by remember { mutableStateOf(false) }
    var includeContent by remember { mutableStateOf(false) }
    var topics by remember { mutableStateOf<List<Topic>>(emptyList()) }
    var forums by remember { mutableStateOf<List<Forum>>(emptyList()) }
    var page by remember { mutableStateOf(1) }
    var maxPage by remember { mutableStateOf(1) }
    var loading by remember { mutableStateOf(false) }
    var loadingMore by remember { mutableStateOf(false) }
    var loadMoreFailed by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var searched by remember { mutableStateOf(false) }
    var searchTick by remember { mutableStateOf(0) }
    var searchGen by remember { mutableStateOf(0) }
    var longPressTopic by remember { mutableStateOf<Topic?>(null) }

    fun filterTopics(raw: List<Topic>): List<Topic> {
        val now = System.currentTimeMillis()
        val s = vm.settings
        val hiddenTids = s.blockedTopics
            .filter { it.mode == "hide" && (it.expireAtMs == 0L || it.expireAtMs > now) }
            .map { it.tid }
            .toSet()
        return raw.filter { t ->
            if (t.tid != null && t.tid in hiddenTids) return@filter false
            val uidStr = t.authorId?.toString()
            if (uidStr != null && uidStr in s.blockUsers) return@filter false
            if (!t.author.isNullOrBlank() && t.author in s.blockUsers) return@filter false
            if (s.blockWords.any { w -> w.isNotBlank() && t.subject.contains(w, ignoreCase = true) }) return@filter false
            true
        }
    }

    LaunchedEffect(searchTick) {
        if (searchTick <= 0) return@LaunchedEffect
        val keyword = query.trim()
        if (keyword.isEmpty()) {
            vm.emit("请输入搜索关键词")
            return@LaunchedEffect
        }
        val myGen = ++searchGen
        loading = true
        error = null
        loadMoreFailed = false
        searched = true
        topics = emptyList()
        forums = emptyList()
        page = 1
        maxPage = 1
        if (forumMode && initialFid == null) {
            runCatchingCancellable { vm.forumRepo.searchForums(keyword) }
                .onSuccess { if (searchGen == myGen) forums = it }
                .onFailure { if (searchGen == myGen) error = it.message ?: "搜索失败" }
        } else {
            runCatchingCancellable {
                vm.topicRepo.searchTopics(keyword, fid = initialFid, page = 1, content = includeContent)
            }
                .onSuccess {
                    if (searchGen == myGen) {
                        topics = filterTopics(it.topics).distinctBy { t -> t.tid }
                        maxPage = it.maxPage
                    }
                }
                .onFailure { if (searchGen == myGen) error = it.message ?: "搜索失败" }
        }
        if (searchGen == myGen) loading = false
    }

    LaunchedEffect(listState, forumMode, loadMoreFailed) {
        snapshotFlow {
            val last = listState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0
            last to topics.size
        }.distinctUntilChanged().collect { (last, count) ->
            if (!forumMode && searched && count > 0 && last >= count - 3 && page < maxPage && !loading && !loadingMore && !loadMoreFailed) {
                val myGen = searchGen
                loadingMore = true
                val nextPage = page + 1
                runCatchingCancellable {
                    vm.topicRepo.searchTopics(query.trim(), fid = initialFid, page = nextPage, content = includeContent)
                }
                    .onSuccess {
                        if (searchGen == myGen) {
                            topics = (topics + filterTopics(it.topics)).distinctBy { t -> t.tid }
                            page = nextPage
                            maxPage = it.maxPage
                        }
                    }
                    .onFailure {
                        if (searchGen == myGen) loadMoreFailed = true
                    }
                if (searchGen == myGen) loadingMore = false
            }
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    if (initialFid != null || nav.previousBackStackEntry != null) {
                        IconButton(onClick = {
                            if (nav.previousBackStackEntry != null) nav.popBackStack()
                        }) {
                            Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                        }
                    }
                },
                title = { Text(if (initialForumName.isNotBlank()) "版内搜索 · $initialForumName" else "搜索") },
            )
        },
    ) { padding ->
        Column(modifier = Modifier.padding(padding).fillMaxSize()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                OutlinedTextField(
                    value = query,
                    onValueChange = { query = it },
                    label = { Text(if (forumMode && initialFid == null) "搜索版块名称或 FID" else "搜索帖子关键词") },
                    singleLine = true,
                    modifier = Modifier.weight(1f),
                )
                Spacer(Modifier.width(8.dp))
                Button(onClick = { searchTick++ }) { Text("搜索") }
            }
            Row(
                modifier = Modifier.padding(horizontal = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                ModeChip("搜索帖子", selected = !forumMode || initialFid != null) { forumMode = false }
                if (initialFid == null) {
                    ModeChip("搜索版块", selected = forumMode) { forumMode = true }
                }
                if (!forumMode || initialFid != null) {
                    FilterChip(
                        selected = includeContent,
                        onClick = { includeContent = !includeContent },
                        label = { Text("包含正文", fontSize = 12.sp) },
                    )
                }
            }
            when {
                loading -> LoadingView()
                error != null -> ErrorRetryView(error!!, onRetry = { searchTick++ }, vm = vm)
                !searched -> EmptyView("输入关键词开始搜索")
                forumMode && initialFid == null && forums.isEmpty() -> EmptyView("未找到匹配版块")
                (!forumMode || initialFid != null) && topics.isEmpty() -> EmptyView("未找到相关帖子")
                forumMode && initialFid == null -> LazyColumn(
                    contentPadding = PaddingValues(12.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier.fillMaxSize(),
                ) {
                    items(forums.size, key = { forums[it].key }) { idx ->
                        val forum = forums[idx]
                        Card(
                            modifier = Modifier.fillMaxWidth().clip(androidx.compose.foundation.shape.RoundedCornerShape(12.dp)).clickable {
                                nav.openForum(forum.fid, forum.name, forum.type)
                            },
                        ) {
                            ListItem(
                                headlineContent = { Text(forum.name) },
                                supportingContent = { Text("FID ${forum.fid}") },
                                leadingContent = { Icon(Icons.Default.Search, contentDescription = null) },
                            )
                        }
                    }
                }
                else -> {
                    val readTids = remember(vm.history) { vm.history.map { it.tid }.toSet() }
                    LazyColumn(
                        state = listState,
                        contentPadding = PaddingValues(12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.fillMaxSize(),
                    ) {
                        items(topics.size, key = { topics[it].tid ?: it }) { idx ->
                            val topic = topics[idx]
                            TopicRow(
                                topic = topic,
                                listFontScale = vm.settings.listFontScale,
                                readTids = readTids,
                                userNotes = vm.settings.userNotes,
                                showForumName = initialFid == null,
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
                                Text(
                                    "加载更多…",
                                    fontSize = 12.sp,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.padding(12.dp),
                                )
                            }
                        } else if (loadMoreFailed) {
                            item {
                                androidx.compose.material3.TextButton(
                                    onClick = {
                                        loadMoreFailed = false
                                    },
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Text("加载更多失败，点击重试")
                                }
                            }
                        } else if (page >= maxPage && topics.isNotEmpty()) {
                            item {
                                Text(
                                    "没有更多结果了",
                                    fontSize = 12.sp,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.padding(12.dp),
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    longPressTopic?.let { topic ->
        TopicLongPressDialog(
            vm = vm,
            topic = topic,
            onDismiss = { longPressTopic = null },
            onOpenTopic = {
                longPressTopic = null
                topic.tid?.let { tid ->
                    vm.recordHistory(tid, topic.fid, topic.subject, topic.author)
                    nav.openTopicAuto(tid, topic.fid, topic.authorId, vm.settings.threadReadMode)
                }
            },
        )
    }
}

@Composable
private fun ModeChip(text: String, selected: Boolean, onClick: () -> Unit) {
    val scheme = MaterialTheme.colorScheme
    Surface(
        shape = CircleShape,
        color = if (selected) scheme.primaryContainer else scheme.surfaceContainerHighest,
        modifier = Modifier.clip(CircleShape).clickable(onClick = onClick),
    ) {
        Text(
            text = text,
            fontSize = 12.5.sp,
            color = if (selected) scheme.onPrimaryContainer else scheme.onSurfaceVariant,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
        )
    }
}
