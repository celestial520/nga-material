package com.nga.material.nga_material.ui.screens

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.filled.BugReport
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.material.icons.filled.Email
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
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
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.ui.components.UserAvatar

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MineScreen(vm: AppViewModel, nav: NavController) {
    var showAccountDialog by remember { mutableStateOf(false) }
    var cookieInput by remember { mutableStateOf("") }

    Scaffold(
        topBar = {
            TopAppBar(title = { Text("我的", fontWeight = FontWeight.Bold) })
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .padding(padding)
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            val acc = vm.defaultAccount
            Card(
                modifier = Modifier.fillMaxWidth(),
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow),
            ) {
                Column(modifier = Modifier.padding(14.dp)) {
                    if (acc == null) {
                        Text("未登录", fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
                        Text(
                            "登录后可同步收藏、发帖回复与接收通知",
                            fontSize = 12.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(top = 4.dp, bottom = 10.dp),
                        )
                        Button(onClick = { nav.navigate(Routes.LOGIN) }) { Text("登录 NGA") }
                    } else {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Box(
                                modifier = Modifier.clickable {
                                    val av = acc.avatarUrl ?: "https://img4.nga.cn/ngabbs/nga_classic/avatar/${acc.uid}"
                                    nav.openPhoto(av)
                                },
                            ) {
                                UserAvatar(uid = acc.uid, name = acc.username, avatarUrl = acc.avatarUrl, size = 48, cornerRadius = 10)
                            }
                            Spacer(Modifier.width(12.dp))
                            Column(modifier = Modifier.weight(1f)) {
                                Text(acc.username.ifBlank { "UID ${acc.uid}" }, fontWeight = FontWeight.Bold, fontSize = 16.sp)
                                Text("UID ${acc.uid}", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                        }
                        Spacer(Modifier.height(10.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedButton(onClick = { nav.openProfile(acc.uid, acc.username) }) { Text("个人主页") }
                            OutlinedButton(onClick = { showAccountDialog = true }) { Text("账号管理") }
                        }
                    }
                }
            }

            val checkedInToday = acc != null &&
                vm.settings.lastCheckInByUid[acc.uid] == java.time.LocalDate.now().toString()
            Card(modifier = Modifier.fillMaxWidth()) {
                Column {
                    MineEntry(
                        Icons.Default.DateRange,
                        if (checkedInToday) "每日签到（今日已签 ✓）" else "每日签到",
                        if (checkedInToday) "已完成今日 NGA 签到，点击可再次确认" else "领取每日 NGA 签到奖励",
                    ) { vm.checkInNow() }
                    MineEntry(Icons.Default.Favorite, "收藏与历史", "收藏帖子、收藏夹、浏览历史与离线整帖") {
                        nav.navigate(Routes.FAVOURITES)
                    }
                    MineEntry(Icons.Default.Notifications, "通知与私信", "回复提醒、@ 提醒与私信会话") {
                        nav.navigate(Routes.MESSAGES)
                    }
                }
            }
            Card(modifier = Modifier.fillMaxWidth()) {
                Column {
                    MineEntry(Icons.Default.AccountCircle, "个人主页", "查看我的主题、回复与签名") {
                        if (acc != null) nav.openProfile(acc.uid, acc.username) else nav.navigate(Routes.LOGIN)
                    }
                    MineEntry(Icons.Default.Person, "关注与用户备注", "查看/取消关注、编辑或删除用户备注") {
                        nav.navigate(Routes.FOLLOWED_NOTES)
                    }
                    MineEntry(Icons.Default.Close, "黑名单管理", "屏蔽用户、关键词与定时屏蔽主题") {
                        nav.navigate(Routes.BLOCKLIST)
                    }
                    MineEntry(Icons.Default.Settings, "设置", "主题配色、桌面图标、字号、网络与阅读方式") {
                        nav.navigate(Routes.SETTINGS)
                    }
                    MineEntry(Icons.Default.Email, "备份与恢复", "导出配置 JSON 或从备份一键恢复") {
                        nav.navigate(Routes.BACKUP)
                    }
                    MineEntry(Icons.Default.Info, "关于与检查更新", "版本信息、更新线路与应用内更新") {
                        nav.navigate(Routes.ABOUT)
                    }
                    MineEntry(Icons.Default.BugReport, "诊断日志", "查看与复制网络或解析异常日志") {
                        nav.navigate(Routes.LOGS)
                    }
                }
            }
            Text(
                "NGA Material v${com.nga.material.nga_material.BuildConfig.VERSION_NAME} · Kotlin + Jetpack Compose",
                fontSize = 11.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(4.dp),
            )
        }
    }

    if (showAccountDialog) {
        AlertDialog(
            onDismissRequest = { showAccountDialog = false },
            title = { Text("账号管理") },
            text = {
                Column(modifier = Modifier.fillMaxWidth()) {
                    if (vm.accounts.isEmpty()) {
                        Text("暂无已登录账号")
                    } else {
                        for (account in vm.accounts) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable {
                                        vm.switchAccount(account.uid)
                                        showAccountDialog = false
                                    }
                                    .padding(vertical = 8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        account.username.ifBlank { "UID ${account.uid}" } +
                                            if (account.isDefault) "（当前）" else "",
                                        fontSize = 14.sp,
                                        fontWeight = if (account.isDefault) FontWeight.Bold else FontWeight.Normal,
                                    )
                                    Text("UID ${account.uid}", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                                TextButton(onClick = {
                                    vm.deleteAccount(account.uid)
                                    if (vm.accounts.isEmpty()) showAccountDialog = false
                                }) { Text("删除", color = MaterialTheme.colorScheme.error) }
                            }
                        }
                    }
                    Spacer(Modifier.height(8.dp))
                    OutlinedTextField(
                        value = cookieInput,
                        onValueChange = { cookieInput = it },
                        label = { Text("粘贴 NGA Cookie 导入") },
                        modifier = Modifier.fillMaxWidth(),
                        maxLines = 2,
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = {
                            if (cookieInput.isBlank()) {
                                vm.emit("请先粘贴 Cookie")
                            } else {
                                vm.importCookies(cookieInput)
                                cookieInput = ""
                                showAccountDialog = false
                            }
                        }) { Text("Cookie 导入") }
                        OutlinedButton(onClick = {
                            showAccountDialog = false
                            nav.navigate(Routes.LOGIN)
                        }) { Text("添加账号") }
                        OutlinedButton(onClick = {
                            vm.logoutAll()
                            showAccountDialog = false
                        }) { Text("退出全部") }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { showAccountDialog = false }) { Text("关闭") } },
        )
    }
}

@Composable
private fun MineEntry(
    icon: ImageVector,
    title: String,
    subtitle: String,
    onClick: () -> Unit,
) {
    ListItem(
        leadingContent = { Icon(icon, contentDescription = null, tint = MaterialTheme.colorScheme.primary) },
        headlineContent = { Text(title) },
        supportingContent = { Text(subtitle, fontSize = 11.5.sp) },
        modifier = Modifier.clickable(onClick = onClick),
    )
}
