local Paths = require("paths")
local Metadata = require("metadata")
local Recycle = require("recycle")

local Assets = {}

local type_dirs = {
	Character = "Characters",
	Prop = "Props",
	Environment = "Environments"
}

local default_types = {"Character", "Prop", "Environment"}
local default_work_types = {"Draw", "Rig"}

local function assets_path(root)
	return Paths.join(root, "00_Pipeline", "Metadata", "assets.json")
end

local function asset_types_path(root)
	return Paths.join(root, "00_Pipeline", "Metadata", "asset_types.json")
end

function Assets.type_dir(asset_type)
	return type_dirs[asset_type] or Paths.safe_name(asset_type or "Assets")
end

function Assets.asset_folder(root, asset)
	if asset.variant and asset.work_type and asset.work_item then
		return Paths.join(
			root,
			"01_Assets",
			Assets.type_dir(asset.type),
			asset.safe_name or Paths.safe_name(asset.name),
			Paths.safe_name(asset.variant),
			Paths.safe_name(asset.work_type),
			Paths.safe_name(asset.work_item)
		)
	end
	return Paths.join(root, "01_Assets", Assets.type_dir(asset.type), asset.safe_name or Paths.safe_name(asset.name))
end

local function asset_base_folder(root, asset)
	return Paths.join(root, "01_Assets", Assets.type_dir(asset.type), asset.safe_name or Paths.safe_name(asset.name))
end

local function variant_folder(root, asset, variant)
	return Paths.join(asset_base_folder(root, asset), Paths.safe_name(variant.name or "Default"))
end

local function new_branch(work_type, work_item)
	return {
		id = Metadata.new_id(),
		work_type = work_type or "Draw",
		work_item = work_item or "Default",
		latest_version = 0,
		version_counter = 0,
		workfiles = {},
		publishes = {},
		preview_path = ""
	}
end

local function ensure_hierarchy(asset)
	asset.variants = asset.variants or {}
	if #asset.variants == 0 and not asset._manifest_text then
		local old_workfiles = asset.workfiles or {}
		local old_publishes = asset.publishes or {}
		local latest = asset.latest_version or 0
		table.insert(asset.variants, {
			id = Metadata.new_id(),
			name = "Default",
			work_branches = {
				{
					id = Metadata.new_id(),
					work_type = "Draw",
					work_item = "Default",
					latest_version = latest,
					version_counter = latest,
					workfiles = old_workfiles,
					publishes = old_publishes,
					preview_path = asset.preview_path or ""
				}
			}
		})
	end
	return asset
end

function Assets.ensure_hierarchy(asset)
	return ensure_hierarchy(asset)
end

function Assets.default_work_types()
	return default_work_types
end

function Assets.load_custom_types(root)
	return Metadata.read(asset_types_path(root), {types = {}})
end

function Assets.save_custom_types(root, data)
	return Metadata.write(asset_types_path(root), data)
end

function Assets.add_type(root, type_name)
	if not type_name or type_name == "" then
		return false, "Type Name is required."
	end
	local data, err, _, text = Assets.load_custom_types(root)
	if err then return false, err end
	data.types = data.types or {}
	data.deleted_defaults = data.deleted_defaults or {}
	local restored_default = false
	local kept_deleted = {}
	for _, deleted in ipairs(data.deleted_defaults) do
		if deleted == type_name then
			restored_default = true
		else
			table.insert(kept_deleted, deleted)
		end
	end
	data.deleted_defaults = kept_deleted
	for _, existing in ipairs(data.types) do
		if existing == type_name then
			return false, "Type already exists."
		end
	end
	if not restored_default then
		table.insert(data.types, type_name)
	end
	return Metadata.write_snapshot(asset_types_path(root), data, text or false)
end

