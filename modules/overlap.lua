local Paginate = require("modules/paginate")

local Overlap = {}

local function same_chapter(a, b)
    if a.xpointer and b.xpointer and a.xpointer == b.xpointer then
        return true
    end
    if a.page and b.page and a.page == b.page then
        local title_a = tostring(a.title or ""):match("^%s*(.-)%s*$")
        local title_b = tostring(b.title or ""):match("^%s*(.-)%s*$")
        return title_a == title_b
    end
    local start_a = tonumber(a.page)
    local finish_a = tonumber(a.end_page) or start_a
    local start_b = tonumber(b.page)
    local finish_b = tonumber(b.end_page) or start_b
    if start_a and finish_a and start_b and finish_b
        and start_a == start_b and finish_a == finish_b
    then
        return true
    end
    return false
end

function Overlap.find(current, previous)
    local found = {}
    local previous_chapters = previous and previous.covered_chapters
    if type(current) ~= "table" then return found end
    previous_chapters = type(previous_chapters) == "table" and previous_chapters or {}

    for _i, chapter in ipairs(current) do
        local range_label = tostring(previous and previous.range_label or "")
        local current_title = tostring(chapter.title or "")
        local range_first, range_last = range_label:match("^(.-) — (.-)$")
        if previous and (range_label == current_title
            or range_first == current_title
            or range_last == current_title)
        then
            found[#found + 1] = chapter
        end
        for _j, old in ipairs(previous_chapters) do
            if same_chapter(chapter, old) then
                local already_found = false
                for _k, matched in ipairs(found) do
                    if matched == chapter then already_found = true break end
                end
                if not already_found then found[#found + 1] = chapter end
                break
            end
        end
    end
    return found
end

function Overlap.request_key(chapters, style_id)
    local parts = { tostring(style_id or "") }
    for _i, chapter in ipairs(chapters or {}) do
        parts[#parts + 1] = tostring(chapter.xpointer or chapter.page or chapter.title or chapter.index or "")
    end
    return table.concat(parts, "\n")
end

function Overlap.nearest_citation_for_page(record, page)
    page = tonumber(page)
    if not page or type(record) ~= "table" then return nil end
    local containing
    for _i, chapter in ipairs(record.covered_chapters or {}) do
        local first = tonumber(chapter.page)
        local last = tonumber(chapter.end_page) or first
        if first and last and page >= first and page <= last then
            containing = chapter
            break
        end
    end
    if not containing then return nil end

    local closest, distance
    for _i, cite in ipairs(record.citations or {}) do
        local cite_start = tonumber(cite.page)
        local cite_end = tonumber(cite.end_page) or cite_start
        if cite_start and cite_end >= (tonumber(containing.page) or 0)
            and cite_start <= (tonumber(containing.end_page) or math.huge)
        then
            local current_distance
            if page >= cite_start and page <= cite_end then
                current_distance = 0
            elseif page < cite_start then
                current_distance = cite_start - page
            else
                current_distance = page - cite_end
            end
            if not distance or current_distance < distance then
                closest, distance = cite, current_distance
            end
        end
    end
    return closest
end

function Overlap.nearest_citation_for_title(record, title, current_page)
    title = tostring(title or "")
    local range_label = tostring(record and record.range_label or "")
    local range_first, range_last = range_label:match("^(.-) — (.-)$")
    if title == "" or (title ~= range_label and title ~= range_first and title ~= range_last) then
        return nil
    end

    local closest, distance
    for _i, cite in ipairs(record.citations or {}) do
        local cite_page = tonumber(cite.page)
        if cite_page then
            local current_distance = math.abs(cite_page - (tonumber(current_page) or cite_page))
            if not distance or current_distance < distance then
                closest, distance = cite, current_distance
            end
        end
    end
    return closest
end

local function record_span(record)
    local chapters = type(record) == "table" and record.covered_chapters
    if type(chapters) ~= "table" or #chapters == 0 then return nil end
    local first = chapters[1]
    local last = chapters[#chapters]
    local start_page = tonumber(first.page)
    local end_page = tonumber(last.end_page) or tonumber(last.page)
    if not start_page or not end_page then return nil end
    return {
        first_page = start_page,
        last_page = tonumber(last.page) or end_page,
        end_page = end_page,
        first_index = tonumber(first.index),
        last_index = tonumber(last.index),
        count = #chapters,
    }
end

local function is_adjacent_before(span, anchor_page, anchor_index)
    if not span or not anchor_page then return false end
    if span.first_page >= anchor_page or span.last_page >= anchor_page then
        return false
    end
    if span.last_index and anchor_index and span.last_index + 1 == anchor_index then
        return true
    end
    return span.end_page >= anchor_page - 3 and span.end_page <= anchor_page
end

-- Collect adjacent preceding summaries up to max_chapters and max_chars.
-- Returns formatted background string (oldest -> newest) or nil.
function Overlap.collect_prior_context(records, target_chapters, opts)
    opts = opts or {}
    if type(records) ~= "table" or type(target_chapters) ~= "table" or #target_chapters == 0 then
        return nil
    end
    local max_chapters = math.max(1, tonumber(opts.max_chapters) or 3)
    local max_chars = math.max(200, tonumber(opts.max_chars) or 4000)
    local read_text = opts.read_text
    local clean_text = opts.clean_text
    if type(read_text) ~= "function" then return nil end

    local anchor_page = tonumber(target_chapters[1].page)
    local anchor_index = tonumber(target_chapters[1].index)
    if not anchor_page then return nil end

    local picked = {}
    local used_chapters = 0
    local seen_paths = {}

    while used_chapters < max_chapters do
        local best_rec, best_span
        for _i, rec in ipairs(records) do
            if rec.text_path and not seen_paths[rec.text_path] then
                local span = record_span(rec)
                if is_adjacent_before(span, anchor_page, anchor_index) then
                    local better = false
                    if not best_rec then
                        better = true
                    elseif (rec.style_id == "plot") ~= (best_rec.style_id == "plot") then
                        better = (rec.style_id == "plot")
                    elseif (tonumber(rec.timestamp) or 0) ~= (tonumber(best_rec.timestamp) or 0) then
                        better = (tonumber(rec.timestamp) or 0) > (tonumber(best_rec.timestamp) or 0)
                    end
                    if better then
                        best_rec, best_span = rec, span
                    end
                end
            end
        end
        if not best_rec then break end
        if #picked > 0 and used_chapters + best_span.count > max_chapters then
            break
        end
        seen_paths[best_rec.text_path] = true
        local raw = read_text(best_rec.text_path)
        if raw and raw ~= "" then
            local body = clean_text and clean_text(raw, best_rec) or raw
            if body ~= "" then
                table.insert(picked, 1, {
                    label = best_rec.range_label or "",
                    body = body,
                })
                used_chapters = used_chapters + best_span.count
                anchor_page = best_span.first_page
                anchor_index = best_span.first_index
            else
                break
            end
        else
            break
        end
    end

    if #picked == 0 then return nil end

    local parts = {}
    local total_chars = 0
    for i = #picked, 1, -1 do
        local item = picked[i]
        local block = item.label ~= ""
            and string.format("【前置范围：%s】\n%s", item.label, item.body)
            or item.body
        local n = Paginate.char_count(block)
        if total_chars + n <= max_chars then
            table.insert(parts, 1, block)
            total_chars = total_chars + n + 2
        elseif #parts == 0 then
            -- Keep the tail of the most recent adjacent summary if it alone exceeds max_chars.
            local chunks = Paginate.split_chars(block, max_chars)
            table.insert(parts, 1, chunks[#chunks] or block)
            break
        else
            break
        end
    end
    return #parts > 0 and table.concat(parts, "\n\n") or nil
end

return Overlap
