-- Floating HTML summary viewer (MuPDF based). Page citations are real links
-- (<a href="page:N">); paging past either end, or tapping outside, closes it.
local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HtmlFormat = require("modules/html_format")
local InputContainer = require("ui/widget/container/inputcontainer")
local ScrollHtmlWidget = require("ui/widget/scrollhtmlwidget")
local Size = require("ui/size")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local logger = require("logger")
local _ = require("gettext")

local Screen = Device.screen

local DEFAULT_FONT_SIZE = 26
local DEFAULT_PADDING = 4

local function resolve_font_size(explicit)
    if tonumber(explicit) then return tonumber(explicit) end
    local size = G_reader_settings and G_reader_settings:readSetting("ai_summary_font_size")
    return tonumber(size) or DEFAULT_FONT_SIZE
end

local Viewer = InputContainer:extend{
    html = "", citations = nil, focus_page = nil, font_size = nil, padding = nil, on_goto = nil,
}

function Viewer:init()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local ww, wh = math.floor(sw * 0.94), math.floor(sh * 0.86)
    local border = Size.border.window
    local pad = Screen:scaleBySize(tonumber(self.padding) or DEFAULT_PADDING)
    local fs = resolve_font_size(self.font_size)
    self.dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }
    self.window = Geom:new{ x = math.floor((sw - ww) / 2), y = math.floor((sh - wh) / 2), w = ww, h = wh }
    local inner_w = ww - 2 * pad - 2 * border

    self.cite_by_page = {}
    for _i, cite in ipairs(self.citations or {}) do
        self.cite_by_page[cite.page] = cite
    end

    self.nav = ButtonTable:new{
        width = inner_w,
        show_parent = self,
        buttons = {{
            { id = "prev", text = "◀ " .. _("上一页"), callback = function() self:flip(-1) end },
            { id = "page", text = "1 / 1", enabled = false },
            { id = "next", text = _("下一页") .. " ▶", callback = function() self:flip(1) end },
            { id = "close", text = _("关闭"), callback = function() self:close() end },
        }},
    }
    local rendered_html = HtmlFormat.highlight_focus(self.html, self.focus_page)
    local html_h = wh - 2 * pad - 2 * border - self.nav:getSize().h - Screen:scaleBySize(6)
    self.html_widget = ScrollHtmlWidget:new{
        html_body = rendered_html,
        css = HtmlFormat.CSS,
        default_font_size = Screen:scaleBySize(fs),
        width = inner_w,
        height = html_h,
        text_scroll_span = Screen:scaleBySize(6),
        dialog = self,
        html_link_tapped_callback = function(link)
            self:on_link(link)
        end,
    }
    self.html_widget:setTapScrollEnabled(false) -- we handle tap zones ourselves

    self[1] = CenterContainer:new{
        dimen = self.dimen,
        FrameContainer:new{
            background = Blitbuffer.COLOR_WHITE,
            bordersize = border,
            radius = Size.radius.window,
            padding = pad,
            VerticalGroup:new{ align = "left", self.html_widget, self.nav },
        },
    }

    local full = self.dimen
    self.ges_events = {
        TapView = { GestureRange:new{ ges = "tap", range = full } },
        SwipeView = { GestureRange:new{ ges = "swipe", range = full } },
        MultiSwipeView = { GestureRange:new{ ges = "multiswipe", range = full } },
    }
    if Device:hasKeys() then
        self.key_events = {
            Close = { { Device.input.group.Back } },
            NextView = { { Device.input.group.PgFwd } },
            PrevView = { { Device.input.group.PgBack } },
        }
    end
    if self.focus_page then
        local target_page = self:find_link_page("page:" .. tostring(self.focus_page))
        local hb = self.html_widget.htmlbox_widget
        if target_page and target_page >= 1 and target_page <= (hb.page_count or 1) and target_page ~= hb.page_number then
            hb:setPageNumber(target_page)
            self.html_widget:_updateScrollBar()
            hb:freeBb()
            hb:_render()
        end
    end
    self:update_nav()
