local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local InputContainer = require("ui/widget/container/inputcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")

local Screen = Device.screen

local Toast = InputContainer:extend{
    text = "",
    timeout = 2.5,
    toast = true,
}

function Toast:init()
    local margin = Screen:scaleBySize(8)
    local padding = Screen:scaleBySize(6)
    local max_width = math.floor(Screen:getWidth() * 0.72)
    local label = TextWidget:new{
        text = self.text,
        face = Font:getFace("x_smallinfofont"),
        max_width = max_width,
        truncate_with_ellipsis = true,
    }
    self.frame = FrameContainer:new{
        background = Blitbuffer.COLOR_WHITE,
        bordersize = Screen:scaleBySize(1),
        margin = 0,
        padding = padding,
        label,
    }
    local size = self.frame:getSize()
    self.dimen = Geom:new{
        x = margin,
        y = margin,
        w = size.w,
        h = size.h,
    }
    self[1] = self.frame
end

function Toast:onShow()
    UIManager:setDirty(self, function()
        return "ui", self.dimen
    end)
    if self.timeout then
        self.close_callback = function()
            self.close_callback = nil
            UIManager:close(self)
        end
        UIManager:scheduleIn(self.timeout, self.close_callback)
    end
    return true
end

function Toast:onTapClose()
    UIManager:close(self)
    return false
end

function Toast:onAnyKeyPressed()
    UIManager:close(self)
    return false
end

function Toast:onGesture()
    UIManager:close(self)
    return false
end

function Toast:onKeyPress()
    return false
end

function Toast:onKeyRepeat()
    return false
end

function Toast:onCloseWidget()
    if self.close_callback then
        UIManager:unschedule(self.close_callback)
        self.close_callback = nil
    end
    UIManager:setDirty(nil, function()
        return "ui", self.dimen
    end)
end

local Toasts = {
    current = nil,
}

function Toasts.show(text, timeout)
    if Toasts.current then
        UIManager:close(Toasts.current)
    end
    local toast = Toast:new{
        text = tostring(text or ""):gsub("[%c]+", " "),
        timeout = timeout,
    }
    Toasts.current = toast
    UIManager:show(toast, nil, nil, toast.dimen.x, toast.dimen.y)
end

return Toasts
