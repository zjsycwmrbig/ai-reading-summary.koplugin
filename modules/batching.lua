-- Split selected chapters into batches that each fit the input limit.
local Paginate = require("modules/paginate")

local Batching = {}

local function title_of(chapter)
    local t = tostring(chapter.title or "")
    if t == "" then t = string.format("章节 %s", tostring(chapter.index or "?")) end
    return t
end

-- chapters: array of {title, text, chars, page, xpointer}
-- returns array of {text, chars, label, first_page, chapter_count}
function Batching.build(chapters, max_chars)
    max_chars = math.max(1000, max_chars)
    -- 1. pieces (oversized chapters are split)
    local pieces = {}
    for _i, chapter in ipairs(chapters) do
        local title = title_of(chapter)
        local chars = chapter.chars or Paginate.char_count(chapter.text)
        if chars + #title + 4 <= max_chars then
            pieces[#pieces + 1] = {
                title = title, text = chapter.text, chars = chars + #title + 4,
                page = chapter.page, chapter_title = title,
            }
        else
            local parts = Paginate.split_chars(chapter.text, max_chars - 200)
            for k, part in ipairs(parts) do
                local t = string.format("%s（第 %d/%d 部分）", title, k, #parts)
                pieces[#pieces + 1] = {
                    title = t, text = part, chars = Paginate.char_count(part) + #t + 4,
                    page = chapter.page, chapter_title = title,
                }
            end
        end
    end
    -- 2. greedy packing
    local batches, cur = {}, nil
    local function close()
        if cur then
            cur.text = table.concat(cur.parts, "\n\n")
            cur.parts = nil
            cur.label = cur.first_title == cur.last_title and cur.first_title
                or (cur.first_title .. " — " .. cur.last_title)
            batches[#batches + 1] = cur
            cur = nil
        end
    end
    for _i, piece in ipairs(pieces) do
        if cur and cur.chars + piece.chars > max_chars then close() end
        if not cur then
            cur = { parts = {}, chars = 0, first_title = piece.title, first_page = piece.page, piece_count = 0 }
        end
        cur.parts[#cur.parts + 1] = string.format("【%s】\n%s", piece.title, piece.text)
        cur.chars = cur.chars + piece.chars
        cur.last_title = piece.title
        cur.piece_count = cur.piece_count + 1
    end
    close()
    return batches
end

return Batching
