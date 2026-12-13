local Paths = {}

local sep = package.config:sub(1, 1)
local known_directories = {}
local temp_counter = 0
local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

function Paths.shell_quote(value)
	return "'" .. value:gsub("'", "'\\''") .. "'"
end

local function base64(value)
	local parts = {}
	for i = 1, #value, 3 do
		local a, b, c = value:byte(i, i + 2)
		local bits = a * 65536 + (b or 0) * 256 + (c or 0)
		local function digit(shift)
			local index = math.floor(bits / 2^shift) % 64 + 1
			return alphabet:sub(index, index)
		end
		parts[#parts + 1] = digit(18) .. digit(12) .. (b and digit(6) or "=") .. (c and digit(0) or "=")
	end
	return table.concat(parts)
end

-- Encode arguments so neither cmd.exe nor PowerShell parses file names as code.
function Paths.powershell(script)
	return "powershell -NoProfile -NonInteractive -EncodedCommand " .. base64(script:gsub(".", "%0\0"))
end

function Paths.ps_string(value)
	return "([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('" .. base64(value) .. "')))"
end

-- Some Windows Lua hosts cannot open a UTF-8 or long path through io.open.
-- Try the same directory's ASCII alias only after a failed project open.
function Paths.short_root(root)
	if sep ~= "\\" or (#root < 210 and not root:find("[\128-\255]")) then return end
	local script = "$ErrorActionPreference='Stop';$fs=New-Object -ComObject Scripting.FileSystemObject;"
		.. "$p=$fs.GetFolder(" .. Paths.ps_string(root) .. ").ShortPath;"
		.. "if($p -cmatch '^[\\x20-\\x7E]+$'){[Console]::Write($p)}"
	local ok, pipe = pcall(io.popen, Paths.powershell(script) .. " 2>nul", "r")
	if not ok or not pipe then return end
	local alias = pipe:read("*a")
	if pipe:close() and alias and alias ~= root and Paths.is_absolute(alias) then return alias end
end

function Paths.temp_sibling(path)
	temp_counter = temp_counter + 1
	if sep == "\\" and #path > 210 and path:sub(-5) == ".json" then
		local parent = path:match("^(.*[/\\])")
		if parent then
			return parent .. string.format(".f%08x%08x-%d.tmp", os.time(), math.random(1, 999999999), temp_counter)
		end
	end
	return path .. string.format(".flowinator-%d-%09d-%d.tmp", os.time(), math.random(1, 999999999), temp_counter)
end

function Paths.join(...)
	local parts = {...}
	local out = {}
	for _, part in ipairs(parts) do
		if part and tostring(part) ~= "" then
			local s = Paths.normalize(part)
			s = s:gsub(sep .. "+$", "")
			if #out > 0 then
				s = s:gsub("^" .. sep .. "+", "")
			end
			table.insert(out, s)
		end
	end
	return table.concat(out, sep)
end

function Paths.exists(path)
	local f = io.open(path, "rb")
	if f then
		f:close()
		return true
	end
	return false
end

function Paths.file_size(path)
	local f = io.open(path, "rb")
	if not f then
		return 0
	end
	local size = f:seek("end") or 0
	f:close()
	return size
end

-- Only used by manual recovery. Enumerate one work item, never the project.
function Paths.workfile_names(folder)
	local command
	if sep == "\\" then
		local script = "$ErrorActionPreference='Stop';[Console]::OutputEncoding=[Text.Encoding]::UTF8;"
			.. "foreach($f in [IO.Directory]::EnumerateFiles(" .. Paths.ps_string(folder) .. ",'*.moho')) {"
			.. "[Console]::WriteLine([IO.Path]::GetFileName($f))}"
		command = Paths.powershell(script) .. " 2>nul"
	else
		command = "cd " .. Paths.shell_quote(folder) .. " || exit 1; "
			.. [=[for f in *.moho; do if [ -f "$f" ]; then printf '%s\n' "$f"; fi; done]=]
	end
	local ok, pipe = pcall(io.popen, command, "r")
	if not ok or not pipe then return nil, "Could not list workfiles in " .. folder end
	local names = {}
	for name in pipe:lines() do names[#names + 1] = name end
	if not pipe:close() then return nil, "Could not read workfile folder: " .. folder end
	return names
end

function Paths.mkdir(path, refresh)
	if not path or path == "" then
		return false
	end
	local key = Paths.normalize(path)
	if sep == "\\" then
		key = key:lower()
	end
	if known_directories[key] and not refresh then
		return true
	end
	local ok
	if sep == "\\" and not path:find("[%%!\"]") then
		ok = os.execute('if not exist "' .. path .. '\\" mkdir "' .. path .. '" >nul 2>nul')
	elseif sep == "\\" then
		local script = "$ErrorActionPreference='Stop';[IO.Directory]::CreateDirectory(" .. Paths.ps_string(path) .. ") | Out-Null"
		ok = os.execute(Paths.powershell(script) .. " >nul 2>nul")
	else
		ok = os.execute("mkdir -p " .. Paths.shell_quote(path) .. " >/dev/null 2>&1")
	end
	if ok then known_directories[key] = true end
	return ok
end

function Paths.ensure_tree(root, tree)
	Paths.mkdir(root)
	for _, rel in ipairs(tree) do
		Paths.mkdir(Paths.join(root, rel))
	end
end

function Paths.safe_name(value)
	value = tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", "")
	value = value:gsub("[^%w%s_%-]", "")
	value = value:gsub("%s+", "_")
	if value == "" then
		value = "Untitled"
	end
	return value
end

function Paths.is_absolute(path)
	path = tostring(path or "")
	if path == "" then return false end
	if path:match("^%a:[/\\]") then return true end
	if path:match("^[/\\][/\\]") then return true end
	if path:sub(1, 1) == "/" then return true end
	return false
end

function Paths.normalize(path)
	local value = tostring(path or "")
	local normalized = value:gsub("[/\\]+", sep)
	if sep == "\\" and value:match("^[/\\][/\\]") then return sep .. normalized end
	return normalized
end

function Paths.relative(root, path)
	if not root or root == "" or not path or path == "" then
		return path or ""
	end
	local norm_root = Paths.normalize(root):gsub(sep .. "+$", "")
	local norm_path = Paths.normalize(path)
	local compare_root = norm_root
	local compare_path = norm_path
	if sep == "\\" then
		compare_root = compare_root:lower()
		compare_path = compare_path:lower()
	end
	if compare_path == compare_root then
		return ""
	end
	if compare_path:sub(1, #compare_root + 1) == compare_root .. sep then
		return norm_path:sub(#norm_root + 2)
	end
	return path
end

function Paths.resolve(root, path)
	if not path or path == "" then
		return ""
	end
	if Paths.is_absolute(path) then
		return path
	end
	return Paths.join(root, path)
end

function Paths.install_file(temp, dst, exclusive)
	if sep == "\\" then
		-- Windows rename will create a new target, or fail if it exists.
		-- A snapshot update requires an existing destination. Avoid a failed
		-- rename round trip and do not recreate a history removed during save.
		if exclusive ~= false then
			local ok, err = os.rename(temp, dst)
			if ok or exclusive then return ok, err end
		end
		local script = "$ErrorActionPreference='Stop';[IO.File]::Replace("
			.. Paths.ps_string(temp) .. "," .. Paths.ps_string(dst) .. ",[NullString]::Value,$true)"
		if os.execute(Paths.powershell(script) .. " >nul 2>nul") then return true end
		return nil, "Could not replace " .. dst
	end
	if exclusive then
		if os.execute("ln " .. Paths.shell_quote(temp) .. " " .. Paths.shell_quote(dst) .. " >/dev/null 2>&1") then
			os.remove(temp)
			return true
		end
		return nil, "Could not reserve " .. dst
	end
	return os.rename(temp, dst)
end

function Paths.lock_directory(path)
	if sep == "\\" then
		-- A fixed directory name is created exclusively by the filesystem.
		if not path:find("[%%!\"]") then
			return os.execute('mkdir "' .. path .. '" >nul 2>nul')
		end
		local script = "$ErrorActionPreference='Stop';Add-Type -Name DirectoryLock -Namespace Flowinator -MemberDefinition "
			.. [=['[System.Runtime.InteropServices.DllImport("kernel32.dll", CharSet=System.Runtime.InteropServices.CharSet.Unicode)] ]=]
			.. "public static extern bool CreateDirectory(string path, System.IntPtr attributes);';"
			.. "if (-not [Flowinator.DirectoryLock]::CreateDirectory(" .. Paths.ps_string(path) .. ",[IntPtr]::Zero)) { exit 1 }"
		return os.execute(Paths.powershell(script) .. " >nul 2>nul")
	end
	return os.execute("mkdir " .. Paths.shell_quote(path) .. " >/dev/null 2>&1")
end

function Paths.unlock_directory(path)
	if sep == "\\" then
		if not path:find("[%%!\"]") then
			return os.execute('rmdir "' .. path .. '" >nul 2>nul')
		end
		local script = "$ErrorActionPreference='Stop';[IO.Directory]::Delete(" .. Paths.ps_string(path) .. ")"
		return os.execute(Paths.powershell(script) .. " >nul 2>nul")
	end
	return os.execute("rmdir " .. Paths.shell_quote(path) .. " >/dev/null 2>&1")
end

function Paths.copy_file(src, dst, exclusive)
	local input = io.open(src, "rb")
	if not input then
		return false, "Could not open source file."
	end
	local expected = input:seek("end")
	if not expected or not input:seek("set", 0) then
		input:close()
		return false, "Could not read source size."
	end
	local temp = Paths.temp_sibling(dst)
	local output = io.open(temp, "wb")
	if not output then
		input:close()
		return false, "Could not write destination file."
	end
	local written = 0
	local err
	while written < expected do
		local chunk, read_error = input:read(math.min(1024 * 1024, expected - written))
		if not chunk or #chunk == 0 then
			err = read_error or "Source file ended before its expected size."
			break
		end
		local ok, write_error = output:write(chunk)
		if not ok then err = write_error; break end
		written = written + #chunk
	end
	local final_size = input:seek("end")
	input:close()
	local closed, close_error = output:close()
	local ok
	if not err and closed and expected == final_size and Paths.file_size(temp) == expected then
		ok, err = Paths.install_file(temp, dst, exclusive)
	end
	if not ok then os.remove(temp) end
	return ok, err or close_error or (not ok and "Could not complete the file copy." or nil)
end

function Paths.move(src, dst)
	if not src or src == "" or not dst or dst == "" then
		return false
	end
	local parent = dst:match("^(.*)[/\\][^/\\]+$")
	if parent then Paths.mkdir(parent) end
	if Paths.exists(dst) then return false, "Destination already exists: " .. dst end
	local ok, err, code = os.rename(src, dst)
	if ok then
		-- A recycled directory can later be created under the same name.
		known_directories = {}
		return true
	end
	return false, err, code
end

function Paths.write_empty_file(path)
	local f = io.open(path, "wb")
	if not f then
		return false
	end
	f:write("")
	f:close()
	return true
end

function Paths.remove_dir(path)
	if not Paths.is_absolute(path) or path:find("%z") or not path:match("[/\\]99_Flowinator_Recycle$") then return false end
	local ok
	if sep == "\\" then
		local script = "$ErrorActionPreference='Stop';$p=" .. Paths.ps_string(path)
			.. ";if(Test-Path -LiteralPath $p){$item=Get-Item -Force -LiteralPath $p;"
			.. "if(-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){exit 1};"
			.. "Remove-Item -LiteralPath $item.FullName -Recurse -Force}"
		ok = os.execute(Paths.powershell(script) .. " >nul 2>nul")
	else
		ok = os.execute("rm -rf " .. Paths.shell_quote(path) .. " >/dev/null 2>&1")
	end
	if ok then known_directories = {} end
	return ok
end

function Paths.open_path(path)
	if not path or path == "" or path:find("[%z\r\n]") then return false, "Invalid path." end
	local ok
	if sep == "\\" and not path:find("[%%!\"]") then
		ok = os.execute('start "" "' .. path .. '"')
	elseif sep == "\\" then
		local script = "$ErrorActionPreference='Stop';Invoke-Item -LiteralPath " .. Paths.ps_string(path)
		ok = os.execute(Paths.powershell(script) .. " >nul 2>nul")
	else
		local quoted = Paths.shell_quote(path)
		ok = os.execute("open " .. quoted .. " >/dev/null 2>&1 || xdg-open " .. quoted .. " >/dev/null 2>&1")
	end
	if not ok then return false, "Could not open " .. path end
	return true
end

Paths.open_folder = Paths.open_path

return Paths
