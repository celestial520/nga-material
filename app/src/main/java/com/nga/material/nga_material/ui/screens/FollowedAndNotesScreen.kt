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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.ui.components.EmptyView
import com.nga.material.nga_material.ui.components.UserAvatar

/** 关注与用户备注独立管理页（1:1 对齐 v1.1.22 followed_and_notes_page）。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FollowedAndNotesScreen(vm: AppViewModel, nav: NavController) {
    var tab by remember { mutableStateOf(0) }
    var showAddFollow by remember { mutableStateOf(false) }
    var editNotePair by remember { mutableStateOf<Pair<String, String>?>(null) }

    val followedList = vm.settings.followedUsers.entries.toList()
    val notesList = vm.settings.userNotes.entries.toList()

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    IconButton(onClick = { nav.popBackStack() }) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                    }
                },
                title = { Text("关注与用户备注") },
            )
        },
        floatingActionButton = {
            FloatingActionButton(
                onClick = {
                    if (tab == 0) showAddFollow = true else editNotePair = "" to ""
                },
            ) {
                Icon(Icons.Default.Add, contentDescription = "添加")
            }
        },
    ) { padding ->
        Column(modifier = Modifier.padding(padding).fillMaxSize()) {
            TabRow(selectedTabIndex = tab) {
                Tab(selected = tab == 0, onClick = { tab = 0 }, text = { Text("已关注 (${followedList.size})") })
                Tab(selected = tab == 1, onClick = { tab = 1 }, text = { Text("用户备注 (${notesList.size})") })
            }
            if (tab == 0) {
                if (followedList.isEmpty()) {
                    EmptyView("暂无关注用户，可在楼层头像菜单中关注或点击右下角添加")
                } else {
                    LazyColumn(
                        contentPadding = PaddingValues(12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.fillMaxSize(),
                    ) {
                        items(followedList.size, key = { followedList[it].key }) { idx ->
                            val (uid, name) = followedList[idx]
                            val note = vm.settings.userNotes[uid]
                            Card(modifier = Modifier.fillMaxWidth().clickable { nav.openProfile(uid, name) }) {
                                ListItem(
                                    leadingContent = { UserAvatar(uid = uid, name = name, avatarUrl = null, size = 36, cornerRadius = 8) },
                                    headlineContent = { Text(name.ifBlank { "UID $uid" }) },
                                    supportingContent = {
                                        Text("UID $uid" + (note?.takeIf { it.isNotBlank() }?.let { " · 备注：$it" } ?: ""))
                                    },
                                    trailingContent = {
                                        IconButton(onClick = { vm.setFollowedUser(uid, name, false); vm.emit("已取消关注") }) {
                                            Icon(Icons.Default.Delete, contentDescription = "取消关注")
                                        }
                                    },
                                )
                            }
                        }
                    }
                }
            } else {
                if (notesList.isEmpty()) {
                    EmptyView("暂无用户备注，点击右下角 + 添加")
                } else {
                    LazyColumn(
                        contentPadding = PaddingValues(12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.fillMaxSize(),
                    ) {
                        items(notesList.size, key = { notesList[it].key }) { idx ->
                            val (uid, note) = notesList[idx]
                            Card(modifier = Modifier.fillMaxWidth().clickable { nav.openProfile(uid) }) {
                                ListItem(
                                    leadingContent = { UserAvatar(uid = uid, name = note, avatarUrl = null, size = 36, cornerRadius = 8) },
                                    headlineContent = { Text(note) },
                                    supportingContent = { Text("UID $uid") },
                                    trailingContent = {
                                        Row(verticalAlignment = Alignment.CenterVertically) {
                                            IconButton(onClick = { editNotePair = uid to note }) {
                                                Icon(Icons.Default.Edit, contentDescription = "编辑备注")
                                            }
                                            IconButton(onClick = { vm.setUserNote(uid, ""); vm.emit("已删除备注") }) {
                                                Icon(Icons.Default.Delete, contentDescription = "删除备注")
                                            }
                                        }
                                    },
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    if (showAddFollow) {
        var uidInput by remember { mutableStateOf("") }
        var nameInput by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { showAddFollow = false },
            title = { Text("关注用户") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        value = uidInput,
                        onValueChange = { uidInput = it.filter { ch -> ch.isDigit() } },
                        label = { Text("用户 UID") },
                        singleLine = true,
                    )
                    OutlinedTextField(
                        value = nameInput,
                        onValueChange = { nameInput = it },
                        label = { Text("昵称（可选）") },
                        singleLine = true,
                    )
                }
            },
            confirmButton = {
                TextButton(
                    enabled = uidInput.isNotBlank(),
                    onClick = {
                        vm.setFollowedUser(uidInput.trim(), nameInput.trim().ifBlank { "UID $uidInput" }, true)
                        vm.emit("已添加关注")
                        showAddFollow = false
                    },
                ) { Text("确定") }
            },
            dismissButton = { TextButton(onClick = { showAddFollow = false }) { Text("取消") } },
        )
    }

    editNotePair?.let { (initialUid, initialNote) ->
        var uidInput by remember(initialUid) { mutableStateOf(initialUid) }
        var noteInput by remember(initialNote) { mutableStateOf(initialNote) }
        val editingExisting = initialUid.isNotEmpty()
        AlertDialog(
            onDismissRequest = { editNotePair = null },
            title = { Text(if (editingExisting) "编辑用户备注" else "添加用户备注") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        value = uidInput,
                        onValueChange = { uidInput = it.filter { ch -> ch.isDigit() } },
                        label = { Text("用户 UID") },
                        enabled = !editingExisting,
                        singleLine = true,
                    )
                    OutlinedTextField(
                        value = noteInput,
                        onValueChange = { noteInput = it },
                        label = { Text("备注名（留空删除）") },
                        singleLine = true,
                    )
                }
            },
            confirmButton = {
                TextButton(
                    enabled = uidInput.isNotBlank(),
                    onClick = {
                        vm.setUserNote(uidInput.trim(), noteInput.trim())
                        vm.emit("已保存备注")
                        editNotePair = null
                    },
                ) { Text("保存") }
            },
            dismissButton = { TextButton(onClick = { editNotePair = null }) { Text("取消") } },
        )
    }
}
