local Paths = require("paths")
local Assets = require("assets")
local Shots = require("shots")
local Recycle = require("recycle")

local Versions = {}
local AUTO_PREVIEW_ON_SAVE = false

local function is_default(value)
	return not value or value == "" or value == "Default" or value == "Default Variant" or value == "Default Work Item"
end

local function branch_name_parts(item)
	local parts = {item.safe_name or Paths.safe_name(item.name)}
	if item.variant and not is_default(item.variant) then
		table.insert(parts, Paths.safe_name(item.variant))
	end
	if item.work_type and item.work_type ~= "" then
		table.insert(parts, Paths.safe_name(item.work_type))
	end
	if item.work_item and not is_default(item.work_item) then
		table.insert(parts, Paths.safe_name(item.work_item))
	end
	return table.concat(parts, "_")
end

local function version_name(asset, version)
	if asset and asset.kind == "shot" and asset.work_type then
		return string.format("%s_V%04d.moho", branch_name_parts(asset), version)
	end
	if asset and asset.work_type and asset.work_item then
		return string.format("%s_V%04d.moho", branch_name_parts(asset), version)
	end
	return string.format("%s_Work_V%03d.moho", asset.safe_name or Paths.safe_name(asset.name), version)
end

local function publish_name(asset, version)
	if asset and asset.kind == "shot" and asset.work_type then
		return string.format("%s_P%03d.moho", branch_name_parts(asset), version)
	end
	if asset and asset.work_type and asset.work_item then
		return string.format("%s_P%03d.moho", branch_name_parts(asset), version)
	end
	return string.format("%s_Publish_V%03d.moho", asset.safe_name or Paths.safe_name(asset.name), version)
end

local function live_publish_name(asset)
	if asset and (asset.work_type or asset.kind == "shot") then
		return string.format("%s_Live.moho", branch_name_parts(asset))
	end
	return string.format("%s_Live.moho", asset.safe_name or Paths.safe_name(asset.name))
end

local function item_folder(root, item)
	if item and item.kind == "shot" then
		return Shots.shot_folder(root, item)
	end
	return Assets.asset_folder(root, item)
end

local function publish_folder(root, item)
	if item and item.kind == "shot" then
		if item.work_type then
			if item.episode and item.episode ~= "" then
				return Paths.join(root, "05_Publish", "Shots", Paths.safe_name(item.episode), Paths.safe_name(item.sequence or "Sequence"), item.safe_name or Paths.safe_name(item.name), Paths.safe_name(item.work_type), Paths.safe_name(item.work_item or "Default"))
			end
			return Paths.join(root, "05_Publish", "Shots", Paths.safe_name(item.sequence or "Sequence"), item.safe_name or Paths.safe_name(item.name), Paths.safe_name(item.work_type), Paths.safe_name(item.work_item or "Default"))
		end
		return Paths.join(root, "05_Publish", "Shots", item.safe_name or Paths.safe_name(item.name))
	end
	if item and item.variant and item.work_type and item.work_item then
		return Paths.join(root, "05_Publish", Assets.type_dir(item.type), item.safe_name or Paths.safe_name(item.name), Paths.safe_name(item.variant), Paths.safe_name(item.work_type), Paths.safe_name(item.work_item))
	end
	return Paths.join(root, "05_Publish", Assets.type_dir(item.type), item.safe_name or Paths.safe_name(item.name))
end

local function update_item(root, item)
	if item and item.kind == "shot" then
		return Shots.update(root, item)
	end
	return Assets.update(root, item)
end

local function preview_name(asset, kind, version)
	if asset and asset.kind == "shot" and asset.work_type then
		return string.format("%s_%s_V%03d_preview.png", branch_name_parts(asset), kind, version)
	end
	if asset and asset.work_type and asset.work_item then
		return string.format("%s_%s_V%03d_preview.png", branch_name_parts(asset), kind, version)
	end
	return string.format("%s_%s_V%03d_preview.png", asset.safe_name or Paths.safe_name(asset.name), kind, version)
end

