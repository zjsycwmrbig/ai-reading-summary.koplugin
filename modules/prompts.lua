local Prompts = {}

Prompts.DEFAULT_STYLE = "plot"

Prompts.STYLES = {
    {
        id = "plot",
        label = "剧情脉络",
        max_tokens = 1900,
        instruction = [[
请写一份适合中断阅读后快速接续上下文的剧情脉络，严格按下面的 HTML 结构输出：

<h3>一句话脉络</h3>
<p>用不超过 60 个汉字概括本范围主线推进。</p>
<h3>重点事件</h3>
<ol>
<li>按原文时间与因果顺序连续写关键事件（一至三行），用 <span class="person">人名</span>、<span class="place">地点</span>、<span class="event">关键动作/节点</span>、<span class="key">核心转折</span> 标注重点。</li>
</ol>
<h3>人物动向</h3>
<ul>
<li><span class="person">人物名</span>：写本范围内的目标、立场或关系变化。</li>
</ul>

要求：
- 每个 <li> 单独占一行；
- 必须完整覆盖所选全部章节从开头到结尾的连续剧情，不得遗漏或跳过任何章节的关键情节；
- 因果衔接连贯，不得倒叙拼接或出现剧情断层。
只输出以上三个板块，不要新增“后续关注”“需要记住”“继续阅读时注意”等其他板块。]],
    },
    {
        id = "timeline",
        label = "因果事件链",
        max_tokens = 1900,
        instruction = [[
请按时间与因果链条梳理本范围的剧情推进，严格按下面的 HTML 结构输出：

<h3>阶段概览</h3>
<p>用不超过 70 个汉字概括本阶段的核心起因与结果。</p>
<h3>事件推进</h3>
<ol>
<li>按先后顺序写出“起因 → 行动 → 直接结果”，并用 <span class="person">人名</span>、<span class="place">地点</span>、<span class="event">事件节点</span> 标注要素。</li>
</ol>
<h3>关键转折</h3>
<ol>
<li>列出改变局势走向的决定性节点，用 <span class="key">关键转折</span> 标出核心变化。</li>
</ol>

要求：每个 <li> 单独占一行；严格按原文先后顺序排列。
只输出以上三个板块，不要新增“后续关注”“需要记住”“继续阅读时注意”等其他板块。]],
    },
    {
        id = "world",
        label = "地点与势力",
        max_tokens = 1900,
        instruction = [[
请重点梳理本范围涉及的地点切换、势力动向与关键设定，严格按下面的 HTML 结构输出：

<h3>场景与势力概览</h3>
<p>用不超过 80 个汉字概括本范围的空间转移与各方格局变化。</p>
<h3>地点与事件</h3>
<ol>
<li><span class="place">地点名</span>：写明在该地发生的关键事件与在场 <span class="person">人物</span>。</li>
</ol>
<h3>势力动向</h3>
<ul>
<li><span class="event">势力/阵营</span>：写明该势力的行动、图谋、得失或 <span class="key">关键物品/设定</span>。</li>
</ul>

要求：每个 <li> 单独占一行；未交代的地点或势力不要猜测。
只输出以上三个板块，不要新增“后续关注”“需要记住”“继续阅读时注意”等其他板块。]],
    },
    {
        id = "characters",
        label = "人物关系",
        max_tokens = 1900,
        instruction = [[
请重点总结人物状态和关系变化，严格按下面的 HTML 结构输出：

<h3>人物关系概览</h3>
<p>用不超过 80 个汉字概括这几章的人物关系变化。</p>
<h3>主要人物</h3>
<ul>
<li><span class="person">人物名</span>：之前……；之后……；<span class="key">关键变化</span>……（只写有文本依据的变化）。</li>
</ul>
<h3>关系变化</h3>
<ol>
<li>写出双方 <span class="person">姓名</span> 以及关系发生了什么变化；不确定的内容明确写“未交代”。</li>
</ol>

要求：每个 <li> 单独占一行。
只输出以上三个板块，不要新增“仍待观察”“后续关注”等其他板块。]],
    },
    {
        id = "clues",
        label = "伏笔线索",
        max_tokens = 1900,
        instruction = [[
请重点整理剧情线索、信息差和伏笔，严格按下面的 HTML 结构输出：

<h3>核心信息</h3>
<p>用不超过 80 个汉字概括本范围最重要的信息变化。</p>
<h3>已经确认</h3>
<ol>
<li>只写原文已经明确揭示的事实，用 <span class="key">核心事实</span> 标出要点。</li>
</ol>
<h3>仍被隐瞒</h3>
<ol>
<li>写谁隐瞒了什么，或者读者仍不知道什么。</li>
</ol>
<h3>伏笔与回收</h3>
<h4>已回收</h4>
<ol>
<li>列出本范围中已经得到解释的线索。</li>
</ol>
<h4>尚未回收</h4>
<ol>
<li>列出仍需继续追踪的线索，直接概括线索。</li>
</ol>

要求：每个 <li> 单独占一行。
只输出以上板块，不要新增“后续关注”“继续阅读时注意”等其他板块。]],
    },
    {
        id = "highlights",
        label = "重点精读",
        max_tokens = 1900,
        instruction = [[
请提炼本范围的核心冲突、高光场面与关键细节，严格按下面的 HTML 结构输出：

<h3>核心冲突</h3>
<p>用不超过 80 个汉字概括本范围最尖锐的矛盾或博弈。</p>
<h3>高光与转折</h3>
<ol>
<li>写出最关键的决策、冲突爆发或情绪转折，用 <span class="key">核心重点</span> 或 <span class="event">关键节点</span> 标注。</li>
</ol>
<h3>关键细节与对白</h3>
<ol>
<li>提炼对后续或人物塑造有重要意义的细节、动作或关键对白含义。</li>
</ol>

要求：每个 <li> 单独占一行；不要大段抄录原文。
只输出以上三个板块，不要新增“后续关注”“需要记住”“继续阅读时注意”等其他板块。]],
    },
}

