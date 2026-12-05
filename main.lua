local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local LuaSettings = require("luasettings")
local NetworkMgr = require("ui/network/manager")
local SpinWidget = require("ui/widget/spinwidget")
local TextViewer = require("ui/widget/textviewer")
local Trapper = require("ui/trapper")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")
local T = require("ffi/util").template

local Batching = require("modules/batching")
local Chapters = require("modules/chapters")
local Citations = require("modules/citations")
local PagedViewer = require("modules/paged_viewer")
local DeepSeek = require("modules/deepseek")
local Notes = require("modules/notes")
local Overlap = require("modules/overlap")
local Prompts = require("modules/prompts")
local HtmlFormat = require("modules/html_format")
local HtmlViewer = require("modules/html_viewer")
local TextFormat = require("modules/text_format")
local Toast = require("modules/toast")
local Usage = require("modules/usage")

local DATA_DIR = DataStorage:getFullDataDir() or DataStorage:getDataDir()
local SETTINGS_FILE = DATA_DIR .. "/settings/ai_reading_summary.lua"
local KEY_FILE = DATA_DIR .. "/settings/ai_reading_summary.key"
local USAGE_FILE = DATA_DIR .. "/settings/ai_reading_summary_usage.json"
local DEFAULT_MAX_INPUT_CHARS = 60000
local DEFAULT_OVERLAP_CONFIRM_SECONDS = 10
local DEFAULT_FONT_SIZE = 26
local DEFAULT_VIEWER_PADDING = 4
local DEFAULT_PRIOR_CONTEXT_CHAPTERS = 3
local DEFAULT_PRIOR_CONTEXT_CHARS = 4000

local AIReadingSummary = WidgetContainer:extend{
    name = "ai_reading_summary",
    _busy = false,
}

local function trim(value)
    return tostring(value or ""):match("^%s*(.-)%s*$")
end

local function shell_quote(value)
    return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

local function number_or_zero(value)
    return tonumber(value) or 0
end

function AIReadingSummary:init()
    if not self.ui or not self.ui.document then
        return -- reader-only plugin: do nothing in the file manager
    end
    self.settings = LuaSettings:open(SETTINGS_FILE)
    if self.settings:readSetting("cite_enabled") == nil then
        self.settings:saveSetting("cite_enabled", true)
        self.settings:flush()
    end
    self.usage = Usage:new(USAGE_FILE)
    self.deepseek = DeepSeek:new{
        key_file = KEY_FILE,
    }
    self._overlap_confirmation = nil
    self:onDispatcherRegisterActions()
    if self.ui and self.ui.menu then
        self.ui.menu:registerToMainMenu(self)
    end
end

function AIReadingSummary:_has_api_key()
    local file = io.open(KEY_FILE, "rb")
    if not file then return false end
    local key = trim(file:read("*a"))
    file:close()
    return key ~= ""
end

function AIReadingSummary:_api_key_status()
    return self:_has_api_key() and _("已设置") or _("未设置")
end

function AIReadingSummary:_style_id()
    local id = self.settings:readSetting("summary_style", Prompts.DEFAULT_STYLE)
    return Prompts.get_style(id).id
end

function AIReadingSummary:_style()
    return Prompts.get_style(self:_style_id())
end

function AIReadingSummary:_max_input_chars()
    return tonumber(self.settings:readSetting("max_input_chars", DEFAULT_MAX_INPUT_CHARS))
        or DEFAULT_MAX_INPUT_CHARS
end

function AIReadingSummary:_overlap_confirm_seconds()
    local val = tonumber(self.settings:readSetting("overlap_confirm_seconds", DEFAULT_OVERLAP_CONFIRM_SECONDS))
    if not val or val < 0 then
        return DEFAULT_OVERLAP_CONFIRM_SECONDS
    end
    return val
end

function AIReadingSummary:_font_size()
    local val = tonumber(self.settings:readSetting("viewer_font_size"))
        or (G_reader_settings and tonumber(G_reader_settings:readSetting("ai_summary_font_size")))
        or DEFAULT_FONT_SIZE
    return math.max(14, math.min(40, math.floor(val)))
end

function AIReadingSummary:_viewer_padding()
    local val = tonumber(self.settings:readSetting("viewer_padding", DEFAULT_VIEWER_PADDING))
    if not val or val < 0 then return DEFAULT_VIEWER_PADDING end
    return math.min(32, math.floor(val))
end

function AIReadingSummary:_prior_context_enabled()
    return not self.settings:isFalse("prior_context_enabled")
