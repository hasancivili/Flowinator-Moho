local Paths = require("paths")
local Metadata = require("metadata")
local Recycle = require("recycle")

local Shots = {}
local default_work_types = {"Layout", "Animation", "FX"}

local function shots_path(root)
	return Paths.join(root, "00_Pipeline", "Metadata", "shots.json")
end

function Shots.shot_folder(root, shot)
	if shot and shot.work_type then
		if shot.episode and shot.episode ~= "" then
			return Paths.join(root, "02_Scenes", Paths.safe_name(shot.episode), Paths.safe_name(shot.sequence or "Sequence"), shot.safe_name or Paths.safe_name(shot.name), Paths.safe_name(shot.work_type), Paths.safe_name(shot.work_item or "Default"))
		end
		return Paths.join(root, "02_Scenes", Paths.safe_name(shot.sequence or "Sequence"), shot.safe_name or Paths.safe_name(shot.name), Paths.safe_name(shot.work_type), Paths.safe_name(shot.work_item or "Default"))
	end
	return Paths.join(root, "02_Scenes", shot.safe_name or Paths.safe_name(shot.name))
end

local function shot_base_folder(root, shot)
	if shot.episode and shot.episode ~= "" then
		return Paths.join(root, "02_Scenes", Paths.safe_name(shot.episode), Paths.safe_name(shot.sequence or "Sequence"), shot.safe_name or Paths.safe_name(shot.name))
	end
	return Paths.join(root, "02_Scenes", Paths.safe_name(shot.sequence or "Sequence"), shot.safe_name or Paths.safe_name(shot.name))
end

local function new_branch(work_type, work_item)
	return {
		id = Metadata.new_id(),
		work_type = work_type or "Animation",
		work_item = work_item or "Default",
		latest_version = 0,
		version_counter = 0,
		workfiles = {},
		publishes = {},
		preview_path = ""
	}
end

local function ensure_hierarchy(shot)
	shot.work_branches = shot.work_branches or {}
	if #shot.work_branches == 0 and not shot._manifest_text then
		table.insert(shot.work_branches, {
			id = Metadata.new_id(),
			work_type = "Animation",
			work_item = "Default",
			latest_version = shot.latest_version or 0,
			version_counter = shot.latest_version or 0,
			workfiles = shot.workfiles or {},
			publishes = shot.publishes or {},
			preview_path = shot.preview_path or ""
		})
	end
	return shot
end

function Shots.default_work_types()
	return default_work_types
end

local function build_shot(name, owner, description, work_types, episode, sequence)
	local safe = Paths.safe_name(name)
	work_types = work_types or default_work_types
	local branches = {}
	for _, work_type in ipairs(work_types) do
		if work_type and work_type ~= "" then
			table.insert(branches, new_branch(work_type, "Default"))
		end
	end
	if #branches == 0 then
		table.insert(branches, new_branch("Animation", "Default"))
	end
	local shot = {
		id = Metadata.new_id(),
		kind = "shot",
		name = name,
		safe_name = safe,
		type = "Shot",
		episode = episode or "",
		sequence = sequence or "",
		owner = owner or "",
		created = os.date("%Y-%m-%d %H:%M:%S"),
		description = description or "",
		preview_path = "",
		latest_version = 0,
		workfiles = {},
		publishes = {},
		work_branches = branches
	}
	return shot
end

-- Shot manifests keep hierarchy only. Each work item owns its own small
-- metadata file, containing its work and publish version history.
local function metadata_root(root)
	return Paths.join(root, "00_Pipeline", "Metadata", "Shots")
end

local function episode_folder(shot)
	return Paths.safe_name((shot.episode and shot.episode ~= "") and shot.episode or "Default")
end

local function shot_metadata_folder(root, shot)
	return Paths.join(metadata_root(root), episode_folder(shot), Paths.safe_name(shot.sequence or "Sequence"), shot.safe_name or Paths.safe_name(shot.name))
end

local function manifest_path(root, shot)
	return Paths.join(shot_metadata_folder(root, shot), "shot.json")
end

local function branch_metadata_path(root, shot, branch)
	return Paths.join(shot_metadata_folder(root, shot), Paths.safe_name(branch.work_type), Paths.safe_name(branch.work_item or "Default") .. ".json")