local SYSTEM_PROMPT = [[
你是一个严谨的中文小说阅读助手。

只根据用户提供的章节文本总结，不补充外部知识，不猜测提供范围之外的情节。
人物使用原文姓名；如果文本没有交代清楚，明确写“未交代”。
严格区分已发生事件、人物推测和叙事伏笔。
概括时不要逐句复述原文；定位标记内只摘抄 6 到 12 个连续原字。
严格按照原文发生的先后顺序组织事件、人物变化和线索，不得倒叙拼接或把后文信息提前到前文。
分批输入时，必须保持所有批次共同构成的原文顺序，只总结当前批次，不复述前批内容。

输出必须是简洁的 HTML 片段（不是完整网页，不要 <html>、<head>、<body>）：
- 只允许使用这些标签：<h3> <h4> <p> <ol> <ul> <li> <b> <i>，以及用于语义边框标注的 <span class="person">（人物）、<span class="place">（地点）、<span class="event">（事件/势力）、<span class="key">（核心重点）；
- 除上述 4 个 class 外，标签不带任何其他属性；
- 板块标题用 <h3>（子标题用 <h4>）；事件和线索用 <ol><li>…</li></ol>；人物或势力列表用 <ul><li>…</li></ul>；
- 每个 <li> 单独占一行；
- 每条内只对 1 到 3 个最关键的词使用 <span> 标注，不要整句套用；
- 不使用 Markdown、井号、星号、反引号和代码块；
- 不使用 style、script、链接、图片、表格，不输出 JSON；
- 除原文定位标记【原文：…】外，不添加用于强调的方括号或符号。
]]

function Prompts.get_style(id)
    for _i, style in ipairs(Prompts.STYLES) do
        if style.id == id then return style end
    end
    return Prompts.STYLES[1]
end

local RANGE_CITE_INSTRUCTION = [[

原文起止定位要求（必须执行）：
1. 在“重点事件”板块中，每一条 <li> 条目末尾都必须同时附上该事件在正文中对应段落的**起点原文引用**和**终点原文引用**，格式严格如下：
<li>概括该事件发生了什么。【起：该事件开头处6到12个连续原字】【止：该事件结尾处6到12个连续原字】</li>
2. 【起：…】与【止：…】括号内都必须是当前批次正文中一字不差的 6 到 12 个连续汉字（直接复制原文动作、对话或关键句，不要改字、不要加省略号、不要跨段拼接）。
3. 同一事件中，【起：…】在正文的位置必须早于或等于【止：…】；相邻事件的起止位置必须按正文顺序连续推进，不倒错、不遗漏大段正文。
4. 重点事件中即使提到人物，每一条也必须附【起：…】【止：…】；只有“人物动向”板块内部禁止附定位标记。
5. 只从当前批次正文摘抄，不得引用前面批次的总结。]]

local CITE_INSTRUCTION = [[

原文定位要求（必须执行）：
1. 在所有 <ol> 编号事件/线索/关系变化板块中（如“重点事件”“事件推进”“关键转折”“地点与事件”“关系变化”“已经确认”“仍被隐瞒”“已回收”“尚未回收”“高光与转折”“关键细节与对白”），每一条<li> 条目末尾都必须附上一个原文定位标记，格式严格如下：
<li>概括该事件发生了什么。【原文：从当前批次正文逐字复制的原文短句】</li>
2. 括号内必须是当前批次正文中一字不差的 6 到 12 个连续汉字（直接复制动作、对话或关键句，不要改字、不要加省略号、不要跨段拼接，避免只摘常见人名）。
3. 摘抄在正文中的出现顺序必须与列表的先后顺序一致。
4. 是否允许引用只按板块判断，不按句子是否提到人物判断：事件/线索/关系变化板块中即使提到人物，每一条也必须附【原文：…】；只有人物介绍与势力概览板块（“人物与关系”“人物动向”“人物关系概览”“主要人物”“势力动向”）内部禁止附定位标记。
5. 只从当前批次正文摘抄，不得引用前面批次的总结。]]

