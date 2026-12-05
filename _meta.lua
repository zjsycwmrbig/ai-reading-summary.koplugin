local _ = require("gettext")

return {
    fullname = _("AI 阅读总结"),
    description = _([[
使用 DeepSeek 总结当前章节或前后章节，支持浮窗分页阅读、原文页码跳转与前置总结背景衔接，并把结果保存到本书笔记。

仅支持 KOReader 能稳定抽取文本的重排文档（带目录或“第 N 章”标题）。]]),
}
