package com.nga.material.nga_material.ui.components

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.InlineTextContent
import androidx.compose.foundation.text.appendInlineContent
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.Placeholder
import androidx.compose.ui.text.PlaceholderVerticalAlign
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.BaselineShift
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import coil.compose.AsyncImagePainter
import coil.compose.rememberAsyncImagePainter
import coil.request.ImageRequest
import coil.size.Size
import com.nga.material.nga_material.core.nga.BbBlock
import com.nga.material.nga_material.core.nga.BbCodeParser
import com.nga.material.nga_material.core.nga.BbParseContext
import com.nga.material.nga_material.core.nga.BbSpanType
import com.nga.material.nga_material.core.nga.BbTextAlign
import com.nga.material.nga_material.core.nga.EmoticonRepository
import com.nga.material.nga_material.core.nga.NgaCrypt
import com.nga.material.nga_material.core.nga.NgaHttpClient
import com.nga.material.nga_material.core.nga.VoteParser
import java.net.URLDecoder

@Composable
fun BbBlocksView(
    raw: String,
    fontScale: Double,
    lineHeightMult: Double,
    onOpenImage: (String) -> Unit,
    onOpenPid: (Int) -> Unit = {},
    onOpenTid: (Int) -> Unit = {},
    onOpenFid: (Int, Int) -> Unit = { _, _ -> },
    onOpenUser: (Int?, String?) -> Unit = { _, _ -> },
    onOpenUrl: ((String) -> Unit)? = null,
    parseContext: BbParseContext = BbParseContext(),
    compact: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    var dictPopup by remember { mutableStateOf<Pair<String, String>?>(null) }
    var dicePopup by remember { mutableStateOf<String?>(null) }

    val handleLink: (String) -> Unit = remember(context, onOpenImage, onOpenPid, onOpenTid, onOpenFid, onOpenUser, onOpenUrl) {
        { url ->
            val pidM = Regex("""[?&]pid=(\d+)""", RegexOption.IGNORE_CASE).find(url)
            val tidM = Regex("""[?&]tid=(\d+)""", RegexOption.IGNORE_CASE).find(url)
            val stidM = Regex("""[?&]stid=(-?\d+)""", RegexOption.IGNORE_CASE).find(url)
            val fidM = Regex("""[?&]fid=(-?\d+)""", RegexOption.IGNORE_CASE).find(url)
            val uidM = Regex("""nuke\.php\?[^#]*\buid=(\d+)""", RegexOption.IGNORE_CASE).find(url)
            val unameM = Regex("""nuke\.php\?[^#]*\busername=([^&#]+)""", RegexOption.IGNORE_CASE).find(url)
            val isImageUrl = Regex("""\.(?:png|jpe?g|gif|webp)(?:[?#].*)?$""", RegexOption.IGNORE_CASE).containsMatchIn(url)
            when {
                pidM != null -> pidM.groupValues[1].toIntOrNull()?.let(onOpenPid)
                tidM != null -> tidM.groupValues[1].toIntOrNull()?.let(onOpenTid)
                stidM != null -> stidM.groupValues[1].toIntOrNull()?.let { onOpenFid(it, 1) }
                fidM != null -> fidM.groupValues[1].toIntOrNull()?.let { onOpenFid(it, 0) }
                uidM != null -> onOpenUser(uidM.groupValues[1].toIntOrNull(), null)
                unameM != null -> {
                    val decoded = runCatching { URLDecoder.decode(unameM.groupValues[1], "UTF-8") }.getOrDefault(unameM.groupValues[1])
                    onOpenUser(null, decoded)
                }
                isImageUrl -> onOpenImage(normalizeImageUrl(url))
                onOpenUrl != null -> onOpenUrl(url)
                else -> runCatching {
                    context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                }
            }
        }
    }

    val blocks = remember(raw, parseContext) { BbCodeParser.parse(raw, parseContext) }
    Column(modifier = modifier, verticalArrangement = Arrangement.spacedBy(if (compact) 3.dp else 6.dp)) {
        if (blocks.isEmpty()) {
            if (raw.isNotBlank()) {
                Text(
                    text = raw.trim(),
                    fontSize = (15 * fontScale).sp,
                    lineHeight = (15 * fontScale * lineHeightMult).sp,
                )
            }
        } else {
            for (block in blocks) {
                BbBlockView(
                    block = block,
                    fontScale = if (compact) fontScale * 0.92 else fontScale,
                    lineHeightMult = lineHeightMult,
                    onOpenImage = onOpenImage,
                    onOpenPid = onOpenPid,
                    onOpenTid = onOpenTid,
                    onOpenLink = handleLink,
                    onShowDict = { term, def -> dictPopup = term to def },
                    onShowDice = { detail -> dicePopup = detail },
                    compact = compact,
                )
            }
        }
    }

    dictPopup?.let { (term, def) ->
        AlertDialog(
            onDismissRequest = { dictPopup = null },
            title = { Text("词条：$term") },
            text = { Text(def) },
            confirmButton = {
                TextButton(onClick = { dictPopup = null }) { Text("关闭") }
            },
        )
    }

    dicePopup?.let { detail ->
        AlertDialog(
            onDismissRequest = { dicePopup = null },
            title = { Text("投骰详情") },
            text = { Text(detail, fontFamily = FontFamily.Monospace) },
            confirmButton = {
                TextButton(onClick = { dicePopup = null }) { Text("关闭") }
            },
        )
    }
}