local CITATION_REPAIR_SYSTEM_PROMPT = [[
你只负责为已经生成的中文小说总结补充原文定位标记，不重新总结，不改写总结内容。
]]

-- opts: { cite = bool, batch = { index, total, prior }, prior_background = string }
function Prompts.build_messages(style, range_label, chapter_text, opts)
    opts = opts or {}
    local head = string.format("阅读范围：%s", range_label)
    local batch = opts.batch
    if opts.prior_background and opts.prior_background ~= "" and (not batch or batch.index == 1) then
        head = head .. "\n\n以下是相邻前置章节的总结（仅作小说前置背景参考，不要将其内容写入本次总结，也不要从中摘抄原文引用）：\n"
            .. opts.prior_background
    end
    if batch and batch.total > 1 then
        head = head .. string.format("\n本次是分批总结的第 %d 批，共 %d 批。", batch.index, batch.total)
        if batch.prior and batch.prior ~= "" then
            head = head .. "\n\n前面批次的总结（仅用于衔接人物和线索，不要重复其内容）：\n" .. batch.prior
        end
        head = head .. "\n\n请承接前批末尾的剧情状态，从本批开头连续写到本批结尾，延续前文人物称呼，确保章节衔接不断裂、不遗漏。"
    end
    local include_cite = (opts.cite ~= false)
    local cite_prompt = ""
    if include_cite then
        cite_prompt = (style.id == "plot") and RANGE_CITE_INSTRUCTION or CITE_INSTRUCTION
    end
    local user = string.format(
        "%s\n\n下面是需要总结的章节正文：\n\n%s\n\n%s%s",
        head,
        chapter_text,
        style.instruction,
        cite_prompt
    )
    return {
        { role = "system", content = SYSTEM_PROMPT },
        { role = "user", content = user },
    }
end

function Prompts.build_citation_repair_messages(chapter_text, summary_text, style_id)
    local instruction
    if style_id == "plot" then
        instruction = [[
修订下面的现有总结，为“重点事件”中缺少起止原文定位的条目补齐引用。

必须遵守：
1. 保留现有总结的全部文字、HTML 标签结构（含 <span> 标注）、标题和顺序，不改写、不删减总结内容，不要新增“后续关注”等板块；
2. 检查“重点事件”中的每一条 <li> 条目：凡是末尾还没有同时具备【起：…】【止：…】的条目，都必须在其末尾补全【起：该事件开头处6到12个连续原字】【止：该事件结尾处6到12个连续原字】；已有的有效标记保留不动；
3. “人物动向”板块内部不要出现任何定位标记；
4. 摘抄必须与【所给正文】一字不差，不得改写、拼接、加省略号或编造；
5. 只输出修订后的完整 HTML 总结（标签规则不变），不要解释修订过程。
]]
    else
        instruction = [[
修订下面的现有总结，为所有缺少原文定位标记的条目补齐引用。

必须遵守：
1. 保留现有总结的全部文字、HTML 标签结构（含 <span> 标注）、标题和顺序，不改写、不删减总结内容，不要新增“后续关注”等板块；
2. 检查事件/线索/关系变化板块（“重点事件”“事件推进”“关键转折”“地点与事件”“关系变化”“已经确认”“仍被隐瞒”“已回收”“尚未回收”“高光与转折”“关键细节与对白”）中的每一条 <li> 条目：凡是末尾还没有【原文：…】的条目，都必须在其末尾补充【原文：从【所给正文】逐字复制的 6 到 12 个连续汉字】；已有的有效标记保留不动；
3. “人物与关系”“人物动向”“人物关系概览”“主要人物”“势力动向”等人物/势力概览板块内部不要出现任何原文定位标记；
4. 是否允许引用看板块，不看句子是否提到人物；上述编号板块中即使提到人物，每一条也必须补全【原文：…】；
5. 摘抄必须与【所给正文】一字不差，不得改写、拼接、加省略号或编造；优先选取具辨识度的动作或对话短句；
6. 只输出修订后的完整 HTML 总结（标签规则不变），不要解释修订过程。
]]
    end
    local user = table.concat({
        instruction,
        "【所给正文】",
        chapter_text,
        "",
        "【现有总结】",
        summary_text,
    }, "\n")
    return {
        { role = "system", content = SYSTEM_PROMPT .. "\n\n" .. CITATION_REPAIR_SYSTEM_PROMPT },
        { role = "user", content = user },
    }
end

return Prompts
