package com.nga.material.nga_material.ui.screens

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import coil.compose.AsyncImage
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.EditingPostDraft
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.core.nga.BbCodeEditorUtils
import com.nga.material.nga_material.core.nga.EmoticonRepository
import com.nga.material.nga_material.core.nga.TextEditValue
import com.nga.material.nga_material.ui.components.BbBlocksView
import com.nga.material.nga_material.ui.components.normalizeImageUrl
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PublishScreen(
    vm: AppViewModel,
    nav: NavController,
    fid: Int,
    tid: Int,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    // 编辑模式：仅当草稿存在且 tid 匹配时进入，避免误用上一次残留草稿。
    val editDraft: EditingPostDraft? = vm.editingPost?.takeIf { it.tid == tid }
    val isEditing = editDraft != null
    val isMainEdit = editDraft?.pid == 0
    val isReply = tid > 0
    // 标题框：新发帖、或编辑主楼时显示；编辑回复时不显示。
    val showSubjectField = !isReply || isMainEdit
    var subject by remember { mutableStateOf(editDraft?.subject.orEmpty()) }
    // 引用回复：以可关闭横幅展示摘要，正文输入框保持空白，提交时再拼接规范 quote 前缀。
    var quoteRef by remember {
        mutableStateOf(if (!isEditing && vm.pendingQuote.isNotBlank()) vm.pendingQuote else "")
    }
    var contentValue by remember {
        val initial = if (editDraft != null) editDraft.content else ""
        mutableStateOf(TextFieldValue(initial, TextRange(initial.length)))
    }
    var anonymous by remember { mutableStateOf(false) }
    var preview by remember { mutableStateOf(false) }
    var submitting by remember { mutableStateOf(false) }
    var uploading by remember { mutableStateOf(false) }
    var toolbarMessage by remember { mutableStateOf<String?>(null) }
    var showEmoji by remember { mutableStateOf(false) }
    var showLink by remember { mutableStateOf(false) }
    var linkUrl by remember { mutableStateOf("") }
    var linkLabel by remember { mutableStateOf("") }
    var showCollapse by remember { mutableStateOf(false) }
    var collapseTitle by remember { mutableStateOf("") }
    var showColor by remember { mutableStateOf(false) }
    var colorName by remember { mutableStateOf("red") }
    var pendingAttachments by remember { mutableStateOf("") }
    var pendingAttachmentCheck by remember { mutableStateOf("") }
    var topicTags by remember { mutableStateOf<List<com.nga.material.nga_material.data.TopicTag>>(emptyList()) }

    LaunchedEffect(fid, isReply) {
        if (!isEditing) vm.pendingQuote = ""
        if (!isReply && fid != 0) {
            topicTags = runCatchingCancellable { vm.topicRepo.getTopicTagList(fid) }.getOrDefault(emptyList())
        }
    }

    // 离开页面时清理编辑草稿，避免下次进入发帖页误入编辑模式。
    DisposableEffect(Unit) {
        onDispose {
            if (vm.editingPost?.tid == tid) vm.editingPost = null
        }
    }

    fun applyResult(newText: String, base: Int, extent: Int) {
        contentValue = TextFieldValue(newText, TextRange(base, extent))
    }

    fun wrap(open: String, close: String, placeholder: String = "") {
        val res = BbCodeEditorUtils.wrapSelectionWithTag(
            TextEditValue(contentValue.text, contentValue.selection.start, contentValue.selection.end),
            open,
            close,
            placeholder,
        )
        applyResult(res.text, res.selectionBase, res.selectionExtent)
    }

    fun insert(snippet: String) {
        val res = BbCodeEditorUtils.insertSnippetAtCursor(
            TextEditValue(contentValue.text, contentValue.selection.start, contentValue.selection.end),
            snippet,
        )
        applyResult(res.text, res.selectionBase, res.selectionExtent)
    }

    val imagePicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            uploading = true
            toolbarMessage = "正在上传图片…"
            try {
                val file = withContext(Dispatchers.IO) {
                    val dir = File(context.cacheDir, "uploads").apply { mkdirs() }
                    val out = File(dir, "upload_${System.currentTimeMillis()}.jpg")
                    context.contentResolver.openInputStream(uri)?.use { input ->
                        out.outputStream().use { output -> input.copyTo(output) }
                    }
                    out
                }
                val action = when {
                    isEditing -> "modify"
                    isReply -> "reply"
                    else -> "new"
                }
                val result = vm.topicRepo.uploadAttachment(
                    fid = fid.takeIf { it != 0 },
                    file = file,
                    tid = tid.takeIf { it > 0 },
                    action = action,
                )
                if (result.attachments.isNotEmpty()) {
                    pendingAttachments = if (pendingAttachments.isEmpty()) result.attachments else "$pendingAttachments\t${result.attachments}"
                }
                if (result.check.isNotEmpty()) {
                    pendingAttachmentCheck = if (pendingAttachmentCheck.isEmpty()) result.check else "$pendingAttachmentCheck\t${result.check}"
                }
                val imgPath = result.url.ifEmpty { result.attachUrl }
                val snippet = when {
                    imgPath.isNotEmpty() -> {
                        val bbUrl = if (imgPath.startsWith("http") || imgPath.startsWith("./") || imgPath.startsWith("/")) imgPath else "./$imgPath"
                        "\n[img]$bbUrl[/img]\n"
                    }
                    result.raw.isNotBlank() -> "\n${result.raw}\n"
                    else -> ""
                }
                if (snippet.isNotEmpty()) {
                    insert(snippet)
                    toolbarMessage = "图片已插入"
                } else {
                    toolbarMessage = "上传失败，请确认已登录"
                }
            } catch (e: Exception) {
                toolbarMessage = "上传失败：${e.message}"
            } finally {
                uploading = false
            }
        }
    }

    fun submit() {
        if (submitting) return
        if (showSubjectField && subject.isBlank()) {
            vm.emit("请填写标题")
            return
        }
        if (contentValue.text.isBlank() && quoteRef.isBlank()) {
            vm.emit("请填写正文")
            return
        }
        if (vm.defaultAccount == null) {
            vm.emit("请先登录账号")
            return
        }
        // 提交时才拼接规范的引用前缀。
        val finalContent = if (quoteRef.isNotBlank()) "$quoteRef\n${contentValue.text}" else contentValue.text
        scope.launch {
            submitting = true
            val result = runCatchingCancellable {
                when {
                    editDraft != null -> vm.topicRepo.modifyPost(
                        tid = tid,
                        fid = fid,
                        pid = editDraft.pid,
                        subject = subject,
                        content = finalContent,
                        attachments = pendingAttachments,
                        attachmentsCheck = pendingAttachmentCheck,
                    )
                    isReply -> vm.topicRepo.createReply(
                        tid = tid,
                        fid = fid,
                        subject = subject,
                        content = finalContent,
                        isAnonymous = anonymous,
                        attachments = pendingAttachments,
                        attachmentsCheck = pendingAttachmentCheck,
                    )
                    else -> vm.topicRepo.createTopic(
                        fid = fid,
                        subject = subject,
                        content = finalContent,
                        isAnonymous = anonymous,
                        attachments = pendingAttachments,
                        attachmentsCheck = pendingAttachmentCheck,
                    )
                }
            }.getOrNull()
            submitting = false
            if (result == null) {
                vm.emit("${if (isEditing) "编辑" else "发布"}失败，请检查网络")
            } else if (result.isError) {
                vm.emit(result.message.ifBlank { if (isEditing) "编辑失败" else "发布失败" })
            } else {
                vm.emit(result.message.ifBlank { if (isEditing) "编辑成功" else "发布成功" })
                if (isEditing && vm.editingPost?.tid == tid) vm.editingPost = null
                nav.popBackStack()
            }
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    IconButton(onClick = { nav.popBackStack() }) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                    }
                },
                title = {
                    Text(
                        when {
                            isEditing && isMainEdit -> "编辑主楼"
                            isEditing -> "编辑回复"
                            isReply -> "回复帖子"
                            else -> "发布新帖"
                        }
                    )
                },
                actions = {
                    TextButton(onClick = { preview = !preview }) {
                        Text(if (preview) "编辑" else "预览")
                    }
                    TextButton(onClick = { submit() }, enabled = !submitting) {
                        if (submitting) {
                            androidx.compose.material3.CircularProgressIndicator(
                                modifier = Modifier.size(16.dp), strokeWidth = 2.dp,
                            )
                            Spacer(Modifier.width(4.dp))
                        }
                        Text(
                            when {
                                submitting -> if (isEditing) "保存中…" else "发布中…"
                                isEditing -> "保存"
                                else -> "发布"
                            }
                        )
                    }
                },
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .padding(padding)
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (showSubjectField) {
                OutlinedTextField(
                    value = subject,
                    onValueChange = { subject = it },
                    label = { Text("标题") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                if (topicTags.isNotEmpty() && !isReply) {
                    Row(
                        modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        for (tag in topicTags) {
                            androidx.compose.material3.FilterChip(
                                selected = subject.contains(tag.content),
                                onClick = {
                                    val prefix = "[${tag.content.trim('[', ']')}] "
                                    if (!subject.startsWith(prefix)) subject = prefix + subject
                                },
                                label = { Text(tag.content, fontSize = 12.sp) },
                            )
                        }
                    }
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("匿名发布", fontSize = 13.sp)
                Spacer(Modifier.width(8.dp))
                Switch(checked = anonymous, onCheckedChange = { anonymous = it })
                Spacer(Modifier.weight(1f))
                toolbarMessage?.let {
                    Text(it, fontSize = 11.sp, color = MaterialTheme.colorScheme.primary)
                }
            }
            // 引用回复摘要横幅（可关闭），正文输入框保持空白。
            if (quoteRef.isNotBlank()) {
                val authorName = Regex("Reply[/\\]]\\s*([^:：\\n]+?)\\s*[:：]").find(quoteRef)?.groupValues?.get(1)?.trim()
                    ?: Regex("(?:\\[uid=\\d+\\])?([^\\]\\[:：\\n]+?)\\s*[:：]").find(quoteRef)?.groupValues?.get(1)?.trim()
                    ?: "楼层"
                val lou = Regex("\\[pid=\\d+,\\d+,(\\d+)\\]").find(quoteRef)?.groupValues?.get(1)
                Surface(
                    color = MaterialTheme.colorScheme.secondaryContainer,
                    shape = androidx.compose.foundation.shape.RoundedCornerShape(10.dp),
                    modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            "正在引用 $authorName" + (lou?.let { " · #$it 楼" } ?: ""),
                            fontSize = 12.sp,
                            color = MaterialTheme.colorScheme.onSecondaryContainer,
                            modifier = Modifier.weight(1f),
                        )
                        IconButton(onClick = { quoteRef = "" }, modifier = Modifier.size(28.dp)) {
                            Icon(Icons.Default.Close, contentDescription = "取消引用", tint = MaterialTheme.colorScheme.onSecondaryContainer)
                        }
                    }
                }
            }
            if (preview) {
                androidx.compose.material3.Surface(
                    color = MaterialTheme.colorScheme.surfaceContainerLow,
                    shape = androidx.compose.foundation.shape.RoundedCornerShape(12.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 4.dp),
                ) {
                    BbBlocksView(
                        raw = contentValue.text,
                        fontScale = vm.settings.fontScale,
                        lineHeightMult = vm.settings.lineHeight,
                        onOpenImage = { nav.openPhoto(it) },
                        modifier = Modifier.padding(12.dp),
                    )
                }
            } else {
                OutlinedTextField(
                    value = contentValue,
                    onValueChange = { contentValue = it },
                    label = { Text("正文（支持 NGA BBCode）") },
                    minLines = 10,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            Text("BBCode 快捷工具栏", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                ToolButton("上传图片", enabled = !uploading) { imagePicker.launch("image/*") }
                ToolButton(if (showEmoji) "收起表情" else "表情") { showEmoji = !showEmoji }
                ToolButton("加粗") { wrap("[b]", "[/b]") }
                ToolButton("斜体") { wrap("[i]", "[/i]") }
                ToolButton("下划线") { wrap("[u]", "[/u]") }
                ToolButton("删除线") { wrap("[del]", "[/del]") }
                ToolButton("引用") { wrap("[quote]", "[/quote]") }
                ToolButton("折叠块") { collapseTitle = ""; showCollapse = true }
                ToolButton("涂黑防剧透") { wrap("[h]", "[/h]") }
                ToolButton("文字颜色") { showColor = true }
                ToolButton("超链接") { linkUrl = ""; linkLabel = ""; showLink = true }
                ToolButton("代码块") { wrap("[code]", "[/code]") }
            }
            if (showEmoji) {
                var selectedGroup by remember { mutableStateOf(0) }
                val groups = EmoticonRepository.groups
                Surface(
                    color = MaterialTheme.colorScheme.surfaceContainerLow,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Column {
                        TabRow(selectedTabIndex = selectedGroup.coerceIn(groups.indices)) {
                            groups.forEachIndexed { index, group ->
                                Tab(
                                    selected = selectedGroup == index,
                                    onClick = { selectedGroup = index },
                                    text = { Text(group.name, fontSize = 12.sp) },
                                )
                            }
                        }
                        if (groups.isNotEmpty()) {
                            val items = groups[selectedGroup.coerceIn(groups.indices)].items
                            LazyVerticalGrid(
                                columns = GridCells.Adaptive(minSize = 52.dp),
                                modifier = Modifier.height(200.dp).fillMaxWidth().padding(6.dp),
                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                                verticalArrangement = Arrangement.spacedBy(4.dp),
                            ) {
                                items(items, key = { it.code }) { emo ->
                                    Surface(
                                        shape = RoundedCornerShape(8.dp),
                                        color = MaterialTheme.colorScheme.surfaceContainerHigh,
                                        modifier = Modifier
                                            .size(48.dp)
                                            .clip(RoundedCornerShape(8.dp))
                                            .clickable {
                                                insert("[${emo.code}]")
                                            },
                                    ) {
                                        AsyncImage(
                                            model = normalizeImageUrl(emo.url),
                                            contentDescription = emo.code,
                                            contentScale = ContentScale.Fit,
                                            modifier = Modifier.padding(4.dp).fillMaxSize(),
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if (pendingAttachmentCheck.isNotEmpty()) {
                Text(
                    "已附带上传凭证",
                    fontSize = 11.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }

    if (showLink) {
        AlertDialog(
            onDismissRequest = { showLink = false },
            title = { Text("插入超链接") },
            text = {
                Column {
                    OutlinedTextField(
                        value = linkUrl,
                        onValueChange = { linkUrl = it },
                        label = { Text("链接地址") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    OutlinedTextField(
                        value = linkLabel,
                        onValueChange = { linkLabel = it },
                        label = { Text("显示文字（可留空）") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    val code = BbCodeEditorUtils.buildLinkBbCode(linkUrl, linkLabel)
                    if (code.isNotEmpty()) insert(code)
                    showLink = false
                }) { Text("插入") }
            },
            dismissButton = { TextButton(onClick = { showLink = false }) { Text("取消") } },
        )
    }

    if (showCollapse) {
        AlertDialog(
            onDismissRequest = { showCollapse = false },
            title = { Text("插入折叠块") },
            text = {
                OutlinedTextField(
                    value = collapseTitle,
                    onValueChange = { collapseTitle = it },
                    label = { Text("折叠块标题（可留空）") },
                    singleLine = true,
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    val open = BbCodeEditorUtils.buildCollapseOpenTag(collapseTitle)
                    insert("$open\n[/collapse]")
                    showCollapse = false
                }) { Text("插入") }
            },
            dismissButton = { TextButton(onClick = { showCollapse = false }) { Text("取消") } },
        )
    }

    if (showColor) {
        val colors = listOf("red", "orange", "blue", "green", "purple", "teal", "crimson", "gray")
        AlertDialog(
            onDismissRequest = { showColor = false },
            title = { Text("文字颜色") },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    for (c in colors) {
                        TextButton(
                            onClick = { colorName = c },
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Text(if (c == colorName) "● $c" else "○ $c")
                        }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    wrap("[color=$colorName]", "[/color]")
                    showColor = false
                }) { Text("插入") }
            },
            dismissButton = { TextButton(onClick = { showColor = false }) { Text("取消") } },
        )
    }
}

@Composable
private fun ToolButton(text: String, enabled: Boolean = true, onClick: () -> Unit) {
    OutlinedButton(onClick = onClick, enabled = enabled, contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 10.dp, vertical = 4.dp)) {
        Text(text, fontSize = 12.sp)
    }
}