end

local function stored_shot(root, id)
	local data, err = Shots.load(root)
	if err then return nil, nil, nil, err end
	for index, shot in ipairs(data.shots or {}) do
		if shot.id == id then return data, shot, index end
	end
	return data, nil, nil
end

function Shots.delete(root, id, session)
	local data, shot, index, err = stored_shot(root, id)
	if not shot then return false, err or "Shot was not found." end
	table.remove(data.shots, index)
	return Recycle.with_metadata(root, shot_base_folder(root, shot), shot_metadata_folder(root, shot), session,
		function() return Shots.save(root, data, true) end)
end

function Shots.delete_sequence(root, episode, sequence, session)
	if not sequence or sequence == "" then return false, "Sequence was not found." end
	local data, err = Shots.load(root)
	if err then return false, err end
	local kept, removed = {}, 0
	for _, shot in ipairs(data.shots or {}) do
		if (shot.episode or "") == (episode or "") and (shot.sequence or "") == sequence then
			removed = removed + 1
		else
			table.insert(kept, shot)
		end
	end
	local sequence_kept = {}
	for _, entry in ipairs(data.sequences or {}) do
		if (entry.episode or "") ~= (episode or "") or (entry.sequence or "") ~= sequence then
			table.insert(sequence_kept, entry)
		end
	end
	local folder = episode and episode ~= "" and Paths.join(root, "02_Scenes", Paths.safe_name(episode), Paths.safe_name(sequence)) or Paths.join(root, "02_Scenes", Paths.safe_name(sequence))
	data.shots = kept
	data.sequences = sequence_kept
	local metadata = Paths.join(metadata_root(root), episode_folder({episode = episode}), Paths.safe_name(sequence))
	local ok, save_error = Recycle.with_metadata(root, folder, metadata, session,
		function() return Shots.save(root, data, true) end)
	if not ok then return false, save_error end
	return true, removed
end

function Shots.delete_episode(root, episode, session)
	if not episode or episode == "" then return false, "Episode was not found." end
	local data, err = Shots.load(root)
	if err then return false, err end
	local kept_shots, kept_sequences, kept_episodes = {}, {}, {}
	local removed = 0
	for _, shot in ipairs(data.shots or {}) do
		if (shot.episode or "") == episode then
			removed = removed + 1
		else
			table.insert(kept_shots, shot)
		end
	end
	for _, entry in ipairs(data.sequences or {}) do
		if (entry.episode or "") ~= episode then
			table.insert(kept_sequences, entry)
		end
	end
	for _, entry in ipairs(data.episodes or {}) do
		if entry.name ~= episode then
			table.insert(kept_episodes, entry)
		end
	end
	data.shots = kept_shots
	data.sequences = kept_sequences
	data.episodes = kept_episodes
	local folder = Paths.join(root, "02_Scenes", Paths.safe_name(episode))
	local metadata = Paths.join(metadata_root(root), Paths.safe_name(episode))
	local ok, save_error = Recycle.with_metadata(root, folder, metadata, session,
		function() return Shots.save(root, data, true) end)
	if not ok then return false, save_error end
	return true, removed
end

function Shots.delete_work_type(root, id, work_type, session)
	local data, shot, _, err = stored_shot(root, id)
	if not shot then return false, err or "Shot was not found." end
	ensure_hierarchy(shot)
	local kept, removed = {}, false
	for _, branch in ipairs(shot.work_branches or {}) do
		if branch.work_type == work_type then removed = true else table.insert(kept, branch) end
	end
	if not removed then return false, "Work Type was not found." end
	shot.work_branches = kept
	local folder = Paths.join(shot_base_folder(root, shot), Paths.safe_name(work_type))
	local metadata = Paths.join(shot_metadata_folder(root, shot), Paths.safe_name(work_type))
	return Recycle.with_metadata(root, folder, metadata, session, function() return Shots.update(root, shot) end)
end

