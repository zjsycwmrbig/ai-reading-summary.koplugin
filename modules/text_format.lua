local TextFormat = {}
local CLOSING_BRACKET = "】"

local function trim_ascii_space(text)
    local first, last = 1, #text
    while first <= last do
        local byte = text:byte(first)
        if byte ~= 9 and byte ~= 10 and byte ~= 13 and byte ~= 32 then break end
        first = first + 1
    end
    while last >= first do
        local byte = text:byte(last)
        if byte ~= 9 and byte ~= 10 and byte ~= 13 and byte ~= 32 then break end
        last = last - 1
    end
    return text:sub(first, last)
end

local function strip_wrapped_marker(text, prefix)
    local output, position = {}, 1
    while position <= #text do
        local start_at = text:find(prefix, position, true)
        if not start_at then
            output[#output + 1] = text:sub(position)
            break
        end
        local content_at = start_at + #prefix
        local close_at = text:find(CLOSING_BRACKET, content_at, true)
        if not close_at then
            output[#output + 1] = text:sub(position)
            break
        end
        output[#output + 1] = text:sub(position, start_at - 1)
        output[#output + 1] = trim_ascii_space(text:sub(content_at, close_at - 1))
        position = close_at + #CLOSING_BRACKET
    end
    return table.concat(output)
end

local function normalize_newlines(text)
    text = tostring(text or ""):gsub("\r\n", "\n"):gsub("\r", "\n")
    text = text:gsub("\u{00A0}", " ")
    text = text:gsub("[ \t]+\n", "\n")
    return text
end

function TextFormat.sanitize_plain(text)
    text = normalize_newlines(text)

    text = text:gsub("```[%w_-]*", "")
    text = text:gsub("```", "")
    text = text:gsub("<u>", ""):gsub("</u>", "")
    text = text:gsub("<b>", ""):gsub("</b>", "")
    text = text:gsub("<strong>", ""):gsub("</strong>", "")
    text = text:gsub("%*%*", "")
    text = text:gsub("__", "")
    text = text:gsub("~~", "")
    text = text:gsub("`", "")
    text = text:gsub("%*", "")
    text = text:gsub("%[([^%]]+)%]%([^%)]+%)", "%1")
    text = text:gsub("</?%a+[^>]*>", "")
    text = strip_wrapped_marker(text, "【重点：")
    text = strip_wrapped_marker(text, "【重点:")
    text = text:gsub("【重点】", "")

    local lines = {}
    for line in text:gmatch("([^\n]*)\n?") do
        line = line:gsub("[ \t]+$", "")
        line = line:gsub("^%s*#+%s*", "")
        line = line:gsub("^%s*[%-%*]%s+", "　　・ ")
        line = line:gsub("^%s*>%s?", "")
        lines[#lines + 1] = line
    end

    text = table.concat(lines, "\n")
    text = text:gsub("\n\n\n+", "\n\n")
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    return text
end

function TextFormat.build_note(meta, body)
    body = TextFormat.sanitize_plain(body)
    local parts = {
        "AI 阅读总结",
        "",
        "范围",
        "　　" .. tostring(meta.range_label or ""),
        "",
        "类型",
        "　　" .. tostring(meta.style_label or ""),
        "",
        "生成时间",
        "　　" .. tostring(meta.created_at or ""),
        "",
        "────────────────",
        "",
        body,
        "",
        "────────────────",
        "",
        "本次用量",
        "　　输入：" .. tostring(meta.prompt_tokens or 0) .. " tokens",
        "　　输出：" .. tostring(meta.completion_tokens or 0) .. " tokens",
        "　　合计：" .. tostring(meta.total_tokens or 0) .. " tokens",
    }
    return table.concat(parts, "\n")
end

function TextFormat.short_notification(text, max_len)
    max_len = max_len or 90
    text = TextFormat.sanitize_plain(text):gsub("%s+", " ")
    if #text > max_len then
        text = text:sub(1, max_len - 1) .. "…"
    end
    return text
end

return TextFormat
