-- Initialize Configuration
local wezterm = require("wezterm")
local config = wezterm.config_builder()

--- Get the current operating system
-- @return "windows"| "linux" | "macos"
local function get_os()
	if wezterm.target_triple:match("windows") then
		return "windows"
	end
	if wezterm.target_triple:match("darwin") then
		return "macos"
	end
	if wezterm.target_triple:match("linux") then
		return "linux"
	end
	return "unknown"
end

local host_os = get_os()

--- Get background image path with error handling
local function get_background_image()
	local config_file = os.getenv("WEZTERM_CONFIG_FILE")
	if config_file then
		local bg_path = config_file:gsub("wezterm.lua", "bg-blurred.png")
		local f = io.open(bg_path, "r")
		if f then
			f:close()
			return bg_path
		end
	end
	return nil
end

-- Font Configuration
local emoji_font = "Noto Color Emoji"
config.font = wezterm.font_with_fallback({
	{
		family = "JetBrainsMono Nerd Font",
		weight = "Regular",
	},
	emoji_font,
})
config.font_size = host_os == "macos" and 12 or 10

-- Color Configuration
config.colors = require("colors")
config.force_reverse_video_cursor = true

-- Window Configuration
config.initial_rows = 45
config.initial_cols = 180
config.window_decorations = "TITLE | RESIZE"
config.window_background_image = get_background_image()
config.window_close_confirmation = "AlwaysPrompt"
config.win32_system_backdrop = "Acrylic"
config.adjust_window_size_when_changing_font_size = false

-- Performance Settings
config.max_fps = 144
config.animation_fps = 60
config.cursor_blink_rate = 250

-- Scrollback and Links
config.scrollback_lines = 10000
config.hyperlink_rules = wezterm.default_hyperlink_rules()

-- Tab Bar Configuration
config.enable_tab_bar = true
config.hide_tab_bar_if_only_one_tab = true
config.show_tab_index_in_tab_bar = false
config.use_fancy_tab_bar = false
config.colors.tab_bar = {
	background = config.colors.background,
	new_tab = { fg_color = config.colors.background, bg_color = config.colors.brights[6] },
	new_tab_hover = { fg_color = config.colors.background, bg_color = config.colors.foreground },
}

-- Tab Formatting
wezterm.on("format-tab-title", function(tab, _, _, _, hover)
	local background = config.colors.brights[1]
	local foreground = config.colors.foreground

	if tab.is_active then
		background = config.colors.brights[7]
		foreground = config.colors.background
	elseif hover then
		background = config.colors.brights[8]
		foreground = config.colors.background
	end

	local title = tostring(tab.tab_index + 1)

	-- Check if any pane is zoomed
	for _, pane in ipairs(tab.panes) do
		if pane.is_zoomed then
			title = title .. " 🔍"
			break
		end
	end

	return {
		{ Foreground = { Color = background } },
		{ Text = "█" },
		{ Background = { Color = background } },
		{ Foreground = { Color = foreground } },
		{ Text = title },
		{ Foreground = { Color = background } },
		{ Text = "█" },
	}
end)

-- Move a pane to another tab / elsewhere in its tab (leader+S): see move_pane.lua
local move_pane = require("move_pane")
config.key_tables = config.key_tables or {}
config.key_tables[move_pane.key_table_name] = move_pane.key_table

-- Right Status Bar: shows the move-pane hint while that key table is active, else a zoom marker.
config.status_update_interval = 250
wezterm.on("update-right-status", function(window, pane)
	local text = ""
	if window:active_key_table() == move_pane.key_table_name then
		text = move_pane.hint
	else
		local tab = pane:tab()
		if tab then
			for _, info in ipairs(tab:panes_with_info()) do
				if info.is_zoomed then
					text = " 🔍 ZOOMED "
					break
				end
			end
		end
	end
	window:set_right_status(wezterm.format({
		{ Background = { Color = config.colors.brights[7] } },
		{ Foreground = { Color = config.colors.background } },
		{ Text = text },
	}))
end)

-- Leader Key Configuration (like tmux)
config.leader = { key = "b", mods = "CTRL", timeout_milliseconds = 1000 }

