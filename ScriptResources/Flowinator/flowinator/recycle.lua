local Paths = require("paths")

local Recycle = {}

Recycle.folder_name = "99_Flowinator_Recycle"

function Recycle.root(project_root)
	return Paths.join(project_root, Recycle.folder_name)
end

function Recycle.begin(project_root)
	local session = Paths.join(Recycle.root(project_root), os.date("%Y%m%d_%H%M%S") .. "_" .. tostring(math.random(1000, 9999)))
	Paths.mkdir(session)
	return session
end

function Recycle.move(project_root, source, session)
	if not source or source == "" then return true end
	session = session or Recycle.begin(project_root)
	local relative = Paths.relative(project_root, source)
	if relative == "" or relative == source or Paths.is_absolute(relative) then return false end
	for part in relative:gmatch("[^/\\]+") do
		if part == ".." then return false end
	end
	local destination = Paths.join(session, relative)
	local ok, _, code = Paths.move(source, destination)
	return ok, destination, code
end

-- Keep removed histories with their workfiles, so reusing a name never
-- overwrites an old history. An unused item may have no work folder yet.
function Recycle.with_metadata(root, folder, metadata, session, save, require_metadata)
	session = session or Recycle.begin(root)
	local moved = {}
	local function archive(source, required)
		local ok, backup, code = Recycle.move(root, source, session)
		if not ok then
			if code == 2 and not required then return true end
			return false, "Could not recycle " .. source
		end
		moved[#moved + 1] = {source = source, backup = backup}
		return true
	end
	local function apply()
		local folders = type(folder) == "table" and folder or {folder}
		for _, source in ipairs(folders) do
			local ok, err = archive(source)
			if not ok then return false, err end
		end
		local ok, err = archive(metadata, require_metadata)
		if not ok then return false, err end
		return save()
	end
	local called, ok, err = pcall(apply)
	if called and ok then return true end
	err = called and (err or "Could not update the project.") or tostring(ok)
	for i = #moved, 1, -1 do
		local item = moved[i]
		if not Paths.move(item.backup, item.source) then
			err = err .. "\nRestore manually from: " .. item.backup
		end
	end
	return false, err
end

function Recycle.clear(project_root)
	if not Paths.is_absolute(project_root) or not Paths.exists(Paths.join(project_root, "00_Pipeline", "Metadata", "project.json")) then
		return false, "Project unavailable. Recycle was not emptied."
	end
	local folder = Recycle.root(project_root)
	if not Paths.remove_dir(folder) then return false, "Could not empty " .. folder end
	if not Paths.mkdir(folder, true) then return false, "Could not recreate " .. folder end
	return true
end

return Recycle
