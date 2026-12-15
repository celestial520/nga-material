package com.nga.material.nga_material.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.text.InlineTextContent
import androidx.compose.foundation.text.appendInlineContent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.Placeholder
import androidx.compose.ui.text.PlaceholderVerticalAlign
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import coil.compose.SubcomposeAsyncImage
import coil.request.ImageRequest
import com.nga.material.nga_material.core.nga.BbBlock
import com.nga.material.nga_material.core.nga.BbCodeParser
import com.nga.material.nga_material.core.nga.BbSpanType
import com.nga.material.nga_material.core.nga.NgaHttpClient
import com.nga.material.nga_material.core.nga.VoteParser

@Composable
fun BbBlocksView(
    raw: String,
    fontScale: Double,
    lineHeightMult: Double,
    onOpenImage: (String) -> Unit,
    onOpenPid: (Int) -> Unit = {},
    compact: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val blocks = remember(raw) { BbCodeParser.parse(raw) }
    Column(modifier = modifier, verticalArrangement = Arrangement.spacedBy(if (compact) 2.dp else 6.dp)) {
        if (blocks.isEmpty()) {
            Text(
                text = raw,
                fontSize = (15 * fontScale).sp,
                lineHeight = (15 * fontScale * lineHeightMult).sp,
            )
        } else {
            for (block in blocks) {
                BbBlockView(
                    block = block,
                    fontScale = if (compact) fontScale * 0.9 else fontScale,
                    lineHeightMult = lineHeightMult,
                    onOpenImage = onOpenImage,
                    onOpenPid = onOpenPid,
                    compact = compact,
                )
            }
        }
    }
}

@Composable
private fun BbBlockView(
    block: BbBlock,
    fontScale: Double,
    lineHeightMult: Double,
    onOpenImage: (String) -> Unit,
    onOpenPid: (Int) -> Unit,
    compact: Boolean,
) {
    when (block) {
        is BbBlock.Rich -> RichTextView(block, fontScale, lineHeightMult)
        is BbBlock.Image -> {
            val context = androidx.compose.ui.platform.LocalContext.current
            val url = normalizeImageUrl(block.url)
            var retryKey by remember { mutableStateOf(0) }
            val request = remember(url, retryKey, context) {
                ImageRequest.Builder(context)
                    .data(url)
                    .addHeader("Referer", NgaHttpClient.IMAGE_REFERER)
                    .addHeader("User-Agent", NgaHttpClient.USER_AGENT)
                    .crossfade(true)
                    .build()
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(MaterialTheme.colorScheme.surfaceContainerLow),
                contentAlignment = Alignment.Center,
            ) {
                SubcomposeAsyncImage(
                    model = request,
                    contentDescription = "帖子图片",
                    contentScale = ContentScale.Fit,
                    modifier = Modifier
                        .fillMaxWidth()
                        .wrapContentHeight()
                        .heightIn(min = 48.dp, max = 640.dp)
                        .clickable { onOpenImage(url) },
                    loading = {
                        Box(Modifier.fillMaxWidth().height(96.dp), contentAlignment = Alignment.Center) {
                            androidx.compose.material3.CircularProgressIndicator(
                                modifier = Modifier.size(24.dp), strokeWidth = 2.dp,
                            )
                        }
                    },
                    error = {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(72.dp)
                                .clickable { retryKey++ },
                            contentAlignment = Alignment.Center,
                        ) {
                            Text("图片加载失败，点击重试", fontSize = 12.sp, color = MaterialTheme.colorScheme.error)
                        }
                    },
                )
            }
        }
        is BbBlock.Collapse -> {
            var expanded by remember(block) { mutableStateOf(false) }
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(MaterialTheme.colorScheme.surfaceContainerHigh)
                    .padding(8.dp),
            ) {
                Text(
                    text = (if (expanded) "▾ " else "▸ ") + block.title,
                    color = MaterialTheme.colorScheme.primary,
                    fontWeight = FontWeight.Medium,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { expanded = !expanded }
                        .padding(vertical = 4.dp),
                )
                if (expanded) {
                    Spacer(Modifier.height(4.dp))
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        for (child in block.blocks) {
                            BbBlockView(child, fontScale, lineHeightMult, onOpenImage, onOpenPid, compact)
                        }
                    }
                }
            }
        }
        is BbBlock.Quote -> {
            val clickable = block.targetPid != null
            Surface(
                color = MaterialTheme.colorScheme.surfaceContainerHigh,
                shape = RoundedCornerShape(10.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .then(if (clickable) Modifier.clickable { block.targetPid?.let(onOpenPid) } else Modifier),
            ) {
                Row(modifier = Modifier.padding(8.dp).height(IntrinsicSize.Min)) {
                    Box(
                        modifier = Modifier
                            .width(3.dp)
                            .fillMaxHeight()
                            .background(MaterialTheme.colorScheme.primary),
                    )
                    Spacer(Modifier.width(8.dp))
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = buildString {
                                append("引用")
                                if (block.author.isNotBlank()) append(" @${block.author}")
                                if (block.isMainFloor) append(" · 主楼")
                                if (clickable) append(" · 点击查看")
                            },
                            fontSize = 11.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.height(4.dp))
                        for (child in block.blocks) {
                            BbBlockView(child, fontScale, lineHeightMult, onOpenImage, onOpenPid, compact = true)
                        }
                    }
                }
            }
        }
        is BbBlock.Code -> {
            Surface(
                color = MaterialTheme.colorScheme.surfaceContainerHighest,
                shape = RoundedCornerShape(8.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(
                    text = block.text,
                    fontFamily = FontFamily.Monospace,
                    fontSize = (13 * fontScale).sp,
                    modifier = Modifier.padding(10.dp),
                )
            }
        }
        is BbBlock.Spoiler -> {
            var revealed by remember(block) { mutableStateOf(false) }
            if (revealed) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    for (child in block.blocks) {
                        BbBlockView(child, fontScale, lineHeightMult, onOpenImage, onOpenPid, compact)
                    }
                }
            } else {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .background(Color.Black)
                        .clickable { revealed = true }
                        .padding(vertical = 10.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text("点击查看隐藏内容（防剧透）", color = Color.White, fontSize = 12.sp)
                }
            }
        }
    }
}

