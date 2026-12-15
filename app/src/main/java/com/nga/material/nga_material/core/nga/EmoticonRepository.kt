package com.nga.material.nga_material.core.nga

/**
 * NGA 官方表情包映射表（迁移自 v1.1.22 emoticon_repository.dart）。
 * 基础地址固定为官方表情目录，提供分组列表与按表情码快速查表。
 */
object EmoticonRepository {
    const val BASE_URL = "https://img4.nga.cn/ngabbs/post/smile/"

    data class Emoticon(
        /** 规范化表情码，形如 "s:ac:喘" 或 "s:1"。 */
        val code: String,
        val url: String,
        /** 是否为经典小表情（默认组），决定渲染尺寸。 */
        val isClassic: Boolean,
    )

    data class EmoticonGroup(
        val name: String,
        val items: List<Emoticon>,
    )

    private data class GroupDef(
        val name: String,
        val prefix: String,
        val entries: List<Pair<String, String>>,
    )

    private val table = listOf(
        GroupDef(
            "默认", "",
            listOf(
                "1" to "smile.gif", "2" to "mrgreen.gif", "3" to "question.gif",
                "4" to "wink.gif", "5" to "redface.gif", "6" to "sad.gif",
                "7" to "cool.gif", "8" to "crazy.gif", "32" to "12.gif",
                "33" to "13.gif", "34" to "14.gif", "30" to "10.gif",
                "29" to "09.gif", "28" to "08.gif", "27" to "07.gif",
                "26" to "06.gif", "25" to "05.gif", "24" to "04.gif",
                "35" to "15.gif", "36" to "16.gif", "37" to "17.gif",
                "38" to "18.gif", "39" to "19.gif", "40" to "20.gif",
                "41" to "21.gif", "42" to "22.gif", "43" to "23.gif",
            ),
        ),
        GroupDef(
            "AC娘", "ac",
            listOf(
                "blink" to "ac0.png", "goodjob" to "ac1.png", "上" to "ac2.png",
                "中枪" to "ac3.png", "偷笑" to "ac4.png", "冷" to "ac5.png",
                "凌乱" to "ac6.png", "吓" to "ac8.png", "吻" to "ac9.png",
                "呆" to "ac10.png", "咦" to "ac11.png", "哦" to "ac12.png",
                "哭" to "ac13.png", "哭1" to "ac14.png", "哭笑" to "ac15.png",
                "喘" to "ac17.png", "心" to "ac23.png", "囧" to "ac21.png",
                "晕" to "ac33.png", "汗" to "ac34.png", "瞎" to "ac35.png",
                "羞" to "ac36.png", "羡慕" to "ac37.png", "委屈" to "ac22.png",
                "忧伤" to "ac24.png", "怒" to "ac25.png", "怕" to "ac26.png",
                "惊" to "ac27.png", "愁" to "ac28.png", "抓狂" to "ac29.png",
                "哼" to "ac16.png", "喷" to "ac18.png", "嘲笑" to "ac19.png",
                "嘲笑1" to "ac20.png", "抠鼻" to "ac30.png", "无语" to "ac32.png",
                "衰" to "ac40.png", "黑枪" to "ac44.png", "花痴" to "ac38.png",
                "闪光" to "ac43.png", "擦汗" to "ac31.png", "茶" to "ac39.png",
                "计划通" to "ac41.png", "反对" to "ac7.png", "赞同" to "ac42.png",
            ),
        ),
        GroupDef(
            "新AC娘", "a2",
            listOf(
                "goodjob" to "a2_02.png", "诶嘿" to "a2_05.png", "偷笑" to "a2_03.png",
                "怒" to "a2_04.png", "笑" to "a2_07.png", "那个…" to "a2_08.png",
                "哦嗬嗬嗬" to "a2_09.png", "舔" to "a2_10.png", "鬼脸" to "a2_14.png",
                "冷" to "a2_16.png", "大哭" to "a2_15.png", "哭" to "a2_17.png",
                "恨" to "a2_21.png", "中枪" to "a2_23.png", "囧" to "a2_24.png",
                "你看看你" to "a2_25.png", "doge" to "a2_27.png", "自戳双目" to "a2_28.png",
                "偷吃" to "a2_30.png", "冷笑" to "a2_31.png", "壁咚" to "a2_32.png",
                "不活了" to "a2_33.png", "不明觉厉" to "a2_36.png", "是在下输了" to "a2_51.png",
                "你为猴这么" to "a2_53.png", "干杯" to "a2_54.png", "干杯2" to "a2_55.png",
                "异议" to "a2_47.png", "认真" to "a2_48.png", "你已经死了" to "a2_45.png",
                "你这种人…" to "a2_49.png", "妮可妮可妮" to "a2_18.png", "惊" to "a2_19.png",
                "抢镜头" to "a2_52.png", "yes" to "a2_26.png", "有何贵干" to "a2_11.png",
                "病娇" to "a2_12.png", "lucky" to "a2_13.png", "poi" to "a2_20.png",
                "囧2" to "a2_22.png", "威吓" to "a2_42.png", "jojo立" to "a2_37.png",
                "jojo立2" to "a2_38.png", "jojo立3" to "a2_39.png", "jojo立4" to "a2_41.png",
                "jojo立5" to "a2_40.png",
            ),
        ),
        GroupDef(
            "NG娘", "ng",
            listOf(
                "呲牙笑" to "ng_1.png", "奸笑" to "ng_2.png", "问号" to "ng_3.png",
                "茶" to "ng_4.png", "笑指" to "ng_5.png", "燃尽" to "ng_6.png",
                "晕" to "ng_7.png", "扇笑" to "ng_8.png", "寄" to "ng_9.png",
                "别急" to "ng_10.png", "doge" to "ng_11.png", "丧" to "ng_12.png",
                "汗" to "ng_13.png", "叹气" to "ng_15.png", "吃饼" to "ng_16.png",
                "吃瓜" to "ng_17.png", "吐舌" to "ng_18.png", "哭" to "ng_19.png",
                "喘" to "ng_20.png", "心" to "ng_21.png", "喷" to "ng_22.png",
                "困" to "ng_24.png", "大哭" to "ng_25.png", "大惊" to "ng_26.png",
                "害怕" to "ng_27.png", "惊" to "ng_28.png", "暴怒" to "ng_30.png",
                "气愤" to "ng_31.png", "热" to "ng_32.png", "瓜不熟" to "ng_33.png",
                "瞎" to "ng_34.png", "色" to "ng_35.png", "斜眼" to "ng_37.png",
                "问号大" to "ng_38.png",
            ),
        ),
        GroupDef(
            "潘斯特", "pst",
            listOf(
                "举手" to "pt00.png", "亲" to "pt01.png", "偷笑" to "pt02.png",
                "傻眼" to "pt05.png", "兔子" to "pt07.png", "呆" to "pt09.png",
                "哭" to "pt14.png", "嘲笑" to "pt17.png", "开心" to "pt22.png",
                "怒" to "pt26.png", "惊吓" to "pt29.png", "斜眼" to "pt35.png",
                "晕" to "pt36.png", "汗" to "pt37.png", "看戏" to "pt47.png",
                "笑而不语" to "pt50.png", "脸红" to "pt54.png", "星星眼" to "pt57.png",
                "谢" to "pt58.png", "黑脸" to "pt63.png",
            ),
        ),
        GroupDef(
            "外域三人组", "dt",
            listOf(
                "ROLL" to "dt01.png", "上" to "dt02.png", "傲娇" to "dt03.png",
                "叉出去" to "dt04.png", "哭" to "dt07.png", "嘲笑" to "dt09.png",
                "心" to "dt10.png", "怒" to "dt11.png", "惊" to "dt14.png",
                "无语" to "dt16.png", "晕" to "dt19.png", "泪" to "dt22.png",
                "笑" to "dt25.png", "脸红" to "dt28.png", "药" to "dt29.png",
                "鄙视" to "dt31.png",
            ),
        ),
        GroupDef(
            "企鹅", "pg",
            listOf(
                "战斗力" to "pg01.png", "哈啤" to "pg02.png", "满分" to "pg03.png",
                "衰" to "pg04.png", "拒绝" to "pg05.png", "心" to "pg06.png",
                "严肃" to "pg07.png", "吃瓜" to "pg08.png", "嘣" to "pg09.png",
                "谢" to "pg12.png", "哭" to "pg13.png", "响指" to "pg14.png",
                "转身" to "pg15.png",
            ),
        ),
    )

    val groups: List<EmoticonGroup> = table.map { def ->
        EmoticonGroup(
            name = def.name,
            items = def.entries.map { (key, file) ->
                val code = if (def.prefix.isEmpty()) "s:$key" else "s:${def.prefix}:$key"
                Emoticon(code = code, url = BASE_URL + file, isClassic = def.prefix.isEmpty())
            },
        )
    }

    private val allEmoticons: List<Emoticon> = groups.flatMap { it.items }
    private val byCode: Map<String, Emoticon> = allEmoticons.associateBy { it.code }
    private val byUrl: Map<String, Emoticon> = allEmoticons.associateBy { it.url }

    /**
     * 按表情码查表。输入 "[s:ac:喘]" 或 "s:ac:喘" 均可命中。
     */
    fun findByCode(tag: String): Emoticon? {
        var code = tag.trim()
        if (code.startsWith("[s:") && code.endsWith("]")) {
            code = code.removePrefix("[").removeSuffix("]")
        }
        return byCode[code] ?: byCode[code.lowercase()]
    }

    /** 按图片 URL 反查，用于判断行内表情渲染尺寸。 */
    fun findByUrl(url: String): Emoticon? = byUrl[url] ?: byUrl[url.trim()]
}
