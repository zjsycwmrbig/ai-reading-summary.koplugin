local UIManager = require("ui/uimanager")
local ffiutil = require("ffi/util")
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

local function run_background_request(task, on_done)
    local pid, parent_read_fd = ffiutil.runInSubProcess(function(_pid, child_write_fd)
        local ok, res = pcall(task)
        local payload = ok and res or { ok = false, error = tostring(res) }
        local encoded_ok, encoded = pcall(rapidjson.encode, payload)
        if not encoded_ok then
            encoded = rapidjson.encode({ ok = false, error = tostring(encoded) })
        end
        ffiutil.writeToFD(child_write_fd, encoded, true)
    end, true)

    if not pid then
        local ok, res = pcall(task)
        on_done(ok and res or { ok = false, error = tostring(res) })
        return
    end

    local interval = 0.15
    local checks = 0
    local function poll()
        checks = checks + 1
        if interval < 0.5 and checks % 10 == 0 then
            interval = math.min(0.5, interval * 1.5)
        end
        local done = ffiutil.isSubProcessDone(pid)
        local ready = parent_read_fd and ffiutil.getNonBlockingReadSize(parent_read_fd) ~= 0
        if done or ready then
            local raw = ""
            if ready then
                raw = ffiutil.readAllFromFD(parent_read_fd)
            elseif parent_read_fd then
                ffiutil.readAllFromFD(parent_read_fd)
            end
            if not done then
                local function collect()
                    if not ffiutil.isSubProcessDone(pid) then
                        UIManager:scheduleIn(1, collect)
                    end
                end
                UIManager:scheduleIn(1, collect)
            end
            local parsed = raw ~= "" and rapidjson.decode(raw) or nil
            if type(parsed) ~= "table" then
                parsed = { ok = false, error = "无法读取 DeepSeek 响应" }
            end
            on_done(parsed)
            return
        end
        UIManager:scheduleIn(interval, poll)
    end
    UIManager:scheduleIn(interval, poll)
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
        -- Run off the UI thread without TrapWidget so taps and page turns never cancel the request.
        run_background_request(function()
            local ltn12 = require("ltn12")
            local https = require("ssl.https")
            local chunks = {}
            local started = os.time()
            local response, code, _headers, status = https.request{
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
            local response_body = table.concat(chunks)
            if not code or tonumber(code) ~= 200 then
                return {
                    ok = false,
                    error = string.format("DeepSeek 返回 HTTP %s", tostring(code or status or response)),
                }
            end
            local payload = rapidjson.decode(response_body)
            local choice = payload and payload.choices and payload.choices[1]
            local content = choice and choice.message and choice.message.content
            if not content or content == "" then
                return { ok = false, error = "DeepSeek 返回了空总结" }
            end
            return {
                ok = true,
                content = content,
                usage = payload.usage or {},
                model = payload.model or self.model,
                response_id = payload.id,
                elapsed_sec = os.time() - started,
            }
        end, function(result)
            if type(result) ~= "table" then
                callback(false, "无法读取 DeepSeek 响应")
            elseif not result.ok then
                callback(false, result.error or "网络请求失败")
            else
                result.ok = nil
                callback(true, result)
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
