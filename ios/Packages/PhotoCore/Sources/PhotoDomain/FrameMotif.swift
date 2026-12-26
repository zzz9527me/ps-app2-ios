// Persist stable identifiers so localized names and ordering can change independently.
public enum FrameMotif: String, Codable, CaseIterable, Sendable {
    case shutter, split, ruler, target, time
    case dots, strip, chips, fade, tones
    case ink, tape, pocket, lace, tiny
    case negative, subtitles, slate, burn, vhs
    case glass, prism, bokeh, echo, mirror
    case wood, bronze, mat, deco, linen
    case lavender, rose, citrus, autumn, daisy
    case coast, trail, plane, stamp, atlas
    case news, cover, poster, wall, vinyl
    case grid, letter, heart, stars, holiday

    public var catalog: (group: String, name: String, keywords: String) {
        switch self {
        case .shutter: ("相机", "光圈手记", "机型曝光 EXIF 参数 水印 快门")
        case .split: ("相机", "黑白双栏", "机身参数 EXIF 品牌")
        case .ruler: ("相机", "焦段刻度", "EXIF 侧边栏 尺子")
        case .target: ("相机", "红点对焦", "相机取景器 胶卷")
        case .time: ("相机", "数码日期", "时间戳 日期 CCD")
        case .dots: ("取色", "五色圆点", "色卡 波点")
        case .strip: ("取色", "流动色带", "色卡 色块")
        case .chips: ("取色", "纵向色票", "色卡 侧栏")
        case .fade: ("取色", "暮光渐层", "色卡 渐变")
        case .tones: ("取色", "调色标本", "色卡 色环")
        case .ink: ("拍立得", "手写拍立得", "复古 签名 留白")
        case .tape: ("拍立得", "胶带时光", "拼贴 手账")
        case .pocket: ("拍立得", "口袋相纸", "四角相簿 相册")
        case .lace: ("拍立得", "邮票白边", "花边 邮戳")
        case .tiny: ("拍立得", "连拍小样", "大头贴 多格 拼贴")
        case .negative: ("银幕", "竖版底片", "胶片 齿孔")
        case .subtitles: ("银幕", "电影对白", "电影字幕 宽银幕")
        case .slate: ("银幕", "开机场记", "场记板 电影 胶片")
        case .burn: ("银幕", "漏光暗房", "胶片 复古 光晕")
        case .vhs: ("银幕", "录像回放", "VHS 电视 录像带")
        case .glass: ("氛围", "磨砂玻璃", "模糊 毛玻璃 虚化")
        case .prism: ("氛围", "棱镜折光", "模糊 光影 镜面")
        case .bokeh: ("氛围", "散景灯海", "模糊 光斑 夜景")
        case .echo: ("氛围", "层叠回声", "模糊 叠片")
        case .mirror: ("氛围", "湖面倒影", "镜像 反射 水面")
        case .wood: ("装裱", "胡桃木框", "木纹 画框")
        case .bronze: ("装裱", "黄铜浮雕", "铜框 金属 复古")
        case .mat: ("装裱", "美术馆", "卡纸 白边 画廊")
        case .deco: ("装裱", "鎏金几何", "装饰艺术 金线")
        case .linen: ("装裱", "亚麻画布", "装裱 织物 画框")
        case .lavender: ("花园", "薰衣草信", "紫色 花朵 植物")
        case .rose: ("花园", "玫瑰花笺", "玫瑰 花朵 情人节")
        case .citrus: ("花园", "柠檬假日", "水果 夏日")
        case .autumn: ("花园", "秋日红叶", "秋叶 枫叶")
        case .daisy: ("花园", "雏菊花环", "春天 鲜花 花朵")
        case .coast: ("旅行", "海边日落", "海滩 波浪")
        case .trail: ("旅行", "远山小径", "山脉 森林 户外")
        case .plane: ("旅行", "登机票根", "旅行 机票 飞机")
        case .stamp: ("旅行", "漫游邮戳", "明信片 邮票")
        case .atlas: ("旅行", "地图坐标", "地图 罗盘")
        case .news: ("刊物", "晨间画报", "报纸 标题")
        case .cover: ("刊物", "风格封面", "杂志 条码")
        case .poster: ("刊物", "黑白海报", "文字 极简")
        case .wall: ("刊物", "街头展映", "海报 撕纸")
        case .vinyl: ("刊物", "黑胶唱片", "音乐 唱片 专辑")
        case .grid: ("手账", "方格笔记", "方眼纸 手帐")
        case .letter: ("手账", "打字机", "信纸 复古")
        case .heart: ("手账", "心动来信", "爱心 情人节")
        case .stars: ("手账", "星空许愿", "星星 月亮 夜空")
        case .holiday: ("手账", "冬日礼物", "新年 圣诞 雪花")
        }
    }
}
