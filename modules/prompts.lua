local Prompts = {}

Prompts.DEFAULT_STYLE = "plot"

Prompts.STYLES = {
    {
        id = "plot",
        label = "剧情回顾",
        max_tokens = 1700,
        instruction = [[
请写一份适合中断阅读后恢复上下文的剧情回顾。

严格使用下面的纯文本结构：

一句话回顾

　　用不超过 60 个汉字概括范围内容。

重点事件

　　1. 按因果顺序写关键事件。
　　2. 每条尽量控制在一至三行。
　　3. 不要逐章平均分配篇幅。
　　4. 对影响后续剧情的转折、决定和未解线索，用【重点：核心短语】标出，每章控制在 3-6 处。

人物与关系

　　人物名
　　　　写本章范围内的目标、认知或关系变化。
　　　　重要变化后附上符合原文顺序的逐字引用标记。

后续关注

　　只简短列出仍未解决、且会影响后续阅读的线索。]],
    },
    {
        id = "characters",
        label = "人物关系",
        max_tokens = 1700,
        instruction = [[
请重点总结人物状态和关系变化。

严格使用下面的纯文本结构：

人物关系概览

　　用不超过 80 个汉字概括这几章的人物关系变化。

主要人物

　　人物名
　　　　之前：写进入本范围前的状态。
　　　　之后：写本范围结束时的状态。
　　　　关键变化：只写有文本依据的变化。

关系变化

　　1. 写出双方姓名以及关系发生了什么变化。
　　2. 不确定的内容明确写“未交代”。
　　3. 对关键关系转折用【重点：核心短语】标出，每章控制在 3-6 处。
　　4. 每项变化尽可能附上能直接支持判断的逐字引用标记。

仍待观察

　　1. 列出下一阶段最值得关注的关系或冲突。]],
    },
    {
        id = "clues",
        label = "伏笔线索",
        max_tokens = 1700,
        instruction = [[
请重点整理剧情线索、信息差和伏笔。

严格使用下面的纯文本结构：

核心信息

　　用不超过 80 个汉字概括本范围最重要的信息变化。

已经确认

　　1. 只写原文已经明确揭示的事实。

仍被隐瞒

　　1. 写谁隐瞒了什么，或者读者仍不知道什么。

伏笔与回收

　　已回收
　　　　1. 列出本范围中已经得到解释的线索。

　　尚未回收
　　　　1. 列出仍需继续追踪的线索。
　　　　2. 每条线索附上能定位原文的逐字引用标记。

继续阅读时注意

　　用 2-4 条短句提醒读者接下来最值得关注的细节，并用【重点：核心线索】标出核心短语。]],
    },
}

local SYSTEM_PROMPT = [[
你是一个严谨的中文小说阅读助手。

只根据用户提供的章节文本总结，不补充外部知识，不猜测提供范围之外的情节。
人物使用原文姓名；如果文本没有交代清楚，明确写“未交代”。
严格区分已发生事件、人物推测和叙事伏笔。
不要逐句复述原文，不连续引用超过 12 个汉字。
对真正影响人物、因果、转折或后续悬念的重点，用【重点：核心短语】标记。每章通常标记 3-6 处，不要整句或整段标记，也不要标记普通叙述。
严格按照原文发生的先后顺序组织事件、人物变化和线索，不得倒叙拼接或把后文信息提前到前文。
分批输入时，必须保持所有批次共同构成的原文顺序，只总结当前批次，不复述前批内容。

输出必须是纯文本：
- 不使用 Markdown；
- 不使用井号、星号、下划线、反引号或反斜杠做格式；允许使用【重点：…】和【原文：…】两种约定标记；
- 不使用 HTML 标签；
- 不使用代码块；
- 不使用表格；
- 不输出 JSON。

通过短标题、全角空格缩进、编号和空行形成层次。
每个板块之间保留一个空行，段落使用两个全角空格“　　”缩进。
重点内容通过独立成段、编号或单独短行体现，不要使用粗体或下划线。
]]

function Prompts.get_style(id)
    for _i, style in ipairs(Prompts.STYLES) do
        if style.id == id then return style end
    end
    return Prompts.STYLES[1]
end

local CITE_INSTRUCTION = [[

原文定位要求：
在每条关键事件、线索或结论的末尾，附上一个定位标记，格式严格为：【原文：从所给正文中逐字摘抄的 6 到 12 个汉字】
摘抄必须与正文完全一致，不得改写、省略或加省略号。摘录在正文中出现的位置必须对应这条总结的先后顺序，引用较早原文的总结项必须排在引用较晚原文的总结项之前。
只从当前批次正文摘录，不得引用前批总结或其他批次的内容。若一条总结没有可靠的逐字引用，不得为它编造定位标记。
没有把握逐字摘抄时，不要附原文标记。重点标记与原文定位标记用途不同，不得互相替代。]]

-- opts: { cite = bool, batch = { index, total, prior } }
function Prompts.build_messages(style, range_label, chapter_text, opts)
    opts = opts or {}
    local head = string.format("阅读范围：%s", range_label)
    local batch = opts.batch
    if batch and batch.total > 1 then
        head = head .. string.format("\n本次是分批总结的第 %d 批，共 %d 批。", batch.index, batch.total)
        if batch.prior and batch.prior ~= "" then
            head = head .. "\n\n前面批次的总结（仅用于衔接人物和线索，不要重复其内容）：\n" .. batch.prior
        end
        head = head .. "\n\n请只总结下面这一批章节，并延续前文的人物称呼。"
    end
    local user = string.format(
        "%s\n\n下面是需要总结的章节正文：\n\n%s\n\n%s%s",
        head,
        chapter_text,
        style.instruction,
        opts.cite and CITE_INSTRUCTION or ""
    )
    return {
        { role = "system", content = SYSTEM_PROMPT },
        { role = "user", content = user },
    }
end

return Prompts