function Shots.delete_work_item(root, id, branch_id, session)
	local data, shot, _, err = stored_shot(root, id)
	if not shot then return false, err or "Shot was not found." end
	ensure_hierarchy(shot)
	for index, branch in ipairs(shot.work_branches or {}) do
		if branch.id == branch_id then
			local folder = Paths.join(shot_base_folder(root, shot), Paths.safe_name(branch.work_type), Paths.safe_name(branch.work_item or "Default"))
			table.remove(shot.work_branches, index)
			return Recycle.with_metadata(root, folder, branch_metadata_path(root, shot, branch), session,
				function() return Shots.update(root, shot) end)
		end
	end
	return false, "Work Item was not found."
end

function Shots.branch(shot, branch_id)
	ensure_hierarchy(shot)
	if branch_id then
		for _, branch in ipairs(shot.work_branches or {}) do
			if branch.id == branch_id then return branch end
		end
	end
	return shot.work_branches and shot.work_branches[1] or nil
end

function Shots.sync_branch_item(item)
	local branch = item and item._source_branch
	local shot = item and item._source_shot
	if not branch then return item end
	branch.latest_version = item.latest_version or 0
	branch.version_counter = item.version_counter or branch.version_counter or branch.latest_version or 0
	branch.workfiles = item.workfiles or {}
	branch.publishes = item.publishes or {}
	branch.live_publish = item.live_publish
	branch.preview_path = item.preview_path or ""
	if shot then
		shot.preview_path = item.preview_path or shot.preview_path or ""
		shot.latest_version = item.latest_version or shot.latest_version or 0
		shot.version_counter = item.version_counter or shot.version_counter or shot.latest_version or 0
		shot.workfiles = item.workfiles or shot.workfiles or {}
		shot.publishes = item.publishes or shot.publishes or {}
		shot.live_publish = item.live_publish or shot.live_publish
	end
	return shot
end

local function append_branch(root, shot, branch)
	table.insert(shot.work_branches, branch)
	local ok, err = Shots.update(root, shot)
	if not ok then table.remove(shot.work_branches); return false, err end
	return true, branch
end

function Shots.add_work_type(root, shot, work_type)
	if not shot or not work_type or work_type == "" then return false, "Work Type is required." end
	ensure_hierarchy(shot)
	for _, branch in ipairs(shot.work_branches or {}) do
		if branch.work_type == work_type and (branch.work_item or "Default") == "Default" then return false, "Work Type already exists." end
	end
	return append_branch(root, shot, new_branch(work_type, "Default"))
end

function Shots.add_work_item(root, shot, work_type, work_item)
	if not shot or not work_type or not work_item or work_item == "" then return false, "Work Item is required." end
	ensure_hierarchy(shot)
	for _, branch in ipairs(shot.work_branches or {}) do
		if branch.work_type == work_type and (branch.work_item or "Default") == work_item then
			return false, "Work Item already exists."
		end
	end
	return append_branch(root, shot, new_branch(work_type, work_item))
end

local function index_path(root)
	return Paths.join(metadata_root(root), "index.json")
end

local function migration_path(root)
	return Paths.join(metadata_root(root), ".migration.json")
end

local function branch_record(branch)
	return {id = branch.id, work_type = branch.work_type, work_item = branch.work_item or "Default",
		latest_version = branch.latest_version or 0, version_counter = branch.version_counter or 0,
		workfiles = branch.workfiles or {}, publishes = branch.publishes or {},
		live_publish = branch.live_publish, preview_path = branch.preview_path or ""}
end

local function manifest_record(shot)
	local branches = {}
	for _, branch in ipairs(shot.work_branches or {}) do
		table.insert(branches, {id = branch.id, work_type = branch.work_type, work_item = branch.work_item or "Default"})
	end
	return {id = shot.id, kind = "shot", name = shot.name, safe_name = shot.safe_name, type = "Shot",
		episode = shot.episode or "", sequence = shot.sequence or "", owner = shot.owner or "",
		created = shot.created, description = shot.description or "", work_branches = branches}
end

local function index_entry(shot)
	return {id = shot.id, name = shot.name, safe_name = shot.safe_name, episode = shot.episode or "", sequence = shot.sequence or "", owner = shot.owner or "", created = shot.created, description = shot.description or ""}
end

