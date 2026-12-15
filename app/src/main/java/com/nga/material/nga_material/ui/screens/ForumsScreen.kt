package com.nga.material.nga_material.ui.screens

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.ArrowForward
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import coil.compose.AsyncImage
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.data.Forum
import com.nga.material.nga_material.data.ForumCategory
import com.nga.material.nga_material.ui.components.normalizeImageUrl

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ForumsScreen(vm: AppViewModel, nav: NavController) {
    var showAdd by remember { mutableStateOf(false) }
    var editMode by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        runCatchingCancellable { vm.forumRepo.fetchCategories() }
        val acc = vm.defaultAccount
        if (acc != null) {
            runCatchingCancellable { vm.messageRepo.getNotifications() }
                .onSuccess { vm.unreadCount = it.unread }
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("NGA Material", fontWeight = FontWeight.Bold) },
                actions = {
                    IconButton(onClick = { vm.syncFavouriteForumsFromCloud(silent = false) }) {
                        Icon(Icons.Default.Refresh, contentDescription = "同步云端收藏版块")
                    }
                    IconButton(onClick = { showAdd = true }) {
                        Icon(Icons.Default.Add, contentDescription = "添加版块")
                    }
                    IconButton(onClick = { nav.navigate(Routes.MESSAGES) }) {
                        BadgedBox(
                            badge = {
                                if (vm.unreadCount > 0) {
                                    Badge { Text(vm.unreadCount.coerceAtMost(99).toString()) }
                                }
                            }
                        ) {
                            Icon(Icons.Default.Notifications, contentDescription = "通知与私信")
                        }
                    }
                },
            )
        },
    ) { padding ->
        Column(modifier = Modifier.padding(padding).fillMaxSize()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    "收藏版块",
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.weight(1f),
                )
                TextButton(onClick = { editMode = !editMode }) {
                    Text(if (editMode) "完成" else "编辑排序")
                }
            }
            if (vm.favouriteForums.isEmpty()) {
                Box(
                    modifier = Modifier.fillMaxSize(),
                    contentAlignment = Alignment.Center,
                ) {
                    Text("还没有收藏版块，点击右上角 + 添加", color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            } else {
                LazyVerticalGrid(
                    columns = GridCells.Fixed(3),
                    contentPadding = PaddingValues(12.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                    modifier = Modifier.fillMaxSize(),
                ) {
                    itemsIndexed(vm.favouriteForums, key = { _, f -> f.key }) { index, forum ->
                        ForumGridCard(
                            forum = forum,
                            editMode = editMode,
                            onClick = {
                                if (!editMode) nav.openForum(forum.fid, forum.name, forum.type)
                            },
                            onLongClick = { editMode = true },
                            onMoveLeft = {
                                if (index > 0) {
                                    val list = vm.favouriteForums.toMutableList()
                                    val item = list.removeAt(index)
                                    list.add(index - 1, item)
                                    vm.saveFavouriteForums(list)
                                }
                            },
                            onMoveRight = {
                                if (index < vm.favouriteForums.size - 1) {
                                    val list = vm.favouriteForums.toMutableList()
                                    val item = list.removeAt(index)
                                    list.add(index + 1, item)
                                    vm.saveFavouriteForums(list)
                                }
                            },
                            onRemove = { vm.removeFavouriteForum(forum) },
                        )
                    }
                }
            }
        }
    }

    if (showAdd) {
        AddForumDialog(
            vm = vm,
            onDismiss = { showAdd = false },
            onPicked = { forum ->
                showAdd = false
                nav.openForum(forum.fid, forum.name, forum.type)
            },
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ForumGridCard(
    forum: Forum,
    editMode: Boolean,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
    onMoveLeft: () -> Unit,
    onMoveRight: () -> Unit,
    onRemove: () -> Unit,
) {
    val scheme = MaterialTheme.colorScheme
    Card(
        modifier = Modifier
            .fillMaxWidth()
            .aspectRatio(0.95f)
            .clip(RoundedCornerShape(16.dp))
            .combinedClickable(onClick = onClick, onLongClick = onLongClick),
        colors = CardDefaults.cardColors(containerColor = scheme.surfaceContainerLow),
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 8.dp, vertical = 10.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            // 官方版块图标：底层首字徽章，上层真实图标（加载失败自然露出底层）
            Box(
                modifier = Modifier
                    .size(40.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(scheme.primaryContainer),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = forum.name.take(1).ifBlank { "N" },
                    color = scheme.onPrimaryContainer,
                    fontSize = 19.sp,
                    fontWeight = FontWeight.Bold,
                )
                AsyncImage(
                    model = normalizeImageUrl("https://img4.nga.cn/ngabbs/nga_classic/f/app/${forum.fid}.png"),
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.matchParentSize().clip(RoundedCornerShape(10.dp)),
                )
            }
            Spacer(Modifier.height(6.dp))
            Text(
                text = forum.name,
                fontSize = 12.5.sp,
                lineHeight = 16.sp,
                fontWeight = FontWeight.Medium,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Box(modifier = Modifier.fillMaxSize().padding(8.dp)) {
            if (editMode) {
                Row(
                    modifier = Modifier.align(Alignment.TopCenter),
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    IconButton(onClick = onMoveLeft, modifier = Modifier.size(28.dp)) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "前移", modifier = Modifier.size(16.dp))
                    }
                    IconButton(onClick = onMoveRight, modifier = Modifier.size(28.dp)) {
                        Icon(Icons.Default.ArrowForward, contentDescription = "后移", modifier = Modifier.size(16.dp))
                    }
                }
                IconButton(
                    onClick = onRemove,
                    modifier = Modifier.align(Alignment.TopEnd).size(28.dp),
                ) {
                    Icon(Icons.Default.Close, contentDescription = "移除", modifier = Modifier.size(16.dp))
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AddForumDialog(
    vm: AppViewModel,
    onDismiss: () -> Unit,
    onPicked: (Forum) -> Unit,
) {
    var categories by remember { mutableStateOf<List<ForumCategory>>(vm.forumRepo.cachedCategoryList()) }
    var query by remember { mutableStateOf("") }
    var loading by remember { mutableStateOf(categories.isEmpty()) }
    var selectedCategory by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) {
        val fetched = runCatchingCancellable { vm.forumRepo.fetchCategories() }.getOrDefault(emptyList())
        if (fetched.isNotEmpty()) categories = fetched
        loading = false
    }

    val allForums = remember(categories) { categories.flatMap { it.forums } }
    val fidInput = query.trim().toIntOrNull()
    // 搜索框为空时按所选分类展示；非空时全局匹配版块名或 FID
    val filtered = remember(allForums, query, selectedCategory, categories) {
        val q = query.trim().lowercase()
        if (q.isNotEmpty()) {
            allForums.filter { it.name.lowercase().contains(q) || it.fid.toString() == q }
        } else if (selectedCategory == null) {
            allForums
        } else {
            categories.firstOrNull { it.name == selectedCategory }?.forums ?: emptyList()
        }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("添加版块") },
        text = {
            Column(modifier = Modifier.fillMaxWidth()) {
                OutlinedTextField(
                    value = query,
                    onValueChange = { query = it },
                    label = { Text("搜索版块名或输入 FID（如 -7）") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(top = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    FilterChip(
                        selected = selectedCategory == null,
                        onClick = { selectedCategory = null },
                        label = { Text("全部") },
                    )
                    categories.forEach { category ->
                        FilterChip(
                            selected = selectedCategory == category.name,
                            onClick = { selectedCategory = category.name },
                            label = { Text(category.name) },
                        )
                    }
                }
                if (fidInput != null) {
                    TextButton(
                        onClick = {
                            val forum = allForums.firstOrNull { it.fid == fidInput }
                                ?: Forum(fidInput, "版块 $fidInput")
                            vm.addFavouriteForum(forum)
                            onPicked(forum)
                        },
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Text("直达并收藏 FID $fidInput")
                    }
                }
                if (loading) {
                    Text("正在加载版块分类…", modifier = Modifier.padding(12.dp))
                }
                LazyColumn(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 360.dp),
                ) {
                    items(filtered.size, key = { filtered[it].key }) { index ->
                        val forum = filtered[index]
                        val owned = vm.favouriteForums.any { it.key == forum.key }
                        ListItem(
                            headlineContent = { Text(forum.name) },
                            supportingContent = { Text("FID ${forum.fid}") },
                            trailingContent = {
                                if (!owned) {
                                    IconButton(onClick = {
                                        vm.addFavouriteForum(forum)
                                        onPicked(forum)
                                    }) {
                                        Icon(Icons.Default.Add, contentDescription = "收藏")
                                    }
                                } else {
                                    Text("已收藏", fontSize = 11.sp, color = MaterialTheme.colorScheme.primary)
                                }
                            },
                            modifier = Modifier.clickable {
                                if (!owned) vm.addFavouriteForum(forum)
                                onPicked(forum)
                            },
                        )
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("关闭") } },
    )
}
