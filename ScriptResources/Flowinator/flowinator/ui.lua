local Project = require("project")
local Users = require("users")
local Assets = require("assets")
local Shots = require("shots")
local Versions = require("versions")
local Paths = require("paths")
local Recycle = require("recycle")
local CharacterReplacement = require("character_replacement")

local UI = {}

local MSG_NEW_PROJECT = 50001
local MSG_OPEN_PROJECT = 50002
local MSG_ADD_USER = 50003
local MSG_LOGIN = 50004
local MSG_PROJECT_SETTINGS = 50005
local MSG_LOGOUT = 50006
local MSG_PROJECT_DIALOG_RECENT_SELECTED = 50007
local MSG_TYPE_SELECTED = 50010
local MSG_ADD_TYPE = 50011
local MSG_MODE_ASSETS = 50012
local MSG_MODE_SHOTS = 50013
local MSG_DELETE_TYPE = 50014
local MSG_REFRESH = 50020
local MSG_ASSET_SELECTED = 50021
local MSG_WORK_VERSION_SELECTED = 50022
local MSG_PUBLISH_VERSION_SELECTED = 50023
local MSG_VARIANT_SELECTED = 50024
local MSG_WORK_TYPE_SELECTED = 50025
local MSG_WORK_ITEM_SELECTED = 50026
local MSG_CREATE_ASSET = 50030
local MSG_ADD_VARIANT = 50031
local MSG_SHOW_PREVIEW = 50032
local MSG_ADD_WORK_TYPE = 50033
local MSG_ADD_WORK_ITEM = 50034
local MSG_DELETE_ITEM = 50035
local MSG_DELETE_VARIANT = 50036
local MSG_DELETE_WORK_TYPE = 50037
local MSG_DELETE_WORK_ITEM = 50038
local MSG_CREATE_WORKFILE = 50040
local MSG_SAVE_VERSION = 50042
local MSG_OPEN_FOLDER = 50043
local MSG_PUBLISH_VERSION = 50044
local MSG_REFERENCE_LIVE = 50045
local MSG_LOAD_VERSION = 50046
local MSG_IMPORT_LIVE = 50047
local MSG_DELETE_WORK_VERSION = 50048
local MSG_REPLACE_CHARACTER = 50049
local MSG_VERSION_DETAILS = 50053
local MSG_RECOVER_WORKFILES = 50054
local MSG_PROJECT_INFO = 50055
local MSG_FILTER = 50056
local MSG_CLEAR_FILTER = 50057
local MSG_ITEM_INFO = 50058
local MSG_PROJECT_DIALOG_BROWSE_LOCATION = 50201
local MSG_PROJECT_DIALOG_BROWSE_ROOT = 50202
local MSG_SETTINGS_ADD_USER = 50301
local MSG_SETTINGS_DELETE_USER = 50303
local MSG_SETTINGS_ROLE_ADMIN = 50304
local MSG_SETTINGS_ROLE_ARTIST = 50305
local MSG_SETTINGS_USER_SELECTED = 50307
local MSG_SETTINGS_EMPTY_RECYCLE = 50308
local MSG_PREVIEW_SET_NEW = 50401
local MSG_SHOT_LAYOUT_TOGGLE = 50501
local MSG_SHOT_ANIMATION_TOGGLE = 50502
local MSG_SHOT_FX_TOGGLE = 50503
local MSG_ASSET_DRAW_TOGGLE = 50511
local MSG_ASSET_RIG_TOGGLE = 50512
local MSG_ASSET_FX_TOGGLE = 50513
local MSG_SEQUENCE_LAYOUT = 50521
local MSG_SEQUENCE_ANIMATION = 50522
local MSG_SEQUENCE_FX = 50523
local MSG_DYNAMIC_TYPE_BASE = 51000

local BROWSER_LIST_HEIGHT = 334
local VERSION_LIST_WIDTH = 268

local state = {
	project = nil,
	current_user = nil,
	browser_mode = "assets",
	selected_type = nil,
	selected_asset_id = nil,
	selected_variant_id = nil,
	selected_work_branch_id = nil,
	selected_work_type = nil,
	selected_shot_id = nil,
	selected_episode = nil,
	selected_sequence = nil,
	selected_work_version = nil,
	selected_publish_version = nil,
	selected_version_kind = "work",
	assets = {},
	assets_by_id = {},
	shots = {},
	shots_by_id = {},
	type_rows = {},
	asset_rows = {},
	variant_rows = {},
	work_type_rows = {},
	work_item_rows = {},
	work_version_rows = {},
	publish_version_rows = {},
	refreshing_lists = false
}

local function module_dir()
	local source = debug.getinfo(1, "S").source:gsub("^@", "")
	return source:match("^(.*[\\/])") or ""
end

local MODULE_DIR = module_dir()
local RESOURCE_DIR = MODULE_DIR:gsub("flowinator[/\\]?$", "")
local PREVIEW_CACHE_DIR = Paths.join(RESOURCE_DIR, "preview_cache")
local PREVIEW_RESOURCE_PREFIX = "ScriptResources/Flowinator/preview_cache/"
local EMPTY_PREVIEW_RESOURCE = PREVIEW_RESOURCE_PREFIX .. "empty"
local text_cache = setmetatable({}, {__mode = "k"})
local preview_cache_ready = false

local function alert(text, line2, line3)
	if LM and LM.GUI and type(LM.GUI.Alert) == "function" then
		LM.GUI.Alert(LM.GUI.ALERT_INFO, text or "", line2, line3)
	else
		print(table.concat({text or "", line2, line3}, "\n"))
	end
end

local function confirm_warning(title, line2, line3, action)
	if LM and LM.GUI and type(LM.GUI.Alert) == "function" then
		local result = LM.GUI.Alert(LM.GUI.ALERT_WARNING, title or "", line2, line3, action or "Delete", "Cancel", nil)
		return result == 0
	end
	return false
end

local function text_value(control)
	if not control then return "" end
	if type(control.Value) == "function" then
		local ok, value = pcall(function() return control:Value() end)
		if ok then return value or "" end
	end
	if type(control.Text) == "function" then
		local ok, value = pcall(function() return control:Text() end)
		if ok then return value or "" end
	end
	return ""
end

local function set_text(control, value)
	if not control then return end
	value = value or ""
	if text_cache[control] == value then
		return
	end
	text_cache[control] = value
	if type(control.SetValue) == "function" then
		pcall(function() control:SetValue(value) end)
	elseif type(control.SetText) == "function" then
		pcall(function() control:SetText(value) end)
	end
	if type(control.Redraw) == "function" then
		pcall(function() control:Redraw() end)
	end
end

local function add_label(layout, text)
	layout:AddChild(LM.GUI.StaticText(text), LM.GUI.ALIGN_LEFT)
end

local function add_dynamic(layout, text, width)
	local label = LM.GUI.DynamicText(text, width or 0)
	layout:AddChild(label, LM.GUI.ALIGN_LEFT)
	return label
end

local function add_button(layout, label, msg)
	local button = LM.GUI.Button(label, msg)
	layout:AddChild(button, LM.GUI.ALIGN_LEFT)
	return button
end

local function add_small_button(layout, label, msg)
	return add_button(layout, " " .. (label or "") .. " ", msg)
end

local function call_method(obj, name, ...)
	local method = obj and obj[name]
	if type(method) == "function" then
		local ok, result = pcall(method, obj, ...)
		if ok then return result end
	end
	return nil
end

local function select_list_item(list, index)
	if not list or type(list.SetSelItem) ~= "function" then return end
	local ok = pcall(function() list:SetSelItem(index, true) end)
	if not ok then
		ok = pcall(function() list:SetSelItem(index, false) end)
	end
	if not ok then
		pcall(function() list:SetSelItem(index) end)
	end
end

local function add_image_button(layout, path, tooltip, msg)
	if LM and LM.GUI and type(LM.GUI.ImageButton) == "function" then
		local ok, button = pcall(function()
			return LM.GUI.ImageButton(path, tooltip or "", true, msg or 0, true)
		end)
		if not ok or not button then
			ok, button = pcall(function()
				return LM.GUI.ImageButton(path, tooltip or "", false, msg or 0, false)
			end)
		end
		if ok and button then
			layout:AddChild(button, LM.GUI.ALIGN_LEFT)
			return button
		end
	end
	local button = LM.GUI.Button("Preview", msg or 0)
	if type(button.SetTooltip) == "function" then
		pcall(function() button:SetTooltip(tooltip or "") end)
	end
	layout:AddChild(button, LM.GUI.ALIGN_LEFT)
	return button
end

local function add_edit(layout, label, default, width)
	layout:AddChild(LM.GUI.StaticText(label), LM.GUI.ALIGN_LEFT)
	local edit = LM.GUI.TextControl(width or 220, default or "", 0, LM.GUI.FIELD_TEXT)
	layout:AddChild(edit, LM.GUI.ALIGN_FILL)
	return edit
end

local function split_csv(text)
	local out = {}
	for part in tostring(text or ""):gmatch("[^,]+") do
		local clean = part:gsub("^%s+", ""):gsub("%s+$", "")
		if clean ~= "" then table.insert(out, clean) end
	end
	return out
end

local function clear_text_list(list)
	if not list or type(list.CountItems) ~= "function" then return end
	for i = list:CountItems() - 1, 0, -1 do
		list:RemoveItem(i, false)
	end
end

local function bind_methods(dialog, methods)
	for name, fn in pairs(methods) do
		if type(fn) == "function" then
			dialog[name] = fn
		end
	end
end

local function select_folder(caption)
	if LM and LM.GUI and type(LM.GUI.SelectFolder) == "function" then
		local ok, folder = pcall(function() return LM.GUI.SelectFolder(caption) end)
		if ok and folder and folder ~= "" then return folder end
	end
	return nil
end

local function with_live_moho(fallback, fn)
	if MOHO and MOHO.ScriptInterfaceHelper then
		local ok, helper = pcall(function() return MOHO.ScriptInterfaceHelper:new_local() end)
		if ok and helper and type(helper.MohoObject) == "function" then
			local ok2, moho = pcall(function() return helper:MohoObject() end)
			if ok2 and moho then
				local ok3, result, err, details = pcall(fn, moho)
				if type(helper.delete) == "function" then pcall(function() helper:delete() end) end
				if ok3 then return result, err, details end
				return nil, result
			end
			if type(helper.delete) == "function" then pcall(function() helper:delete() end) end
		end
	end
	return fn(fallback)
end

local function clip(value, size)
	local text = tostring(value or "")
	local limit = utf8.offset(text, size + 1)
	if not limit or limit > #text then return text end
	return text:sub(1, utf8.offset(text, size - 2) - 1) .. "..."
end

local function append_text(list, value, width)
	for line in (tostring(value) .. "\n"):gmatch("([^\n]*)\n") do
		while #line > 0 do
			local limit = utf8.offset(line, width + 1)
			if limit and limit <= #line then
				local split = line:sub(1, limit - 1):match("^.*[%s/\\]()")
				if split and split > limit / 2 then limit = split end
			end
			list:AddItem(limit and line:sub(1, limit - 1) or line, false)
			line = limit and line:sub(limit) or ""
		end
	end
end

local function show_details(title, lines)
	local dialog = LM.GUI.SimpleDialog(title, {})
	local list = LM.GUI.TextList(600, 300, 0)
	dialog:GetLayout():AddChild(list, LM.GUI.ALIGN_FILL)
	for _, value in ipairs(lines) do append_text(list, value, 80) end
	dialog:DoModal()
end

local function work_label(version)
	if not version or version == 0 then
		return "-"
	end
	return string.format("V%04d", version)
end

local function publish_label(version)
	if not version or version == 0 then
		return "-"
	end
	return string.format("P%03d", version)
end

local function version_row(entry, prefix, live_entry)
	local version = prefix == "V" and work_label(entry.version) or publish_label(entry.version)
	local live = live_entry and live_entry.version == entry.version and "  [Live]" or ""
	return version .. "  " .. clip(entry.author, 22) .. live
end

local function episode_label(episode)
	return episode and episode ~= "" and episode or "Default"
end

local function selected_episode_value()
	return state.selected_episode == "Default" and "" or (state.selected_episode or "")
end

local function work_item_label(branch)
	local name = branch.work_item
	if not name or name == "" or name == "Default Work Item" then return "Default" end
	return name
end

local function short_text(control, value, width)
	value = tostring(value or "")
	set_text(control, clip(value:gsub("%s+", " "), width))
	call_method(control, "SetTooltip", value)
end

-- Keep labels aligned across native layouts, including on high-DPI displays.
local function labeled_value(layout, label, width, label_width)
	layout:PushH()
	local key = add_dynamic(layout, label, label_width or 58)
	local value = add_dynamic(layout, "", width)
	layout:Pop()
	return value, key
end

local function show_folder(control, path, width)
	path = path or ""
	local display = path
	if (utf8.len(path) or 0) > width then
		-- Preserve both the drive/share and the project folder.
		display = path:sub(1, utf8.offset(path, 13) - 1) .. "..." .. path:sub(utf8.offset(path, 15 - width))
	end
	set_text(control, display)
	call_method(control, "SetTooltip", path)
end

local function add_checkbox(layout, label, checked)
	local box = LM.GUI.CheckBox(label)
	box:SetValue(not not checked)
	layout:AddChild(box, LM.GUI.ALIGN_LEFT)
	return box
end

-- These dialogs work entirely from the visible selection. Long notes and
-- paths scroll independently without pushing the other fields off screen.
local function show_info(title, fields, sections)
	local dialog = LM.GUI.SimpleDialog(title, {})
	local l = dialog:GetLayout()
	for _, field in ipairs(fields) do
		local text = field[2]
		if not text or text == "" then text = "-" end
		short_text(labeled_value(l, field[1], 430, 90), text, 65)
	end
	for _, section in ipairs(sections) do
		l:AddChild(LM.GUI.Divider(false), LM.GUI.ALIGN_FILL)
		add_label(l, section[1])
		local content = section[2]
		if content and content ~= "" then
			local list = LM.GUI.TextList(530, 58, 0)
			l:AddChild(list, LM.GUI.ALIGN_FILL)
			append_text(list, content, 68)
		else
			add_label(l, "None")
		end
	end
	dialog:DoModal()
