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
        local cite_page = tonumber(cite.page)
        if cite_page and cite_page >= (tonumber(containing.page) or 0)
            and cite_page <= (tonumber(containing.end_page) or math.huge)
        then
            local current_distance = math.abs(cite_page - page)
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

return Overlap
