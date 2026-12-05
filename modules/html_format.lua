-- Pure helpers for the HTML summaries produced by the model.
local HtmlFormat = {}

local ALLOWED = { h2 = true, h3 = true, h4 = true, p = true, ol = true, ul = true, li = true, b = true, i = true, br = true, span = true }
local ALIAS = { strong = "b", em = "i", h1 = "h2", h5 = "h4", h6 = "h4" }
local ALLOWED_CLASSES = { person = true, place = true, event = true, key = true }
local BLOCK = { "h2", "h3", "h4", "p", "ol", "ul", "li" }

function HtmlFormat.escape(text)
    text = tostring(text or "")
    text = text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
    return text
end

function HtmlFormat.unescape(text)
    text = tostring(text or "")
    text = text:gsub("&nbsp;", " "):gsub("&lt;", "<"):gsub("&gt;", ">")
    text = text:gsub("&quot;", '"'):gsub("&#39;", "'"):gsub("&amp;", "&")
    return text
end

local function plain_to_html(text)
    local out = {}
    for line in (tostring(text) .. "\n"):gmatch("([^\n]*)\n") do
        line = line:gsub("^%s+", ""):gsub("%s+$", "")
        if line ~= "" then out[#out + 1] = "<p>" .. HtmlFormat.escape(line) .. "</p>" end
    end
    return table.concat(out, "\n")
end

-- Keep only whitelisted tags (without attributes); fix up layout so that every
-- block element starts on its own line (the citation code works line by line).
function HtmlFormat.sanitize(raw)
    local html = tostring(raw or ""):gsub("\r\n", "\n"):gsub("\r", "\n")
    html = html:gsub("```[%w_-]*", "")
    html = html:gsub("<!%-%-.-%-%->", "")
    html = html:gsub("<[sS][cC][rR][iI][pP][tT].-</[sS][cC][rR][iI][pP][tT]>", "")
    html = html:gsub("<[sS][tT][yY][lL][eE].-</[sS][tT][yY][lL][eE]>", "")
    html = html:gsub("<[hH][eE][aA][dD].-</[hH][eE][aA][dD]>", "")
    html = html:gsub("<!%u[^>]*>", "")

    local had_tag = false
    html = html:gsub("<(/?)(%w+)([^>]*)>", function(slash, name, attrs)
        name = name:lower()
        name = ALIAS[name] or name
        if ALLOWED[name] then
            had_tag = true
            if name == "br" then return "<br>" end
            if name == "span" and slash == "" then
                local cls_attr = attrs:match('class%s*=%s*["\']([^"\']+)["\']')
                    or attrs:match('class%s*=%s*([%w_-]+)')
                if cls_attr then
                    for token in cls_attr:gmatch("%S+") do
                        if ALLOWED_CLASSES[token] then
                            return '<span class="' .. token .. '">'
                        end
                    end
                end
            end
            return "<" .. slash .. name .. ">"
        end
        return ""
    end)

    if not had_tag then
        return plain_to_html(html)
    end

    for _i, tag in ipairs(BLOCK) do
        html = html:gsub("%s*<" .. tag .. ">", "\n<" .. tag .. ">")
        html = html:gsub("</" .. tag .. ">%s*", "</" .. tag .. ">\n")
    end
    html = html:gsub("\n[ \t]+", "\n"):gsub("\n\n+", "\n")
    html = html:gsub("^%s+", ""):gsub("%s+$", "")
    return html
end

-- Plain-text rendition (for the KOReader note, next-batch context, etc.).
function HtmlFormat.to_text(html)
    local text = tostring(html or "")
    text = text:gsub("<br>", "\n")
    text = text:gsub("%s*<li>", "\n・ ")
    for _i, tag in ipairs({ "h2", "h3", "h4" }) do
        text = text:gsub("</" .. tag .. ">", "\n")
        text = text:gsub("<" .. tag .. ">", "\n")
    end
    text = text:gsub("</p>", "\n"):gsub("<p>", "\n")
    text = text:gsub("<[^>]*>", "")
    text = HtmlFormat.unescape(text)
    text = text:gsub("[ \t]+\n", "\n"):gsub("\n\n\n+", "\n\n")
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    return text
end

HtmlFormat.CSS = [[
body { margin: 0; padding: 0; font-family: "Noto Sans CJK SC", "Noto Sans CJK", sans-serif; line-height: 1.5; }
h2 { font-size: 1.25em; margin: 0.2em 0; }
h3 { font-size: 1.08em; margin: 0.7em 0 0.2em 0; padding-bottom: 2px; border-bottom: 1.5px solid #222; }
h4 { font-size: 1.0em; margin: 0.45em 0 0.15em 0; }
p { margin: 0.25em 0; }
ol, ul { margin: 0.15em 0; padding-left: 1.2em; }
li { margin: 0.35em 0; }
a { color: black; text-decoration: underline; }
span.person { font-weight: bold; text-decoration: underline; }
span.place { font-style: italic; text-decoration: underline; }
span.event { font-weight: bold; background-color: #d0d0d0; }
span.key { font-weight: bold; background-color: #c2c2c2; text-decoration: underline; }
a.active-cite { color: black; font-weight: bold; text-decoration: underline; }
.meta { font-size: 0.85em; }
]]

-- Underline-only indicator on the citation matching focus_page without altering list layout.
function HtmlFormat.highlight_focus(html, focus_page)
    focus_page = tonumber(focus_page)
    if not focus_page then return html end
    local pattern = string.format('<a href="page:%d">([^<]+)</a>', focus_page)
    local out = tostring(html or ""):gsub(pattern, function(label)
        return string.format('<a class="active-cite" href="page:%d">%s</a>', focus_page, label)
    end)
    return out
end

-- Extract clean plain-text body from a saved .html or .txt summary for prior context.
function HtmlFormat.extract_summary_body(raw, is_html)
    local text = tostring(raw or "")
    if is_html or text:find("<h2>AI 阅读总结</h2>", 1, true) then
        text = text:gsub('<a [^>]*>[^<]*</a>', "")
        text = text:gsub('<p class="meta">.-</p>', "")
        text = text:gsub("<h2>AI 阅读总结</h2>", "")
        text = HtmlFormat.to_text(text)
    else
        text = text:gsub("\r\n", "\n"):gsub("\r", "\n")
        local first_sep = text:find("────────────────", 1, true)
        if first_sep then
            text = text:sub(first_sep + #"────────────────")
        end
        local second_sep = text:find("────────────────", 1, true)
        if second_sep then
            text = text:sub(1, second_sep - 1)
        end
        text = text:gsub("[ \t]*〔第%d+[^〕]*〕", "")
    end
    text = text:gsub("[ \t]+\n", "\n"):gsub("\n\n\n+", "\n\n")
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    return text
end

-- Wrap the body with a header and a usage footer.
function HtmlFormat.build_document(meta, body)
    local e = HtmlFormat.escape
    return table.concat({
        "<h2>AI 阅读总结</h2>",
        string.format(
            '<p class="meta">范围：%s<br>类型：%s　生成：%s</p>',
            e(meta.range_label), e(meta.style_label), e(meta.created_at)
        ),
        body,
        string.format(
            '<p class="meta">本次用量　输入 %s · 输出 %s · 合计 %s tokens</p>',
            tostring(meta.prompt_tokens or 0), tostring(meta.completion_tokens or 0), tostring(meta.total_tokens or 0)
        ),
    }, "\n")
end

return HtmlFormat