local function resize_preview(src, dst)
	if package.config:sub(1, 1) == "\\" then
		local script = table.concat({
			"Add-Type -AssemblyName System.Drawing",
			"$src=" .. Paths.ps_string(src),
			"$dst=" .. Paths.ps_string(dst),
			"$img=[System.Drawing.Image]::FromFile($src)",
			"$maxW=160",
			"$maxH=90",
			"$scale=[Math]::Min($maxW/$img.Width,$maxH/$img.Height)",
			"if($scale -gt 1){$scale=1}",
			"$w=[Math]::Max(1,[int]($img.Width*$scale))",
			"$h=[Math]::Max(1,[int]($img.Height*$scale))",
			"$bmp=New-Object System.Drawing.Bitmap($w,$h)",
			"$g=[System.Drawing.Graphics]::FromImage($bmp)",
			"$g.InterpolationMode=[System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic",
			"$g.DrawImage($img,0,0,$w,$h)",
			"$img.Dispose()",
			"$g.Dispose()",
			"$bmp.Save($dst,[System.Drawing.Imaging.ImageFormat]::Png)",
			"$bmp.Dispose()"
		}, "; ")
		os.execute(Paths.powershell(script) .. " >nul 2>nul")
	elseif package.config:sub(1, 1) == "/" then
		-- sips is included with macOS and preserves the PNG output format.
		os.execute("sips -Z 160 " .. Paths.shell_quote(src) .. " --out " .. Paths.shell_quote(dst) .. " >/dev/null 2>/dev/null")
	else
		return false
	end
	return Paths.exists(dst) and Paths.file_size(dst) > 0
end

local function save_current_document_as(moho, path)
	if not moho or not moho.FileSaveAs then return nil, "Open the document you want to save." end
	if Paths.exists(path) then return nil, "Version already exists: " .. path end
	local ok, result = pcall(function() return moho:FileSaveAs(path) end)
	if ok and result ~= false and Paths.file_size(path) > 0 then return true end
	return nil, "Moho could not save the open document to " .. path .. (not ok and (": " .. tostring(result)) or "")
end

local function meta_path(root, path)
	return Paths.relative(root, path)
end

local function disk_path(root, path)
	return Paths.resolve(root, path)
end

local function render_preview(root, asset, moho, kind, version)
	if not moho or not moho.FileRender then
		return nil
	end
	local folder = Paths.join(root, "00_Pipeline", "Metadata", "Previews", Paths.relative(root, item_folder(root, asset)))
	Paths.mkdir(folder)
	local name = preview_name(asset, kind or "work", version or 0)
	local path = Paths.temp_sibling(Paths.join(folder, (name:gsub("%.png$", "")))) .. ".png"
	local full = Paths.temp_sibling(path) .. ".png"
	local thumbnail = Paths.temp_sibling(path) .. ".png"
	local ok = pcall(function() moho:FileRender((full:gsub("\\", "/"))) end)
	local installed
	if ok and Paths.file_size(full) > 0 then
		local image = resize_preview(full, thumbnail) and thumbnail or full
		installed = Paths.install_file(image, path)
	end
	os.remove(full)
	os.remove(thumbnail)
	if installed then
		asset.preview_path = meta_path(root, path)
		return path
	end
	return nil
end

local function render_preview_for_save(root, asset, moho, kind, version)
	if not AUTO_PREVIEW_ON_SAVE then
		return nil
	end
	return render_preview(root, asset, moho, kind, version)
end

local function next_work_version(asset)
	local highest = asset.version_counter or asset.latest_version or 0
	for _, entry in ipairs(asset.workfiles or {}) do
		highest = math.max(highest, entry.version or 0)
	end
	return highest + 1
end

local function with_branch_write(root, asset, operation, recover)
	if not asset then return nil, "Select a work item first." end
	local lock_path = Paths.join(item_folder(root, asset), ".flowinator-write")
	Paths.mkdir(item_folder(root, asset))
	if not Paths.lock_directory(lock_path) then
		return nil, "Could not lock the work item. Another write may be active: " .. lock_path
	end
	local ok, result, err = pcall(function()
		local current, read_error
		if asset._source_shot then
			current, read_error = Shots.reload_branch(root, asset, recover)
		elseif asset._source_asset then
			current, read_error = Assets.reload_branch(root, asset, recover)
		else
			current = asset
		end
		if not current then return nil, read_error or "The work item no longer exists." end
		local value, message = operation(current)
		if value then
			-- Preserve the dialog's hierarchy references. The locked reload has
			-- separate manifest objects, which are only used for this write.
			for key, field in pairs(current) do
				if key ~= "_source_branch" and key ~= "_source_shot" and key ~= "_source_asset"
					and key ~= "_source_variant" then asset[key] = field end
			end
			asset.live_publish = current.live_publish
		end
		return value, message
	end)
	local unlocked = Paths.unlock_directory(lock_path)
	if not ok then return nil, tostring(result) end
	if not unlocked then
		local lock_error = "Could not release the work item lock: " .. lock_path
		err = err and (err .. "\n" .. lock_error) or lock_error
	end
	return result, err
