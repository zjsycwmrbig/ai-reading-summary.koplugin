local TextFormat = {}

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
