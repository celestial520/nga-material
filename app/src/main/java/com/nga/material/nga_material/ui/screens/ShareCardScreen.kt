package com.nga.material.nga_material.ui.screens

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import androidx.compose.foundation.clickable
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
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
import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.core.NativeShareHelper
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
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.sqrt

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ShareCardScreen(vm: AppViewModel, nav: NavController, tid: Int) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var detail by remember { mutableStateOf<TopicDetailData?>(null) }
    var selected by remember { mutableStateOf<Set<Int>>(emptySet()) }
    var generating by remember { mutableStateOf(false) }
    var refreshTick by remember { mutableStateOf(0) }

    LaunchedEffect(tid, refreshTick) {
        loading = true
        error = null
        val offline = runCatchingCancellable { vm.loadSavedTopic(tid)?.pages?.firstOrNull() }.getOrNull()
        if (offline != null && offline.replies.isNotEmpty()) {
            detail = offline
            selected = setOf(0)
        } else {
            val result = runCatchingCancellable { vm.topicRepo.getTopicDetail(tid, page = 1) }
            result.onSuccess { data ->
                detail = data
                selected = if (data.replies.isEmpty()) emptySet() else setOf(0)
            }.onFailure {
                error = it.message ?: "加载帖子失败"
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
                        Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text(
                                data.subject.ifBlank { "帖子 #$tid" },
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                "作者：${data.authorName.ifBlank { "匿名" }} · 共 ${data.totalPage} 页 · 已加载 ${data.replies.size} 层",
                                fontSize = 11.5.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                            Spacer(Modifier.height(6.dp))
                            Row(verticalAlignment = Alignment.CenterVertically) {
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
                                                    try {
                                                        val bitmap = renderShareCard(data, chosen)
                                                        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.getDefault()).format(Date())
                                                        val dir = File(context.cacheDir, "exports").apply { mkdirs() }
                                                        val out = File(dir, "share_card_${tid}_$stamp.png")
                                                        out.outputStream().use { stream ->
                                                            bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
                                                        }
                                                        bitmap.recycle()
                                                        out
                                                    } catch (e: OutOfMemoryError) {
                                                        null
                                                    } catch (e: Exception) {
                                                        null
                                                    }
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
                                ) {
                                    if (generating) {
                                        CircularProgressIndicator(
                                            modifier = Modifier.width(16.dp).height(16.dp),
                                            strokeWidth = 2.dp,
                                        )
                                        Spacer(Modifier.width(8.dp))
                                        Text("生成中…")
                                    } else {
                                        Text("生成并分享长图")
                                    }
                                }
                                Spacer(Modifier.width(8.dp))
                                Text(
                                    "已选 ${selected.size} 层",
                                    fontSize = 12.sp,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                        }
                    }

                    Text(
                        "生成范围（勾选楼层）",
                        fontSize = 12.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(horizontal = 16.dp),
                    )
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 12.dp, vertical = 2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        Text("当前层", fontSize = 11.5.sp, color = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.clickable {
                                selected = (selected.firstOrNull() ?: 0).let { setOf(it) }
                            }.padding(4.dp))
                        Text("前3层", fontSize = 11.5.sp, color = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.clickable { selected = (0 until 3.coerceAtMost(data.replies.size)).toSet() }.padding(4.dp))
                        Text("前5层", fontSize = 11.5.sp, color = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.clickable { selected = (0 until 5.coerceAtMost(data.replies.size)).toSet() }.padding(4.dp))
                        Text("前10层", fontSize = 11.5.sp, color = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.clickable { selected = (0 until 10.coerceAtMost(data.replies.size)).toSet() }.padding(4.dp))
                        Text("全选", fontSize = 11.5.sp, color = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.clickable { selected = data.replies.indices.toSet() }.padding(4.dp))
                        Text("清空", fontSize = 11.5.sp, color = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.clickable { selected = emptySet() }.padding(4.dp))
                    }

                    LazyColumn(
                        modifier = Modifier.fillMaxSize(),
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        items(data.replies.size, key = { idx -> data.replies[idx].pid ?: idx }) { idx ->
                            val reply = data.replies[idx]
                            val checked = idx in selected
                            Card(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable {
                                        selected = if (checked) selected - idx else selected + idx
                                    },
                            ) {
                                Row(
                                    modifier = Modifier.padding(horizontal = 6.dp, vertical = 4.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Checkbox(
                                        checked = checked,
                                        onCheckedChange = { now ->
                                            selected = if (now) selected + idx else selected - idx
                                        },
                                    )
                                    Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
                                        Text(
                                            "${reply.authorName.ifBlank { "匿名" }} · #${reply.lou ?: 0}" +
                                                formatPostDate(reply.postDate).let { if (it.isBlank()) "" else " · $it" },
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.Medium,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                        Text(
                                            stripBbCode(reply.content).ifBlank { "（无正文）" },
                                            fontSize = 11.5.sp,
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

private fun stripBbCode(raw: String): String {
    var s = raw
    s = Regex("\\[img\\].*?\\[/img\\]", RegexOption.DOT_MATCHES_ALL).replace(s, "[图片]")
    s = Regex("\\[s:[^\\]]+\\]").replace(s, "[表情]")
    s = Regex("\\[/?(?:b|i|u|del|s|h|color|size|font|align|list|quote|collapse|code|url|pid|tid|uid|span|table|tr|td|br|comment|flash|media)[^\\]]*\\]", RegexOption.IGNORE_CASE).replace(s, "")
    return s.replace("&nbsp;", " ").replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">").trim()
}

private data class ShareDrawLine(
    val text: String,
    val sizePx: Float,
    val color: Int,
    val bold: Boolean,
    val topGap: Float,
)

private fun renderShareCard(detail: TopicDetailData, replies: List<Reply>): Bitmap {
    val maxBytes = 32 * 1024 * 1024L
    var scale = 1f
    var layout: Pair<List<ShareDrawLine>, Float> = emptyList<ShareDrawLine>() to 0f

    while (true) {
        layout = buildShareLayout(detail, replies, scale)
        val width = (1080 * scale).toInt().coerceAtLeast(360)
        val height = layout.second.toInt().coerceAtLeast(1)
        val bytes = width.toLong() * height.toLong() * 4L
        if (bytes <= maxBytes || scale <= 0.35f) break
        val next = (scale * sqrt(maxBytes.toDouble() / bytes.toDouble()) * 0.96f).toFloat()
        scale = next.coerceAtLeast(0.35f)
        if (scale < 0.36f) {
            layout = buildShareLayout(detail, replies, scale)
            break
        }
    }

    val width = (1080 * scale).toInt().coerceAtLeast(360)
    val height = layout.second.toInt().coerceAtLeast(1)
    val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    canvas.drawColor(0xFFFFF8E5.toInt())

    val padding = 44f * scale
    var y = padding
    for (line in layout.first) {
        if (line.text.isEmpty()) {
            y += line.sizePx * 0.6f
            continue
        }
        y += line.topGap
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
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
    val meta = "NGA Material · ${detail.forumName.orEmpty().ifBlank { "帖子" }} · " +
        "作者 ${detail.authorName.ifBlank { "匿名" }}"
    for (line in wrapText(meta, measurePaint(metaSize, false), contentWidth)) {
        lines.add(ShareDrawLine(line, metaSize, metaColor, false, 0f))
    }
    lines.add(ShareDrawLine("", bodySize, bodyColor, false, 0f))

    for (reply in replies) {
        val authorText = "${reply.authorName.ifBlank { "匿名" }} · #${reply.lou ?: 0}" +
            formatPostDate(reply.postDate).let { if (it.isBlank()) "" else " · $it" }
        lines.add(ShareDrawLine("", authorSize, authorColor, true, 10f * scale))
        for (line in wrapText(authorText, measurePaint(authorSize, true), contentWidth)) {
            lines.add(ShareDrawLine(line, authorSize, authorColor, true, 0f))
        }
        val body = stripBbCode(reply.content)
        for (line in wrapText(body, bodyPaint, contentWidth)) {
            lines.add(ShareDrawLine(line, bodySize, bodyColor, false, 4f * scale))
        }
        lines.add(ShareDrawLine("", bodySize, bodyColor, false, 0f))
    }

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
