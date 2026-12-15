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
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Send
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.core.nga.ThreadTreeBuilder
import com.nga.material.nga_material.core.nga.ThreadTreeData
import com.nga.material.nga_material.data.Reply
import com.nga.material.nga_material.ui.components.BbBlocksView
import com.nga.material.nga_material.ui.components.UserAvatar
import com.nga.material.nga_material.ui.components.formatPostDate
import kotlinx.coroutines.launch

private sealed class TreeRow {
    data class Main(val reply: Reply) : TreeRow()
    data class Root(val reply: Reply, val childCount: Int) : TreeRow()
    data class Child(
        val reply: Reply,
        val parentPid: Int?,
        val parentAuthor: Int?,
        val displayName: String,
    ) : TreeRow()
    data class ExpandToggle(val rootPid: Int?, val hidden: Int, val expanded: Boolean) : TreeRow()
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

    LaunchedEffect(tid, onlyAuthorId, refreshTick) {
        loading = true
        error = null
        cancelRequested = false
        progressText = "正在加载第 1 页…"
        val collected = ArrayList<Reply>()
        val seenPids = HashSet<Int>()
        val first = runCatchingCancellable { vm.topicRepo.getTopicDetail(tid, page = 1, authorId = onlyAuthorId) }
            .getOrElse {
                error = it.message ?: "加载失败"
                loading = false
                return@LaunchedEffect
            }
        subject = first.subject.ifBlank { "帖子 #$tid" }
        fun addPage(page: com.nga.material.nga_material.data.TopicDetailData) {
            for (r in page.replies) {
                val pid = r.pid ?: continue
                if (seenPids.add(pid)) collected.add(r)
            }
        }
        addPage(first)
        allReplies = collected.toList()
        tree = ThreadTreeBuilder.buildThreadTree(collected, tid, onlyAuthorId)
        for (p in 2..first.totalPage.coerceAtMost(50)) {
            if (cancelRequested) break
            progressText = "正在加载第 $p / ${first.totalPage} 页…"
            val page = runCatchingCancellable { vm.topicRepo.getTopicDetail(tid, page = p, authorId = onlyAuthorId) }.getOrNull() ?: break
            addPage(page)
            allReplies = collected.toList()
            tree = ThreadTreeBuilder.buildThreadTree(collected, tid, onlyAuthorId)
        }
        progressText = ""
        loading = false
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
            scope.launch { listState.animateScrollToItem(idx) }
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
                        "递进树 · $subject",
                        maxLines = 1,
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
                        nav.navigate(
                            "topic/$tid?fid=$fidArg&page=1&pid=0&authorId=${authorIdArg}"
                        ) {
                            popUpTo(Routes.THREAD_TREE) { inclusive = true }
                        }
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
                            nav.openPublish(fidArg.takeIf { it > 0 } ?: 0, tid)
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
                LazyColumn(
                    state = listState,
                    contentPadding = PaddingValues(12.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                    modifier = Modifier.fillMaxSize(),
                ) {
                    items(rows.size, key = { idx -> rowKey(rows[idx], idx) }) { idx ->
                        when (val row = rows[idx]) {
                            is TreeRow.Main -> TreeFloorCard(
                                vm = vm, nav = nav, tid = tid, fid = fidArg.takeIf { it > 0 } ?: 0,
                                reply = row.reply,
                                badge = "主楼",
                                highlighted = highlightPid != null && row.reply.pid == highlightPid,
                                onOpenImage = { nav.openPhoto(it) },
                                onOpenPid = { jumpToPid(it) },
                                onToggleOnlyAuthor = { onlyAuthorId = it },
                                onRefresh = { refreshTick++ },
                            )
                            is TreeRow.Root -> TreeFloorCard(
                                vm = vm, nav = nav, tid = tid, fid = fidArg.takeIf { it > 0 } ?: 0,
                                reply = row.reply,
                                badge = if (row.childCount > 0) "顶层根 · ${row.childCount} 条回复" else "顶层回复",
                                highlighted = highlightPid != null && row.reply.pid == highlightPid,
                                onOpenImage = { nav.openPhoto(it) },
                                onOpenPid = { jumpToPid(it) },
                                onToggleOnlyAuthor = { onlyAuthorId = it },
                                onRefresh = { refreshTick++ },
                            )
                            is TreeRow.Child -> {
                                Card(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(start = 18.dp),
                                    colors = CardDefaults.cardColors(
                                        containerColor = if (highlightPid != null && row.reply.pid == highlightPid) {
                                            MaterialTheme.colorScheme.secondaryContainer
                                        } else {
                                            MaterialTheme.colorScheme.surfaceContainerLow
                                        },
                                    ),
                                ) {
                                    Column(modifier = Modifier.padding(10.dp)) {
                                        Row(verticalAlignment = Alignment.CenterVertically) {
                                            UserAvatar(
                                                uid = row.reply.authorId?.toString() ?: "",
                                                name = row.reply.authorName,
                                                avatarUrl = row.reply.authorAvatar,
                                                size = 22,
                                            )
                                            Spacer(Modifier.width(6.dp))
                                            Text(
                                                row.reply.authorName.ifBlank { "匿名用户" },
                                                fontSize = 12.5.sp,
                                                fontWeight = FontWeight.Medium,
                                                color = MaterialTheme.colorScheme.primary,
                                            )
                                            Spacer(Modifier.width(6.dp))
                                            Text(
                                                "#${row.reply.lou ?: 0} ${formatPostDate(row.reply.postDate)}",
                                                fontSize = 10.5.sp,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            )
                                        }
                                        if (row.parentPid != null) {
                                            val targetName = row.displayName.ifBlank {
                                                row.parentAuthor?.let { "UID $it" } ?: "上级楼层"
                                            }
                                            Text(
                                                "回复 @$targetName →",
                                                fontSize = 11.sp,
                                                color = MaterialTheme.colorScheme.primary,
                                                modifier = Modifier
                                                    .padding(vertical = 2.dp)
                                                    .clickable { jumpToPid(row.parentPid) },
                                            )
                                        }
                                        BbBlocksView(
                                            raw = com.nga.material.nga_material.core.nga.BbCodeParser.cleanCommentContent(row.reply.content),
                                            fontScale = vm.settings.fontScale * 0.95,
                                            lineHeightMult = vm.settings.lineHeight,
                                            onOpenImage = { nav.openPhoto(it) },
                                            onOpenPid = { jumpToPid(it) },
                                            compact = true,
                                        )
                                        Row {
                                            Text(
                                                "赞同 ${row.reply.score} · 反对 ${row.reply.score2}",
                                                fontSize = 10.5.sp,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            )
                                        }
                                    }
                                }
                            }
                            is TreeRow.ExpandToggle -> {
                                TextButton(
                                    onClick = {
                                        val rootPid = row.rootPid
                                        if (rootPid != null) {
                                            expandedRoots = if (row.expanded) {
                                                expandedRoots - rootPid
                                            } else {
                                                expandedRoots + rootPid
                                            }
                                        }
                                    },
                                    modifier = Modifier.padding(start = 18.dp),
                                ) {
                                    Text(if (row.expanded) "收起回复" else "展开剩余 ${row.hidden} 条回复")
                                }
                            }
                        }
                    }
                }
            }
            if (loading && data != null) {
                Card(
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .padding(8.dp),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(progressText.ifBlank { "加载中…" }, fontSize = 12.sp)
                        TextButton(onClick = { cancelRequested = true }) { Text("查看已加载") }
                    }
                }
            }
        }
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

