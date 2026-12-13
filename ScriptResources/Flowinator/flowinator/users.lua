local Paths = require("paths")
local Metadata = require("metadata")

local Users = {}

local current_user = nil
local current_root = nil

Users.ROLE_ADMIN = "project_admin"
Users.ROLE_ARTIST = "artist"

function Users.role_label(role)
	return role == Users.ROLE_ADMIN and "Project Admin" or "Artist"
end

local function normalize_role(role)
	return role == Users.ROLE_ADMIN and Users.ROLE_ADMIN or Users.ROLE_ARTIST
end

local function users_path(root)
	return Paths.join(root, "00_Pipeline", "Metadata", "users.json")
end

local function local_sessions_path()
	local base = os.getenv("APPDATA") or os.getenv("HOME") or "."
	return Paths.join(base, "Flowinator", "flowinator_sessions.json")
end

local function same_root(a, b)
	local left = Paths.normalize(a or "")
	local right = Paths.normalize(b or "")
	if package.config:sub(1, 1) == "\\" then
		left = left:lower()
		right = right:lower()
	end
	return left == right
end

local function local_session(root)
	local data = Metadata.read(local_sessions_path(), {projects = {}})
	data.projects = data.projects or {}
	for _, entry in ipairs(data.projects) do
		if same_root(entry.root, root) then
			return data, entry
		end
	end
	return data, nil
end

local function save_local_session(root, username)
	if not root or root == "" then return false end
	local data, entry = local_session(root)
	if not entry then
		entry = {root = root}
		table.insert(data.projects, entry)
	end
	entry.current_user = username or ""
	entry.logged_in = username and username ~= "" and os.date("%Y-%m-%d %H:%M:%S") or ""
	return Metadata.write(local_sessions_path(), data)
end

function Users.load(root)
	local data, err = Metadata.read(users_path(root), {users = {}})
	data.users = data.users or {}
	-- Existing projects predate roles. Keep their current users fully functional.
	for _, user in ipairs(data.users) do
		if not user.role then
			user.role = Users.ROLE_ADMIN
		end
	end
	return data, err
end

function Users.save(root, data)
	return Metadata.write(users_path(root), data)
end

-- Pass the password via stdin. Only the result is written to a local temp file.
local password_command = table.concat({
	"import hashlib,hmac,os,sys",
	"output,password,salt,expected=sys.stdin.buffer.read().splitlines()",
	"salt=bytes.fromhex(salt.decode()) if salt else os.urandom(16)",
	"digest=hashlib.pbkdf2_hmac('sha256',bytes.fromhex(password.decode()),salt,600000).hex()",
	"result=('yes' if hmac.compare_digest(digest,expected.decode()) else 'no') if expected else salt.hex()+' '+digest",
	"open(os.fsdecode(bytes.fromhex(output.decode())),'x',encoding='ascii').write(result)"
}, ";")

local function hex(value)
	return (value:gsub(".", function(byte) return string.format("%02x", byte:byte()) end))
end