local function persist_shot(root, shot, migrating)
	ensure_hierarchy(shot)
	local path = manifest_path(root, shot)
	local ok, err
	local existing
	if migrating then
		existing, err = Metadata.read(path)
		if err then return false, err end
		if existing and existing.id ~= shot.id then return false, "Manifest path belongs to a different record: " .. path end
	end
	local seen = {}
	for _, branch in ipairs(shot.work_branches or {}) do
		local history = branch_metadata_path(root, shot, branch)
		local key = history:lower()
		if seen[key] then return false, "Duplicate work item path: " .. history end
		seen[key] = true
		if migrating or branch.workfiles or branch.publishes then
			ok, err = Metadata.ensure_branch(history, branch_record(branch))
			if not ok then return false, err end
		end
	end
	if not existing then return Metadata.write_manifest(path, manifest_record(shot), shot) end
	return true
end

local function read_shot(path, expected_id, alternate_entries)
	local shot, err, _, text = Metadata.read(path)
	if not shot then return nil, err or "Missing shot manifest: " .. path end
	local matches = shot.id == expected_id or (alternate_entries and alternate_entries[shot.id])
	if not shot.id or not matches or type(shot.work_branches) ~= "table" then
		return nil, "Invalid or mismatched shot manifest: " .. path
	end
	shot._manifest_text = text
	shot.safe_name = shot.safe_name or Paths.safe_name(shot.name)
	shot.kind = "shot"
	ensure_hierarchy(shot)
	return shot
end

local function save_index(root, data, previous)
	return Metadata.write_snapshot(index_path(root), data, previous or false)
end

local function ensure_migrated(root)
	return Metadata.migrate(migration_path(root), shots_path(root), function(legacy)
		local current, err, _, text = Metadata.read(index_path(root), {shots = {}, episodes = {}, sequences = {}})
		if err then return false, err end
		local function merge(field, entries, key)
			local merged = current[field] or {}
			local seen = {}
			for _, entry in ipairs(merged) do seen[key(entry)] = true end
			for _, entry in ipairs(entries or {}) do
				local id = key(entry)
				if not seen[id] then
					table.insert(merged, entry)
					seen[id] = true
				end
			end
			current[field] = merged
		end
		local stubs = {}
		for _, shot in ipairs(legacy.shots or {}) do
			local ok, save_error = persist_shot(root, shot, true)
			if not ok then return false, save_error end
			table.insert(stubs, index_entry(shot))
		end
		merge("shots", stubs, function(entry) return entry.id end)
		merge("episodes", legacy.episodes, function(entry) return entry.name end)
		merge("sequences", legacy.sequences, function(entry) return (entry.episode or "") .. "|" .. entry.sequence end)
		return save_index(root, current, text)
	end)
end

local function load_index(root)
	local empty = {shots = {}, episodes = {}, sequences = {}}
	local ok, err = ensure_migrated(root)
	if not ok then return empty, err end
	return Metadata.read(index_path(root), empty)
end

local function create_in_index(root, create)
	Paths.mkdir(metadata_root(root))
	local lock_path = index_path(root) .. ".create.lock"
	if not Paths.lock_directory(lock_path) then
		return nil, "Could not lock shot creation. Please try again."
	end
	local ok, result, err = pcall(function()
		local index, read_error, _, text = load_index(root)
		if read_error then return nil, read_error end
		index.shots = index.shots or {}
		return create(index, text)
	end)
	Paths.unlock_directory(lock_path)
	if not ok then return nil, tostring(result) end
	return result, err
end

local function indexed_shot_names(root, index)
	local names = {}
	for _, entry in ipairs(index.shots) do
		names[manifest_path(root, entry):lower()] = entry.name
	end
	return names
end

function Shots.sequences(root, use_episodes, index)
	local data = index or load_index(root)
	local out = {}
	local seen = {}
	if use_episodes then
		for _, episode in ipairs(data.episodes or {}) do
			local name = episode.name or ""
			if name ~= "" and not seen[name .. "|"] then
				seen[name .. "|"] = true
				table.insert(out, {episode = name, sequence = ""})
			end
		end
	end
	for _, seq in ipairs(data.sequences or {}) do
		local key = (use_episodes and (seq.episode or "") or "") .. "|" .. (seq.sequence or "")
		if seq.sequence and seq.sequence ~= "" and not seen[key] then
			seen[key] = true
			table.insert(out, {episode = seq.episode or "", sequence = seq.sequence})
		end
	end
	for _, shot in ipairs(data.shots or {}) do
		local key = (use_episodes and (shot.episode or "") or "") .. "|" .. (shot.sequence or "")
		if shot.sequence and shot.sequence ~= "" and not seen[key] then
			seen[key] = true
			table.insert(out, {episode = shot.episode or "", sequence = shot.sequence})
		end
	end
	return out
