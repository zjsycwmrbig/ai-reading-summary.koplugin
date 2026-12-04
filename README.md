# AI 阅读总结

一个 KOReader/Kindle 插件，使用 DeepSeek 总结当前章节或前后章节，并把结果保存到本书笔记。

## 特点

- 当前章、前后各 1 章、前后各 2 章和自定义范围；
- 剧情回顾、人物关系、伏笔线索三种提示词；
- 使用 `deepseek-flash`，默认关闭 thinking；
- 请求异步执行，不阻塞阅读界面；
- 记录输入、输出、总 token、缓存命中和缓存未命中；
- 总结同时保存为纯文本侧车文件和 KOReader 页面书签笔记；
- 重复总结相同章节时先提示，5 分钟内再次发起会继续总结；
- 总结过程中只显示短时通知，并展示总结范围、章节数和批次进度；阅读保持可操作，完成后自动打开总结；
- 原文引用按顺序生成，打开最近总结时会尝试定位到当前章节最近的引用；人物介绍不附引用；
- 开启引用时如果模型漏掉全部引用，会自动补一次引用并保持原总结正文不变；
- 不使用 Markdown，通过空行、全角空格缩进、编号和短标题排版。

## 支持范围

第一版只支持：

- KOReader `crengine` 可重排文档；
- 有可用目录的 EPUB、TXT 或可重排 HTML；
- 单次最多前后各 5 章；
- 默认最多发送 60,000 个正文字符。

扫描 PDF、图片漫画和无目录文档不在第一版目标内。

## 安装

将目录放到：

```text
koreader/plugins/ai-reading-summary.koplugin/
```

重启 KOReader，在阅读界面打开“AI 阅读总结”。

## API Key

在“设置 → DeepSeek API Key”中填写。密钥写入：

```text
koreader/settings/ai_reading_summary.key
```

并设置为 `0600`。密钥不会写入总结、用量记录或日志。

## 笔记文件

每次总结保存到本书 `.sdr`：

```text
book.epub.sdr/ai_summaries/
  20261204-190000_plot_第3章_第5章.txt
  index.json
```

同时在当前阅读位置写入一条纯文本页面书签笔记。插件菜单中的“查看本书 AI 总结”可以直接打开全部历史。

## 用量

本机累计用量保存到：

```text
koreader/settings/ai_reading_summary_usage.json
```

包含请求次数、prompt tokens、completion tokens、总 tokens、缓存命中和缓存未命中。

## 隐私

插件只发送用户选择的章节正文及提示词。不会上传整本书，也不会把 API Key 放进请求之外的文件。
