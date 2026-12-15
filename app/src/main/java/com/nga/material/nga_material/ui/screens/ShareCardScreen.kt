package com.nga.material.nga_material.ui.screens

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavController
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.NativeShareHelper
import com.nga.material.nga_material.core.nga.BbBlock
import com.nga.material.nga_material.core.nga.BbCodeParser
import com.nga.material.nga_material.core.nga.BbParseContext
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.data.Reply
import com.nga.material.nga_material.data.TopicDetailData
import com.nga.material.nga_material.ui.components.EmptyView
import com.nga.material.nga_material.ui.components.ErrorRetryView
import com.nga.material.nga_material.ui.components.LoadingView
import com.nga.material.nga_material.ui.components.formatPostDate
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.sqrt

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ShareCardScreen(
    vm: AppViewModel,
    nav: NavController,
    tid: Int,
    floorPid: Int = 0,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var detail by remember { mutableStateOf<TopicDetailData?>(null) }
    var selected by remember { mutableStateOf<Set<Int>>(emptySet()) }
    var generating by remember { mutableStateOf(false) }
    var refreshTick by remember { mutableStateOf(0) }

    LaunchedEffect(tid, floorPid, refreshTick) {
        loading = true
        error = null
        val offline = runCatchingCancellable { vm.loadSavedTopic(tid)?.pages?.firstOrNull() }.getOrNull()
        val data: TopicDetailData? = if (offline != null && offline.replies.isNotEmpty() &&
            (floorPid <= 0 || offline.replies.any { it.pid == floorPid })
        ) {
            offline
        } else {
            runCatchingCancellable {
                val p1 = vm.topicRepo.getTopicDetail(tid, page = 1)
                if (floorPid > 0 && p1.replies.none { it.pid == floorPid }) {
                    val target = runCatchingCancellable { vm.topicRepo.getTopicByPid(floorPid) }.getOrNull()
                    val extra = target?.replies?.firstOrNull { it.pid == floorPid }
                    if (extra != null) p1.copy(replies = (p1.replies + extra).distinctBy { it.pid ?: -1 })
                    else p1
                } else {
                    p1
                }
            }.onFailure { error = it.message ?: "加载帖子失败" }.getOrNull()
        }
        if (data != null) {
            detail = data
            val targetIdx = if (floorPid > 0) data.replies.indexOfFirst { it.pid == floorPid } else 0
            selected = when {
                data.replies.isEmpty() -> emptySet()
                targetIdx >= 0 -> setOf(targetIdx)
                else -> setOf(0)
            }
        }
        loading = false
    }

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = {
                    IconButton(onClick = { nav.popBackStack() }) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "返回")
                    }
                },
                title = { Text("生成分享长图") },
                actions = {
                    IconButton(onClick = { refreshTick++ }) {
                        Icon(Icons.Default.Refresh, contentDescription = "刷新")
                    }
                },
            )
        },
    ) { padding ->
        Column(modifier = Modifier.padding(padding).fillMaxSize()) {
            when {
                loading && detail == null -> LoadingView()
                error != null && detail == null -> ErrorRetryView(error ?: "加载失败", onRetry = { refreshTick++ }, vm = vm)
                detail == null -> EmptyView("暂无内容")
                else -> {
                    val data = detail!!
                    Card(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 12.dp, vertical = 8.dp),
                    ) {
                        Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(
                                data.subject.ifBlank { "帖子 #$tid" },
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                "作者：${data.authorName.ifBlank { "匿名" }} · 共 ${data.totalPage} 页 · 已加载 ${data.replies.size} 层 · 已选 ${selected.size} 层",
                                fontSize = 11.5.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                            Row(
                                modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                if (floorPid > 0) {
                                    val targetIdx = data.replies.indexOfFirst { it.pid == floorPid }
                                    if (targetIdx >= 0) {
                                        FilterChip(
                                            selected = selected == setOf(targetIdx),
                                            onClick = { selected = setOf(targetIdx) },
                                            label = { Text("仅当前楼层") },
                                        )
                                    }
                                }
                                FilterChip(
                                    selected = selected == setOf(0),
                                    onClick = { selected = setOf(0) },
                                    label = { Text("仅主楼") },
                                )
                                FilterChip(
                                    selected = selected == (0 until minOf(5, data.replies.size)).toSet(),
                                    onClick = { selected = (0 until minOf(5, data.replies.size)).toSet() },
                                    label = { Text("前 5 层") },
                                )
                                FilterChip(
                                    selected = selected == (data.replies.indices).toSet(),
                                    onClick = { selected = data.replies.indices.toSet() },
                                    label = { Text("全选已加载") },
                                )
                            }
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Button(
                                    enabled = selected.isNotEmpty() && !generating,
                                    onClick = {
                                        val chosen = data.replies.filterIndexed { idx, _ -> idx in selected }
                                        if (chosen.isEmpty()) {
                                            vm.emit("请至少勾选一个楼层")
                                        } else {
                                            generating = true
                                            scope.launch {
                                                val file = withContext(Dispatchers.Default) {
                                                    renderShareCardFile(context, data, chosen)
                                                }
                                                generating = false
                                                if (file != null) {
                                                    NativeShareHelper.shareFile(context, file, "image/png", "分享帖子长图")
                                                    vm.emit("已生成长图，共 ${chosen.size} 层")
                                                } else {
                                                    vm.emit("生成失败，内容过长或内存不足，请减少勾选楼层")
                                                }
                                            }
                                        }
                                    },
                                    modifier = Modifier.weight(1f),
                                ) {
                                    if (generating) {
                                        CircularProgressIndicator(modifier = Modifier.width(16.dp).height(16.dp), strokeWidth = 2.dp)
                                        Spacer(Modifier.width(6.dp))
                                        Text("生成中…")
                                    } else {
                                        Icon(Icons.Default.Share, contentDescription = null, modifier = Modifier.width(16.dp).height(16.dp))
                                        Spacer(Modifier.width(6.dp))
                                        Text("分享长图")
                                    }
                                }
                                OutlinedButton(
                                    enabled = selected.isNotEmpty() && !generating,
                                    onClick = {
                                        val chosen = data.replies.filterIndexed { idx, _ -> idx in selected }
                                        if (chosen.isEmpty()) return@OutlinedButton
                                        generating = true
                                        scope.launch {
                                            val msg = withContext(Dispatchers.IO) {
                                                saveShareCardToGallery(context, data, chosen)
                                            }
                                            generating = false
                                            vm.emit(msg)
                                        }
                                    },
                                    modifier = Modifier.weight(1f),
                                ) {
                                    Icon(Icons.Default.Download, contentDescription = null, modifier = Modifier.width(16.dp).height(16.dp))
                                    Spacer(Modifier.width(6.dp))
                                    Text("保存相册")
                                }
                            }
                        }
                    }

                    Text(
                        "勾选楼层列表",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
                    )
                    LazyColumn(
                        contentPadding = PaddingValues(12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.weight(1f),
                    ) {
                        items(data.replies.size, key = { idx -> data.replies[idx].pid ?: idx }) { idx ->
                            val reply = data.replies[idx]
                            val checked = idx in selected
                            val previewText = remember(reply.content) { renderReadableBody(reply, tid) }
                            Card(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable {
                                        selected = if (checked) selected - idx else selected + idx
                                    },
                            ) {
                                Row(
                                    modifier = Modifier.padding(10.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Checkbox(
                                        checked = checked,
                                        onCheckedChange = { c ->
                                            selected = if (c) selected + idx else selected - idx
                                        },
                                    )
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            "#${reply.lou ?: 0} · ${reply.authorName.ifBlank { "匿名" }}",
                                            fontWeight = FontWeight.SemiBold,
                                            fontSize = 13.sp,
                                        )
                                        Text(
                                            previewText.ifBlank { "（纯图片 / 附件楼层）" },
                                            fontSize = 12.sp,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            maxLines = 2,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

private fun renderReadableBody(reply: Reply, tid: Int): String {
    val ctx = BbParseContext(
        authorId = reply.authorId,
        tid = tid,
        pid = reply.pid,
        postDateTimestamp = reply.postDateTimestamp,
    )
    val blocks = BbCodeParser.parse(reply.content, ctx)
    if (blocks.isEmpty()) return reply.content.trim()
    val sb = StringBuilder()
    fun appendBlocks(list: List<BbBlock>, prefix: String = "") {
        for (b in list) {
            when (b) {
                is BbBlock.Rich -> if (b.text.isNotBlank()) sb.append(prefix).append(b.text).append('\n')
                is BbBlock.Image -> sb.append(prefix).append("[图片]").append('\n')
                is BbBlock.Code -> sb.append(prefix).append(b.text.trim()).append('\n')
                is BbBlock.Divider -> sb.append("──────────\n")
                is BbBlock.Crypt -> sb.append(prefix).append("[加密内容]").append('\n')
                is BbBlock.Collapse -> {
                    sb.append(prefix).append("▸ ").append(b.title).append('\n')
                }
                is BbBlock.Quote -> {
                    sb.append(prefix).append("「引用 ").append(b.author.ifBlank { "原帖" }).append("」\n")
                    appendBlocks(b.blocks, "$prefix  ")
                }
                is BbBlock.ListBlock -> b.items.forEachIndexed { i, item ->
                    val mark = if (b.ordered) "${i + 1}. " else "• "
                    appendBlocks(item, "$prefix$mark")
                }
                is BbBlock.TableBlock -> {
                    b.rows.forEach { row ->
                        val rowText = row.cells.joinToString(" | ") { c ->
                            c.blocks.filterIsInstance<BbBlock.Rich>().joinToString(" ") { it.text }.trim()
                        }
                        if (rowText.isNotBlank()) sb.append(prefix).append(rowText).append('\n')
                    }
                }
                is BbBlock.Album -> {
                    sb.append(prefix).append("📷 ${b.title}\n")
                    appendBlocks(b.blocks, prefix)
                }
                is BbBlock.Headline -> b.items.forEach { appendBlocks(it, prefix) }
                is BbBlock.Spoiler -> sb.append(prefix).append("[隐藏内容]").append('\n')
            }
        }
    }
    appendBlocks(blocks)
    return sb.toString().trim()
}

private fun renderShareCardFile(context: Context, data: TopicDetailData, chosen: List<Reply>): File? {
    return try {
        val bitmap = renderShareCard(data, chosen)
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.getDefault()).format(Date())
        val dir = File(context.cacheDir, "exports").apply { mkdirs() }
        val out = File(dir, "share_card_${data.tid}_$stamp.png")
        out.outputStream().use { stream ->
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
        }
        bitmap.recycle()
        out
    } catch (_: OutOfMemoryError) {
        null
    } catch (_: Exception) {
        null
    }
}

private fun saveShareCardToGallery(context: Context, data: TopicDetailData, chosen: List<Reply>): String {
    return try {
        val bitmap = renderShareCard(data, chosen)
        val buffer = java.io.ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, buffer)
        bitmap.recycle()
        val pngBytes = buffer.toByteArray()
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.getDefault()).format(Date())
        val fileName = "nga_card_${data.tid}_$stamp.png"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/NGA Material")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val resolver = context.contentResolver
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: return "保存失败：无法创建图片"
            resolver.openOutputStream(uri)?.use { it.write(pngBytes) } ?: return "保存失败：无法写入"
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            "已保存到相册 Pictures/NGA Material"
        } else {
            val dir = File(context.getExternalFilesDir(Environment.DIRECTORY_PICTURES), "NGA Material")
            if (!dir.exists()) dir.mkdirs()
            val file = File(dir, fileName)
            FileOutputStream(file).use { it.write(pngBytes) }
            "已保存到 ${file.absolutePath}"
        }
    } catch (e: OutOfMemoryError) {
        "保存失败：内容过长，请减少勾选楼层"
    } catch (e: Exception) {
        "保存失败：${e.message ?: "未知错误"}"
    }
}

private data class ShareDrawLine(
    val text: String,
    val sizePx: Float,
    val color: Int,
    val bold: Boolean,
    val topGap: Float = 0f,
)

private fun renderShareCard(detail: TopicDetailData, replies: List<Reply>): Bitmap {
    var scale = 1.0f
    var layout = buildShareLayout(detail, replies, scale)
    val maxPixels = 20_000_000.0
    val maxHeight = 16000f
    val width = (1080 * scale).toInt()
    val estPixels = width.toDouble() * layout.second
    if (layout.second > maxHeight || estPixels > maxPixels) {
        val factorHeight = maxHeight / layout.second
        val factorPixels = sqrt(maxPixels / (1080.0 * layout.second)).toFloat()
        scale = minOf(factorHeight, factorPixels).coerceIn(0.4f, 1.0f)
        layout = buildShareLayout(detail, replies, scale)
    }

    val widthPx = (1080 * scale).toInt().coerceAtLeast(360)
    val heightPx = layout.second.toInt().coerceAtLeast(300)
    val padding = 44f * scale
    val bitmap = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    // 亮色卡片背景（对齐 v1.1.22 share_card_page）
    canvas.drawColor(0xFFFFF8F0.toInt())

    val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    var y = padding
    for (line in layout.first) {
        y += line.topGap
        if (line.text.isEmpty()) {
            y += line.sizePx * 0.6f
            continue
        }
        paint.apply {
            color = line.color
            textSize = line.sizePx
            typeface = if (line.bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        }
        canvas.drawText(line.text, padding, y + line.sizePx, paint)
        y += line.sizePx * 1.32f
    }
    return bitmap
}

private fun buildShareLayout(
    detail: TopicDetailData,
    replies: List<Reply>,
    scale: Float,
): Pair<List<ShareDrawLine>, Float> {
    val widthPx = (1080 * scale).toInt().coerceAtLeast(360)
    val padding = 44f * scale
    val contentWidth = widthPx - padding * 2
    val lines = ArrayList<ShareDrawLine>()
    val titleSize = 46f * scale
    val metaSize = 26f * scale
    val authorSize = 30f * scale
    val bodySize = 32f * scale
    val footerSize = 24f * scale
    val titleColor = 0xFF2B2118.toInt()
    val metaColor = 0xFF7A6A58.toInt()
    val authorColor = 0xFF7D5700.toInt()
    val bodyColor = 0xFF2B2118.toInt()

    fun measurePaint(size: Float, bold: Boolean) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size
        typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
    }

    val titlePaint = measurePaint(titleSize, true)
    val bodyPaint = measurePaint(bodySize, false)

    for (line in wrapText(detail.subject.ifBlank { "帖子 #${detail.tid}" }, titlePaint, contentWidth)) {
        lines.add(ShareDrawLine(line, titleSize, titleColor, true, 0f))
    }
    lines.add(ShareDrawLine("", metaSize, metaColor, false, 0f))
    val meta = "NGA Material · ${detail.forumName.orEmpty().ifBlank { "帖子" }} · 作者 ${detail.authorName.ifBlank { "匿名" }}"
    for (line in wrapText(meta, measurePaint(metaSize, false), contentWidth)) {
        lines.add(ShareDrawLine(line, metaSize, metaColor, false, 0f))
    }
    lines.add(ShareDrawLine("", bodySize, bodyColor, false, 0f))

    for (reply in replies) {
        val louText = if ((reply.lou ?: 0) == 0) "主楼" else "#${reply.lou}"
        val authorText = "${reply.authorName.ifBlank { "匿名" }} · $louText" +
            formatPostDate(reply.postDate).let { if (it.isBlank()) "" else " · $it" }
        lines.add(ShareDrawLine("", authorSize, authorColor, true, 10f * scale))
        for (line in wrapText(authorText, measurePaint(authorSize, true), contentWidth)) {
            lines.add(ShareDrawLine(line, authorSize, authorColor, true, 0f))
        }
        val body = renderReadableBody(reply, detail.tid).ifBlank { "（纯图片 / 附件楼层）" }
        for (line in wrapText(body, bodyPaint, contentWidth)) {
            lines.add(ShareDrawLine(line, bodySize, bodyColor, false, 4f * scale))
        }
        lines.add(ShareDrawLine("", bodySize, bodyColor, false, 0f))
    }

    lines.add(ShareDrawLine("—— NGA Material · https://bbs.nga.cn/read.php?tid=${detail.tid} ——", footerSize, metaColor, false, 14f * scale))

    var totalHeight = padding * 2
    for (line in lines) {
        if (line.text.isEmpty()) {
            totalHeight += line.sizePx * 0.6f
        } else {
            totalHeight += line.topGap + line.sizePx * 1.32f
        }
    }
    return lines to totalHeight
}

private fun wrapText(text: String, paint: Paint, maxWidth: Float): List<String> {
    val result = ArrayList<String>()
    val paragraphs = text.replace("\r\n", "\n").split('\n')
    for (paragraph in paragraphs) {
        if (paragraph.isBlank()) {
            result.add("")
            continue
        }
        var current = StringBuilder()
        for (ch in paragraph) {
            val candidate = current.toString() + ch
            if (current.isNotEmpty() && paint.measureText(candidate) > maxWidth) {
                result.add(current.toString())
                current = StringBuilder().append(ch)
            } else {
                current.append(ch)
            }
        }
        if (current.isNotEmpty()) result.add(current.toString())
    }
    if (result.isEmpty()) result.add("")
    return result
}