function Assets.types(root, assets, custom)
	custom = custom or Assets.load_custom_types(root)
	local deleted_defaults = {}
	for _, type_name in ipairs(custom.deleted_defaults or {}) do
		deleted_defaults[type_name] = true
	end
	local seen = {}
	local out = {}
	for _, type_name in ipairs(default_types) do
		if not deleted_defaults[type_name] then
			seen[type_name] = true
			table.insert(out, type_name)
		end
	end
	for _, type_name in ipairs(custom.types or {}) do
		if type_name and type_name ~= "" and not seen[type_name] then
			seen[type_name] = true
			table.insert(out, type_name)
		end
	end
	for _, asset in ipairs(assets or Assets.list(root)) do
		if asset.type and asset.type ~= "" and not seen[asset.type] then
			seen[asset.type] = true
			table.insert(out, asset.type)
		end
	end
	return out
end

function Assets.find(root, id)
	for _, asset in ipairs(Assets.list(root)) do
		if asset.id == id then
			return asset
		end
	end
	return nil
end

local function build_asset(name, asset_type, owner, description, work_types)
	local safe = Paths.safe_name(name)
	work_types = work_types or default_work_types
	local branches = {}
	for _, work_type in ipairs(work_types) do
		if work_type and work_type ~= "" then
			table.insert(branches, new_branch(work_type, "Default"))
		end
	end
	if #branches == 0 then
		table.insert(branches, new_branch("Draw", "Default"))
	end
	local asset = {
		id = Metadata.new_id(),
		name = name,
		safe_name = safe,
		type = asset_type,
		owner = owner or "",
		created = os.date("%Y-%m-%d %H:%M:%S"),
		description = description or "",
		preview_path = "",
		latest_version = 0,
		workfiles = {},
		publishes = {},
		variants = {
			{
				id = Metadata.new_id(),
				name = "Default",
				work_branches = branches
			}
		}
	}
	return asset
end

-- Per-item metadata storage. The old assets.json remains readable only as a
-- one-time migration source; normal work never rewrites a project-wide list.
local function metadata_root(root)
	return Paths.join(root, "00_Pipeline", "Metadata", "Assets")
end

local function asset_metadata_folder(root, asset)
	return Paths.join(metadata_root(root), Assets.type_dir(asset.type), asset.safe_name or Paths.safe_name(asset.name))
end

local function manifest_path(root, asset)
	return Paths.join(asset_metadata_folder(root, asset), "asset.json")
end

local function branch_metadata_path(root, asset, variant, branch)
	return Paths.join(asset_metadata_folder(root, asset), Paths.safe_name(variant.name or "Default"), Paths.safe_name(branch.work_type), Paths.safe_name(branch.work_item or "Default") .. ".json")
end

local function stored_asset(root, id)
	local data = Assets.load(root)
	for index, asset in ipairs(data.assets or {}) do
		if asset.id == id then return data, asset, index end
	end
	return data, nil, nil
end

function Assets.delete_variant(root, id, variant_id, session)
	local data, asset = stored_asset(root, id)
	if not asset then return false, "Asset was not found." end
	ensure_hierarchy(asset)
	for index, variant in ipairs(asset.variants or {}) do
		if variant.id == variant_id then
			table.remove(asset.variants, index)
			local metadata = Paths.join(asset_metadata_folder(root, asset), Paths.safe_name(variant.name))
			return Recycle.with_metadata(root, variant_folder(root, asset, variant), metadata, session,
				function() return Assets.update(root, asset) end)
		end
	end
	return false, "Variant was not found."
end

function Assets.delete_work_type(root, id, variant_id, work_type, session)
	local data, asset = stored_asset(root, id)
	if not asset then return false, "Asset was not found." end
	ensure_hierarchy(asset)
	for _, variant in ipairs(asset.variants or {}) do
		if variant.id == variant_id then
			local kept, removed = {}, false
			for _, branch in ipairs(variant.work_branches or {}) do
				if branch.work_type == work_type then removed = true else table.insert(kept, branch) end
			end
			if not removed then return false, "Work Type was not found." end
			variant.work_branches = kept
			local folder = Paths.join(variant_folder(root, asset, variant), Paths.safe_name(work_type))
			local metadata = Paths.join(asset_metadata_folder(root, asset), Paths.safe_name(variant.name), Paths.safe_name(work_type))
			return Recycle.with_metadata(root, folder, metadata, session, function() return Assets.update(root, asset) end)
		end
	end
	return false, "Variant was not found."
