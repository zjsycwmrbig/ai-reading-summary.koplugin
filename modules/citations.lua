-- Source citations: the model appends 【原文：…】 quotes; we turn them into 〔第N页〕 jump marks.
local Citations = {}

local OPEN, CLOSE = "【原文：", "】"

local PEOPLE_SECTIONS = {
    ["人物与关系"] = true,
    ["人物动向"] = true,
    ["人物关系概览"] = true,
    ["主要人物"] = true,
    ["势力动向"] = true,
    ["人物介绍"] = true,
    ["人物状态"] = true,
    ["角色介绍"] = true,
    ["角色关系"] = true,
    ["仍待观察"] = true,
}

local SECTION_HEADINGS = {
    ["一句话脉络"] = true,
    ["一句话回顾"] = true,
    ["阶段概览"] = true,
    ["场景与势力概览"] = true,
    ["重点事件"] = true,
    ["事件推进"] = true,
    ["关键转折"] = true,
    ["地点与事件"] = true,
    ["关系变化"] = true,
    ["后续关注"] = true,
    ["核心信息"] = true,
    ["已经确认"] = true,
    ["仍被隐瞒"] = true,
    ["伏笔与回收"] = true,
    ["已回收"] = true,
    ["尚未回收"] = true,
    ["核心冲突"] = true,
    ["高光与转折"] = true,
    ["关键细节与对白"] = true,
    ["继续阅读时注意"] = true,
}

local EVENT_SECTIONS = {
    ["重点事件"] = true,
    ["事件推进"] = true,
    ["关键转折"] = true,
    ["地点与事件"] = true,
    ["关系变化"] = true,
    ["已经确认"] = true,
    ["仍被隐瞒"] = true,
    ["已回收"] = true,
    ["尚未回收"] = true,
    ["高光与转折"] = true,
    ["关键细节与对白"] = true,
}

local function normalize_markers(text)
    text = tostring(text or "")
    text = text:gsub("【原文:", "【原文：")
    text = text:gsub("【起:", "【起：")
    text = text:gsub("【止:", "【止：")
    return text
end

local QUOTE_MARKS = { "“", "”", "\"", "'", "「", "『", "」", "』" }

