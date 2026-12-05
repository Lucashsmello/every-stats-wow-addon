local _, ESFN = ...
ESFN = ESFN or {}

-- Pure-Lua safe table serializer + Base64 + Adler-32 checksum (no loadstring/eval, zero bitlib dependency).
local Serializer = {}
ESFN.Serializer = Serializer

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64_REV = {}
for i = 1, #B64 do
    B64_REV[string.sub(B64, i, i)] = i - 1
end

local function adler32(str)
    local a, b = 1, 0
    for i = 1, #str do
        a = (a + string.byte(str, i)) % 65521
        b = (b + a) % 65521
    end
    return b * 65536 + a
end

local function base64Encode(data)
    local out = {}
    local len = #data
    local i = 1
    while i <= len do
        local b1 = string.byte(data, i) or 0
        local b2 = string.byte(data, i + 1) or 0
        local b3 = string.byte(data, i + 2) or 0
        local n = b1 * 65536 + b2 * 256 + b3
        local c1 = math.floor(n / 262144) % 64
        local c2 = math.floor(n / 4096) % 64
        local c3 = math.floor(n / 64) % 64
        local c4 = n % 64
        out[#out + 1] = string.sub(B64, c1 + 1, c1 + 1)
        out[#out + 1] = string.sub(B64, c2 + 1, c2 + 1)
        out[#out + 1] = (i + 1 <= len) and string.sub(B64, c3 + 1, c3 + 1) or "="
        out[#out + 1] = (i + 2 <= len) and string.sub(B64, c4 + 1, c4 + 1) or "="
        i = i + 3
    end
    return table.concat(out)
end

local function base64Decode(str)
    str = str:gsub("%s+", "")
    local out = {}
    local len = #str
    if len % 4 ~= 0 then return nil, "Invalid Base64 length" end
    local i = 1
    while i <= len do
        local s1 = string.sub(str, i, i)
        local s2 = string.sub(str, i + 1, i + 1)
        local s3 = string.sub(str, i + 2, i + 2)
        local s4 = string.sub(str, i + 3, i + 3)
        local c1, c2 = B64_REV[s1], B64_REV[s2]
        local c3 = (s3 == "=") and 0 or B64_REV[s3]
        local c4 = (s4 == "=") and 0 or B64_REV[s4]
        if not c1 or not c2 or not c3 or not c4 then
            return nil, "Invalid Base64 character"
        end
        local n = c1 * 262144 + c2 * 4096 + c3 * 64 + c4
        local b1 = math.floor(n / 65536) % 256
        local b2 = math.floor(n / 256) % 256
        local b3 = n % 256
        out[#out + 1] = string.char(b1)
        if s3 ~= "=" then out[#out + 1] = string.char(b2) end
        if s4 ~= "=" then out[#out + 1] = string.char(b3) end
        i = i + 4
    end
    return table.concat(out)
end

-- Simple deterministic tagged wire format:
--   nil: "Z;"
--   bool: "T;" / "F;"
--   number: "N<num>;"
--   string: "S<len>:<raw>"
--   table: "B<k><v>...E"
local function isSerializableValue(v)
    local t = type(v)
    return t == "nil" or t == "boolean" or t == "number" or t == "string" or t == "table"
end

local function encodeValue(val, out, seen)
    local t = type(val)
    if t == "nil" then
        out[#out + 1] = "Z;"
    elseif t == "boolean" then
        out[#out + 1] = val and "T;" or "F;"
    elseif t == "number" then
        if val ~= val or val == math.huge or val == -math.huge then val = 0 end
        out[#out + 1] = "N" .. tostring(val) .. ";"
    elseif t == "string" then
        out[#out + 1] = "S" .. tostring(#val) .. ":" .. val
    elseif t == "table" then
        seen = seen or {}
        if seen[val] then
            out[#out + 1] = "Z;"
            return
        end
        seen[val] = true
        out[#out + 1] = "B"
        local keys = {}
        for k, v in pairs(val) do
            local kt = type(k)
            if (kt == "string" or kt == "number") and isSerializableValue(v) then
                keys[#keys + 1] = k
            end
        end
        table.sort(keys, function(a, b)
            local ta, tb = type(a), type(b)
            if ta ~= tb then return ta < tb end
            return a < b
        end)
        for i = 1, #keys do
            local k = keys[i]
            encodeValue(k, out, seen)
            encodeValue(val[k], out, seen)
        end
        out[#out + 1] = "E"
        seen[val] = nil
    end
end

local function decodeValue(str, pos)
    local tag = string.sub(str, pos, pos)
    if tag == "Z" then
        return nil, pos + 2
    elseif tag == "T" then
        return true, pos + 2
    elseif tag == "F" then
        return false, pos + 2
    elseif tag == "N" then
        local semi = string.find(str, ";", pos + 1, true)
        if not semi then return nil, nil, "Malformed number" end
        local num = tonumber(string.sub(str, pos + 1, semi - 1))
        if not num then return nil, nil, "Invalid number" end
        return num, semi + 1
    elseif tag == "S" then
        local colon = string.find(str, ":", pos + 1, true)
        if not colon then return nil, nil, "Malformed string" end
        local len = tonumber(string.sub(str, pos + 1, colon - 1))
        if not len or len < 0 or len ~= math.floor(len) or (colon + len) > #str then
            return nil, nil, "Invalid string length"
        end
        local s = string.sub(str, colon + 1, colon + len)
        return s, colon + len + 1
    elseif tag == "B" then
        local tbl = {}
        local p = pos + 1
        while p <= #str do
            if string.sub(str, p, p) == "E" then
                return tbl, p + 1
            end
            local k, nextP, err = decodeValue(str, p)
            if err then return nil, nil, err end
            local v, nextP2, err2 = decodeValue(str, nextP)
            if err2 then return nil, nil, err2 end
            if k ~= nil then tbl[k] = v end
            p = nextP2
        end
        return nil, nil, "Unterminated table"
    else
        return nil, nil, "Unknown tag: " .. tostring(tag)
    end
end

function Serializer.Export(tbl)
    local out = {}
    encodeValue(tbl, out)
    local raw = table.concat(out)
    local sum = adler32(raw)
    local b64 = base64Encode(raw)
    return string.format("ESFN1:%08x:%s", sum, b64)
end

function Serializer.Import(encoded)
    if type(encoded) ~= "string" then
        return nil, "Input must be a string"
    end
    encoded = encoded:gsub("^%s+", ""):gsub("%s+$", "")
    local sumHex, b64 = encoded:match("^ESFN1:(%x+):(.+)$")
    if not sumHex or not b64 then
        return nil, "Invalid ESFN profile header"
    end
    local raw, err = base64Decode(b64)
    if not raw then return nil, err end
    local expectedSum = tonumber(sumHex, 16)
    local actualSum = adler32(raw)
    if expectedSum ~= actualSum then
        return nil, "Checksum mismatch (corrupted profile string)"
    end
    local val, _, decErr = decodeValue(raw, 1)
    if decErr then return nil, decErr end
    if type(val) ~= "table" then return nil, "Decoded payload is not a table" end
    return val
end

return Serializer