end

function AIReadingSummary:_prior_context_chapters()
    local val = tonumber(self.settings:readSetting("prior_context_chapters", DEFAULT_PRIOR_CONTEXT_CHAPTERS))
    if not val or val < 1 then return DEFAULT_PRIOR_CONTEXT_CHAPTERS end
    return math.min(10, math.floor(val))
end

function AIReadingSummary:_prior_context_chars()
    local val = tonumber(self.settings:readSetting("prior_context_chars", DEFAULT_PRIOR_CONTEXT_CHARS))
    if not val or val < 500 then return DEFAULT_PRIOR_CONTEXT_CHARS end
    return math.min(20000, math.floor(val))
end

function AIReadingSummary:_show_message(text, timeout)
    UIManager:show(InfoMessage:new{
        text = text,
        timeout = timeout or 5,
    })
end

function AIReadingSummary:_edit_api_key()
    local dialog
    dialog = InputDialog:new{
        title = _("DeepSeek API Key"),
        input = "",
        input_hint = _("sk-..."),
        text_type = "password",
        description = _("密钥只保存在本机设置目录，不会写入总结或日志。留空取消。"),
        buttons = {
            {
                {
                    text = _("取消"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                    end,
                },
                {
                    text = _("保存"),
                    is_enter_default = true,
                    callback = function()
                        local key = trim(dialog:getInputText())
                        if key == "" then
                            UIManager:close(dialog)
                            return
                        end
                        util.makePath(KEY_FILE:match("^(.*)/[^/]+$") or ".")
                        local file = assert(io.open(KEY_FILE, "wb"))
                        file:write(key)
                        file:close()
                        os.execute("chmod 600 " .. shell_quote(KEY_FILE))
                        UIManager:close(dialog)
                        self:_show_message(_("DeepSeek API Key 已保存。"), 4)
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function AIReadingSummary:_delete_api_key()
    UIManager:show(ConfirmBox:new{
        text = _("删除本机保存的 DeepSeek API Key？"),
        ok_text = _("删除"),
        ok_callback = function()
            os.remove(KEY_FILE)
            self:_show_message(_("API Key 已删除。"), 4)
        end,
    })
end

function AIReadingSummary:_edit_custom_range()
    local dialog
    dialog = InputDialog:new{
        title = _("自定义总结范围"),
        input = "1,1",
        description = _("输入“当前章之前几章,之后几章”。例如 1,2；最大前后各 5 章。"),
        buttons = {
            {
                {
                    text = _("取消"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                    end,
                },
                {
                    text = _("开始总结"),
                    is_enter_default = true,
                    callback = function()
                        local before, after = trim(dialog:getInputText()):match("^(%d+)%s*[,，]%s*(%d+)$")
                        before, after = tonumber(before), tonumber(after)
                        if not before or not after
                            or before > Chapters.MAX_CHAPTERS_PER_SIDE
                            or after > Chapters.MAX_CHAPTERS_PER_SIDE
                        then
                            self:_show_message(
                                T(_("请输入 0-%1 之间的“前,后”章数。"),
                                    Chapters.MAX_CHAPTERS_PER_SIDE),
                                6
                            )
                            return
                        end
                        UIManager:close(dialog)
                        self:_generate(before, after)
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function AIReadingSummary:_generate(before, after, opts)
    if self._busy then
        self:_show_message(_("已有总结请求正在进行。"), 3)
        return
    end
    if not self.ui.document or self.ui.document.provider ~= "crengine" then
        self:_show_message(_("当前文档不支持稳定抽取章节文本。"), 5)
        return
    end
    if not self:_has_api_key() then
        self:_show_message(_("请先在设置中填写 DeepSeek API Key。"), 5)
        self:_edit_api_key()
        return
    end

    NetworkMgr:runWhenOnline(function()
        self:_generate_online(before, after, opts)
    end)
end

function AIReadingSummary:_generate_online(before, after, opts)
    if self._busy then return end
    self._busy = true
    self.ui:handleEvent(Event:new("CloseReaderMenu"))

    Toast.show(_("整理章节与总结范围…"))

    -- Chapter scanning may use Trapper subprocesses, which require a wrapped coroutine.
    Trapper:wrap(function()
        local ok, chapter_data, chapter_err = pcall(function()
            return Chapters:new(self.ui):range(before, after, opts)
        end)
        if not ok or not chapter_data then
            self._busy = false
            self:_show_message(_("章节提取失败：") .. tostring(chapter_err or chapter_data), 8)
            return
        end
        local latest = Notes:new(self.ui):latest()
        local overlap = Overlap.find(chapter_data.chapters, latest)
        local request_key = Overlap.request_key(chapter_data.chapters, self:_style_id())
        local now = os.time()
        local confirmation = self._overlap_confirmation
        if #overlap > 0 and not (confirmation and confirmation.key == request_key and now <= confirmation.expires_at) then
            self._overlap_confirmation = { key = request_key, expires_at = now + self:_overlap_confirm_seconds() }
            self._busy = false
            local names = {}
            for _i, chapter in ipairs(overlap) do names[#names + 1] = chapter.title end
            local label = table.concat(names, "、")
            if #label > 64 then label = label:sub(1, 61) .. "…" end
            Toast.show(T(_("本次共 %1 章 · 重复：%2；再试一次继续"), chapter_data.count, label), 5)
            return
        end
        self._overlap_confirmation = nil
        local prior_background
        if self:_prior_context_enabled() then
            local notes = Notes:new(self.ui)
            local ok_bg, bg = pcall(function()
                return Overlap.collect_prior_context(notes:list(), chapter_data.chapters, {
                    max_chapters = self:_prior_context_chapters(),
                    max_chars = self:_prior_context_chars(),
                    read_text = function(path) return notes:read(path) end,
                    clean_text = function(raw, rec)
                        return HtmlFormat.extract_summary_body(raw, rec.format == "html")
                    end,
                })
            end)
            if ok_bg then
                prior_background = bg
            else
                logger.warn("ai-reading-summary: collect prior context failed", bg)
            end
        end
        Toast.show(T(_("正在总结 · 共 %1 章 · %2"), chapter_data.count, chapter_data.range_label))
        local started, start_err = pcall(self._run_batches, self, chapter_data, prior_background)
        if not started then
            self._busy = false
            logger.err("ai-reading-summary: request setup failed", start_err)
            self:_show_message(T(_("AI 总结启动失败（共 %1 章）：%2"), chapter_data.count, tostring(start_err)), 9)
        end
    end)
end

-- Summarize batch by batch (each batch fits the input limit), appending results.
function AIReadingSummary:_run_batches(chapter_data, prior_background)
    local style = self:_style()
    local cite = self:_cite_enabled()
    local batches = Batching.build(chapter_data.chapters, self:_max_input_chars())
    local state = {
        segments = {},
        prior = "",
        usage = {
            prompt = 0, completion = 0, total = 0, hit = 0, miss = 0, elapsed = 0,
        },
        model = nil,
        response_id = nil,
    }
    local function step(i)
        local batch = batches[i]
        if #batches > 1 then
            Toast.show(T(_("第 %1/%2 批 · 共 %3 章 · %4"), i, #batches, chapter_data.count, batch.label))
        else
            Toast.show(T(_("生成中 · 共 %1 章 · %2"), chapter_data.count, batch.label))
        end

        local messages = Prompts.build_messages(style, batch.label, batch.text, {
            cite = cite,
            batch = { index = i, total = #batches, prior = state.prior },
            prior_background = prior_background,
        })

        local function accumulate_usage(result)
            local usage = result.usage or {}
            state.usage.prompt = state.usage.prompt + number_or_zero(usage.prompt_tokens)
            state.usage.completion = state.usage.completion + number_or_zero(usage.completion_tokens)
            state.usage.total = state.usage.total + number_or_zero(usage.total_tokens)
            state.usage.hit = state.usage.hit + number_or_zero(usage.prompt_cache_hit_tokens)
            state.usage.miss = state.usage.miss + number_or_zero(usage.prompt_cache_miss_tokens)
            state.usage.elapsed = state.usage.elapsed + number_or_zero(result.elapsed_sec)
            state.model = result.model or state.model
            state.response_id = result.response_id or state.response_id
        end

        local function store_body(body)
            state.segments[i] = body
            -- keep only the tail as context for the next batch
            local tail = body
            if #tail > 6000 then tail = tail:sub(-6000) end
            state.prior = HtmlFormat.to_text(Citations.strip_all(tail))
            if i < #batches then
                step(i + 1)
            else
                self:_finish_batches(chapter_data, style, batches, state, nil, i)
            end
        end

        self.deepseek:summarize({
            messages = messages,
            max_tokens = style.max_tokens,
            temperature = 0.2,
        }, function(success, result)
            local handled, err = pcall(function()
                if not success then
                    logger.warn("ai-reading-summary: DeepSeek failed", result)
                    self:_finish_batches(chapter_data, style, batches, state, tostring(result), i - 1)
                    return
                end
                accumulate_usage(result)
                local body = HtmlFormat.sanitize(result.content)

                local eligible_body = Citations.remove_from_people_sections(body)
                local event_total, event_missing = Citations.audit_event_citations(eligible_body)
                local eligible_quotes = #Citations.extract(eligible_body)
                local needs_repair = cite
                    and (event_missing > 0 or (event_total == 0 and eligible_quotes == 0))

                if needs_repair then
                    logger.info(
                        "ai-reading-summary: incomplete citations, requesting repair",
                        i, #batches, "missing", event_missing, "total", event_total
                    )
                    if #batches > 1 then
                        Toast.show(T(_("补充引用 · 第 %1/%2 批 · 共 %3 章"), i, #batches, chapter_data.count))
                    else
                        Toast.show(T(_("补充引用 · 共 %1 章 · %2"), chapter_data.count, batch.label))
                    end
                    self.deepseek:summarize({
                        messages = Prompts.build_citation_repair_messages(batch.text, body, style.id),
                        max_tokens = style.max_tokens,
                        temperature = 0,
                    }, function(repair_success, repair_result)
                        local repaired, repair_err = pcall(function()
                            if repair_success then
                                accumulate_usage(repair_result)
                                local repaired_body = HtmlFormat.sanitize(repair_result.content)
                                local repaired_eligible = Citations.remove_from_people_sections(repaired_body)
                                local _rep_total, rep_missing = Citations.audit_event_citations(repaired_eligible)
                                local rep_quotes = #Citations.extract(repaired_eligible)
                                if rep_quotes > eligible_quotes or (event_missing > 0 and rep_missing < event_missing) then
                                    body = repaired_body
                                end
                            else
                                logger.warn("ai-reading-summary: citation repair failed", repair_result)
                            end
                            store_body(body)
                        end)
                        if not repaired then
                            logger.err("ai-reading-summary: citation repair handling failed", repair_err)
                            self._busy = false
                            self:_show_message(T(_("AI 总结失败（共 %1 章）：%2"), chapter_data.count, tostring(repair_err)), 9)
                        end
                    end)
                    return
                end
                store_body(body)
            end)
            if not handled then
                logger.err("ai-reading-summary: batch handling failed", err)
                self._busy = false
                self:_show_message(T(_("AI 总结失败（共 %1 章）：%2"), chapter_data.count, tostring(err)), 9)
            end
        end)
    end

    step(1)
end

function AIReadingSummary:_finish_batches(chapter_data, style, batches, state, err, done_count)
    if done_count < 1 then
        self._busy = false
        self:_show_message(T(_("AI 总结失败（共 %1 章）：%2"), chapter_data.count, tostring(err)), 9)
        return
    end
    -- Locating quotes uses a Trapper subprocess, so run inside a wrapped coroutine.
    Trapper:wrap(function()
        local ok, e = pcall(self._save_result, self, chapter_data, style, batches, state, err, done_count)
        self._busy = false
        if not ok then
            logger.err("ai-reading-summary: finish failed", e)
            self:_show_message(T(_("保存总结失败（共 %1 章）：%2"), chapter_data.count, tostring(e)), 9)
        end
    end)
end

function AIReadingSummary:_save_result(chapter_data, style, batches, state, err, done_count)
    local body
    if #batches == 1 then
        body = state.segments[1]
    else
        local parts = {}
        for i = 1, done_count do
            parts[#parts + 1] = string.format(
                "<h3>第 %d/%d 批：%s</h3>\n%s",
                i, #batches, HtmlFormat.escape(batches[i].label), state.segments[i]
            )
        end
        body = table.concat(parts, "\n")
    end
    if err then
        body = body .. string.format("\n<p>（后续批次未完成：%s）</p>", HtmlFormat.escape(err))
    end

    local citations = {}
    body = Citations.remove_from_people_sections(body)
    local quotes = Citations.extract(body)
    local ok_loc, located = pcall(function()
        return Chapters:new(self.ui):locate_quotes(quotes, chapter_data.chapters)
    end)
    if not ok_loc then
        logger.err("ai-reading-summary: locate failed", located)
        located = {}
    end
    local located_count = 0
    for _k in pairs(located) do located_count = located_count + 1 end
    logger.info("ai-reading-summary: citation quotes", #quotes, "located", located_count)
    body, citations = Citations.apply(body, located, true)

    local usage = state.usage
    local created_at = os.date("%Y-%m-%d %H:%M:%S")
    local meta = {
        created_at = created_at,
        timestamp = os.time(),
        range_label = chapter_data.range_label,
        style_id = style.id,
        style_label = style.label,
        chapter_count = chapter_data.count,
        input_chars = chapter_data.total_chars,
        prompt_tokens = usage.prompt,
        completion_tokens = usage.completion,
        total_tokens = usage.total,
        cache_hit_tokens = usage.hit,
        cache_miss_tokens = usage.miss,
        anchor_xpointer = chapter_data.current_xpointer,
        current_chapter_title = chapter_data.current_chapter_title,
        covered_chapters = chapter_data.chapters,
        model = state.model,
        response_id = state.response_id,
        citations = citations,
        batch_count = #batches,
        partial = err and true or nil,
    }
    local html_note = HtmlFormat.build_document(meta, body)
    local note_text = TextFormat.build_note(meta, HtmlFormat.to_text(body))

    local saved, save_result = pcall(function()
        return Notes:new(self.ui):save(meta, note_text, html_note)
    end)

    self.usage:record{
        created_at = created_at,
        book_title = self.ui.doc_props and self.ui.doc_props.display_title or "",
        book_file = self.ui.document.file,
        range_label = meta.range_label,
        style_id = meta.style_id,
        style_label = meta.style_label,
        chapter_count = meta.chapter_count,
        input_chars = meta.input_chars,
        prompt_tokens = usage.prompt,
        completion_tokens = usage.completion,
        total_tokens = usage.total,
        cache_hit_tokens = usage.hit,
        cache_miss_tokens = usage.miss,
        elapsed_sec = usage.elapsed,
        model = state.model,
        response_id = state.response_id,
    }

    if not saved then
        logger.err("ai-reading-summary: cannot save note", save_result)
        self:_open_html(html_note, citations)
        return
    end

    if err then
        Toast.show(T(_("已保存部分总结 · 共 %1 章 · 完成 %2/%3 批"), chapter_data.count, done_count, #batches))
    else
        Toast.show(T(_("总结完成 · 共 %1 章 · %2"), chapter_data.count, chapter_data.range_label))
    end
    self:_open_html(html_note, citations)
end

function AIReadingSummary:_goto_citation(cite)
    local doc = self.ui.document
    if cite.xpointer and self.ui.rolling and doc:isXPointerInDocument(cite.xpointer) then
        if self.ui.link then self.ui.link:addCurrentLocationToStack() end
        self.ui.rolling:onGotoXPointer(cite.xpointer)
    elseif cite.page then
        self.ui:handleEvent(Event:new("GotoPage", cite.page))
    end
end

function AIReadingSummary:_open_html(html, citations, focus_page)
    HtmlViewer.show{
        html = html,
        citations = citations,
        focus_page = focus_page,
        font_size = self:_font_size(),
        padding = self:_viewer_padding(),
        on_goto = function(cite) self:_goto_citation(cite) end,
    }
end

function AIReadingSummary:_open_viewer(title, text, citations, initial_page)
    PagedViewer.show{
        title = title or _("AI 阅读总结"),
        text = text,
        citations = citations,
        page = initial_page,
        on_goto = function(cite) self:_goto_citation(cite) end,
    }
end

function AIReadingSummary:_open_record(record)
    local text = Notes:new(self.ui):read(record.text_path)
    if not text then
        self:_show_message(_("无法读取这份总结文件。"), 5)
        return
    end
    self.ui:handleEvent(Event:new("CloseReaderMenu"))
    local cite
    local is_plot = (record.style_id == "plot" or not record.style_id)
    if is_plot and #(record.citations or {}) > 0 then
        local current_page = self.ui:getCurrentPage()
        cite = Overlap.nearest_citation_for_page(record, current_page)
        if not cite and #(record.covered_chapters or {}) == 0 then
            local ok, title = pcall(function()
                local toc = self.ui.toc
                if not toc then return nil end
                toc:fillToc()
                local index = toc:getAccurateTocIndexByXPointer(self.ui.document:getXPointer(), true)
                local item = index and toc.toc[index]
                if not item then return nil end
                return toc:cleanUpTocTitle(item.title or "")
            end)
            if ok then
                cite = Overlap.nearest_citation_for_title(record, title, current_page)
            end
        end
    end
    if record.format == "html" then
        self:_open_html(text, record.citations, cite and cite.page)
        return
    end
    local initial_page = cite and PagedViewer.find_page_for_citation(text, cite.page)
    self:_open_viewer(record.range_label, text, record.citations, initial_page)
end

function AIReadingSummary:_open_latest()
    local ok, record = pcall(function() return Notes:new(self.ui):latest() end)
    if not ok or not record then
        self:_show_message(_("这本书还没有 AI 总结"), 4)
        return
    end
    self:_open_record(record)
end

function AIReadingSummary:_record_items()
    local records = Notes:new(self.ui):list()
    local items = {}
    for i = #records, 1, -1 do
        local record = records[i]
        items[#items + 1] = {
            text = string.format(
                "%s  %s  %s  %d tokens",
                record.created_at or "?",
                record.style_label or "?",
                record.range_label or "?",
                record.total_tokens or 0
            ),
            keep_menu_open = true,
            callback = function()
                self:_open_record(record)
            end,
        }
    end
    if #items == 0 then
        items[1] = { text = _("这本书还没有 AI 总结"), enabled = false }
    end
    return items
end

function AIReadingSummary:_cite_enabled()
    return true
end

function AIReadingSummary:_after_items()
    local items = {}
    for _i, n in ipairs({ 1, 2, 3, 5 }) do
        items[#items + 1] = {
            text = T(_("本章及之后 %1 章"), n),
            keep_menu_open = true,
            callback = function()
                self:_generate(0, n)
            end,
        }
    end
    return items
end

function AIReadingSummary:onDispatcherRegisterActions()
    Dispatcher:registerAction("ai_summary_current", {
        category = "none", event = "AISummaryCurrent", title = _("AI 总结本章"), reader = true,
    })
    Dispatcher:registerAction("ai_summary_next", {
        category = "none", event = "AISummaryNext", title = _("AI 总结本章及之后 2 章"), reader = true,
    })
    Dispatcher:registerAction("ai_summary_open_last", {
        category = "none", event = "AISummaryOpenLast", title = _("打开最近 AI 总结"), reader = true,
    })
end

function AIReadingSummary:onAISummaryCurrent() self:_generate(0, 0); return true end
function AIReadingSummary:onAISummaryNext() self:_generate(0, 2); return true end
function AIReadingSummary:onAISummaryOpenLast() self:_open_latest(); return true end

function AIReadingSummary:_show_usage()
    local totals = self.usage:summary()
    local cache_percent = totals.prompt_tokens > 0
        and math.floor(totals.cache_hit_tokens / totals.prompt_tokens * 100 + 0.5)
        or 0
    local text = table.concat({
        _("AI 阅读总结用量"),
        "",
        T(_("请求次数：%1"), totals.requests),
        T(_("输入 tokens：%1"), totals.prompt_tokens),
        T(_("输出 tokens：%1"), totals.completion_tokens),
        T(_("合计 tokens：%1"), totals.total_tokens),
        "",
        T(_("缓存命中：%1 tokens"), totals.cache_hit_tokens),
        T(_("缓存未命中：%1 tokens"), totals.cache_miss_tokens),
        T(_("输入缓存命中率：%1%%"), cache_percent),
    }, "\n")
    UIManager:show(TextViewer:new{
        title = _("用量统计"),
        text = text,
        text_type = "general",
    })
end

function AIReadingSummary:_clear_usage()
    UIManager:show(ConfirmBox:new{
        text = _("清空本机保存的 token 用量记录？总结笔记不会删除。"),
        ok_text = _("清空"),
        ok_callback = function()
            self.usage:clear()
            self:_show_message(_("用量记录已清空。"), 4)
        end,
    })
end

function AIReadingSummary:_edit_font_size()
    local spin = SpinWidget:new{
        title_text = _("总结字体大小"),
        info_text = _("调整 AI 总结浮窗的正文字号（默认 26）。"),
        value = self:_font_size(),
        value_min = 14,
        value_max = 40,
        value_step = 1,
        default_value = DEFAULT_FONT_SIZE,
        ok_text = _("保存"),
        cancel_text = _("取消"),
        callback = function(s)
            self.settings:saveSetting("viewer_font_size", s.value)
            self.settings:flush()
            if G_reader_settings then
                G_reader_settings:saveSetting("ai_summary_font_size", s.value)
            end
        end,
    }
    UIManager:show(spin)
end

function AIReadingSummary:_edit_viewer_padding()
    local spin = SpinWidget:new{
        title_text = _("总结窗口内边距"),
        info_text = _("调整 AI 总结浮窗四周的留白内边距（默认 4）。"),
        value = self:_viewer_padding(),
        value_min = 0,
        value_max = 32,
        value_step = 2,
        default_value = DEFAULT_VIEWER_PADDING,
        ok_text = _("保存"),
        cancel_text = _("取消"),
        callback = function(s)
            self.settings:saveSetting("viewer_padding", s.value)
            self.settings:flush()
        end,
    }
    UIManager:show(spin)
end

function AIReadingSummary:_edit_prior_context_chapters()
    local spin = SpinWidget:new{
        title_text = _("前置背景章数上限"),
        info_text = _("最多携带多少章相邻的前置总结作为背景（默认 3 章）。"),
        value = self:_prior_context_chapters(),
        value_min = 1,
        value_max = 10,
        value_step = 1,
        default_value = DEFAULT_PRIOR_CONTEXT_CHAPTERS,
        ok_text = _("保存"),
        cancel_text = _("取消"),
        callback = function(s)
            self.settings:saveSetting("prior_context_chapters", s.value)
            self.settings:flush()
        end,
    }
    UIManager:show(spin)
end

function AIReadingSummary:_edit_prior_context_chars()
    local spin = SpinWidget:new{
        title_text = _("前置背景字数上限"),
        info_text = _("前置总结背景最多发送多少字（默认 4000 字）。"),
        value = self:_prior_context_chars(),
        value_min = 500,
        value_max = 20000,
        value_step = 500,
        default_value = DEFAULT_PRIOR_CONTEXT_CHARS,
        ok_text = _("保存"),
        cancel_text = _("取消"),
        callback = function(s)
            self.settings:saveSetting("prior_context_chars", s.value)
            self.settings:flush()
        end,
    }
    UIManager:show(spin)
end

function AIReadingSummary:_edit_overlap_seconds()
    local dialog
    dialog = InputDialog:new{
        title = _("重复确认间隔（秒）"),
        input = tostring(self:_overlap_confirm_seconds()),
        description = _("检测到与上次总结章节重复时，在此秒数内再次点击可直接继续。默认 10 秒，设为 0 则每次都需二次确认。"),
        buttons = {
            {
                {
                    text = _("取消"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                    end,
                },
                {
                    text = _("保存"),
                    is_enter_default = true,
                    callback = function()
                        local value = tonumber(trim(dialog:getInputText()))
                        if not value or value < 0 or value > 600 then
                            self:_show_message(_("请输入 0-600 之间的秒数。"), 5)
                            return
                        end
                        self.settings:saveSetting("overlap_confirm_seconds", math.floor(value))
                        self.settings:flush()
                        UIManager:close(dialog)
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function AIReadingSummary:_edit_max_chars()
    local dialog
    dialog = InputDialog:new{
        title = _("单次发送上限"),
        input = tostring(self:_max_input_chars()),
        description = _("单位为章节正文字符数。默认 60000；过大会增加内存和费用。"),
        buttons = {
            {
                {
                    text = _("取消"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                    end,
                },
                {
                    text = _("保存"),
                    is_enter_default = true,
                    callback = function()
                        local value = tonumber(trim(dialog:getInputText()))
                        if not value or value < 5000 or value > 200000 then
                            self:_show_message(_("请输入 5000-200000 之间的数值。"), 5)
                            return
                        end
                        self.settings:saveSetting("max_input_chars", value)
                        self.settings:flush()
                        UIManager:close(dialog)
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function AIReadingSummary:_style_menu_items()
    local items = {}
    for _i, style in ipairs(Prompts.STYLES) do
        items[#items + 1] = {
            text = style.label,
            radio = true,
            checked_func = function()
                return self:_style_id() == style.id
            end,
            keep_menu_open = true,
            callback = function()
                self.settings:saveSetting("summary_style", style.id)
                self.settings:flush()
            end,
        }
    end
    return items
end

function AIReadingSummary:addToMainMenu(menu_items)
    menu_items.ai_reading_summary = {
        text = _("AI 阅读总结"),
        enabled_func = function()
            return self.ui.document and self.ui.document.provider == "crengine"
        end,
        sub_item_table_func = function()
            local current_chapter
            if self.ui.toc then
                current_chapter = self.ui.toc:getTocTitleOfCurrentPage()
            end
            return {
                {
                    text_func = function()
                        if not self.ui.toc then
                            return _("当前章节：未识别")
                        end
                        pcall(self.ui.toc.fillToc, self.ui.toc)
                        if self.ui.toc.toc and #self.ui.toc.toc <= 2 then
                            return _("当前章节：开始总结时自动按标题分章")
                        end
                        if current_chapter and current_chapter ~= "" then
                            return T(_("当前章节：%1"), current_chapter)
                        end
                        return _("当前章节：未识别")
                    end,
                    enabled = false,
                },
                {
                    text_func = function()
                        return T(_("总结类型：%1"), self:_style().label)
                    end,
                    sub_item_table = self:_style_menu_items(),
                },
                {
                    text = _("打开最近总结"),
                    callback = function()
                        self:_open_latest()
                    end,
                },
                {
                    text = _("总结本章"),
                    callback = function()
                        self:_generate(0, 0)
                    end,
                },
                {
                    text = _("总结本章及之后几章"),
                    sub_item_table = self:_after_items(),
                    separator = true,
                },
                {
                    text = _("总结前后各 1 章"),
                    keep_menu_open = true,
                    callback = function()
                        self:_generate(1, 1)
                    end,
                },
                {
                    text = _("总结前后各 2 章"),
                    keep_menu_open = true,
                    callback = function()
                        self:_generate(2, 2)
                    end,
                },
                {
                    text = _("自定义前后章数…"),
                    keep_menu_open = true,
                    callback = function()
                        self:_edit_custom_range()
                    end,
                    separator = true,
                },
                {
                    text = _("查看本书 AI 总结"),
                    sub_item_table_func = function()
                        return self:_record_items()
                    end,
                },
                {
                    text = _("用量统计"),
                    keep_menu_open = true,
                    callback = function()
                        self:_show_usage()
                    end,
                },
                {
                    text = _("设置"),
                    sub_item_table = {
                        {
                            text_func = function()
                                return T(_("DeepSeek API Key：%1"), self:_api_key_status())
                            end,
                            keep_menu_open = true,
                            callback = function()
                                self:_edit_api_key()
                            end,
                        },
                        {
                            text = _("删除 API Key"),
                            enabled_func = function()
                                return self:_has_api_key()
                            end,
                            keep_menu_open = true,
                            callback = function()
                                self:_delete_api_key()
                            end,
                        },
                        {
                            text = T(_("模型：%1"), DeepSeek.MODEL),
                            enabled = false,
                        },
                        {
                            text_func = function()
                                return T(_("单次发送上限：%1 汉字"), self:_max_input_chars())
                            end,
                            keep_menu_open = true,
                            callback = function()
                                self:_edit_max_chars()
                            end,
                        },
                        {
                            text_func = function()
                                return T(_("重复确认间隔：%1 秒"), self:_overlap_confirm_seconds())
                            end,
                            keep_menu_open = true,
                            callback = function()
                                self:_edit_overlap_seconds()
                            end,
                        },
                        {
                            text_func = function()
                                return T(_("笔记字体大小：%1"), self:_font_size())
                            end,
                            keep_menu_open = true,
                            callback = function()
                                self:_edit_font_size()
                            end,
                        },
                        {
                            text_func = function()
                                return T(_("笔记窗口内边距：%1"), self:_viewer_padding())
                            end,
                            keep_menu_open = true,
                            callback = function()
                                self:_edit_viewer_padding()
                            end,
                        },
                        {
                            text = _("前置总结作背景"),
                            checked_func = function()
                                return self:_prior_context_enabled()
                            end,
                            keep_menu_open = true,
                            callback = function()
                                self.settings:saveSetting("prior_context_enabled", not self:_prior_context_enabled())
                                self.settings:flush()
                            end,
                        },
                        {
                            text_func = function()
                                return T(_("前置背景章数上限：%1 章"), self:_prior_context_chapters())
                            end,
                            enabled_func = function()
                                return self:_prior_context_enabled()
                            end,
                            keep_menu_open = true,
                            callback = function()
                                self:_edit_prior_context_chapters()
                            end,
                        },
                        {
                            text_func = function()
                                return T(_("前置背景字数上限：%1 字"), self:_prior_context_chars())
                            end,
                            enabled_func = function()
                                return self:_prior_context_enabled()
                            end,
                            keep_menu_open = true,
                            callback = function()
                                self:_edit_prior_context_chars()
                            end,
                        },
                        {
                            text = _("清空用量记录"),
                            keep_menu_open = true,
                            callback = function()
                                self:_clear_usage()
                            end,
                        },
                    },
                },
                {
                    text = _("隐私与格式说明"),
                    enabled = false,
                    help_text = _("只发送所选章节正文及可选的前置总结。浮窗以 HTML 排版并附页码跳转链接，同时保存纯文本书签笔记。"),
                },
            }
        end,
    }
end

return AIReadingSummary
