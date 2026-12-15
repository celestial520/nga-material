package com.nga.material.nga_material.ui.screens

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FavoriteBorder
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.data.Forum
import com.nga.material.nga_material.data.Topic
import com.nga.material.nga_material.ui.components.EmptyView
import com.nga.material.nga_material.ui.components.ErrorRetryView
import com.nga.material.nga_material.ui.components.LoadingView
import com.nga.material.nga_material.ui.components.TopicLongPressDialog
import kotlinx.coroutines.flow.distinctUntilChanged

@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
fun ForumDetailScreen(
    vm: AppViewModel,
    nav: NavController,
    fid: Int,
    initialName: String,
    initialType: Int,
) {
    val listState = rememberLazyListState()

    var title by remember { mutableStateOf(initialName.ifBlank { "版块 $fid" }) }
    var topics by remember { mutableStateOf<List<Topic>>(emptyList()) }
    var subForums by remember { mutableStateOf<List<Forum>>(emptyList()) }
    var selectedSub by remember { mutableStateOf<Forum?>(null) }
    var essential by remember { mutableStateOf(false) }
    var page by remember { mutableStateOf(1) }
    var maxPage by remember { mutableStateOf(1) }
    var loading by remember { mutableStateOf(true) }
    var loadingMore by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var refreshTick by remember { mutableStateOf(0) }
    var longPressTopic by remember { mutableStateOf<Topic?>(null) }
    var expandedBlocked by remember { mutableStateOf(setOf<Int>()) }

    val activeFid = selectedSub?.fid ?: fid
    val activeType = selectedSub?.type ?: initialType
    val forumForFav = Forum(fid, title, initialType)
    val isFav = vm.favouriteForums.any { it.key == forumForFav.key }

    LaunchedEffect(activeFid, activeType, essential, refreshTick) {
        loading = true
        error = null
        runCatching {
            vm.topicRepo.getTopicList(fid = activeFid, type = activeType, page = 1, recommend = essential)
        }.onSuccess {
            if (it.forumName.isNotBlank() && selectedSub == null) title = it.forumName
            subForums = it.subForums
            topics = it.topics.distinctBy { t -> t.tid }
            page = 1
            maxPage = it.maxPage
        }.onFailure {
            error = it.message ?: "加载失败"
        }
        loading = false
    }

    LaunchedEffect(listState) {
        snapshotFlow {
            val last = listState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0
            last to topics.size
        }.distinctUntilChanged().collect { (last, count) ->
            if (count > 0 && last >= count - 3 && page < maxPage && !loadingMore && !loading) {
                loadingMore = true
                val nextPage = page + 1
                runCatching {
                    vm.topicRepo.getTopicList(
                        fid = activeFid,
                        type = activeType,
                        page = nextPage,
                        recommend = essential,
                    )
                }.onSuccess {
                    topics = (topics + it.topics).distinctBy { t -> t.tid }
                    page = nextPage
                    maxPage = it.maxPage
                }
                loadingMore = false
            }
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    IconButton(onClick = { nav.popBackStack() }) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                    }
                },
                title = {
                    Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis)
                },
                actions = {
                    IconButton(onClick = { essential = !essential }) {
                        Icon(
                            Icons.Default.Star,
                            contentDescription = "精华帖",
                            tint = if (essential) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    IconButton(
                        onClick = {
                            if (isFav) vm.removeFavouriteForum(forumForFav) else vm.addFavouriteForum(forumForFav)
                        },
                    ) {
                        Icon(
                            if (isFav) Icons.Default.Favorite else Icons.Default.FavoriteBorder,
                            contentDescription = "收藏版块",
                            tint = if (isFav) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    IconButton(onClick = { refreshTick++ }) {
                        Icon(Icons.Default.Refresh, contentDescription = "刷新")
                    }
                },
            )
        },
        floatingActionButton = {
            FloatingActionButton(onClick = { nav.openPublish(fid) }) {
                Icon(Icons.Default.Add, contentDescription = "发帖")
            }
        },
    ) { padding ->
        Column(modifier = Modifier.padding(padding).fillMaxSize()) {
            if (subForums.isNotEmpty()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(horizontal = 12.dp, vertical = 6.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    SubForumChip(
                        text = "主版块",
                        selected = selectedSub == null,
                        onClick = { selectedSub = null },
                    )
                    for (sf in subForums) {
                        SubForumChip(
                            text = sf.name,
                            selected = selectedSub?.key == sf.key,
                            onClick = { selectedSub = sf },
                        )
                    }
                }
            }
            when {
                loading -> LoadingView()
                error != null -> ErrorRetryView(error!!, onRetry = { refreshTick++ })
                topics.isEmpty() -> EmptyView("暂无帖子")
                else -> {
                    val now = System.currentTimeMillis()
                    val blockedMap = vm.settings.blockedTopics
                        .filter { it.expireAtMs == 0L || it.expireAtMs > now }
                        .associateBy { it.tid }
                    val visible = topics.filter { topic ->
                        val tid = topic.tid ?: return@filter false
                        val uid = (topic.authorId ?: 0).toString()
                        if (vm.settings.blockUsers.contains(uid)) return@filter false
                        val subject = topic.subject
                        if (vm.settings.blockWords.any { w -> w.isNotBlank() && subject.contains(w, ignoreCase = true) }) {
                            return@filter false
                        }
                        val rule = blockedMap[tid]
                        rule == null || rule.mode != "hide"
                    }
                    LazyColumn(
                        state = listState,
                        contentPadding = PaddingValues(12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.fillMaxSize(),
                    ) {
                        items(visible.size, key = { visible[it].tid ?: it }) { index ->
                            val topic = visible[index]
                            val tid = topic.tid ?: 0
                            val rule = blockedMap[tid]
                            val collapsed = rule != null && rule.mode == "collapse" && !expandedBlocked.contains(tid)
                            if (collapsed) {
                                Card(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(14.dp))
                                        .clickable { expandedBlocked = expandedBlocked + tid },
                                    colors = CardDefaults.cardColors(
                                        containerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
                                    ),
                                ) {
                                    Text(
                                        text = "已屏蔽主题：${topic.subject.ifBlank { "点击显示" }}（点击展开）",
                                        fontSize = 13.sp,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        modifier = Modifier.padding(12.dp),
                                    )
                                }
                            } else {
                                TopicRow(
                                    topic = topic,
                                    listFontScale = vm.settings.listFontScale,
                                    onClick = {
                                        val t = topic.tid ?: return@TopicRow
                                        vm.recordHistory(t, topic.fid ?: activeFid, topic.subject, topic.author)
                                        if (vm.settings.threadReadMode == "tree") {
                                            nav.openTree(t, topic.fid ?: activeFid, topic.authorId)
                                        } else {
                                            nav.openTopic(t, topic.fid ?: activeFid)
                                        }
                                    },
                                    onLongClick = { longPressTopic = topic },
                                )
                            }
                        }
                        if (loadingMore) {
                            item {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(12.dp),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text("加载更多…", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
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
                    vm.recordHistory(tid, topic.fid ?: fid, topic.subject, topic.author)
                    nav.openTopic(tid, topic.fid ?: fid)
                }
            },
        )
    }
}

@Composable
fun SubForumChip(text: String, selected: Boolean, onClick: () -> Unit) {
    val scheme = MaterialTheme.colorScheme
    Surface(
        shape = CircleShape,
        color = if (selected) scheme.primaryContainer else scheme.surfaceContainerHighest,
        modifier = Modifier.clip(CircleShape).clickable(onClick = onClick),
    ) {
        Text(
            text = text,
            fontSize = 13.sp,
            color = if (selected) scheme.onPrimaryContainer else scheme.onSurfaceVariant,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun TopicRow(
    topic: Topic,
    listFontScale: Double,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
) {
    val scheme = MaterialTheme.colorScheme
    Card(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .combinedClickable(onClick = onClick, onLongClick = onLongClick),
        colors = CardDefaults.cardColors(containerColor = scheme.surfaceContainerLow),
    ) {
        Column(modifier = Modifier.padding(12.dp)) {
            Text(
                text = topic.subject.ifBlank { "（无标题）" },
                fontSize = (15 * listFontScale).sp,
                fontWeight = FontWeight.Medium,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            val meta = buildString {
                if (!topic.author.isNullOrBlank()) append(topic.author)
                if (topic.replyCount != null) {
                    if (isNotEmpty()) append(" · ")
                    append("${topic.replyCount} 回复")
                }
                if (!topic.lastReplyDate.isNullOrBlank()) {
                    if (isNotEmpty()) append(" · ")
                    append(topic.lastReplyDate)
                }
            }
            if (meta.isNotBlank()) {
                Text(
                    text = meta,
                    fontSize = (11.5 * listFontScale).sp,
                    color = scheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(top = 4.dp),
                )
            }
        }
    }
}
