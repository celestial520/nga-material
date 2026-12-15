package com.nga.material.nga_material.ui.screens

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.ArrowForward
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Send
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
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
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import coil.compose.AsyncImage
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.EditingPostDraft
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.core.nga.VoteParser
import com.nga.material.nga_material.data.Reply
import com.nga.material.nga_material.data.TopicDetailData
import com.nga.material.nga_material.ui.components.BbBlocksView
import com.nga.material.nga_material.ui.components.EmptyView
import com.nga.material.nga_material.ui.components.ErrorRetryView
import com.nga.material.nga_material.ui.components.FavoriteFolderSheet
import com.nga.material.nga_material.ui.components.LoadingView
import com.nga.material.nga_material.ui.components.PollCard
import com.nga.material.nga_material.ui.components.SaveTopicDialog
import com.nga.material.nga_material.ui.components.SendMessageDialog
import com.nga.material.nga_material.ui.components.UserAvatar
import com.nga.material.nga_material.ui.components.formatPostDate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch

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

    var detail by remember { mutableStateOf<TopicDetailData?>(null) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var currentPage by remember { mutableStateOf(initialPage.coerceAtLeast(1)) }
    var totalPage by remember { mutableStateOf(1) }
    var onlyAuthorId by remember { mutableStateOf<Int?>(null) }
    var voteRaw by remember { mutableStateOf<String?>(null) }
    var refreshTick by remember { mutableStateOf(0) }
    var menuExpanded by remember { mutableStateOf(false) }
    var isFavourited by remember { mutableStateOf(false) }
    var jumpPageDialog by remember { mutableStateOf(false) }
    var jumpPageText by remember { mutableStateOf("") }
    var highlightPid by remember { mutableStateOf<Int?>(null) }
    var previousScrollIndex by remember { mutableStateOf(0) }
    var jumpedInitialPid by remember { mutableStateOf(false) }
    var messageRecipient by remember { mutableStateOf<String?>(null) }
    var noteTarget by remember { mutableStateOf<Pair<String, String>?>(null) }
    var noteText by remember { mutableStateOf("") }
    // 贴条：目标楼层 pid（null 表示未打开），内容输入。
    var commentTargetPid by remember { mutableStateOf<Int?>(null) }
    var commentText by remember { mutableStateOf("") }
    var commentSending by remember { mutableStateOf(false) }
    // 收藏夹选择弹窗、离线保存进度弹窗。
    var showFolderSheet by remember { mutableStateOf(false) }
    var showSaveDialog by remember { mutableStateOf(false) }
    var hotExpanded by remember { mutableStateOf(false) }

    val fid = detail?.fid?.takeIf { it != 0 } ?: fidArg.takeIf { it > 0 } ?: 0
    val offlineMode = remember(tid) { vm.offlineOverride?.firstOrNull()?.tid == tid }

    DisposableEffect(Unit) {
        onDispose {
            if (offlineMode && vm.offlineOverride?.firstOrNull()?.tid == tid) {
                vm.offlineOverride = null
            }
        }
    }

    LaunchedEffect(tid, currentPage, onlyAuthorId, refreshTick) {
        loading = true
        error = null
        val offline = if (offlineMode) vm.offlineOverride?.takeIf { it.isNotEmpty() && it.first().tid == tid } else null
        if (offline != null) {
            val d = offline[(currentPage - 1).coerceIn(0, offline.size - 1)]
            detail = d
            voteRaw = d.voteRaw
            totalPage = offline.size
            loading = false
            return@LaunchedEffect
        }
        runCatchingCancellable {
            vm.topicRepo.getTopicDetail(
                tid = tid,
                page = currentPage,
                authorId = onlyAuthorId ?: authorIdArg.takeIf { it > 0 },
                fid = fidArg.takeIf { it > 0 },
            )
        }.onSuccess {
            detail = it
            voteRaw = it.voteRaw
            totalPage = it.totalPage.coerceAtLeast(1)
            vm.recordHistory(tid, it.fid.takeIf { f -> f != 0 } ?: fidArg.takeIf { f -> f > 0 }, it.subject, it.authorName)
        }.onFailure {
            error = it.message ?: "加载失败"
        }
        loading = false
    }

    val replies = detail?.replies ?: emptyList()
    val hasPoll = voteRaw != null

    fun indexOfPid(pid: Int): Int {
        val base = if (hasPoll) 1 else 0
        val idx = replies.indexOfFirst { it.pid == pid }
        return if (idx >= 0) base + idx else -1
    }

    fun jumpToPid(pid: Int) {
        val idx = indexOfPid(pid)
        if (idx >= 0) {
            previousScrollIndex = listState.firstVisibleItemIndex
            highlightPid = pid
            scope.launch { listState.animateScrollToItem(idx) }
        } else {
            vm.emit("未在当前页找到该楼层")
        }
    }

    // 连续滚动加载下一页：滚到底部时自动翻到下一页（当前分页机制下为替换式加载）。
    LaunchedEffect(listState) {
        snapshotFlow {
            val last = listState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0
            val total = listState.layoutInfo.totalItemsCount
            last >= total - 2 && total > 0
        }.distinctUntilChanged().collect { atBottom ->
            if (atBottom && !loading && currentPage < totalPage) {
                currentPage += 1
            }
        }
    }

    LaunchedEffect(detail, initialPid) {
        if (!jumpedInitialPid && initialPid > 0 && detail != null) {
            jumpedInitialPid = true
            val idx = indexOfPid(initialPid)
            if (idx >= 0) {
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
                    // 点击标题回到主楼：不在第 1 页则跳转第 1 页，否则平滑滚动到顶部。
                    Text(
                        detail?.subject?.ifBlank { "帖子 #$tid" } ?: "帖子 #$tid",
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.clickable {
                            if (currentPage != 1) {
                                currentPage = 1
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
                                    if (onlyAuthorId == null) {
                                        onlyAuthorId = detail?.authorId
                                            ?: replies.firstOrNull { it.lou == 0 }?.authorId
                                            ?: detail?.replies?.firstOrNull { it.authorId != null }?.authorId
                                        currentPage = 1
                                    } else {
                                        onlyAuthorId = null
                                        currentPage = 1
                                    }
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
                                        // 弹出完整收藏夹选择/管理弹窗，不再硬编码写入 "0"。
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
                                text = { Text("生成主楼卡片") },
                                onClick = {
                                    menuExpanded = false
                                    nav.navigate("sharecard/$tid")
                                },
                            )
                            DropdownMenuItem(
                                text = { Text("回到第 1 页主楼") },
                                onClick = {
                                    menuExpanded = false
                                    if (currentPage != 1) {
                                        currentPage = 1
                                    } else {
                                        scope.launch { listState.animateScrollToItem(0) }
                                    }
                                },
                            )
                            if (totalPage > 1) {
                                DropdownMenuItem(
                                    text = { Text("跳转页码") },
                                    onClick = {
                                        menuExpanded = false
                                        jumpPageText = currentPage.toString()
                                        jumpPageDialog = true
                                    },
                                )
                            }
                            DropdownMenuItem(
                                text = { Text("在浏览器打开") },
                                onClick = {
                                    menuExpanded = false
                                    runCatchingCancellable {
                                        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(vm.topicUrl(tid)))
                                        context.startActivity(intent)
                                    }
                                },
                            )
                        }
                    }
                },
            )
        },
        bottomBar = {
            Surface(tonalElevation = 3.dp, modifier = Modifier.navigationBarsPadding()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 8.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    IconButton(
                        enabled = currentPage > 1,
                        onClick = { currentPage -= 1 },
                    ) { Icon(Icons.Default.ArrowBack, contentDescription = "上一页") }
                    Text(
                        text = "$currentPage / $totalPage",
                        fontSize = 13.sp,
                        modifier = Modifier.padding(horizontal = 4.dp),
                    )
                    IconButton(
                        enabled = currentPage < totalPage,
                        onClick = { currentPage += 1 },
                    ) { Icon(Icons.Default.ArrowForward, contentDescription = "下一页") }
                    Spacer(Modifier.width(8.dp))
                    Button(
                        onClick = {
                            if (vm.defaultAccount == null) {
                                vm.emit("请先登录账号")
                            } else {
                                vm.pendingQuote = ""
                                nav.openPublish(fid, tid)
                            }
                        },
                        modifier = Modifier.weight(1f),
                    ) {
                        Icon(Icons.Default.Send, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(6.dp))
                        Text("回复本帖")
                    }
                }
            }
        },
    ) { padding ->
        androidx.compose.material3.pulltorefresh.PullToRefreshBox(
            isRefreshing = loading,
            onRefresh = { refreshTick++ },
            modifier = Modifier.padding(padding).fillMaxSize(),
        ) {
        Box(modifier = Modifier.fillMaxSize()) {
            when {
                loading && detail == null -> LoadingView()
                error != null && detail == null -> ErrorRetryView(error!!, onRetry = { refreshTick++ }, vm = vm)
                detail == null -> EmptyView("暂无内容")
                else -> {
                    LazyColumn(
                        state = listState,
                        contentPadding = PaddingValues(12.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                        modifier = Modifier.fillMaxSize(),
                    ) {
                        // 「只看此人」状态横幅，可一键关闭。
                        if (onlyAuthorId != null) {
                            item(key = "only_author_banner") {
                                val name = detail?.authorId?.takeIf { it == onlyAuthorId }
                                    ?.let { detail?.authorName } ?: "UID $onlyAuthorId"
                                Surface(
                                    color = MaterialTheme.colorScheme.secondaryContainer,
                                    shape = RoundedCornerShape(10.dp),
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Row(
                                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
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
                                            currentPage = 1
                                        }) { Text("查看全部") }
                                    }
                                }
                            }
                        }
                        // 热门回复区：主楼下方展示可折叠的热评卡片。
                        val hotPids = detail?.hotReplies.orEmpty().toSet()
                        val hotList = replies.filter { it.pid in hotPids && it.lou != 0 }.take(10)
                        if (hotList.isNotEmpty()) {
                            item(key = "hot_replies") {
                                Surface(
                                    color = MaterialTheme.colorScheme.surfaceContainerHigh,
                                    shape = RoundedCornerShape(12.dp),
                                    modifier = Modifier.fillMaxWidth(),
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
                                                    "${hr.authorName.ifBlank { "匿名" }}：${com.nga.material.nga_material.core.nga.BbCodeParser.cleanCommentContent(hr.content).take(80)}",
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
                        if (hasPoll) {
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
                                )
                            }
                        }
                        if (replies.isEmpty()) {
                            item(key = "empty") {
                                Text(
                                    "本页暂无楼层",
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.padding(24.dp),
                                )
                            }
                        }
                        items(replies.size, key = { idx -> replies[idx].pid ?: idx }) { idx ->
                            val reply = replies[idx]
                            ReplyFloorCard(
                                vm = vm,
                                reply = reply,
                                tid = tid,
                                highlighted = highlightPid != null && reply.pid == highlightPid,
                                onOpenImage = { url -> nav.openPhoto(url) },
                                onOpenPid = { pid -> jumpToPid(pid) },
                                onAvatarMenuOpenProfile = {
                                    reply.authorId?.let { uid ->
                                        nav.openProfile(uid.toString(), reply.authorName)
                                    }
                                },
                                onAvatarViewOriginal = {
                                    val avatar = reply.authorAvatar
                                    if (avatar.isNullOrBlank()) {
                                        vm.emit("该用户未设置头像")
                                    } else {
                                        nav.openPhoto(avatar)
                                    }
                                },
                                onToggleOnlyAuthor = {
                                    reply.authorId?.let { uid ->
                                        onlyAuthorId = if (onlyAuthorId == uid) null else uid
                                        currentPage = 1
                                    }
                                },
                                onSendMessage = { uid -> messageRecipient = uid },
                                onToggleFollow = { uid, name ->
                                    val followed = vm.settings.followedUsers.containsKey(uid)
                                    vm.setFollowedUser(uid, name, !followed)
                                    vm.emit(if (followed) "已取消关注" else "已关注 $name")
                                },
                                onEditNote = { uid, current ->
                                    noteText = current
                                    noteTarget = uid to (current)
                                },
                                onBlockUser = { uid ->
                                    vm.addBlockUser(uid)
                                    vm.emit("已屏蔽用户 $uid")
                                },
                                onLike = {
                                    reply.pid?.let { pid ->
                                        scope.launch {
                                            runCatchingCancellable { vm.topicRepo.likeReply(tid, pid) }
                                                .onSuccess { (msg, change) ->
                                                    updateReplyScore(detail, pid, change, isLike = true)?.let {
                                                        detail = it
                                                    }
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
                                                    updateReplyScore(detail, pid, change, isLike = false)?.let {
                                                        detail = it
                                                    }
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
                                        val quote = "[quote][pid=$pid,$tid,${reply.lou ?: 0}]Reply[/pid] " +
                                            "${reply.authorName}: ${reply.content.take(250)}[/quote]\n"
                                        vm.pendingQuote = quote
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
                                            subject = if (reply.lou == 0) detail?.subject.orEmpty() else "",
                                            content = reply.content,
                                        )
                                        nav.openPublish(fid, tid)
                                    }
                                },
                            )
                        }
                    }
                    if (highlightPid != null) {
                        FloatingActionButton(
                            onClick = {
                                highlightPid = null
                                scope.launch { listState.animateScrollToItem(previousScrollIndex.coerceAtLeast(0)) }
                            },
                            modifier = Modifier
                                .align(Alignment.BottomEnd)
                                .padding(16.dp),
                        ) {
                            Text("返回原位", fontSize = 12.sp)
                        }
                    }
                }
            }
        }
        }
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
                    if (p != null) currentPage = p
                    jumpPageDialog = false
                }) { Text("跳转") }
            },
            dismissButton = { TextButton(onClick = { jumpPageDialog = false }) { Text("取消") } },
        )
    }

    messageRecipient?.let { uid ->
        SendMessageDialog(
            vm = vm,
            initialRecipient = uid,
            initialSubject = "来自 NGA Material",
            onDismiss = { messageRecipient = null },
        )
    }

    noteTarget?.let { (uid, _) ->
        AlertDialog(
            onDismissRequest = { noteTarget = null },
            title = { Text("用户备注") },
            text = {
                OutlinedTextField(
                    value = noteText,
                    onValueChange = { noteText = it },
                    label = { Text("备注（留空删除）") },
                    singleLine = true,
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    vm.setUserNote(uid, noteText)
                    vm.emit("已保存备注")
                    noteTarget = null
                }) { Text("保存") }
            },
            dismissButton = { TextButton(onClick = { noteTarget = null }) { Text("取消") } },
        )
    }

    // 贴条输入框：提交后刷新当前页使新贴条可见。
    commentTargetPid?.let { targetPid ->
        AlertDialog(
            onDismissRequest = { if (!commentSending) commentTargetPid = null },
            title = { Text("发贴条") },
            text = {
                OutlinedTextField(
                    value = commentText,
                    onValueChange = { commentText = it },
                    label = { Text("贴条内容（支持 BBCode）") },
                    minLines = 3,
                    modifier = Modifier.fillMaxWidth(),
                )
            },
            confirmButton = {
                TextButton(
                    enabled = !commentSending && commentText.isNotBlank(),
                    onClick = {
                        commentSending = true
                        scope.launch {
                            runCatchingCancellable {
                                vm.topicRepo.createComment(tid, fid, targetPid, commentText)
                            }.onSuccess { result ->
                                if (result.isError) {
                                    vm.emit(result.message.ifBlank { "贴条失败" })
                                } else {
                                    vm.emit(result.message.ifBlank { "贴条成功" })
                                    commentTargetPid = null
                                    commentText = ""
                                    refreshTick++
                                }
                            }.onFailure { vm.emit("贴条失败：${it.message}") }
                            commentSending = false
                        }
                    },
                ) { Text(if (commentSending) "发送中…" else "发送") }
            },
            dismissButton = { TextButton(onClick = { commentTargetPid = null }) { Text("取消") } },
        )
    }

    if (showFolderSheet) {
        FavoriteFolderSheet(
            vm = vm,
            tid = tid,
            onDismiss = { showFolderSheet = false },
            onChanged = { changed -> if (changed) isFavourited = true },
        )
    }

    if (showSaveDialog) {
        SaveTopicDialog(
            vm = vm,
            tid = tid,
            fid = fid.takeIf { it > 0 },
            subject = detail?.subject.orEmpty(),
            author = detail?.authorName,
            onDismiss = { showSaveDialog = false },
        )
    }
}

