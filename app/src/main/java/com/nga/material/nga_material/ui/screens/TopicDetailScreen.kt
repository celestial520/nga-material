package com.nga.material.nga_material.ui.screens

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.ChevronLeft
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Undo
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.EditingPostDraft
import com.nga.material.nga_material.core.nga.BbCodeParser
import com.nga.material.nga_material.core.nga.BbParseContext
import com.nga.material.nga_material.core.nga.VoteParser
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.data.Reply
import com.nga.material.nga_material.data.TopicDetailData
import com.nga.material.nga_material.data.TopicUser
import com.nga.material.nga_material.ui.components.BbBlocksView
import com.nga.material.nga_material.ui.components.EmptyView
import com.nga.material.nga_material.ui.components.ErrorRetryView
import com.nga.material.nga_material.ui.components.FavoriteFolderSheet
import com.nga.material.nga_material.ui.components.LoadingView
import com.nga.material.nga_material.ui.components.PollCard
import com.nga.material.nga_material.ui.components.ReplyFloorCard
import com.nga.material.nga_material.ui.components.SaveTopicDialog
import com.nga.material.nga_material.ui.components.SendMessageDialog
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch
import java.util.TreeMap

private data class PageReplyEntry(
    val page: Int,
    val reply: Reply,
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TopicDetailScreen(
    vm: AppViewModel,
    nav: NavController,
    tid: Int,
    fidArg: Int,
    initialPage: Int,
    initialPid: Int,
    authorIdArg: Int,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val listState = rememberLazyListState()

    var pagesData by remember { mutableStateOf<Map<Int, TopicDetailData>>(emptyMap()) }
    var loadingInitial by remember { mutableStateOf(true) }
    var loadingMore by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var basePage by remember { mutableStateOf(initialPage.coerceAtLeast(1)) }
    var totalPage by remember { mutableStateOf(1) }
    var onlyAuthorId by remember { mutableStateOf(authorIdArg.takeIf { it > 0 }) }
    var voteRaw by remember { mutableStateOf<String?>(null) }
    var refreshTick by remember { mutableStateOf(0) }
    var menuExpanded by remember { mutableStateOf(false) }
    var isFavourited by remember { mutableStateOf(false) }
    var jumpPageDialog by remember { mutableStateOf(false) }
    var jumpPageText by remember { mutableStateOf("") }
    var highlightPid by remember { mutableStateOf<Int?>(null) }
    var previousScrollIndex by remember { mutableStateOf<Int?>(null) }
    var jumpedInitialPid by remember { mutableStateOf(false) }
    var messageRecipient by remember { mutableStateOf<String?>(null) }
    var noteTarget by remember { mutableStateOf<Pair<String, String>?>(null) }
    var noteText by remember { mutableStateOf("") }
    var commentTargetPid by remember { mutableStateOf<Int?>(null) }
    var commentText by remember { mutableStateOf("") }
    var commentSending by remember { mutableStateOf(false) }
    var showFolderSheet by remember { mutableStateOf(false) }
    var showSaveDialog by remember { mutableStateOf(false) }
    var hotExpanded by remember { mutableStateOf(false) }
    var quotePopupReply by remember { mutableStateOf<Reply?>(null) }
    var quotePopupLoading by remember { mutableStateOf(false) }

    val primaryDetail = remember(pagesData) {
        pagesData[pagesData.keys.minOrNull() ?: 1] ?: pagesData.values.firstOrNull()
    }
    val mergedUsers = remember(pagesData) {
        LinkedHashMap<String, TopicUser>().apply {
            pagesData.toSortedMap().values.forEach { putAll(it.userList) }
        }
    }
    val mergedGroups = remember(pagesData) {
        LinkedHashMap<String, String>().apply {
            pagesData.toSortedMap().values.forEach { putAll(it.groupList) }
        }
    }
    val allEntries = remember(pagesData) {
        val sorted = TreeMap(pagesData)
        val seenPid = HashSet<Int>()
        val list = ArrayList<PageReplyEntry>()
        for ((p, data) in sorted) {
            for (r in data.replies) {
                val pid = r.pid
                if (pid != null && !seenPid.add(pid)) continue
                list.add(PageReplyEntry(p, r))
            }
        }
        list
    }
    val quoteBodyByPid = remember(allEntries) {
        BbCodeParser.buildQuoteBodyCache(allEntries.map { it.reply.pid to it.reply.content })
    }
    val maxLoadedPage by remember(pagesData) {
        derivedStateOf { pagesData.keys.maxOrNull() ?: basePage }
    }
    val visiblePage by remember(allEntries, pagesData) {
        derivedStateOf {
            val firstIdx = listState.firstVisibleItemIndex
            val entry = allEntries.getOrNull(firstIdx.coerceIn(0, (allEntries.size - 1).coerceAtLeast(0)))
            entry?.page ?: basePage
        }
    }

    val fid = primaryDetail?.fid?.takeIf { it != 0 } ?: fidArg.takeIf { it > 0 } ?: 0
    val offlineMode = remember(tid) { vm.offlineOverride?.firstOrNull()?.tid == tid }

    DisposableEffect(Unit) {
        onDispose {
            if (offlineMode && vm.offlineOverride?.firstOrNull()?.tid == tid) {
                vm.offlineOverride = null
            }
        }
    }

    suspend fun loadSinglePage(pageToLoad: Int, resetAll: Boolean) {
        val offline = if (offlineMode) vm.offlineOverride?.takeIf { it.isNotEmpty() && it.first().tid == tid } else null
        if (offline != null) {
            val nextMap = LinkedHashMap<Int, TopicDetailData>()
            offline.forEachIndexed { idx, d -> nextMap[idx + 1] = d }
            pagesData = nextMap
            voteRaw = nextMap[1]?.voteRaw ?: primaryDetail?.voteRaw
            totalPage = offline.size.coerceAtLeast(1)
            return
        }
        val fetched = vm.topicRepo.getTopicDetail(
            tid = tid,
            page = pageToLoad,
            authorId = onlyAuthorId,
            fid = fidArg.takeIf { it > 0 },
        )
        totalPage = fetched.totalPage.coerceAtLeast(1)
        if (fetched.voteRaw != null) voteRaw = fetched.voteRaw
        val next = if (resetAll) LinkedHashMap() else LinkedHashMap(pagesData)
        next[pageToLoad] = fetched
        pagesData = next
        vm.recordHistory(tid, fetched.fid.takeIf { f -> f != 0 } ?: fidArg.takeIf { f -> f > 0 }, fetched.subject, fetched.authorName)
    }

    // 首次加载或刷新 / 只看作者切换
    LaunchedEffect(tid, basePage, onlyAuthorId, refreshTick) {
        loadingInitial = true
        error = null
        runCatchingCancellable {
            loadSinglePage(basePage, resetAll = true)
        }.onFailure {
            error = it.message ?: "加载失败"
        }
        loadingInitial = false
    }

    // 连续滚动加载下一页（无缝拼接，不替换已有楼层）
    LaunchedEffect(listState) {
        snapshotFlow {
            val last = listState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0
            val total = listState.layoutInfo.totalItemsCount
            last >= total - 3 && total > 0
        }.distinctUntilChanged().collect { nearBottom ->
            val nextPage = maxLoadedPage + 1
            if (nearBottom && !loadingInitial && !loadingMore && !offlineMode &&
                nextPage <= totalPage && !pagesData.containsKey(nextPage)
            ) {
                loadingMore = true
                runCatchingCancellable {
                    loadSinglePage(nextPage, resetAll = false)
                }
                loadingMore = false
            }
        }
    }

    val headerExtraCount = remember(onlyAuthorId, primaryDetail, hotExpanded, voteRaw) {
        var count = 0
        if (onlyAuthorId != null) count++
        val hotPids = primaryDetail?.hotReplies.orEmpty().toSet()
        val hasHot = allEntries.any { it.reply.pid in hotPids && it.reply.lou != 0 }
        if (hasHot) count++
        if (voteRaw != null) count++
        count
    }

    fun itemIndexOfPid(pid: Int): Int {
        val idx = allEntries.indexOfFirst { it.reply.pid == pid }
        return if (idx >= 0) headerExtraCount + idx else -1
    }

    fun jumpToPage(targetPage: Int) {
        val clamped = targetPage.coerceIn(1, totalPage)
        if (pagesData.containsKey(clamped)) {
            val idx = allEntries.indexOfFirst { it.page == clamped }
            if (idx >= 0) {
                scope.launch { listState.animateScrollToItem(headerExtraCount + idx) }
                return
            }
        }
        basePage = clamped
        refreshTick++
        scope.launch { listState.scrollToItem(0) }
    }

    fun jumpToPid(pid: Int) {
        val idx = itemIndexOfPid(pid)
        if (idx >= 0) {
            previousScrollIndex = listState.firstVisibleItemIndex
            highlightPid = pid
            scope.launch { listState.animateScrollToItem(idx) }
            return
        }
        if (offlineMode) {
            vm.emit("离线模式未收录该跨页楼层")
            return
        }
        quotePopupLoading = true
        scope.launch {
            val res = runCatchingCancellable { vm.topicRepo.getTopicByPid(pid, fid = fid.takeIf { it > 0 }) }
            quotePopupLoading = false
            res.onSuccess { d ->
                val target = d.replies.firstOrNull { it.pid == pid } ?: d.replies.firstOrNull()
                if (target != null) {
                    quotePopupReply = target
                } else {
                    vm.emit("目标楼层已删除或不可见")
                }
            }.onFailure {
                vm.emit("未找到目标楼层：${it.message ?: ""}")
            }
        }
    }

    LaunchedEffect(allEntries, initialPid) {
        if (!jumpedInitialPid && initialPid > 0 && allEntries.isNotEmpty()) {
            val idx = itemIndexOfPid(initialPid)
            if (idx >= 0) {
                jumpedInitialPid = true
                listState.scrollToItem(idx)
                highlightPid = initialPid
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
                    Text(
                        primaryDetail?.subject?.ifBlank { "帖子 #$tid" } ?: "帖子 #$tid",
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.clickable {
                            if (basePage != 1 && !pagesData.containsKey(1)) {
                                basePage = 1
                                refreshTick++
                            }
                            scope.launch { listState.animateScrollToItem(0) }
                        },
                    )
                },
                actions = {
                    Box {
                        IconButton(onClick = { menuExpanded = true }) {
                            Icon(Icons.Default.MoreVert, contentDescription = "更多")
                        }
                        DropdownMenu(expanded = menuExpanded, onDismissRequest = { menuExpanded = false }) {
                            DropdownMenuItem(
                                text = { Text(if (onlyAuthorId == null) "只看楼主" else "查看全部楼层") },
                                onClick = {
                                    menuExpanded = false
                                    onlyAuthorId = if (onlyAuthorId == null) {
                                        primaryDetail?.authorId
                                            ?: allEntries.firstOrNull { it.reply.lou == 0 }?.reply?.authorId
                                            ?: allEntries.firstOrNull { it.reply.authorId != null }?.reply?.authorId
                                    } else null
                                    basePage = 1
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("切换递进树阅读") },
                                onClick = {
                                    menuExpanded = false
                                    vm.setThreadReadMode("tree")
                                    nav.openTreeReplace(tid, fid.takeIf { it > 0 }, onlyAuthorId)
                                },
                            )
                            DropdownMenuItem(
                                text = { Text(if (isFavourited) "取消收藏帖子" else "收藏帖子") },
                                onClick = {
                                    menuExpanded = false
                                    if (vm.defaultAccount == null) {
                                        vm.emit("请先登录账号")
                                    } else if (isFavourited) {
                                        scope.launch {
                                            runCatchingCancellable { vm.topicRepo.removeFavoriteTopic(tid) }
                                                .onSuccess {
                                                    isFavourited = false
                                                    vm.emit("已取消收藏")
                                                }
                                                .onFailure { vm.emit("操作失败：${it.message}") }
                                        }
                                    } else {
                                        showFolderSheet = true
                                    }
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("离线保存整帖") },
                                onClick = {
                                    menuExpanded = false
                                    showSaveDialog = true
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("生成分享长图") },
                                onClick = {
                                    menuExpanded = false
                                    nav.openShareCard(tid)
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("复制帖子链接") },
                                onClick = {
                                    menuExpanded = false
                                    val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                                    cm?.setPrimaryClip(ClipData.newPlainText("NGA 链接", vm.topicUrl(tid)))
                                    vm.emit("已复制帖子链接")
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("回到第 1 页主楼") },
                                onClick = {
                                    menuExpanded = false
                                    jumpToPage(1)
                                },
                            )
                            if (totalPage > 1) {
                                DropdownMenuItem(
                                    text = { Text("跳转页码") },
                                    onClick = {
                                        menuExpanded = false
                                        jumpPageText = visiblePage.toString()
                                        jumpPageDialog = true
                                    },
                                )
                            }
                            DropdownMenuItem(
                                text = { Text("在浏览器打开") },
                                onClick = {
                                    menuExpanded = false
                                    runCatchingCancellable {
                                        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(vm.topicUrl(tid))))
                                    }
                                },
                            )
                        }
                    }
                },
            )
        },
    ) { padding ->
        PullToRefreshBox(
            isRefreshing = loadingInitial && allEntries.isNotEmpty(),
            onRefresh = { refreshTick++ },
            modifier = Modifier.padding(padding).fillMaxSize(),
        ) {
            Box(modifier = Modifier.fillMaxSize()) {
                when {
                    loadingInitial && allEntries.isEmpty() -> LoadingView()
                    error != null && allEntries.isEmpty() -> ErrorRetryView(error!!, onRetry = { refreshTick++ }, vm = vm)
                    allEntries.isEmpty() -> EmptyView("暂无内容")
                    else -> {
                        LazyColumn(
                            state = listState,
                            contentPadding = PaddingValues(bottom = 96.dp),
                            modifier = Modifier.fillMaxSize(),
                        ) {
                            if (onlyAuthorId != null) {
                                item(key = "only_author_banner") {
                                    val name = mergedUsers[onlyAuthorId.toString()]?.username?.takeIf { it.isNotBlank() }
                                        ?: primaryDetail?.authorId?.takeIf { it == onlyAuthorId }?.let { primaryDetail.authorName }
                                        ?: "UID $onlyAuthorId"
                                    Surface(
                                        color = MaterialTheme.colorScheme.secondaryContainer,
                                        shape = RoundedCornerShape(10.dp),
                                        modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp),
                                    ) {
                                        Row(
                                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                        ) {
                                            Text(
                                                "正在只看 $name",
                                                fontSize = 12.sp,
                                                color = MaterialTheme.colorScheme.onSecondaryContainer,
                                                modifier = Modifier.weight(1f),
                                            )
                                            TextButton(onClick = {
                                                onlyAuthorId = null
                                                basePage = 1
                                            }) { Text("查看全部") }
                                        }
                                    }
                                }
                            }

                            val hotPids = primaryDetail?.hotReplies.orEmpty().toSet()
                            val hotList = allEntries.map { it.reply }.filter { it.pid in hotPids && it.lou != 0 }.take(10)
                            if (hotList.isNotEmpty()) {
                                item(key = "hot_replies") {
                                    Surface(
                                        color = MaterialTheme.colorScheme.surfaceContainerHigh,
                                        shape = RoundedCornerShape(12.dp),
                                        modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp),
                                    ) {
                                        Column(modifier = Modifier.padding(10.dp)) {
                                            Text(
                                                (if (hotExpanded) "▾ " else "▸ ") + "热门回复（${hotList.size}）",
                                                fontSize = 13.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = MaterialTheme.colorScheme.primary,
                                                modifier = Modifier
                                                    .fillMaxWidth()
                                                    .clickable { hotExpanded = !hotExpanded },
                                            )
                                            if (hotExpanded) {
                                                Spacer(Modifier.height(6.dp))
                                                for (hr in hotList) {
                                                    Text(
                                                        "${hr.authorName.ifBlank { "匿名" }}：${BbCodeParser.cleanCommentContent(hr.content).take(80)}",
                                                        fontSize = 12.sp,
                                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                                        maxLines = 2,
                                                        modifier = Modifier
                                                            .fillMaxWidth()
                                                            .clickable { hr.pid?.let { jumpToPid(it) } }
                                                            .padding(vertical = 4.dp),
                                                    )
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            if (voteRaw != null) {
                                item(key = "poll") {
                                    PollCard(
                                        voteRaw = voteRaw ?: "",
                                        onSubmitVotes = { ids ->
                                            if (vm.defaultAccount == null) {
                                                vm.emit("请先登录账号")
                                            } else {
                                                scope.launch {
                                                    val ok = runCatchingCancellable { vm.topicRepo.submitVote(tid, ids) }.getOrDefault(false)
                                                    if (ok) {
                                                        voteRaw = VoteParser.mergeVotes(voteRaw, ids)
                                                        vm.emit("投票成功")
                                                    } else {
                                                        vm.emit("投票失败，请稍后重试")
                                                    }
                                                }
                                            }
                                        },
                                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                                    )
                                }
                            }

                            items(allEntries.size, key = { idx ->
                                val r = allEntries[idx].reply
                                r.pid ?: (allEntries[idx].page * 10000 + idx)
                            }) { idx ->
                                val entry = allEntries[idx]
                                val reply = entry.reply
                                val userObj = reply.authorId?.let { mergedUsers[it.toString()] }
                                val groupName = userObj?.groupId?.takeIf { it != 0 }?.let { mergedGroups[it.toString()] }
                                val uidStr = reply.authorId?.toString().orEmpty()
                                val isBlocked = uidStr.isNotEmpty() && vm.settings.blockUsers.contains(uidStr)
                                if (isBlocked) {
                                    var showBlockedFloor by remember(reply.pid) { mutableStateOf(false) }
                                    if (!showBlockedFloor) {
                                        Surface(
                                            color = MaterialTheme.colorScheme.surfaceContainerLow,
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .clickable { showBlockedFloor = true }
                                                .padding(horizontal = 14.dp, vertical = 8.dp),
                                        ) {
                                            Text(
                                                "已折叠来自屏蔽用户的 #${reply.lou ?: 0}（点击临时展开）",
                                                fontSize = 12.sp,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            )
                                        }
                                        return@items
                                    }
                                }

                                val parseCtx = remember(reply.pid, reply.authorId, reply.postDateTimestamp, quoteBodyByPid) {
                                    BbParseContext(
                                        authorId = reply.authorId,
                                        tid = tid,
                                        pid = reply.pid,
                                        postDateTimestamp = reply.postDateTimestamp,
                                        quoteBodyByPid = quoteBodyByPid,
                                    )
                                }

                                ReplyFloorCard(
                                    vm = vm,
                                    reply = reply,
                                    user = userObj,
                                    groupName = groupName,
                                    topicAuthorId = primaryDetail?.authorId,
                                    tid = tid,
                                    users = mergedUsers,
                                    isHot = reply.pid != null && reply.pid in hotPids && reply.lou != 0,
                                    highlighted = highlightPid != null && reply.pid == highlightPid,
                                    isFilteringAuthor = onlyAuthorId != null && reply.authorId == onlyAuthorId,
                                    parseContext = parseCtx,
                                    onOpenImage = { url -> nav.openPhoto(url) },
                                    onOpenPid = { pid -> jumpToPid(pid) },
                                    onOpenTid = { targetTid -> nav.openTopic(targetTid) },
                                    onOpenFid = { targetId, fType ->
                                        nav.openForum(targetId, if (fType == 1) "合集 $targetId" else "版块 $targetId", fType)
                                    },
                                    onOpenUser = { uId, uName ->
                                        when {
                                            uId != null && uId > 0 -> nav.openProfile(uId.toString(), uName ?: "")
                                            !uName.isNullOrBlank() -> nav.openProfile("", uName)
                                        }
                                    },
                                    onAvatarMenuOpenProfile = {
                                        reply.authorId?.let { u -> nav.openProfile(u.toString(), userObj?.username ?: reply.authorName) }
                                    },
                                    onAvatarViewOriginal = {
                                        val av = userObj?.avatarUrl ?: reply.authorAvatar
                                        if (av.isNullOrBlank()) vm.emit("该用户未设置头像") else nav.openPhoto(av)
                                    },
                                    onToggleOnlyAuthor = {
                                        reply.authorId?.let { u ->
                                            onlyAuthorId = if (onlyAuthorId == u) null else u
                                            basePage = 1
                                        }
                                    },
                                    onSendMessage = { u -> messageRecipient = u },
                                    onToggleFollow = { u, name ->
                                        val followed = vm.settings.followedUsers.containsKey(u)
                                        vm.setFollowedUser(u, name, !followed)
                                        vm.emit(if (followed) "已取消关注" else "已关注 $name")
                                    },
                                    onEditNote = { u, current ->
                                        noteText = current
                                        noteTarget = u to current
                                    },
                                    onBlockUser = { u ->
                                        vm.addBlockUser(u)
                                        vm.emit("已屏蔽用户 $u")
                                    },
                                    onLike = {
                                        reply.pid?.let { pid ->
                                            scope.launch {
                                                runCatchingCancellable { vm.topicRepo.likeReply(tid, pid) }
                                                    .onSuccess { (msg, change) ->
                                                        pagesData = updateReplyScoreInPages(pagesData, pid, change, isLike = true)
                                                        vm.emit(msg.ifBlank { if (change > 0) "已赞同" else "已取消赞同" })
                                                    }
                                                    .onFailure { vm.emit("操作失败：${it.message}") }
                                            }
                                        }
                                    },
                                    onDislike = {
                                        reply.pid?.let { pid ->
                                            scope.launch {
                                                runCatchingCancellable { vm.topicRepo.dislikeReply(tid, pid) }
                                                    .onSuccess { (msg, change) ->
                                                        pagesData = updateReplyScoreInPages(pagesData, pid, change, isLike = false)
                                                        vm.emit(msg.ifBlank { if (change > 0) "已反对" else "已取消反对" })
                                                    }
                                                    .onFailure { vm.emit("操作失败：${it.message}") }
                                            }
                                        }
                                    },
                                    onReply = {
                                        if (vm.defaultAccount == null) {
                                            vm.emit("请先登录账号")
                                        } else {
                                            val pid = reply.pid ?: 0
                                            val snippet = BbCodeParser.extractQuoteSnippet(reply.content)
                                            vm.pendingQuote = "[quote][pid=$pid,$tid,${reply.lou ?: 0}]Reply[/pid] " +
                                                "${reply.authorName}: $snippet[/quote]\n"
                                            nav.openPublish(fid, tid)
                                        }
                                    },
                                    onComment = {
                                        if (vm.defaultAccount == null) {
                                            vm.emit("请先登录账号")
                                        } else if (reply.pid != null) {
                                            commentTargetPid = reply.pid
                                            commentText = ""
                                        }
                                    },
                                    onEdit = {
                                        if (vm.defaultAccount == null) {
                                            vm.emit("请先登录账号")
                                        } else {
                                            val pid = reply.pid ?: 0
                                            vm.editingPost = EditingPostDraft(
                                                tid = tid,
                                                fid = fid,
                                                pid = pid,
                                                subject = if (reply.lou == 0) primaryDetail?.subject.orEmpty() else reply.subject,
                                                content = reply.content,
                                            )
                                            nav.openPublish(fid, tid)
                                        }
                                    },
                                    onShareCard = { nav.openShareCard(tid, reply.pid ?: 0) },
                                )
                            }

                            if (loadingMore) {
                                item(key = "loading_more_footer") {
                                    Box(
                                        modifier = Modifier.fillMaxWidth().padding(vertical = 18.dp),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        CircularProgressIndicator(modifier = Modifier.size(22.dp), strokeWidth = 2.dp)
                                    }
                                }
                            } else if (maxLoadedPage >= totalPage && allEntries.isNotEmpty()) {
                                item(key = "end_footer") {
                                    Box(
                                        modifier = Modifier.fillMaxWidth().padding(vertical = 18.dp),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Text(
                                            "— 已加载全部内容 —",
                                            fontSize = 12.sp,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }
                                }
                            }
                        }

                        // 底部悬浮翻页胶囊 + 智能变形 FAB（1:1 对齐 v1.1.22）
                        Row(
                            modifier = Modifier
                                .align(Alignment.BottomCenter)
                                .fillMaxWidth()
                                .navigationBarsPadding()
                                .padding(horizontal = 16.dp, vertical = 14.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Surface(
                                shape = RoundedCornerShape(999.dp),
                                color = MaterialTheme.colorScheme.surfaceContainerHigh,
                                shadowElevation = 4.dp,
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    modifier = Modifier.padding(horizontal = 4.dp, vertical = 2.dp),
                                ) {
                                    IconButton(
                                        enabled = visiblePage > 1,
                                        onClick = { jumpToPage(visiblePage - 1) },
                                        modifier = Modifier.size(36.dp),
                                    ) {
                                        Icon(Icons.Default.ChevronLeft, contentDescription = "上一页")
                                    }
                                    Text(
                                        text = "$visiblePage / $totalPage",
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.Medium,
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(12.dp))
                                            .clickable(enabled = totalPage > 1) {
                                                jumpPageText = visiblePage.toString()
                                                jumpPageDialog = true
                                            }
                                            .padding(horizontal = 8.dp, vertical = 6.dp),
                                    )
                                    IconButton(
                                        enabled = visiblePage < totalPage,
                                        onClick = { jumpToPage(visiblePage + 1) },
                                        modifier = Modifier.size(36.dp),
                                    ) {
                                        Icon(Icons.Default.ChevronRight, contentDescription = "下一页")
                                    }
                                }
                            }

                            if (previousScrollIndex != null) {
                                FloatingActionButton(
                                    onClick = {
                                        val backIdx = previousScrollIndex ?: 0
                                        previousScrollIndex = null
                                        highlightPid = null
                                        scope.launch { listState.animateScrollToItem(backIdx.coerceAtLeast(0)) }
                                    },
                                ) {
                                    Row(
                                        modifier = Modifier.padding(horizontal = 14.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                                    ) {
                                        Icon(Icons.Default.Undo, contentDescription = "返回原位")
                                        Text("返回原位", fontSize = 12.5.sp)
                                    }
                                }
                            } else {
                                FloatingActionButton(
                                    onClick = {
                                        if (vm.defaultAccount == null) {
                                            vm.emit("请先登录账号")
                                        } else {
                                            vm.pendingQuote = ""
                                            nav.openPublish(fid, tid)
                                        }
                                    },
                                ) {
                                    Icon(Icons.Default.Add, contentDescription = "回复本帖")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    if (quotePopupLoading) {
        AlertDialog(
            onDismissRequest = { quotePopupLoading = false },
            text = {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    CircularProgressIndicator(modifier = Modifier.size(22.dp), strokeWidth = 2.dp)
                    Text("正在定位引用楼层…")
                }
            },
            confirmButton = {},
        )
    }

    quotePopupReply?.let { qReply ->
        AlertDialog(
            onDismissRequest = { quotePopupReply = null },
            title = {
                Text("${qReply.authorName.ifBlank { "匿名" }} · #${qReply.lou ?: 0}")
            },
            text = {
                Column(modifier = Modifier.heightIn(max = 380.dp).verticalScroll(rememberScrollState())) {
                    BbBlocksView(
                        raw = qReply.content,
                        fontScale = vm.settings.fontScale,
                        lineHeightMult = vm.settings.lineHeight,
                        onOpenImage = { url -> nav.openPhoto(url) },
                        onOpenPid = { pid ->
                            quotePopupReply = null
                            jumpToPid(pid)
                        },
                        parseContext = BbParseContext(
                            authorId = qReply.authorId,
                            tid = tid,
                            pid = qReply.pid,
                            postDateTimestamp = qReply.postDateTimestamp,
                        ),
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = { quotePopupReply = null }) { Text("关闭") }
            },
        )
    }

    if (jumpPageDialog) {
        AlertDialog(
            onDismissRequest = { jumpPageDialog = false },
            title = { Text("跳转页码") },
            text = {
                OutlinedTextField(
                    value = jumpPageText,
                    onValueChange = { jumpPageText = it.filter { ch -> ch.isDigit() } },
                    label = { Text("页码（1 - $totalPage）") },
                    singleLine = true,
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    val p = jumpPageText.toIntOrNull()?.coerceIn(1, totalPage)
                    if (p != null) jumpToPage(p)
                    jumpPageDialog = false
                }) { Text("跳转") }
            },
            dismissButton = {
                TextButton(onClick = { jumpPageDialog = false }) { Text("取消") }
            },
        )
    }

    messageRecipient?.let { toUid ->
        SendMessageDialog(vm = vm, initialRecipient = toUid, onDismiss = { messageRecipient = null })
    }

    noteTarget?.let { (uid, _) ->
        AlertDialog(
            onDismissRequest = { noteTarget = null },
            title = { Text("设置用户备注（UID $uid）") },
            text = {
                OutlinedTextField(
                    value = noteText,
                    onValueChange = { noteText = it },
                    label = { Text("备注名（留空可清除）") },
                    singleLine = true,
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    vm.setUserNote(uid, noteText.trim())
                    vm.emit("已保存备注")
                    noteTarget = null
                }) { Text("保存") }
            },
            dismissButton = {
                TextButton(onClick = { noteTarget = null }) { Text("取消") }
            },
        )
    }

    if (commentTargetPid != null) {
        AlertDialog(
            onDismissRequest = { if (!commentSending) commentTargetPid = null },
            title = { Text("发贴条") },
            text = {
                OutlinedTextField(
                    value = commentText,
                    onValueChange = { commentText = it },
                    label = { Text("输入简短贴条内容") },
                    maxLines = 4,
                    modifier = Modifier.fillMaxWidth(),
                )
            },
            confirmButton = {
                TextButton(
                    enabled = !commentSending && commentText.isNotBlank(),
                    onClick = {
                        val pid = commentTargetPid ?: return@TextButton
                        commentSending = true
                        scope.launch {
                            runCatchingCancellable {
                                vm.topicRepo.createComment(tid = tid, fid = fid, pid = pid, content = commentText.trim())
                            }.onSuccess { res ->
                                vm.emit(res.message)
                                if (!res.isError) {
                                    commentTargetPid = null
                                    refreshTick++
                                }
                            }.onFailure { vm.emit("发贴条失败：${it.message}") }
                            commentSending = false
                        }
                    },
                ) { Text(if (commentSending) "发送中…" else "发送") }
            },
            dismissButton = {
                TextButton(enabled = !commentSending, onClick = { commentTargetPid = null }) { Text("取消") }
            },
        )
    }

    if (showFolderSheet) {
        FavoriteFolderSheet(
            vm = vm,
            tid = tid,
            onDismiss = { showFolderSheet = false },
            onChanged = { isFavourited = it },
        )
    }

    if (showSaveDialog) {
        SaveTopicDialog(
            vm = vm,
            tid = tid,
            fid = fid.takeIf { it > 0 },
            subject = primaryDetail?.subject?.ifBlank { "帖子 #$tid" } ?: "帖子 #$tid",
            author = primaryDetail?.authorName,
            onDismiss = { showSaveDialog = false },
        )
    }
}

private fun updateReplyScoreInPages(
    pagesData: Map<Int, TopicDetailData>,
    pid: Int,
    change: Int,
    isLike: Boolean,
): Map<Int, TopicDetailData> {
    val next = LinkedHashMap<Int, TopicDetailData>(pagesData.size)
    for ((p, data) in pagesData) {
        val updatedReplies = data.replies.map { reply ->
            if (reply.pid != pid) reply
            else if (isLike) reply.copy(score = (reply.score + change).coerceAtLeast(0))
            else reply.copy(score2 = (reply.score2 + change).coerceAtLeast(0))
        }
        next[p] = data.copy(replies = updatedReplies)
    }
    return next
}
