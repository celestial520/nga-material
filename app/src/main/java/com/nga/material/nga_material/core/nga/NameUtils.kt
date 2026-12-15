package com.nga.material.nga_material.core.nga

import java.net.URLDecoder

/** 用户名/匿名名解码纯函数，供 JVM 单测与 UI/Repository 共用。 */
object NameUtils {

    /**
     * 解码 Cookie 中的 URL 编码用户名（GB18030 优先，UTF-8 回退）。
     * 用户名中的 '+' 先转义为 %2B，避免 URLDecoder 误转成空格。
     */
    fun decodeCookieUsername(raw: String): String {
        if (raw.isEmpty() || !raw.contains('%')) return raw.trim()
        val safe = raw.replace("+", "%2B")
        val gb = runCatching { URLDecoder.decode(safe, "GB18030") }.getOrNull()
        if (gb != null && !gb.contains('\uFFFD')) return gb
        val utf8 = runCatching { URLDecoder.decode(safe, "UTF-8") }.getOrNull()
        if (utf8 != null && !utf8.contains('\uFFFD')) return utf8
        return raw.trim()
    }

    /** 空名显示「匿名用户」；#anony_ 匿名串按 NGA 规则解码成可读汉字名。 */
    fun formatDisplayName(username: String?): String {
        if (username.isNullOrEmpty()) return "匿名用户"
        if (!username.startsWith("#anony_") || username.length < 18) return username

        val prefix = "甲乙丙丁戊己庚辛壬癸子丑寅卯辰巳午未申酉戌亥"
        val suffix = "王李张刘陈杨黄吴赵周徐孙马朱胡林郭何高罗郑梁谢宋唐许邓冯韩曹曾彭萧蔡潘田董袁于余叶蒋杜苏魏程吕丁沈任姚卢傅钟姜崔谭廖范汪陆金石戴贾韦夏邱方侯邹熊孟秦白江阎薛尹段雷黎史龙陶贺顾毛郝龚邵万钱严赖覃洪武莫孔汤向常温康施文牛樊葛邢安齐易乔伍庞颜倪庄聂章鲁岳翟殷詹申欧耿关兰焦俞左柳甘祝包宁尚符舒阮柯纪梅童凌毕单季裴霍涂成苗谷盛曲翁冉骆蓝路游辛靳管柴蒙鲍华喻祁蒲房滕屈饶解牟艾尤阳时穆农司卓古吉缪简车项连芦麦褚娄窦戚岑景党宫费卜冷晏席卫米柏宗瞿桂全佟应臧闵苟邬边卞姬师和仇栾隋商刁沙荣巫寇桑郎甄丛仲虞敖巩明佘池查麻苑迟邝"
        val buffer = StringBuilder()
        var i = 6
        for (j in 0..5) {
            runCatching {
                if (j == 0 || j == 3) {
                    val parsed = username.substring(i + 1, i + 2).toInt(16)
                    val pos = parsed.coerceIn(0, prefix.length - 1)
                    buffer.append(prefix[pos])
                } else {
                    val parsed = username.substring(i, i + 2).toInt(16)
                    val pos = parsed.coerceIn(0, suffix.length - 1)
                    buffer.append(suffix[pos])
                }
            }.onFailure { return username }
            i += 2
        }
        return buffer.toString()
    }
}
