--!nonstrict
--[[
	custom_hwid.lua — pin gethwid() to a FIXED, custom HWID you choose.

	How this differs from hwid_spoof.lua
	------------------------------------
	  hwid_spoof.lua   generates a random-looking ID once and persists it to
	                   a state file.
	  custom_hwid.lua  uses EXACTLY the value you give it. No randomness,
	                   no generated IDs, no state file. The same value on
	                   every run, in every session, until you change it.

	Where the value comes from (first match wins)
	---------------------------------------------
	  1. getgenv().custom_hwid                    (runtime value: set it
	                                               before running, or use
	                                               the setter below)
	  2. CUSTOM_HWID at the top of this file      (permanent config; ships
	                                               with a fixed default)

	If both are set and differ, the runtime value wins and the script
	says so in its output. Clear it with getgenv().custom_hwid = nil to
	go back to the file value.

	Change the value at runtime, without re-running the file:
	    getgenv().__custom_hwid_set("your-value")
	  (this also updates getgenv().custom_hwid so later re-runs keep it)

	Disable / go back to the real HWID:
	    getgenv().__custom_hwid_restore()

	Engine
	------
	  - Same engine as hwid_spoof.lua: hookfunction patches the closure in
	    place (so references captured before this script ran are covered),
	    newcclosure keeps debug.info(..., "s") reporting "[C]", and every
	    run live-verifies the binding — flags are never trusted. If the
	    hook is ever lost, the next run re-installs it automatically.
	  - Takes over any pre-existing gethwid hook (e.g. from hwid_spoof.lua).
	    Do not run both scripts at once; the last one wins.
	  - VM-level (Luau) hook only. It does not touch kernel/driver-level
	    identifiers or values the executor derives outside the scripting
	    layer.
	  - gethwid() is executor-specific (NOT UNC/sUNC); feature-detected.
	  - Test on an alt account.
]]

-- ==================================================================
-- Configuration
-- ==================================================================

-- Paste the exact HWID you want gethwid() to return.
-- Typical shape: 64 lowercase hex chars.
-- A fixed default is set below so the script works out of the box —
-- replace it with your own value any time. Leave "" to fall back to
-- getgenv().custom_hwid instead.
local CUSTOM_HWID = "7838b9a906e023804acad4992513c76c75b27af436ac1643183060d53fd076e2"

-- Binding names to intercept. All common spellings are auto-detected; only
-- names that actually exist (and are functions) are touched. If your
-- executor exposes the HWID under some other name, add it to this list.
local TARGET_NAMES = {
	"gethwid", -- Delta, Wave, Codex, Solara, Fluxus, Hydrogen, Krnl, ...
	"getHWID", -- camelCase variants used by some executors
	"GetHWID",
	"get_hwid",
	"getHwid",
}

-- ==================================================================
-- Environment
-- ==================================================================

