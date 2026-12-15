package com.nga.material.nga_material.ui.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.BuildConfig
import com.nga.material.nga_material.core.DownloadMirror
import com.nga.material.nga_material.ui.components.InAppUpdateDialog

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AboutScreen(vm: AppViewModel, nav: NavController) {
    var mirrorMenu by remember { mutableStateOf(false) }
    val mirror = DownloadMirror.fromName(vm.settings.downloadMirror)

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    IconButton(onClick = { nav.popBackStack() }) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                    }
                },
                title = { Text("关于与检查更新") },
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
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Spacer(Modifier.padding(top = 12.dp))
            Text("NGA Material", fontSize = 24.sp, fontWeight = FontWeight.Bold)
            Text(
                "版本 v${BuildConfig.VERSION_NAME}（${BuildConfig.VERSION_CODE}）",
                fontSize = 13.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Text(
                "Kotlin + Jetpack Compose + Material 3 原生 Android 客户端\n动画体系沿用 Bartuzen/qBitController 方案",
                fontSize = 12.sp,
                textAlign = TextAlign.Center,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )

            Card(modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.padding(12.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text("启动自动检查更新", fontSize = 14.sp)
                            Text("冷启动发现新版本时直接弹出应用内更新对话框", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        Switch(
                            checked = vm.settings.autoCheckUpdate,
                            onCheckedChange = { vm.setAutoCheckUpdate(it) },
                        )
                    }
                    Spacer(Modifier.padding(top = 6.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text("更新下载线路", fontSize = 14.sp)
                            Text(mirror.label, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        Box {
                            OutlinedButton(onClick = { mirrorMenu = true }) { Text("切换线路") }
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
                    }
                }
            }

            Button(
                onClick = { vm.checkUpdate(manual = true) },
                enabled = !vm.checkingUpdate,
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(if (vm.checkingUpdate) "正在检查更新…" else "检查更新")
            }

            if (vm.latestRelease != null) {
                val release = vm.latestRelease!!
                Card(modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.padding(12.dp)) {
                        Text(
                            "最新版本：${release.tagName}",
                            fontWeight = FontWeight.SemiBold,
                        )
                        val sizeLabel = release.apkSize?.takeIf { it > 0L }?.let {
                            " · 安装包大小 ${com.nga.material.nga_material.ui.components.formatBytes(it)}"
                        }.orEmpty()
                        Text(
                            "当前版本：v${BuildConfig.VERSION_NAME}$sizeLabel",
                            fontSize = 12.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        if (release.body.isNotBlank()) {
                            Text(
                                release.body,
                                fontSize = 12.sp,
                                modifier = Modifier.padding(top = 8.dp),
                            )
                        }
                        Spacer(Modifier.width(8.dp))
                        Button(
                            onClick = { vm.showUpdateDialog = true },
                            modifier = Modifier.padding(top = 8.dp),
                        ) { Text("查看更新详情 / 下载") }
                    }
                }
            }
        }
    }

    if (vm.showUpdateDialog) {
        InAppUpdateDialog(vm, onDismiss = { vm.showUpdateDialog = false })
    }
}
