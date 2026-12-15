package com.nga.material.nga_material.ui.screens

import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.AppIconManager
import com.nga.material.nga_material.core.NgaPresets
import com.nga.material.nga_material.ui.theme.AppColorPreset
import kotlin.math.roundToInt

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(vm: AppViewModel, nav: NavController) {
    val s = vm.settings
    var blockUserInput by remember { mutableStateOf("") }
    var blockWordInput by remember { mutableStateOf("") }
    var showAddFollow by remember { mutableStateOf(false) }
    var followUid by remember { mutableStateOf("") }
    var followName by remember { mutableStateOf("") }
    var showAddNote by remember { mutableStateOf(false) }
    var noteUid by remember { mutableStateOf("") }
    var noteValue by remember { mutableStateOf("") }

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    IconButton(onClick = { nav.popBackStack() }) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                    }
                },
                title = { Text("设置") },
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .padding(padding)
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            SettingSection("外观与主题") {
                Text("深浅色模式", fontSize = 13.sp, fontWeight = FontWeight.Medium)
                ChoiceRow(
                    options = listOf("跟随系统", "浅色", "深色"),
                    selected = s.themeMode,
                    onSelect = { vm.setThemeMode(it) },
                )
                Text("配色预设", fontSize = 13.sp, fontWeight = FontWeight.Medium, modifier = Modifier.padding(top = 8.dp))
                ChoiceRow(
                    options = AppColorPreset.values().map { it.label },
                    selected = s.colorPreset,
                    onSelect = { vm.setColorPreset(it) },
                )
            }

            SettingSection("桌面图标") {
                for (style in AppIconManager.styles) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { vm.setAppIcon(style.id) }
                            .padding(vertical = 2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        RadioButton(
                            selected = s.appIconStyle == style.id,
                            onClick = { vm.setAppIcon(style.id) },
                        )
                        Column(modifier = Modifier.weight(1f)) {
                            Text(style.title, fontSize = 13.sp)
                            Text(style.subtitle, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }

            SettingSection("字体与行高") {
                SliderSetting(
                    title = "正文字号",
                    valueText = String.format("%.2f×", s.fontScale),
                    value = s.fontScale.toFloat(),
                    range = 0.85f..1.45f,
                    onChange = { vm.setFontScale(it.toDouble()) },
                )
                SliderSetting(
                    title = "列表字号",
                    valueText = String.format("%.2f×", s.listFontScale),
                    value = s.listFontScale.toFloat(),
                    range = 0.85f..1.45f,
                    onChange = { vm.setListFontScale(it.toDouble()) },
                )
                SliderSetting(
                    title = "正文行高",
                    valueText = String.format("%.2f×", s.lineHeight),
                    value = s.lineHeight.toFloat(),
                    range = 1.2f..1.9f,
                    onChange = { vm.setLineHeight(it.toDouble()) },
                )
            }

            SettingSection("阅读与自动化") {
                Text("默认帖子阅读样式", fontSize = 13.sp, fontWeight = FontWeight.Medium)
                ChoiceRow(
                    options = listOf("常规列表", "递进树"),
                    selected = if (s.threadReadMode == "tree") 1 else 0,
                    onSelect = { vm.setThreadReadMode(if (it == 1) "tree" else "list") },
                )
                Text("发帖默认样式", fontSize = 13.sp, fontWeight = FontWeight.Medium, modifier = Modifier.padding(top = 8.dp))
                ChoiceRow(
                    options = listOf("常规列表", "递进树"),
                    selected = if (s.defaultReadStyle == "tree") 1 else 0,
                    onSelect = { vm.setDefaultReadStyle(if (it == 1) "tree" else "list") },
                )
                SwitchRow(
                    title = "自动签到",
                    subtitle = "启动时若今日未签到则自动签到",
                    checked = s.autoCheckIn,
                    onCheckedChange = { vm.setAutoCheckIn(it) },
                )
                SwitchRow(
                    title = "启动自动检查更新",
                    subtitle = "冷启动检查 GitHub 最新 Release，有新版直接弹出更新对话框",
                    checked = s.autoCheckUpdate,
                    onCheckedChange = { vm.setAutoCheckUpdate(it) },
                )
            }

            SettingSection("网络与域名") {
                Text("NGA 域名预设", fontSize = 13.sp, fontWeight = FontWeight.Medium)
                ChoiceRow(
                    options = NgaPresets.baseUrls.map { it.name },
                    selected = NgaPresets.baseUrls.indexOfFirst { it.key == s.baseUrlPreset }.coerceAtLeast(0),
                    onSelect = { vm.setBaseUrlPreset(NgaPresets.baseUrls[it].key) },
                )
                Text("User-Agent 预设", fontSize = 13.sp, fontWeight = FontWeight.Medium, modifier = Modifier.padding(top = 8.dp))
                ChoiceRow(
                    options = NgaPresets.userAgents.map { it.name },
                    selected = NgaPresets.userAgents.indexOfFirst { it.key == s.userAgentPreset }.coerceAtLeast(0),
                    onSelect = { vm.setUserAgentPreset(NgaPresets.userAgents[it].key) },
                )
            }

            SettingSection("黑名单管理") {
                Text("屏蔽用户 UID", fontSize = 13.sp, fontWeight = FontWeight.Medium)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    OutlinedTextField(
                        value = blockUserInput,
                        onValueChange = { blockUserInput = it },
                        label = { Text("输入 UID") },
                        singleLine = true,
                        modifier = Modifier.weight(1f),
                    )
                    Spacer(Modifier.width(8.dp))
                    Button(onClick = {
                        vm.addBlockUser(blockUserInput)
                        blockUserInput = ""
                    }) { Text("添加") }
                }
                for (uid in s.blockUsers) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("UID $uid", fontSize = 12.5.sp, modifier = Modifier.weight(1f))
                        TextButton(onClick = { vm.removeBlockUser(uid) }) { Text("移除") }
                    }
                }
                Text("关键词屏蔽", fontSize = 13.sp, fontWeight = FontWeight.Medium, modifier = Modifier.padding(top = 6.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    OutlinedTextField(
                        value = blockWordInput,
                        onValueChange = { blockWordInput = it },
                        label = { Text("输入标题关键词") },
                        singleLine = true,
                        modifier = Modifier.weight(1f),
                    )
                    Spacer(Modifier.width(8.dp))
                    Button(onClick = {
                        vm.addBlockWord(blockWordInput)
                        blockWordInput = ""
                    }) { Text("添加") }
                }
                for (word in s.blockWords) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(word, fontSize = 12.5.sp, modifier = Modifier.weight(1f))
                        TextButton(onClick = { vm.removeBlockWord(word) }) { Text("移除") }
                    }
                }
                Text("定时屏蔽主题（${s.blockedTopics.size}）", fontSize = 13.sp, fontWeight = FontWeight.Medium, modifier = Modifier.padding(top = 6.dp))
                for (rule in s.blockedTopics) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            "${rule.subject.ifBlank { "TID ${rule.tid}" }}（${if (rule.mode == "hide") "隐藏" else "折叠"}）",
                            fontSize = 12.sp,
                            modifier = Modifier.weight(1f),
                        )
                        TextButton(onClick = { vm.removeBlockedTopic(rule.tid) }) { Text("移除") }
                    }
                }
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.padding(top = 8.dp),
                ) {
                    OutlinedButton(onClick = { vm.pullBlockListFromCloud() }) { Text("从云端拉取") }
                    OutlinedButton(onClick = { vm.pushBlockListToCloud() }) { Text("同步到云端") }
                }
            }

            SettingSection("关注与备注管理") {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = { showAddFollow = true }) { Text("添加关注") }
                    OutlinedButton(onClick = { showAddNote = true }) { Text("添加备注") }
                }
                Text("已关注（${s.followedUsers.size}）", fontSize = 13.sp, fontWeight = FontWeight.Medium, modifier = Modifier.padding(top = 6.dp))
                if (s.followedUsers.isEmpty()) {
                    Text("暂无关注", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                for ((uid, name) in s.followedUsers) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("$name（UID $uid）", fontSize = 12.5.sp, modifier = Modifier.weight(1f))
                        TextButton(onClick = { vm.setFollowedUser(uid, name, false) }) { Text("取消关注") }
                    }
                }
                Text("用户备注（${s.userNotes.size}）", fontSize = 13.sp, fontWeight = FontWeight.Medium, modifier = Modifier.padding(top = 6.dp))
                if (s.userNotes.isEmpty()) {
                    Text("暂无备注", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                for ((uid, note) in s.userNotes) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("UID $uid：$note", fontSize = 12.5.sp, modifier = Modifier.weight(1f))
                        TextButton(onClick = { vm.setUserNote(uid, "") }) { Text("删除") }
                    }
                }
            }
        }
    }

    if (showAddFollow) {
        AlertDialog(
            onDismissRequest = { showAddFollow = false },
            title = { Text("添加关注用户") },
            text = {
                Column {
                    OutlinedTextField(value = followUid, onValueChange = { followUid = it }, label = { Text("UID") }, singleLine = true)
                    OutlinedTextField(
                        value = followName,
                        onValueChange = { followName = it },
                        label = { Text("昵称") },
                        singleLine = true,
                        modifier = Modifier.padding(top = 6.dp),
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    if (followUid.isNotBlank()) {
                        vm.setFollowedUser(followUid.trim(), followName.trim().ifBlank { "UID ${followUid.trim()}" }, true)
                        followUid = ""
                        followName = ""
                        showAddFollow = false
                    }
                }) { Text("添加") }
            },
            dismissButton = { TextButton(onClick = { showAddFollow = false }) { Text("取消") } },
        )
    }

    if (showAddNote) {
        AlertDialog(
            onDismissRequest = { showAddNote = false },
            title = { Text("添加用户备注") },
            text = {
                Column {
                    OutlinedTextField(value = noteUid, onValueChange = { noteUid = it }, label = { Text("UID") }, singleLine = true)
                    OutlinedTextField(
                        value = noteValue,
                        onValueChange = { noteValue = it },
                        label = { Text("备注内容") },
                        singleLine = true,
                        modifier = Modifier.padding(top = 6.dp),
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    if (noteUid.isNotBlank() && noteValue.isNotBlank()) {
                        vm.setUserNote(noteUid.trim(), noteValue.trim())
                        noteUid = ""
                        noteValue = ""
                        showAddNote = false
                    }
                }) { Text("保存") }
            },
            dismissButton = { TextButton(onClick = { showAddNote = false }) { Text("取消") } },
        )
    }
}