local function password_result(password, verifier)
	if verifier and (type(verifier) ~= "table" or verifier.version ~= 1
		or type(verifier.salt) ~= "string" or not verifier.salt:match("^%x+$") or #verifier.salt ~= 32
		or type(verifier.digest) ~= "string" or not verifier.digest:match("^%x+$") or #verifier.digest ~= 64) then
		return nil, "Invalid password verifier in project metadata."
	end
	local windows = package.config:sub(1, 1) == "\\"
	local base = os.getenv("TEMP") or os.getenv("TMPDIR") or "/tmp"
	local output = Paths.temp_sibling(Paths.join(base, "flowinator-password"))
	local command = windows and ('python -I -c "' .. password_command .. '" >nul 2>nul')
		or ("python3 -I -c " .. Paths.shell_quote(password_command) .. " >/dev/null 2>&1")
	local opened, pipe = pcall(io.popen, command, "w")
	if opened and pipe then
		pipe:write(hex(output), "\n", hex(password), "\n",
			verifier and verifier.salt or "", "\n", verifier and verifier.digest or "", "\n")
		pipe:close()
	end
	local file = io.open(output, "rb")
	if file then
		local value = file:read("*a")
		file:close()
		os.remove(output)
		if verifier and (value == "yes" or value == "no") then return value == "yes" end
		local salt, digest
		if value then salt, digest = value:match("^(%x+) (%x+)$") end
		if salt and #salt == 32 and digest and #digest == 64 then
			return {version = 1, salt = salt, digest = digest}
		end
	end
	return nil, "Password verification needs Python 3 with hashlib.pbkdf2_hmac on this workstation."
end

local function with_user_write(root, operation, ...)
	local path = users_path(root) .. ".lock"
	Paths.mkdir(path:match("^(.*)[/\\\\][^/\\\\]+$"))
	if not Paths.lock_directory(path) then return false, "Could not lock project users: " .. path end
	local called, ok, err = pcall(operation, root, ...)
	Paths.unlock_directory(path)
	if not called then return false, tostring(ok) end
	return ok, err
end

local function add_user(root, username, password, role)
	if not username or username == "" or not password or password == "" then
		return false, "Username and Password are required."
	end
	local data, err = Users.load(root)
	if err then return false, err end
	for _, user in ipairs(data.users) do
		if user.username == username then
			return false, "User already exists."
		end
	end
	if #(data.users or {}) == 0 then
		role = Users.ROLE_ADMIN
	else
		role = normalize_role(role)
	end
	local verifier, password_error = password_result(password)
	if not verifier then return false, password_error end
	table.insert(data.users, {
		username = username,
		password_verifier = verifier,
		role = role,
		created = os.date("%Y-%m-%d %H:%M:%S")
	})
	return Users.save(root, data)
end

function Users.find(root, username)
	if not username or username == "" then return nil end
	local data, err = Users.load(root)
	if err then return nil, err end
	for _, user in ipairs(data.users or {}) do
		if user.username == username then
			return user
		end
	end
	return nil
end

function Users.role(root, username)
	local user = Users.find(root, username)
	return user and normalize_role(user.role) or nil
end

function Users.can_manage_project(root, username)
	return Users.role(root, username) == Users.ROLE_ADMIN
end

function Users.can_delete_item(root, username, item)
	if Users.can_manage_project(root, username) then return true end
	return item and item.owner and item.owner == username
end

local function set_role(root, username, role)
	if not username or username == "" then
		return false, "Select a user first."
	end
	local data, err = Users.load(root)
	if err then return false, err end
	for _, user in ipairs(data.users or {}) do
		if user.username == username then
			if user.role == Users.ROLE_ADMIN and normalize_role(role) ~= Users.ROLE_ADMIN then
				local admin_count = 0
				for _, other in ipairs(data.users) do
					if normalize_role(other.role) == Users.ROLE_ADMIN then admin_count = admin_count + 1 end
				end
				if admin_count <= 1 then
					return false, "A project must keep at least one Project Admin."
				end
			end
			user.role = normalize_role(role)
			return Users.save(root, data)
		end
	end
	return false, "User was not found."
end

local function delete_user(root, username, actor)
	if not username or username == "" then
		return false, "Select a user first."
	end
	if actor and not Users.can_manage_project(root, actor) then
		return false, "Only Project Admins can manage users."
	end
	local data, err = Users.load(root)
	if err then return false, err end
	local removed_user = nil
	for _, user in ipairs(data.users or {}) do
		if user.username == username then removed_user = user break end
	end
	if removed_user and normalize_role(removed_user.role) == Users.ROLE_ADMIN then
		local admin_count = 0
		for _, user in ipairs(data.users or {}) do
			if normalize_role(user.role) == Users.ROLE_ADMIN then admin_count = admin_count + 1 end
		end
		if admin_count <= 1 then
			return false, "A project must keep at least one Project Admin."
		end
	end
	local kept = {}
	local removed = false
	for _, user in ipairs(data.users or {}) do
		if user.username == username then
			removed = true
		else
			table.insert(kept, user)
		end
	end
	if not removed then
		return false, "User was not found."
	end
	data.users = kept
	local saved, save_error = Users.save(root, data)
	if not saved then return false, save_error end
	if current_user == username and current_root == root then
		current_user = nil
		current_root = nil
		save_local_session(root, "")
	end
	return true
end

function Users.clear_current(root)
	if root then
		local ok, err = save_local_session(root, "")
		if not ok then return false, err end
	end
	current_user, current_root = nil, nil
	return true
end

function Users.add(root, username, password, role)
	return with_user_write(root, add_user, username, password, role)
end

function Users.set_role(root, username, role)
	return with_user_write(root, set_role, username, role)
end

function Users.delete(root, username, actor)
	return with_user_write(root, delete_user, username, actor)
end

local function upgrade_password(root, username, password, verifier)
	local data, err = Users.load(root)
	if err then return false, err end
	for _, user in ipairs(data.users) do
		if user.username == username then
			if user.password_verifier then return password_result(password, user.password_verifier) end
			if user.password ~= password then break end
			user.password = nil
			user.password_verifier = verifier
			return Users.save(root, data)
		end
	end
	return false, "Invalid username or password."
end

function Users.login(root, username, password)
	if not username or username == "" or not password or password == "" then
		return false, "Username and Password are required."
	end
	local data, read_error = Users.load(root)
	if read_error then return false, read_error end
	for _, user in ipairs(data.users) do
		if user.username == username then
			local ok, err
			if user.password_verifier then
				ok, err = password_result(password, user.password_verifier)
			elseif user.password == password then
				local verifier
				verifier, err = password_result(password)
				if verifier then ok, err = with_user_write(root, upgrade_password, username, password, verifier) end
			end
			if not ok then return false, err or "Invalid username or password." end
			local saved, session_error = save_local_session(root, username)
			if not saved then return false, session_error or "Could not save the local session." end
			current_user = username
			current_root = root
			return true
		end
	end
	return false, "Invalid username or password."
end

function Users.current(root)
	local username = current_root == root and current_user
	if not username then
		local _, session = local_session(root)
		username = session and session.current_user
	end
	if not username or username == "" then return nil end
	local account, err = Users.find(root, username)
	if err then return nil, nil, err end
	if not account then
		current_user, current_root = nil, nil
		save_local_session(root, "")
		return nil
	end
	current_user, current_root = username, root
	return username, normalize_role(account.role)
end

return Users