-- Keybindings
config.keys = {
	-- Disable ALT+Enter to allow it to pass through to nvim
	{ key = "Enter", mods = "ALT", action = wezterm.action.DisableDefaultAssignment },

	-- Navigate panes: CTRL+B then h/j/k/l
	{ key = "h", mods = "LEADER", action = wezterm.action.ActivatePaneDirection("Left") },
	{ key = "j", mods = "LEADER", action = wezterm.action.ActivatePaneDirection("Down") },
	{ key = "k", mods = "LEADER", action = wezterm.action.ActivatePaneDirection("Up") },
	{ key = "l", mods = "LEADER", action = wezterm.action.ActivatePaneDirection("Right") },

	-- Split panes: CTRL+B then - or |
	{ key = "-", mods = "LEADER", action = wezterm.action.SplitVertical({ domain = "CurrentPaneDomain" }) },
	{ key = "|", mods = "LEADER|SHIFT", action = wezterm.action.SplitHorizontal({ domain = "CurrentPaneDomain" }) },

	-- Close pane: CTRL+B then x
	{ key = "x", mods = "LEADER", action = wezterm.action.CloseCurrentPane({ confirm = true }) },

	-- Resize panes: CTRL+B then H/J/K/L (shift held)
	{ key = "H", mods = "LEADER|SHIFT", action = wezterm.action.AdjustPaneSize({ "Left", 5 }) },
	{ key = "J", mods = "LEADER|SHIFT", action = wezterm.action.AdjustPaneSize({ "Down", 5 }) },
	{ key = "K", mods = "LEADER|SHIFT", action = wezterm.action.AdjustPaneSize({ "Up", 5 }) },
	{ key = "L", mods = "LEADER|SHIFT", action = wezterm.action.AdjustPaneSize({ "Right", 5 }) },

	-- Swap panes: CTRL+B then s
	{ key = "s", mods = "LEADER", action = wezterm.action.PaneSelect({ mode = "SwapWithActive" }) },

	-- Move pane into another tab (or elsewhere in this one): CTRL+B then S
	{ key = "S", mods = "LEADER|SHIFT", action = move_pane.action },

	-- Break pane out into its own tab: CTRL+B then !
	{
		key = "!",
		mods = "LEADER|SHIFT",
		action = wezterm.action_callback(function(_, pane)
			pane:move_to_new_tab():activate()
		end),
	},

	-- Launcher: CTRL+B then Space
	{ key = "Space", mods = "LEADER", action = wezterm.action.ShowLauncher },

	-- Send CTRL+B to terminal (for tools that use it): CTRL+B then b
	{ key = "b", mods = "LEADER|CTRL", action = wezterm.action.SendKey({ key = "b", mods = "CTRL" }) },

	-- Copy mode: CTRL+B then [
	{ key = "[", mods = "LEADER", action = wezterm.action.ActivateCopyMode },

	-- Zoom pane toggle: CTRL+B then z
	{ key = "z", mods = "LEADER", action = wezterm.action.TogglePaneZoomState },

	-- Edit scrollback buffer in $EDITOR
	{ key = "e", mods = "LEADER", action = wezterm.action.EmitEvent("trigger-vim-with-scrollback") },
}

for i = 1, 8 do
	-- CTRL+ALT + number to move to that position
	table.insert(config.keys, {
		key = tostring(i),
		mods = "CTRL|ALT",
		action = wezterm.action.MoveTab(i - 1),
	})
end

-- Wayland Configuration (Linux only)
if host_os == "linux" then
	local desktop = os.getenv("XDG_CURRENT_DESKTOP")
	config.enable_wayland = desktop ~= "Hyprland"
end

-- OS-Specific Overrides
if host_os == "windows" then
	local wsl_domains = wezterm.default_wsl_domains()
	for _, dom in ipairs(wsl_domains) do
		dom.default_cwd = "~"
	end
	config.wsl_domains = wsl_domains
	config.default_domain = "WSL:Ubuntu"
end

local io = require("io")
local os = require("os")

wezterm.on("trigger-vim-with-scrollback", function(window, pane)
	-- Retrieve the text from the pane
	local text = pane:get_lines_as_text(pane:get_dimensions().scrollback_rows)

	-- Create a temporary file to pass to vim
	local name = os.tmpname()
	local f = io.open(name, "w+")
	-- local editor = os.getenv("VISUAL") or os.getenv("EDITOR")
	f:write(text)
	f:flush()
	f:close()

	-- local editor = os.getenv("VISUAL") or os.getenv("EDITOR")

	-- Open a new window running vim and tell it to open the file
	window:perform_action(
		wezterm.action.SpawnCommandInNewTab({
			args = {
				os.getenv("SHELL"),
				"-c",
				'exec $VISUAL "' .. name .. '"',
			},
		}),
		pane
	)

	-- Wait "enough" time for vim to read the file before we remove it.
	-- The window creation and process spawn are asynchronous wrt. running
	-- this script and are not awaitable, so we just pick a number.
	--
	-- Note: We don't strictly need to remove this file, but it is nice
	-- to avoid cluttering up the temporary directory.
	wezterm.sleep_ms(1000)
	os.remove(name)
end)

return config
