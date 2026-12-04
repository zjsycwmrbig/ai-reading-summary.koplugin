local _ = require("gettext")

return {
    fullname = _("AI 阅读总结"),
    description = _([[
使用 DeepSeek 总结当前章节或前后章节，以纯文本空行和缩进排版，并把结果保存到本书笔记。

仅支持 KOReader 能稳定抽取文本且带目录的重排文档。]]),
}