end

function Assets.delete_work_item(root, id, variant_id, branch_id, session)
	local data, asset = stored_asset(root, id)
	if not asset then return false, "Asset was not found." end
	ensure_hierarchy(asset)
	for _, variant in ipairs(asset.variants or {}) do
		if variant.id == variant_id then
			for index, branch in ipairs(variant.work_branches or {}) do
				if branch.id == branch_id then
					local folder = Paths.join(variant_folder(root, asset, variant), Paths.safe_name(branch.work_type), Paths.safe_name(branch.work_item or "Default"))
					table.remove(variant.work_branches, index)
					return Recycle.with_metadata(root, folder, branch_metadata_path(root, asset, variant, branch), session,
						function() return Assets.update(root, asset) end)
				end
			end
		end
	end
	return false, "Work Item was not found."
end

function Assets.variant(asset, variant_id)
	ensure_hierarchy(asset)
	if variant_id then
		for _, variant in ipairs(asset.variants or {}) do
			if variant.id == variant_id then return variant end
		end
	end
	return asset.variants and asset.variants[1] or nil
end

function Assets.branch(variant, branch_id)
	if not variant then return nil end
	if branch_id then
		for _, branch in ipairs(variant.work_branches or {}) do
			if branch.id == branch_id then return branch end
		end
	end
	return variant.work_branches and variant.work_branches[1] or nil
end

function Assets.sync_branch_item(item)
	local branch = item and item._source_branch
	local asset = item and item._source_asset
	if not branch then return item end
	branch.latest_version = item.latest_version or 0
	branch.version_counter = item.version_counter or branch.version_counter or branch.latest_version or 0
	branch.workfiles = item.workfiles or {}
	branch.publishes = item.publishes or {}
	branch.live_publish = item.live_publish
	branch.preview_path = item.preview_path or ""
	if asset then
		asset.preview_path = item.preview_path or asset.preview_path or ""
		asset.latest_version = item.latest_version or asset.latest_version or 0
		asset.version_counter = item.version_counter or asset.version_counter or asset.latest_version or 0
		asset.workfiles = item.workfiles or asset.workfiles or {}
		asset.publishes = item.publishes or asset.publishes or {}
		asset.live_publish = item.live_publish or asset.live_publish
	end
	return asset
end

local function append_item(root, asset, list, item)
	table.insert(list, item)
	local ok, err = Assets.update(root, asset)
	if not ok then table.remove(list); return false, err end
	return true, item
end

function Assets.add_variant(root, asset, name)
	if not asset or not name or name == "" then return false, "Variant Name is required." end
	ensure_hierarchy(asset)
	for _, variant in ipairs(asset.variants or {}) do
		if variant.name == name then return false, "Variant already exists." end
	end
	-- New variants inherit the Default variant's complete empty work structure.
	local source_variant = nil
	for _, candidate in ipairs(asset.variants or {}) do
		if candidate.name == "Default" then
			source_variant = candidate
			break
		end
	end
	source_variant = source_variant or asset.variants[1]
	local branches = {}
	for _, branch in ipairs((source_variant and source_variant.work_branches) or {}) do
		table.insert(branches, new_branch(branch.work_type, branch.work_item or "Default"))
	end
	if #branches == 0 then
		for _, work_type in ipairs(default_work_types) do
			table.insert(branches, new_branch(work_type, "Default"))
		end
	end
	local variant = {
		id = Metadata.new_id(),
		name = name,
		work_branches = branches
	}
	return append_item(root, asset, asset.variants, variant)
end

