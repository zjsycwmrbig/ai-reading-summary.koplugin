-- Paged (non-scrolling) summary viewer. Page citations 〔第N页〕 are drawn with a
-- dotted underline and can be tapped to jump to that page of the book.
local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Size = require("ui/size")
local ButtonTable = require("ui/widget/buttontable")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local FrameContainer = require("ui/widget/container/framecontainer")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local Paginate = require("modules/paginate")
local _ = require("gettext")

local Screen = Device.screen
local FONT_NAME = "x_smallinfofont"
local MARK_PATTERN = "〔第(%d+)页〕"

-- Floating window (not fullscreen): taps outside it close the viewer.
local function window_size()
    local w, h = Screen:getWidth(), Screen:getHeight()
    return math.floor(w * 0.92), math.floor(h * 0.84)
end

local function font_size()
    local size = G_reader_settings and G_reader_settings:readSetting("ai_summary_font_size")
    return tonumber(size) or 22
end

-- A tappable page mark drawn with a dotted underline.
local Mark = Widget:extend{ text = "", face = nil, page = nil }

function Mark:init()
    self.tw = TextWidget:new{ text = self.text, face = self.face }
end

function Mark:getSize()
    return self.tw:getSize()
end

function Mark:paintTo(bb, x, y)
    self.tw:paintTo(bb, x, y)
    local size = self.tw:getSize()
    self.rect = Geom:new{ x = x, y = y, w = size.w, h = size.h }
    local dot = math.max(2, Screen:scaleBySize(2))
    local thick = math.max(1, Screen:scaleBySize(1))
    local uy = y + size.h - math.max(3, Screen:scaleBySize(4))
    local dx = 0
    while dx < size.w do
        bb:paintRect(x + dx, uy, math.min(dot, size.w - dx), thick, Blitbuffer.COLOR_BLACK)
        dx = dx + dot * 2
    end
end

function Mark:free()
    self.tw:free()
end

local SummaryPage = InputContainer:extend{
    title = "", text = "", index = 1, total = 1,
    on_prev = nil, on_next = nil, on_close = nil, on_mark = nil,
    face = nil, units = 20, rows = 10,
}