-- UTF-8 safe: byte classes like [“”] would mangle multi-byte characters.
local function strip_marks(text, from_start)
    local changed = true
    while changed do
        changed = false
        for _i, mark in ipairs(QUOTE_MARKS) do
            if from_start then
                if text:sub(1, #mark) == mark then text = text:sub(#mark + 1); changed = true end
            else
                if #text >= #mark and text:sub(-#mark) == mark then text = text:sub(1, #text - #mark); changed = true end
            end
        end
    end
    return text
end

local function normalize(quote)
    quote = tostring(quote):gsub("<[^>]*>", ""):gsub("&nbsp;", " "):gsub("&quot;", '"'):gsub("&amp;", "&")
    quote = quote:gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")
    quote = strip_marks(strip_marks(quote, true), false)
    while quote:sub(-3) == "…" do quote = quote:sub(1, -4) end
    quote = quote:gsub("%.%.%.+$", "")
    return quote
end

-- Returns array of normalized unique quotes found in body.
function Citations.extract(body)
    local quotes, seen = {}, {}
    local normalized = normalize_markers(body)
    for _i, pattern in ipairs({ "【起：(.-)】", "【止：(.-)】", "【原文：(.-)】" }) do
        for raw in normalized:gmatch(pattern) do
            local q = normalize(raw)
            if q ~= "" and not seen[q] then
                seen[q] = true
                quotes[#quotes + 1] = q
            end
        end
    end
    return quotes
end

local function heading_key(line)
    local key = tostring(line):gsub("<[^>]*>", ""):gsub("　", " "):gsub("^%s+", ""):gsub("%s+$", "")
    key = key:gsub("^%d+[%.、]%s*", "")
    key = key:gsub(":+$", "")
    while key:sub(-3) == "：" do key = key:sub(1, -4) end
    return key
end

-- Remove source markers from character sections while retaining citations in
-- event and clue sections.
function Citations.remove_from_people_sections(body)
    local in_people = false
    local lines = {}
    for line in (normalize_markers(body) .. "\n"):gmatch("(.-)\n") do
        local key = heading_key(line)
        if PEOPLE_SECTIONS[key] or key:match("^人物与关系[（(]") then
            in_people = true
        elseif SECTION_HEADINGS[key] then
            in_people = false
        end
        if in_people then
            line = line:gsub("[ \t]*【起：.-】", ""):gsub("[ \t]*【止：.-】", ""):gsub("[ \t]*【原文：.-】", ""):gsub("[ \t]+$", "")
        end
        lines[#lines + 1] = line
    end
    return table.concat(lines, "\n")
end

-- Count numbered event items and how many lack valid citation markers.
function Citations.audit_event_citations(body)
    local in_event = false
    local total, missing = 0, 0
    for line in (normalize_markers(body) .. "\n"):gmatch("(.-)\n") do
        local key = heading_key(line)
        if EVENT_SECTIONS[key] then
            in_event = true
        elseif PEOPLE_SECTIONS[key] or key:match("^人物与关系[（(]") or SECTION_HEADINGS[key] then
            in_event = false
        elseif in_event then
            if line:match("^%s*<li") or line:gsub("　", " "):match("^%s*%d+[%.、]") then
                total = total + 1
                local raw_orig = line:match("【原文：(.-)】")
                local raw_start = line:match("【起：(.-)】")
                local raw_end = line:match("【止：(.-)】")
                local has_orig = raw_orig and normalize(raw_orig) ~= ""
                local has_range = raw_start and normalize(raw_start) ~= "" and raw_end and normalize(raw_end) ~= ""
                if not has_orig and not has_range then
                    missing = missing + 1
                end
            end
        end
    end
    return total, missing
end

function Citations.strip_all(body)
    return normalize_markers(body)
        :gsub("[ \t]*【起：.-】", "")
        :gsub("[ \t]*【止：.-】", "")
        :gsub("[ \t]*【原文：.-】", "")
end

-- locations: map quote -> { page = n, xpointer = "..." } (missing = not found)
-- Returns new body and array of {page, end_page?, xpointer, end_xpointer?, quote} (unique per start page).
function Citations.apply(body, locations, as_link)
    local cites, by_page = {}, {}
    local function add_cite(p1, p2, xp1, xp2, q)
        if not by_page[p1] then
            by_page[p1] = true
            cites[#cites + 1] = {
                page = p1,
                end_page = p2,
                xpointer = xp1,
                end_xpointer = xp2,
                quote = q,
            }
        end
    end
    local function format_ref(p1, p2)
        local label = (p2 and p2 > p1)
            and string.format("第%d-%d页", p1, p2)
            or string.format("第%d页", p1)
        if as_link then
            return string.format('<a href="page:%d">%s</a>', p1, label)
        end
        return "〔" .. label .. "〕"
    end
    local function repl_single(raw)
        local q = normalize(raw)
        local loc = locations and locations[q]
        if loc and loc.page then
            add_cite(loc.page, nil, loc.xpointer, nil, q)
            return format_ref(loc.page, nil)
        end
        return ""
    end

    local out = normalize_markers(body)
    -- 1. Paired start/end citations
    out = out:gsub("[ \t]*【起：(.-)】[ \t]*【止：(.-)】", function(raw_s, raw_e)
        local qs, qe = normalize(raw_s), normalize(raw_e)
        local ls = locations and locations[qs]
        local le = locations and locations[qe]
        if ls and ls.page and le and le.page then
            local p1 = ls.page
            local p2 = math.max(p1, le.page)
            add_cite(p1, p2, ls.xpointer, le.xpointer, qs)
            return " " .. format_ref(p1, p2)
        elseif ls and ls.page then
            add_cite(ls.page, nil, ls.xpointer, nil, qs)
            return " " .. format_ref(ls.page, nil)
        elseif le and le.page then
            add_cite(le.page, nil, le.xpointer, nil, qe)
            return " " .. format_ref(le.page, nil)
        end
        return ""
    end)
    -- 2. Remaining single-quote citations
    for _i, pat in ipairs({ "[ \t]*【原文：(.-)】", "[ \t]*【起：(.-)】", "[ \t]*【止：(.-)】" }) do
        out = out:gsub(pat, function(raw)
            local r = repl_single(raw)
            return r ~= "" and (" " .. r) or ""
        end)
    end
    table.sort(cites, function(a, b) return a.page < b.page end)
    return out, cites
end

Citations.PAGE_MARK = "〔第(%d+)页〕"

return Citations