function Assets.add_work_type(root, asset, variant, work_type)
	if not asset or not variant or not work_type or work_type == "" then return false, "Work Type is required." end
	variant.work_branches = variant.work_branches or {}
	for _, branch in ipairs(variant.work_branches) do
		if branch.work_type == work_type and branch.work_item == "Default" then
			return false, "Work Type already exists."
		end
	end
	local branch = new_branch(work_type, "Default")
	return append_item(root, asset, variant.work_branches, branch)
end

function Assets.add_work_item(root, asset, variant, work_type, work_item)
	if not asset or not variant or not work_type or not work_item or work_item == "" then return false, "Work Item is required." end
	variant.work_branches = variant.work_branches or {}
	for _, branch in ipairs(variant.work_branches) do
		if branch.work_type == work_type and branch.work_item == work_item then
			return false, "Work Item already exists."
		end
	end
	local branch = new_branch(work_type, work_item)
	return append_item(root, asset, variant.work_branches, branch)
end

local function type_index_path(root, asset_type)
	return Paths.join(metadata_root(root), Assets.type_dir(asset_type), "index.json")
end

local function migration_path(root)
	return Paths.join(metadata_root(root), ".migration.json")
end

local function branch_record(branch)
	return {
		id = branch.id,
		work_type = branch.work_type,
		work_item = branch.work_item or "Default",
		latest_version = branch.latest_version or 0,
		version_counter = branch.version_counter or 0,
		workfiles = branch.workfiles or {},
		publishes = branch.publishes or {},
		live_publish = branch.live_publish,
		preview_path = branch.preview_path or ""
	}
end

local function manifest_record(asset)
	local variants = {}
	for _, variant in ipairs(asset.variants or {}) do
		local branches = {}
		for _, branch in ipairs(variant.work_branches or {}) do
			table.insert(branches, {id = branch.id, work_type = branch.work_type, work_item = branch.work_item or "Default"})
		end
		table.insert(variants, {id = variant.id, name = variant.name, work_branches = branches})
	end
	return {
		id = asset.id, name = asset.name, safe_name = asset.safe_name, type = asset.type,
		owner = asset.owner or "", created = asset.created, description = asset.description or "",
		variants = variants
	}
end

local function index_entry(asset)
	return {id = asset.id, name = asset.name, safe_name = asset.safe_name, type = asset.type, owner = asset.owner or "", created = asset.created, description = asset.description or ""}
end

local function save_index_entry(root, asset)
	local path = type_index_path(root, asset.type)
	local data, err, _, text = Metadata.read(path, {assets = {}})
	if err then return false, err end
	data.assets = data.assets or {}
	local replaced = false
	for i, entry in ipairs(data.assets) do
		if entry.id == asset.id then data.assets[i] = index_entry(asset); replaced = true; break end
	end
	if not replaced then table.insert(data.assets, index_entry(asset)) end
	return Metadata.write_snapshot(path, data, text or false)
end

local function remove_index_entry(root, asset)
	local path = type_index_path(root, asset.type)
	local data, err, _, text = Metadata.read(path, {assets = {}})
	if err then return false, err end
	local kept = {}
	for _, entry in ipairs(data.assets or {}) do
		if entry.id ~= asset.id then table.insert(kept, entry) end
	end
	data.assets = kept
	return Metadata.write_snapshot(path, data, text or false)
end

local function persist_asset(root, asset, migrating)
	ensure_hierarchy(asset)
	local path = manifest_path(root, asset)
	local ok, err
	local existing
	if migrating then
		existing, err = Metadata.read(path)
		if err then return false, err end
		if existing and existing.id ~= asset.id then return false, "Manifest path belongs to a different record: " .. path end
	end
	local seen = {}
	for _, variant in ipairs(asset.variants or {}) do
		for _, branch in ipairs(variant.work_branches or {}) do
			local history = branch_metadata_path(root, asset, variant, branch)
			local key = history:lower()
			if seen[key] then return false, "Duplicate work item path: " .. history end
			seen[key] = true
			if migrating or branch.workfiles or branch.publishes then
				ok, err = Metadata.ensure_branch(history, branch_record(branch))
				if not ok then return false, err end
			end
		end
	end
	local editing = asset._manifest_text ~= nil
	if not existing then
		ok, err = Metadata.write_manifest(path, manifest_record(asset), asset)
		if not ok then return false, err end
	end
	if editing and not migrating then return true end
	return save_index_entry(root, asset)