@Composable
private fun SettingSection(title: String, content: @Composable () -> Unit) {
    Card(modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.padding(12.dp)) {
            Text(
                title,
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold,
                color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.padding(bottom = 8.dp),
            )
            content()
        }
    }
}

@Composable
private fun ChoiceRow(options: List<String>, selected: Int, onSelect: (Int) -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState())
            .padding(vertical = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        for ((index, label) in options.withIndex()) {
            val active = index == selected
            Surface(
                shape = CircleShape,
                color = if (active) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainerHighest,
                modifier = Modifier
                    .clip(CircleShape)
                    .clickable { onSelect(index) },
            ) {
                Text(
                    text = label,
                    fontSize = 12.5.sp,
                    color = if (active) MaterialTheme.colorScheme.onPrimaryContainer else MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
                )
            }
        }
    }
}

@Composable
private fun SwitchRow(
    title: String,
    subtitle: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(title, fontSize = 13.sp)
            Text(subtitle, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Switch(checked = checked, onCheckedChange = onCheckedChange)
    }
}

@Composable
private fun SliderSetting(
    title: String,
    valueText: String,
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    onChange: (Float) -> Unit,
) {
    Column(modifier = Modifier.padding(vertical = 2.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, fontSize = 13.sp, modifier = Modifier.weight(1f))
            Text(valueText, fontSize = 12.sp, color = MaterialTheme.colorScheme.primary)
        }
        Slider(
            value = value.coerceIn(range.start, range.endInclusive),
            onValueChange = { v ->
                val rounded = (v * 100).roundToInt() / 100f
                onChange(rounded)
            },
            valueRange = range,
            modifier = Modifier.fillMaxWidth(),
        )
    }
}