end

local function save_work(root, asset, moho, user, comment, requested_path, requested_version)
	local version = requested_version or next_work_version(asset)
	local folder = item_folder(root, asset)
	local path = requested_path or Paths.join(folder, version_name(asset, version))
	while not requested_path and Paths.exists(path) do
		version = version + 1
		path = Paths.join(folder, version_name(asset, version))
	end
	if requested_version and Versions.workfile(asset, requested_version) then return nil, "This version is already recorded." end
	local ok, err
	if moho or not requested_path then
		ok, err = save_current_document_as(moho, path)
	else
		ok, err = Paths.file_size(path) > 0, "Workfile was not found: " .. path
	end
	if not ok then return nil, err end
	local preview_path = render_preview_for_save(root, asset, moho, "work", version)
	asset.latest_version = version
	asset.version_counter = version
	asset.workfiles = asset.workfiles or {}
	table.insert(asset.workfiles, {
		version = version, path = meta_path(root, path), author = user or "",
		created = os.date("%Y-%m-%d %H:%M:%S"), comment = comment or "",
		preview_path = preview_path and meta_path(root, preview_path) or ""
	})
	ok, err = update_item(root, asset)
	if not ok then return nil, "Workfile saved at " .. path .. "\nCould not record the version. " .. (err or "")
		.. "\nRefresh and use Recover Workfiles on this work item." end
	return path
end

