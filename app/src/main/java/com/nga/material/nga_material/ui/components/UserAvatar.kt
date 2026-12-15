package com.nga.material.nga_material.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import coil.request.ImageRequest
import com.nga.material.nga_material.core.nga.NgaHttpClient

/**
 * 统一头像组件：底层为按 UID 着色的首字圆徽，若 [avatarUrl] 非空则在其上层
 * 叠加真实头像；真实头像加载/解码失败时不绘制任何内容，自然露出底层圆徽。
 */
@Composable
fun UserAvatar(
    uid: String,
    name: String,
    avatarUrl: String?,
    size: Int,
    modifier: Modifier = Modifier,
    cornerRadius: Int? = null,
) {
    val palette = listOf(
        Color(0xFF8D6E63), Color(0xFF5C6BC0), Color(0xFF26A69A),
        Color(0xFFEF6C00), Color(0xFFAB47BC), Color(0xFF43A047),
    )
    val idx = (uid.hashCode() and 0x7fffffff) % palette.size
    val shape = if (cornerRadius != null) androidx.compose.foundation.shape.RoundedCornerShape(cornerRadius.dp) else CircleShape
    Box(
        modifier = modifier
            .size(size.dp)
            .clip(shape)
            .background(palette[idx]),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = name.take(1).ifBlank { "N" },
            color = Color.White,
            fontSize = (size * 0.45).sp,
            fontWeight = FontWeight.Bold,
        )
        if (!avatarUrl.isNullOrBlank()) {
            val context = LocalContext.current
            val normalized = remember(avatarUrl) {
                com.nga.material.nga_material.core.nga.NgaDomains.parseAvatarUrl(avatarUrl)
                    ?: normalizeImageUrl(avatarUrl)
            }
            val request = remember(normalized) {
                ImageRequest.Builder(context)
                    .data(normalized)
                    .addHeader("Referer", NgaHttpClient.IMAGE_REFERER)
                    .addHeader("User-Agent", NgaHttpClient.USER_AGENT)
                    .crossfade(true)
                    .build()
            }
            AsyncImage(
                model = request,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.matchParentSize().clip(shape),
            )
        }
    }
}
