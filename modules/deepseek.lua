local UIManager = require("ui/uimanager")
local logger = require("logger")
local rapidjson = require("rapidjson")

local DeepSeek = {}
DeepSeek.__index = DeepSeek

local ENDPOINT = "https://api.deepseek.com/chat/completions"
local MODEL = "deepseek-flash"
local active_requests = 0

function DeepSeek:new(opts)
    opts = opts or {}
    return setmetatable({
        key_file = opts.key_file,
        endpoint = opts.endpoint or ENDPOINT,
        model = opts.model or MODEL,
    }, self)
end

function DeepSeek._read_key(path)
    local file = io.open(path, "rb")
    if not file then return nil end
    local key = file:read("*a")
    file:close()
    key = tostring(key or ""):match("^%s*(.-)%s*$")
    return key ~= "" and key or nil
end

function DeepSeek:summarize(opts, callback)
    local api_key = DeepSeek._read_key(self.key_file)
    if not api_key then
        callback(false, "尚未设置 DeepSeek API Key")
        return
    end

    local body = rapidjson.encode({
        model = self.model,
        messages = opts.messages,
        temperature = opts.temperature or 0.2,
        max_tokens = opts.max_tokens or 1700,
        thinking = { type = "disabled" },
        stream = false,
    })

    UIManager:initLooper()
    if not UIManager.looper then
        -- Turbo is unavailable on some platforms (e.g. emulator/desktop): use blocking luasocket.
        UIManager:scheduleIn(0.2, function()
            local ok, err = pcall(function()
                local ltn12 = require("ltn12")
                local https = require("ssl.https")
                local chunks = {}
                local started = os.time()
                local _r, code = https.request{
                    url = self.endpoint,
                    method = "POST",
                    headers = {
                        ["Authorization"] = "Bearer " .. api_key,
                        ["Content-Type"] = "application/json",
                        ["Content-Length"] = tostring(#body),
                    },
                    source = ltn12.source.string(body),
                    sink = ltn12.sink.table(chunks),
                }
                if code ~= 200 then
                    callback(false, string.format("DeepSeek 返回 HTTP %s", tostring(code)))
                    return
                end
                local payload = rapidjson.decode(table.concat(chunks))
                local choice = payload and payload.choices and payload.choices[1]
                local content = choice and choice.message and choice.message.content
                if not content or content == "" then
                    callback(false, "DeepSeek 返回了空总结")
                    return
                end
                callback(true, {
                    content = content,
                    usage = payload.usage or {},
                    model = payload.model or self.model,
                    response_id = payload.id,
                    elapsed_sec = os.time() - started,
                })
            end)
            if not ok then
                logger.err("ai-reading-summary: blocking request failed", err)
                pcall(callback, false, tostring(err))
            end
        end)
        return
    end
    active_requests = active_requests + 1
    UIManager:setInputTimeout()

    UIManager.looper:add_callback(function()
        local responded = false
        local function finish(success, value)
            if responded then return end
            responded = true
            local callback_ok, callback_err = pcall(callback, success, value)
            if not callback_ok then
                logger.err("ai-reading-summary: response callback failed", callback_err)
            end
        end

        local ok, err = pcall(function()
            local turbo = require("turbo")
            turbo.log.categories.success = false
            turbo.log.categories.warning = false
            local client = turbo.async.HTTPClient({ verify_ca = false })
            local started = os.time()
            local res = coroutine.yield(client:fetch(self.endpoint, {
                method = "POST",
                body = body,
                connect_timeout = 15,
                request_timeout = 90,
                user_agent = "KOReader-AIReadingSummary/0.1",
                on_headers = function(headers)
                    headers:add("Authorization", "Bearer " .. api_key)
                    headers:add("Content-Type", "application/json")
                    headers:add("Accept", "application/json")
                end,
            }))
            local elapsed = os.time() - started

            active_requests = math.max(0, active_requests - 1)
            if active_requests == 0 then
                UIManager:resetInputTimeout()
            end

            if not res or res.error then
                local message = res and res.error and res.error.message or "网络请求失败"
                finish(false, message)
                return
            end
            if res.code ~= 200 then
                finish(false, string.format("DeepSeek 返回 HTTP %s", tostring(res.code)))
                return
            end

            local payload, decode_err = rapidjson.decode(res.body or "")
            if not payload then
                finish(false, "无法解析 DeepSeek 响应：" .. tostring(decode_err))
                return
            end
            local choice = payload.choices and payload.choices[1]
            local content = choice and choice.message and choice.message.content
            if not content or content == "" then
                finish(false, "DeepSeek 返回了空总结")
                return
            end

            finish(true, {
                content = content,
                usage = payload.usage or {},
                model = payload.model or self.model,
                response_id = payload.id,
                elapsed_sec = elapsed,
            })
        end)

        if not ok then
            active_requests = math.max(0, active_requests - 1)
            if active_requests == 0 then
                UIManager:resetInputTimeout()
            end
            logger.err("ai-reading-summary: request failed", err)
            finish(false, tostring(err))
        end
    end)
end

DeepSeek.MODEL = MODEL
DeepSeek.ENDPOINT = ENDPOINT

return DeepSeek