end


-- Episode and sequence edits only change the index; existing shot files
-- and work-item histories must not be rewritten.
function Shots.add_episode(root, name)
	if not name or name == "" then return false, "Episode is required." end
	return create_in_index(root, function(data, text)
		data.episodes = data.episodes or {}
		for _, episode in ipairs(data.episodes) do
			if episode.name == name then return false, "Episode already exists." end
		end
		table.insert(data.episodes, {name = name, created = os.date("%Y-%m-%d %H:%M:%S")})
		return save_index(root, data, text)
	end)
end

function Shots.add_sequence(root, episode, sequence)
	if not sequence or sequence == "" then return false, "Sequence is required." end
	return create_in_index(root, function(data, text)
		data.sequences = data.sequences or {}
		for _, seq in ipairs(data.sequences) do
			if (seq.episode or "") == (episode or "") and seq.sequence == sequence then
				return false, "Sequence already exists."
			end
		end
		table.insert(data.sequences, {episode = episode or "", sequence = sequence, created = os.date("%Y-%m-%d %H:%M:%S")})
		return save_index(root, data, text)
	end)
end

function Shots.add_sequence_with_shots(root, episode, sequence, shot_count, work_types, owner)
	if not sequence or sequence == "" then return false, "Sequence is required." end
	shot_count = math.floor(tonumber(shot_count) or 0)
	if shot_count < 1 then return false, "Shot Count must be at least 1." end
	local created, err = create_in_index(root, function(index, text)
		index.sequences = index.sequences or {}
		for _, entry in ipairs(index.sequences) do
			if (entry.episode or "") == (episode or "") and entry.sequence == sequence then
				return nil, "Sequence already exists."
			end
		end
		local existing_names = indexed_shot_names(root, index)
		local shots = {}
		for number = 1, shot_count do
			local name = "SH0" .. tostring(number * 10)
			local shot = build_shot(name, owner, "", work_types or {"Layout"}, episode, sequence)
			local existing = existing_names[manifest_path(root, shot):lower()]
			if existing then return nil, "Shot already exists in this sequence: " .. existing end
			shot.variant = "Default"
			table.insert(shots, shot)
		end
		for _, shot in ipairs(shots) do
			local ok, save_error = persist_shot(root, shot)
			if not ok then return nil, save_error or "Could not save shot metadata." end
			table.insert(index.shots, index_entry(shot))
		end
		table.insert(index.sequences, {episode = episode or "", sequence = sequence, created = os.date("%Y-%m-%d %H:%M:%S")})
		local ok, save_error = save_index(root, index, text)
		if not ok then return nil, save_error or "Could not save shot index." end
		return shots
	end)
	if not created then return false, err end
	return true, created
end

