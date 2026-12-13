-- Flowinator MVP
-- Select the Flowinator folder with Moho's Install Script command, then run:
-- Scripts > Flowinator > Flowinator

ScriptName = "Flowinator"

Flowinator = {}

local function script_dir()
	local source = debug.getinfo(1, "S").source
	source = source:gsub("^@", "")
	return source:match("^(.*[\\/])") or ""
end

local MENU_DIR = script_dir()
local RESOURCE_DIR = MENU_DIR:gsub("([/\\])[Mm]enu[/\\]$", "%1ScriptResources%1Flowinator%1")
if RESOURCE_DIR == MENU_DIR then
	RESOURCE_DIR = MENU_DIR .. "ScriptResources/Flowinator/"
end
package.path = RESOURCE_DIR .. "?.lua;" .. RESOURCE_DIR .. "flowinator/?.lua;" .. package.path

local launcher_ui

local function reload_flowinator_modules()
	local current_ui = package.loaded.ui
	-- An open modeless dialog owns its callbacks until it closes.
	if type(current_ui) == "table" and current_ui.dialog then return current_ui end
	if launcher_ui and current_ui == launcher_ui then return launcher_ui end
	-- Moho can reload this menu script while leaving require's cache intact.
	local modules = {"project", "users", "assets", "shots", "versions", "metadata", "json", "paths",
		"recycle", "character_replacement", "ui"}
	for _, name in ipairs(modules) do
		package.loaded[name] = nil
	end
	launcher_ui = require("ui")
	return launcher_ui
end

function Flowinator:Name()
	return "Flowinator"
end

function Flowinator:Version()
	return "0.9.5-dev"
end

function Flowinator:Description()
	return "Local-first production management MVP for Moho Pro."
end

function Flowinator:Creator()
	return "Flowinator MVP"
end

function Flowinator:UILabel()
	return "Flowinator"
end

function Flowinator:Run(moho)
	local UI = reload_flowinator_modules()
	UI.show(moho, self:Version())
end