end

local function resolve_preview_path(root, path)
	local resolved = Paths.resolve(root, path)
	if Paths.exists(resolved) then return resolved end
	local filename = path:match("[^/\\]+$") or path
	local legacy = Paths.join(root, "00_Pipeline", "Metadata", "Previews", filename)
	if legacy ~= resolved and Paths.exists(legacy) then return legacy end
	if path ~= resolved and Paths.exists(path) then return path end
end

local function selected_preview_source(asset, entry)
	if entry and entry.preview_path and entry.preview_path ~= "" then
		return entry.preview_path, entry.preview_revision
	end

	local path = asset.preview_path or ""
	if path ~= "" then
		-- The branch's last preview can belong to a different version.
		for _, history in ipairs({asset.workfiles or {}, asset.publishes or {}}) do
			for _, version in ipairs(history) do
				if version.preview_path == path and version.preview_revision then
					return path, version.preview_revision
				end
			end
		end
	end
	return path
end

local function preview_digest(text, first, second)
	first, second = first or 5381, second or 7
	for i = 1, #text do
		local byte = text:byte(i)
		first = (first * 33 + byte) % 2147483647
		second = (second * 65599 + byte) % 2147483629
	end
	return first, second
end

local function preview_cache_path(selection, resources)
	local path = selection.path
	if not path:lower():match("%.png$") then return nil end

	local key = table.concat({selection.root, path, selection.revision or ""}, "\0")
	local cached = resources[key]
	if cached then return cached end

	local src = resolve_preview_path(selection.root, path)
	if not src then return nil end
	local first, second = preview_digest(selection.root .. "|" .. src .. "|")
	if selection.revision then
		first, second = preview_digest(selection.revision, first, second)
	else
		local input = io.open(src, "rb")
		if not input then return nil end
		while true do
			local chunk, err = input:read(65536)
			if not chunk then
				input:close()
				if err then return nil end
				break
			end
			first, second = preview_digest(chunk, first, second)
		end
	end
	local name = string.format("preview_%08x_%08x", first, second)
	local dst = Paths.join(PREVIEW_CACHE_DIR, name .. ".png")
	if Paths.file_size(dst) == 0 then
		if not preview_cache_ready then
			preview_cache_ready = Paths.mkdir(PREVIEW_CACHE_DIR)
		end
		if not preview_cache_ready or not Paths.copy_file(src, dst) or Paths.file_size(dst) == 0 then
			return nil
		end
	end
	local resource = PREVIEW_RESOURCE_PREFIX .. name
	resources[key] = resource
	return resource
end

local ProjectDialog = {}

function ProjectDialog:new(mode)
	local d = LM.GUI.SimpleDialog(mode == "create" and "Create Project" or "Open Project", ProjectDialog)
	bind_methods(d, ProjectDialog)
	ProjectDialog.dialog = d
	ProjectDialog.result = nil
	local l = d:GetLayout()
	d.mode = mode
	if mode == "create" then
		add_label(l, "PROJECT LOCATION")
		d.location = add_edit(l, "Folder", "", 380)
		add_button(l, "Browse Location...", MSG_PROJECT_DIALOG_BROWSE_LOCATION)
		l:AddChild(LM.GUI.Divider(false), LM.GUI.ALIGN_FILL)
		add_label(l, "PROJECT INFO")
		d.name = add_edit(l, "Name", "", 260)
		d.code = add_edit(l, "Code", "", 140)
		d.notes = add_edit(l, "Description / Notes", "", 380)
	else
		add_label(l, "PROJECT ROOT")
		d.root = add_edit(l, "Folder", "", 380)
		add_button(l, "Browse Project Root...", MSG_PROJECT_DIALOG_BROWSE_ROOT)
		l:AddChild(LM.GUI.Divider(false), LM.GUI.ALIGN_FILL)
		add_label(l, "RECENT PROJECTS")
		d.recentProjectList = LM.GUI.TextList(380, 120, MSG_PROJECT_DIALOG_RECENT_SELECTED)
		l:AddChild(d.recentProjectList, LM.GUI.ALIGN_FILL)
		add_label(l, "Select the folder that contains 00_Pipeline.")
		d:refresh_recent_projects()
	end
	return d
end

function ProjectDialog:refresh_recent_projects()
	if not self.recentProjectList then return end
	clear_text_list(self.recentProjectList)
	ProjectDialog.recent_rows = {}
	local seen = {}
	local recent = Project.local_state()
	local labels = recent.project_labels or {}
	for _, root in ipairs(recent.recent_projects or {}) do
		if root and root ~= "" and not seen[root] then
			seen[root] = true
			-- Avoid contacting offline network shares just to open the picker.
			local label = labels[root] and (labels[root] .. "    " .. root) or root
			table.insert(ProjectDialog.recent_rows, {root = root, label = label})
			call_method(self.recentProjectList, "AddItem", label, false)
		end
	end
	call_method(self.recentProjectList, "Redraw")
end

local function set_project_root(dialog, path)
	text_cache[dialog.root] = nil
	set_text(dialog.root, path)
	-- Keep the full picker value even if the native text field truncates it.
	dialog.picked_root = path
	dialog.displayed_root = text_value(dialog.root)
end

local function project_root_value(dialog)
	local value = text_value(dialog.root)
	if value == dialog.displayed_root then return dialog.picked_root end
	return value
end

function ProjectDialog:HandleMessage(msg)
	local d = ProjectDialog.dialog or self
	if msg == MSG_PROJECT_DIALOG_BROWSE_LOCATION then
		local folder = select_folder("Select Project Location")
		if folder then set_text(d.location, folder) end
	elseif msg == MSG_PROJECT_DIALOG_BROWSE_ROOT then
		local folder = select_folder("Select Project Root")
		if folder then set_project_root(d, folder) end
	elseif msg == MSG_PROJECT_DIALOG_RECENT_SELECTED then
		local index = call_method(d.recentProjectList, "SelItem") or -1
		local row = (ProjectDialog.recent_rows or {})[index + 1]
		if row then set_project_root(d, row.root) end
	end
end

function ProjectDialog:OnOK()
	local d = ProjectDialog.dialog or self
	if d.mode == "create" then
		ProjectDialog.result = {
			location = text_value(d.location),
			name = text_value(d.name),
			code = text_value(d.code),
			notes = text_value(d.notes)
		}
	else
		ProjectDialog.result = {root = project_root_value(d)}
	end
end

local UserDialog = {}

function UserDialog:new(title)
	local d = LM.GUI.SimpleDialog(title, UserDialog)
	bind_methods(d, UserDialog)
	UserDialog.dialog = d
	UserDialog.result = nil
	local l = d:GetLayout()
	d.username = add_edit(l, "Username", "", 220)
	d.password = add_edit(l, "Password", "", 220)
	return d
end

function UserDialog:OnOK()
	local d = UserDialog.dialog or self
	UserDialog.result = {
		username = text_value(d.username),
		password = text_value(d.password)
	}
end

local ProjectSettingsDialog = {}

local function selected_settings_user(d)
	local index = call_method(d.usersList, "SelItem") or -1
	return d.user_rows and d.user_rows[index + 1]
end

local function update_user_actions(d)
	local row = selected_settings_user(d)
	local admin = row and row.role == Users.ROLE_ADMIN
	local last_admin = admin and d.admin_count == 1
	local description = "Select a user to manage their role or remove them."
	if row then
		description = row.username .. "   /   " .. Users.role_label(row.role)
		if last_admin then
			description = description .. "   /   Only admin"
		elseif row.created ~= "" then
			description = description .. "   /   Added " .. row.created:sub(1, 10)
		end
	end
	short_text(d.selectedUser, description, 60)
	call_method(d.makeAdmin, "Enable", row ~= nil and not admin)
	call_method(d.makeArtist, "Enable", not not (admin and not last_admin))
	call_method(d.deleteUser, "Enable", row ~= nil and not last_admin)
end

