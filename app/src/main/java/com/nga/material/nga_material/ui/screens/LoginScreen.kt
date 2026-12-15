package com.nga.material.nga_material.ui.screens

import android.annotation.SuppressLint
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.NgaPresets

@SuppressLint("SetJavaScriptEnabled")
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LoginScreen(vm: AppViewModel, nav: NavController) {
    var showImport by remember { mutableStateOf(false) }
    var webView by remember { mutableStateOf<WebView?>(null) }
    var handled by remember { mutableStateOf(false) }
    var cookieText by remember { mutableStateOf("") }
    var uidText by remember { mutableStateOf("") }
    var cidText by remember { mutableStateOf("") }
    var usernameText by remember { mutableStateOf("") }

    val loginUrl = NgaPresets.baseUrl(vm.settings.baseUrlPreset).trimEnd('/') + "/" + NgaPresets.LOGIN_URL_PATH

    fun finishLogin() {
        handled = true
        vm.emit("登录成功")
        nav.popBackStack()
    }

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    IconButton(onClick = { nav.popBackStack() }) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                    }
                },
                title = { Text("登录 NGA") },
                actions = {
                    TextButton(onClick = { showImport = true }) { Text("手动登录") }
                    IconButton(onClick = { webView?.reload() }) {
                        Icon(Icons.Default.Refresh, contentDescription = "刷新网页")
                    }
                },
            )
        },
    ) { padding ->
        Column(modifier = Modifier.padding(padding).fillMaxSize()) {
            if (vm.accounts.isNotEmpty()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(horizontal = 12.dp, vertical = 6.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    for (acc in vm.accounts) {
                        Surface(
                            shape = androidx.compose.foundation.shape.CircleShape,
                            color = if (acc.isDefault) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainerHighest,
                            modifier = Modifier.clickable {
                                vm.switchAccount(acc.uid)
                            },
                        ) {
                            Text(
                                (if (acc.isDefault) "✓ " else "") + acc.username.ifBlank { "UID ${acc.uid}" },
                                fontSize = 12.sp,
                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                            )
                        }
                    }
                }
            }
            AndroidView(
                modifier = Modifier.weight(1f).fillMaxWidth(),
                factory = { ctx ->
                    val wv = WebView(ctx).apply {
                        settings.javaScriptEnabled = true
                        settings.domStorageEnabled = true
                        settings.databaseEnabled = true
                        CookieManager.getInstance().setAcceptCookie(true)
                        webViewClient = object : WebViewClient() {
                            override fun onPageFinished(view: WebView?, url: String?) {
                                super.onPageFinished(view, url)
                                if (handled) return
                                val currentUrl = url ?: return
                                val cookie = CookieManager.getInstance().getCookie(currentUrl) ?: return
                                if (cookie.contains("ngaPassportUid=") && cookie.contains("ngaPassportCid=")) {
                                    vm.importCookies(cookie)
                                    val hasUid = cookie.contains("ngaPassportUid=")
                                    val hasCid = cookie.contains("ngaPassportCid=")
                                    if (hasUid && hasCid) finishLogin()
                                }
                            }
                        }
                        loadUrl(loginUrl)
                    }
                    webView = wv
                    wv
                },
            )
            Card(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(12.dp),
            ) {
                Text(
                    "在网页中登录 NGA 后会自动提取 Cookie；如遇验证码或跳转异常，可点击右上角「手动登录」粘贴 Cookie 或填写 UID + CID。",
                    fontSize = 11.5.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(12.dp),
                )
            }
        }
    }

    if (showImport) {
        AlertDialog(
            onDismissRequest = { showImport = false },
            title = { Text("手动登录") },
            text = {
                Column(modifier = Modifier.fillMaxWidth()) {
                    OutlinedTextField(
                        value = cookieText,
                        onValueChange = { cookieText = it },
                        label = { Text("整段 Cookies（含 ngaPassportUid / ngaPassportCid）") },
                        minLines = 3,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    Text(
                        "或者手动填写 UID 与 CID：",
                        fontSize = 11.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(top = 10.dp, bottom = 4.dp),
                    )
                    OutlinedTextField(
                        value = uidText,
                        onValueChange = { uidText = it },
                        label = { Text("UID") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    OutlinedTextField(
                        value = cidText,
                        onValueChange = { cidText = it },
                        label = { Text("CID") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth().padding(top = 6.dp),
                    )
                    OutlinedTextField(
                        value = usernameText,
                        onValueChange = { usernameText = it },
                        label = { Text("昵称（可选）") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth().padding(top = 6.dp),
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    if (uidText.isNotBlank() && cidText.isNotBlank()) {
                        vm.saveLogin(uidText.trim(), cidText.trim(), usernameText.trim())
                        showImport = false
                        finishLogin()
                    } else if (cookieText.isNotBlank()) {
                        vm.importCookies(cookieText)
                        showImport = false
                        finishLogin()
                    } else {
                        vm.emit("请粘贴 Cookies 或填写 UID + CID")
                    }
                }) { Text("登录") }
            },
            dismissButton = {
                TextButton(onClick = { showImport = false }) { Text("取消") }
            },
        )
    }
}