end

function Viewer:find_link_page(target_uri)
    local hb = self.html_widget and self.html_widget.htmlbox_widget
    local doc = hb and hb.document
    if not doc then return nil end
    local count = hb.page_count or 1
    for p = 1, count do
        local page = doc:openPage(p)
        if page then
            local links = page:getPageLinks()
            page:close()
            for _i, link in ipairs(links or {}) do
                local uri = link.uri or link.url
                if uri == target_uri then
                    return p
                end
            end
        end
    end
end

function Viewer:pages()
    local hb = self.html_widget.htmlbox_widget
    return hb.page_number or 1, hb.page_count or 1
end

function Viewer:update_nav()
    local page, count = self:pages()
    local function set(id, text)
        local button = self.nav:getButtonById(id)
        if button then
            button:setText(text, button.width)
            UIManager:setDirty(self, function() return "ui", button.dimen end)
        end
    end
    set("prev", "◀ " .. (page > 1 and _("上一页") or _("关闭")))
    set("page", string.format("%d / %d", page, count))
    set("next", (page < count and _("下一页") or _("关闭")) .. " ▶")
end

function Viewer:close()
    UIManager:close(self)
end

-- direction: -1 / 1. Paging beyond the first/last page closes the viewer.
function Viewer:flip(direction)
    local page, count = self:pages()
    if (direction < 0 and page <= 1) or (direction > 0 and page >= count) then
        self:close()
        return
    end
    self.html_widget:scrollText(direction)
    self:update_nav()
    UIManager:setDirty(self, function() return "ui", self.window end)
end

function Viewer:on_link(link)
    local uri = link and (link.uri or link.url) or ""
    local page = tonumber(tostring(uri):match("page:(%d+)"))
    local cite = page and self.cite_by_page[page]
    logger.info("ai-reading-summary: html link", uri, cite and "found" or "missing")
    if cite and self.on_goto then
        self:close()
        self.on_goto(cite)
    end
end

function Viewer:onShow()
    UIManager:setDirty(self, function() return "ui", self.window end)
    return true
end

function Viewer:onCloseWidget()
    UIManager:setDirty(nil, "partial")
end

function Viewer:onTapView(_arg, ges)
    local pos = ges.pos
    if not pos:intersectWith(self.window) then
        self:close()
        return true
    end
    local nav = self.nav.dimen
    if nav and pos.y >= nav.y - Screen:scaleBySize(4) then
        return false -- let the buttons handle it
    end
    -- links first
    local hb = self.html_widget.htmlbox_widget
    local ok, link = pcall(function()
        local p = hb:getPosFromAbsPos(pos)
        return p and hb:getLinkByPosition(p)
    end)
    if ok and link then
        self:on_link(link)
        return true
    end
    if pos.x < Screen:getWidth() / 3 then
        self:flip(-1)
    else
        self:flip(1)
    end
    return true
end

function Viewer:onSwipeView(_arg, ges)
    if ges.direction == "west" or ges.direction == "north" then
        self:flip(1)
    elseif ges.direction == "east" or ges.direction == "south" then
        self:flip(-1)
    else
        UIManager:setDirty(nil, "full")
        return false
    end
    return true
end

function Viewer:onMultiSwipeView()
    self:close()
    return true
end

function Viewer:onNextView() self:flip(1); return true end
function Viewer:onPrevView() self:flip(-1); return true end
function Viewer:onClose() self:close(); return true end

return {
    -- opts: html, citations, focus_page, font_size, padding, on_goto(cite)
    show = function(opts)
        UIManager:show(Viewer:new{
            html = opts.html,
            citations = opts.citations,
            focus_page = opts.focus_page,
            font_size = opts.font_size,
            padding = opts.padding,
            on_goto = opts.on_goto,
        })
    end,
}
