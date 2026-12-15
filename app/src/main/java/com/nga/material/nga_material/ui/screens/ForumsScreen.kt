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
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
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
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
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
import com.nga.material.nga_material.ui.components.LoadingView
import com.nga.material.nga_material.ui.components.normalizeImageUrl
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ForumsScreen(vm: AppViewModel, nav: NavController) {
    val scope = rememberCoroutineScope()
    var showAdd by remember { mutableStateOf(false) }
    var editMode by remember { mutableStateOf(false) }
    var tabIndex by remember { mutableStateOf(0) }
    var syncingFav by remember { mutableStateOf(false) }
    var categories by remember { mutableStateOf<List<ForumCategory>>(vm.forumRepo.cachedCategoryList()) }
    var loadingCategories by remember { mutableStateOf(categories.isEmpty()) }
    var selectedCategory by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) {
        val fetched = runCatchingCancellable { vm.forumRepo.fetchCategories() }.getOrDefault(emptyList())
        if (fetched.isNotEmpty()) categories = fetched
        loadingCategories = false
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
                    if (tabIndex == 0) {
                        IconButton(onClick = { editMode = !editMode }) {
                            Text(
                                if (editMode) "完成" else "排序",
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium,
                                color = MaterialTheme.colorScheme.primary,
                            )
                        }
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
            TabRow(selectedTabIndex = tabIndex) {
                Tab(selected = tabIndex == 0, onClick = { tabIndex = 0 }, text = { Text("我的收藏") })
                Tab(selected = tabIndex == 1, onClick = { tabIndex = 1 }, text = { Text("全部版块") })
            }

            if (tabIndex == 0) {
                PullToRefreshBox(
                    isRefreshing = syncingFav,
                    onRefresh = {
                        scope.launch {
                            syncingFav = true
                            runCatchingCancellable { vm.syncFavouriteForumsFromCloud(silent = false) }
                            syncingFav = false
                        }
                    },
                    modifier = Modifier.fillMaxSize(),
                ) {
                    if (vm.favouriteForums.isEmpty()) {
                        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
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
                                    onLongClick = { editMode = !editMode },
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
            } else {
                val allForums = remember(categories) { categories.flatMap { it.forums } }
                val shownForums = remember(categories, allForums, selectedCategory) {
                    if (selectedCategory == null) allForums
                    else categories.firstOrNull { it.name == selectedCategory }?.forums ?: emptyList()
                }
                if (loadingCategories && categories.isEmpty()) {
                    LoadingView()
                } else {
                    Column(modifier = Modifier.fillMaxSize()) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState())
                                .padding(horizontal = 12.dp, vertical = 8.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            FilterChip(
                                selected = selectedCategory == null,
                                onClick = { selectedCategory = null },
                                label = { Text("全部") },
                            )
                            categories.forEach { cat ->
                                FilterChip(
                                    selected = selectedCategory == cat.name,
                                    onClick = { selectedCategory = cat.name },
                                    label = { Text(cat.name) },
                                )
                            }
                        }
                        LazyVerticalGrid(
                            columns = GridCells.Fixed(3),
                            contentPadding = PaddingValues(12.dp),
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                            modifier = Modifier.fillMaxSize(),
                        ) {
                            itemsIndexed(shownForums, key = { idx, f -> "${f.key}_$idx" }) { _, forum ->
                                val owned = vm.favouriteForums.any { it.key == forum.key }
                                AllForumGridCard(
                                    forum = forum,
                                    isFavourite = owned,
                                    onClick = { nav.openForum(forum.fid, forum.name, forum.type) },
                                    onToggleFavourite = {
                                        if (owned) vm.removeFavouriteForum(forum)
                                        else vm.addFavouriteForum(forum)
                                    },
                                )
                            }
                        }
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
        // 用 Box 作为单一根容器，确保 editMode 悬浮控制层正确叠在右上角/顶部不被 Column 挤出画布
        Box(modifier = Modifier.fillMaxSize()) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 8.dp, vertical = 10.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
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
            if (editMode) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .align(Alignment.TopCenter)
                        .padding(horizontal = 2.dp, vertical = 2.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row {
                        IconButton(onClick = onMoveLeft, modifier = Modifier.size(26.dp)) {
                            Icon(Icons.Default.ArrowBack, contentDescription = "前移", modifier = Modifier.size(15.dp))
                        }
                        IconButton(onClick = onMoveRight, modifier = Modifier.size(26.dp)) {
                            Icon(Icons.Default.ArrowForward, contentDescription = "后移", modifier = Modifier.size(15.dp))
                        }
                    }
                    IconButton(onClick = onRemove, modifier = Modifier.size(26.dp)) {
                        Icon(Icons.Default.Close, contentDescription = "移除", modifier = Modifier.size(15.dp), tint = scheme.error)
                    }
                }
            }
        }
    }
}

@Composable
private fun AllForumGridCard(
    forum: Forum,
    isFavourite: Boolean,
    onClick: () -> Unit,
    onToggleFavourite: () -> Unit,
) {
    val scheme = MaterialTheme.colorScheme
    Card(
        modifier = Modifier
            .fillMaxWidth()
            .aspectRatio(0.95f)
            .clip(RoundedCornerShape(16.dp))
            .clickable(onClick = onClick),
        colors = CardDefaults.cardColors(containerColor = scheme.surfaceContainerLow),
    ) {
        Box(modifier = Modifier.fillMaxSize()) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 8.dp, vertical = 10.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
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
            IconButton(
                onClick = onToggleFavourite,
                modifier = Modifier.align(Alignment.TopEnd).size(28.dp).padding(2.dp),
            ) {
                Icon(
                    imageVector = if (isFavourite) Icons.Default.Star else Icons.Default.StarBorder,
                    contentDescription = if (isFavourite) "取消收藏" else "收藏版块",
                    tint = if (isFavourite) scheme.primary else scheme.onSurfaceVariant,
                    modifier = Modifier.size(16.dp),
                )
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
    var remoteResults by remember { mutableStateOf<List<Forum>>(emptyList()) }
    var selectedCategory by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) {
        val fetched = runCatchingCancellable { vm.forumRepo.fetchCategories() }.getOrDefault(emptyList())
        if (fetched.isNotEmpty()) categories = fetched
        loading = false
    }

    LaunchedEffect(query) {
        val q = query.trim()
        if (q.isEmpty() || q.toIntOrNull() != null) {
            remoteResults = emptyList()
            return@LaunchedEffect
        }
        delay(300)
        remoteResults = runCatchingCancellable { vm.forumRepo.searchForumByName(q) }.getOrDefault(emptyList())
    }

    val allForums = remember(categories) { categories.flatMap { it.forums } }
    val fidInput = query.trim().toIntOrNull()
    val filtered = remember(allForums, remoteResults, query, selectedCategory, categories) {
        val q = query.trim().lowercase()
        if (q.isNotEmpty()) {
            val local = allForums.filter { it.name.lowercase().contains(q) || it.fid.toString() == q }
            (remoteResults + local).distinctBy { it.key }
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
