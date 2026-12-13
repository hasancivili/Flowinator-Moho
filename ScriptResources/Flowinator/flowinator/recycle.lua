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
	if relative == "" or relative == source then return false end
	local destination = Paths.join(session, relative)
	local ok, _, code = Paths.move(source, destination)
	return ok, destination, code
end

-- Keep removed histories with their workfiles, so reusing a name never
-- overwrites an old history. An unused item may have no work folder yet.
function Recycle.with_metadata(root, folder, metadata, session, save)
	session = session or Recycle.begin(root)
	local moved, destination, code = Recycle.move(root, folder, session)
	if not moved and code ~= 2 then return false, "Could not recycle " .. folder end
	local archived, backup, archive_code = Recycle.move(root, metadata, session)
	local ok, err
	if archived or archive_code == 2 then
		local called
		called, ok, err = pcall(save)
		if not called then err, ok = tostring(ok), false end
		if ok then return true end
	else
		err = "Could not recycle " .. metadata
	end
	err = err or "Could not update the project."
	if archived and not Paths.move(backup, metadata) then err = err .. "\nMetadata backup: " .. backup end
	if moved and not Paths.move(destination, folder) then err = err .. "\nWorkfile backup: " .. destination end
	return false, err
end

function Recycle.clear(project_root)
	local folder = Recycle.root(project_root)
	Paths.remove_dir(folder)
	Paths.mkdir(folder)
	return true
end

return Recycle
