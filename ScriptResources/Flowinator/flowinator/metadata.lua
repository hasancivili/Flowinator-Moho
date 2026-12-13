local Json = require("json")
local Paths = require("paths")

local Metadata = {}
local id_sequence = 0

-- A batch of shots can be built in one second, before any files are written.
function Metadata.new_id()
	id_sequence = id_sequence + 1
	return string.format("%d_%09d_%d", os.time(), math.random(1, 999999999), id_sequence)
end

local function read_text(path)
	local f, err, code = io.open(path, "rb")
	if not f then
		if code == 2 then return nil, nil, true end
		return nil, "Could not open metadata " .. path .. ": " .. tostring(err)
	end
	local text, read_error = f:read("*a")
	local closed, close_error = f:close()
	if not text or not closed then
		return nil, "Could not read metadata " .. path .. ": " .. tostring(read_error or close_error)
	end
	return text
end

function Metadata.read(path, fallback)
	local text, err, missing = read_text(path)
	if not text then return fallback, err, missing end
	local ok, data = pcall(Json.decode, text)
	if ok and type(data) == "table" then
		return data, nil, nil, text
	end
	return fallback, "Invalid JSON metadata: " .. path
end

local function commit(path, data, missing, previous)
	local encoded, content = pcall(Json.encode, data, 0)
	if not encoded then return false, tostring(content) end
	content = content .. "\n"
	local parent = path:match("^(.*)[/\\][^/\\]+$")
	if missing and parent then
		Paths.mkdir(parent)
	end
	local temp = Paths.temp_sibling(path)
	local f, err, code = io.open(temp, "wb")
	if not f and missing and parent and code == 2 then
		-- A cached directory may have been recycled or moved by another user.
		Paths.mkdir(parent, true)
		f, err = io.open(temp, "wb")
	end
	if not f then
		return false, err
	end
	local written, write_error = f:write(content)
	local closed, close_error = f:close()
	local ok
	if written and closed and Paths.file_size(temp) == #content then
		-- Check as late as possible, after encoding and writing the temp file.
		if previous then
			local text, read_error = read_text(path)
			if text ~= previous then
				err = read_error or ("Metadata changed. Refresh before retrying: " .. path)
			end
		end
		if not err then ok, err = Paths.install_file(temp, path, missing) end
	end
	if not ok then os.remove(temp) end
	if not ok then return false, err or write_error or close_error or ("Could not save metadata: " .. path) end
	return true, nil, content
end

function Metadata.write(path, data)
	local _, read_error, missing = Metadata.read(path)
	if read_error then return false, read_error end
	local ok, err = commit(path, data, missing)
	return ok, err
end

-- Hierarchy edits may contain empty or stale workfiles from the dialog.
-- Only initialize a new history. Existing history belongs to the version writer.
function Metadata.ensure_branch(path, record)
	local current, err, missing = Metadata.read(path)
	if err then return false, err end
	if missing then return commit(path, record, true) end
	if current.id ~= record.id then return false, "Work item path is already in use: " .. path end
	return true
end

function Metadata.read_branch(path, branch, recover)
	local data, err, missing, text = Metadata.read(path)
	if missing and recover then return {}, nil, false end
	if not data then return nil, err or ("Missing work item metadata: " .. path) end
	if data.id ~= branch.id or type(data.workfiles) ~= "table" or type(data.publishes) ~= "table" then
		return nil, "Invalid or mismatched work item metadata: " .. path
	end
	return data, nil, text
end

-- Compare the bytes already decoded under the work item lock. This also
-- detects a concurrent sync or replacement while Moho was saving the scene.
function Metadata.write_snapshot(path, record, previous)
	if previous == nil then return false, "Reload metadata before saving: " .. path end
	return commit(path, record, previous == false, previous)
end

function Metadata.write_branch(path, record, item)
	local ok, err, text = Metadata.write_snapshot(path, record, item._history_text)
	if ok then item._history_text = text end
	return ok, err
end

function Metadata.write_manifest(path, record, item)
	local ok, err, text = Metadata.write_snapshot(path, record, item._manifest_text or false)
	if ok then
		item._manifest_text = text
		-- Newly created items stay in the UI. Treat their branches as
		-- hierarchy stubs, just like branches loaded from the manifest.
		for _, group in ipairs(item.variants or {item}) do
			for _, branch in ipairs(group.work_branches or {}) do
				branch.workfiles, branch.publishes = nil, nil
			end
		end
	end
	return ok, err
end

function Metadata.migrate(marker_path, legacy_path, migrate)
	local marker, err = Metadata.read(marker_path)
	if err then return false, err end
	if marker then return true end
	local legacy
	legacy, err = Metadata.read(legacy_path)
	if err then return false, err end
	if not legacy then return true end

	Paths.mkdir(marker_path:match("^(.*)[/\\][^/\\]+$"))
	local lock = marker_path .. ".lock"
	if not Paths.lock_directory(lock) then return false, "Could not lock the metadata migration: " .. lock end
	local called, ok, message = pcall(function()
		local current, read_error = Metadata.read(marker_path)
		if read_error then return false, read_error end
		if current then return true end
		local saved, save_error = migrate(legacy)
		if not saved then return false, save_error or ("Could not migrate " .. legacy_path) end
		return Metadata.write(marker_path, {source = legacy_path, migrated = os.date("%Y-%m-%d %H:%M:%S")})
	end)
	Paths.unlock_directory(lock)
	if not called then return false, tostring(ok) end
	return ok, message
end

return Metadata