@Composable
private fun RichTextView(block: BbBlock.Rich, fontScale: Double, lineHeightMult: Double) {
    val scheme = MaterialTheme.colorScheme
    // 为每个表情占位符生成唯一 inlineContent id
    val emoticonSpans = remember(block) { block.spans.filter { it.type == BbSpanType.EMOTICON } }
    val inlineContent = remember(emoticonSpans) {
        val map = LinkedHashMap<String, InlineTextContent>()
        emoticonSpans.forEach { span ->
            val emo = com.nga.material.nga_material.core.nga.EmoticonRepository.findByUrl(span.value)
            val classic = emo?.isClassic ?: true
            val size = if (classic) 20.sp else 48.sp
            val imageUrl = normalizeImageUrl(span.value)
            map[span.value.ifEmpty { "0" }] = InlineTextContent(
                placeholder = Placeholder(
                    width = size,
                    height = size,
                    placeholderVerticalAlign = PlaceholderVerticalAlign.Center,
                ),
            ) {
                val context = androidx.compose.ui.platform.LocalContext.current
                val request = remember(imageUrl) {
                    ImageRequest.Builder(context)
                        .data(imageUrl)
                        .addHeader("Referer", NgaHttpClient.IMAGE_REFERER)
                        .addHeader("User-Agent", NgaHttpClient.USER_AGENT)
                        .crossfade(true)
                        .build()
                }
                AsyncImage(
                    model = request,
                    contentDescription = "表情",
                    contentScale = ContentScale.FillHeight,
                    modifier = Modifier.fillMaxSize(),
                )
            }
        }
        map
    }
    val text = remember(block, scheme) {
        buildAnnotatedString {
            // 表情 span 的起始下标 -> inlineContent id；alternateText 用单字符占位保持 indices 对齐
            val emoAt = HashMap<Int, String>()
            block.spans.forEach { span ->
                if (span.type == BbSpanType.EMOTICON) {
                    emoAt[span.start.coerceIn(0, block.text.length)] = span.value.ifEmpty { "0" }
                }
            }
            withStyle(SpanStyle(color = scheme.onSurface)) {
                var i = 0
                while (i < block.text.length) {
                    val emoId = emoAt[i]
                    if (emoId != null) {
                        appendInlineContent(emoId, "\uFFFC")
                        i++
                    } else {
                        append(block.text[i])
                        i++
                    }
                }
            }
            for (span in block.spans) {
                if (span.type == BbSpanType.EMOTICON) continue
                val start = span.start.coerceIn(0, block.text.length)
                val end = span.end.coerceIn(start, block.text.length)
                if (end <= start) continue
                val style = when (span.type) {
                    BbSpanType.BOLD -> SpanStyle(fontWeight = FontWeight.Bold)
                    BbSpanType.ITALIC -> SpanStyle(fontStyle = FontStyle.Italic)
                    BbSpanType.UNDERLINE -> SpanStyle(textDecoration = TextDecoration.Underline)
                    BbSpanType.STRIKE -> SpanStyle(textDecoration = TextDecoration.LineThrough)
                    BbSpanType.COLOR -> {
                        val argb = BbCodeParser.colorValue(span.value)
                        if (argb != null) SpanStyle(color = Color(argb)) else SpanStyle(color = scheme.primary)
                    }
                    BbSpanType.LINK -> SpanStyle(
                        color = scheme.primary,
                        textDecoration = TextDecoration.Underline,
                    )
                    BbSpanType.SPOILER -> SpanStyle(background = Color.Black)
                    BbSpanType.EMOTICON -> SpanStyle()
                }
                addStyle(style, start, end)
            }
        }
    }
    Text(
        text = text,
        inlineContent = inlineContent,
        fontSize = (15 * fontScale).sp,
        lineHeight = (15 * fontScale * lineHeightMult).sp,
        modifier = Modifier.fillMaxWidth(),
    )
}

