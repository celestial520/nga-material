package com.nga.material.nga_material.ui.components

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.data.FavoriteFolder
import kotlinx.coroutines.launch

/**
 * 收藏夹选择 + 完整管理弹窗：
 * - 点击某收藏夹直接把帖子收藏进去；
 * - 提供「取消收藏本帖」；
 * - 支持新建 / 重命名 / 删除收藏夹（默认夹禁止删除，删除需二次确认）。
 *
 * 所有 CRUD 失败都通过 [AppViewModel.emit] 明确提示，不吞错。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FavoriteFolderSheet(
    vm: AppViewModel,
    tid: Int,
    onDismiss: () -> Unit,
    onChanged: (Boolean) -> Unit = {},
) {
    val scope = rememberCoroutineScope()
    var folders by remember { mutableStateOf<List<FavoriteFolder>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var busy by remember { mutableStateOf(false) }

    var showCreate by remember { mutableStateOf(false) }
    var createName by remember { mutableStateOf("") }
    var createDefault by remember { mutableStateOf(false) }
    var renameTarget by remember { mutableStateOf<FavoriteFolder?>(null) }
    var renameName by remember { mutableStateOf("") }
    var deleteTarget by remember { mutableStateOf<FavoriteFolder?>(null) }

    suspend fun reload() {
        val uid = vm.defaultAccount?.uid
        folders = if (uid != null) {
            runCatchingCancellable { vm.topicRepo.getFavoriteFolders(uid) }
                .getOrDefault(listOf(FavoriteFolder("0", "默认收藏夹", 0, true)))
        } else {
            listOf(FavoriteFolder("0", "默认收藏夹", 0, true))
        }
        loading = false
    }

    LaunchedEffect(Unit) { reload() }

    ModalBottomSheet(onDismissRequest = { if (!busy) onDismiss() }) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp)
                .padding(bottom = 20.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    "选择收藏夹",
                    fontSize = 16.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.weight(1f),
                )
                TextButton(onClick = {
                    createName = ""
                    createDefault = false
                    showCreate = true
                }) {
                    Icon(Icons.Default.Add, contentDescription = null)
                    Spacer(Modifier.width(4.dp))
                    Text("新建收藏夹")
                }
            }

            if (loading) {
                Text("正在加载收藏夹…", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            } else if (folders.isEmpty()) {
                Text("暂无收藏夹，请先新建一个", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            } else {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 420.dp)
                        .verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    for (folder in folders) {
                        Surface(
                            color = MaterialTheme.colorScheme.surfaceContainerLow,
                            shape = MaterialTheme.shapes.medium,
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable(enabled = !busy) {
                                    scope.launch {
                                        busy = true
                                        runCatchingCancellable {
                                            vm.topicRepo.addFavoriteTopic(tid, folder.id)
                                        }.onSuccess {
                                            vm.emit("已收藏到「${folder.name}」")
                                            onChanged(true)
                                            onDismiss()
                                        }.onFailure { e ->
                                            vm.emit("收藏失败：${e.message ?: "未知错误"}")
                                        }
                                        busy = false
                                    }
                                },
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 12.dp, vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                if (folder.isDefault) {
                                    Icon(
                                        Icons.Default.Star,
                                        contentDescription = null,
                                        tint = MaterialTheme.colorScheme.primary,
                                    )
                                    Spacer(Modifier.width(8.dp))
                                }
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(folder.name.ifBlank { "默认收藏夹" }, fontSize = 14.sp)
                                    Text(
                                        buildString {
                                            append("${folder.length} 帖")
                                            if (folder.isDefault) append(" · 默认")
                                        },
                                        fontSize = 11.sp,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                                IconButton(onClick = {
                                    renameTarget = folder
                                    renameName = folder.name
                                }) {
                                    Icon(Icons.Default.Edit, contentDescription = "重命名")
                                }
                                if (!folder.isDefault) {
                                    IconButton(onClick = { deleteTarget = folder }) {
                                        Icon(Icons.Default.Delete, contentDescription = "删除")
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Spacer(Modifier.height(8.dp))
            TextButton(
                onClick = {
                    scope.launch {
                        busy = true
                        runCatchingCancellable { vm.topicRepo.removeFavoriteTopic(tid) }
                            .onSuccess {
                                vm.emit("已取消收藏本帖")
                                onChanged(false)
                                onDismiss()
                            }
                            .onFailure { e -> vm.emit("取消收藏失败：${e.message ?: "未知错误"}") }
                        busy = false
                    }
                },
                enabled = !busy,
                modifier = Modifier.fillMaxWidth(),
            ) { Text("取消收藏本帖") }
        }
    }

    // 新建收藏夹
    if (showCreate) {
        AlertDialog(
            onDismissRequest = { showCreate = false },
            title = { Text("新建收藏夹") },
            text = {
                Column {
                    OutlinedTextField(
                        value = createName,
                        onValueChange = { createName = it },
                        label = { Text("名称") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Checkbox(checked = createDefault, onCheckedChange = { createDefault = it })
                        Text("设为默认", fontSize = 13.sp)
                    }
                }
            },
            confirmButton = {
                TextButton(
                    enabled = createName.isNotBlank(),
                    onClick = {
                        val name = createName.trim()
                        val setDefault = createDefault
                        showCreate = false
                        scope.launch {
                            busy = true
                            val res = runCatchingCancellable {
                                vm.topicRepo.createFavoriteFolder(name, setDefault)
                            }
                            if (res.isFailure) {
                                vm.emit("新建收藏夹失败：${res.exceptionOrNull()?.message ?: "未知错误"}")
                            } else {
                                val text = res.getOrNull()?.trim().orEmpty()
                                if (text.contains("错误") || text.contains("失败")) {
                                    vm.emit("新建收藏夹失败：$text")
                                } else {
                                    vm.emit("已新建收藏夹「$name」")
                                    reload()
                                    onChanged(true)
                                }
                            }
                            busy = false
                        }
                    },
                ) { Text("创建") }
            },
            dismissButton = { TextButton(onClick = { showCreate = false }) { Text("取消") } },
        )
    }

    // 重命名收藏夹
    renameTarget?.let { target ->
        AlertDialog(
            onDismissRequest = { renameTarget = null },
            title = { Text("重命名收藏夹") },
            text = {
                OutlinedTextField(
                    value = renameName,
                    onValueChange = { renameName = it },
                    label = { Text("新名称") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
            },
            confirmButton = {
                TextButton(
                    enabled = renameName.isNotBlank(),
                    onClick = {
                        val newName = renameName.trim()
                        val isDefault = target.isDefault
                        val folderId = target.id
                        renameTarget = null
                        scope.launch {
                            busy = true
                            val res = runCatchingCancellable {
                                vm.topicRepo.renameFavoriteFolder(folderId, newName, isDefault)
                            }
                            if (res.isFailure) {
                                vm.emit("重命名失败：${res.exceptionOrNull()?.message ?: "未知错误"}")
                            } else {
                                val text = res.getOrNull()?.trim().orEmpty()
                                if (text.contains("错误") || text.contains("失败")) {
                                    vm.emit("重命名失败：$text")
                                } else {
                                    vm.emit("已重命名为「$newName」")
                                    reload()
                                    onChanged(true)
                                }
                            }
                            busy = false
                        }
                    },
                ) { Text("保存") }
            },
            dismissButton = { TextButton(onClick = { renameTarget = null }) { Text("取消") } },
        )
    }

    // 删除收藏夹（二次确认，默认夹禁止删除）
    deleteTarget?.let { target ->
        AlertDialog(
            onDismissRequest = { deleteTarget = null },
            title = { Text("删除收藏夹") },
            text = { Text("确定删除「${target.name}」吗？此操作不可撤销。") },
            confirmButton = {
                TextButton(onClick = {
                    val folderId = target.id
                    deleteTarget = null
                    scope.launch {
                        busy = true
                        val res = runCatchingCancellable { vm.topicRepo.deleteFavoriteFolder(folderId) }
                        if (res.isFailure) {
                            vm.emit("删除失败：${res.exceptionOrNull()?.message ?: "未知错误"}")
                        } else {
                            val text = res.getOrNull()?.trim().orEmpty()
                            if (text.contains("错误") || text.contains("失败")) {
                                vm.emit("删除失败：$text")
                            } else {
                                vm.emit("已删除收藏夹「${target.name}」")
                                reload()
                                onChanged(true)
                            }
                        }
                        busy = false
                    }
                }) { Text("删除", color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = { TextButton(onClick = { deleteTarget = null }) { Text("取消") } },
        )
    }
}
