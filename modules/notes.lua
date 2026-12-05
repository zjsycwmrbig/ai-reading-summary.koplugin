local DocSettings = require("docsettings")
local Event = require("ui/event")
local lfs = require("libs/libkoreader-lfs")
local rapidjson = require("rapidjson")
local util = require("util")

local Notes = {}
Notes.__index = Notes

local function safe_filename(value)
    value = tostring(value or ""):gsub("[/\\:%*%?\"<>|]", "_")
    value = value:gsub("%s+", " ")
    return value
end

local function write_file(path, content)
    util.makePath(path:match("^(.*)/[^/]+$") or ".")
    local file = assert(io.open(path, "wb"))
    file:write(content)
    file:close()
end

function Notes:new(ui)
    return setmetatable({
        ui = ui,
    }, self)
end

function Notes:_dir()
    local dir = DocSettings:getSidecarDir(self.ui.document.file) .. "/ai_summaries"
    util.makePath(dir)
    return dir
end

function Notes:_read_index(dir)
    local path = dir .. "/index.json"
    if lfs.attributes(path, "mode") ~= "file" then
        return { version = 1, records = {} }
    end
    local data = rapidjson.load(path)
    if type(data) ~= "table" then
        return { version = 1, records = {} }
    end
    data.records = type(data.records) == "table" and data.records or {}
    return data
end

function Notes:_write_index(dir, data)
    local path = dir .. "/index.json"
    local tmp = path .. ".tmp"
    rapidjson.dump(data, tmp, { pretty = true })
    os.remove(path)
    os.rename(tmp, path)
end

-- text: plain text (used for the KOReader note); html: optional rich version saved as the sidecar.
function Notes:save(meta, text, html)
    local dir = self:_dir()
    local stamp = os.date("%Y%m%d-%H%M%S")
    local base = safe_filename(
        string.format("%s_%s_%s", stamp, meta.style_id or "summary", meta.range_label or "")
    )
    local ext = html and ".html" or ".txt"
    local text_path = dir .. "/" .. base .. ext
    local suffix = 2
    while lfs.attributes(text_path, "mode") == "file" do
        text_path = dir .. "/" .. base .. "_" .. suffix .. ext
        suffix = suffix + 1
    end
    write_file(text_path, html or text)

    local annotation = {
        page = meta.anchor_xpointer,
        chapter = meta.current_chapter_title,
        note = text,
        datetime = meta.created_at,
        ai_summary = true,
        ai_summary_file = text_path,
        ai_summary_range = meta.range_label,
        ai_summary_style = meta.style_id,
        ai_total_tokens = meta.total_tokens,
    }
    local index = self.ui.annotation:addItem(annotation)
    self.ui.doc_settings:saveSetting("annotations", self.ui.annotation.annotations)
    self.ui.doc_settings:flush()
    self.ui:handleEvent(Event:new("AnnotationsModified", {
        annotation,
        nb_notes_added = 1,
        index_modified = index,
    }))

    local data = self:_read_index(dir)
    local record = {
        created_at = meta.created_at,
        timestamp = meta.timestamp,
        range_label = meta.range_label,
        style_id = meta.style_id,
        style_label = meta.style_label,
        chapter_count = meta.chapter_count,
        input_chars = meta.input_chars,
        prompt_tokens = meta.prompt_tokens,
        completion_tokens = meta.completion_tokens,
        total_tokens = meta.total_tokens,
        cache_hit_tokens = meta.cache_hit_tokens,
        cache_miss_tokens = meta.cache_miss_tokens,
        text_path = text_path,
        anchor_xpointer = meta.anchor_xpointer,
        citations = meta.citations,
        batch_count = meta.batch_count,
        partial = meta.partial,
        covered_chapters = meta.covered_chapters,
        format = html and "html" or nil,
    }
    data.records[#data.records + 1] = record
    self:_write_index(dir, data)

    return text_path, record
end

function Notes:list()
    local dir = self:_dir()
    return self:_read_index(dir).records
end

function Notes:latest()
    local records = self:list()
    return records[#records]
end

function Notes:read(path)
    local file = io.open(path, "rb")
    if not file then return nil end
    local text = file:read("*a")
    file:close()
    return text
end

return Notes
