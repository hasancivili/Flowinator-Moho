local Replacement = {}

local bone_channels = {
	"fAnimPos", "fAnimAngle", "fAnimScale", "fAnimParent", "fTargetBone",
	"fFlipH", "fFlipV", "fIKLock", "fIKGlobalAngle", "fIKParentTarget",
	"fBoneDynamics", "fPhysicsMotorSpeed"
}
local bone_id_channels = {fAnimParent = true, fTargetBone = true}
local layer_channels = {
	"fTranslation", "fScale", "fShear", "fRotationX", "fRotationY",
	"fRotationZ", "fFlipH", "fFlipV", "fVisibility", "fAlpha"
}
local rest_channels = {"fAnimPos", "fAnimAngle", "fAnimScale", "fFlipH", "fFlipV"}
local control_parents = {"fAngleControlParent", "fPosControlParent", "fScaleControlParent"}
local tolerance = 0.00001

local function walk(moho, container, visit, path)
	for index = container:CountLayers() - 1, 0, -1 do
		local layer = container:Layer(index)
		local name = path and (path .. " / " .. layer:Name()) or layer:Name()
		if visit(layer, name) ~= false and layer:IsGroupType() then
			walk(moho, moho:LayerAsGroup(layer), visit, name)
		end
	end
end

local function skeleton(moho, layer)
	if layer:LayerType() == MOHO.LT_BONE then
		local skel = moho:LayerAsBone(layer):Skeleton()
		if skel and skel:CountBones() > 0 then return skel end
	end
end

local function animation_frame(frame)
	-- Moho includes a sentinel at -1000000 in the layer key list.
	return frame > -1000000 and frame ~= 0
end

local function has_motion(channel)
	if not channel then return false end
	for index = channel:CountKeys() - 1, 0, -1 do
		if animation_frame(channel:GetKeyWhen(index)) then return true end
	end
	return false
end

local function has_artwork_motion(layer)
	for index = layer:CountLayerKeys() - 1, 0, -1 do
		if animation_frame(layer:GetLayerKeyWhen(index)) then return true end
	end
	return false
end

local function animated_bone(bone)
	for _, field in ipairs(bone_channels) do
		if has_motion(bone[field]) then return true end
	end
	return false
end

local function has_rig_motion(layer, skel)
	for _, field in ipairs(layer_channels) do
		if has_motion(layer[field]) then return true end
	end
	for id = 0, skel:CountBones() - 1 do
		if animated_bone(skel:Bone(id)) then return true end
	end
	return false
end

local function attached_bone(layer, parent)
	local parent_id = parent:UUID()
	while layer and layer:UUID() ~= parent_id do
		local bone_id = layer:LayerParentBone()
		if bone_id >= 0 then return bone_id end
		layer = layer:Parent()
	end
end