@Composable
fun PollCard(
    voteRaw: String,
    onSubmitVotes: (List<String>) -> Unit,
    modifier: Modifier = Modifier,
) {
    val data = remember(voteRaw) { VoteParser.parse(voteRaw) } ?: return
    var selected by remember(voteRaw) { mutableStateOf(setOf<String>()) }
    val scheme = MaterialTheme.colorScheme

    Surface(
        color = scheme.surfaceContainerHigh,
        shape = RoundedCornerShape(14.dp),
        modifier = modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(
                text = if (data.isMultiSelect) "投票（最多选 ${data.maxSelect} 项）" else "投票（单选）",
                fontWeight = FontWeight.SemiBold,
                fontSize = 14.sp,
            )
            for (option in data.options) {
                val fraction = if (data.totalVotes > 0) {
                    option.votes.toFloat() / data.totalVotes.toFloat()
                } else 0f
                val isSelected = selected.contains(option.id)
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .border(
                            width = 1.dp,
                            color = if (isSelected) scheme.primary else scheme.outlineVariant,
                            shape = RoundedCornerShape(8.dp),
                        )
                        .clickable(enabled = !data.done && !data.isClosed) {
                            selected = if (isSelected) {
                                selected - option.id
                            } else if (data.isMultiSelect) {
                                if (selected.size >= data.maxSelect) selected else selected + option.id
                            } else {
                                setOf(option.id)
                            }
                        }
                        .padding(10.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        if (data.isMultiSelect) {
                            Checkbox(
                                checked = isSelected,
                                onCheckedChange = null,
                                modifier = Modifier.size(22.dp),
                            )
                            Spacer(Modifier.width(6.dp))
                        }
                        Text(
                            text = option.title.ifEmpty { "选项 ${option.id}" },
                            fontSize = 14.sp,
                            modifier = Modifier.weight(1f),
                        )
                        Text(
                            text = "${option.votes} 票 · ${String.format("%.1f", data.percentOf(option))}%",
                            fontSize = 12.sp,
                            color = scheme.onSurfaceVariant,
                        )
                    }
                    Spacer(Modifier.height(6.dp))
                    LinearProgressIndicator(
                        progress = { fraction.coerceIn(0f, 1f) },
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(4.dp),
                    )
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = "共 ${data.totalVotes} 票 · ${data.totalVoters} 人参与" +
                        if (data.isClosed) " · 已结束" else "",
                    fontSize = 12.sp,
                    color = scheme.onSurfaceVariant,
                    modifier = Modifier.weight(1f),
                )
                Button(
                    onClick = {
                        if (selected.isNotEmpty()) {
                            onSubmitVotes(selected.toList())
                            selected = emptySet()
                        }
                    },
                    enabled = selected.isNotEmpty() && !data.done && !data.isClosed,
                ) {
                    Text(if (data.done) "已投票" else "提交投票")
                }
            }
        }
    }
}
