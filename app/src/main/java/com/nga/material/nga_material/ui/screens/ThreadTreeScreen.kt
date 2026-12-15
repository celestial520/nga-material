package com.nga.material.nga_material.ui.screens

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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.Send
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.EditingPostDraft
import com.nga.material.nga_material.core.nga.BbCodeParser
import com.nga.material.nga_material.core.nga.BbParseContext
import com.nga.material.nga_material.core.nga.ThreadTreeBuilder
import com.nga.material.nga_material.core.nga.ThreadTreeData
import com.nga.material.nga_material.core.nga.VoteParser
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.data.Reply
import com.nga.material.nga_material.data.TopicDetailData
import com.nga.material.nga_material.data.TopicUser
import com.nga.material.nga_material.ui.components.PollCard
import com.nga.material.nga_material.ui.components.ReplyFloorCard
import com.nga.material.nga_material.ui.components.SendMessageDialog
import kotlinx.coroutines.launch

private sealed class TreeRow {
    data class Main(val reply: Reply) : TreeRow()
    data class Root(val reply: Reply, val descendantCount: Int) : TreeRow()
    data class Child(
        val reply: Reply,
        val parentPid: Int?,
        val parentAuthor: Int?,
        val displayName: String,
    ) : TreeRow()
    data class ExpandToggle(val rootPid: Int?, val hiddenCount: Int, val expanded: Boolean) : TreeRow()
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ThreadTreeScreen(
    vm: AppViewModel,
    nav: NavController,
    tid: Int,
    fidArg: Int,
    authorIdArg: Int,
) {
    val scope = rememberCoroutineScope()
    val listState = rememberLazyListState()
    var allReplies by remember { mutableStateOf<List<Reply>>(emptyList()) }
    var mergedUsers by remember { mutableStateOf<Map<String, TopicUser>>(emptyMap()) }
    var mergedGroups by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var voteRaw by remember { mutableStateOf<String?>(null) }
    var hotPids by remember { mutableStateOf<Set<Int>>(emptySet()) }
    var tree by remember { mutableStateOf<ThreadTreeData?>(null) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var onlyAuthorId by remember { mutableStateOf(authorIdArg.takeIf { it > 0 }) }
    var progressText by remember { mutableStateOf("正在加载第 1 页…") }
    var cancelRequested by remember { mutableStateOf(false) }
    var refreshTick by remember { mutableStateOf(0) }
    var expandedRoots by remember { mutableStateOf(setOf<Int>()) }
    var highlightPid by remember { mutableStateOf<Int?>(null) }
    var subject by remember { mutableStateOf("帖子 #$tid") }

    var messageRecipient by remember { mutableStateOf<String?>(null) }
    var noteTarget by remember { mutableStateOf<Pair<String, String>?>(null) }
    var noteText by remember { mutableStateOf("") }
    var commentTargetPid by remember { mutableStateOf<Int?>(null) }
    var commentText by remember { mutableStateOf("") }
    var commentSending by remember { mutableStateOf(false) }

    LaunchedEffect(tid, onlyAuthorId, refreshTick) {
        loading = true
        error = null
        cancelRequested = false
        progressText = "正在加载第 1 页…"
        val collected = ArrayList<Reply>()
        val seenPids = HashSet<Int>()
        val usersAcc = LinkedHashMap<String, TopicUser>()
        val groupsAcc = LinkedHashMap<String, String>()
        val hotAcc = LinkedHashSet<Int>()

        val first = runCatchingCancellable { vm.topicRepo.getTopicDetail(tid, page = 1, authorId = onlyAuthorId) }
            .getOrElse {
                error = it.message ?: "加载失败"
                loading = false
                return@LaunchedEffect
            }
        subject = first.subject.ifBlank { "帖子 #$tid" }
        voteRaw = first.voteRaw

        fun addPage(page: TopicDetailData) {
            usersAcc.putAll(page.userList)
            groupsAcc.putAll(page.groupList)
            hotAcc.addAll(page.hotReplies)
            for (r in page.replies) {
                val pid = r.pid ?: continue
                if (seenPids.add(pid)) collected.add(r)
            }
        }
        addPage(first)
        allReplies = collected.toList()
        mergedUsers = usersAcc.toMap()
        mergedGroups = groupsAcc.toMap()
        hotPids = hotAcc.toSet()
        tree = ThreadTreeBuilder.buildThreadTree(collected, tid, onlyAuthorId)

        for (p in 2..first.totalPage.coerceAtMost(50)) {
            if (cancelRequested) break
            progressText = "正在加载第 $p / ${first.totalPage} 页…"
            val page = runCatchingCancellable { vm.topicRepo.getTopicDetail(tid, page = p, authorId = onlyAuthorId) }.getOrNull() ?: break
            addPage(page)
            allReplies = collected.toList()
            mergedUsers = usersAcc.toMap()
            mergedGroups = groupsAcc.toMap()
            hotPids = hotAcc.toSet()
            tree = ThreadTreeBuilder.buildThreadTree(collected, tid, onlyAuthorId)
        }
        progressText = ""
        loading = false
    }

    val quoteBodyByPid = remember(allReplies) {
        BbCodeParser.buildQuoteBodyCache(allReplies.map { it.pid to it.content })
    }

    val rows = ArrayList<TreeRow>()
    val data = tree
    if (data != null) {
        data.mainFloor?.let { rows.add(TreeRow.Main(it)) }
        val authorNames = data.repliesAuthorNames()
        for (root in data.roots) {
            val rootPid = root.reply.pid ?: -1
            rows.add(TreeRow.Root(root.reply, root.children.size))
            if (root.children.isEmpty()) continue
            val expanded = expandedRoots.contains(rootPid)
            val visible = if (root.collapsedByDefault && !expanded) root.visibleChildren else root.children
            for (child in visible) {
                val parentAuthorName = child.parentAuthor?.let { authorNames[it] } ?: ""
                rows.add(
                    TreeRow.Child(
                        reply = child.reply,
                        parentPid = child.parentPid,
                        parentAuthor = child.parentAuthor,
                        displayName = parentAuthorName,
                    )
                )
            }
            if (root.collapsedByDefault) {
                rows.add(TreeRow.ExpandToggle(rootPid, root.hiddenCount, expanded))
            }
        }
    }

    fun jumpToPid(pid: Int) {
        val base = if (voteRaw != null) 1 else 0
        val idx = rows.indexOfFirst { row ->
            when (row) {
                is TreeRow.Main -> row.reply.pid == pid
                is TreeRow.Root -> row.reply.pid == pid
                is TreeRow.Child -> row.reply.pid == pid
                else -> false
            }
        }
        if (idx >= 0) {
            highlightPid = pid
            scope.launch { listState.animateScrollToItem(base + idx) }
        } else {
            vm.emit("未找到目标楼层")
        }
    }

    val effectiveFid = fidArg.takeIf { it > 0 } ?: 0
    val topicAuthorId = data?.mainFloor?.authorId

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
                        "递进树 · $subject",
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.clickable {
                            scope.launch { listState.animateScrollToItem(0) }
                        },
                    )
                },
                actions = {
                    TextButton(onClick = {
                        onlyAuthorId = if (onlyAuthorId == null) {
                            data?.mainFloor?.authorId ?: data?.roots?.firstOrNull()?.reply?.authorId
                        } else null
                    }) { Text(if (onlyAuthorId == null) "只看楼主" else "全部") }
                    TextButton(onClick = {
                        vm.setThreadReadMode("list")
                        nav.openTopicReplace(tid, effectiveFid.takeIf { it > 0 }, onlyAuthorId)
                    }) { Text("切回列表") }
                },
            )
        },
        bottomBar = {
            Surface(tonalElevation = 3.dp, modifier = Modifier.navigationBarsPadding()) {
                Button(
                    onClick = {
                        if (vm.defaultAccount == null) {
                            vm.emit("请先登录账号")
                        } else {
                            vm.pendingQuote = ""
                            nav.openPublish(effectiveFid, tid)
                        }
                    },
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp),
                ) {
                    Icon(Icons.Default.Send, contentDescription = null, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("回复本帖")
                }
            }
        },
    ) { padding ->
        Box(modifier = Modifier.padding(padding).fillMaxSize()) {
            if (loading && data == null) {
                Column(
                    modifier = Modifier.fillMaxSize(),
                    verticalArrangement = Arrangement.Center,
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    LinearProgressIndicator(modifier = Modifier.fillMaxWidth().padding(horizontal = 32.dp))
                    Text(progressText, fontSize = 12.sp, modifier = Modifier.padding(top = 10.dp))
                }
            } else if (error != null && data == null) {
                Column(
                    modifier = Modifier.fillMaxSize(),
                    verticalArrangement = Arrangement.Center,
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(error ?: "加载失败")
                    TextButton(onClick = { refreshTick++ }) { Text("重试") }
                }
            } else {
                Column(modifier = Modifier.fillMaxSize()) {
                    if (progressText.isNotEmpty()) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .background(MaterialTheme.colorScheme.surfaceContainerLow)
                                .padding(horizontal = 12.dp, vertical = 4.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            LinearProgressIndicator(modifier = Modifier.weight(1f))
                            Spacer(Modifier.width(8.dp))
                            Text(progressText, fontSize = 11.sp)
                            TextButton(onClick = { cancelRequested = true }) { Text("停止", fontSize = 11.sp) }
                        }
                    }

                    LazyColumn(
                        state = listState,
                        contentPadding = PaddingValues(bottom = 16.dp),
                        modifier = Modifier.fillMaxSize(),
                    ) {
                        if (voteRaw != null) {
                            item(key = "tree_poll") {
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

                        items(rows.size, key = { idx -> rowKey(rows[idx], idx) }) { idx ->
                            val scheme = MaterialTheme.colorScheme
                            when (val row = rows[idx]) {
                                is TreeRow.ExpandToggle -> {
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clickable {
                                                row.rootPid?.let { rootPid ->
                                                    expandedRoots = if (row.expanded) expandedRoots - rootPid else expandedRoots + rootPid
                                                }
                                            }
                                            .padding(start = 32.dp, end = 14.dp, top = 6.dp, bottom = 10.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        Icon(
                                            imageVector = if (row.expanded) Icons.Default.ExpandLess else Icons.Default.ExpandMore,
                                            contentDescription = null,
                                            tint = scheme.primary,
                                            modifier = Modifier.size(18.dp),
                                        )
                                        Spacer(Modifier.width(4.dp))
                                        Text(
                                            text = if (row.expanded) "收起子回复" else "展开其余 ${row.hiddenCount} 条回复",
                                            color = scheme.primary,
                                            fontSize = 12.5.sp,
                                            fontWeight = FontWeight.Medium,
                                        )
                                    }
                                    HorizontalDivider(thickness = 0.5.dp, color = scheme.outlineVariant.copy(alpha = 0.4f))
                                }

                                is TreeRow.Main, is TreeRow.Root, is TreeRow.Child -> {
                                    val reply = when (row) {
                                        is TreeRow.Main -> row.reply
                                        is TreeRow.Root -> row.reply
                                        is TreeRow.Child -> row.reply
                                        else -> error("unreachable")
                                    }
                                    val isChild = row is TreeRow.Child
                                    val userObj = reply.authorId?.let { mergedUsers[it.toString()] }
                                    val groupName = userObj?.groupId?.takeIf { it != 0 }?.let { mergedGroups[it.toString()] }
                                    val parseCtx = remember(reply.pid, reply.authorId, reply.postDateTimestamp, quoteBodyByPid) {
                                        BbParseContext(
                                            authorId = reply.authorId,
                                            tid = tid,
                                            pid = reply.pid,
                                            postDateTimestamp = reply.postDateTimestamp,
                                            quoteBodyByPid = quoteBodyByPid,
                                        )
                                    }

                                    Column(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .then(
                                                if (isChild) {
                                                    Modifier
                                                        .padding(start = 22.dp)
                                                        .background(scheme.surfaceContainerLow.copy(alpha = 0.45f))
                                                } else Modifier
                                            ),
                                    ) {
                                        if (row is TreeRow.Child && (row.displayName.isNotBlank() || row.parentPid != null)) {
                                            Text(
                                                text = buildString {
                                                    append("↳ 回复 ")
                                                    if (row.displayName.isNotBlank()) append("@${row.displayName} ")
                                                    row.parentPid?.let { append("#pid:$it") }
                                                },
                                                fontSize = 11.5.sp,
                                                color = scheme.primary,
                                                modifier = Modifier
                                                    .clickable(enabled = row.parentPid != null) { row.parentPid?.let { jumpToPid(it) } }
                                                    .padding(start = 14.dp, top = 8.dp),
                                            )
                                        }
                                        ReplyFloorCard(
                                            vm = vm,
                                            reply = reply,
                                            user = userObj,
                                            groupName = groupName,
                                            topicAuthorId = topicAuthorId,
                                            tid = tid,
                                            users = mergedUsers,
                                            isHot = reply.pid != null && reply.pid in hotPids && reply.lou != 0,
                                            highlighted = highlightPid != null && reply.pid == highlightPid,
                                            isFilteringAuthor = onlyAuthorId != null && reply.authorId == onlyAuthorId,
                                            parseContext = parseCtx,
                                            onOpenImage = { url -> nav.openPhoto(url) },
                                            onOpenPid = { pid -> jumpToPid(pid) },
                                            onOpenTid = { t -> nav.openTopic(t) },
                                            onOpenFid = { f, t -> nav.openForum(f, if (t == 1) "合集 $f" else "版块 $f", t) },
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
                                                onlyAuthorId = if (onlyAuthorId == reply.authorId) null else reply.authorId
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
                                                val pid = reply.pid ?: return@ReplyFloorCard
                                                scope.launch {
                                                    runCatchingCancellable { vm.topicRepo.likeReply(tid, pid) }
                                                        .onSuccess { (msg, change) ->
                                                            allReplies = allReplies.map { r ->
                                                                if (r.pid == pid) r.copy(score = (r.score + change).coerceAtLeast(0)) else r
                                                            }
                                                            tree = ThreadTreeBuilder.buildThreadTree(allReplies, tid, onlyAuthorId)
                                                            vm.emit(msg.ifBlank { if (change > 0) "已赞同" else "已取消赞同" })
                                                        }
                                                }
                                            },
                                            onDislike = {
                                                val pid = reply.pid ?: return@ReplyFloorCard
                                                scope.launch {
                                                    runCatchingCancellable { vm.topicRepo.dislikeReply(tid, pid) }
                                                        .onSuccess { (msg, change) ->
                                                            allReplies = allReplies.map { r ->
                                                                if (r.pid == pid) r.copy(score2 = (r.score2 + change).coerceAtLeast(0)) else r
                                                            }
                                                            tree = ThreadTreeBuilder.buildThreadTree(allReplies, tid, onlyAuthorId)
                                                            vm.emit(msg.ifBlank { if (change > 0) "已反对" else "已取消反对" })
                                                        }
                                                }
                                            },
                                            onReply = {
                                                val pid = reply.pid ?: 0
                                                val snippet = BbCodeParser.extractQuoteSnippet(reply.content)
                                                vm.pendingQuote = "[quote][pid=$pid,$tid,${reply.lou ?: 0}]Reply[/pid] ${reply.authorName}: $snippet[/quote]\n"
                                                nav.openPublish(effectiveFid, tid)
                                            },
                                            onComment = {
                                                if (vm.defaultAccount == null) vm.emit("请先登录账号")
                                                else {
                                                    commentTargetPid = reply.pid
                                                    commentText = ""
                                                }
                                            },
                                            onEdit = {
                                                val pid = reply.pid ?: 0
                                                vm.editingPost = EditingPostDraft(
                                                    tid = tid,
                                                    fid = effectiveFid,
                                                    pid = pid,
                                                    subject = if (reply.lou == 0) subject else reply.subject,
                                                    content = reply.content,
                                                )
                                                nav.openPublish(effectiveFid, tid)
                                            },
                                            onShareCard = { nav.openShareCard(tid, reply.pid ?: 0) },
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
                    label = { Text("贴条内容") },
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
                                vm.topicRepo.createComment(tid, effectiveFid, pid, commentText.trim())
                            }.onSuccess { r ->
                                vm.emit(r.message)
                                if (!r.isError) {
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
}

private fun rowKey(row: TreeRow, index: Int): Any = when (row) {
    is TreeRow.Main -> "main-${row.reply.pid ?: index}"
    is TreeRow.Root -> "root-${row.reply.pid ?: index}"
    is TreeRow.Child -> "child-${row.reply.pid ?: index}"
    is TreeRow.ExpandToggle -> "toggle-${row.rootPid ?: index}"
}

private fun ThreadTreeData.repliesAuthorNames(): Map<Int, String> {
    val map = HashMap<Int, String>()
    mainFloor?.let { r -> r.authorId?.let { map[it] = r.authorName } }
    for (root in roots) {
        root.reply.authorId?.let { map[it] = root.reply.authorName }
        for (c in root.children) {
            c.reply.authorId?.let { map[it] = c.reply.authorName }
        }
    }
    return map
}
