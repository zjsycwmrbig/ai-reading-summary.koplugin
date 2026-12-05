package.path = "./?.lua;./?/init.lua;" .. package.path
package.loaded.logger = { warn = function() end }
package.loaded["ui/trapper"] = {
    dismissableRunInSubprocess = function(_, task)
        return true, task()
    end,
}

local Chapters = require("modules/chapters")
local Prompts = require("modules/prompts")
local TextFormat = require("modules/text_format")
local Overlap = require("modules/overlap")

local function assert_eq(actual, expected, message)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", message, tostring(expected), tostring(actual)))
    end
end

local raw = "## 重点\n\n**关键事件**：门被打开。\n\n<u>伏笔</u>：那封信。\n\n- 第一项"
local plain = TextFormat.sanitize_plain(raw)
assert(not plain:find("##", 1, true), "heading marker removed")
assert(not plain:find("**", 1, true), "bold marker removed")
assert(not plain:find("<u>", 1, true), "html marker removed")
assert(plain:find("关键事件", 1, true), "text retained")
assert_eq(TextFormat.sanitize_plain("【重点：关键转折】"), "关键转折", "important marker removed but content retained")
assert(plain:find("　　・ 第一项", 1, true), "list rendered as indentation")

local style = Prompts.get_style("plot")
assert_eq(style.id, "plot", "default style")
local messages = Prompts.build_messages(style, "第3-5章", "正文")
assert_eq(#messages, 2, "message count")
assert(messages[1].content:find("HTML 片段", 1, true), "html system prompt")
assert(messages[2].content:find("第3-5章", 1, true), "range in prompt")
assert(not messages[1].content:find("【重点：", 1, true), "important marker removed from system prompt")
assert(not messages[2].content:find("【重点：", 1, true), "important marker removed from style prompt")
assert(not messages[2].content:find("\n需要记住\n", 1, true), "removed remember section")
assert(not messages[2].content:find("\n后续关注\n", 1, true), "removed follow-up section")
assert(messages[2].content:find("不要新增“后续关注”", 1, true), "plot forbids follow-up section")
assert(not Prompts.build_messages(Prompts.get_style("characters"), "范围", "正文")[2].content:find("\n仍待观察\n", 1, true), "removed observe section")
assert(not Prompts.build_messages(Prompts.get_style("clues"), "范围", "正文")[2].content:find("\n继续阅读时注意\n", 1, true), "removed reading-note section")

local items = {
    { title = "第一章", depth = 1, page = 1, xpointer = "xp1" },
    { title = "第二章", depth = 1, page = 3, xpointer = "xp2" },
    { title = "第三章", depth = 1, page = 5, xpointer = "xp3" },
    { title = "第四章", depth = 1, page = 7, xpointer = "xp4" },
    { title = "第五章", depth = 1, page = 9, xpointer = "xp5" },
}

local toc = {
    toc = items,
    fillToc = function() end,
    getAccurateTocIndexByXPointer = function()
        return 3
    end,
    cleanUpTocTitle = function(_, title)
        return title
    end,
}

local document = {
    getXPointer = function() return "xp3" end,
    isXPointerInDocument = function() return true end,
    getPageXPointer = function(_, page) return "page" .. page end,
    getTextFromXPointers = function(_, start_xp, end_xp)
        return "text " .. start_xp .. " -> " .. end_xp
    end,
    getTextFromXPointer = function(_, start_xp)
        return "tail " .. start_xp
    end,
}

local ui = {
    toc = toc,
    document = document,
    getCurrentPage = function() return 5 end,
}

local result = Chapters:new(ui):range(1, 1)
assert_eq(result.count, 3, "three chapter range")
assert_eq(result.first.title, "第二章", "range first chapter")
assert_eq(result.last.title, "第四章", "range last chapter")
assert_eq(result.range_label, "第二章 — 第四章", "range label")
assert_eq(result.current_chapter_title, "第三章", "current chapter")
assert(result.total_chars > 0, "chapter text extracted")
assert_eq(result.chapters[1].end_page, 4, "chapter end page stored for overlap detection")

local searched_pattern
local heading_results = {
    { matched_text = "第 1 章", next_text = " 初遇", start = "h1" },
    { matched_text = "第 2 章", next_text = " 白帝城", start = "h2" },
    { matched_text = "第 3 章", next_text = " 黑王", start = "h3" },
}
local heading_document = {
    findAllText = function(_, pattern)
        searched_pattern = pattern
        return heading_results
    end,
    getPageFromXPointer = function(_, xp)
        return tonumber(xp:sub(2)) * 10
    end,
    getPosFromXPointer = function(_, xp)
        return tonumber(xp:sub(2)) * 100
    end,
    getCurrentPos = function() return 200 end,
    getCurrentPage = function() return 20 end,
    getXPointer = function() return "h2" end,
    getTextFromXPointers = function(_, start_xp, end_xp)
        return "第 " .. start_xp:sub(2) .. " 章\n正文 " .. start_xp .. " 到 " .. end_xp
    end,
    getTextFromXPointer = function(_, start_xp)
        return "第 " .. start_xp:sub(2) .. " 章\n正文 " .. start_xp
    end,
}
local heading_ui = {
    document = heading_document,
    getCurrentPage = function() return 20 end,
}
local heading_range = Chapters:new(heading_ui):range(0, 0)
assert_eq(searched_pattern, "第\\s*[0-9]+\\s*章", "heading regex has one escaping layer")
assert_eq(heading_range.count, 1, "heading fallback extracts current chapter")
assert_eq(heading_range.current_chapter_title, "第 2 章 白帝城", "heading title identified")
assert(heading_range.total_chars < 100, "heading extraction stays within one chapter")

local repeated = Overlap.find({
    { title = "第二章", page = 3, end_page = 4, xpointer = "xp2" },
    { title = "第三章", page = 5, end_page = 6, xpointer = "xp3" },
}, {
    covered_chapters = {
        { title = "第二章", page = 3, end_page = 4, xpointer = "xp2" },
    },
})
assert_eq(#repeated, 1, "overlap identifies previously summarized chapter")
assert_eq(repeated[1].title, "第二章", "overlap reports repeated chapter")
assert_eq(Overlap.nearest_citation_for_page({
    covered_chapters = { { page = 10, end_page = 30 } },
    citations = { { page = 10, end_page = 14 }, { page = 15, end_page = 25 } },
}, 20).page, 15, "range citation matches interior page with zero distance")
assert(Overlap.nearest_citation_for_page({
    covered_chapters = { { page = 10, end_page = 19 } },
    citations = { { page = 12 }, { page = 18 } },
}, 25) == nil, "no citation location outside summarized range")
assert_eq(Overlap.nearest_citation_for_title({
    range_label = "第二章 — 第四章",
    citations = { { page = 3 }, { page = 20 } },
}, "第四章", 18).page, 20, "legacy summary locates by chapter title")
assert_eq(Overlap.request_key({ { title = "A", xpointer = "xp" } }, "plot"), "plot\nxp", "repeat request key")

print("pure_spec.lua: ok")

-- paging / batching / citations
do
    local Paginate = require("modules/paginate")
    local Batching = require("modules/batching")
    local Citations = require("modules/citations")

    local text = string.rep("一二三四五六七八九十", 30) .. "\n\n短段"
    local pages = Paginate.pages(text, 20, 4)
    assert(#pages >= 2, "text is paginated")
    for _i, page in ipairs(pages) do
        local n = select(2, page:gsub("\n", "\n")) + 1
        assert(n <= 4, "page rows bounded")
    end
    assert_eq(Paginate.char_count("你好abc"), 5, "char count")

    local chapters = {}
    for i = 1, 5 do
        local body = string.rep("字", 3000)
        chapters[i] = { title = "第" .. i .. "章", text = body, chars = 3000, page = i * 10 }
    end
    local batches = Batching.build(chapters, 7000)
    assert_eq(#batches, 3, "chapters packed into batches")
    local huge = { { title = "巨章", text = string.rep("字\n", 5000), chars = 10000, page = 1 } }
    local split = Batching.build(huge, 3000)
    assert(#split >= 3, "oversized chapter split")
    for _i, b in ipairs(split) do assert(b.chars <= 3100, "split batch within limit") end

    local body = "事件甲。【原文：门被打开了】\n事件乙。【原文：找不到的句子】\n事件丙。【原文:门被打开了】"
    local quotes = Citations.extract(body)
    assert_eq(#quotes, 2, "unique quotes (including ASCII colon)")
    local out, cites = Citations.apply(body, { ["门被打开了"] = { page = 12, xpointer = "xp" } })
    assert(out:find("〔第12页〕", 1, true), "page mark inserted")
    assert(not out:find("【原文", 1, true), "unlocated quotes removed")
    assert_eq(#cites, 1, "one citation per page")
    assert_eq(Citations.strip_all("甲 【原文:测试】\n乙 【原文：二】"), "甲\n乙", "strip_all removes both colon variants")

    local mixed = "重点事件\n　　1. 事件一。【原文：事件句】\n　　2. 事件二。\n\n人物与关系\n人物甲。【原文：人物句】\n\n后续关注\n线索。【原文：线索句】"
    local without_people = Citations.remove_from_people_sections(mixed)
    assert(without_people:find("【原文：事件句】", 1, true), "event citation retained")
    assert(not without_people:find("【原文：人物句】", 1, true), "people citation removed")
    assert(without_people:find("【原文：线索句】", 1, true), "clue citation retained")

    local ev_total, ev_missing = Citations.audit_event_citations(without_people)
    assert_eq(ev_total, 2, "audited numbered items in event section")
    assert_eq(ev_missing, 1, "detected event item missing citation")

    local msgs = Prompts.build_messages(style, "范围", "正文", {
        cite = true, batch = { index = 2, total = 3, prior = "上一批" },
    })
    assert(msgs[2].content:find("【起：", 1, true), "cite instruction")
    assert(msgs[2].content:find("第 2 批", 1, true), "batch header")
    assert(not Prompts.build_messages(style, "范围", "正文", { cite = false })[2].content:find("原文定位", 1, true), "explicit cite=false disables citation prompt")
    for _i, style_id in ipairs({ "timeline", "world", "characters", "clues", "highlights" }) do
        local cited = Prompts.build_messages(Prompts.get_style(style_id), "范围", "正文", { cite = true })
        assert(cited[2].content:find("【原文：", 1, true), style_id .. " requests citations")
        assert(cited[2].content:find("原文定位要求", 1, true), style_id .. " says to cite explicitly")
        assert(cited[2].content:find("每一条", 1, true), style_id .. " requires every item cited")
        assert(cited[2].content:find("不按句子是否提到人物判断", 1, true), style_id .. " uses section-based citation rules")
        assert(not cited[2].content:find("<h3>后续关注", 1, true) and cited[2].content:find("不要新增", 1, true), style_id .. " forbids follow-up section")
        assert(not cited[2].content:find("至少为其中一条", 1, true), style_id .. " dropped weak single-item fallback")
    end
    local plot_cited = Prompts.build_messages(Prompts.get_style("plot"), "范围", "正文", { cite = true })
    assert(plot_cited[2].content:find("【起：", 1, true) and plot_cited[2].content:find("【止：", 1, true), "plot requests start/end citations")
    assert(plot_cited[2].content:find("完整覆盖所选全部章节", 1, true), "plot enforces full coverage")
    assert_eq(Prompts.get_style("plot").label, "剧情脉络", "plot style renamed from generic label")
    assert(Prompts.build_messages(Prompts.get_style("plot"), "范围", "正文")[2].content:find("【起：", 1, true), "plot citations enabled by default")
    local repair = Prompts.build_citation_repair_messages("原文正文", "现有总结")
    assert(repair[2].content:find("现有总结", 1, true), "citation repair includes summary")
    assert(repair[2].content:find("每一条", 1, true), "citation repair requires supplementing every missing event")
    assert(repair[2].content:find("不改写、不删减", 1, true), "citation repair preserves summary text")
    print("batching/paging/citations: ok")
end

-- quote -> page mapping
do
    local body = string.rep("甲", 100) .. "“目标句子”，\n在这里！" .. string.rep("乙", 100)
    local doc = {
        info = { number_of_pages = 20 },
        getPageXPointer = function(_, p) return "pg" .. p end,
        isXPointerInDocument = function() return true end,
        compareXPointers = function(_, a, b)
            local function n(x) return x == "start" and 5 or tonumber(x:match("%d+")) end
            return n(a) < n(b) and 1 or (n(a) == n(b) and 0 or -1)
        end,
        getTextFromXPointers = function(_, a, b)
            local pages = tonumber(b:match("%d+")) - 5 -- 60 chars per page
            return (body:sub(1, 3 * pages * 60))
        end,
    }
    local c = Chapters:new({ document = doc })
    local chapters = { { text = body, chars = 211, page = 5, xpointer = "start" } }
    local loc = c:locate_quotes({ "目标句子在这里", "错前缀但是目标句子在这里", "不存在的句子" }, chapters)
    assert_eq(loc["目标句子在这里"].page, 6, "quote matched ignoring punctuation/newlines")
    assert_eq(loc["错前缀但是目标句子在这里"].page, 6, "quote matched via suffix slice")
    assert(loc["不存在的句子"] == nil, "missing quote not located")
    print("quote location: ok")
end


-- html output handling
do
    local HtmlFormat = require("modules/html_format")
    local Citations = require("modules/citations")

    local raw = "```html\n<h3 class='x'>重点事件</h3><ol><li><span class=\"person\" style=\"color:red\">李绛淳</span>在<span class='place'>安阳府</span><span class='event'>接诏</span>，决定<span class='key'>即刻返湖</span>。【原文：门被打开了】</li><li><strong>乙</strong>离开。</li></ol>\n<script>bad()</script>\n```"
    local html = HtmlFormat.sanitize(raw)
    assert(not html:find("script", 1, true), "script removed")
    assert(not html:find("```", 1, true), "code fence removed")
    assert(not html:find("class='x'", 1, true), "disallowed heading class removed")
    assert(not html:find("style=", 1, true), "inline style attribute removed")
    assert(html:find('<span class="person">李绛淳</span>', 1, true), "person class preserved")
    assert(html:find('<span class="place">安阳府</span>', 1, true), "place class preserved")
    assert(html:find('<span class="event">接诏</span>', 1, true), "event class preserved")
    assert(html:find('<span class="key">即刻返湖</span>', 1, true), "key class preserved")
    assert(html:find("<b>乙</b>", 1, true), "strong mapped to b")
    assert(html:find("\n<li><span", 1, true), "li on its own line")
    assert(HtmlFormat.sanitize("纯文本\n第二行"):find("<p>纯文本</p>", 1, true), "plain text wrapped in p")

    local doc = "<h3>重点事件</h3>\n<ol>\n<li>甲。【原文：门被打开了】</li>\n<li>乙。</li>\n</ol>\n<h3>人物与关系</h3>\n<ul>\n<li><b>甲</b>：x。【原文：人物句】</li>\n</ul>"
    local total, missing = Citations.audit_event_citations(doc)
    assert_eq(total, 2, "html li items audited")
    assert_eq(missing, 1, "html li missing citation detected")
    local cleaned = Citations.remove_from_people_sections(doc)
    assert(not cleaned:find("人物句", 1, true), "people citation removed in html")
    local out, cites = Citations.apply(cleaned, { ["门被打开了"] = { page = 12, xpointer = "xp" } }, true)
    assert(out:find('<a href="page:12">第12页</a>', 1, true), "citation rendered as link")
    assert_eq(#cites, 1, "html citation recorded")

    -- UTF-8 safety: quote ending in a char whose last byte matches a quote-mark byte
    assert_eq(Citations.extract("<li>x【原文：他对李】</li>")[1], "他对李", "quote not truncated mid-character")

    local text = HtmlFormat.to_text(html)
    assert(text:find("・ 李绛淳在安阳府接诏", 1, true), "html to text strips span and keeps text")
    local note = HtmlFormat.build_document({ range_label = "A&B", style_label = "剧情脉络", created_at = "t" }, html)
    assert(note:find("A&amp;B", 1, true), "document escapes meta")
    local focused = HtmlFormat.highlight_focus('<h3>重点事件</h3>\n<ol>\n<li>事件A。<a href="page:12">第12页</a></li>\n<li>事件B。<a href="page:15">第15-18页</a></li>\n</ol>', 15)
    assert(focused:find('<li>事件B。<a class="active-cite" href="page:15">第15-18页</a></li>', 1, true), "highlight_focus underlines matched link only")

    local range_doc = "<h3>重点事件</h3>\n<ol>\n<li>事件一。【起：开头原句】【止：结尾原句】</li>\n<li>事件二。【起：仅有起点】</li>\n</ol>"
    local rt, rm = Citations.audit_event_citations(range_doc)
    assert_eq(rt, 2, "range citations audited")
    assert_eq(rm, 1, "missing end quote detected")
    local rq = Citations.extract(range_doc)
    assert_eq(#rq, 3, "extracted start and end quotes")
    local r_out, r_cites = Citations.apply(range_doc, {
        ["开头原句"] = { page = 10, xpointer = "xp10" },
        ["结尾原句"] = { page = 14, xpointer = "xp14" },
    }, true)
    assert(r_out:find('<a href="page:10">第10-14页</a>', 1, true), "start/end rendered as page range link")
    assert_eq(r_cites[1].end_page, 14, "end_page stored in citation record")

    local msgs = Prompts.build_messages(Prompts.get_style("plot"), "范围", "正文", { cite = true })
    assert(msgs[2].content:find("<li>概括该事件发生了什么。【起：", 1, true), "plot cite example uses start/end")
    print("html output: ok")
end

-- adjacent prior summary context
do
    local HtmlFormat = require("modules/html_format")
    local files = {
        ["/tmp/sum_old.html"] = '<h2>AI 阅读总结</h2><p class="meta">范围：第1章 — 第2章</p><h3>重点事件</h3><ol><li>更早的事件。<a href="page:2">第2页</a></li></ol><p class="meta">本次用量</p>',
        ["/tmp/sum_adj.html"] = '<h2>AI 阅读总结</h2><p class="meta">范围：第3章 — 第4章</p><h3>重点事件</h3><ol><li>相邻前置事件。<a href="page:8">第8页</a></li></ol><p class="meta">本次用量</p>',
        ["/tmp/sum_far.html"] = '<h2>AI 阅读总结</h2><p class="meta">范围：第1章</p><p>很远以前</p>',
    }
    local records = {
        {
            text_path = "/tmp/sum_far.html", format = "html", style_id = "plot", timestamp = 50,
            range_label = "第1章", covered_chapters = { { index = 1, page = 1, end_page = 3 } },
        },
        {
            text_path = "/tmp/sum_old.html", format = "html", style_id = "plot", timestamp = 100,
            range_label = "第1章 — 第2章",
            covered_chapters = { { index = 1, page = 1, end_page = 4 }, { index = 2, page = 5, end_page = 7 } },
        },
        {
            text_path = "/tmp/sum_adj.html", format = "html", style_id = "plot", timestamp = 200,
            range_label = "第3章 — 第4章",
            covered_chapters = { { index = 3, page = 8, end_page = 10 }, { index = 4, page = 11, end_page = 14 } },
        },
    }
    local target = { { index = 5, page = 15, end_page = 18 } }

    -- max_chapters = 4 allows chaining both (2 + 2 = 4) in chronological order
    local bg4 = Overlap.collect_prior_context(records, target, {
        max_chapters = 4,
        max_chars = 4000,
        read_text = function(p) return files[p] end,
        clean_text = function(raw, rec) return HtmlFormat.extract_summary_body(raw, rec.format == "html") end,
    })
    assert(bg4 and bg4:find("更早的事件", 1, true) and bg4:find("相邻前置事件", 1, true), "chains adjacent summaries")
    assert(bg4:find("更早的事件", 1, true) < bg4:find("相邻前置事件", 1, true), "chronological order")
    assert(not bg4:find("第8页", 1, true) and not bg4:find("本次用量", 1, true), "strips page links and meta")

    -- max_chapters = 2 stops after the most recent 2-chapter adjacent summary
    local bg2 = Overlap.collect_prior_context(records, target, {
        max_chapters = 2,
        max_chars = 4000,
        read_text = function(p) return files[p] end,
        clean_text = function(raw, rec) return HtmlFormat.extract_summary_body(raw, rec.format == "html") end,
    })
    assert(bg2 and bg2:find("相邻前置事件", 1, true) and not bg2:find("更早的事件", 1, true), "respects chapter limit")

    -- non-adjacent target gets nil
    assert(Overlap.collect_prior_context(records, { { index = 20, page = 80, end_page = 85 } }, {
        max_chapters = 4, max_chars = 4000,
        read_text = function(p) return files[p] end,
    }) == nil, "ignores non-adjacent summaries")

    local msgs_with_bg = Prompts.build_messages(Prompts.get_style("plot"), "第5章", "正文", {
        prior_background = bg2,
        batch = { index = 1, total = 2, prior = "" },
    })
    assert(msgs_with_bg[2].content:find("相邻前置章节的总结", 1, true), "prompt includes prior background")
    assert(msgs_with_bg[2].content:find("相邻前置事件", 1, true), "prompt carries prior body")
    print("prior context: ok")
end
