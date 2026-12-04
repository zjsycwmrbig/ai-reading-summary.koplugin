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
assert(messages[1].content:find("输出必须是纯文本", 1, true), "plain text system prompt")
assert(messages[2].content:find("第3-5章", 1, true), "range in prompt")
assert(not messages[1].content:find("【重点：", 1, true), "important marker removed from system prompt")
assert(not messages[2].content:find("【重点：", 1, true), "important marker removed from style prompt")
assert(not messages[2].content:find("需要记住", 1, true), "removed remember section")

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
    covered_chapters = { { page = 10, end_page = 19 } },
    citations = { { page = 12 }, { page = 18 } },
}, 17).page, 18, "nearest citation selected within covered range")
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

    local body = "事件甲。【原文：门被打开了】\n事件乙。【原文：找不到的句子】\n事件丙。【原文：门被打开了】"
    local quotes = Citations.extract(body)
    assert_eq(#quotes, 2, "unique quotes")
    local out, cites = Citations.apply(body, { ["门被打开了"] = { page = 12, xpointer = "xp" } })
    assert(out:find("〔第12页〕", 1, true), "page mark inserted")
    assert(not out:find("【原文", 1, true), "unlocated quotes removed")
    assert_eq(#cites, 1, "one citation per page")

    local mixed = "重点事件\n事件。【原文：事件句】\n\n人物与关系\n人物甲。【原文：人物句】\n\n后续关注\n线索。【原文：线索句】"
    local without_people = Citations.remove_from_people_sections(mixed)
    assert(without_people:find("【原文：事件句】", 1, true), "event citation retained")
    assert(not without_people:find("【原文：人物句】", 1, true), "people citation removed")
    assert(without_people:find("【原文：线索句】", 1, true), "clue citation retained")

    local msgs = Prompts.build_messages(style, "范围", "正文", {
        cite = true, batch = { index = 2, total = 3, prior = "上一批" },
    })
    assert(msgs[2].content:find("【原文：", 1, true), "cite instruction")
    assert(msgs[2].content:find("第 2 批", 1, true), "batch header")
    assert(not Prompts.build_messages(style, "范围", "正文")[2].content:find("原文定位", 1, true), "citation prompt follows explicit setting")
    for _i, style_id in ipairs({ "plot", "clues" }) do
        local cited = Prompts.build_messages(Prompts.get_style(style_id), "范围", "正文", { cite = true })
        assert(cited[2].content:find("【原文：", 1, true), style_id .. " requests citations")
        assert(cited[2].content:find("原文定位要求", 1, true), style_id .. " says to cite explicitly")
        assert(cited[2].content:find("不按句子是否提到人物判断", 1, true), style_id .. " uses section-based citation rules")
    end
    local character_cited = Prompts.build_messages(Prompts.get_style("characters"), "范围", "正文", { cite = true })
    assert(not character_cited[2].content:find("【原文：", 1, true), "character style never requests citations")
    local repair = Prompts.build_citation_repair_messages("原文正文", "现有总结")
    assert(repair[2].content:find("现有总结", 1, true), "citation repair includes summary")
    assert(repair[2].content:find("至少补充一条引用", 1, true), "citation repair requires a citation")
    assert(repair[2].content:find("不改写、不删减、不新增", 1, true), "citation repair preserves summary text")
    print("batching/paging/citations: ok")
end

-- quote -> page mapping
do
    local body = string.rep("甲", 100) .. "目标句子在这里" .. string.rep("乙", 100)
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
    local chapters = { { text = body, chars = 207, page = 5, xpointer = "start" } }
    local loc = c:locate_quotes({ "目标句子在这里", "不存在的句子" }, chapters)
    assert_eq(loc["目标句子在这里"].page, 6, "quote mapped to page (offset 100 -> second page)")
    assert(loc["不存在的句子"] == nil, "missing quote not located")
    print("quote location: ok")
end
