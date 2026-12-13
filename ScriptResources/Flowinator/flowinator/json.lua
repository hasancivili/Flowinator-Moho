local Json = {}

local function escape_string(s)
	local escapes = {['\\'] = '\\\\', ['"'] = '\\"', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t'}
	return '"' .. tostring(s):gsub('[%z\1-\31\\"]', function(c)
		return escapes[c] or string.format("\\u%04x", c:byte())
	end) .. '"'
end

local function is_array(t)
	local max = 0
	local count = 0
	for k, _ in pairs(t) do
		if type(k) ~= "number" then
			return false
		end
		if k > max then
			max = k
		end
		count = count + 1
	end
	return max == count
end

function Json.encode(value, indent)
	indent = indent or 0
	local kind = type(value)
	if kind == "nil" then
		return "null"
	elseif kind == "boolean" or kind == "number" then
		return tostring(value)
	elseif kind == "string" then
		return escape_string(value)
	elseif kind ~= "table" then
		return escape_string(tostring(value))
	end

	local pad = string.rep("  ", indent)
	local child_pad = string.rep("  ", indent + 1)
	local chunks = {}

	if is_array(value) then
		for i = 1, #value do
			table.insert(chunks, child_pad .. Json.encode(value[i], indent + 1))
		end
		if #chunks == 0 then
			return "[]"
		end
		return "[\n" .. table.concat(chunks, ",\n") .. "\n" .. pad .. "]"
	end

	local keys = {}
	for k, _ in pairs(value) do
		table.insert(keys, k)
	end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	for _, k in ipairs(keys) do
		table.insert(chunks, child_pad .. escape_string(k) .. ": " .. Json.encode(value[k], indent + 1))
	end
	if #chunks == 0 then
		return "{}"
	end
	return "{\n" .. table.concat(chunks, ",\n") .. "\n" .. pad .. "}"
end

function Json.encode_compact(value)
	local kind = type(value)
	if kind == "nil" then
		return "null"
	elseif kind == "boolean" or kind == "number" then
		return tostring(value)
	elseif kind == "string" then
		return escape_string(value)
	elseif kind ~= "table" then
		return escape_string(tostring(value))
	end
	local chunks = {}
	if is_array(value) then
		for i = 1, #value do
			table.insert(chunks, Json.encode_compact(value[i]))
		end
		return "[" .. table.concat(chunks, ",") .. "]"
	end
	for k, v in pairs(value) do
		table.insert(chunks, escape_string(k) .. ":" .. Json.encode_compact(v))
	end
	return "{" .. table.concat(chunks, ",") .. "}"
end

function Json.decode(text)
	local pos = text and text:sub(1, 3) == "\239\187\191" and 4 or 1

	local function skip_ws()
		while text:sub(pos, pos):match("%s") do
			pos = pos + 1
		end
	end

	local parse_value

	local function parse_string()
		pos = pos + 1
		local out = {}
		while pos <= #text do
			local c = text:sub(pos, pos)
			if c == '"' then
				pos = pos + 1
				return table.concat(out)
			elseif c == "\\" then
				local n = text:sub(pos + 1, pos + 1)
				pos = pos + 2
				local map = {n = "\n", r = "\r", t = "\t", b = "\b", f = "\f", ['/'] = '/', ['"'] = '"', ["\\"] = "\\"}
				if n == "u" then
					local function codepoint()
						local digits = text:sub(pos, pos + 3)
						assert(digits:match("^%x%x%x%x$"), "Invalid JSON unicode escape")
						pos = pos + 4
						return tonumber(digits, 16)
					end
					local value = codepoint()
					if value >= 0xD800 and value <= 0xDBFF then
						assert(text:sub(pos, pos + 1) == "\\u", "Missing JSON low surrogate")
						pos = pos + 2
						local low = codepoint()
						assert(low >= 0xDC00 and low <= 0xDFFF, "Invalid JSON low surrogate")
						value = (value - 0xD800) * 1024 + low - 0xDC00 + 0x10000
					end
					assert(value < 0xDC00 or value > 0xDFFF, "Unexpected JSON low surrogate")
					table.insert(out, utf8.char(value))
				else
					assert(map[n], "Invalid JSON escape")
					table.insert(out, map[n])
				end
			else
				assert(c:byte() >= 32, "Invalid JSON control character")
				table.insert(out, c)
				pos = pos + 1
			end
		end
		error("Unterminated JSON string")
	end

	local function parse_number()
		local start = pos
		local integer = text:match("^%-?%d+", pos)
		assert(integer and not integer:match("^%-?0%d"), "Invalid JSON number")
		pos = pos + #integer
		if text:sub(pos, pos) == "." then
			local fraction = assert(text:match("^%.%d+", pos), "Invalid JSON fraction")
			pos = pos + #fraction
		end
		if text:sub(pos, pos):match("[eE]") then
			local exponent = assert(text:match("^[eE][+-]?%d+", pos), "Invalid JSON exponent")
			pos = pos + #exponent
		end
		local value = tonumber(text:sub(start, pos - 1))
		assert(value and math.abs(value) < math.huge, "Invalid JSON number")
		return value
	end

	local function parse_array()
		pos = pos + 1
		local arr = {}
		skip_ws()
		if text:sub(pos, pos) == "]" then
			pos = pos + 1
			return arr
		end
		while true do
			table.insert(arr, parse_value())
			skip_ws()
			local c = text:sub(pos, pos)
			pos = pos + 1
			if c == "]" then
				break
			end
			assert(c == ",", "Invalid JSON array")
		end
		return arr
	end

	local function parse_object()
		pos = pos + 1
		local obj = {}
		skip_ws()
		if text:sub(pos, pos) == "}" then
			pos = pos + 1
			return obj
		end
		while true do
			skip_ws()
			assert(text:sub(pos, pos) == '"', "Invalid JSON object key")
			local key = parse_string()
			skip_ws()
			assert(text:sub(pos, pos) == ":", "Missing JSON object separator")
			pos = pos + 1
			obj[key] = parse_value()
			skip_ws()
			local c = text:sub(pos, pos)
			pos = pos + 1
			if c == "}" then
				break
			end
			assert(c == ",", "Invalid JSON object")
		end
		return obj
	end

	function parse_value()
		skip_ws()
		local c = text:sub(pos, pos)
		if c == '"' then
			return parse_string()
		elseif c == "{" then
			return parse_object()
		elseif c == "[" then
			return parse_array()
		elseif c == "t" then
			assert(text:sub(pos, pos + 3) == "true", "Invalid JSON literal")
			pos = pos + 4
			return true
		elseif c == "f" then
			assert(text:sub(pos, pos + 4) == "false", "Invalid JSON literal")
			pos = pos + 5
			return false
		elseif c == "n" then
			assert(text:sub(pos, pos + 3) == "null", "Invalid JSON literal")
			pos = pos + 4
			return nil
		end
		return parse_number()
	end

	if not text or text == "" then
		return nil
	end
	local value = parse_value()
	skip_ws()
	assert(pos > #text, "Unexpected data after JSON value")
	return value
end

return Json
