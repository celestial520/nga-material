package com.nga.material.nga_material.ui.screens

import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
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
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.data.FavoriteFolder
import com.nga.material.nga_material.data.Topic
import com.nga.material.nga_material.ui.components.EmptyView
import com.nga.material.nga_material.ui.components.formatTimestamp
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FavouritesHistoryScreen(vm: AppViewModel, nav: NavController, showBackButton: Boolean = true) {
    val scope = rememberCoroutineScope()
    val favListState = androidx.compose.foundation.lazy.rememberLazyListState()
    var tab by remember { mutableStateOf(0) }
    var folders by remember { mutableStateOf<List<FavoriteFolder>>(emptyList()) }
    var selectedFolderId by remember { mutableStateOf<String?>(null) }
    var favouriteTopics by remember { mutableStateOf<List<Topic>>(emptyList()) }
    var loadingFav by remember { mutableStateOf(false) }
    var loadingMoreFav by remember { mutableStateOf(false) }
    var favPage by remember { mutableStateOf(1) }
    var favMaxPage by remember { mutableStateOf(1) }
    var favError by remember { mutableStateOf<String?>(null) }
    var refreshTick by remember { mutableStateOf(0) }
    var showFolderManage by remember { mutableStateOf(false) }
    var longPressTopic by remember { mutableStateOf<Topic?>(null) }

    val uid = vm.defaultAccount?.uid

    // 单独拉取收藏夹列表
    LaunchedEffect(uid, refreshTick) {
        if (tab == 0 && uid != null) {
            runCatchingCancellable { vm.topicRepo.getFavoriteFolders(uid) }
                .onSuccess { list ->
                    folders = list
                    val sel = selectedFolderId
                    if (sel != null && sel.isNotEmpty() && list.none { it.id == sel }) {
                        selectedFolderId = null
                    }
                }
                .onFailure { favError = it.message ?: "加载收藏夹失败" }
        }
    }

    // 收藏帖子首屏（selectedFolderId == null 表示「全部」，"" 表示默认收藏夹）
    LaunchedEffect(tab, selectedFolderId, refreshTick, uid) {
        if (tab == 0 && uid != null) {
            loadingFav = true
            favError = null
            runCatchingCancellable {
                val qFolder = selectedFolderId?.takeIf { it.isNotEmpty() }
                vm.topicRepo.getFavouriteTopicList(1, qFolder)
            }
                .onSuccess {
                    favouriteTopics = it.topics.distinctBy { t -> t.tid }
                    favPage = 1
                    favMaxPage = it.maxPage
                }
                .onFailure { favError = it.message ?: "加载收藏失败" }
            loadingFav = false
        }
    }

    // 收藏帖子分页加载更多
    LaunchedEffect(tab, selectedFolderId, uid) {
        if (tab != 0 || uid == null) return@LaunchedEffect
        snapshotFlow {
            val last = favListState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0
            last to favouriteTopics.size
        }.distinctUntilChanged().collect { (last, count) ->
            if (count > 0 && last >= count - 3 && favPage < favMaxPage && !loadingMoreFav && !loadingFav) {
                loadingMoreFav = true
                val nextPage = favPage + 1
                val qFolder = selectedFolderId?.takeIf { it.isNotEmpty() }
                runCatchingCancellable { vm.topicRepo.getFavouriteTopicList(nextPage, qFolder) }
                    .onSuccess {
                        favouriteTopics = (favouriteTopics + it.topics).distinctBy { t -> t.tid }
                        favPage = nextPage
                        favMaxPage = it.maxPage
                    }
                loadingMoreFav = false
            }
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    if (showBackButton) {
                        IconButton(onClick = { nav.popBackStack() }) {
                            Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                        }
                    }
                },
                title = { Text("收藏与历史") },
                actions = {
                    IconButton(onClick = { refreshTick++ }) {
                        Icon(Icons.Default.Refresh, contentDescription = "刷新")
                    }
                },
            )
        },
    ) { padding ->
        androidx.compose.material3.pulltorefresh.PullToRefreshBox(
            isRefreshing = tab == 0 && loadingFav,
            onRefresh = { refreshTick++ },
            modifier = Modifier.padding(padding).fillMaxSize(),
        ) {
        Column(modifier = Modifier.fillMaxSize()) {
            TabRow(selectedTabIndex = tab) {
                Tab(selected = tab == 0, onClick = { tab = 0 }, text = { Text("收藏帖子") })
                Tab(selected = tab == 1, onClick = { tab = 1 }, text = { Text("浏览历史") })
                Tab(selected = tab == 2, onClick = { tab = 2 }, text = { Text("离线帖子") })
            }
            when (tab) {
                0 -> Column(modifier = Modifier.fillMaxSize()) {
                    if (uid == null) {
                        EmptyView("登录后可查看云端收藏与收藏夹")
                    } else {
                        val readTids = remember(vm.history) { vm.history.map { it.tid }.toSet() }
                        val defaultFolder = folders.firstOrNull { it.isDefault }
                        val customFolders = folders.filterNot { it.isDefault }
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState())
                                .padding(horizontal = 12.dp, vertical = 8.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            FolderChip(
                                text = "全部",
                                selected = selectedFolderId == null,
                                onClick = { selectedFolderId = null },
                            )
                            FolderChip(
                                text = defaultFolder?.let { "默认（${it.length}）" } ?: "默认",
                                selected = selectedFolderId == (defaultFolder?.id ?: ""),
                                onClick = { selectedFolderId = defaultFolder?.id ?: "" },
                            )
                            for (folder in customFolders) {
                                FolderChip(
                                    text = "${folder.name}（${folder.length}）",
                                    selected = selectedFolderId == folder.id,
                                    onClick = { selectedFolderId = folder.id },
                                )
                            }
                            OutlinedButton(
                                onClick = { showFolderManage = true },
                                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp),
                            ) { Text("管理收藏夹", fontSize = 12.sp) }
                        }
                        when {
                            loadingFav && favouriteTopics.isEmpty() -> EmptyView("加载中…")
                            favError != null -> EmptyView(favError ?: "加载失败")
                            favouriteTopics.isEmpty() -> EmptyView("该收藏夹暂无收藏")
                            else -> LazyColumn(
                                state = favListState,
                                contentPadding = PaddingValues(12.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp),
                                modifier = Modifier.fillMaxSize(),
                            ) {
                                items(favouriteTopics.size, key = { favouriteTopics[it].tid ?: it }) { idx ->
                                    val topic = favouriteTopics[idx]
                                    val tid = topic.tid ?: return@items
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Box(modifier = Modifier.weight(1f)) {
                                            TopicRow(
                                                topic = topic,
                                                listFontScale = vm.settings.listFontScale,
                                                readTids = readTids,
                                                userNotes = vm.settings.userNotes,
                                                showForumName = true,
                                                onClick = {
                                                    vm.recordHistory(tid, topic.fid, topic.subject, topic.author)
                                                    nav.openTopicAuto(tid, topic.fid, topic.authorId, vm.settings.threadReadMode)
                                                },
                                                onLongClick = { longPressTopic = topic },
                                            )
                                        }
                                        IconButton(onClick = {
                                            scope.launch {
                                                val fid = selectedFolderId?.takeIf { it.isNotEmpty() }
                                                runCatchingCancellable {
                                                    if (fid != null) vm.topicRepo.removeTopicFromFolder(tid, fid)
                                                    else vm.topicRepo.removeFavoriteTopic(tid)
                                                }
                                                vm.emit("已从收藏移除")
                                                refreshTick++
                                            }
                                        }) {
                                            Icon(Icons.Default.Delete, contentDescription = "取消收藏")
                                        }
                                    }
                                }
                                if (loadingMoreFav) {
                                    item(key = "fav_loading_more") {
                                        androidx.compose.material3.Text(
                                            "加载更多…",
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
                1 -> {
                    if (vm.history.isEmpty()) {
                        EmptyView("暂无浏览历史")
                    } else {
                        Column(modifier = Modifier.fillMaxSize()) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 12.dp, vertical = 4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text("共 ${vm.history.size} 条", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                                TextButton(onClick = { vm.clearHistory() }) { Text("清空历史") }
                            }
                            LazyColumn(
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp),
                                modifier = Modifier.fillMaxSize(),
                            ) {
                                items(vm.history.size, key = { vm.history[it].tid }) { idx ->
                                    val item = vm.history[idx]
                                    Card(modifier = Modifier.fillMaxWidth()) {
                                        Row(verticalAlignment = Alignment.CenterVertically) {
                                            ListItem(
                                                modifier = Modifier.weight(1f).clickable {
                                                    vm.recordHistory(item.tid, item.fid, item.subject, item.author)
                                                    nav.openTopicAuto(item.tid, item.fid, null, vm.settings.threadReadMode)
                                                },
                                                headlineContent = {
                                                    Text(
                                                        item.subject.ifBlank { "帖子 #${item.tid}" },
                                                        maxLines = 2,
                                                        overflow = TextOverflow.Ellipsis,
                                                    )
                                                },
                                                supportingContent = {
                                                    Text(
                                                        listOfNotNull(
                                                            item.author,
                                                            formatTimestamp(item.time).takeIf { it.isNotBlank() },
                                                        ).joinToString(" · "),
                                                        fontSize = 11.sp,
                                                    )
                                                },
                                            )
                                            IconButton(onClick = { vm.removeHistory(item.tid) }) {
                                                Icon(Icons.Default.Delete, contentDescription = "删除历史")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                else -> {
                    if (vm.savedTopics.isEmpty()) {
                        EmptyView("暂无离线帖子\n在帖子列表长按可离线保存整帖")
                    } else {
                        LazyColumn(
                            contentPadding = PaddingValues(12.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier.fillMaxSize(),
                        ) {
                            items(vm.savedTopics.size, key = { vm.savedTopics[it].tid }) { idx ->
                                val record = vm.savedTopics[idx]
                                Card(modifier = Modifier.fillMaxWidth()) {
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        ListItem(
                                            modifier = Modifier.weight(1f).clickable {
                                                vm.offlineOverride = record.pages
                                                nav.openTopic(record.tid, record.fid)
                                            },
                                            headlineContent = {
                                                Text(
                                                    record.subject.ifBlank { "帖子 #${record.tid}" },
                                                    maxLines = 2,
                                                    overflow = TextOverflow.Ellipsis,
                                                )
                                            },
                                            supportingContent = {
                                                Text(
                                                    "已存 ${record.savedPages}/${record.totalPages} 页" +
                                                        (if (record.capped) "（上限 50 页）" else "") +
                                                        " · ${formatTimestamp(record.savedAt)}",
                                                    fontSize = 11.sp,
                                                )
                                            },
                                        )
                                        IconButton(onClick = { vm.deleteSavedTopic(record.tid) }) {
                                            Icon(Icons.Default.Delete, contentDescription = "删除离线帖子")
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

    if (showFolderManage && uid != null) {
        FolderManageDialog(
            vm = vm,
            uid = uid,
            onDismiss = { showFolderManage = false },
            onChanged = { refreshTick++ },
        )
    }

    longPressTopic?.let { t ->
        com.nga.material.nga_material.ui.components.TopicLongPressDialog(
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
}

@Composable
private fun FolderChip(text: String, selected: Boolean, onClick: () -> Unit) {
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

@Composable
private fun FolderManageDialog(
    vm: AppViewModel,
    uid: String,
    onDismiss: () -> Unit,
    onChanged: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var folders by remember { mutableStateOf<List<FavoriteFolder>>(emptyList()) }
    var newName by remember { mutableStateOf("") }
    var renameTarget by remember { mutableStateOf<FavoriteFolder?>(null) }
    var renameText by remember { mutableStateOf("") }
    var deleteTarget by remember { mutableStateOf<FavoriteFolder?>(null) }
    var busy by remember { mutableStateOf(false) }

    suspend fun reload() {
        folders = runCatchingCancellable { vm.topicRepo.getFavoriteFolders(uid) }
            .getOrDefault(listOf(FavoriteFolder("0", "默认收藏夹", 0, true)))
        onChanged()
    }

    LaunchedEffect(Unit) { reload() }

    AlertDialog(
        onDismissRequest = { if (!busy) onDismiss() },
        title = { Text("管理收藏夹") },
        text = {
            Column(modifier = Modifier.fillMaxWidth()) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    OutlinedTextField(
                        value = newName,
                        onValueChange = { newName = it },
                        label = { Text("新收藏夹名称") },
                        singleLine = true,
                        modifier = Modifier.weight(1f),
                    )
                    Spacer(Modifier.width(6.dp))
                    Button(
                        enabled = newName.isNotBlank() && !busy,
                        onClick = {
                            scope.launch {
                                busy = true
                                runCatchingCancellable { vm.topicRepo.createFavoriteFolder(newName.trim()) }
                                    .onSuccess { vm.emit("已新建收藏夹"); newName = ""; reload() }
                                    .onFailure { vm.emit("新建失败：${it.message}") }
                                busy = false
                            }
                        },
                    ) { Text("新建") }
                }
                Spacer(Modifier.padding(top = 6.dp))
                LazyColumn(modifier = Modifier.heightIn(max = 320.dp)) {
                    items(folders.size, key = { folders[it].id }) { idx ->
                        val folder = folders[idx]
                        Column(modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
                            Text(
                                folder.name + if (folder.isDefault) "（默认）" else "",
                                fontSize = 13.sp,
                            )
                            Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                                if (!folder.isDefault) {
                                    TextButton(onClick = {
                                        scope.launch {
                                            busy = true
                                            runCatchingCancellable {
                                                vm.topicRepo.renameFavoriteFolder(folder.id, folder.name, isDefault = true)
                                            }
                                            reload()
                                            busy = false
                                        }
                                    }, enabled = !busy) { Text("设为默认", fontSize = 11.sp) }
                                }
                                TextButton(onClick = {
                                    renameTarget = folder
                                    renameText = folder.name
                                }, enabled = !busy) { Text("重命名", fontSize = 11.sp) }
                                if (folder.id != "0") {
                                    TextButton(onClick = { deleteTarget = folder }, enabled = !busy) {
                                        Text("删除", fontSize = 11.sp, color = MaterialTheme.colorScheme.error)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss, enabled = !busy) { Text("完成") } },
    )

    renameTarget?.let { folder ->
        AlertDialog(
            onDismissRequest = { renameTarget = null },
            title = { Text("重命名收藏夹") },
            text = {
                OutlinedTextField(value = renameText, onValueChange = { renameText = it }, singleLine = true)
            },
            confirmButton = {
                TextButton(onClick = {
                    scope.launch {
                        busy = true
                        runCatchingCancellable {
                            vm.topicRepo.renameFavoriteFolder(folder.id, renameText.trim(), folder.isDefault)
                        }
                        val target = renameTarget
                        renameTarget = null
                        reload()
                        busy = false
                        if (target == null) vm.emit("重命名完成")
                    }
                }) { Text("保存") }
            },
            dismissButton = { TextButton(onClick = { renameTarget = null }) { Text("取消") } },
        )
    }

    deleteTarget?.let { folder ->
        AlertDialog(
            onDismissRequest = { deleteTarget = null },
            title = { Text("删除收藏夹") },
            text = { Text("确认删除「${folder.name}」？其中的收藏帖子可能被一并移除。") },
            confirmButton = {
                TextButton(onClick = {
                    scope.launch {
                        busy = true
                        runCatchingCancellable { vm.topicRepo.deleteFavoriteFolder(folder.id) }
                        deleteTarget = null
                        reload()
                        busy = false
                        vm.emit("已删除收藏夹")
                    }
                }) { Text("删除", color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = { TextButton(onClick = { deleteTarget = null }) { Text("取消") } },
        )
    }
}