-- Older indexes may contain several IDs for one shot.json. Keep the first
-- list position and let the manifest decide which entry owns that path.
local function group_shot_entries(root, entries)
	local groups, by_path = {}, {}
	local windows = package.config:sub(1, 1) == "\\"
	for _, entry in ipairs(entries) do
		local path = manifest_path(root, entry)
		local key = windows and path:lower() or path
		local group = by_path[key]
		if not group then
			group = {path = path, first = entry}
			by_path[key] = group
			groups[#groups + 1] = group
		elseif entry.id and entry.id ~= group.first.id then
			group.alternates = group.alternates or {}
			group.alternates[entry.id] = entry
		end
	end
	return groups
end

local function read_collection(root, browsing)
	local index, err, _, text = load_index(root)
	local data = {shots = {}, episodes = index.episodes or {}, sequences = index.sequences or {}, _index_text = text}
	if err then return data, err, index end
	local visible = {}
	for _, group in ipairs(group_shot_entries(root, index.shots or {})) do
		-- Only ambiguous paths need a manifest to resolve the index. A write
		-- still takes the full load path, which rejects incomplete collections.
		local shot, manifest_error
		if browsing and not group.alternates and group.first.id and group.first.name then
			group.first._manifest_text = nil
			shot = group.first
		else
			shot, manifest_error = read_shot(group.path, group.first.id, group.alternates)
		end
		if shot then
			visible[#visible + 1] = (group.alternates and group.alternates[shot.id]) or group.first
			table.insert(data.shots, shot)
		else
			visible[#visible + 1] = group.first
			err = err or manifest_error
		end
	end
	-- This is only the in-memory index used by the browser.
	index.shots = visible
	data._load_error = err
	return data, err, index
end

function Shots.load(root)
	return read_collection(root, false)
end

function Shots.browse(root)
	local data, err, index = read_collection(root, true)
	return data.shots, err, Shots.sequences(root, true, index)
end

function Shots.open_entry(root, entry)
	return read_shot(manifest_path(root, entry), entry.id)
end

function Shots.save(root, data, index_only)
	data = data or {shots = {}, episodes = {}, sequences = {}}
	if data._load_error then return false, data._load_error end
	local stubs = {}
	for _, shot in ipairs(data.shots or {}) do
		if not index_only then
			local ok, err = persist_shot(root, shot)
			if not ok then return false, err end
		end
		table.insert(stubs, index_entry(shot))
	end
	local ok, err, text = save_index(root, {shots = stubs, episodes = data.episodes or {}, sequences = data.sequences or {}}, data._index_text)
	if ok then data._index_text = text end
	return ok, err
end

function Shots.list(root)
	local data, err = Shots.load(root)
	return data.shots, err
end

function Shots.create(root, name, owner, description, work_types, episode, sequence)
	local shot = build_shot(name, owner, description, work_types, episode, sequence)
	return create_in_index(root, function(index, text)
		local existing = indexed_shot_names(root, index)[manifest_path(root, shot):lower()]
		if existing then return nil, "Shot already exists in this sequence: " .. existing end
		local ok, save_error = persist_shot(root, shot)
		if not ok then return nil, save_error end
		table.insert(index.shots, index_entry(shot))
		ok, save_error = save_index(root, index, text)
		if not ok then return nil, save_error end
		return shot
	end)
end

function Shots.create_cached(root, shots, name, owner, description, work_types, episode, sequence)
	local shot, err = Shots.create(root, name, owner, description, work_types, episode, sequence)
	if not shot then return nil, err end
	if shots then table.insert(shots, shot) end
	return shot
end

function Shots.branch_item(root, shot, branch, recover)
	if not branch then branch, shot, root = shot, root, nil end
	if not shot or not branch then return nil end
	local stored, err, history
	if root then
		stored, err, history = Metadata.read_branch(branch_metadata_path(root, shot, branch), branch, recover)
		if err then return nil, err end
	end
	stored = stored or branch
	return {id = shot.id, kind = "shot", name = shot.name, safe_name = shot.safe_name, type = "Shot",
		episode = shot.episode or "", sequence = shot.sequence or "", owner = shot.owner, created = shot.created,
		description = shot.description, work_type = branch.work_type, work_item = branch.work_item or "Default",
		latest_version = stored.latest_version or 0, version_counter = stored.version_counter or stored.latest_version or 0,
		workfiles = stored.workfiles or {}, publishes = stored.publishes or {}, live_publish = stored.live_publish,
		preview_path = stored.preview_path or "", _source_shot = shot, _source_branch = branch, _history_text = history}
end

function Shots.reload_branch(root, item, recover)
	local shot, err = Shots.open_entry(root, item._source_shot)
	if not shot then return nil, err end
	for _, branch in ipairs(shot.work_branches or {}) do
		if branch.id == item._source_branch.id then return Shots.branch_item(root, shot, branch, recover) end
	end
	return nil, "The selected shot work item was removed."
end

function Shots.update(root, updated)
	if updated and updated._source_branch then
		local branch = branch_record(updated)
		branch.id = updated._source_branch.id
		return Metadata.write_branch(branch_metadata_path(root, updated._source_shot, branch), branch, updated)
	end
	if updated then return persist_shot(root, updated) end
	return false, "No shot metadata to save."
end

return Shots
