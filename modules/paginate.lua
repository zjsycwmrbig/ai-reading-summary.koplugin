-- Pure text pagination: wraps text into fixed-size pages (no scrolling).
local Paginate = {}

local UTF8_CHAR = "[%z\1-\127\194-\244][\128-\191]*"

local function char_units(ch)
    if #ch == 1 then
        local b = ch:byte()
        if b == 9 then return 2 end
        return 1
    end
    -- full-width / CJK take two half-width units; Latin supplement etc. one.
    if #ch >= 3 then return 2 end
    return 1
end

function Paginate.char_count(text)
    local _, n = tostring(text):gsub(UTF8_CHAR, "")
    return n
end

-- Split into UTF-8 chars, keeping 〔第N页〕 page marks as single atomic tokens.
function Paginate.tokens(paragraph)
    local out, pos = {}, 1
    while pos <= #paragraph do
        local s, e = paragraph:find("〔第%d+页〕", pos)
        local stop = s and (s - 1) or #paragraph
        for ch in paragraph:sub(pos, stop):gmatch(UTF8_CHAR) do out[#out + 1] = ch end
        if not s then break end
        out[#out + 1] = paragraph:sub(s, e)
        pos = e + 1
    end
    return out
end

-- Wrap text into display lines of at most `units` half-width units.
function Paginate.wrap_lines(text, units)
    local lines = {}
    text = tostring(text or ""):gsub("\r\n", "\n"):gsub("\r", "\n")
    for paragraph in (text .. "\n"):gmatch("([^\n]*)\n") do
        if paragraph == "" then
            lines[#lines + 1] = ""
        else
            local current, width = {}, 0
            for _i, token in ipairs(Paginate.tokens(paragraph)) do
                local w = 0
                if #token > 1 and token:find("^〔第%d+页〕$") then
                    w = 2 * Paginate.char_count(token) -- atomic page mark
                else
                    w = char_units(token)
                end
                if width + w > units and #current > 0 then
                    lines[#lines + 1] = table.concat(current)
                    current, width = {}, 0
                end
                current[#current + 1] = token
                width = width + w
            end
            if #current > 0 then lines[#lines + 1] = table.concat(current) end
        end
    end
    return lines
end

-- Returns an array of page strings.
function Paginate.pages(text, units, rows)
    units = math.max(8, math.floor(units))
    rows = math.max(3, math.floor(rows))
    local lines = Paginate.wrap_lines(text, units)
    local pages, page = {}, {}
    for _i, line in ipairs(lines) do
        if not (#page == 0 and line == "") then -- no blank line at page top
            page[#page + 1] = line
            if #page >= rows then
                pages[#pages + 1] = table.concat(page, "\n")
                page = {}
            end
        end
    end
    if #page > 0 then pages[#pages + 1] = table.concat(page, "\n") end
    if #pages == 0 then pages[1] = "" end
    return pages
end

-- Split text into chunks of at most `max_chars` characters (prefers paragraph breaks).
function Paginate.split_chars(text, max_chars)
    local chunks, current, count = {}, {}, 0
    local function flush()
        if #current > 0 then
            chunks[#chunks + 1] = table.concat(current, "\n")
            current, count = {}, 0
        end
    end
    for paragraph in (tostring(text) .. "\n"):gmatch("([^\n]*)\n") do
        local n = Paginate.char_count(paragraph)
        if n > max_chars then
            flush()
            local buf, bn = {}, 0
            for ch in paragraph:gmatch(UTF8_CHAR) do
                buf[#buf + 1] = ch
                bn = bn + 1
                if bn >= max_chars then
                    chunks[#chunks + 1] = table.concat(buf)
                    buf, bn = {}, 0
                end
            end
            if #buf > 0 then chunks[#chunks + 1] = table.concat(buf) end
        else
            if count + n + 1 > max_chars then flush() end
            current[#current + 1] = paragraph
            count = count + n + 1
        end
    end
    flush()
    return chunks
end

return Paginate
