local wezterm = require("wezterm")
local act = wezterm.action

local M = {}

M.key_table_name = "move_pane_side"
M.hint =
	" MOVE PANE: pane letter, then h/j/k/l = split that pane  |  Esc, then H/J/K/L = edge of whole tab  |  Esc again = cancel "

-- WezTerm pulls the moved pane out of its tab before checking the split fits. If the check
-- fails ("No space for split!") the pane ends up in no tab and can't be recovered, so run
-- the same checks first.
local function split_problem(tab_size, target, direction, top_level)
	local horizontal = direction == "Left" or direction == "Right"
	local dim
	if top_level then
		dim = horizontal and tab_size.cols or tab_size.rows
	elseif not target then
		return "the target pane isn't in its tab"
	elseif target.width > tab_size.cols or target.height > tab_size.rows then
		return string.format(
			"the target pane (%dx%d) is bigger than its tab (%dx%d)",
			target.width,
			target.height,
			tab_size.cols,
			tab_size.rows
		)
	else
		dim = horizontal and target.width or target.height
	end
	if dim < 3 then
		return string.format("only %d cells to split in that direction", dim)
	end
end

local function check_move(src, dst, direction, top_level)
	if not src:tab() then
		return "the pane being moved isn't in a tab"
	end
	local tab = dst:tab()
	if not tab then
		return "the target pane isn't in a tab"
	end
	local target
	for _, info in ipairs(tab:panes_with_info()) do
		if info.pane:pane_id() == dst:pane_id() then
			target = info
			break
		end
	end
	return split_problem(tab:get_size(), target, direction, top_level)
end

local function move_pane(window, src, dst, direction, top_level)
	if src:pane_id() == dst:pane_id() then
		wezterm.log_warn("move-pane: source and target are the same pane")
		return
	end
	local problem = check_move(src, dst, direction, top_level)
	if problem then
		wezterm.log_error("move-pane: refusing to move pane " .. src:pane_id() .. ": " .. problem)
		window:toast_notification("WezTerm", "Move cancelled: " .. problem, nil, 5000)
		return
	end
	-- wezterm doesn't expose the `--move-pane-id` param in the Lua API, so we have to call the CLI as a subprocess
	local flags = { Right = "--right", Left = "--left", Top = "--top", Bottom = "--bottom" }
	local args = {
		"wezterm",
		"cli",
		"split-pane",
		"--pane-id",
		tostring(dst:pane_id()),
		"--move-pane-id",
		tostring(src:pane_id()),
		flags[direction],
	}
	if top_level then
		table.insert(args, "--top-level")
	end
	-- the CLI talks back to this process, so don't block on it
	wezterm.background_child_process(args)
	-- follow the pane once the move has happened
	wezterm.time.call_after(0.3, function()
		local tab = src:tab()
		if tab then
			tab:activate()
		end
		src:activate()
	end)
end

local pending_src = nil

local function pick_side(direction, top_level)
	return wezterm.action_callback(function(window, pane)
		local src = pending_src
		pending_src = nil
		window:perform_action(act.PopKeyTable, pane)
		if src then
			move_pane(window, src, pane, direction, top_level)
		end
	end)
end

local function bind_both(key, direction, top_level)
	return {
		{ key = key, mods = "SHIFT", action = pick_side(direction, top_level) },
		{ key = key, mods = "NONE", action = pick_side(direction, top_level) },
	}
end

local sides = {
	{ key = "h", action = pick_side("Left", false) },
	{ key = "j", action = pick_side("Bottom", false) },
	{ key = "k", action = pick_side("Top", false) },
	{ key = "l", action = pick_side("Right", false) },
	{
		key = "Escape",
		action = wezterm.action_callback(function(window, pane)
			pending_src = nil
			window:perform_action(act.PopKeyTable, pane)
		end),
	},
}
for _, spec in ipairs({ { "H", "Left" }, { "J", "Bottom" }, { "K", "Top" }, { "L", "Right" } }) do
	for _, b in ipairs(bind_both(spec[1], spec[2], true)) do
		table.insert(sides, b)
	end
end
M.key_table = sides

local function show_targets(window, src)
	pending_src = src

	-- Not one_shot: Shift (for H/J/K/L) is an unmatched key and would pop the table
	-- before the letter arrives. pick_side/Escape pop it, or the timeout does.
	-- Fallback stays on so the normal tab-switching keys still work while picking.
	window:perform_action(
		act.ActivateKeyTable({
			name = M.key_table_name,
			one_shot = false,
			prevent_fallback = false,
			timeout_milliseconds = 10000,
		}),
		src
	)
	window:perform_action(act.PaneSelect({ mode = "Activate", alphabet = "asdfqwerzxcv" }), src)
end

M.action = wezterm.action_callback(function(window, pane)
	show_targets(window, pane)
end)

return M