function SummaryPage:init()
    local screen_w, screen_h = Screen:getWidth(), Screen:getHeight()
    local width, height = window_size()
    local border = Size.border.window
    local pad = Screen:scaleBySize(16)
    self.dimen = Geom:new{ x = 0, y = 0, w = screen_w, h = screen_h }
    self.window = Geom:new{
        x = math.floor((screen_w - width) / 2), y = math.floor((screen_h - height) / 2),
        w = width, h = height,
    }
    self.marks = {}

    local title = TextWidget:new{
        text = string.format("%s", self.title),
        face = Font:getFace(FONT_NAME, font_size() - 2),
        bold = true,
        max_width = width - 2 * pad - 2 * border,
    }
    local nav = ButtonTable:new{
        width = width - 2 * pad - 2 * border,
        show_parent = self,
        buttons = {{
            { text = "◀ " .. (self.index > 1 and _("上一页") or _("关闭")), callback = self.on_prev },
            { text = string.format("%d / %d", self.index, self.total), enabled = false },
            { text = (self.index < self.total and _("下一页") or _("关闭")) .. " ▶", callback = self.on_next },
            { text = _("关闭"), callback = self.on_close },
        }},
    }

    self.nav = nav
    local body = VerticalGroup:new{ align = "left" }
    local used = 0
    for line in (self.text .. "\n"):gmatch("([^\n]*)\n") do
        local row
        if line == "" then
            row = TextWidget:new{ text = " ", face = self.face }
        elseif not line:find("〔第%d+页〕") then
            row = TextWidget:new{ text = line, face = self.face }
        else
            row = HorizontalGroup:new{ align = "top" }
            local pos = 1
            while pos <= #line do
                local s, e, page = line:find(MARK_PATTERN, pos)
                local stop = s and (s - 1) or #line
                if stop >= pos then
                    row[#row + 1] = TextWidget:new{ text = line:sub(pos, stop), face = self.face }
                end
                if not s then break end
                local mark = Mark:new{ text = line:sub(s, e), face = self.face, page = tonumber(page) }
                row[#row + 1] = mark
                self.marks[#self.marks + 1] = mark
                pos = e + 1
            end
        end
        body[#body + 1] = row
        used = used + row:getSize().h
    end

    local fill = height - 2 * pad - 2 * border - title:getSize().h - nav:getSize().h - used - Screen:scaleBySize(12)
    self.frame = FrameContainer:new{
        background = Blitbuffer.COLOR_WHITE,
        bordersize = border,
        radius = Size.radius.window,
        padding = pad,
        VerticalGroup:new{
            align = "left",
            title,
            VerticalSpan:new{ width = Screen:scaleBySize(8) },
            body,
            VerticalSpan:new{ width = math.max(0, fill) },
            nav,
        },
    }
    self[1] = CenterContainer:new{ dimen = self.dimen, self.frame }

    local full = Geom:new{ x = 0, y = 0, w = screen_w, h = screen_h }
    self.ges_events = {
        TapPage = { GestureRange:new{ ges = "tap", range = full } },
        SwipePage = { GestureRange:new{ ges = "swipe", range = full } },
        MultiSwipePage = { GestureRange:new{ ges = "multiswipe", range = full } },
    }
    if Device:hasKeys() then
        self.key_events = {
            Close = { { Device.input.group.Back } },
            NextPage = { { Device.input.group.PgFwd } },
            PrevPage = { { Device.input.group.PgBack } },
        }
    end
end

function SummaryPage:onShow()
    UIManager:setDirty(self, function() return "ui", self.window end)
    return true
end

function SummaryPage:onCloseWidget()
    UIManager:setDirty(nil, "partial")
end

function SummaryPage:onTapPage(_arg, ges)
    local pos = ges.pos
    -- tap outside the floating window closes it
    if not pos:intersectWith(self.window) then
        self.on_close()
        return true
    end
    local slop = Screen:scaleBySize(8)
    for _i, mark in ipairs(self.marks) do
        local r = mark.rect
        if r and pos.x >= r.x - slop and pos.x <= r.x + r.w + slop
            and pos.y >= r.y - slop and pos.y <= r.y + r.h + slop then
            if self.on_mark then self.on_mark(mark.page) end
            return true
        end
    end
    -- tap zones: left third = previous page, rest = next page (outside buttons)
    local nav_dimen = self.nav and self.nav.dimen
    if nav_dimen and pos.y >= nav_dimen.y - Screen:scaleBySize(4) then return false end
    if pos.x < Screen:getWidth() / 3 then
        if self.on_prev then self.on_prev() end
    else
        if self.on_next then self.on_next() end
    end
    return true
end

function SummaryPage:onSwipePage(_arg, ges)
    if ges.direction == "west" then
        if self.on_next then self.on_next() end
    elseif ges.direction == "east" then
        if self.on_prev then self.on_prev() end
    else
        UIManager:setDirty(nil, "full")
        return false
    end
    return true
end

function SummaryPage:onMultiSwipePage()
    self.on_close()
    return true
end

function SummaryPage:onNextPage()
    if self.on_next then self.on_next() end
    return true
end

function SummaryPage:onPrevPage()
    if self.on_prev then self.on_prev() end
    return true
end

function SummaryPage:onClose()
    self.on_close()
    return true
end

local PagedViewer = {}

local function capacity(face)
    local width, height = window_size()
    local border = Size.border.window
    local pad = Screen:scaleBySize(16)
    local sample = TextWidget:new{ text = "汉", face = face }
    local cell = sample:getSize()
    sample:free()
    local title = TextWidget:new{ text = "汉", face = Font:getFace(FONT_NAME, font_size() - 2), bold = true }
    local title_h = title:getSize().h
    title:free()
    local nav = ButtonTable:new{
        width = width - 2 * pad - 2 * border,
        buttons = {{ { text = _("关闭"), callback = function() end } }},
    }
    local nav_h = nav:getSize().h
    nav:free()
    local units = math.floor((width - 2 * pad - 2 * border) / (cell.w * 0.56))
    local avail = height - 2 * pad - 2 * border - title_h - nav_h - Screen:scaleBySize(24)
    local rows = math.floor(avail / cell.h)
    return units, rows
end

function PagedViewer.find_page_for_citation(text, book_page)
    local marker = string.format("〔第%d页〕", tonumber(book_page) or -1)
    text = tostring(text or "")
    if not text:find(marker, 1, true) then return nil end
    local face = Font:getFace(FONT_NAME, font_size())
    local units, rows = capacity(face)
    local pages = Paginate.pages(text, units, rows)
    for i, page in ipairs(pages) do
        if page:find(marker, 1, true) then return i end
    end
    return nil
end

-- opts: title, text, citations (array of {page, xpointer}), on_goto(cite), page (initial)
function PagedViewer.show(opts)
    local face = Font:getFace(FONT_NAME, font_size())
    local units, rows = capacity(face)
    local pages = Paginate.pages(opts.text, units, rows)
    local cite_by_page = {}
    for _i, cite in ipairs(opts.citations or {}) do
        cite_by_page[cite.page] = cite
    end
    local viewer
    local index = math.max(1, math.min(#pages, opts.page or 1))

    local function close()
        if viewer then UIManager:close(viewer) end
        viewer = nil
    end

    local function show_page(n)
        -- paging before the first page or after the last page closes the viewer
        if n < 1 or n > #pages then
            close()
            return
        end
        close()
        index = n
        viewer = SummaryPage:new{
            title = opts.title,
            text = pages[index],
            index = index,
            total = #pages,
            face = face,
            on_prev = function() show_page(index - 1) end,
            on_next = function() show_page(index + 1) end,
            on_close = close,
            on_mark = function(page)
                local cite = cite_by_page[page]
                if cite and opts.on_goto then
                    close()
                    opts.on_goto(cite)
                end
            end,
        }
        UIManager:show(viewer)
    end

    show_page(index)
end

PagedViewer.capacity = capacity

return PagedViewer