-- Executors differ in where they expose their globals. getgenv() is the
-- common case; some executors put the same functions in _G instead, and a
-- few expose them via getrenv(). Search all candidates so the script works
-- across executors without configuration.
local function resolve_envs()
	local envs = {}
	local function add(t)
		if type(t) == "table" then
			for i = 1, #envs do
				if envs[i] == t then
					return
				end
			end
			envs[#envs + 1] = t
		end
	end

	pcall(function()
		add(getgenv())
	end)
	add(_G)
	pcall(function()
		add(getrenv())
	end)
	return envs
end

local ENVS = resolve_envs()
local env = ENVS[1]

-- Find the first environment that exposes `name` as a function.
local function find_binding(name)
	for i = 1, #ENVS do
		local e = ENVS[i]
		local v = e[name]
		if type(v) == "function" then
			return e, v
		end
	end
	return nil, nil
end

-- Find an executor API (hookfunction, restorefunction, ...) in any env.
local function find_api(name)
	for i = 1, #ENVS do
		local v = ENVS[i][name]
		if type(v) == "function" then
			return v
		end
	end
	return nil
end

-- ==================================================================
-- State
-- ==================================================================

local state = env.__custom_hwid_state
if type(state) ~= "table" then
	state = {}
	env.__custom_hwid_state = state
end
state.originals = state.originals or {} -- name -> true original closure
state.patched = state.patched or {}     -- name -> closures patched via hookfunction
state.assigned = state.assigned or {}   -- name -> hook closure direct-assigned into env
state.names = state.names or {}         -- names this script manages
state.envs = state.envs or {}           -- name -> environment the binding lives in

-- state.value holds the custom HWID. Installed hooks read it live, so
-- changing state.value rotates the spoof without re-hooking.
-- state.active is informational only; control flow never trusts it.

-- ==================================================================
-- Install / verify
-- ==================================================================

local function wrap_cclosure(fn)
	local nc = find_api("newcclosure")
	if nc then
		local ok, wrapped = pcall(nc, fn)
		if ok and type(wrapped) == "function" then
			return wrapped
		end
	end
	return fn
end

-- Call the live binding and return what a caller would observe.
local function live_value(name)
	local _, fn = find_binding(name)
	if type(fn) ~= "function" then
		return nil, "binding is not a function"
	end
	local ok, value = pcall(fn)
	if not ok then
		return nil, "calling the binding errored: " .. tostring(value)
	end
	return value
end

local function list_contains(list, value)
	for i = 1, #list do
		if list[i] == value then
			return true
		end
	end
	return false
end

local function note_name(name)
	if not list_contains(state.names, name) then
		state.names[#state.names + 1] = name
	end
end

local function ensure_spoofed(name)
	if type(state.value) ~= "string" or state.value == "" then
		return false, "no custom HWID configured"
	end

	local target_env, current = find_binding(name)
	if type(current) ~= "function" then
		return false, "binding not found (gethwid is executor-specific)"
	end
	state.envs[name] = target_env

	local orig = state.originals[name]

	-- First time this script sees the binding: recover the true original.
	-- If the current closure was patched by an earlier hook (this script or
	-- another), restorefunction recovers its true behavior.
	if orig == nil then
		orig = current
		local rf = find_api("restorefunction")
		if rf then
			pcall(rf, current)
		end
		state.originals[name] = orig
	end

	-- Live check: call the binding and compare against the custom value.
	-- This is the authoritative liveness test — flags are never trusted.
	local observed = live_value(name)
	if observed == state.value then
		note_name(name)
		return true, "already active"
	end

	-- (Re)install. The hook reads state.value live, so later value changes
	-- do not need a re-hook.
	local luau_spoof = function()
		return state.value
	end
	local hook_fn = wrap_cclosure(luau_spoof)

	local patched = state.patched[name]
	if not patched then
		patched = {}
		state.patched[name] = patched
	end

	-- Executors differ in which hooking API they provide. Try the common
	-- ones in order, each with a C closure and a plain Luau closure (some
	-- executors reject one or the other). The live check right after
	-- decides whether the hook actually took effect.
	local function try_hook(target)
		local hooks = { hook_fn, luau_spoof }
		local apis = { "hookfunction", "replacefunction", "hookfunc" }
		for _, api_name in ipairs(apis) do
			local fn_api = find_api(api_name)
			if fn_api then
				for _, h in ipairs(hooks) do
					if pcall(fn_api, target, h) then
						return api_name
					end
				end
			end
		end
		return nil
	end

	local used_api = nil
	local function patch(target)
		if type(target) ~= "function" then
			return
		end
		local api_name = try_hook(target)
		if api_name then
			used_api = api_name
			if not list_contains(patched, target) then
				patched[#patched + 1] = target
			end
		end
	end

	-- Patch the live binding (covers callers that resolve env.gethwid) and,
	-- when it differs, the recorded original (covers references captured
	-- before this script ran).
	if current ~= orig then
		patch(current)
	end
	patch(orig)

	local observed2, err = live_value(name)
	if observed2 ~= state.value then
		-- hookfunction unavailable or ineffective: overwrite the binding.
		if pcall(function()
			target_env[name] = hook_fn
		end) then
			state.assigned[name] = hook_fn
			observed2, err = live_value(name)
		else
			err = "direct assignment failed"
		end
	end

	if observed2 ~= state.value then
		return false, err or "binding still returns the original value"
	end

	-- Does the recorded original also report the custom value? If yes,
	-- references captured before this script ran are covered too.
	local refs_covered = false
	if type(orig) == "function" then
		local ok_call, ref_value = pcall(orig)
		refs_covered = ok_call and ref_value == state.value
	end

	local via
	if state.assigned[name] == hook_fn then
		via = "direct assignment"
	else
		via = used_api or "hookfunction"
	end
	if not refs_covered then
		via = via .. " (pre-captured refs not covered)"
	end

	note_name(name)
	return true, via
end

-- ==================================================================
-- Helpers (exposed on the executor environment)
-- ==================================================================

local function restore()
	local lines = {}
	for _, name in ipairs(state.names) do
		local orig = state.originals[name]
		local patched = state.patched[name] or {}
		local restored = false

		-- Undo in-place hookfunction patches (restores the true behavior of
		-- the original closure, including for pre-captured references).
		local rf = find_api("restorefunction")
		if rf then
			for i = 1, #patched do
				if pcall(rf, patched[i]) then
					restored = true
				end
			end
		end
		state.patched[name] = {}

		-- Undo a direct assignment of our hook closure.
		local assigned = state.assigned[name]
		local target_env = state.envs[name] or env
		if assigned ~= nil and target_env[name] == assigned and type(orig) == "function" then
			if pcall(function()
				target_env[name] = orig
			end) then
				restored = true
			end
		end
		state.assigned[name] = nil

		local observed = live_value(name)
		lines[#lines + 1] = ("[custom_hwid] %s: restored=%s (binding now returns %s)")
			:format(name, tostring(restored), tostring(observed))
	end
	state.active = false
	return lines
end

local function set_value(new_value)
	if type(new_value) ~= "string" then
		return false, "value must be a string"
	end
	local clean = new_value:gsub("%s+", "")
	if clean == "" then
		return false, "value must not be empty"
	end

	state.value = clean
	state.source = "runtime setter"
	-- Keep getgenv().custom_hwid in sync: the runtime value takes precedence
	-- over the file's CUSTOM_HWID, so a later re-run keeps this value.
	pcall(function()
		env.custom_hwid = clean
	end)

	local out = {}
	out[#out + 1] = "[custom_hwid] custom HWID: " .. clean

	local installed_any = false
	for _, name in ipairs(TARGET_NAMES) do
		local ok, info = ensure_spoofed(name)
		if ok then
			installed_any = true
			out[#out + 1] = ("  [+] %s -> %s"):format(name, info)
		else
			out[#out + 1] = ("  [-] %s skipped (%s)"):format(name, tostring(info))
		end
	end

	-- If only the primary name exists (the common case), drop the noise.
	if installed_any then
		local kept = {}
		for _, line in ipairs(out) do
			if not line:find("skipped", 1, true) then
				kept[#kept + 1] = line
			end
		end
		out = kept
	end

	state.active = installed_any

	for _, line in ipairs(out) do
		print(line)
	end
	return true, table.concat(out, "\n")
end

env.__custom_hwid_restore = restore
env.__custom_hwid_set = set_value

-- ==================================================================
-- Main
-- ==================================================================

-- Resolve the configured value. The runtime override wins over the file
-- value, so every documented workflow keeps working:
--   1. getgenv().custom_hwid    (runtime value: set by the user before
--                                running, or by __custom_hwid_set)
--   2. CUSTOM_HWID in this file (permanent config / shipped default)
-- Returns value, source-label, optional conflict note.
local function resolve_configured()
	local from_genv = env.custom_hwid
	local file_value = CUSTOM_HWID
	if type(file_value) ~= "string" or file_value == "" then
		file_value = nil
	end

	if type(from_genv) == "string" and from_genv ~= "" then
		local note = nil
		if file_value and file_value ~= from_genv then
			note = "getgenv().custom_hwid overrides CUSTOM_HWID in the file; "
				.. "run getgenv().custom_hwid = nil to use the file value"
		end
		return from_genv, "getgenv().custom_hwid (runtime)", note
	end

	if file_value then
		return file_value, "CUSTOM_HWID (script config)", nil
	end
	return nil, nil, nil
end

local function shape_note(value)
	if #value == 64 and value:match("^%x+$") then
		if value == value:lower() then
			return "64-char lowercase hex (matches the typical executor HWID shape)"
		end
		return "64-char hex (contains uppercase; applied as-is)"
	end
	if value:match("^%x+$") then
		return ("%d-char hex (unusual length; applying anyway)"):format(#value)
	end
	return ("non-hex value, %d chars (applying anyway)"):format(#value)
end

local out = {}
local raw, source, source_note = resolve_configured()
local value = raw and raw:gsub("%s+", "") or nil

if value == nil or value == "" then
	out[#out + 1] = "[custom_hwid] no custom HWID configured — nothing was changed."
	out[#out + 1] = "[custom_hwid] gethwid() still returns your REAL HWID."
	out[#out + 1] = "[custom_hwid] set CUSTOM_HWID at the top of this file, or run:"
	out[#out + 1] = '  getgenv().custom_hwid = "your-value"   -- then re-run this file'
	out[#out + 1] = "[custom_hwid] ...or apply it live right now with:"
	out[#out + 1] = '  getgenv().__custom_hwid_set("your-value")'

	-- If a value set earlier in this session is still active, say so.
	if type(state.value) == "string" and state.value ~= "" and TARGET_NAMES[1] then
		local observed = live_value(TARGET_NAMES[1])
		if observed == state.value then
			out[#out + 1] = "[custom_hwid] note: a previously set value is still active: " .. state.value
			out[#out + 1] = "[custom_hwid] (use getgenv().__custom_hwid_restore() to go back to the real HWID)"
		end
	end

	warn("[custom_hwid] no custom HWID configured — gethwid() returns your real HWID")
	for _, line in ipairs(out) do
		print(line)
	end
	return table.concat(out, "\n")
end

state.value = value
state.source = source

out[#out + 1] = "[custom_hwid] custom HWID: " .. value
out[#out + 1] = "[custom_hwid] source: " .. tostring(source)
out[#out + 1] = "[custom_hwid] shape: " .. shape_note(value)
if source_note then
	out[#out + 1] = "[custom_hwid] note: " .. source_note
end

local installed_any = false
for _, name in ipairs(TARGET_NAMES) do
	local ok, info = ensure_spoofed(name)
	if ok then
		installed_any = true
		out[#out + 1] = ("  [+] %s -> %s"):format(name, info)
	else
		out[#out + 1] = ("  [-] %s skipped (%s)"):format(name, tostring(info))
	end
end

-- If only the primary name exists (the common case), drop the noise from
-- the alias attempts that found nothing.
if installed_any then
	local kept = {}
	for _, line in ipairs(out) do
		if not line:find("skipped", 1, true) then
			kept[#kept + 1] = line
		end
	end
	out = kept
end

state.active = installed_any -- informational only

if installed_any then
	out[#out + 1] = '[custom_hwid] change value any time: getgenv().__custom_hwid_set("...")'
	out[#out + 1] = "[custom_hwid] disable any time: getgenv().__custom_hwid_restore()"
else
	out[#out + 1] = "[custom_hwid] gethwid() not found in this executor's environment."
	out[#out + 1] = "[custom_hwid] gethwid is executor-specific (not UNC/sUNC); if your"
	out[#out + 1] = "[custom_hwid] executor exposes it under a different name, add it to TARGET_NAMES."
end

for _, line in ipairs(out) do
	print(line)
end

-- Returned for tooling (executors simply discard it).
return table.concat(out, "\n")
