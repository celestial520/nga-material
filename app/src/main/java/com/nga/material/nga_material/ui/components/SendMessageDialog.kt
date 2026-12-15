package com.nga.material.nga_material.ui.components

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.nga.material.nga_material.AppViewModel
import kotlinx.coroutines.launch

@Composable
fun SendMessageDialog(
    vm: AppViewModel,
    initialRecipient: String = "",
    initialSubject: String = "",
    mid: Int? = null,
    onDismiss: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var recipient by remember { mutableStateOf(initialRecipient) }
    var subject by remember { mutableStateOf(initialSubject) }
    var content by remember { mutableStateOf("") }
    var sending by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

    AlertDialog(
        onDismissRequest = { if (!sending) onDismiss() },
        title = { Text(if (mid == null) "发送私信" else "回复私信") },
        text = {
            Column(modifier = Modifier.fillMaxWidth()) {
                if (mid == null) {
                    OutlinedTextField(
                        value = recipient,
                        onValueChange = { recipient = it },
                        label = { Text("收件人 UID（多个用逗号分隔）") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    OutlinedTextField(
                        value = subject,
                        onValueChange = { subject = it },
                        label = { Text("标题") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                    )
                }
                OutlinedTextField(
                    value = content,
                    onValueChange = { content = it },
                    label = { Text(if (mid == null) "正文" else "回复内容") },
                    minLines = 4,
                    modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                )
                error?.let {
                    Text(it, modifier = Modifier.padding(top = 6.dp), color = androidx.compose.material3.MaterialTheme.colorScheme.error)
                }
            }
        },
        confirmButton = {
            TextButton(
                enabled = !sending && content.isNotBlank() && (mid != null || recipient.isNotBlank()),
                onClick = {
                    if (vm.defaultAccount == null) {
                        error = "请先登录账号"
                        return@TextButton
                    }
                    scope.launch {
                        sending = true
                        error = null
                        runCatching {
                            vm.messageRepo.sendMessage(
                                recipients = recipient.split(",").map { it.trim() }.filter { it.isNotEmpty() },
                                subject = subject,
                                content = content,
                                mid = mid,
                            )
                        }.onSuccess { msg ->
                            vm.emit(msg?.takeIf { it.isNotBlank() } ?: "私信已发送")
                            sending = false
                            onDismiss()
                        }.onFailure {
                            error = "发送失败：${it.message}"
                            sending = false
                        }
                    }
                },
            ) { Text(if (sending) "发送中…" else "发送") }
        },
        dismissButton = { TextButton(onClick = onDismiss, enabled = !sending) { Text("取消") } },
    )
}