local function refresh_settings_users(d, data, select_name)
	local err
	if not data then data, err = Users.load(state.project.root) end
	d.loading_users = true
	d.user_rows, d.admin_count = {}, 0
	clear_text_list(d.usersList)
	local selected_index
	if not err then
		for _, user in ipairs(data.users or {}) do
			local name = user.username or ""
			local role = user.role or Users.ROLE_ARTIST
			if role == Users.ROLE_ADMIN then d.admin_count = d.admin_count + 1 end
			if name == select_name then selected_index = #d.user_rows end
			d.user_rows[#d.user_rows + 1] = {username = name, role = role, created = user.created or ""}
			local suffix = name == state.current_user and "   (you)" or ""
			d.usersList:AddItem(name .. "    /    " .. Users.role_label(role) .. suffix, false)
		end
	end
	if selected_index then select_list_item(d.usersList, selected_index) end
	call_method(d.usersList, "Redraw")
	d.loading_users = false
	local count = #d.user_rows
	set_text(d.usersHeading, err and "PROJECT USERS   /   Unavailable" or ("PROJECT USERS   (" .. count .. ")"))
	local first = not err and count == 0
	if first or d.first_account then d.grantAdmin:SetValue(first) end
	d.first_account = first
	call_method(d.grantAdmin, "Enable", not err and not first)
	call_method(d.createUser, "Enable", not err)
	set_text(d.accountHint, first and "The first user is always a Project Admin." or "New users start as Artists unless you grant admin access.")
	update_user_actions(d)
	if err then alert(err) end
end

local function project_settings_column(d, l, project)
	l:PushV(LM.GUI.ALIGN_TOP)
	add_label(l, "PROJECT DETAILS")
	l:AddChild(LM.GUI.Divider(false), LM.GUI.ALIGN_FILL)
	d.name = add_edit(l, "Project name", project.name or "", 280)
	d.notes = add_edit(l, "Project notes", project.notes or "", 280)
	d.episodes = add_checkbox(l, "Organize shots by episode", project.use_episodes)
	d.initial_name, d.initial_notes = text_value(d.name), text_value(d.notes)
	d.initial_episodes = d.episodes:Value()
	add_label(l, "Confirm the dialog to save project changes.")
	l:AddChild(LM.GUI.Divider(false), LM.GUI.ALIGN_FILL)
	add_label(l, "LOCATION")
	short_text(labeled_value(l, "Code", 214), project.code, 32)
	show_folder(labeled_value(l, "Folder", 214), project.root, 32)
	l:AddChild(LM.GUI.Divider(false), LM.GUI.ALIGN_FILL)
	add_label(l, "FLOWINATOR RECYCLE")
	add_label(l, "Emptying the recycle folder is permanent.")
	add_button(l, "Empty Recycle...", MSG_SETTINGS_EMPTY_RECYCLE)
	l:Pop()
end

local function user_settings_column(d, l)
	l:PushV(LM.GUI.ALIGN_TOP)
	add_label(l, "CREATE USER")
	l:AddChild(LM.GUI.Divider(false), LM.GUI.ALIGN_FILL)
	l:PushH()
	l:PushV(LM.GUI.ALIGN_TOP)
	d.username = add_edit(l, "Username", "", 190)
	l:Pop()
	l:PushV(LM.GUI.ALIGN_TOP)
	d.password = add_edit(l, "Password", "", 190)
	l:Pop()
	l:Pop()
	d.accountHint = add_dynamic(l, "", 400)
	l:PushH()
	d.grantAdmin = add_checkbox(l, "Grant Project Admin access", false)
	d.createUser = add_button(l, "Create User", MSG_SETTINGS_ADD_USER)
	l:Pop()

	l:AddChild(LM.GUI.Divider(false), LM.GUI.ALIGN_FILL)
	d.usersHeading = add_dynamic(l, "PROJECT USERS", 400)
	d.usersList = LM.GUI.TextList(400, 105, MSG_SETTINGS_USER_SELECTED)
	l:AddChild(d.usersList, LM.GUI.ALIGN_FILL)
	d.selectedUser = add_dynamic(l, "", 400)
	l:PushH()
	d.makeAdmin = add_button(l, "Make Admin...", MSG_SETTINGS_ROLE_ADMIN)
	d.makeArtist = add_button(l, "Make Artist...", MSG_SETTINGS_ROLE_ARTIST)
	l:AddChild(LM.GUI.Divider(true), LM.GUI.ALIGN_FILL)
	d.deleteUser = add_button(l, "Delete User...", MSG_SETTINGS_DELETE_USER)
	l:Pop()
	add_label(l, "User changes take effect immediately.")
	l:Pop()
end

function ProjectSettingsDialog:new(user_data)
	local d = LM.GUI.SimpleDialog("Project Settings", ProjectSettingsDialog)
	bind_methods(d, ProjectSettingsDialog)
	ProjectSettingsDialog.dialog = d
	ProjectSettingsDialog.result = nil
	call_method(d, "SetOKLabel", "Save Project")
	call_method(d, "SetOKButtonLabel", "Save Project")
	local l = d:GetLayout()
	l:PushH()
	project_settings_column(d, l, state.project)
	l:AddChild(LM.GUI.Divider(true), LM.GUI.ALIGN_FILL)
	user_settings_column(d, l)
	l:Pop()
	refresh_settings_users(d, user_data)
	return d
end

function ProjectSettingsDialog:HandleMessage(msg)
	local d = ProjectSettingsDialog.dialog or self
	if d.loading_users then return end
	if msg == MSG_SETTINGS_ADD_USER then
		local username = text_value(d.username)
		local role = (d.first_account or d.grantAdmin:Value()) and Users.ROLE_ADMIN or Users.ROLE_ARTIST
		local ok, err = Users.add(state.project.root, username, text_value(d.password), role)
		if not ok then alert(err); return end
		text_cache[d.username], text_cache[d.password] = nil, nil
		set_text(d.username, "")
		set_text(d.password, "")
		d.grantAdmin:SetValue(false)
		refresh_settings_users(d, nil, username)
		alert("User created.", username .. "   /   " .. Users.role_label(role))
	elseif msg == MSG_SETTINGS_USER_SELECTED then
		update_user_actions(d)
	elseif msg == MSG_SETTINGS_ROLE_ADMIN or msg == MSG_SETTINGS_ROLE_ARTIST then
		local row = selected_settings_user(d)
		if not row then alert("Select a user first."); return end
		local role = msg == MSG_SETTINGS_ROLE_ADMIN and Users.ROLE_ADMIN or Users.ROLE_ARTIST
		if role == row.role then return end
		if not confirm_warning("Change role for " .. row.username .. "?",
			"Current role: " .. Users.role_label(row.role), "New role: " .. Users.role_label(role), "Change Role") then return end
		local ok, err = Users.set_role(state.project.root, row.username, role)
		if not ok then alert(err); return end
		refresh_settings_users(d, nil, row.username)
	elseif msg == MSG_SETTINGS_DELETE_USER then
		local row = selected_settings_user(d)
		if not row then alert("Select a user first."); return end
		if not confirm_warning("Delete " .. row.username .. " from this project?",
			"This removes the user's project account.", "Their project files will be kept.", "Delete User") then return end
		local ok, err = Users.delete(state.project.root, row.username, state.current_user)
		if not ok then alert(err); return end
		if state.current_user == row.username then state.current_user = nil end
		refresh_settings_users(d)
	elseif msg == MSG_SETTINGS_EMPTY_RECYCLE then
		if not confirm_warning("Empty Flowinator Recycle?", "All recycled project files will be permanently deleted.",
			"This action cannot be undone.", "Empty Recycle") then return end
		local ok, err = Recycle.clear(state.project.root)
		alert(ok and "Flowinator Recycle emptied." or err)
	end
end

-- Only submit edited fields. Managing accounts must not rewrite project.json
-- or replace notes edited on another workstation while this dialog was open.
local function project_changes(d)
	local changes = {}
	local name, notes, episodes = text_value(d.name), text_value(d.notes), d.episodes:Value()
	if name ~= d.initial_name then changes.name = name end
	if notes ~= d.initial_notes then changes.notes = notes end
	if episodes ~= d.initial_episodes then changes.use_episodes = episodes end
	if next(changes) then return changes end
end

function ProjectSettingsDialog:OnOK()
	ProjectSettingsDialog.result = project_changes(ProjectSettingsDialog.dialog or self)
end

function ProjectSettingsDialog:OnCancel()
	local changes = project_changes(ProjectSettingsDialog.dialog or self)
	ProjectSettingsDialog.result = nil
	if changes and LM.GUI.Alert(LM.GUI.ALERT_WARNING, "Save project changes before closing?",
		"Account changes have already been applied.", "", "Save Project", "Discard", nil) == 0 then
		ProjectSettingsDialog.result = changes
	end
end

local TypeDialog = {}

function TypeDialog:new(title, label)
	local d = LM.GUI.SimpleDialog(title or "Add Type", TypeDialog)
	bind_methods(d, TypeDialog)
	TypeDialog.dialog = d
	TypeDialog.result = nil
	local l = d:GetLayout()
	d.name = add_edit(l, label or "Type Name", "", 220)
	return d
end

function TypeDialog:OnOK()
	local d = TypeDialog.dialog or self
	TypeDialog.result = text_value(d.name)
end

local WorkItemDialog = {}

function WorkItemDialog:new(prefix)
	local d = LM.GUI.SimpleDialog("Add Work Item", WorkItemDialog)
	bind_methods(d, WorkItemDialog)
	WorkItemDialog.dialog = d
	WorkItemDialog.result = nil
	local l = d:GetLayout()
	add_label(l, "Scene Name")
	add_dynamic(l, prefix or "", 300)
	d.name = add_edit(l, "Suffix", "", 180)
	return d
end

function WorkItemDialog:OnOK()
	local d = WorkItemDialog.dialog or self
	WorkItemDialog.result = text_value(d.name)
end

local SequenceDialog = {}

local function sequence_work_type_status()
	local selected = {}
	if SequenceDialog.layout_selected then table.insert(selected, "Layout") end
	if SequenceDialog.animation_selected then table.insert(selected, "Animation") end
	if SequenceDialog.fx_selected then table.insert(selected, "FX") end
	return #selected > 0 and ("Selected: " .. table.concat(selected, ", ")) or "Selected: none"
end

function SequenceDialog:new()
	local d = LM.GUI.SimpleDialog("Add Sequence", SequenceDialog)
	bind_methods(d, SequenceDialog)
	SequenceDialog.dialog = d
	SequenceDialog.result = nil
	SequenceDialog.layout_selected = true
	SequenceDialog.animation_selected = false
	SequenceDialog.fx_selected = false
	local l = d:GetLayout()
	d.sequence = add_edit(l, "Sequence", state.selected_sequence or "SQ01", 120)
	d.shot_count = add_edit(l, "Shot Count", "1", 100)
	add_label(l, "Work Type")
	l:PushH()
	add_button(l, "Layout", MSG_SEQUENCE_LAYOUT)
	add_button(l, "Animation", MSG_SEQUENCE_ANIMATION)
	add_button(l, "FX", MSG_SEQUENCE_FX)
	l:Pop()
	d.workTypeStatus = add_dynamic(l, sequence_work_type_status(), 260)
	return d
end

function SequenceDialog:HandleMessage(msg)
	if msg == MSG_SEQUENCE_LAYOUT then SequenceDialog.layout_selected = not SequenceDialog.layout_selected end
	if msg == MSG_SEQUENCE_ANIMATION then SequenceDialog.animation_selected = not SequenceDialog.animation_selected end
	if msg == MSG_SEQUENCE_FX then SequenceDialog.fx_selected = not SequenceDialog.fx_selected end
	set_text((SequenceDialog.dialog or self).workTypeStatus, sequence_work_type_status())
end

function SequenceDialog:OnOK()
	local d = SequenceDialog.dialog or self
	SequenceDialog.result = {
		sequence = text_value(d.sequence),
		shot_count = tonumber(text_value(d.shot_count)) or 0,
		work_types = {}
	}
	if SequenceDialog.layout_selected then table.insert(SequenceDialog.result.work_types, "Layout") end
	if SequenceDialog.animation_selected then table.insert(SequenceDialog.result.work_types, "Animation") end
	if SequenceDialog.fx_selected then table.insert(SequenceDialog.result.work_types, "FX") end
end

local ShotDialog = {}

local function shot_work_type_status()
	local selected = {}
	if ShotDialog.layout_selected then table.insert(selected, "Layout") end
	if ShotDialog.animation_selected then table.insert(selected, "Animation") end
	if ShotDialog.fx_selected then table.insert(selected, "FX") end
	if #selected == 0 then return "Selected: none" end
	return "Selected: " .. table.concat(selected, ", ")
end

function ShotDialog:new()
	local d = LM.GUI.SimpleDialog("Create Shot", ShotDialog)
	bind_methods(d, ShotDialog)
	ShotDialog.dialog = d
	ShotDialog.result = nil
	ShotDialog.layout_selected = true
	ShotDialog.animation_selected = true
	ShotDialog.fx_selected = false
	local l = d:GetLayout()
	add_label(l, "Episode: " .. episode_label(selected_episode_value()))
	add_label(l, "Sequence: " .. (state.selected_sequence or ""))
	d.name = add_edit(l, "Shot Name", "", 220)
	add_label(l, "Work Types")
	l:PushH()
	add_button(l, "Layout", MSG_SHOT_LAYOUT_TOGGLE)
	add_button(l, "Animation", MSG_SHOT_ANIMATION_TOGGLE)
	add_button(l, "FX", MSG_SHOT_FX_TOGGLE)
	l:Pop()
	d.workTypeStatus = add_dynamic(l, shot_work_type_status(), 260)
	d.custom_work_type = add_edit(l, "Custom Work Type", "", 180)
	d.commit = add_edit(l, "Description / Notes", "", 300)
	return d
end

function ShotDialog:HandleMessage(msg)
	local d = ShotDialog.dialog or self
	if msg == MSG_SHOT_LAYOUT_TOGGLE then
		ShotDialog.layout_selected = not ShotDialog.layout_selected
	elseif msg == MSG_SHOT_ANIMATION_TOGGLE then
		ShotDialog.animation_selected = not ShotDialog.animation_selected
	elseif msg == MSG_SHOT_FX_TOGGLE then
		ShotDialog.fx_selected = not ShotDialog.fx_selected
	else
		return
	end
	set_text(d.workTypeStatus, shot_work_type_status())
end

function ShotDialog:OnOK()
	local d = ShotDialog.dialog or self
	ShotDialog.result = {
		episode = selected_episode_value(),
		sequence = state.selected_sequence or "",
		name = text_value(d.name),
		commit = text_value(d.commit),
		work_types = {}
	}
	if ShotDialog.layout_selected then table.insert(ShotDialog.result.work_types, "Layout") end
	if ShotDialog.animation_selected then table.insert(ShotDialog.result.work_types, "Animation") end
	if ShotDialog.fx_selected then table.insert(ShotDialog.result.work_types, "FX") end
	for _, custom in ipairs(split_csv(text_value(d.custom_work_type))) do
		table.insert(ShotDialog.result.work_types, custom)
	end
end

local PreviewDialog = {}

function PreviewDialog:new(resource_path)
	local d = LM.GUI.SimpleDialog("Preview Image", PreviewDialog)
	bind_methods(d, PreviewDialog)
	PreviewDialog.dialog = d
	local l = d:GetLayout()
	add_label(l, "PREVIEW IMAGE")
	d.previewImage = add_image_button(l, resource_path or EMPTY_PREVIEW_RESOURCE, "Preview", 0)
	add_button(l, "Set New Preview", MSG_PREVIEW_SET_NEW)
	d.info = add_dynamic(l, "", 220)
	return d
end

function PreviewDialog:HandleMessage(msg)
	if msg == MSG_PREVIEW_SET_NEW then
		local d = PreviewDialog.dialog or self
		local flowinator = UI.dialog
		if flowinator and flowinator:set_preview() then
			set_text(d.info, "Preview updated.")
		end
	end
end

local AssetDialog = {}

local function asset_work_type_status()
	local selected = {}
	if AssetDialog.draw_selected then table.insert(selected, "Draw") end
	if AssetDialog.rig_selected then table.insert(selected, "Rig") end
	if AssetDialog.fx_selected then table.insert(selected, "FX") end
	if #selected == 0 then return "Selected: none" end
	return "Selected: " .. table.concat(selected, ", ")
end

function AssetDialog:new()
	local d = LM.GUI.SimpleDialog("Create Asset", AssetDialog)
	bind_methods(d, AssetDialog)
	AssetDialog.dialog = d
	AssetDialog.result = nil

	local types = state.asset_types or {}
	AssetDialog.available_types = types
	AssetDialog.asset_type = state.selected_type or types[1] or "Character"
	AssetDialog.draw_selected = true
	AssetDialog.rig_selected = true
	AssetDialog.fx_selected = false

	local l = d:GetLayout()
	d.name = add_edit(l, "Asset Name", "", 260)
	add_label(l, "Type")
	for i, type_name in ipairs(types) do
		if (i - 1) % 4 == 0 then l:PushH() end
		add_button(l, type_name, MSG_DYNAMIC_TYPE_BASE + i)
		if i % 4 == 0 or i == #types then l:Pop() end
	end
	d.type_label = add_dynamic(l, "Selected Type: " .. AssetDialog.asset_type, 260)
	add_label(l, "Work Types")
	l:PushH()
	add_button(l, "Draw", MSG_ASSET_DRAW_TOGGLE)
	add_button(l, "Rig", MSG_ASSET_RIG_TOGGLE)
	add_button(l, "FX", MSG_ASSET_FX_TOGGLE)
	l:Pop()
	d.workTypeStatus = add_dynamic(l, asset_work_type_status(), 260)
	d.commit = add_edit(l, "Commit / Details", "", 300)
	return d
end

function AssetDialog:HandleMessage(msg)
	local d = AssetDialog.dialog or self
	if msg > MSG_DYNAMIC_TYPE_BASE and msg <= MSG_DYNAMIC_TYPE_BASE + #AssetDialog.available_types then
		local index = msg - MSG_DYNAMIC_TYPE_BASE
		local selected = AssetDialog.available_types[index]
		if selected then
			AssetDialog.asset_type = selected
			if d.type_label then
				set_text(d.type_label, "Selected Type: " .. selected)
			end
		end
	elseif msg == MSG_ASSET_DRAW_TOGGLE then
		AssetDialog.draw_selected = not AssetDialog.draw_selected
		set_text(d.workTypeStatus, asset_work_type_status())
	elseif msg == MSG_ASSET_RIG_TOGGLE then
		AssetDialog.rig_selected = not AssetDialog.rig_selected
		set_text(d.workTypeStatus, asset_work_type_status())
	elseif msg == MSG_ASSET_FX_TOGGLE then
		AssetDialog.fx_selected = not AssetDialog.fx_selected
		set_text(d.workTypeStatus, asset_work_type_status())
	end
end

function AssetDialog:OnOK()
	local d = AssetDialog.dialog or self
	AssetDialog.result = {
		name = text_value(d.name),
		asset_type = AssetDialog.asset_type or "Character",
		commit = text_value(d.commit),
		work_types = {}
	}
	if AssetDialog.draw_selected then table.insert(AssetDialog.result.work_types, "Draw") end
	if AssetDialog.rig_selected then table.insert(AssetDialog.result.work_types, "Rig") end
	if AssetDialog.fx_selected then table.insert(AssetDialog.result.work_types, "FX") end
end

local CommitDialog = {}

function CommitDialog:new(title)
	local d = LM.GUI.SimpleDialog(title or "Commit", CommitDialog)
	bind_methods(d, CommitDialog)
	CommitDialog.dialog = d
	CommitDialog.result = nil
	local l = d:GetLayout()
	d.commit = add_edit(l, "Commit / Details", "", 360)
	return d
end

function CommitDialog:OnOK()
	local d = CommitDialog.dialog or self
	CommitDialog.result = text_value(d.commit)
end

local function ask_commit(title)
	local d = CommitDialog:new(title)
	CommitDialog.result = nil
	d:DoModal()
	return CommitDialog.result
end

local CharacterReplacementDialog = {}

function CharacterReplacementDialog:OnOK()
	local dialog = CharacterReplacementDialog.dialog
	local selected = dialog.rows[(dialog.sourceList:SelItem() or -1) + 1]
	if selected then
		CharacterReplacementDialog.result = {id = selected.id, relative = dialog.relativeCheck:Value()}
	end
end

local function ask_character_to_replace(rows, selected, rig)
	local dialog = LM.GUI.SimpleDialog("Replace Character", CharacterReplacementDialog)
	bind_methods(dialog, CharacterReplacementDialog)
	CharacterReplacementDialog.dialog = dialog
	CharacterReplacementDialog.result = nil
	dialog.rows = rows
	local layout = dialog:GetLayout()
	add_label(layout, "Live Publish: " .. table.concat({rig.name, rig.variant, rig.work_item}, " / "))
	add_label(layout, "Select the character to replace in the current scene.")
	dialog.sourceList = LM.GUI.TextList(420, 145, 0)
	layout:AddChild(dialog.sourceList, LM.GUI.ALIGN_FILL)
	for _, row in ipairs(rows) do dialog.sourceList:AddItem(row.label, false) end
	select_list_item(dialog.sourceList, (selected or 1) - 1)
	dialog.relativeCheck = LM.GUI.CheckBox("Adapt motion to the new rig's Frame 0")
	dialog.relativeCheck:SetValue(true)
	layout:AddChild(dialog.relativeCheck, LM.GUI.ALIGN_LEFT)
	add_label(layout, "In Moho's import dialog, select the character Bone Layer and Import by Reference.")
	dialog:DoModal()
	local result = CharacterReplacementDialog.result
	CharacterReplacementDialog.dialog = nil
	CharacterReplacementDialog.result = nil
	return result
end

local FlowinatorDialog = {}

local function browser_column(layout, title, width, select_msg, add_msg, delete_msg)
	layout:PushV(LM.GUI.ALIGN_TOP)
	local heading = add_dynamic(layout, title, width)
	local list = LM.GUI.TextList(width, BROWSER_LIST_HEIGHT, select_msg)
	layout:AddChild(list, LM.GUI.ALIGN_FILL)
	layout:PushH()
	local create = add_small_button(layout, "Add", add_msg)
	local remove = add_small_button(layout, "Delete", delete_msg)
	layout:Pop()
	layout:Pop()
	layout:AddChild(LM.GUI.Divider(true), LM.GUI.ALIGN_FILL)
	return heading, list, create, remove
end

local function build_toolbar(d, l)
	-- The original wordmark fits beside four rows of project information.
	l:PushH()
	local ok, banner = pcall(function()
		return LM.GUI.ImageButton("ScriptResources/Ikon/Banner", "Flowinator", false, 0, false)
	end)
	if ok and banner then
		l:AddChild(banner, LM.GUI.ALIGN_LEFT)
	else
		add_label(l, "Flowinator")
	end
	l:AddChild(LM.GUI.Divider(true), LM.GUI.ALIGN_FILL)

	l:PushV(LM.GUI.ALIGN_TOP)
	d.projectStatus = labeled_value(l, "PROJECT", 330)
	d.projectFolder = labeled_value(l, "Folder", 330)
	d.projectNotes = labeled_value(l, "Notes", 330)
	l:PushH()
	add_button(l, "New Project", MSG_NEW_PROJECT)
	add_button(l, "Select Project", MSG_OPEN_PROJECT)
	d.infoButton = add_button(l, "Project Info", MSG_PROJECT_INFO)
	d.settingsButton = add_button(l, "Settings", MSG_PROJECT_SETTINGS)
	l:Pop()
	l:Pop()

	l:AddChild(LM.GUI.Divider(true), LM.GUI.ALIGN_FILL)
	l:PushV(LM.GUI.ALIGN_TOP)
	add_label(l, "ACCOUNT")
	d.userStatus = add_dynamic(l, "", 150)
	d.roleStatus = add_dynamic(l, "", 150)
	l:PushH()
	d.loginButton = add_button(l, "Login", MSG_LOGIN)
	d.logoutButton = add_button(l, "Log Out", MSG_LOGOUT)
	l:Pop()
	l:Pop()
	l:Pop()
	l:AddChild(LM.GUI.Divider(false), LM.GUI.ALIGN_FILL)

	l:PushH()
	d.assetsModeButton = add_button(l, "Assets", MSG_MODE_ASSETS)
	d.shotsModeButton = add_button(l, "Shots", MSG_MODE_SHOTS)
	d.refreshButton = add_button(l, "Refresh", MSG_REFRESH)
	l:AddChild(LM.GUI.Divider(true), LM.GUI.ALIGN_FILL)
	d.filterLabel = add_dynamic(l, "Asset name", 78)
	d.filterText = LM.GUI.TextControl(142, state.filter or "", MSG_FILTER, LM.GUI.FIELD_TEXT)
	l:AddChild(d.filterText, LM.GUI.ALIGN_LEFT)
	d.filterButton = add_button(l, "Find", MSG_FILTER)
	d.clearFilterButton = add_button(l, "Clear", MSG_CLEAR_FILTER)
	d.matchCount = add_dynamic(l, "", 136)
	l:Pop()
	l:AddChild(LM.GUI.Divider(false), LM.GUI.ALIGN_FILL)
end

local function build_inspector(d, l)
	l:PushV(LM.GUI.ALIGN_TOP)
	l:PushH()
	d.itemHeading = add_dynamic(l, "ASSET", 52)
	d.assetName = add_dynamic(l, "", 154)
	d.itemInfoButton = add_button(l, "Info", MSG_ITEM_INFO)
	l:Pop()
	d.workContext = labeled_value(l, "Work", 207, 52)
	d.assetMeta = labeled_value(l, "Owner", 207, 52)
	d.versionInfo = labeled_value(l, "Version", 207, 52)
	d.publishCommitInfo, d.noteHeading = labeled_value(l, "Notes", 207, 52)
	l:PushH()
	d.previewButton = add_button(l, "Preview", MSG_SHOW_PREVIEW)
	d.folderButton = add_button(l, "Open Folder", MSG_OPEN_FOLDER)
	d.versionDetailsButton = add_button(l, "Version Details", MSG_VERSION_DETAILS)
	l:Pop()
	l:AddChild(LM.GUI.Divider(false), LM.GUI.ALIGN_FILL)
	d.workHeading = add_dynamic(l, "WORK VERSIONS", VERSION_LIST_WIDTH)
	d.workVersionList = LM.GUI.TextList(VERSION_LIST_WIDTH, 76, MSG_WORK_VERSION_SELECTED)
	l:AddChild(d.workVersionList, LM.GUI.ALIGN_FILL)
	l:PushH()
	d.loadButton = add_button(l, "Load", MSG_LOAD_VERSION)
	d.deleteVersionButton = add_button(l, "Delete", MSG_DELETE_WORK_VERSION)
	d.recoverButton = add_button(l, "Recover Workfiles", MSG_RECOVER_WORKFILES)
	l:Pop()
	d.publishHeading = add_dynamic(l, "PUBLISH VERSIONS", VERSION_LIST_WIDTH)
	d.publishVersionList = LM.GUI.TextList(VERSION_LIST_WIDTH, 58, MSG_PUBLISH_VERSION_SELECTED)
	l:AddChild(d.publishVersionList, LM.GUI.ALIGN_FILL)
	l:PushH()
	d.importLiveButton = add_button(l, "Import Live", MSG_IMPORT_LIVE)
	d.referenceLiveButton = add_button(l, "Reference Live", MSG_REFERENCE_LIVE)
	d.replaceButton = add_button(l, "Replace", MSG_REPLACE_CHARACTER)
	l:Pop()
	l:AddChild(LM.GUI.Divider(false), LM.GUI.ALIGN_FILL)
	d.actionStatus = add_dynamic(l, "", VERSION_LIST_WIDTH)
	l:PushH()
	d.createWorkButton = add_button(l, "Create Workfile", MSG_CREATE_WORKFILE)
	d.saveVersionButton = add_button(l, "Save New Version", MSG_SAVE_VERSION)
	d.publishButton = add_button(l, "Publish", MSG_PUBLISH_VERSION)
	l:Pop()
	l:Pop()
end

function FlowinatorDialog:new(moho, version)
	local d = LM.GUI.SimpleDialog("Flowinator v" .. version, FlowinatorDialog)
	bind_methods(d, FlowinatorDialog)
	FlowinatorDialog.dialog = d
	d.moho = moho
	d.preview_resources = {}
	d:load_last_project()
	local l = d:GetLayout()
	build_toolbar(d, l)
	l:PushH()
	d.typeTitle, d.typeList, d.addTypeButton, d.deleteTypeButton =
		browser_column(l, "TYPE", 108, MSG_TYPE_SELECTED, MSG_ADD_TYPE, MSG_DELETE_TYPE)
	d.nameTitle, d.assetList, d.createItemButton, d.deleteItemButton =
		browser_column(l, "NAME", 128, MSG_ASSET_SELECTED, MSG_CREATE_ASSET, MSG_DELETE_ITEM)
	d.variantTitle, d.variantList, d.addVariantButton, d.deleteVariantButton =
		browser_column(l, "VARIANT", 100, MSG_VARIANT_SELECTED, MSG_ADD_VARIANT, MSG_DELETE_VARIANT)
	d.workTypeTitle, d.workTypeList, d.addWorkTypeButton, d.deleteWorkTypeButton =
		browser_column(l, "WORK TYPE", 100, MSG_WORK_TYPE_SELECTED, MSG_ADD_WORK_TYPE, MSG_DELETE_WORK_TYPE)
	d.workItemTitle, d.workItemList, d.addWorkItemButton, d.deleteWorkItemButton =
		browser_column(l, "WORK ITEM", 106, MSG_WORK_ITEM_SELECTED, MSG_ADD_WORK_ITEM, MSG_DELETE_WORK_ITEM)
	build_inspector(d, l)
	l:Pop()
	d:refresh()
	return d
end

function FlowinatorDialog:HandleMessage(msg)
	local d = FlowinatorDialog.dialog or self
	if msg == MSG_FILTER or msg == MSG_CLEAR_FILTER then
		if not d.changing_filter and not state.refreshing_lists then d:apply_filter(msg == MSG_CLEAR_FILTER) end
	elseif msg == MSG_PROJECT_INFO then
		local project = state.project
		if project then
			show_info("Project Info", {
				{"Project", project.name}, {"Code", project.code}, {"Created", project.created},
				{"Episodes", project.use_episodes and "Enabled" or "Disabled"}
			}, {{"PROJECT FOLDER", project.root}, {"PROJECT NOTES", project.notes}})
		end
	elseif msg == MSG_ITEM_INFO then
		d:show_item_info()
	elseif msg == MSG_NEW_PROJECT then
		d:new_project()
	elseif msg == MSG_OPEN_PROJECT then
		d:open_project()
	elseif msg == MSG_ADD_USER then
		d:add_user()
	elseif msg == MSG_LOGIN then
		d:login()
	elseif msg == MSG_LOGOUT then
		d:logout()
	elseif msg == MSG_PROJECT_SETTINGS then
		d:project_settings()
	elseif msg == MSG_TYPE_SELECTED then
		if state.refreshing_lists then return end
		d:select_type_from_list()
	elseif msg == MSG_ADD_TYPE then
		d:add_type()
	elseif msg == MSG_DELETE_TYPE then
		d:delete_type()
	elseif msg == MSG_MODE_ASSETS then
		d:set_browser_mode("assets")
	elseif msg == MSG_MODE_SHOTS then
		d:set_browser_mode("shots")
	elseif msg == MSG_REFRESH then
		if not state.project then return end
		local project, err = Project.open(state.project.root)
		if not project then alert(err); return end
		state.project = project
		d.preview_resources = {}
		state.loaded_modes = {}
		d:reload_assets()
		d:refresh()
	elseif msg == MSG_VERSION_DETAILS then
		local asset = d.displayed_item
		local entry, kind = d:selected_version_entry(asset)
		if entry then
			local label = kind == "publish" and publish_label(entry.version) or work_label(entry.version)
			show_info("Version Details", {
				{"Work item", d.item_title}, {"Version", label}, {"Author", entry.author},
				{"Created", entry.created}, {"Owner", asset.owner}
			}, {{"COMMIT NOTES", entry.comment}, {"FILE", Paths.resolve(state.project.root, entry.path)},
				{asset.kind == "shot" and "SHOT NOTES" or "ASSET NOTES", asset.description}})
		end
	elseif msg == MSG_ASSET_SELECTED then
		if state.refreshing_lists then return end
		d:select_asset_from_list()
	elseif msg == MSG_VARIANT_SELECTED then
		if state.refreshing_lists then return end
		d:select_variant_from_list()
	elseif msg == MSG_WORK_TYPE_SELECTED then
		if state.refreshing_lists then return end
		d:select_work_type_from_list()
	elseif msg == MSG_WORK_ITEM_SELECTED then
		if state.refreshing_lists then return end
		d:select_work_item_from_list()
	elseif msg == MSG_WORK_VERSION_SELECTED then
		if state.refreshing_lists then return end
		d:select_work_version_from_list()
	elseif msg == MSG_PUBLISH_VERSION_SELECTED then
		if state.refreshing_lists then return end
		d:select_publish_version_from_list()
	elseif msg == MSG_CREATE_ASSET then
		d:create_asset()
	elseif msg == MSG_ADD_VARIANT then
		d:add_variant()
	elseif msg == MSG_ADD_WORK_TYPE then
		d:add_work_type()
	elseif msg == MSG_ADD_WORK_ITEM then
		d:add_work_item()
	elseif msg == MSG_DELETE_ITEM then
		d:delete_item()
	elseif msg == MSG_DELETE_VARIANT then
		d:delete_variant()
	elseif msg == MSG_DELETE_WORK_TYPE then
		d:delete_work_type()
	elseif msg == MSG_DELETE_WORK_ITEM then
		d:delete_work_item()
	elseif msg == MSG_SHOW_PREVIEW then
		d:show_preview()
	elseif msg == MSG_REFERENCE_LIVE then
		d:reference_live_publish()
	elseif msg == MSG_IMPORT_LIVE then
		d:import_live_publish()
	elseif msg == MSG_REPLACE_CHARACTER then
		d:replace_character()
	elseif msg == MSG_LOAD_VERSION then
		d:load_version()
	elseif msg == MSG_DELETE_WORK_VERSION then
		d:delete_work_version()
	elseif msg == MSG_RECOVER_WORKFILES then
		d:recover_workfiles()
	elseif msg == MSG_CREATE_WORKFILE then
		d:create_workfile()
	elseif msg == MSG_SAVE_VERSION then
		d:save_version()
	elseif msg == MSG_PUBLISH_VERSION then
		d:publish_version()
	elseif msg == MSG_OPEN_FOLDER then
		d:open_folder()
	end
end

function FlowinatorDialog:UpdateWidgets()
	-- Keep modeless UI responsive; refresh only after explicit Flowinator actions.
end

function FlowinatorDialog:OnClose()
	FlowinatorDialog.dialog, UI.dialog = nil, nil
end

function FlowinatorDialog:OnOK()
	-- Moho routes the modeless window's X button through OnOK.
	FlowinatorDialog.dialog, UI.dialog = nil, nil
end

function FlowinatorDialog:OnCancel()
	FlowinatorDialog.dialog, UI.dialog = nil, nil
end

function FlowinatorDialog:require_project()
	if not state.project or not state.project.root then
		alert("Open or create a project first.")
		return false
	end
	return true
end

function FlowinatorDialog:current_user()
	if not self:require_project() then return nil end
	local user = state.current_user
	if not user or user == "" then
		user = Users.current(state.project.root)
		state.current_user = user
	end
	if not user or user == "" then
		alert("Login with a project user first.")
		return nil
	end
	return user
end

function FlowinatorDialog:require_project_admin()
	if not self:require_project() then return nil end
	-- A new project has no session yet; its first account is always an admin.
	local user_data, err = Users.load(state.project.root)
	if err then alert(err); return nil end
	if #(user_data.users or {}) == 0 then
		return "__first_admin__", user_data
	end
	local user = self:current_user()
	if not user then return nil end
	for _, account in ipairs(user_data.users) do
		if account.username == user and account.role == Users.ROLE_ADMIN then return user, user_data end
	end
	alert("Project Admin access is required.")
	return nil
end

-- Distinct folders with the same ID cannot safely share a selection.
-- Selecting either row must not open the other folder's work history.
local function index_item(by_id, item)
	if by_id[item.id] == nil then
		by_id[item.id] = item
	else
		by_id[item.id] = false
	end
end

function FlowinatorDialog:reload_assets()
	-- Only load the collection that is visible.
	if not state.project then return end
	local root = state.project.root
	local err
	if state.browser_mode == "shots" then
		state.shots, err, state.shot_sequences = Shots.browse(root)
		state.shots_by_id = {}
		state.shots_by_sequence = {}
		-- The shot index appends new entries. Keep that order within each sequence.
		for _, shot in ipairs(state.shots) do
			index_item(state.shots_by_id, shot)
			local episode = episode_label(shot.episode)
			local sequences = state.shots_by_sequence[episode] or {}
			state.shots_by_sequence[episode] = sequences
			local key = shot.sequence or ""
			sequences[key] = sequences[key] or {}
			table.insert(sequences[key], shot)
		end
	else
		state.assets, err, state.asset_types = Assets.browse(root)
		state.assets_by_id = {}
		for _, asset in ipairs(state.assets) do index_item(state.assets_by_id, asset) end
	end
	state.loaded_modes = state.loaded_modes or {}
	state.loaded_modes[state.browser_mode] = not err
	if err then alert(err) end
end

function FlowinatorDialog:load_last_project()
	state.loaded_modes = {}
	if state.project then
		self:reload_assets()
		return
	end
	local project = Project.open_last()
	if project then
		state.project = project
		state.selected_type = nil
		self:reset_selection()
		self:reload_assets()
	end
end

function FlowinatorDialog:activate_project(root, project)
	local read_error
	if not project then project, read_error = Project.open(root, true) end
	if not project then
		alert(read_error or "Project metadata was not found.")
		return false
	end
	root = project.root
	state.project = project
	self.preview_selection = nil
	self.preview_resources = {}
	state.mode_selections = {}
	self:reset_filter()
	state.loaded_modes = {}
	Project.remember(root, project)
	state.selected_type = nil
	self:reset_selection()
	self:reload_assets()
	self:refresh()
	return true
end

function FlowinatorDialog:reset_version_selection()
	state.selected_work_version = nil
	state.selected_publish_version = nil
	state.selected_version_kind = "work"
end

function FlowinatorDialog:reset_selection()
	state.selected_asset_id = nil
	state.selected_shot_id = nil
	state.selected_variant_id = nil
	state.selected_work_branch_id = nil
	state.selected_work_type = nil
	state.selected_episode = nil
	state.selected_sequence = nil
	self:reset_version_selection()
end

function FlowinatorDialog:replace_asset_in_state(asset)
	if not asset or not asset.id then return end
	for i, item in ipairs(state.assets or {}) do
		if item.id == asset.id then
			state.assets[i] = asset
			break
		end
	end
	state.assets_by_id[asset.id] = asset
end

function FlowinatorDialog:replace_shot_in_state(shot)
	if not shot or not shot.id then return end
	shot.kind = "shot"
	shot.type = "Shot"
	for i, item in ipairs(state.shots or {}) do
		if item.id == shot.id then
			state.shots[i] = shot
			break
		end
	end
	state.shots_by_id[shot.id] = shot
end

local selection_fields = {
	"selected_type", "selected_asset_id", "selected_variant_id", "selected_episode", "selected_sequence",
	"selected_shot_id", "selected_work_type", "selected_work_branch_id", "selected_work_version",
	"selected_publish_version", "selected_version_kind", "filter"
}

function FlowinatorDialog:reset_filter(value)
	state.filter = value or ""
	if not self.filterText or text_value(self.filterText) == state.filter then return end
	self.changing_filter = true
	text_cache[self.filterText] = nil
	set_text(self.filterText, state.filter)
	self.changing_filter = false
end

function FlowinatorDialog:apply_filter(clear)
	local query = clear and "" or text_value(self.filterText)
	query = query:match("^%s*(.-)%s*$")
	local changed = query ~= (state.filter or "")
	if clear then self:reset_filter() else state.filter = query end
	if not changed then return end
	if state.browser_mode == "shots" then
		self:refresh_variants(true)
	else
		self:refresh_assets(true)
	end
end

function FlowinatorDialog:set_browser_mode(mode)
	if state.browser_mode == mode then return end
	state.mode_selections = state.mode_selections or {}
	local previous = {}
	for _, key in ipairs(selection_fields) do previous[key] = state[key] end
	state.mode_selections[state.browser_mode] = previous
	state.browser_mode = mode
	local saved = state.mode_selections[mode] or {}
	for _, key in ipairs(selection_fields) do state[key] = saved[key] end
	state.selected_version_kind = state.selected_version_kind or "work"
	self:reset_filter(state.filter)
	if not (state.loaded_modes and state.loaded_modes[mode]) then self:reload_assets() end
	self:refresh_mode_buttons()
	self:refresh_types()
	self:refresh_assets()
end

function FlowinatorDialog:refresh_mode_buttons()
	local shots = state.browser_mode == "shots"
	call_method(self.shotsModeButton, "Enable", not shots)
	call_method(self.assetsModeButton, "Enable", shots)
	set_text(self.filterLabel, shots and "Shot name" or "Asset name")
	set_text(self.typeTitle, shots and "EPISODE" or "TYPE")
	set_text(self.nameTitle, shots and "SEQUENCE" or "ASSET")
	set_text(self.variantTitle, shots and "SHOT" or "VARIANT")
	set_text(self.itemHeading, shots and "SHOT" or "ASSET")
	call_method(self.itemInfoButton, "SetTooltip", shots and "Shot details and notes" or "Asset details and notes")
end

-- The index only provides labels and IDs. Only a verified manifest may
-- be used for branch selection, hierarchy changes or workfile operations.
local function selected_manifest(collection, id, open_entry)
	if not id or not state.project then return nil end
	local item = collection[id]
	if item == false then return nil, "Multiple index entries share ID " .. tostring(id) .. ". Check the project index." end
	if not item or item._manifest_text then return item end
	local manifest, err = open_entry(state.project.root, item)
	if not manifest then return nil, err end
	collection[id] = manifest
	return manifest
end

function FlowinatorDialog:current_item(recover)
	if state.browser_mode == "shots" then
		if not state.project or not state.selected_shot_id then return nil end
		local shot = self:base_shot()
		if not state.selected_work_branch_id then return nil end
		local branch = shot and Shots.branch(shot, state.selected_work_branch_id)
		if branch and branch.id == state.selected_work_branch_id then return Shots.branch_item(state.project.root, shot, branch, recover) end
		return nil
	end
	if not state.project or not state.selected_asset_id then return nil end
	local asset = self:base_asset()
	local variant = asset and Assets.variant(asset, state.selected_variant_id)
	if not state.selected_work_branch_id then return nil end
	local branch = variant and variant.id == state.selected_variant_id and Assets.branch(variant, state.selected_work_branch_id)
	if branch and branch.id == state.selected_work_branch_id then return Assets.branch_item(state.project.root, asset, variant, branch, recover) end
end

function FlowinatorDialog:base_asset()
	if not state.project or not state.selected_asset_id then return nil end
	local asset = state.assets_by_id[state.selected_asset_id]
	if asset and asset._manifest_text then return asset end
end

-- A save always reloads the manifest and history under the work item lock.
-- Reuse the displayed selection to avoid opening the history before that lock.
function FlowinatorDialog:item_for_write()
	local selection = self.preview_selection
	local asset = selection and selection.asset
	if asset and state.project and selection.root == state.project.root
		and asset._source_branch and asset._source_branch.id == state.selected_work_branch_id then
		if state.browser_mode == "shots" and asset._source_shot and asset._source_shot == self:base_shot() then return asset end
		if state.browser_mode == "assets" and asset._source_asset and asset._source_asset == self:base_asset()
			and asset._source_variant.id == state.selected_variant_id then return asset end
	end
	return self:current_item()
end

function FlowinatorDialog:base_shot()
	if not state.project or not state.selected_shot_id then return nil end
	local shot = state.shots_by_id[state.selected_shot_id]
	if shot and shot._manifest_text then return shot end
end

function FlowinatorDialog:selected_variant()
	local asset = self:base_asset()
	if not asset or not state.selected_variant_id then return nil end
	local variant = Assets.variant(asset, state.selected_variant_id)
	if variant and variant.id == state.selected_variant_id then return variant end
end

function FlowinatorDialog:selected_branch()
	if not state.selected_work_branch_id then return nil end
	for _, branch in ipairs(self.visible_branches or {}) do
		if branch.id == state.selected_work_branch_id then return branch end
	end
end

function FlowinatorDialog:current_item_folder(item)
	if state.browser_mode == "shots" then
		return Shots.shot_folder(state.project.root, item)
	end
	return Assets.asset_folder(state.project.root, item)
end

function FlowinatorDialog:current_empty_title()
	return state.browser_mode == "shots" and "No shot selected" or "No asset selected"
end

function FlowinatorDialog:current_select_message()
	return state.browser_mode == "shots" and "Select a shot first." or "Select an asset first."
end

-- compatibility name used by the existing workflow methods
function FlowinatorDialog:selected_asset()
	return self:current_item()
end

function FlowinatorDialog:new_project()
	local d = ProjectDialog:new("create")
	ProjectDialog.result = nil
	d:DoModal()
	local result = ProjectDialog.result
	if not result then return end
	local location = result.location
	if location == "" then location = select_folder("Select Project Location") or "" end
	if location == "" or result.name == "" then
		alert("Location and Project Name are required.")
		return
	end
	local project, create_error = Project.create(location, result.name, result.code, result.notes)
	if not project then alert(create_error or "Could not create the project."); return end
	self:activate_project(project.root, project)
end

function FlowinatorDialog:open_project()
	local d = ProjectDialog:new("open")
	ProjectDialog.result = nil
	d:DoModal()
	local result = ProjectDialog.result
	if not result then return end
	local root = result.root
	if root == "" then root = select_folder("Select Project Root") or "" end
	if root == "" then return end
	self:activate_project(root)
end

function FlowinatorDialog:add_user()
	if not self:require_project_admin() then return end
	local d = UserDialog:new("Add User")
	UserDialog.result = nil
	d:DoModal()
	local result = UserDialog.result
	UserDialog.result, UserDialog.dialog = nil, nil
	if not result then return end
	local ok, err = Users.add(state.project.root, result.username, result.password, Users.ROLE_ARTIST)
	alert(ok and "User added." or err)
	self:refresh_status()
end

function FlowinatorDialog:login()
	if not self:require_project() then return end
	local d = UserDialog:new("Login")
	UserDialog.result = nil
	d:DoModal()
	local result = UserDialog.result
	UserDialog.result, UserDialog.dialog = nil, nil
	if not result then return end
	local ok, err = Users.login(state.project.root, result.username, result.password)
	if ok then
		state.current_user = result.username
	end
	alert(ok and "Logged in." or err)
	self:refresh_status()
	self:refresh_selected_details()
end

function FlowinatorDialog:logout()
	if not self:require_project() then return end
	local ok, err = Users.clear_current(state.project.root)
	if not ok then alert(err or "Could not clear the local session."); return end
	state.current_user = nil
	self:refresh_status()
	self:refresh_selected_details()
	alert("Logged out.")
end

function FlowinatorDialog:project_settings()
	local admin, user_data = self:require_project_admin()
	if not admin then return end
	local d = ProjectSettingsDialog:new(user_data)
	d:DoModal()
	local result = ProjectSettingsDialog.result
	ProjectSettingsDialog.dialog, ProjectSettingsDialog.result = nil, nil
	if result and result.name and not result.name:find("%S") then
		alert("Project name is required. Project changes were not saved.")
	elseif result then
		local ok, updated = Project.update(state.project.root, result)
		if ok and updated then
			state.project = updated
			if result.name then Project.remember(updated.root, updated) end
			alert("Project settings saved.")
		else
			alert(updated or "Could not save project settings.")
		end
	end
	-- Account and role changes take effect independently of the settings form.
	self:refresh_status()
	self:refresh_selected_details()
end

function FlowinatorDialog:add_type()
	if not self:require_project_admin() then return end
	if state.browser_mode == "shots" then
		self:create_episode()
		return
	end
	local d = TypeDialog:new()
	TypeDialog.result = nil
	d:DoModal()
	local type_name = TypeDialog.result
	if not type_name or type_name == "" then return end
	local ok, err = Assets.add_type(state.project.root, type_name)
	if not ok then
		alert(err)
		return
	end
	state.selected_type = type_name
	self:reset_filter()
	state.asset_types = Assets.types(state.project.root, state.assets)
	self:refresh_types()
	self:refresh_assets()
end

function FlowinatorDialog:create_episode()
	if not state.project.use_episodes then
		local proceed = confirm_warning(
			"Episode mode is disabled.",
			"You can still add an Episode, but enabling Episode mode is recommended.",
			"Continue adding the Episode?",
			"Add"
		)
		if not proceed then return end
	end
	local d = TypeDialog:new("Add Episode", "Episode Name")
	TypeDialog.result = nil
	d:DoModal()
	local name = TypeDialog.result
	if not name or name == "" then return end
	local ok, err = Shots.add_episode(state.project.root, name)
	if not ok then alert(err) return end
	state.selected_episode = name
	self:reset_filter()
	state.selected_sequence = nil
	state.selected_shot_id = nil
	state.selected_work_branch_id = nil
	state.selected_work_type = nil
	self:reset_version_selection()
	self:reload_assets()
	self:refresh_types()
	self:refresh_assets()
end

function FlowinatorDialog:create_sequence()
	local user = self:current_user()
	if not user then return end
	if not state.selected_episode or state.selected_episode == "" then
		alert("Select an Episode first.")
		return
	end
	local d = SequenceDialog:new()
	SequenceDialog.result = nil
	d:DoModal()
	local result = SequenceDialog.result
	if not result then return end
	if not result.sequence or result.sequence == "" then
		alert("Sequence is required.")
		return
	end
	local episode = selected_episode_value()
	if not result.work_types or #result.work_types == 0 then
		alert("Select at least one Work Type.")
		return
	end
	local ok, created_or_err = Shots.add_sequence_with_shots(
		state.project.root,
		episode,
		result.sequence,
		result.shot_count,
		result.work_types,
		user
	)
	if not ok then alert(created_or_err) return end
	state.selected_episode = episode_label(episode)
	self:reset_filter()
	state.selected_sequence = result.sequence
	state.selected_shot_id = created_or_err[1] and created_or_err[1].id or nil
	state.selected_work_branch_id = nil
	state.selected_work_type = nil
	self:reset_version_selection()
	self:reload_assets()
	self:refresh_types()
	self:refresh_assets()
end

function FlowinatorDialog:delete_type()
	if not self:require_project_admin() then return end
	if state.browser_mode == "shots" then
		if not state.selected_episode or state.selected_episode == "" then
			alert("Select an Episode first.")
			return
		end
		if state.selected_episode == "Default" then
			alert("Default is the built-in non-episode group and cannot be deleted.")
			return
		end
		if not self:confirm_recycle("Episode " .. state.selected_episode) then return end
		local ok, removed = Shots.delete_episode(state.project.root, state.selected_episode, Recycle.begin(state.project.root))
		if not ok then
			alert(removed or "Could not move the Episode to Flowinator Recycle.")
			return
		end
		self:reset_selection()
		self:reload_assets()
		self:refresh()
		return
	end
	if not state.selected_type or state.selected_type == "" then
		alert("Select an asset type first.")
		return
	end
	local confirmed = confirm_warning(
		"Delete asset type: " .. state.selected_type .. "?",
		"All assets inside this type will be moved to Flowinator Recycle.",
		"You can permanently clear it later from Project Settings.",
		"Move"
	)
	if not confirmed then return end
	local ok, deleted_count = Assets.delete_type(state.project.root, state.selected_type, Recycle.begin(state.project.root))
	if not ok then
		alert(deleted_count or "Could not delete type.")
		return
	end
	state.selected_type = nil
	state.selected_asset_id = nil
	self:reset_version_selection()
	self:reload_assets()
	self:refresh()
	alert("Moved type assets to Flowinator Recycle: " .. tostring(deleted_count or 0))
end

function FlowinatorDialog:can_delete(owner)
	local user = self:current_user()
	if not user then return false end
	if not Users.can_delete_item(state.project.root, user, {owner = owner or ""}) then
		alert("Artists can only delete their own work.")
		return false
	end
	return true
end

function FlowinatorDialog:confirm_recycle(label)
	return confirm_warning(
		"Move " .. label .. " to Flowinator Recycle?",
		"The project files will be removed from the active pipeline.",
		"You can permanently clear the recycle folder later from Project Settings.",
		"Move"
	)
end

function FlowinatorDialog:delete_item()
	if not self:require_project() then return end
	local ok, err
	if state.browser_mode == "shots" then
		if not state.selected_sequence or not self:require_project_admin() then return end
		if not confirm_warning("Move the entire sequence to Flowinator Recycle?",
			state.selected_episode .. " / " .. state.selected_sequence,
			"This includes every shot, even those hidden by the filter.", "Move Sequence") then return end
		ok, err = Shots.delete_sequence(state.project.root, selected_episode_value(), state.selected_sequence)
	else
		local asset = self:base_asset()
		if not asset then alert("Select an asset first.") return end
		if not self:can_delete(asset.owner) or not self:confirm_recycle("Asset " .. asset.name) then return end
		ok, err = Assets.delete(state.project.root, asset.id)
	end
	if not ok then alert(err or "Could not move the item to Flowinator Recycle.") return end
	self:reset_filter()
	self:reload_assets()
	self:refresh()
end

function FlowinatorDialog:delete_variant()
	if not self:require_project() then return end
	local ok, err
	if state.browser_mode == "shots" then
		local shot = self:base_shot()
		if not shot then alert("Select a shot first.") return end
		if not self:can_delete(shot.owner) or not self:confirm_recycle("Shot " .. shot.name) then return end
		ok, err = Shots.delete(state.project.root, shot.id)
	else
		local asset, variant = self:base_asset(), self:selected_variant()
		if not asset or not variant then alert("Select a variant first.") return end
		if not self:can_delete(asset.owner) or not self:confirm_recycle("Variant " .. variant.name) then return end
		ok, err = Assets.delete_variant(state.project.root, asset.id, variant.id)
	end
	if not ok then alert(err or "Could not move the variant to Flowinator Recycle.") return end
	self:reload_assets()
	self:refresh()
end

function FlowinatorDialog:delete_work_type()
	if not self:require_project() then return end
	if not state.selected_work_type then alert("Select a Work Type first.") return end
	local item = state.browser_mode == "shots" and self:base_shot() or self:base_asset()
	if not item then alert(self:current_select_message()) return end
	if not self:can_delete(item.owner) or not self:confirm_recycle("Work Type " .. state.selected_work_type) then return end
	local session = Recycle.begin(state.project.root)
	local ok, err
	if state.browser_mode == "shots" then
		ok, err = Shots.delete_work_type(state.project.root, item.id, state.selected_work_type, session)
	else
		local variant = self:selected_variant()
		if not variant then alert("Select a variant first.") return end
		ok, err = Assets.delete_work_type(state.project.root, item.id, variant.id, state.selected_work_type, session)
	end
	if not ok then alert(err or "Could not move the Work Type to Flowinator Recycle.") return end
	state.selected_work_branch_id = nil
	state.selected_work_type = nil
	self:reset_version_selection()
	self:reload_assets()
	self:refresh()
end

function FlowinatorDialog:delete_work_item()
	if not self:require_project() then return end
	local item = state.browser_mode == "shots" and self:base_shot() or self:base_asset()
	local branch = self:selected_branch()
	if not item or not branch then alert("Select a Work Item first.") return end
	if not self:can_delete(item.owner) or not self:confirm_recycle("Work Item " .. (branch.work_item or "Default")) then return end
	local session = Recycle.begin(state.project.root)
	local ok, err
	if state.browser_mode == "shots" then
		ok, err = Shots.delete_work_item(state.project.root, item.id, branch.id, session)
	else
		local variant = self:selected_variant()
		if not variant then alert("Select a variant first.") return end
		ok, err = Assets.delete_work_item(state.project.root, item.id, variant.id, branch.id, session)
	end
	if not ok then alert(err or "Could not move the Work Item to Flowinator Recycle.") return end
	state.selected_work_branch_id = nil
	self:reset_version_selection()
	self:reload_assets()
	self:refresh()
end

function FlowinatorDialog:delete_work_version()
	local asset, read_error = self:current_item()
	if read_error then alert(read_error); return end
	local entry = asset and self:selected_workfile(asset)
	if not asset or not entry then alert("Select a Work Version first.") return end
	if not self:can_delete(entry.author) then return end
	if not self:confirm_recycle("Work Version V" .. string.format("%04d", entry.version or 0)) then return end
	local ok, err = Versions.delete_workfile(state.project.root, asset, entry.version, Recycle.begin(state.project.root))
	if not ok then alert(err or "Could not move the Work Version to Flowinator Recycle.") return end
	state.selected_work_version = nil
	self:refresh_versions(asset)
	if err then alert(err) end
end

local function ask_name(title)
	local d = TypeDialog:new(title or "Add", "Name")
	TypeDialog.result = nil
	d:DoModal()
	return TypeDialog.result
end

function FlowinatorDialog:add_variant()
	if not self:require_project() then return end
	if state.browser_mode == "shots" then
		self:create_shot()
		return
	end
	local asset = self:base_asset()
	if not asset then alert("Select an asset first.") return end
	local name = ask_name("Add Variant")
	if not name or name == "" then return end
	local ok, result = Assets.add_variant(state.project.root, asset, name)
	if not ok then alert(result) return end
	state.selected_variant_id = result.id
	state.selected_work_branch_id = nil
	self:replace_asset_in_state(asset)
	self:reset_version_selection()
	self:refresh_variants()
end

function FlowinatorDialog:add_work_type()
	if not self:require_project() then return end
	local name = ask_name("Add Work Type")
	if not name or name == "" then return end
	if state.browser_mode == "shots" then
		local shot = self:base_shot()
		if not shot then alert("Select a shot first.") return end
		local ok, result = Shots.add_work_type(state.project.root, shot, name)
		if not ok then alert(result) return end
		state.selected_work_branch_id = result.id
		self:replace_shot_in_state(shot)
	else
		local asset = self:base_asset()
		local variant = self:selected_variant()
		if not asset or not variant then alert("Select a variant first.") return end
		local ok, result = Assets.add_work_type(state.project.root, asset, variant, name)
		if not ok then alert(result) return end
		state.selected_work_branch_id = result.id
		self:replace_asset_in_state(asset)
	end
	state.selected_work_type = name
	self:reset_version_selection()
	self:refresh_workfiles()
end

function FlowinatorDialog:add_work_item()
	if not self:require_project() then return end
	if state.browser_mode == "shots" then
		local shot = self:base_shot()
		if not shot or not state.selected_work_type then alert("Select a Work Type first.") return end
		local prefix = table.concat({
			shot.safe_name or Paths.safe_name(shot.name),
			Paths.safe_name(state.selected_work_type)
		}, "_") .. "_"
		local d = WorkItemDialog:new(prefix)
		WorkItemDialog.result = nil
		d:DoModal()
		local name = WorkItemDialog.result
		if not name or name == "" then return end
		local ok, result = Shots.add_work_item(state.project.root, shot, state.selected_work_type, name)
		if not ok then alert(result) return end
		state.selected_work_branch_id = result.id
		self:reset_version_selection()
		self:replace_shot_in_state(shot)
		self:refresh_workfiles()
		return
	end
	local asset = self:base_asset()
	local variant = self:selected_variant()
	local work_type = state.selected_work_type
	if not asset or not variant or not work_type then alert("Select a Work Type first.") return end
	local prefix_parts = {asset.safe_name or Paths.safe_name(asset.name)}
	if variant.name and variant.name ~= "Default" then
		table.insert(prefix_parts, Paths.safe_name(variant.name))
	end
	table.insert(prefix_parts, Paths.safe_name(work_type))
	local prefix = table.concat(prefix_parts, "_") .. "_"
	local d = WorkItemDialog:new(prefix)
	WorkItemDialog.result = nil
	d:DoModal()
	local name = WorkItemDialog.result
	if not name or name == "" then return end
	local ok, result = Assets.add_work_item(state.project.root, asset, variant, work_type, name)
	if not ok then alert(result) return end
	state.selected_work_branch_id = result.id
	self:reset_version_selection()
	self:replace_asset_in_state(asset)
	self:refresh_workfiles()
end

function FlowinatorDialog:create_shot()
	local user = self:current_user()
	if not user then return end
	local d = ShotDialog:new()
	ShotDialog.result = nil
	d:DoModal()
	local result = ShotDialog.result
	if not result then return end
	if result.name == "" then
		alert("Shot Name is required.")
		return
	end
	if result.sequence == "" then
		alert("Sequence is required.")
		return
	end
	local shot, err = Shots.create(state.project.root, result.name, user, result.commit, result.work_types, result.episode, result.sequence)
	if not shot then alert(err or "Could not create the shot."); return end
	self:reload_assets()
	state.selected_shot_id = shot.id
	self:reset_filter()
	state.selected_episode = episode_label(result.episode)
	state.selected_sequence = result.sequence
	state.selected_work_branch_id = nil
	state.selected_work_type = nil
	self:reset_version_selection()
	self:refresh_assets()
end

function FlowinatorDialog:create_asset()
	if state.browser_mode == "shots" then
		self:create_sequence()
		return
	end
	local user = self:current_user()
	if not user then return end
	local d = AssetDialog:new()
	AssetDialog.result = nil
	d:DoModal()
	local result = AssetDialog.result
	if not result then return end
	if result.name == "" then
		alert("Asset Name is required.")
		return
	end
	local asset, err = Assets.create_cached(state.project.root, state.assets, result.name, result.asset_type, user, result.commit, result.work_types)
	if not asset then alert(err or "Could not create the asset."); return end
	self:replace_asset_in_state(asset)
	self:reset_filter()
	state.selected_type = result.asset_type
	state.selected_asset_id = asset.id
	local default_variant = asset.variants and asset.variants[1] or nil
	local default_branch = default_variant and default_variant.work_branches and default_variant.work_branches[1] or nil
	state.selected_variant_id = default_variant and default_variant.id or nil
	state.selected_work_branch_id = default_branch and default_branch.id or nil
	state.selected_work_type = default_branch and default_branch.work_type or nil
	state.selected_work_version = nil
	state.selected_publish_version = nil
	state.selected_version_kind = "work"
	self:refresh_types()
	self:refresh_assets()
end

function FlowinatorDialog:selected_workfile(asset)
	asset = asset or self:selected_asset()
	if not asset then return nil end
	return Versions.workfile(asset, state.selected_work_version)
end

function FlowinatorDialog:selected_publish(asset)
	asset = asset or self:selected_asset()
	if not asset then return nil end
	return Versions.publish_entry(asset, state.selected_publish_version)
end

function FlowinatorDialog:selected_version_entry(asset)
	if not asset then return nil, "work" end
	if state.selected_version_kind == "publish" then
		local publish = self:selected_publish(asset)
		if publish then return publish, "publish" end
	end
	return self:selected_workfile(asset), "work"
end

function FlowinatorDialog:select_type_from_list()
	if not self.typeList or type(self.typeList.SelItem) ~= "function" then return end
	local sel_idx = call_method(self.typeList, "SelItem") or -1
	local row = state.type_rows[sel_idx + 1]
	if row then
		if state.browser_mode == "shots" then
			if row.key == state.selected_episode then return end
			self:reset_filter()
			state.selected_episode = row.key
			state.selected_sequence = nil
			state.selected_shot_id = nil
			state.selected_work_branch_id = nil
			state.selected_work_type = nil
			self:reset_version_selection()
			self:refresh_assets()
		else
			if row.type == state.selected_type then return end
			self:reset_filter()
			state.selected_type = row.type
			state.selected_asset_id = nil
			state.selected_variant_id = nil
			state.selected_work_branch_id = nil
			state.selected_work_type = nil
			self:reset_version_selection()
			self:refresh_assets()
		end
	end
end

function FlowinatorDialog:select_asset_from_list()
	if not self.assetList or type(self.assetList.SelItem) ~= "function" then return end
	local index = call_method(self.assetList, "SelItem") or -1
	local row = state.asset_rows[index + 1]
	if row then
		if state.browser_mode == "shots" then
			if row.sequence == state.selected_sequence then return end
			self:reset_filter()
			state.selected_sequence = row.sequence
			state.selected_shot_id = nil
			state.selected_work_branch_id = nil
			state.selected_work_type = nil
			self:reset_version_selection()
		else
			if row.id == state.selected_asset_id then return end
			state.selected_asset_id = row.id
			state.selected_variant_id = nil
			state.selected_work_branch_id = nil
			state.selected_work_type = nil
			self:reset_version_selection()
		end
		self:refresh_variants()
	end
end

function FlowinatorDialog:select_variant_from_list()
	if not self.variantList or type(self.variantList.SelItem) ~= "function" then return end
	local index = call_method(self.variantList, "SelItem") or -1
	local row = state.variant_rows[index + 1]
	if not row then return end
	if row.info then return end
	if state.browser_mode == "shots" then
		if row.id == state.selected_shot_id then return end
		state.selected_shot_id = row.id
		state.selected_work_branch_id = nil
		state.selected_work_type = nil
		self:reset_version_selection()
	else
		if row.id == state.selected_variant_id then return end
		state.selected_variant_id = row.id
		state.selected_work_branch_id = nil
		state.selected_work_type = nil
		self:reset_version_selection()
	end
	self:refresh_workfiles()
end

function FlowinatorDialog:select_work_type_from_list()
	if not self.workTypeList or type(self.workTypeList.SelItem) ~= "function" then return end
	local index = call_method(self.workTypeList, "SelItem") or -1
	local row = state.work_type_rows[index + 1]
	if not row or row.work_type == state.selected_work_type then return end
	state.selected_work_type = row.work_type
	state.selected_work_branch_id = nil
	self:reset_version_selection()
	self:refresh_work_items()
end

function FlowinatorDialog:select_work_item_from_list()
	if not self.workItemList or type(self.workItemList.SelItem) ~= "function" then return end
	local index = call_method(self.workItemList, "SelItem") or -1
	local row = state.work_item_rows[index + 1]
	if not row or row.id == state.selected_work_branch_id then return end
	state.selected_work_branch_id = row.id
	self:reset_version_selection()
	self:refresh_versions()
end

function FlowinatorDialog:select_work_version_from_list()
	if not self.workVersionList or type(self.workVersionList.SelItem) ~= "function" then return end
	local index = call_method(self.workVersionList, "SelItem") or -1
	local row = state.work_version_rows[index + 1]
	if row then
		if row.version == state.selected_work_version and state.selected_version_kind == "work" then return end
		state.selected_work_version = row.version
		state.selected_version_kind = "work"
		self:refresh_selected_details()
	end
end

function FlowinatorDialog:select_publish_version_from_list()
	if not self.publishVersionList or type(self.publishVersionList.SelItem) ~= "function" then return end
	local index = call_method(self.publishVersionList, "SelItem") or -1
	local row = state.publish_version_rows[index + 1]
	if row then
		if row.version == state.selected_publish_version and state.selected_version_kind == "publish" then return end
		state.selected_publish_version = row.version
		state.selected_version_kind = "publish"
		self:refresh_selected_details()
	end
end

function FlowinatorDialog:set_preview()
	local selection = self.preview_selection
	if not selection or not selection.version then
		alert("Create or select a version before setting a preview.")
		return
	end
	local path, err = with_live_moho(self.moho, function(moho)
		return Versions.set_preview(selection.root, selection.asset, moho, selection.kind, selection.version)
	end)
	if not path then alert(err or "Could not render preview.") return end
	self.preview_resources = {}
	self:refresh_versions(selection.asset)
	if err then alert(err) end
	return true
end

function FlowinatorDialog:show_preview()
	local selection = self.preview_selection
	if not selection then return end
	local resource = preview_cache_path(selection, self.preview_resources)
	local d = PreviewDialog:new(resource)
	d:DoModal()
	PreviewDialog.dialog = nil
	text_cache[d.info] = nil
end

function FlowinatorDialog:import_publish()
	local asset = self:selected_asset()
	if not asset then alert("Select an asset first.") return end
	if Versions.latest_publish_version(asset) == 0 then
		alert("This asset has not been published.")
		return
	end
	local ok, err = with_live_moho(self.moho, function(moho)
		return Versions.import_publish(asset, state.selected_publish_version, moho, state.project.root)
	end)
	if not ok then
		alert(err or "Could not import the selected publish.")
	end
end

function FlowinatorDialog:import_live_publish()
	local asset, read_error = self:current_item()
	if read_error then alert(read_error); return end
	if not asset then alert("Select an asset first.") return end
	local live = Versions.live_publish_entry(asset)
	if not live or not live.path or live.path == "" then
		alert("This asset has no Live Publish.")
		return
	end
	local ok, err = with_live_moho(self.moho, function(moho)
		return Versions.import_live_publish(asset, moho, state.project.root)
	end)
	if not ok then
		alert(err or "Could not import Live Publish.")
	end
end

function FlowinatorDialog:reference_live_publish()
	local asset, read_error = self:current_item()
	if read_error then alert(read_error); return end
	if not asset then alert("Select an asset first.") return end
	local live = Versions.live_publish_entry(asset)
	if not live or not live.path or live.path == "" then
		alert("This asset has no Live Publish.")
		return
	end
	local ok, err = with_live_moho(self.moho, function(moho)
		return Versions.reference_live_publish(asset, moho, state.project.root)
	end)
	if not ok then
		alert(err or "Could not reference Live Publish.")
	end
end

function FlowinatorDialog:replace_character()
	local rig, read_error = self:current_item()
	if read_error then alert(read_error); return end
	if not rig or rig.type ~= "Character" or rig.work_type ~= "Rig" then
		alert("Select the replacement under Assets > Character > Rig first.")
		return
	end
	local root = state.project.root
	local live = Versions.live_publish_entry(rig)
	if not live or not live.path or live.path == "" or not Paths.exists(Paths.resolve(root, live.path)) then
		alert("The selected rig has no available Live Publish.")
		return
	end
	local rows, selected = with_live_moho(self.moho, CharacterReplacement.candidates)
	if not rows or #rows == 0 then
		alert(type(selected) == "string" and selected or "Select a character's Bone Layer in the open scene.")
		return
	end
	local source = ask_character_to_replace(rows, selected, rig)
	if not source then return end
	local ok, message, details = with_live_moho(self.moho, function(moho)
		return CharacterReplacement.replace(moho, source.id, function()
			return Versions.reference_live_publish(rig, moho, root)
		end, source.relative)
	end)
	if not ok and not message then message = "Could not replace the character." end
	if message then
		local lines = {}
		for line in message:gmatch("[^\n]+") do lines[#lines + 1] = line end
		if #lines > 3 then lines[3] = table.concat(lines, " ", 3) end
		if details and #details > 0 then
			local answer = LM.GUI.Alert(LM.GUI.ALERT_WARNING, lines[1], lines[2] or "", lines[3] or "", "OK", "Details", nil)
			if answer == 1 then show_details("Replace Details", details) end
		else
			alert(lines[1], lines[2], lines[3])
		end
	end
end

function FlowinatorDialog:load_version()
	local asset, read_error = self:current_item()
	if read_error then alert(read_error); return end
	if not asset then alert("Select an asset first.") return end
	local ok, err = Versions.load_workfile(asset, state.selected_work_version, state.project.root)
	if not ok then
		alert(err or "Could not load the selected version.")
	end
end

function FlowinatorDialog:recover_workfiles()
	if not self:current_user() then return end
	local asset, err = self:current_item(true)
	if not asset then alert(err or "Select a work item first."); return end
	local warning = asset._history_text == false
		and "History file missing. Check sync first. Only work versions can be rebuilt."
		or "Existing entries and scene files will be kept."
	if not confirm_warning("Add unlisted work versions from this folder?", self:current_item_folder(asset), warning, "Recover") then return end
	local count, message = Versions.recover_workfiles(state.project.root, asset)
	if not count then alert(message); return end
	state.selected_version_kind = "work"
	state.selected_work_version = asset.latest_version
	self:refresh_versions(asset)
	alert("Recovered work versions: " .. count, message)
end

function FlowinatorDialog:create_workfile()
	local user = self:current_user()
	local asset, read_error = self:current_item()
	if read_error then alert(read_error); return end
	if not user or not asset then alert("Select an asset first.") return end
	local commit = ask_commit("Create Workfile")
	if commit == nil then return end
	if #(asset.workfiles or {}) > 0 then
		local previous_branch_id = state.selected_work_branch_id
		self:add_work_item()
		if state.selected_work_branch_id == previous_branch_id then
			return
		end
		asset = self:selected_asset()
		if not asset then return end
	end
	local path, err = with_live_moho(self.moho, function(moho)
		return Versions.create_workfile(state.project.root, asset, moho, user, commit)
	end)
	if not path then alert(err) return end
	state.selected_version_kind = "work"
	state.selected_work_version = asset.latest_version
	self:refresh_versions(asset)
	if err then alert(err) end
end

function FlowinatorDialog:save_version()
	local user = self:current_user()
	local asset, read_error = self:item_for_write()
	if read_error then alert(read_error); return end
	if not user or not asset then alert("Select an asset first.") return end
	local commit = ask_commit("Save New Version")
	if commit == nil then return end
	local path, err = with_live_moho(self.moho, function(moho)
		return Versions.save_new(state.project.root, asset, moho, user, commit)
	end)
	if not path then alert(err) return end
	state.selected_version_kind = "work"
	state.selected_work_version = asset.latest_version
	self:refresh_versions(asset)
	if err then alert(err) end
end

function FlowinatorDialog:publish_version()
	local user = self:current_user()
	local asset, read_error = self:item_for_write()
	if read_error then alert(read_error); return end
	if not user or not asset then alert("Select an asset first.") return end
	local result, err = with_live_moho(self.moho, function(moho)
		return Versions.publish_new_work(state.project.root, asset, moho, user)
	end)
	if not result then
		self:refresh_versions()
		alert(err)
		return
	end
	state.selected_version_kind = "work"
	state.selected_work_version = result.work_version
	state.selected_publish_version = result.publish_version
	self:refresh_versions(asset)
	if err then alert(err) end
end

function FlowinatorDialog:open_folder()
	local asset = self.displayed_item
	if not asset then alert("Select an asset first.") return end
	local ok, err = Paths.open_folder(self:current_item_folder(asset))
	if not ok then alert(err) end
end

function FlowinatorDialog:refresh_status()
	local project = state.project
	local user, role, err
	if project then user, role, err = Users.current(project.root) end
	state.current_user, state.current_role = user, role
	if err then alert(err) end
	local title = project and project.name or "No project selected"
	if project and project.code and project.code ~= "" then title = title .. " [" .. project.code .. "]" end
	short_text(self.projectStatus, title, 50)
	show_folder(self.projectFolder, project and project.root, 50)
	local notes = project and project.notes or ""
	if notes == "" then notes = project and "No project notes" or "Choose New Project or Select Project." end
	short_text(self.projectNotes, notes, 50)
	short_text(self.userStatus, user or "Not logged in", 22)
	set_text(self.roleStatus, user and Users.role_label(role) or "")
	call_method(self.infoButton, "SetTooltip", project and project.root or "Project path and notes")
	call_method(self.infoButton, "Enable", project ~= nil)
	call_method(self.settingsButton, "Enable", project ~= nil)
	call_method(self.refreshButton, "Enable", project ~= nil)
	call_method(self.loginButton, "Enable", project ~= nil)
	call_method(self.logoutButton, "Enable", user ~= nil)
end

-- Append-only changes (especially new work versions) should only touch
-- the tail of the native list. Never reuse selection across different IDs.
local rendered_lists = setmetatable({}, {__mode = "k"})
local function render_rows(list, rows, field, selected)
	local cached = rendered_lists[list]
	local count = list:CountItems()
	local old = cached and cached.field == field and cached.rows or {}
	local prefix, index = 0, nil
	for i, row in ipairs(rows) do
		if selected ~= nil and row[field] == selected then index = i - 1 end
		if i == prefix + 1 and i <= count and old[i] and old[i][field] == row[field] and old[i].label == row.label then
			prefix = i
		end
	end
	-- Rebuilding clears a native selection when its row disappears.
	if not index then prefix = 0 end
	local previous = state.refreshing_lists
	state.refreshing_lists = true
	for i = count - 1, prefix, -1 do list:RemoveItem(i, false) end
	for i = prefix + 1, #rows do list:AddItem(rows[i].label or rows[i][field], false) end
	if index then call_method(list, "SetSelItem", index, false) end
	call_method(list, "Redraw")
	state.refreshing_lists = previous
	rendered_lists[list] = {field = field, rows = rows}
	return index ~= nil
end

function FlowinatorDialog:refresh_types()
	local rows = {}
	local shots = state.browser_mode == "shots"
	if state.project and shots then
		local seen = {Default = true}
		rows[1] = {key = "Default"}
		for _, seq in ipairs(state.shot_sequences or {}) do
			local key = episode_label(seq.episode)
			if not seen[key] then
				seen[key] = true
				rows[#rows + 1] = {key = key}
			end
		end
	elseif state.project then
		for _, name in ipairs(state.asset_types or {}) do rows[#rows + 1] = {type = name} end
	end
	state.type_rows = rows
	if not render_rows(self.typeList, rows, shots and "key" or "type", shots and state.selected_episode or state.selected_type) then
		self:reset_selection()
		state.selected_type = nil
	end
end

local function search_key(name)
	return name:gsub("İ", "i"):gsub("ı", "i"):gsub("Ç", "ç"):gsub("Ğ", "ğ")
		:gsub("Ö", "ö"):gsub("Ş", "ş"):gsub("Ü", "ü"):lower()
end

local function filtered_rows(items, asset_type)
	local rows, total = {}, 0
	local query = search_key(state.filter or "")
	for _, item in ipairs(items) do
		if not asset_type or item.type == asset_type then
			total = total + 1
			local name = item.name or ""
			if query == "" or search_key(name):find(query, 1, true) then
				rows[#rows + 1] = {id = item.id, label = name}
			end
		end
	end
	return rows, total
end

function FlowinatorDialog:refresh_filter(count, total, available)
	local shots = state.browser_mode == "shots"
	local hint = shots and "Select a sequence" or "Select a type"
	local noun = shots and "shots" or "assets"
	local result = count == total and tostring(total) or (count .. " of " .. total)
	set_text(self.matchCount, available and (result .. " " .. noun) or hint)
	call_method(self.filterText, "Enable", available)
	call_method(self.filterButton, "Enable", available)
	call_method(self.clearFilterButton, "Enable", available)
end

function FlowinatorDialog:refresh_assets(filter_only)
	self.manifest_error = nil
	local rows = {}
	if state.browser_mode == "shots" then
		local seen = {}
		for _, seq in ipairs(state.shot_sequences or {}) do
			local name = seq.sequence
			if name and name ~= "" and episode_label(seq.episode) == state.selected_episode and not seen[name] then
				seen[name] = true
				rows[#rows + 1] = {sequence = name}
			end
		end
		state.asset_rows = rows
		if not render_rows(self.assetList, rows, "sequence", state.selected_sequence) then
			state.selected_sequence = nil
			state.selected_shot_id = nil
		end
	else
		local total = 0
		if state.selected_type then rows, total = filtered_rows(state.assets, state.selected_type) end
		state.asset_rows = rows
		self:refresh_filter(#rows, total, state.selected_type ~= nil)
		if not render_rows(self.assetList, rows, "id", state.selected_asset_id) then
			state.selected_asset_id = nil
			state.selected_variant_id = nil
		elseif filter_only then
			return
		end
	end
	self:refresh_variants()
end

function FlowinatorDialog:refresh_variants(filter_only)
	local rows = {}
	if state.browser_mode == "shots" then
		local sequences = (state.shots_by_sequence or {})[state.selected_episode] or {}
		local total
		rows, total = filtered_rows(sequences[state.selected_sequence] or {})
		self:refresh_filter(#rows, total, state.selected_sequence ~= nil)
	else
		local asset, err = selected_manifest(state.assets_by_id, state.selected_asset_id, Assets.open_entry)
		self.manifest_error = err
		if err then alert(err) end
		for _, variant in ipairs(asset and asset.variants or {}) do
			rows[#rows + 1] = {id = variant.id, label = variant.name or "Default"}
		end
	end
	state.variant_rows = rows
	local shots = state.browser_mode == "shots"
	if not render_rows(self.variantList, rows, "id", shots and state.selected_shot_id or state.selected_variant_id) then
		if shots then state.selected_shot_id = nil else state.selected_variant_id = nil end
		state.selected_work_branch_id = nil
		state.selected_work_type = nil
		self:reset_version_selection()
	elseif filter_only then
		return
	end
	self:refresh_workfiles()
end

function FlowinatorDialog:refresh_workfiles()
	local parent
	if state.browser_mode == "shots" then
		parent, self.manifest_error = selected_manifest(state.shots_by_id, state.selected_shot_id, Shots.open_entry)
		if self.manifest_error then alert(self.manifest_error) end
	else
		parent = self:selected_variant()
	end
	local rows, seen = {}, {}
	self.visible_branches = parent and parent.work_branches or {}
	for _, branch in ipairs(self.visible_branches) do
		local name = branch.work_type
		if name and not seen[name] then
			seen[name] = true
			rows[#rows + 1] = {work_type = name}
		end
	end
	state.work_type_rows = rows
	if not render_rows(self.workTypeList, rows, "work_type", state.selected_work_type) then
		state.selected_work_type = nil
		state.selected_work_branch_id = nil
	end
	self:refresh_work_items()
end

function FlowinatorDialog:refresh_work_items()
	local rows = {}
	for _, branch in ipairs(self.visible_branches or {}) do
		if branch.work_type == state.selected_work_type then
			rows[#rows + 1] = {id = branch.id, label = work_item_label(branch)}
		end
	end
	state.work_item_rows = rows
	if not render_rows(self.workItemList, rows, "id", state.selected_work_branch_id) then
		state.selected_work_branch_id = nil
		self:reset_version_selection()
	end
	self:refresh_versions()
end

local function version_rows(list, entries, selected, prefix, live)
	local rows, found = {}, false
	for i, entry in ipairs(entries) do
		rows[i] = {version = entry.version, label = version_row(entry, prefix, live)}
		if entry.version == selected then found = true end
	end
	if not found then selected = entries[#entries] and entries[#entries].version end
	render_rows(list, rows, "version", selected)
	return rows, selected
end

function FlowinatorDialog:refresh_versions(asset)
	local after_write = asset ~= nil
	local read_error
	if not asset then asset, read_error = self:current_item() end
	local workfiles = asset and asset.workfiles or {}
	local publishes = asset and asset.publishes or {}
	local live = asset and asset.live_publish
	state.work_version_rows, state.selected_work_version =
		version_rows(self.workVersionList, workfiles, state.selected_work_version, "V")
	state.publish_version_rows, state.selected_publish_version =
		version_rows(self.publishVersionList, publishes, state.selected_publish_version, "P", live)
	if not state.selected_publish_version then state.selected_version_kind = "work" end
	set_text(self.workHeading, "WORK VERSIONS  (" .. #workfiles .. ")")
	set_text(self.publishHeading, "PUBLISH VERSIONS  (" .. #publishes .. ")" .. (live and ("     Live " .. publish_label(live.version)) or ""))
	-- Version clicks only redraw details. File actions still resolve fresh metadata.
	self.displayed_item = asset
	self.display_error = read_error or self.manifest_error
	local live_path = live and live.path and live.path ~= "" and Paths.resolve(state.project.root, live.path)
	-- A work save does not change the Live file. Refresh and file actions
	-- still check the shared drive, as does publishing a different version.
	if not after_write or not self.live_available or self.live_path ~= live_path or self.live_version ~= (live and live.version) then
		self.live_available = live_path and Paths.exists(live_path)
	end
	self.live_path, self.live_version = live_path, live and live.version
	self:refresh_selected_details()
end

function FlowinatorDialog:refresh_actions(asset, entry, read_error)
	local work = asset and Versions.workfile(asset, state.selected_work_version)
	local has_live = self.live_available
	local is_rig = asset and asset.type == "Character" and asset.work_type == "Rig"
	local user = state.current_user
	local admin = state.current_role == Users.ROLE_ADMIN
	local shots = state.browser_mode == "shots"
	local base = self:base_asset()
	local variant = shots and self:base_shot() or self:selected_variant()
	local function enable(control, condition)
		call_method(control, "Enable", not not condition)
	end
	enable(self.addTypeButton, state.project)
	enable(self.deleteTypeButton, admin and ((shots and state.selected_episode and state.selected_episode ~= "Default") or state.selected_type))
	enable(self.createItemButton, user and ((shots and state.selected_episode) or (not shots and state.asset_types and #state.asset_types > 0)))
	enable(self.deleteItemButton, shots and admin and state.selected_sequence or (not shots and user and base))
	enable(self.addVariantButton, shots and user and state.selected_sequence or (not shots and base))
	enable(self.deleteVariantButton, user and variant)
	enable(self.addWorkTypeButton, variant)
	enable(self.deleteWorkTypeButton, user and state.selected_work_type)
	enable(self.addWorkItemButton, state.selected_work_type)
	enable(self.deleteWorkItemButton, user and state.selected_work_branch_id)
	enable(self.loadButton, work)
	enable(self.recoverButton, user and state.selected_work_branch_id)
	enable(self.deleteVersionButton, work and user and (work.author == user or admin))
	enable(self.previewButton, entry)
	enable(self.versionDetailsButton, entry)
	enable(self.folderButton, asset)
	enable(self.importLiveButton, has_live)
	enable(self.referenceLiveButton, has_live)
	enable(self.replaceButton, has_live and is_rig)
	enable(self.createWorkButton, asset and user)
	enable(self.saveVersionButton, work and user)
	enable(self.publishButton, asset and user)
	local message = read_error
	if not message then
		if not state.project then message = "Create or select a project."
		elseif not asset then message = "Select a work item."
		elseif not user then message = "Log in to save or publish."
		elseif not work then message = "No work versions yet. Create a workfile."
		elseif asset.live_publish and not has_live then message = "Live file unavailable. Check the shared drive."
		elseif is_rig and not has_live then message = "No Live Publish for this rig."
		else message = "Saving as " .. user end
	end
	short_text(self.actionStatus, message, 44)
end

function FlowinatorDialog:show_item_info()
	local shots = state.browser_mode == "shots"
	local parent = shots and self:base_shot() or self:base_asset()
	if not parent then return end
	local fields = {{shots and "Shot" or "Asset", parent.name}}
	if shots then
		fields[#fields + 1] = {"Episode", episode_label(parent.episode)}
		fields[#fields + 1] = {"Sequence", parent.sequence}
	else
		local variant = self:selected_variant()
		fields[#fields + 1] = {"Asset type", parent.type}
		fields[#fields + 1] = {"Variant", variant and variant.name}
	end
	fields[#fields + 1] = {"Owner", parent.owner}
	fields[#fields + 1] = {"Created", parent.created}
	local sections = {{shots and "SHOT NOTES" or "ASSET NOTES", parent.description}}
	local item = self.displayed_item
	if state.selected_work_type then fields[#fields + 1] = {"Work type", state.selected_work_type} end
	if item then
		fields[#fields + 1] = {"Work item", work_item_label(item)}
		fields[#fields + 1] = {"Versions", string.format("%d work   /   %d published", #item.workfiles, #item.publishes)}
		sections[#sections + 1] = {"WORK FOLDER", self:current_item_folder(item)}
	end
	show_info(shots and "Shot Info" or "Asset Info", fields, sections)
end

function FlowinatorDialog:refresh_selected_details()
	local asset = self.displayed_item
	local entry, kind = self:selected_version_entry(asset)
	self.preview_selection, self.item_title = nil, nil
	self:refresh_actions(asset, entry, self.display_error)
	local parent = self:base_shot() or self:base_asset()
	call_method(self.itemInfoButton, "Enable", parent ~= nil)
	short_text(self.assetName, parent and parent.name or self:current_empty_title(), 23)

	local context = {}
	local variant = self:selected_variant()
	if variant and variant.name ~= "Default" then context[#context + 1] = variant.name end
	if state.selected_work_type then context[#context + 1] = state.selected_work_type end
	if asset then context[#context + 1] = work_item_label(asset) end
	local work = table.concat(context, " / ")
	short_text(self.workContext, work ~= "" and work or "-", 32)
	local owner = parent and parent.owner or ""
	if parent and parent.created and parent.created ~= "" then
		owner = owner .. "   /   " .. parent.created:sub(1, 10)
	end
	short_text(self.assetMeta, owner ~= "" and owner or "-", 32)
	set_text(self.noteHeading, entry and "Commit" or "Notes")
	local notes = entry and entry.comment or (not entry and parent and parent.description)
	short_text(self.publishCommitInfo, notes and notes ~= "" and notes or "-", 32)
	if not asset then
		short_text(self.versionInfo, "-", 32)
		return
	end
	self.item_title = asset.name .. " / " .. work
	local path, revision = selected_preview_source(asset, entry)
	self.preview_selection = {
		root = state.project.root, asset = asset, kind = kind, version = entry and entry.version,
		path = path, revision = revision
	}
	local selected = "-"
	if entry then
		selected = kind == "publish" and publish_label(entry.version) or work_label(entry.version)
	end
	local latest = kind == "publish" and publish_label(Versions.latest_publish_version(asset)) or work_label(asset.latest_version)
	local preview = path ~= "" and "Preview" or "No preview"
	short_text(self.versionInfo, entry and (selected .. "   Latest " .. latest .. "   " .. preview) or "No versions yet", 34)
end

function FlowinatorDialog:refresh()
	self:refresh_status()
	self:refresh_mode_buttons()
	self:refresh_types()
	self:refresh_assets()
end

function UI.show(moho, version)
	if not LM or not LM.GUI then
		print("Flowinator requires Moho's LM.GUI runtime.")
		return
	end
	if UI.dialog then
		alert("Flowinator is already open.")
		return
	end
	local dialog = FlowinatorDialog:new(moho, version or "1.0.0")
	UI.dialog = dialog
	dialog:DoModeless()
end

return UI