function Versions.recover_workfiles(root, asset)
	return with_branch_write(root, asset, function(current)
		local folder = item_folder(root, current)
		local names, err = Paths.workfile_names(folder)
		if not names then return nil, err end
		local known, paths = {}, {}
		for _, entry in ipairs(current.workfiles) do
			known[entry.version] = true
			paths[Paths.normalize(disk_path(root, entry.path)):lower()] = true
		end
		local count = 0
		for _, name in ipairs(names) do
			local digits = name:match("_V(%d+)%.moho$")
			local version = digits and #digits <= 9 and tonumber(digits)
			if version and version > 0 and not known[version] and name == version_name(current, version) then
				local path = Paths.join(folder, name)
				if not paths[path:lower()] and Paths.file_size(path) > 0 then
					table.insert(current.workfiles, {
						version = version, path = meta_path(root, path), author = "", created = "",
						comment = "Recovered from disk", preview_path = ""
					})
					known[version] = true
					count = count + 1
				end
			end
		end
		if count == 0 then return nil, "No unlisted workfiles matching this work item were found." end
		table.sort(current.workfiles, function(a, b) return a.version < b.version end)
		current.latest_version = current.workfiles[#current.workfiles].version
		current.version_counter = math.max(current.version_counter, current.latest_version)
		local ok, write_error = update_item(root, current)
		if not ok then return nil, write_error end
		return count
	end, asset and asset._history_text == false)
end

function Versions.save_path(root, asset, user, comment, path, version, moho)
	return with_branch_write(root, asset, function(current)
		return save_work(root, current, moho, user, comment, path, version)
	end)
end

function Versions.create_workfile(root, asset, moho, user, comment)
	return with_branch_write(root, asset, function(current)
		if #(current.workfiles or {}) > 0 then return nil, "This work item already has a workfile. Use Save New Version." end
		return save_work(root, current, moho, user, comment)
	end)
end

function Versions.save_new(root, asset, moho, user, comment)
	return with_branch_write(root, asset, function(current)
		if #(current.workfiles or {}) == 0 then return nil, "Create the first workfile before saving a new version." end
		return save_work(root, current, moho, user, comment)
	end)
end

local function publish_work(root, asset, source, user, comment, moho)
	local publishes = asset.publishes or {}
	local version = 1
	for _, entry in ipairs(publishes) do version = math.max(version, (entry.version or 0) + 1) end
	local folder = publish_folder(root, asset)
	Paths.mkdir(folder)
	local path = Paths.join(folder, publish_name(asset, version))
	while Paths.exists(path) do
		version = version + 1
		path = Paths.join(folder, publish_name(asset, version))
	end
	local live_path = Paths.join(folder, live_publish_name(asset))
	local ok, err
	if moho then
		ok, err = save_current_document_as(moho, path)
	else
		ok, err = Paths.copy_file(source, path, true)
	end
	if not ok then return nil, "Could not create the Publish Version. " .. (err or "") end
	local now = os.date("%Y-%m-%d %H:%M:%S")
	local old_live = asset.live_publish
	asset.publishes = publishes
	table.insert(publishes, {
		version = version, path = meta_path(root, path), author = user or "",
		created = now, comment = comment or "", preview_path = ""
	})
	ok, err = update_item(root, asset)
	if not ok then return nil, "Publish file saved at " .. path .. "\nCould not record the Publish Version. " .. (err or "") end

	local backup
	if Paths.exists(live_path) then
		backup = Paths.temp_sibling(live_path)
		ok, err = Paths.copy_file(live_path, backup, true)
		if not ok then return nil, "Publish recorded at " .. path .. "\nCould not preserve the previous Live Publish. " .. (err or "") end
	end
	ok, err = Paths.copy_file(path, live_path)
	if not ok then
		local recovery = ""
		if backup then
			if Paths.exists(live_path) then
				os.remove(backup)
			elseif not Paths.install_file(backup, live_path, true) then
				recovery = "\nPrevious Live Publish backup: " .. backup
			end
		end
		return nil, "Publish recorded at " .. path .. "\nCould not update Live Publish. " .. (err or "") .. recovery
	end
	asset.live_publish = {version = version, path = meta_path(root, live_path), updated = now, author = user or "", comment = comment or ""}
	ok, err = update_item(root, asset)
	if not ok then
		asset.live_publish = old_live
		local restored = backup and Paths.install_file(backup, live_path) or (not backup and os.remove(live_path))
		local recovery = not restored and ("\nCould not restore Live Publish. Recovery path: " .. (backup or live_path)) or ""
		return nil, "Publish recorded at " .. path .. "\nCould not record the Live Publish. " .. (err or "") .. recovery
	end
	if backup then os.remove(backup) end
	return path, version
end

function Versions.publish_new_work(root, asset, moho, user)
	return with_branch_write(root, asset, function(current)
		local work_path, err = save_work(root, current, moho, user, "Published Version")
		if not work_path then return nil, err end
		local work_version = current.latest_version
		local path, version = publish_work(root, current, work_path, user, string.format("Published from V%04d", work_version))
		if not path then return nil, "Workfile saved at " .. work_path .. "\n" .. version end
		return {work_path = work_path, work_version = work_version, publish_path = path, publish_version = version}
	end)
end

function Versions.publish(root, asset, moho, user, comment)
	return with_branch_write(root, asset, function(current)
		local latest = Versions.latest(current)
		if not latest then return nil, "Create a workfile before publishing." end
		local path, version_or_error = publish_work(root, current, disk_path(root, latest.path), user, comment, moho)
		if not path then return nil, version_or_error end
		return path
	end)
end

function Versions.latest(asset)
	if not asset or not asset.workfiles or #asset.workfiles == 0 then
		return nil
	end
	return asset.workfiles[#asset.workfiles]
end

function Versions.workfile(asset, version)
	if not asset or not asset.workfiles then
		return nil
	end
	if not version then
		return Versions.latest(asset)
	end
	for _, workfile in ipairs(asset.workfiles) do
		if workfile.version == version then
			return workfile
		end
	end
	return nil
end

function Versions.publish_entry(asset, version)
	if not asset or not asset.publishes then
		return nil
	end
	if not version then
		return asset.publishes[#asset.publishes]
	end
	for _, publish in ipairs(asset.publishes) do
		if publish.version == version then
			return publish
		end
	end
	return nil
end

function Versions.latest_publish_version(asset)
	if not asset or not asset.publishes or #asset.publishes == 0 then
		return 0
	end
	return asset.publishes[#asset.publishes].version or #asset.publishes
end

function Versions.set_preview(root, asset, moho, kind, version)
	return with_branch_write(root, asset, function(current)
		local entry = kind == "publish" and Versions.publish_entry(current, version)
			or (kind ~= "publish" and Versions.workfile(current, version))
		if not entry then return nil, "Select a version before setting a preview." end
		local path = render_preview(root, current, moho, kind, entry.version)
		if not path then return nil, "Moho could not render a preview for the selected version." end
		entry.preview_path = meta_path(root, path)
		entry.preview_revision = Paths.relative(root, path)
		local ok, err = update_item(root, current)
		if not ok then return nil, "Preview saved at " .. path .. "\nCould not record it. " .. (err or "") end
		return path
	end)
end

function Versions.delete_workfile(root, asset, version, session)
	return with_branch_write(root, asset, function(current)
		for index, entry in ipairs(current.workfiles or {}) do
			if entry.version == version then
				local source = disk_path(root, entry.path)
				local moved, destination = Recycle.move(root, source, session)
				if not moved then return nil, "Could not move workfile to Flowinator Recycle: " .. source end
				table.remove(current.workfiles, index)
				local latest = Versions.latest(current)
				current.latest_version = latest and latest.version or 0
				current.version_counter = math.max(current.version_counter or 0, version or 0)
				local ok, err = update_item(root, current)
				if not ok then
					local restored = Paths.move(destination, source)
					return nil, "Could not update the work version list. " .. (err or "")
						.. "\nWorkfile location: " .. (restored and source or destination)
				end
				if entry.preview_path and entry.preview_path ~= "" then
					local preview = disk_path(root, entry.preview_path)
					if Paths.exists(preview) and not Recycle.move(root, preview, session) then
						return true, "Workfile moved. Could not move its preview: " .. preview
					end
				end
				return true
			end
		end
		return nil, "Work version was not found."
	end)
end

function Versions.live_publish_entry(asset)
	return asset and asset.live_publish or nil
end

function Versions.import_live_publish(asset, moho, root)
	local live = Versions.live_publish_entry(asset)
	if not live or not live.path or live.path == "" then
		return false, "This asset has no Live Publish."
	end
	if moho and moho.FileImport then
		local path = root and disk_path(root, live.path) or live.path
		local ok, err = pcall(function() moho:FileImport(path, 0) end)
		return ok, err
	end
	return false, "Could not import Live Publish."
end

function Versions.reference_live_publish(asset, moho, root)
	local live = Versions.live_publish_entry(asset)
	if not live or not live.path or live.path == "" then
		return false, "This asset has no Live Publish."
	end
	if moho and moho.FileImport then
		local path = root and disk_path(root, live.path) or live.path
		local ok, err = pcall(function() moho:FileImport(path, 1) end)
		return ok, err
	end
	return false, "Could not reference Live Publish."
end

function Versions.import_publish(asset, version, moho, root)
	local publish = Versions.publish_entry(asset, version)
	if not publish then
		return false, "This asset has not been published."
	end
	if publish.path and moho and moho.FileImport then
		local path = root and disk_path(root, publish.path) or publish.path
		local ok, err = pcall(function() moho:FileImport(path, 0) end)
		return ok, err
	end
	return false, "Could not import the selected publish."
end

function Versions.load_workfile(asset, version, root)
	local workfile = Versions.workfile(asset, version)
	if workfile and workfile.path then
		local path = root and disk_path(root, workfile.path) or workfile.path
		if package.config:sub(1, 1) == "\\" then
			os.execute('start "" "' .. path .. '"')
		else
			os.execute('open "' .. path .. '" >/dev/null 2>/dev/null || xdg-open "' .. path .. '" >/dev/null 2>/dev/null')
		end
		return true
	end
	return false
end

function Versions.load_publish(asset, version, root)
	local publish = Versions.publish_entry(asset, version)
	if publish and publish.path then
		local path = root and disk_path(root, publish.path) or publish.path
		if package.config:sub(1, 1) == "\\" then
			os.execute('start "" "' .. path .. '"')
		else
			os.execute('open "' .. path .. '" >/dev/null 2>/dev/null || xdg-open "' .. path .. '" >/dev/null 2>/dev/null')
		end
		return true
	end
	return false
end

function Versions.open_latest(asset)
	return Versions.load_workfile(asset, nil)
end

return Versions