end

local function read_asset(root, entry)
	local path = Paths.join(metadata_root(root), Assets.type_dir(entry.type), entry.safe_name or Paths.safe_name(entry.name), "asset.json")
	local asset, err, _, text = Metadata.read(path)
	if not asset then return nil, err or "Missing asset manifest: " .. path end
	if not asset.id or asset.id ~= entry.id or type(asset.variants) ~= "table" then
		return nil, "Invalid or mismatched asset manifest: " .. path
	end
	asset._manifest_text = text
	asset.safe_name = asset.safe_name or Paths.safe_name(asset.name)
	asset.type = asset.type or entry.type
	ensure_hierarchy(asset)
	return asset
end

local function ensure_migrated(root)
	return Metadata.migrate(migration_path(root), assets_path(root), function(legacy)
		local custom, err = Assets.load_custom_types(root)
		if err then return false, err end
		custom.types = custom.types or {}
		local known = {}
		for _, name in ipairs(default_types) do known[name] = true end
		for _, name in ipairs(custom.types) do known[name] = true end
		for _, asset in ipairs(legacy.assets or {}) do
			if asset.type and not known[asset.type] then
				table.insert(custom.types, asset.type)
				known[asset.type] = true
			end
			local ok, save_error = persist_asset(root, asset, true)
			if not ok then return false, save_error end
		end
		return Assets.save_custom_types(root, custom)
	end)
end

local function read_collection(root, browsing)
	local ok, err = ensure_migrated(root)
	local data = {assets = {}}
	if not ok then return data, err end
	local seen = {}
	local candidates = {"Character", "Prop", "Environment"}
	local custom, custom_error = Assets.load_custom_types(root)
	if custom_error then return data, custom_error end
	for _, name in ipairs(custom.types or {}) do table.insert(candidates, name) end
	for _, asset_type in ipairs(candidates) do
		if not seen[asset_type] then
			seen[asset_type] = true
			local index, index_error = Metadata.read(type_index_path(root, asset_type), {assets = {}})
			err = err or index_error
			for _, entry in ipairs(index.assets or {}) do
				entry.type = entry.type or asset_type
				local asset, manifest_error
				if browsing and entry.id and entry.name then
					entry._manifest_text = nil
					asset = entry
				else
					asset, manifest_error = read_asset(root, entry)
				end
				if asset then
					table.insert(data.assets, asset)
				else
					err = err or manifest_error
				end
			end
		end
	end
	return data, err, custom
end

function Assets.load(root)
	local data, err = read_collection(root, false)
	return data, err
end

function Assets.browse(root)
	local data, err, custom = read_collection(root, true)
	return data.assets, err, Assets.types(root, data.assets, custom or {})
end

Assets.open_entry = read_asset

function Assets.save(root, data)
	for _, asset in ipairs((data and data.assets) or {}) do
		local ok, err = persist_asset(root, asset)
		if not ok then return false, err end
	end
	return true
end

function Assets.list(root)
	local data, err = Assets.load(root)
	return data.assets, err
end

function Assets.create(root, name, asset_type, owner, description, work_types)
	local asset = build_asset(name, asset_type, owner, description, work_types)
	local migrated, err = ensure_migrated(root)
	if not migrated then return nil, err end
	local ok
	ok, err = persist_asset(root, asset)
	if not ok then return nil, err end
	return asset
end

