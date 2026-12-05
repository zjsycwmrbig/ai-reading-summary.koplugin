local logger = require("logger")
local Trapper = require("ui/trapper")
local Paginate = require("modules/paginate")

local Chapters = {}
Chapters.__index = Chapters

local MAX_CHAPTERS_PER_SIDE = 5

function Chapters:new(ui)
    return setmetatable({
        ui = ui,
    }, self)
end

function Chapters:_toc_items()
    local toc = self.ui.toc
    if not toc then return nil, "当前阅读器没有目录模块" end
    toc:fillToc()
    local items = toc.toc
    if type(items) ~= "table" or #items == 0 then
        return nil
    end
    return items
end

function Chapters:_toc_usable(items)
    if type(items) ~= "table" or #items < 3 then return false end
    local named = 0
    for _i, item in ipairs(items) do
        local title = tostring(item.title or ""):match("^%s*(.-)%s*$")
        if title ~= "" and title ~= "-" and title ~= "–" then
            named = named + 1
        end
    end
    return named >= math.min(3, #items)
end

function Chapters:_current_toc_index(items)
    local current_xp = self.ui.document:getXPointer()
    local index
    if self.ui.toc.getAccurateTocIndexByXPointer then
        index = self.ui.toc:getAccurateTocIndexByXPointer(current_xp, true)
    end
    if not index and self.ui.toc.getTocIndexByPage then
        index = self.ui.toc:getTocIndexByPage(self.ui:getCurrentPage(), true)
    end
    if not index then
        local current_page = self.ui:getCurrentPage()
        for i = #items, 1, -1 do
            if (items[i].page or 0) <= current_page then
                index = i
                break
            end
        end
    end
    return index
end

function Chapters:_chapter_xpointer(item)
    if item.xpointer and self.ui.document:isXPointerInDocument(item.xpointer) then
        return item.xpointer
    end
    if item.page then
        return self.ui.document:getPageXPointer(item.page)
    end
end

-- crengine segfaults (null deref) on nil/invalid xpointers, so never pass unchecked ones.
function Chapters:_safe_text(start_xp, end_xp)
    local doc = self.ui.document
    local function valid(xp)
        return type(xp) == "string" and (not doc.isXPointerInDocument or doc:isXPointerInDocument(xp))
    end
    if not valid(start_xp) then
        return nil
    end
    if valid(end_xp) then
        -- KOReader convention: compareXPointers(a, b) > 0 when a precedes b
        local cmp = doc.compareXPointers and doc:compareXPointers(start_xp, end_xp)
        if cmp == nil or cmp > 0 then
            return doc:getTextFromXPointers(start_xp, end_xp)
        end
        return nil
    end
    return doc:getTextFromXPointer(start_xp)
end

function Chapters:_chapter_title(item)
    if self.ui.toc and self.ui.toc.cleanUpTocTitle then
        return self.ui.toc:cleanUpTocTitle(item.title or "")
    end
    return item.title or ""
end

function Chapters:_same_depth_indices(items, current_index)
    local depth = items[current_index].depth or 1
    local indices = {}
    for i, item in ipairs(items) do
        if (item.depth or 1) == depth then
            indices[#indices + 1] = i
        end
    end
    if #indices < 2 then
        indices = {}
        for i = 1, #items do indices[i] = i end
    end
    return indices
end

local function search_title(item)
    local matched = tostring(item.matched_text or "")
    local next_text = tostring(item.next_text or "")
    local title = matched .. next_text
    title = title:match("^%s*([^\n\r]+)") or title
    title = title:gsub("%s+", " ")
    if #title > 100 then title = title:sub(1, 100) end
    return title
end

function Chapters:_search_heading_items()
    local find_all = self.ui.document.findAllText
    if type(find_all) ~= "function" then return nil end

    local completed, results = Trapper:dismissableRunInSubprocess(function()
        return self.ui.document:findAllText(
            "第\\s*[0-9]+\\s*章",
            true,
            8,
            5000,
            true,
            0x00FF
        )
    end, false)
    if not completed or type(results) ~= "table" or #results == 0 then
        return nil
    end

    local headings = {}
    local last_number = 0
    for _i, item in ipairs(results) do
        local number = tonumber(tostring(item.matched_text or ""):match("([0-9]+)"))
        if item.start and number and (number > last_number) then
            local page = self.ui.document:getPageFromXPointer(item.start)
            local pos_y = self.ui.document:getPosFromXPointer(item.start)
            if page and pos_y then
                headings[#headings + 1] = {
                    title = search_title(item),
                    page = page,
                    depth = 1,
                    xpointer = item.start,
                    position = pos_y,
                    chapter_number = number,
                }
                last_number = number
            end
        end
    end
    if #headings < 2 then return nil end
    return headings
end

function Chapters:_current_search_index(headings)
    local current_page = self.ui:getCurrentPage()
    local current_y = self.ui.document:getCurrentPos()
    local index = 1
    for i, item in ipairs(headings) do
        local page = item.page or 0
        if page < current_page
            or (page == current_page and (item.position or 0) <= (current_y or 0))
        then
            index = i
        else
            break
        end
    end
    return index
end

function Chapters:_search_range(before, after, opts)
    opts = opts or {}
    local headings = self:_search_heading_items()
    if not headings then
        return nil, "未识别到“第 N 章”标题，请先确认这本书的章节标题格式"
    end
    local current_index = self:_current_search_index(headings)
    local first_pos = opts.skip_current and (current_index + 1) or math.max(1, current_index - before)
    local last_pos = math.min(#headings, current_index + after)
    if first_pos > last_pos then
        return nil, "后面没有更多章节"
    end
    local selected = {}
    for pos = first_pos, last_pos do
        local item = headings[pos]
        local next_item = headings[pos + 1]
        local text
        text = self:_safe_text(item.xpointer, next_item and next_item.xpointer)
        text = tostring(text or ""):gsub("\r", "")
        text = text:gsub("\n\n\n+", "\n\n"):gsub("^%s+", ""):gsub("%s+$", "")
        if text ~= "" then
            local first_line = text:match("^([^\n]+)")
            local title = item.title
            if first_line and first_line:match("^第%s*[0-9]+%s*章") then
                title = first_line:gsub("%s+", " ")
                if #title > 100 then title = title:sub(1, 100) end
            end
            selected[#selected + 1] = {
                index = item.chapter_number,
                title = title,
                page = item.page,
                end_page = next_item and math.max(item.page or 0, next_item.page - 1)
                    or (self.ui.document.info and self.ui.document.info.number_of_pages),
                xpointer = item.xpointer,
                text = text,
                chars = Paginate.char_count(text),
            }
        end
    end
    if #selected == 0 then
        return nil, "未能抽取所选章节正文"
    end

    local total_chars = 0
    local parts = {}
    for _i, chapter in ipairs(selected) do
        total_chars = total_chars + chapter.chars
        parts[#parts + 1] = string.format("【%s】\n%s", chapter.title, chapter.text)
    end
    local first = selected[1]
    local last = selected[#selected]
    return {
        chapters = selected,
        first = first,
        last = last,
        count = #selected,
        total_chars = total_chars,
        text = table.concat(parts, "\n\n"),
        range_label = #selected == 1 and first.title
            or string.format("%s — %s", first.title, last.title),
        current_xpointer = self.ui.document:getXPointer(),
        current_chapter_title = headings[current_index].title,
        current_page = self.ui:getCurrentPage(),
        source = "headings",
    }
end

function Chapters:range(before, after, opts)
    opts = opts or {}
    before = math.max(0, math.min(MAX_CHAPTERS_PER_SIDE, tonumber(before) or 0))
    after = math.max(0, math.min(MAX_CHAPTERS_PER_SIDE, tonumber(after) or 0))

    local items = self:_toc_items()
    if not self:_toc_usable(items) then
        return self:_search_range(before, after, opts)
    end
    local current_index = self:_current_toc_index(items)
    if not current_index then
        return nil, "无法定位当前章节"
    end

    local indices = self:_same_depth_indices(items, current_index)
    local current_pos
    for pos, full_index in ipairs(indices) do
        if full_index == current_index then
            current_pos = pos
            break
        end
    end
    if not current_pos then
        return nil, "当前阅读位置不属于目录中的可用章节"
    end

    local first_pos = opts.skip_current and (current_pos + 1) or math.max(1, current_pos - before)
    local last_pos = math.min(#indices, current_pos + after)
    if first_pos > last_pos then
        return nil, "后面没有更多章节"
    end
    local selected = {}

    for pos = first_pos, last_pos do
        local full_index = indices[pos]
        local next_full_index = indices[pos + 1]
        local item = items[full_index]
        local next_item = next_full_index and items[next_full_index] or nil
        local start_xp = self:_chapter_xpointer(item)
        local end_xp = next_item and self:_chapter_xpointer(next_item) or nil
        if not start_xp then
            logger.warn("ai-reading-summary: chapter has no xpointer", full_index)
        else
            local text
            text = self:_safe_text(start_xp, end_xp)
            text = tostring(text or ""):gsub("\r", "")
            text = text:gsub("\n\n\n+", "\n\n"):gsub("^%s+", ""):gsub("%s+$", "")
            if text ~= "" then
                selected[#selected + 1] = {
                    index = full_index,
                    title = self:_chapter_title(item),
                    page = item.page,
                    end_page = next_item and next_item.page and math.max(item.page or 0, next_item.page - 1)
                        or (self.ui.document.info and self.ui.document.info.number_of_pages),
                    xpointer = start_xp,
                    text = text,
                    chars = Paginate.char_count(text),
                }
            end
        end
    end

    if #selected == 0 then
        return nil, "未能抽取所选章节正文"
    end

    local total_chars = 0
    local parts = {}
    for _i, chapter in ipairs(selected) do
        total_chars = total_chars + chapter.chars
        parts[#parts + 1] = string.format(
            "【%s】\n%s",
            chapter.title ~= "" and chapter.title or string.format("章节 %d", chapter.index),
            chapter.text
        )
    end

    local first = selected[1]
    local last = selected[#selected]
    local range_label
    if #selected == 1 then
        range_label = first.title
    else
        range_label = string.format("%s — %s", first.title, last.title)
    end

    return {
        chapters = selected,
        first = first,
        last = last,
        count = #selected,
        total_chars = total_chars,
        text = table.concat(parts, "\n\n"),
        range_label = range_label,
        current_xpointer = self.ui.document:getXPointer(),
        current_chapter_title = self:_chapter_title(items[current_index]),
        current_page = self.ui:getCurrentPage(),
    }
end

function Chapters:chapter_for_page(page)
    page = tonumber(page)
    if not page then return nil end
    local items = self:_toc_items()
    if self:_toc_usable(items) then
        local current_index
        for i, item in ipairs(items) do
            if (item.page or 0) <= page then
                current_index = i
            else
                break
            end
        end
        if current_index then
            local item = items[current_index]
            return { title = self:_chapter_title(item), page = item.page, xpointer = self:_chapter_xpointer(item) }
        end
    end
    local headings = self:_search_heading_items()
    if headings then
        local current_index
        for i, item in ipairs(headings) do
            if (item.page or 0) <= page then current_index = i else break end
        end
        if current_index then
            local item = headings[current_index]
            return { title = item.title, page = item.page, xpointer = item.xpointer }
        end
    end
end

local function normalize_text(text)
    text = tostring(text or ""):gsub("\r", "")
    text = text:gsub("\n\n\n+", "\n\n"):gsub("^%s+", ""):gsub("%s+$", "")
    return text
end

-- Char offset of each page start inside a chapter (no whole-book search needed).
function Chapters:_page_offsets(chapter)
    local doc = self.ui.document
    local offsets = { { page = chapter.page, chars = 0, xpointer = chapter.xpointer } }
    local total = chapter.chars or Paginate.char_count(chapter.text)
    local max_page = doc.info and doc.info.number_of_pages or math.huge
    local page = (chapter.page or 0) + 1
    local guard = 0
    while chapter.page and page <= max_page and guard < 80 do
        guard = guard + 1
        local xp = doc:getPageXPointer(page)
        local text = xp and self:_safe_text(chapter.xpointer, xp)
        if not text then break end
        local chars = Paginate.char_count(normalize_text(text))
        if chars >= total then break end
        offsets[#offsets + 1] = { page = page, chars = chars, xpointer = xp }
        page = page + 1
    end
    return offsets
end

local UTF8_CHAR = "[%z\1-\127\194-\244][\128-\191]*"

local IGNORED_PUNCT = {
    [" "] = true, ["\t"] = true, ["\r"] = true, ["\n"] = true, ["　"] = true,
    ["，"] = true, ["。"] = true, ["、"] = true, ["；"] = true, ["："] = true,
    ["？"] = true, ["！"] = true, ["“"] = true, ["”"] = true, ["‘"] = true,
    ["’"] = true, ["「"] = true, ["」"] = true, ["『"] = true, ["』"] = true,
    ["（"] = true, ["）"] = true, ["—"] = true, ["…"] = true, ["《"] = true,
    ["》"] = true, ["·"] = true, [","] = true, ["."] = true, [";"] = true,
    [":"] = true, ["?"] = true, ["!"] = true, ['"'] = true, ["'"] = true,
    ["("] = true, [")"] = true, ["-"] = true,
}

local function utf8_chars(text)
    local chars = {}
    for ch in tostring(text or ""):gmatch(UTF8_CHAR) do
        chars[#chars + 1] = ch
    end
    return chars
end

local function normalize_for_match(text)
    local out = {}
    local byte_to_char = {}
    local byte_pos = 1
    local orig_char = 0
    for ch in tostring(text or ""):gmatch(UTF8_CHAR) do
        if not IGNORED_PUNCT[ch] then
            out[#out + 1] = ch
            byte_to_char[byte_pos] = orig_char
            byte_pos = byte_pos + #ch
        end
        orig_char = orig_char + 1
    end
    return {
        text = table.concat(out),
        byte_to_char = byte_to_char,
    }
end

local function build_norm_candidates(quote)
    local norm = normalize_for_match(quote).text
    local chars = utf8_chars(norm)
    local n = #chars
    if n < 4 then return {} end

    local candidates = {}
    local seen = {}
    local function add_slice(first, last)
        if first < 1 or last > n or first > last or (last - first + 1) < 4 then return end
        local slice = table.concat(chars, "", first, last)
        if not seen[slice] then
            seen[slice] = true
            candidates[#candidates + 1] = slice
        end
    end

    add_slice(1, n)
    for _i, len in ipairs({ 8, 6, 5 }) do
        if n > len then
            add_slice(1, len)
            if len == 6 and n > len + 2 then
                local mid = math.floor((n - len) / 2) + 1
                add_slice(mid, mid + len - 1)
            end
            add_slice(n - len + 1, n)
        end
    end
    return candidates
end

-- Locate verbatim quotes by finding them in the extracted chapter text and mapping
-- the character offset to a page. Fast, in-process, does not move the reading position.
-- Returns map quote -> { page, xpointer }.
function Chapters:locate_quotes(quotes, chapters)
    local result = {}
    local cache = {}
    local norm_cache = {}
    local list = chapters or {}

    local function page_for_offset(index, chapter, char_offset)
        if not cache[index] then
            local ok, offsets = pcall(self._page_offsets, self, chapter)
            cache[index] = ok and offsets or { { page = chapter.page, chars = 0, xpointer = chapter.xpointer } }
        end
        local hit = cache[index][1]
        for _k, entry in ipairs(cache[index]) do
            if entry.chars <= char_offset then hit = entry else break end
        end
        return { page = hit.page, xpointer = hit.xpointer }
    end

    local function chapter_norm(index, chapter)
        if not norm_cache[index] then
            norm_cache[index] = normalize_for_match(chapter.text)
        end
        return norm_cache[index]
    end

    for _i, quote in ipairs(quotes) do
        -- Tier 1: exact substring match in raw chapter text
        for index, chapter in ipairs(list) do
            if chapter.text and chapter.page and chapter.xpointer then
                local at = chapter.text:find(quote, 1, true)
                if at then
                    local k = Paginate.char_count(chapter.text:sub(1, at - 1))
                    result[quote] = page_for_offset(index, chapter, k)
                    break
                end
            end
        end

        -- Tier 2 & 3: punctuation/whitespace-stripped exact match, then shorter slices
        if not result[quote] then
            local candidates = build_norm_candidates(quote)
            for _j, needle in ipairs(candidates) do
                if result[quote] then break end
                for index, chapter in ipairs(list) do
                    if chapter.text and chapter.page and chapter.xpointer then
                        local norm = chapter_norm(index, chapter)
                        local at = norm.text:find(needle, 1, true)
                        local k = at and norm.byte_to_char[at]
                        if k ~= nil then
                            result[quote] = page_for_offset(index, chapter, k)
                            break
                        end
                    end
                end
            end
        end
    end
    return result
end

Chapters.MAX_CHAPTERS_PER_SIDE = MAX_CHAPTERS_PER_SIDE

return Chapters