@Composable
private fun BbBlockView(
    block: BbBlock,
    fontScale: Double,
    lineHeightMult: Double,
    onOpenImage: (String) -> Unit,
    onOpenPid: (Int) -> Unit,
    onOpenTid: (Int) -> Unit,
    onOpenLink: (String) -> Unit,
    onShowDict: (String, String) -> Unit,
    onShowDice: (String) -> Unit,
    compact: Boolean,
) {
    val scheme = MaterialTheme.colorScheme
    when (block) {
        is BbBlock.Rich -> RichTextView(
            block = block,
            fontScale = fontScale,
            lineHeightMult = lineHeightMult,
            onOpenLink = onOpenLink,
            onShowDict = onShowDict,
            onShowDice = onShowDice,
        )

        is BbBlock.Image -> BbImageBlock(
            rawUrl = block.url,
            onOpenImage = onOpenImage,
        )

        is BbBlock.Divider -> {
            HorizontalDivider(
                thickness = 0.8.dp,
                color = scheme.outlineVariant,
                modifier = Modifier.padding(vertical = 4.dp),
            )
        }

        is BbBlock.Collapse -> {
            var expanded by remember(block) { mutableStateOf(false) }
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(scheme.surfaceContainerHigh)
                    .padding(10.dp),
            ) {
                Text(
                    text = (if (expanded) "▾ " else "▸ ") + block.title,
                    color = scheme.primary,
                    fontWeight = FontWeight.Medium,
                    fontSize = (14 * fontScale).sp,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { expanded = !expanded }
                        .padding(vertical = 2.dp),
                )
                if (expanded) {
                    Spacer(Modifier.height(6.dp))
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        for (child in block.blocks) {
                            BbBlockView(child, fontScale, lineHeightMult, onOpenImage, onOpenPid, onOpenTid, onOpenLink, onShowDict, onShowDice, compact)
                        }
                    }
                }
            }
        }

        is BbBlock.Album -> {
            Surface(
                color = scheme.surfaceContainerHigh,
                shape = RoundedCornerShape(10.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        text = "📷 ${block.title}",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = scheme.primary,
                    )
                    for (child in block.blocks) {
                        BbBlockView(child, fontScale, lineHeightMult, onOpenImage, onOpenPid, onOpenTid, onOpenLink, onShowDict, onShowDice, compact)
                    }
                }
            }
        }

        is BbBlock.Headline -> {
            Surface(
                color = scheme.surfaceContainerHigh,
                shape = RoundedCornerShape(10.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    for ((idx, itemBlocks) in block.items.withIndex()) {
                        if (idx > 0) HorizontalDivider(thickness = 0.5.dp, color = scheme.outlineVariant)
                        for (child in itemBlocks) {
                            BbBlockView(child, fontScale, lineHeightMult, onOpenImage, onOpenPid, onOpenTid, onOpenLink, onShowDict, onShowDice, compact)
                        }
                    }
                }
            }
        }

        is BbBlock.ListBlock -> {
            Column(
                modifier = Modifier.fillMaxWidth().padding(start = 6.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                block.items.forEachIndexed { idx, itemBlocks ->
                    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                        Text(
                            text = if (block.ordered) "${idx + 1}." else "•",
                            fontSize = (14.5 * fontScale).sp,
                            fontWeight = FontWeight.SemiBold,
                            color = scheme.onSurfaceVariant,
                            modifier = Modifier.padding(end = 6.dp),
                        )
                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            for (child in itemBlocks) {
                                BbBlockView(child, fontScale, lineHeightMult, onOpenImage, onOpenPid, onOpenTid, onOpenLink, onShowDict, onShowDice, compact)
                            }
                        }
                    }
                }
            }
        }

        is BbBlock.TableBlock -> {
            val scroll = rememberScrollState()
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(8.dp))
                    .then(
                        if (!block.noBorder) Modifier.border(0.8.dp, scheme.outlineVariant, RoundedCornerShape(8.dp))
                        else Modifier
                    )
                    .horizontalScroll(scroll),
            ) {
                Column(modifier = Modifier.width(IntrinsicSize.Max)) {
                    block.rows.forEachIndexed { rIdx, row ->
                        if (rIdx > 0 && !block.noBorder) {
                            HorizontalDivider(thickness = 0.6.dp, color = scheme.outlineVariant)
                        }
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .background(if (row.isHeader) scheme.surfaceContainerHighest else Color.Transparent),
                        ) {
                            row.cells.forEachIndexed { cIdx, cell ->
                                Box(
                                    modifier = Modifier
                                        .weight(cell.colSpan.toFloat())
                                        .widthIn(min = 72.dp)
                                        .then(
                                            if (cIdx > 0 && !block.noBorder) {
                                                Modifier.border(0.5.dp, scheme.outlineVariant.copy(alpha = 0.5f))
                                            } else Modifier
                                        )
                                        .padding(horizontal = 8.dp, vertical = 6.dp),
                                ) {
                                    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                        for (child in cell.blocks) {
                                            BbBlockView(child, fontScale * 0.92, lineHeightMult, onOpenImage, onOpenPid, onOpenTid, onOpenLink, onShowDict, onShowDice, compact = true)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        is BbBlock.Crypt -> {
            CryptCard(
                block = block,
                fontScale = fontScale,
                lineHeightMult = lineHeightMult,
                onOpenImage = onOpenImage,
                onOpenPid = onOpenPid,
                onOpenTid = onOpenTid,
                onOpenLink = onOpenLink,
                onShowDict = onShowDict,
                onShowDice = onShowDice,
                compact = compact,
            )
        }

        is BbBlock.Quote -> {
            QuoteBlockCard(
                block = block,
                fontScale = fontScale,
                lineHeightMult = lineHeightMult,
                onOpenImage = onOpenImage,
                onOpenPid = onOpenPid,
                onOpenTid = onOpenTid,
                onOpenLink = onOpenLink,
                onShowDict = onShowDict,
                onShowDice = onShowDice,
            )
        }

        is BbBlock.Code -> {
            Surface(
                color = scheme.surfaceContainerHighest,
                shape = RoundedCornerShape(8.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Box(modifier = Modifier.horizontalScroll(rememberScrollState())) {
                    Text(
                        text = block.text,
                        fontFamily = FontFamily.Monospace,
                        fontSize = (13 * fontScale).sp,
                        modifier = Modifier.padding(10.dp),
                    )
                }
            }
        }

        is BbBlock.Spoiler -> {
            var revealed by remember(block) { mutableStateOf(false) }
            if (revealed) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    for (child in block.blocks) {
                        BbBlockView(child, fontScale, lineHeightMult, onOpenImage, onOpenPid, onOpenTid, onOpenLink, onShowDict, onShowDice, compact)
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
private fun BbImageBlock(
    rawUrl: String,
    onOpenImage: (String) -> Unit,
) {
    val context = LocalContext.current
    val scheme = MaterialTheme.colorScheme
    val url = remember(rawUrl) { normalizeImageUrl(rawUrl) }
    var retryKey by remember(url) { mutableStateOf(0) }
    val request = remember(url, retryKey, context) {
        ImageRequest.Builder(context)
            .data(url)
            .size(Size.ORIGINAL)
            .addHeader("Referer", NgaHttpClient.IMAGE_REFERER)
            .addHeader("User-Agent", NgaHttpClient.USER_AGENT)
            .setParameter("retry", retryKey)
            .crossfade(true)
            .build()
    }
    val painter = rememberAsyncImagePainter(model = request)
    val state = painter.state

    when (state) {
        is AsyncImagePainter.State.Success -> {
            val size = painter.intrinsicSize
            val ratio = if (size.width > 0f && size.height > 0f && size.width.isFinite() && size.height.isFinite()) {
                (size.width / size.height).coerceIn(0.2f, 5f)
            } else {
                1.5f
            }
            Image(
                painter = painter,
                contentDescription = "帖子图片",
                contentScale = ContentScale.Fit,
                modifier = Modifier
                    .fillMaxWidth()
                    .aspectRatio(ratio)
                    .heightIn(max = 900.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(scheme.surfaceContainerLow)
                    .clickable { onOpenImage(url) },
            )
        }
        is AsyncImagePainter.State.Error -> {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(72.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(scheme.surfaceContainerLow)
                    .clickable { retryKey++ },
                contentAlignment = Alignment.Center,
            ) {
                Text("图片加载失败，点击重试", fontSize = 12.sp, color = scheme.error)
            }
        }
        else -> {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(110.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(scheme.surfaceContainerLow),
                contentAlignment = Alignment.Center,
            ) {
                CircularProgressIndicator(modifier = Modifier.size(24.dp), strokeWidth = 2.dp)
            }
        }
    }
}

@Composable
private fun QuoteBlockCard(
    block: BbBlock.Quote,
    fontScale: Double,
    lineHeightMult: Double,
    onOpenImage: (String) -> Unit,
    onOpenPid: (Int) -> Unit,
    onOpenTid: (Int) -> Unit,
    onOpenLink: (String) -> Unit,
    onShowDict: (String, String) -> Unit,
    onShowDice: (String) -> Unit,
) {
    val scheme = MaterialTheme.colorScheme
    val canJump = block.targetPid != null || block.targetTid != null
    val hasMultipleOrLong = remember(block) {
        if (block.blocks.size > 2) return@remember true
        val totalChars = block.blocks.filterIsInstance<BbBlock.Rich>().sumOf { it.text.length }
        val lineBreaks = block.blocks.filterIsInstance<BbBlock.Rich>().sumOf { r -> r.text.count { it == '\n' } }
        totalChars > 140 || lineBreaks >= 3
    }
    var expanded by remember(block) { mutableStateOf(false) }

    Surface(
        color = scheme.surfaceContainerHigh.copy(alpha = 0.72f),
        shape = RoundedCornerShape(10.dp),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Row(modifier = Modifier.padding(10.dp).height(IntrinsicSize.Min)) {
            Box(
                modifier = Modifier
                    .width(3.dp)
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(2.dp))
                    .background(scheme.primary),
            )
            Spacer(Modifier.width(9.dp))
            Column(modifier = Modifier.weight(1f)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    val headerText = buildString {
                        append(if (block.author.isNotBlank()) "引用 @${block.author}" else "引用")
                        if (!block.floor.isNullOrBlank()) append(" (${block.floor})")
                        if (block.isMainFloor) append(" · 主楼")
                        if (!block.date.isNullOrBlank()) append(" · ${block.date}")
                    }
                    Text(
                        text = headerText,
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = scheme.onSurfaceVariant,
                        modifier = Modifier.weight(1f),
                    )
                    if (canJump) {
                        Text(
                            text = "定位",
                            fontSize = 11.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = scheme.primary,
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .clickable {
                                    when {
                                        block.targetPid != null -> onOpenPid(block.targetPid)
                                        block.targetTid != null -> onOpenTid(block.targetTid)
                                    }
                                }
                                .padding(horizontal = 6.dp, vertical = 2.dp),
                        )
                    }
                }
                if (block.blocks.isNotEmpty()) {
                    Spacer(Modifier.height(4.dp))
                    val displayBlocks = if (!expanded && hasMultipleOrLong) {
                        val firstRich = block.blocks.firstOrNull() as? BbBlock.Rich
                        if (firstRich != null) {
                            val clipped = firstRich.text.lines().take(3).joinToString("\n").take(140)
                            listOf(firstRich.copy(text = if (clipped.length < firstRich.text.length) "$clipped…" else clipped))
                        } else {
                            block.blocks.take(1)
                        }
                    } else {
                        block.blocks
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        for (child in displayBlocks) {
                            BbBlockView(child, fontScale, lineHeightMult, onOpenImage, onOpenPid, onOpenTid, onOpenLink, onShowDict, onShowDice, compact = true)
                        }
                    }
                    if (hasMultipleOrLong) {
                        Spacer(Modifier.height(4.dp))
                        Text(
                            text = if (expanded) "收起引用 ▴" else "展开引用 ▾",
                            fontSize = 11.5.sp,
                            color = scheme.primary,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .clickable { expanded = !expanded }
                                .padding(vertical = 2.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun CryptCard(
    block: BbBlock.Crypt,
    fontScale: Double,
    lineHeightMult: Double,
    onOpenImage: (String) -> Unit,
    onOpenPid: (Int) -> Unit,
    onOpenTid: (Int) -> Unit,
    onOpenLink: (String) -> Unit,
    onShowDict: (String, String) -> Unit,
    onShowDice: (String) -> Unit,
    compact: Boolean,
) {
    val scheme = MaterialTheme.colorScheme
    var password by remember(block) { mutableStateOf("") }
    var decrypted by remember(block) { mutableStateOf<String?>(null) }
    var errorMsg by remember(block) { mutableStateOf<String?>(null) }

    Surface(
        color = scheme.surfaceContainerHigh,
        shape = RoundedCornerShape(10.dp),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(
                text = "🔐 加密内容",
                fontWeight = FontWeight.SemiBold,
                fontSize = 13.sp,
                color = scheme.primary,
            )
            if (decrypted != null) {
                val parsed = remember(decrypted) {
                    BbCodeParser.parse(
                        decrypted.orEmpty(),
                        BbParseContext(
                            authorId = block.authorId,
                            tid = block.tid,
                            pid = block.pid,
                            postDateTimestamp = block.postDateTimestamp,
                        ),
                    )
                }
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    for (child in parsed) {
                        BbBlockView(child, fontScale, lineHeightMult, onOpenImage, onOpenPid, onOpenTid, onOpenLink, onShowDict, onShowDice, compact)
                    }
                }
                OutlinedButton(onClick = { decrypted = null; password = "" }) {
                    Text("重新锁定")
                }
            } else {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    OutlinedTextField(
                        value = password,
                        onValueChange = { password = it; errorMsg = null },
                        placeholder = { Text("输入密码解密") },
                        singleLine = true,
                        modifier = Modifier.weight(1f),
                    )
                    Button(
                        enabled = password.isNotEmpty(),
                        onClick = {
                            val plain = NgaCrypt.decrypt(password, block.cipher)
                            if (plain.isNullOrEmpty()) {
                                errorMsg = "解密失败，请检查密码"
                            } else {
                                decrypted = plain
                                errorMsg = null
                            }
                        },
                    ) {
                        Text("解密")
                    }
                }
                if (errorMsg != null) {
                    Text(errorMsg ?: "", color = scheme.error, fontSize = 12.sp)
                }
            }
        }
    }
}

@Composable
private fun RichTextView(
    block: BbBlock.Rich,
    fontScale: Double,
    lineHeightMult: Double,
    onOpenLink: (String) -> Unit,
    onShowDict: (String, String) -> Unit,
    onShowDice: (String) -> Unit,
) {
    val scheme = MaterialTheme.colorScheme
    var spoilerRevealed by remember(block) { mutableStateOf(false) }

    val emoticonSpans = remember(block) { block.spans.filter { it.type == BbSpanType.EMOTICON } }
    val inlineContent = remember(emoticonSpans) {
        val map = LinkedHashMap<String, InlineTextContent>()
        emoticonSpans.forEach { span ->
            val emo = EmoticonRepository.findByUrl(span.value)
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
                val context = LocalContext.current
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

    val baseFontSize = if (block.isHeading) (17 * fontScale) else (15 * fontScale)
    val text = remember(block, scheme, spoilerRevealed) {
        buildAnnotatedString {
            val emoAt = HashMap<Int, String>()
            block.spans.forEach { span ->
                if (span.type == BbSpanType.EMOTICON) {
                    emoAt[span.start.coerceIn(0, block.text.length)] = span.value.ifEmpty { "0" }
                }
            }
            withStyle(
                SpanStyle(
                    color = scheme.onSurface,
                    fontWeight = if (block.isHeading) FontWeight.Bold else null,
                ),
            ) {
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
                when (span.type) {
                    BbSpanType.BOLD -> addStyle(SpanStyle(fontWeight = FontWeight.Bold), start, end)
                    BbSpanType.ITALIC -> addStyle(SpanStyle(fontStyle = FontStyle.Italic), start, end)
                    BbSpanType.UNDERLINE -> addStyle(SpanStyle(textDecoration = TextDecoration.Underline), start, end)
                    BbSpanType.STRIKE -> addStyle(SpanStyle(textDecoration = TextDecoration.LineThrough), start, end)
                    BbSpanType.SUP -> addStyle(
                        SpanStyle(fontSize = (baseFontSize * 0.75).sp, baselineShift = BaselineShift.Superscript),
                        start,
                        end,
                    )
                    BbSpanType.SUB -> addStyle(
                        SpanStyle(fontSize = (baseFontSize * 0.75).sp, baselineShift = BaselineShift.Subscript),
                        start,
                        end,
                    )
                    BbSpanType.COLOR -> {
                        val argb = BbCodeParser.colorValue(span.value)
                        addStyle(SpanStyle(color = if (argb != null) Color(argb) else scheme.primary), start, end)
                    }
                    BbSpanType.BG_COLOR -> {
                        val argb = BbCodeParser.colorValue(span.value)
                        if (argb != null) {
                            addStyle(SpanStyle(background = Color(argb), color = Color.White), start, end)
                        }
                    }
                    BbSpanType.FONT_SIZE -> {
                        val v = span.value.lowercase()
                        val scaled = when {
                            v.endsWith("%") -> v.removeSuffix("%").toDoubleOrNull()?.let { (it / 100.0).coerceIn(0.6, 2.5) }
                            v.endsWith("px") -> v.removeSuffix("px").toDoubleOrNull()?.let { (it / 15.0).coerceIn(0.65, 2.5) }
                            else -> v.toDoubleOrNull()?.let { if (it > 8) (it / 15.0) else it }?.coerceIn(0.65, 2.5)
                        }
                        if (scaled != null) {
                            addStyle(SpanStyle(fontSize = (baseFontSize * scaled).sp), start, end)
                        }
                    }
                    BbSpanType.LINK -> {
                        addStyle(
                            SpanStyle(color = scheme.primary, textDecoration = TextDecoration.Underline),
                            start,
                            end,
                        )
                        addLink(
                            LinkAnnotation.Clickable(
                                tag = span.value,
                                linkInteractionListener = { onOpenLink(span.value) },
                            ),
                            start,
                            end,
                        )
                    }
                    BbSpanType.DICT -> {
                        val parts = span.value.split('\u0000', limit = 2)
                        val term = parts.getOrElse(0) { "" }
                        val def = parts.getOrElse(1) { "" }
                        addStyle(
                            SpanStyle(
                                color = scheme.primary,
                                fontWeight = FontWeight.Medium,
                                textDecoration = TextDecoration.Underline,
                            ),
                            start,
                            end,
                        )
                        addLink(
                            LinkAnnotation.Clickable(
                                tag = "dict:$term",
                                linkInteractionListener = { onShowDict(term, def) },
                            ),
                            start,
                            end,
                        )
                    }
                    BbSpanType.DICE -> {
                        addStyle(
                            SpanStyle(
                                fontFamily = FontFamily.Monospace,
                                background = scheme.primaryContainer,
                                color = scheme.onPrimaryContainer,
                            ),
                            start,
                            end,
                        )
                        addLink(
                            LinkAnnotation.Clickable(
                                tag = "dice:${span.value}",
                                linkInteractionListener = { onShowDice(span.value) },
                            ),
                            start,
                            end,
                        )
                    }
                    BbSpanType.SPOILER -> {
                        addStyle(
                            if (spoilerRevealed) {
                                SpanStyle(background = scheme.surfaceContainerHighest, color = scheme.onSurface)
                            } else {
                                SpanStyle(background = Color.Black, color = Color.Black)
                            },
                            start,
                            end,
                        )
                        addLink(
                            LinkAnnotation.Clickable(
                                tag = "spoiler",
                                linkInteractionListener = { spoilerRevealed = !spoilerRevealed },
                            ),
                            start,
                            end,
                        )
                    }
                    BbSpanType.EMOTICON -> Unit
                }
            }
        }
    }

    val composeAlign = when (block.textAlign) {
        BbTextAlign.START -> TextAlign.Start
        BbTextAlign.CENTER -> TextAlign.Center
        BbTextAlign.END -> TextAlign.End
    }

    Text(
        text = text,
        inlineContent = inlineContent,
        fontSize = baseFontSize.sp,
        lineHeight = (baseFontSize * lineHeightMult).sp,
        textAlign = composeAlign,
        modifier = Modifier.fillMaxWidth().padding(top = if (block.isHeading) 4.dp else 0.dp),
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
