local lfs = require("libs/libkoreader-lfs")
local rapidjson = require("rapidjson")
local util = require("util")

local Usage = {}
Usage.__index = Usage

local MAX_RECORDS = 500

local function default_data()
    return {
        version = 1,
        records = {},
    }
end

function Usage:new(path)
    return setmetatable({
        path = path,
        temp_path = path .. ".tmp",
    }, self)
end

function Usage:_read()
    if lfs.attributes(self.path, "mode") ~= "file" then
        return default_data()
    end
    local data = rapidjson.load(self.path)
    if type(data) ~= "table" then return default_data() end
    data.records = type(data.records) == "table" and data.records or {}
    return data
end

function Usage:_write(data)
    util.makePath(self.path:match("^(.*)/[^/]+$") or ".")
    rapidjson.dump(data, self.temp_path, { pretty = true })
    os.remove(self.path)
    return os.rename(self.temp_path, self.path)
end

function Usage:record(record)
    local data = self:_read()
    data.records[#data.records + 1] = record
    while #data.records > MAX_RECORDS do
        table.remove(data.records, 1)
    end
    self:_write(data)
end

function Usage:summary()
    local data = self:_read()
    local totals = {
        requests = 0,
        prompt_tokens = 0,
        completion_tokens = 0,
        total_tokens = 0,
        cache_hit_tokens = 0,
        cache_miss_tokens = 0,
    }
    for _i, record in ipairs(data.records) do
        totals.requests = totals.requests + 1
        totals.prompt_tokens = totals.prompt_tokens + (record.prompt_tokens or 0)
        totals.completion_tokens = totals.completion_tokens + (record.completion_tokens or 0)
        totals.total_tokens = totals.total_tokens + (record.total_tokens or 0)
        totals.cache_hit_tokens = totals.cache_hit_tokens + (record.cache_hit_tokens or 0)
        totals.cache_miss_tokens = totals.cache_miss_tokens + (record.cache_miss_tokens or 0)
    end
    return totals, data.records
end

function Usage:clear()
    os.remove(self.path)
end

return Usage