private fun updateReplyScore(
    detail: TopicDetailData?,
    pid: Int?,
    change: Int,
    isLike: Boolean,
): TopicDetailData? {
    if (detail == null || pid == null) return detail
    val updated = detail.replies.map { reply ->
        if (reply.pid != pid) reply
        else if (isLike) reply.copy(score = (reply.score + change).coerceAtLeast(0))
        else reply.copy(score2 = (reply.score2 + change).coerceAtLeast(0))
    }
    return detail.copy(replies = updated)
}

@Composable
private fun ReplyFloorCard(
    vm: AppViewModel,
    reply: Reply,
    tid: Int,
    highlighted: Boolean,
    onOpenImage: (String) -> Unit,
    onOpenPid: (Int) -> Unit,
    onAvatarMenuOpenProfile: () -> Unit,
    onAvatarViewOriginal: () -> Unit,
    onToggleOnlyAuthor: () -> Unit,
    onSendMessage: (String) -> Unit,
    onToggleFollow: (String, String) -> Unit,
    onEditNote: (String, String) -> Unit,
    onBlockUser: (String) -> Unit,
    onLike: () -> Unit,
    onDislike: () -> Unit,
    onReply: () -> Unit,
    onComment: () -> Unit,
    onEdit: () -> Unit,
) {
    val scheme = MaterialTheme.colorScheme
    val contentFontScale = vm.settings.fontScale
    val lineHeight = vm.settings.lineHeight
    val uid = reply.authorId?.toString() ?: ""
    val authorName = reply.authorName.ifBlank { "匿名用户" }
    val displayName = vm.settings.userNotes[uid]?.takeIf { it.isNotBlank() }?.let { "$authorName（$it）" } ?: authorName
    val followed = vm.settings.followedUsers.containsKey(uid)
    val hasNote = !vm.settings.userNotes[uid].isNullOrBlank()

    Card(
        modifier = Modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(containerColor = scheme.surfaceContainerLow),
        border = if (highlighted) androidx.compose.foundation.BorderStroke(1.5.dp, scheme.primary) else null,
    ) {
        Column(modifier = Modifier.padding(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                var menuExpanded by remember { mutableStateOf(false) }
                Box {
                    UserAvatar(uid = uid, name = displayName, avatarUrl = reply.authorAvatar, size = 32)
                    // 头像点击弹出菜单
                    Box(
                        modifier = Modifier
                            .matchParentSize()
                            .clip(CircleShape)
                            .clickable { menuExpanded = true },
                    )
                    DropdownMenu(expanded = menuExpanded, onDismissRequest = { menuExpanded = false }) {
                        DropdownMenuItem(
                            text = { Text("查看资料") },
                            onClick = { menuExpanded = false; onAvatarMenuOpenProfile() },
                        )
                        DropdownMenuItem(
                            text = { Text("查看头像原图") },
                            onClick = { menuExpanded = false; onAvatarViewOriginal() },
                        )
                        DropdownMenuItem(
                            text = { Text("只看此人 / 查看全部") },
                            onClick = { menuExpanded = false; onToggleOnlyAuthor() },
                        )
                        DropdownMenuItem(
                            text = { Text("发送私信") },
                            onClick = {
                                menuExpanded = false
                                if (uid.isNotEmpty()) onSendMessage(uid) else vm.emit("该楼层无用户信息")
                            },
                        )
                        DropdownMenuItem(
                            text = {
                                Text(
                                    (if (followed) "取消关注" else "关注此人") +
                                        "（${vm.settings.followedUsers.size}）"
                                )
                            },
                            onClick = {
                                menuExpanded = false
                                if (uid.isNotEmpty()) onToggleFollow(uid, authorName) else vm.emit("该楼层无用户信息")
                            },
                        )
                        DropdownMenuItem(
                            text = {
                                Text(
                                    (if (hasNote) "修改备注" else "添加备注") +
                                        "（${vm.settings.userNotes.size}）"
                                )
                            },
                            onClick = {
                                menuExpanded = false
                                if (uid.isNotEmpty()) onEditNote(uid, vm.settings.userNotes[uid] ?: "") else vm.emit("该楼层无用户信息")
                            },
                        )
                        DropdownMenuItem(
                            text = { Text("屏蔽此人") },
                            onClick = {
                                menuExpanded = false
                                if (uid.isNotEmpty()) onBlockUser(uid) else vm.emit("该楼层无用户信息")
                            },
                        )
                    }
                }
                Spacer(Modifier.width(8.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = displayName,
                        fontWeight = FontWeight.SemiBold,
                        fontSize = 13.sp,
                        color = scheme.primary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.clickable { onAvatarMenuOpenProfile() },
                    )
                    val meta = buildString {
                        if (reply.lou != null) append("#${reply.lou}  ")
                        append(formatPostDate(reply.postDate))
                    }
                    if (meta.isNotBlank()) {
                        Text(meta.trim(), fontSize = 11.sp, color = scheme.onSurfaceVariant)
                    }
                }
            }
            Spacer(Modifier.size(8.dp))
            BbBlocksView(
                raw = reply.content,
                fontScale = contentFontScale,
                lineHeightMult = lineHeight,
                onOpenImage = onOpenImage,
                onOpenPid = onOpenPid,
            )
            if (reply.attachments.isNotEmpty()) {
                Spacer(Modifier.size(6.dp))
                for (att in reply.attachments) {
                    if (att.url.isBlank()) continue
                    val url = com.nga.material.nga_material.ui.components.normalizeImageUrl(att.url)
                    AsyncImage(
                        model = url,
                        contentDescription = att.name,
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 2.dp)
                            .clip(RoundedCornerShape(8.dp))
                            .clickable { onOpenImage(url) },
                    )
                }
            }
            Spacer(Modifier.size(8.dp))
            // 赞同 / 反对药丸（位于贴条上方）
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Surface(
                    shape = CircleShape,
                    color = scheme.surfaceContainerHighest,
                    modifier = Modifier.clip(CircleShape).clickable(onClick = onLike),
                ) {
                    Text(
                        "赞同 ${reply.score}",
                        fontSize = 12.sp,
                        color = scheme.onSurfaceVariant,
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                    )
                }
                Surface(
                    shape = CircleShape,
                    color = scheme.surfaceContainerHighest,
                    modifier = Modifier.clip(CircleShape).clickable(onClick = onDislike),
                ) {
                    Text(
                        "反对 ${reply.score2}",
                        fontSize = 12.sp,
                        color = scheme.onSurfaceVariant,
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                    )
                }
                Spacer(Modifier.weight(1f))
                TextButton(onClick = onComment) { Text("贴条", fontSize = 12.sp) }
                TextButton(onClick = onReply) { Text("回复", fontSize = 12.sp) }
                if (reply.authorId != null && reply.authorId.toString() == vm.defaultAccount?.uid) {
                    TextButton(onClick = onEdit) { Text("编辑", fontSize = 12.sp) }
                }
            }
            // 贴条：扁平展开样式
            if (reply.comments.isNotEmpty()) {
                Spacer(Modifier.size(4.dp))
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .background(scheme.surfaceContainerHigh)
                        .padding(8.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    for (comment in reply.comments) {
                        val cUid = comment.authorId?.toString() ?: ""
                        val cName = comment.authorName.ifBlank { "匿名" }
                        Row(verticalAlignment = Alignment.Top) {
                            UserAvatar(uid = cUid, name = cName, avatarUrl = comment.authorAvatar, size = 18)
                            Spacer(Modifier.width(6.dp))
                            Column(modifier = Modifier.weight(1f)) {
                                // 第一行：用户名（加粗主色）+ 发布时间（右侧小号灰字）
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Text(
                                        text = cName,
                                        fontWeight = FontWeight.SemiBold,
                                        color = scheme.primary,
                                        fontSize = 12.5.sp,
                                        modifier = Modifier.weight(1f),
                                    )
                                    if (!comment.postDate.isNullOrBlank()) {
                                        Text(
                                            text = formatPostDate(comment.postDate),
                                            fontSize = 10.5.sp,
                                            color = scheme.onSurfaceVariant,
                                        )
                                    }
                                }
                                // 下一行：清洗 Reply to 前缀后走 BBCode 富文本渲染
                                BbBlocksView(
                                    raw = com.nga.material.nga_material.core.nga.BbCodeParser.cleanCommentContent(comment.content),
                                    fontScale = contentFontScale * 0.88,
                                    lineHeightMult = lineHeight,
                                    onOpenImage = onOpenImage,
                                    onOpenPid = onOpenPid,
                                    compact = true,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