local function rig_tree(moho, layer, skel, path, check_artwork)
	local rig = {layer = layer, skeleton = skel, path = path, children = {}}
	rig.animated = has_rig_motion(layer, skel)
	walk(moho, moho:LayerAsGroup(layer), function(child, name)
		local child_skeleton = skeleton(moho, child)
		if child_skeleton then
			local child_rig = rig_tree(moho, child, child_skeleton, name, check_artwork)
			child_rig.attachment = attached_bone(child, layer)
			rig.children[#rig.children + 1] = child_rig
			rig.animated = rig.animated or child_rig.animated
			rig.artwork = rig.artwork or child_rig.artwork
			return false
		end
		if check_artwork and not rig.artwork then rig.artwork = has_artwork_motion(child) end
	end, path)
	return rig
end

function Replacement.candidates(moho)
	local rows, selected = {}, nil
	if not moho or not moho.document then return rows end
	local selection = {}
	local layer = moho.layer
	while layer do
		selection[layer:UUID()] = true
		layer = layer:Parent()
	end
	walk(moho, moho.document, function(candidate, path)
		if not candidate:IsVisible() then return false end
		local skel = skeleton(moho, candidate)
		if skel then
			local is_selected = selection[candidate:UUID()]
			if is_selected or rig_tree(moho, candidate, skel, path).animated then
				rows[#rows + 1] = {id = candidate:UUID(), label = path}
				if is_selected then selected = #rows end
			end
			return false
		end
	end)
	return rows, selected
end

local function same_value(first, second)
	if type(first) ~= type(second) then return false end
	if type(first) == "number" then return math.abs(first - second) <= tolerance end
	if type(first) == "userdata" then
		return same_value(first.x, second.x) and same_value(first.y, second.y)
			and same_value(first.z, second.z)
	end
	return first == second
end

local function bone_name(bone)
	return bone.fName:Buffer()
end

local function mapped_bone(ids, id)
	if id < 0 then return id end
	return ids[id]
end

local function unique_bone_names(skel)
	local names = {}
	for id = 0, skel:CountBones() - 1 do
		local name = bone_name(skel:Bone(id))
		if name ~= "" then
			if names[name] == nil then names[name] = id else names[name] = false end
		end
	end
	return names
end

local function same_rest_pose(first, second)
	if not same_value(first.fLength, second.fLength) then return false end
	for _, field in ipairs(rest_channels) do
		if not same_value(first[field]:GetValue(0), second[field]:GetValue(0)) then return false end
	end
	return true
end

local function compatible_rest_pose(first, second, relative)
	if same_rest_pose(first, second) then return true end
	if not relative then return false end
	-- A pin bone or mirrored basis requires a different conversion.
	if (math.abs(first.fLength) <= tolerance) ~= (math.abs(second.fLength) <= tolerance)
		or first.fFixedAngle ~= second.fFixedAngle
		or first.fFlipH:GetValue(0) ~= second.fFlipH:GetValue(0)
		or first.fFlipV:GetValue(0) ~= second.fFlipV:GetValue(0) then
		return false
	end
	-- The offsets below are expressed in the frame-0 parent's coordinate system.
	local parent = first.fAnimParent
	local rest_parent = parent:GetValue(0)
	for index = 0, parent:CountKeys() - 1 do
		if animation_frame(parent:GetKeyWhen(index)) and parent:GetValueByID(index) ~= rest_parent then
			return false
		end
	end
	return true
end

local function same_bone_links(first, second, ids)
	for _, field in ipairs(control_parents) do
		if mapped_bone(ids, first[field]) ~= second[field] then return false end
	end
	for field in pairs(bone_id_channels) do
		local channel = first[field]
		if mapped_bone(ids, channel:GetValue(0)) ~= second[field]:GetValue(0) then return false end
		for index = 0, channel:CountKeys() - 1 do
			if animation_frame(channel:GetKeyWhen(index)) and mapped_bone(ids, channel:GetValueByID(index)) == nil then
				return false
			end
		end
	end
	return true
end

local function match_bones(source, target, relative)
	local source_names, target_names = unique_bone_names(source), unique_bone_names(target)
	local ids, reasons, count = {}, {}, 0
	for source_id = 0, source:CountBones() - 1 do
		local bone = source:Bone(source_id)
		local name = bone_name(bone)
		local target_id = target_names[name]
		if name == "" then
			reasons[source_id] = "Bone has no name"
		elseif source_names[name] == false or target_id == false then
			reasons[source_id] = "Bone name occurs more than once"
		elseif target_id == nil then
			reasons[source_id] = "No target bone with this name"
		elseif not compatible_rest_pose(bone, target:Bone(target_id), relative) then
			reasons[source_id] = "Incompatible Frame 0 pose or animated parenting"
		else
			ids[source_id] = target_id
			count = count + 1
		end
	end
	-- Removing a parent or controller can invalidate other matches in the same skeleton.
	local previous_count
	repeat
		previous_count = count
		for source_id, target_id in pairs(ids) do
			if not same_bone_links(source:Bone(source_id), target:Bone(target_id), ids) then
				ids[source_id] = nil
				reasons[source_id] = "Parent, IK target or controller could not be matched"
				count = count - 1
			end
		end
	until previous_count == count
	return ids, count, reasons
end

local function record_best(best, rig, pair)
	local current = best[rig]
	if not current or pair.score > current.pair.score then
		best[rig] = {pair = pair}
	elseif pair.score == current.pair.score then
		current.tied = true
	end
end

local function match_child_rigs(source, target, parent_ids, relative)
	local candidates, compatible = {}, {}
	for _, first in ipairs(source.children) do
		for _, second in ipairs(target.children) do
			local both_attached = first.attachment ~= nil and second.attachment ~= nil
			if not both_attached or parent_ids[first.attachment] == second.attachment then
				local ids, count, reasons = match_bones(first.skeleton, second.skeleton, relative)
				if count > 0 then
					compatible[first] = true
					local coverage = 2 * count / (first.skeleton:CountBones() + second.skeleton:CountBones())
					local same_name = first.layer:Name() == second.layer:Name() and 1 or 0
					local same_attachment = both_attached and 2 or 0
					candidates[#candidates + 1] = {
						source = first, target = second, ids = ids, reasons = reasons,
						score = 5 * count + coverage + same_name + same_attachment
					}
				end
			end
		end
	end
	local matches, taken = {}, {}
	while true do
		local by_source, by_target = {}, {}
		for _, pair in ipairs(candidates) do
			if not matches[pair.source] and not taken[pair.target] then
				record_best(by_source, pair.source, pair)
				record_best(by_target, pair.target, pair)
			end
		end
		local progress = false
		for first, best in pairs(by_source) do
			local target_best = by_target[best.pair.target]
			if not best.tied and not target_best.tied and target_best.pair == best.pair then
				matches[first], taken[best.pair.target] = best.pair, true
				progress = true
			end
		end
		if not progress then return matches, compatible end
	end
end

local function relative_bone_values(field, source, target)
	if field ~= "fAnimPos" and field ~= "fAnimAngle" and field ~= "fAnimScale" then return end
	local source_rest, target_rest = source:GetValue(0), target:GetValue(0)
	if same_value(source_rest, target_rest) then return end
	if field == "fAnimScale" and math.abs(source_rest) > tolerance then
		local ratio = target_rest / source_rest
		return function(value) return value * ratio end
	end
	local offset = target_rest - source_rest
	return function(value) return value + offset end
end

local function copy_channel(source, target, include_setup, bone_ids, transform)
	if not source or not target then return false end
	local animated = has_motion(source)
	if not include_setup and not animated and not has_motion(target) then return false end
	local interp = MOHO.InterpSetting:new_local()
	for index = target:CountKeys() - 1, 0, -1 do
		if animation_frame(target:GetKeyWhen(index)) then target:DeleteKeyByID(index) end
	end
	if include_setup then target:SetValue(0, source:GetValue(0)) end
	for index = 0, source:CountKeys() - 1 do
		local frame = source:GetKeyWhen(index)
		if animation_frame(frame) then
			local value = source:GetValueByID(index)
			if bone_ids then
				value = assert(mapped_bone(bone_ids, value), "Unknown bone ID in a scene keyframe.")
			elseif transform then
				value = transform(value)
			end
			source:GetKeyInterp(frame, interp)
			assert(interp.interpMode ~= MOHO.INTERP_POSE,
				"An Action is inserted by reference in Mainline. Insert it as a copy before replacing the rig.")
			target:SetValue(frame, value)
			target:SetKeyInterp(frame, interp)
		elseif frame == 0 and (include_setup or animated) then
			source:GetKeyInterp(frame, interp)
			target:SetKeyInterp(frame, interp)
		end
	end
	return animated
end

local function describe_skipped_rig(rig, details, reason)
	details[#details + 1] = rig.path .. " - " .. reason
	for id = 0, rig.skeleton:CountBones() - 1 do
		local bone = rig.skeleton:Bone(id)
		if animated_bone(bone) then
			local name = bone_name(bone)
			details[#details + 1] = rig.path .. " / " .. (name ~= "" and name or ("Bone #" .. id)) .. " - Bone Layer was skipped"
		end
	end
	for _, child in ipairs(rig.children) do
		if child.animated then describe_skipped_rig(child, details, "Parent Bone Layer was skipped") end
	end
end

local function transfer_rig(source, target, ids, reasons, result, is_root, relative)
	local first_layer, second_layer = source.layer, target.layer
	if is_root or source.animated then
		local inherited_offset = second_layer:TotalTimingOffset() - second_layer:TimingOffset()
		second_layer:SetTimingOffset(first_layer:TotalTimingOffset() - inherited_offset)
	end
	for _, field in ipairs(layer_channels) do
		local first, second = first_layer[field], second_layer[field]
		local animated = has_motion(first)
		if is_root or (animated and same_value(first:GetValue(0), second:GetValue(0))) then
			result.animated = copy_channel(first, second, is_root) or result.animated
		elseif animated then
			result.layer_channels = result.layer_channels + 1
			result.details[#result.details + 1] = source.path .. " / " .. field .. " - Layer Frame 0 values differ"
		end
	end
	for id = 0, source.skeleton:CountBones() - 1 do
		local first = source.skeleton:Bone(id)
		local target_id = ids[id]
		if target_id then
			local second = target.skeleton:Bone(target_id)
			for _, field in ipairs(bone_channels) do
				local from, to = first[field], second[field]
				local transform = relative and relative_bone_values(field, from, to)
				result.animated = copy_channel(from, to, false, bone_id_channels[field] and ids, transform)
					or result.animated
			end
		elseif animated_bone(first) then
			result.bones = result.bones + 1
			local name = bone_name(first)
			result.details[#result.details + 1] = source.path .. " / " .. (name ~= "" and name or ("Bone #" .. id)) .. " - " .. reasons[id]
		end
	end
	local matches, compatible = match_child_rigs(source, target, ids, relative)
	for _, child in ipairs(source.children) do
		local match = matches[child]
		if child.animated then
			if match then
				transfer_rig(child, match.target, match.ids, match.reasons, result, false, relative)
			else
				result.rigs[#result.rigs + 1] = child.path
				describe_skipped_rig(child, result.details, compatible[child]
					and "A unique target Bone Layer could not be assigned" or "No compatible target skeleton with a matching attachment")
			end
		end
	end
end

local function transfer_summary(result, artwork)
	local warnings = {}
	if #result.rigs > 0 then
		local first = result.rigs[1]
		local extra = #result.rigs > 1 and (" (+" .. (#result.rigs - 1) .. " more)") or ""
		warnings[#warnings + 1] = "Unmatched animated Bone Layer: " .. first .. extra
	end
	if result.bones > 0 or result.layer_channels > 0 then
		warnings[#warnings + 1] = string.format("Skipped animated bones: %d. Skipped layer channels: %d.",
			result.bones, result.layer_channels)
	end
	if artwork then warnings[#warnings + 1] = "Direct Mainline artwork and Switch Layer keys stayed on the source." end
	return #warnings > 0 and table.concat(warnings, "\n") or nil
end

local function transfer(moho, source, target, relative)
	local source_skeleton, target_skeleton = skeleton(moho, source), skeleton(moho, target)
	local ids, count, reasons = match_bones(source_skeleton, target_skeleton, relative)
	local source_rig = rig_tree(moho, source, source_skeleton, source:Name(), true)
	if count == 0 then
		local details = {}
		for id = 0, source_skeleton:CountBones() - 1 do
			local name = bone_name(source_skeleton:Bone(id))
			details[#details + 1] = source_rig.path .. " / " .. (name ~= "" and name or ("Bone #" .. id)) .. " - " .. reasons[id]
		end
		return nil, "No compatible bones were found in the replacement's main Bone Layer.", details
	end
	local target_rig = rig_tree(moho, target, target_skeleton, target:Name())

	local document = moho.document
	document:PrepMultiUndo()
	local source_parent = source:Parent()
	local target_parent = target:Parent()
	if source_parent and (not target_parent or target_parent:UUID() ~= source_parent:UUID()) then
		moho:PlaceLayerInGroup(target, moho:LayerAsGroup(source_parent), true, false)
	end
	moho:PlaceLayerBehindAnother(target, source)
	target_parent = target:Parent()
	if (source_parent and source_parent:UUID()) ~= (target_parent and target_parent:UUID()) then
		return nil, "Moho could not move the replacement into the character's parent group."
	end
	target:SetLayerParentBone(source:LayerParentBone())
	target:SetOrigin(source:Origin())
	target:SetVisible(source:IsVisible())
	local result = {animated = false, bones = 0, rigs = {}, layer_channels = 0, details = {}}
	transfer_rig(source_rig, target_rig, ids, reasons, result, true, relative)
	local summary = transfer_summary(result, source_rig.artwork)
	if source_rig.animated and not result.animated then
		return nil, "No compatible animation channels were found." .. (summary and ("\n" .. summary) or ""), result.details
	end
	source:SetVisible(false)
	moho:SetSelLayer(target)
	document:SetDirty()
	return true, summary, result.details
end

function Replacement.replace(moho, source_id, import_reference, relative)
	local document = moho and moho.document
	if not document then return nil, "Open the shot in Moho first." end
	if (document:CurrentDocAction() or "") ~= "" then
		return nil, "Switch the scene to Mainline before replacing a character."
	end
	local before, source = {}, nil
	walk(moho, document, function(layer)
		local id = layer:UUID()
		before[id] = true
		if id == source_id then source = layer end
	end)
	if not source or not skeleton(moho, source) or not source:IsVisible() then
		return nil, "The selected character is no longer available in this scene."
	end

	local frame, selection = moho.frame, moho.layer
	local ran_import, imported, import_error = pcall(import_reference)
	local added = {}
	walk(moho, document, function(layer)
		if not before[layer:UUID()] then
			added[#added + 1] = layer
			return false
		end
	end)
	local success, message, details
	if not ran_import then
		message = imported
	elseif not imported then
		message = import_error or "Moho could not import the Live Publish."
	elseif #added == 0 then
		message = "No character was imported."
	elseif #added ~= 1 or not skeleton(moho, added[1]) then
		message = "In Moho's import dialog, select exactly one character Bone Layer."
	elseif not added[1]:IsReferencedLayer() or not added[1]:IsReferenceExternal() then
		message = "Enable Import by Reference in Moho's import dialog."
	else
		local ok, result, summary, report = pcall(transfer, moho, source, added[1], relative)
		if ok then success, message, details = result, summary, report else message = result end
	end
	if not success then
		for _, layer in ipairs(added) do moho:DeleteLayer(layer) end
		source:SetVisible(true)
		if selection then moho:SetSelLayer(selection) end
	end
	moho:SetCurFrame(frame)
	moho:UpdateUI()
	return success, message, details
end

return Replacement