@Composable
private fun TreeFloorCard(
    vm: AppViewModel,
    nav: NavController,
    tid: Int,
    fid: Int,
    reply: Reply,
    badge: String,
    highlighted: Boolean,
    onOpenImage: (String) -> Unit,
    onOpenPid: (Int) -> Unit,
    onToggleOnlyAuthor: (Int?) -> Unit,
    onRefresh: () -> Unit,
) {
    val scheme = MaterialTheme.colorScheme
    val context = androidx.compose.ui.platform.LocalContext.current
    val scope = rememberCoroutineScope()
    var menuExpanded by remember { mutableStateOf(false) }
    var scoreDelta by remember(reply.pid) { mutableStateOf(0) }
    var commentText by remember { mutableStateOf<String?>(null) }
    val pid = reply.pid ?: 0
    Card(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp)),
        colors = CardDefaults.cardColors(containerColor = scheme.surfaceContainerLow),
        border = if (highlighted) androidx.compose.foundation.BorderStroke(1.5.dp, scheme.primary) else null,
    ) {
        Column(modifier = Modifier.padding(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                UserAvatar(
                    uid = reply.authorId?.toString() ?: "",
                    name = reply.authorName,
                    avatarUrl = reply.authorAvatar,
                    size = 28,
                )
                Spacer(Modifier.width(8.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        reply.authorName.ifBlank { "匿名用户" },
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = scheme.primary,
                    )
                    Text(
                        "$badge · ${formatPostDate(reply.postDate)}",
                        fontSize = 10.5.sp,
                        color = scheme.onSurfaceVariant,
                    )
                }
                Box {
                    IconButton(onClick = { menuExpanded = true }, modifier = Modifier.size(32.dp)) {
                        Icon(Icons.Default.MoreVert, contentDescription = "更多", tint = scheme.onSurfaceVariant)
                    }
                    DropdownMenu(expanded = menuExpanded, onDismissRequest = { menuExpanded = false }) {
                        DropdownMenuItem(text = { Text("复制内容") }, onClick = {
                            menuExpanded = false
                            val cm = context.getSystemService(android.content.Context.CLIPBOARD_SERVICE) as? android.content.ClipboardManager
                            cm?.setPrimaryClip(android.content.ClipData.newPlainText("楼层内容", reply.content))
                            vm.emit("已复制楼层内容")
                        })
                        DropdownMenuItem(text = { Text("引用回复") }, onClick = {
                            menuExpanded = false
                            vm.pendingQuote = "[quote][pid=$pid,$tid,${reply.lou ?: 0}]Reply[/pid] ${reply.authorName}: ${reply.content.take(250)}[/quote]\n"
                            nav.openPublish(fid, tid)
                        })
                        DropdownMenuItem(text = { Text("贴条") }, onClick = {
                            menuExpanded = false
                            commentText = ""
                        })
                        if (reply.authorId != null && reply.authorId.toString() == vm.defaultAccount?.uid) {
                            DropdownMenuItem(text = { Text("编辑自己楼层") }, onClick = {
                                menuExpanded = false
                                vm.editingPost = com.nga.material.nga_material.EditingPostDraft(
                                    tid, fid, pid, if (reply.lou == 0) "" else "", reply.content,
                                )
                                nav.openPublish(fid, tid)
                            })
                        }
                        DropdownMenuItem(text = { Text("只看此人") }, onClick = {
                            menuExpanded = false
                            reply.authorId?.let { onToggleOnlyAuthor(it) }
                        })
                        DropdownMenuItem(text = { Text("查看主页") }, onClick = {
                            menuExpanded = false
                            reply.authorId?.let { nav.openProfile(it.toString(), reply.authorName) }
                        })
                        DropdownMenuItem(text = { Text("备注") }, onClick = {
                            menuExpanded = false
                            reply.authorId?.let { uid ->
                                vm.setUserNote(uid.toString(), vm.settings.userNotes[uid.toString()] ?: "")
                                vm.emit("可在设置中编辑 ${reply.authorName} 的备注")
                            }
                        })
                        DropdownMenuItem(text = { Text("屏蔽用户") }, onClick = {
                            menuExpanded = false
                            reply.authorId?.let { vm.addBlockUser(it.toString()); vm.emit("已屏蔽该用户") }
                        })
                        DropdownMenuItem(text = { Text("生成分享卡片") }, onClick = {
                            menuExpanded = false
                            nav.navigate("sharecard/$tid")
                        })
                    }
                }
            }
            Spacer(Modifier.height(4.dp))
            BbBlocksView(
                raw = reply.content,
                fontScale = vm.settings.fontScale,
                lineHeightMult = vm.settings.lineHeight,
                onOpenImage = onOpenImage,
                onOpenPid = onOpenPid,
                modifier = Modifier.padding(top = 2.dp),
            )
            Spacer(Modifier.height(6.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = {
                    scope.launch {
                        val r = runCatchingCancellable { vm.topicRepo.likeReply(tid, pid) }.getOrNull()
                        if (r != null) scoreDelta = r.second
                    }
                }) { Text("赞同 ${reply.score + scoreDelta}", fontSize = 12.sp) }
                TextButton(onClick = {
                    scope.launch {
                        val r = runCatchingCancellable { vm.topicRepo.dislikeReply(tid, pid) }.getOrNull()
                        if (r != null) scoreDelta = r.second
                    }
                }) { Text("反对 ${reply.score2 + scoreDelta}", fontSize = 12.sp) }
                Spacer(Modifier.weight(1f))
                TextButton(onClick = {
                    vm.pendingQuote = "[quote][pid=$pid,$tid,${reply.lou ?: 0}]Reply[/pid] ${reply.authorName}: ${reply.content.take(250)}[/quote]\n"
                    nav.openPublish(fid, tid)
                }) { Text("回复", fontSize = 12.sp) }
            }
        }
    }
    commentText?.let { text ->
        var input by remember { mutableStateOf(text) }
        androidx.compose.material3.AlertDialog(
            onDismissRequest = { commentText = null },
            title = { Text("发贴条") },
            text = {
                androidx.compose.material3.OutlinedTextField(
                    value = input,
                    onValueChange = { input = it },
                    label = { Text("贴条内容") },
                    modifier = Modifier.fillMaxWidth(),
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    scope.launch {
                        val r = runCatchingCancellable { vm.topicRepo.createComment(tid, fid, pid, input) }.getOrNull()
                        if (r != null && !r.isError) {
                            vm.emit("贴条成功")
                            commentText = null
                            onRefresh()
                        } else {
                            vm.emit(r?.message ?: "贴条失败")
                        }
                    }
                }) { Text("发送") }
            },
            dismissButton = { TextButton(onClick = { commentText = null }) { Text("取消") } },
        )
    }
}