function Assets.create_cached(root, assets, name, asset_type, owner, description, work_types)
	local asset, err = Assets.create(root, name, asset_type, owner, description, work_types)
	if not asset then return nil, err end
	if assets then table.insert(assets, asset) end
	return asset
end

function Assets.branch_item(root, asset, variant, branch, recover)
	if not branch then branch, variant, asset, root = variant, asset, root, nil end
	if not asset or not variant or not branch then return nil end
	local stored, err, history
	if root then
		stored, err, history = Metadata.read_branch(branch_metadata_path(root, asset, variant, branch), branch, recover)
		if err then return nil, err end
	end
	stored = stored or branch
	return {
		id = asset.id, kind = "asset", name = asset.name, safe_name = asset.safe_name, type = asset.type,
		owner = asset.owner, created = asset.created, description = asset.description, variant = variant.name,
		work_type = branch.work_type, work_item = branch.work_item, latest_version = stored.latest_version or 0,
		version_counter = stored.version_counter or stored.latest_version or 0, workfiles = stored.workfiles or {},
		publishes = stored.publishes or {}, live_publish = stored.live_publish, preview_path = stored.preview_path or "",
		_source_asset = asset, _source_variant = variant, _source_branch = branch, _history_text = history
	}
end

function Assets.reload_branch(root, item, recover)
	local asset, err = read_asset(root, item._source_asset)
	if not asset then return nil, err end
	for _, variant in ipairs(asset.variants or {}) do
		if variant.id == item._source_variant.id then
			for _, branch in ipairs(variant.work_branches or {}) do
				if branch.id == item._source_branch.id then return Assets.branch_item(root, asset, variant, branch, recover) end
			end
		end
	end
	return nil, "The selected asset work item was removed."
end

function Assets.update(root, updated)
	if updated and updated._source_branch then
		local branch = branch_record(updated)
		branch.id = updated._source_branch.id
		local path = branch_metadata_path(root, updated._source_asset, updated._source_variant, branch)
		return Metadata.write_branch(path, branch, updated)
	end
	if updated then return persist_asset(root, updated) end
	return false, "No asset metadata to save."
end

function Assets.delete(root, id, session)
	local asset = Assets.find(root, id)
	if not asset then return false, "Asset was not found." end
	return Recycle.with_metadata(root, asset_base_folder(root, asset), asset_metadata_folder(root, asset), session,
		function() return remove_index_entry(root, asset) end)
end

function Assets.delete_type(root, type_name, session)
	if not type_name or type_name == "" then return false, "Select an asset type first." end
	local folders = {}
	local index, err, missing = Metadata.read(type_index_path(root, type_name), {assets = {}})
	if err then return false, err end
	local custom, custom_error, _, text = Assets.load_custom_types(root)
	if custom_error then return false, custom_error end
	-- Validate the whole type before moving the first work folder.
	for _, entry in ipairs(index.assets or {}) do
		entry.type = entry.type or type_name
		if entry.type ~= type_name then return false, "Conflicting asset type in index: " .. type_name end
		local asset, read_error = read_asset(root, entry)
		if not asset then return false, read_error end
		if asset.type ~= type_name then return false, "Conflicting asset type: " .. asset.name end
		folders[#folders + 1] = asset_base_folder(root, asset)
	end
	local kept = {}
	for _, name in ipairs(custom.types or {}) do if name ~= type_name then table.insert(kept, name) end end
	custom.types = kept
	custom.deleted_defaults = custom.deleted_defaults or {}
	if type_dirs[type_name] then
		local exists = false
		for _, name in ipairs(custom.deleted_defaults) do if name == type_name then exists = true end end
		if not exists then table.insert(custom.deleted_defaults, type_name) end
	end
	local metadata = Paths.join(metadata_root(root), Assets.type_dir(type_name))
	local saved, save_error = Recycle.with_metadata(root, folders, metadata, session, function()
		return Metadata.write_snapshot(asset_types_path(root), custom, text or false)
	end, not missing)
	if not saved then return false, save_error end
	return true, #folders
end

return Assets
