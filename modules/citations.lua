-- Source citations: the model appends 【原文：…】 quotes; we turn them into 〔第N页〕 jump marks.
local Citations = {}

local OPEN, CLOSE = "【原文：", "】"

local function normalize(quote)
    quote = tostring(quote):gsub("^%s+", ""):gsub("%s+$", "")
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
    local out = tostring(body):gsub("%s*【原文：(.-)】", function(raw)
        local r = repl(raw)
        return r ~= "" and (" " .. r) or ""
    end)
    table.sort(cites, function(a, b) return a.page < b.page end)
    return out, cites
end

Citations.PAGE_MARK = "〔第(%d+)页〕"

return Citations
