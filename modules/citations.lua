-- Source citations: the model appends 【原文：…】 quotes; we turn them into 〔第N页〕 jump marks.
local Citations = {}

local OPEN, CLOSE = "【原文：", "】"

local PEOPLE_SECTIONS = {
    ["人物与关系"] = true,
    ["人物关系概览"] = true,
    ["主要人物"] = true,
    ["关系变化"] = true,
    ["人物介绍"] = true,
    ["人物状态"] = true,
    ["角色介绍"] = true,
    ["角色关系"] = true,
    ["仍待观察"] = true,
}

local SECTION_HEADINGS = {
    ["一句话回顾"] = true,
    ["重点事件"] = true,
    ["后续关注"] = true,
    ["核心信息"] = true,
    ["已经确认"] = true,
    ["仍被隐瞒"] = true,
    ["伏笔与回收"] = true,
    ["已回收"] = true,
    ["尚未回收"] = true,
    ["继续阅读时注意"] = true,
}

local function normalize(quote)
    quote = tostring(quote):gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")
    quote = quote:gsub("^[“”\"'「『]+", ""):gsub("[“”\"'」』]+$", "")
    quote = quote:gsub("…+$", ""):gsub("%.%.%.+$", "")
    return quote
end

-- Returns array of normalized unique quotes found in body.
function Citations.extract(body)
    local quotes, seen = {}, {}
    for raw in tostring(body):gmatch("【原文：(.-)】") do
        local q = normalize(raw)
        if q ~= "" and not seen[q] then
            seen[q] = true
            quotes[#quotes + 1] = q
        end
    end
    return quotes
end

local function heading_key(line)
    local key = tostring(line):gsub("^%s+", ""):gsub("%s+$", "")
    key = key:gsub("^%d+[%.、]%s*", "")
    key = key:gsub("[：:]+$", "")
    return key
end

-- Remove source markers from character sections while retaining citations in
-- event and clue sections.
function Citations.remove_from_people_sections(body)
    local in_people = false
    local lines = {}
    for line in (tostring(body) .. "\n"):gmatch("(.-)\n") do
        local key = heading_key(line)
        if PEOPLE_SECTIONS[key] or key:match("^人物与关系[（(]") then
            in_people = true
        elseif SECTION_HEADINGS[key] then
            in_people = false
        end
        if in_people then
            line = line:gsub("[ \t]*【原文：.-】", ""):gsub("[ \t]+$", "")
        end
        lines[#lines + 1] = line
    end
    return table.concat(lines, "\n")
end

-- locations: map quote -> { page = n, xpointer = "..." } (missing = not found)
-- Returns new body and array of {page, xpointer, quote} (unique per page).
function Citations.apply(body, locations)
    local cites, by_page = {}, {}
    local function repl(raw)
        local q = normalize(raw)
        local loc = locations and locations[q]
        if loc and loc.page then
            if not by_page[loc.page] then
                by_page[loc.page] = true
                cites[#cites + 1] = { page = loc.page, xpointer = loc.xpointer, quote = q }
            end
            return string.format("〔第%d页〕", loc.page)
        end
        return ""
    end
    local out = tostring(body):gsub("[ \t]*【原文：(.-)】", function(raw)
        local r = repl(raw)
        return r ~= "" and (" " .. r) or ""
    end)
    table.sort(cites, function(a, b) return a.page < b.page end)
    return out, cites
end

Citations.PAGE_MARK = "〔第(%d+)页〕"

return Citations
