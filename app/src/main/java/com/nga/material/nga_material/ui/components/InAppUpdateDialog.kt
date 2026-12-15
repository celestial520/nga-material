package com.nga.material.nga_material.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.DownloadMirror

@Composable
fun InAppUpdateDialog(vm: AppViewModel, onDismiss: () -> Unit) {
    val release = vm.latestRelease ?: return
    val context = androidx.compose.ui.platform.LocalContext.current
    var mirrorMenu by remember { mutableStateOf(false) }
    val mirror = DownloadMirror.fromName(vm.settings.downloadMirror)
    val apkSizeText = release.apkSize?.takeIf { it > 0L }?.let { " · 安装包大小 ${formatBytes(it)}" }.orEmpty()

    AlertDialog(
        onDismissRequest = { if (!vm.updateDownloading) onDismiss() },
        title = { Text("发现新版本 ${release.tagName}") },
        text = {
            Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                Text(
                    "当前版本 v${com.nga.material.nga_material.BuildConfig.VERSION_NAME}$apkSizeText",
                    fontSize = 12.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Spacer(Modifier.height(8.dp))
                Text(
                    text = cleanReleaseNotes(release.body).ifBlank { "点击下载并安装最新版本。" },
                    fontSize = 13.sp,
                    modifier = Modifier
                        .heightIn(max = 200.dp)
                        .verticalScroll(rememberScrollState()),
                )
                Spacer(Modifier.height(12.dp))
                Text("更新下载线路", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(4.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Box {
                        OutlinedButton(onClick = { mirrorMenu = true }, enabled = !vm.updateDownloading) {
                            Text(mirror.label)
                        }
                        DropdownMenu(expanded = mirrorMenu, onDismissRequest = { mirrorMenu = false }) {
                            for (m in DownloadMirror.values()) {
                                DropdownMenuItem(
                                    text = { Text(m.label) },
                                    onClick = {
                                        vm.setDownloadMirror(m.name)
                                        mirrorMenu = false
                                    },
                                )
                            }
                        }
                    }
                    val dlUrl = release.apkDownloadUrl?.let { mirror.resolveUrl(it) } ?: release.htmlUrl
                    OutlinedButton(
                        enabled = dlUrl.isNotBlank() && !vm.updateDownloading,
                        onClick = {
                            runCatching {
                                val intent = android.content.Intent(
                                    android.content.Intent.ACTION_VIEW,
                                    android.net.Uri.parse(dlUrl),
                                )
                                context.startActivity(intent)
                            }
                        },
                    ) {
                        Text("浏览器下载")
                    }
                }
                if (vm.updateDownloading) {
                    Spacer(Modifier.height(12.dp))
                    if (vm.updateProgress >= 0f && vm.updateTotalBytes > 0L) {
                        LinearProgressIndicator(
                            progress = { vm.updateProgress.coerceIn(0f, 1f) },
                            modifier = Modifier.fillMaxWidth(),
                        )
                        Text(
                            "下载中 ${(vm.updateProgress * 100).toInt()}%  " +
                                "${formatBytes(vm.updateDownloadedBytes)} / ${formatBytes(vm.updateTotalBytes)}  " +
                                formatSpeed(vm.updateSpeedBytesPerSec),
                            fontSize = 12.sp,
                            modifier = Modifier.padding(top = 4.dp),
                        )
                    } else {
                        LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
                        val sizePart = if (vm.updateDownloadedBytes > 0L) "${formatBytes(vm.updateDownloadedBytes)}  " else ""
                        Text(
                            "下载中… $sizePart${formatSpeed(vm.updateSpeedBytesPerSec)}",
                            fontSize = 12.sp,
                            modifier = Modifier.padding(top = 4.dp),
                        )
                    }
                }
                vm.updateStatus?.let { status ->
                    Spacer(Modifier.height(8.dp))
                    Text(
                        status,
                        fontSize = 12.sp,
                        color = MaterialTheme.colorScheme.primary,
                    )
                }
            }
        },
        confirmButton = {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                when {
                    vm.updateDownloading -> {
                        TextButton(onClick = { vm.cancelUpdateDownload() }) { Text("取消下载") }
                    }
                    vm.downloadedApkFile != null && vm.needsInstallPermission -> {
                        TextButton(onClick = { vm.openInstallPermissionSettings() }) { Text("去授权") }
                        TextButton(onClick = { vm.installDownloadedApk() }) { Text("我已授权，安装") }
                    }
                    vm.downloadedApkFile != null -> {
                        TextButton(onClick = { vm.installDownloadedApk() }) { Text("立即安装") }
                    }
                    else -> {
                        TextButton(
                            onClick = { vm.startUpdateDownload(mirror) },
                            enabled = !release.apkDownloadUrl.isNullOrBlank(),
                        ) {
                            Text(if (vm.updateStatus?.contains("失败") == true) "重试下载" else "下载并安装")
                        }
                    }
                }
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss, enabled = !vm.updateDownloading) { Text("稍后再说") }
        },
    )
}
