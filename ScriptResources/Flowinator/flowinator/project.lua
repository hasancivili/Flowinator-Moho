local Paths = require("paths")
local Metadata = require("metadata")

local Project = {}

Project.structure = {
	"00_Pipeline",
	"00_Pipeline/Metadata",
	"00_Pipeline/Users",
	"00_Pipeline/Config",
	"01_Assets",
	"01_Assets/Characters",
	"01_Assets/Props",
	"01_Assets/Environments",
	"02_Scenes",
	"03_Renders",
	"04_Resources",
	"05_Publish",
	"99_Flowinator_Recycle"
}

function Project.metadata_path(root)
	return Paths.join(root, "00_Pipeline", "Metadata", "project.json")
end

function Project.create(location, name, code, notes)
	local safe_code = Paths.safe_name(code ~= "" and code or name)
	local root = Paths.join(location, safe_code)
	Paths.ensure_tree(root, Project.structure)
	local data = {
		name = name,
		code = code,
		notes = notes,
		root = root,
		use_episodes = false,
		created = os.date("%Y-%m-%d %H:%M:%S")
	}
	local ok, err = Metadata.write_snapshot(Project.metadata_path(root), data, false)
	if not ok then return nil, err end
	return data
end

local function selected_root(value)
	local path = tostring(value or ""):match("^%s*(.-)%s*$")
	path = path:match('^"(.*)"$') or path
	if path:sub(1, 7):lower() == "file://" then
		path = path:sub(8):gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
		if path:sub(1, 1) ~= "/" then path = "//" .. path end
		if path:match("^/%a:/") then path = path:sub(2) end
	end
	path = Paths.normalize(path)
	if path == "/" or path:match("^%a:[/\\]$") then return path end
	return (path:gsub("[/\\]+$", ""))
end

-- Only look above an explicitly selected, known project subfolder.
local function enclosing_project(root)
	local parent, leaf = root:match("^(.*)[/\\]([^/\\]+)$")
	if not parent then return end
	leaf = leaf:lower()
	if leaf == "project.json" then
		if not parent:lower():match("[/\\]metadata$") then return end
		return enclosing_project(parent)
	end
	if leaf == "metadata" then
		if not parent:lower():match("[/\\]00_pipeline$") then return end
		return enclosing_project(parent)
	end
	for _, folder in ipairs(Project.structure) do
		if leaf == folder:lower() then
			if parent == "" or parent:match("^%a:$") then return parent .. package.config:sub(1, 1) end
			return parent
		end
	end
end

function Project.open(root, from_picker)
	root = selected_root(root)
	if root == "" or root:find("%z") then return nil, "Select a project folder." end
	if from_picker and root:lower():match("[/\\]project%.json$") then
		root = enclosing_project(root) or root
	end
	local path = Project.metadata_path(root)
	local data, err, missing, text = Metadata.read(path)
	if missing and from_picker then
		local parent = enclosing_project(root)
		if parent then return Project.open(parent) end
	end
	if not data and (missing or not Paths.exists(path)) then
		local alias = Paths.short_root(root)
		if alias then
			local alternate, alias_error, _, alias_text = Metadata.read(Project.metadata_path(alias))
			if alternate then data, root, text = alternate, alias, alias_text end
			err = err or alias_error
		end
	end
	if not data then
		return nil, err or ("Project metadata was not found at " .. path
			.. "\nCheck the selected folder and access to 00_Pipeline on this computer.")
	end
	-- The path stored by the creator may refer to a different drive or mount.
	data.root = root
	return data, nil, text
end

function Project.update(root, updated)
	if not root or root == "" or not updated then
		return false
	end
	local current, err, text = Project.open(root)
	if not current then return false, err end
	current.name = updated.name or current.name or "Untitled"
	current.code = current.code or updated.code or ""
	current.notes = updated.notes or current.notes or ""
	if updated.use_episodes ~= nil then
		current.use_episodes = updated.use_episodes and true or false
	elseif current.use_episodes == nil then
		current.use_episodes = false
	end
	current.updated = os.date("%Y-%m-%d %H:%M:%S")
	local ok, write_error = Metadata.write_snapshot(Project.metadata_path(current.root), current, text)
	if not ok then return false, write_error end
	return true, current
end

local function local_state_path()
	local base = os.getenv("APPDATA") or os.getenv("HOME") or "."
	return Paths.join(base, "Flowinator", "flowinator_state.json")
end

function Project.remember(root, project)
	if not root or root == "" then
		return false
	end
	local state, err, _, text = Metadata.read(local_state_path(), {recent_projects = {}})
	if err then return false, err end
	state.recent_projects = state.recent_projects or {}
	local labels = state.project_labels or {}
	local label = project and project.name or labels[root] or root
	if project and project.code and project.code ~= "" then label = label .. " [" .. project.code .. "]" end
	if state.last_project == root and labels[root] == label then return true end
	local recent = {root}
	local kept_labels = {[root] = label}
	for _, item in ipairs(state.recent_projects) do
		if item ~= root then
			table.insert(recent, item)
			kept_labels[item] = labels[item]
		end
		if #recent >= 12 then
			break
		end
	end
	state.last_project = root
	state.recent_projects = recent
	state.project_labels = kept_labels
	state.updated = os.date("%Y-%m-%d %H:%M:%S")
	return Metadata.write_snapshot(local_state_path(), state, text or false)
end

function Project.local_state()
	return Metadata.read(local_state_path(), {recent_projects = {}})
end

function Project.open_last()
	local state = Project.local_state()
	local candidates = {}
	if state.last_project then
		table.insert(candidates, state.last_project)
	end
	for _, root in ipairs(state.recent_projects or {}) do
		if root ~= state.last_project then table.insert(candidates, root) end
	end
	for _, root in ipairs(candidates) do
		local project = Project.open(root)
		if project then
			return project
		end
	end
	return nil
end

return Project
