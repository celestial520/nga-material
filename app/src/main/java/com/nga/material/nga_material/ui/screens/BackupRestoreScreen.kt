package com.nga.material.nga_material.ui.screens

import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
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
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.core.NativeShareHelper
import com.nga.material.nga_material.core.backup.BackupFormatException
import com.nga.material.nga_material.core.backup.BackupPayload
import com.nga.material.nga_material.core.backup.BackupService
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BackupRestoreScreen(vm: AppViewModel, nav: NavController) {
    val context = LocalContext.current
    var inputText by remember { mutableStateOf("") }
    var errorText by remember { mutableStateOf<String?>(null) }
    var pendingPayload by remember { mutableStateOf<BackupPayload?>(null) }

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    IconButton(onClick = { nav.popBackStack() }) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                    }
                },
                title = { Text("备份与恢复") },
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .padding(padding)
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Card(modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("当前数据概览", fontWeight = FontWeight.SemiBold)
                    Text("已登录账号：${vm.accounts.size} 个", fontSize = 13.sp)
                    Text("收藏版块：${vm.favouriteForums.size} 个", fontSize = 13.sp)
                    Text("浏览历史：${vm.history.size} 条", fontSize = 13.sp)
                    Text("离线帖子：${vm.savedTopics.size} 篇", fontSize = 13.sp)
                    Text(
                        "设置项：主题 ${vm.settings.themeMode} · 字号 ${"%.2f".format(vm.settings.fontScale)} · " +
                            "正文字号 ${"%.2f".format(vm.settings.listFontScale)} · 行高 ${"%.2f".format(vm.settings.lineHeight)}",
                        fontSize = 13.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Text(
                        "备份仅包含偏好设置与收藏版块，不包含 Cookie、CID、账号等敏感信息。",
                        fontSize = 11.5.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }

            Card(modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("导出备份", fontWeight = FontWeight.SemiBold)
                    Text(
                        "生成 nga_material v${BackupService.CURRENT_VERSION} 格式的 JSON 备份。",
                        fontSize = 12.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(
                            onClick = {
                                val json = vm.exportBackupJson()
                                NativeShareHelper.copyText(context, "NGA Material 备份", json)
                                vm.emit("备份 JSON 已复制到剪贴板")
                            },
                        ) { Text("复制 JSON") }
                        OutlinedButton(
                            onClick = {
                                val json = vm.exportBackupJson()
                                val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.getDefault()).format(Date())
                                val file = vm.storage.writeExportFile("nga_material_backup_$stamp.json", json)
                                if (file != null) {
                                    NativeShareHelper.shareFile(context, file, "application/json", "分享备份文件")
                                } else {
                                    vm.emit("导出文件失败")
                                }
                            },
                        ) { Text("分享 JSON 文件") }
                    }
                }
            }

            Card(modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("从备份恢复", fontWeight = FontWeight.SemiBold)
                    Text(
                        "粘贴此前导出的 JSON 备份内容，校验通过后确认恢复。",
                        fontSize = 12.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    OutlinedTextField(
                        value = inputText,
                        onValueChange = {
                            inputText = it
                            errorText = null
                        },
                        label = { Text("备份 JSON") },
                        minLines = 5,
                        maxLines = 10,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    if (errorText != null) {
                        Text(
                            errorText ?: "",
                            color = MaterialTheme.colorScheme.error,
                            fontSize = 12.sp,
                        )
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(
                            onClick = {
                                if (inputText.isBlank()) {
                                    errorText = "请先粘贴备份 JSON"
                                    return@Button
                                }
                                try {
                                    val payload = BackupService.decodeBackup(inputText)
                                    pendingPayload = payload
                                    errorText = null
                                } catch (e: BackupFormatException) {
                                    errorText = e.message ?: "备份格式不正确"
                                } catch (e: Exception) {
                                    errorText = "解析失败：${e.message ?: "未知错误"}"
                                }
                            },
                        ) { Text("校验备份") }
                        OutlinedButton(
                            onClick = {
                                val pasted = readClipboardText(context)
                                if (pasted.isNullOrBlank()) {
                                    vm.emit("剪贴板为空")
                                } else {
                                    inputText = pasted
                                    errorText = null
                                }
                            },
                        ) { Text("从剪贴板粘贴") }
                    }
                }
            }

            Spacer(Modifier.height(12.dp))
        }
    }

    pendingPayload?.let { payload ->
        AlertDialog(
            onDismissRequest = { pendingPayload = null },
            title = { Text("确认恢复备份") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text("备份版本：v${payload.version}")
                    Text("导出时间：${payload.exportedAt.ifBlank { "未知" }}")
                    Text("设置项：${payload.settings.size} 项")
                    Text("收藏版块：${payload.favouriteForums.size} 个")
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "恢复后将覆盖当前的偏好设置与收藏版块。",
                        fontSize = 12.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    val target = pendingPayload
                    pendingPayload = null
                    if (target != null) {
                        runCatchingCancellable { vm.applyBackup(target) }
                            .onFailure { vm.emit("恢复失败：${it.message}") }
                        inputText = ""
                        errorText = null
                    }
                }) { Text("确认恢复") }
            },
            dismissButton = {
                TextButton(onClick = { pendingPayload = null }) { Text("取消") }
            },
        )
    }
}

private fun readClipboardText(context: Context): String? {
    return runCatchingCancellable {
        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
        val clip = cm.primaryClip ?: return null
        if (clip.itemCount == 0) return null
        clip.getItemAt(0).coerceToText(context).toString()
    }.getOrNull()
}
