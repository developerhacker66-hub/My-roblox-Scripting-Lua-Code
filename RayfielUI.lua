--[[
	RayfieldUI.lua  (executor build, mobile / Delta build)
	A self-contained, Rayfield-style interface that builds every instance from code.
	No asset ids, no loadstring, no dependencies. Works run as a bare chunk.

	BEHAVIOUR
	  * A floating "Rayfield" pill sits on screen and can be dragged anywhere.
	    A tap (under ~10px of travel) opens the window; a drag just moves the pill.
	  * Clicking the X ONLY hides the window. Nothing is destroyed, so tabs,
	    toggles, sliders and typed text all survive and are where you left them.

	MOBILE / DELTA NOTES
	  Android executors frequently sandbox UserInputService, so every input path
	  here runs on GuiObject signals (InputBegan / InputChanged / InputEnded /
	  Activated / TouchTap) which do not route through UserInputService at all.
	  Tap, drag, slider and toggle all work with a finger.

	WHERE IT GOES
	  Executor: run the script as-is (parents to gethui/CoreGui when available,
	  otherwise PlayerGui, so it survives respawn).
	  Studio:   paste into a LocalScript under StarterGui.

	API
	  local Window = Rayfield:CreateWindow({ Title = "Rayfield", Subtitle = "..." })
	  local Tab = Window:CreateTab("Main")
	  Tab:CreateSection("Group")
	  Tab:CreateLabel("text")
	  Tab:CreateButton("text", function() end)
	  Tab:CreateToggle("text", false, function(state) end)
	  Tab:CreateSlider("text", 0, 100, 50, 1, function(value) end)   -- :Set(v) / :Value()
	  Tab:CreateInput("placeholder", "text", function(text) end)     -- fires on Enter
	  Window:Open() / :Close() / :Toggle() / :SetTitle(str) / :Destroy()

	Everything is client-side. If a value has to change the server, fire a
	RemoteEvent from the callback and validate it there.
--]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local TOUCH = UserInputService.TouchEnabled

--// input constants ----------------------------------------------------------

local TAP_MAX_TRAVEL = 10 -- px of finger/cursor movement still counted as a tap
local TAP_MAX_TIME = 0.8 -- a "tap" held longer than this is not a tap
local TAP_DEBOUNCE = 0.25 -- guards the double fire (InputEnded then Activated)

--// player / gui -------------------------------------------------------------

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
	for _ = 1, 200 do
		task.wait(0.05)
		LocalPlayer = Players.LocalPlayer
		if LocalPlayer then
			break
		end
	end
end
if not LocalPlayer then
	warn("[Rayfield] LocalPlayer never appeared - run this on the client")
	return
end

local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
if not playerGui then
	for _ = 1, 200 do
		task.wait(0.05)
		playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
		if playerGui then
			break
		end
	end
end
if not playerGui then
	warn("[Rayfield] PlayerGui never appeared")
	return
end

--// font fallbacks, so a stripped-down Enum can never break the build ---------

local function pickFont(names, fallback)
	for _, name in ipairs(names) do
		local ok, font = pcall(function()
			return Enum.Font[name]
		end)
		if ok and font then
			return font
		end
	end
	return fallback
end

local FONT = pickFont({ "GothamMedium", "Gotham", "SourceSans" }, Enum.Font.SourceSans)
local FONT_BOLD = pickFont({ "GothamBold", "GothamSemibold", "SourceSansBold" }, Enum.Font.SourceSansBold)

local Theme = {
	Background = Color3.fromRGB(16, 16, 20),
	Header = Color3.fromRGB(22, 22, 28),
	Surface = Color3.fromRGB(28, 28, 35),
	SurfaceHover = Color3.fromRGB(38, 38, 47),
	Border = Color3.fromRGB(48, 48, 60),
	Accent = Color3.fromRGB(124, 92, 255),
	AccentSoft = Color3.fromRGB(70, 55, 130),
	Text = Color3.fromRGB(234, 234, 244),
	Muted = Color3.fromRGB(146, 146, 162),
	Danger = Color3.fromRGB(232, 76, 90),
}

--// helpers -----------------------------------------------------------------

local function create(class, props, children)
	local inst = Instance.new(class)
	local parent
	if props then
		parent = props.Parent
		for key, value in pairs(props) do
			if key ~= "Parent" then
				local ok = pcall(function()
					inst[key] = value
				end)
				if not ok then
					warn("[Rayfield] could not set " .. class .. "." .. tostring(key))
				end
			end
		end
	end
	if children then
		for _, child in ipairs(children) do
			child.Parent = inst
		end
	end
	inst.Parent = parent
	return inst
end

local function round(inst, radius)
	create("UICorner", { CornerRadius = UDim.new(0, radius), Parent = inst })
end

local function outline(inst, color, thickness, transparency)
	return create("UIStroke", {
		Color = color,
		Thickness = thickness or 1,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = inst,
	})
end

-- viewport, with a sane fallback: a bad viewport must never shove the UI to 0
local function viewportSize()
	local camera = workspace.CurrentCamera
	local size = camera and camera.ViewportSize
	if size and size.X and size.X > 100 and size.Y > 100 then
		return size
	end
	return Vector2.new(1280, 720)
end

local function clampToScreen(position, size)
	local view = viewportSize()
	return Vector2.new(
		math.clamp(position.X, 0, math.max(0, view.X - size.X)),
		math.clamp(position.Y, 0, math.max(0, view.Y - size.Y))
	)
end

local function isPress(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
end

local function isMove(input)
	return input.UserInputType == Enum.UserInputType.MouseMovement
		or input.UserInputType == Enum.UserInputType.Touch
end

local function flat(input)
	return Vector2.new(input.Position.X, input.Position.Y)
end

--[[
	Drag + tap on GuiObject signals only.
	Returns a cleanup function. `onTap` fires once per genuine tap.
]]
local function makeDraggable(frame, handle, onTap)
	local conns = {}
	local dragging = false
	local moved = 0
	local beganAt = 0
	local lastPos
	local startOffset = Vector2.new()
	local lastTap = 0

	local function track(signal, fn)
		local conn = signal:Connect(fn)
		conns[#conns + 1] = conn
		return conn
	end

	local function tryTap()
		if not onTap then
			return
		end
		local elapsed = os.clock() - beganAt
		if moved > TAP_MAX_TRAVEL or elapsed > TAP_MAX_TIME then
			return
		end
		local now = os.clock()
		if now - lastTap < TAP_DEBOUNCE then
			return
		end
		lastTap = now
		onTap()
	end

	track(handle.InputBegan, function(input)
		if not isPress(input) then
			return
		end
		dragging = true
		moved = 0
		beganAt = os.clock()
		lastPos = flat(input)
		startOffset = lastPos - Vector2.new(frame.AbsolutePosition.X, frame.AbsolutePosition.Y)
	end)

	track(handle.InputChanged, function(input)
		if not dragging or not isMove(input) then
			return
		end
		local pos = flat(input)
		if lastPos then
			local delta = (pos - lastPos).Magnitude
			-- small deadzone: finger jitter must not turn a tap into a drag
			if delta > 0.5 then
				moved += delta
			end
		end
		lastPos = pos
		local target = clampToScreen(pos - startOffset, frame.AbsoluteSize)
		frame.Position = UDim2.fromOffset(target.X, target.Y)
	end)

	track(handle.InputEnded, function(input)
		if not isPress(input) or not dragging then
			return
		end
		dragging = false
		lastPos = nil
		tryTap()
	end)

	-- safety nets: if InputEnded was swallowed, these still deliver the tap.
	-- The debounce makes it impossible for both to toggle.
	track(handle.Activated, function()
		if not dragging then
			tryTap()
		end
	end)
	if handle:IsA("GuiObject") then
		track(handle.TouchTap, function()
			tryTap()
		end)
	end

	return function()
		for _, conn in ipairs(conns) do
			pcall(function()
				conn:Disconnect()
			end)
		end
		table.clear(conns)
	end
end

--// screen gui ---------------------------------------------------------------

local function resolveParent()
	if gethui and type(gethui) == "function" then
		local ok, handle = pcall(gethui)
		if ok and handle then
			return handle, "gethui"
		end
	end

	if syn and type(syn) == "table" and type(syn.protect_gui) == "function" then
		return playerGui, "playerGui+protect"
	end

	if RunService:IsStudio() then
		return playerGui, "gui"
	end

	local ok, coreGui = pcall(function()
		return game:GetService("CoreGui")
	end)
	if ok and coreGui then
		return coreGui, "core"
	end

	return playerGui, "gui"
end

local buildOk, buildErr = xpcall(function()
	--
end, function(err)
	return err
end)
assert(buildOk, buildErr)

local parentTarget, parentKind = resolveParent()

if parentTarget then
	local ok, children = pcall(function()
		return parentTarget:GetChildren()
	end)
	if ok and children then
		for _, existing in ipairs(children) do
			if existing.Name == "RayfieldUI" and existing:IsA("ScreenGui") then
				pcall(function()
					existing:Destroy()
				end)
			end
		end
	end
end

local screenGui = create("ScreenGui", {
	Name = "RayfieldUI",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Global,
	DisplayOrder = 2147483000,
})

do
	local attached = false
	if parentTarget then
		attached = pcall(function()
			if syn and type(syn) == "table" and type(syn.protect_gui) == "function" then
				syn.protect_gui(screenGui)
			end
			screenGui.Parent = parentTarget
		end) and screenGui.Parent == parentTarget
	end
	if not attached then
		pcall(function()
			screenGui.Parent = playerGui
		end)
		parentKind = "gui"
	end
	if not screenGui.Parent then
		warn("[Rayfield] could not attach the UI to any parent - nothing will be visible")
		return
	end
end

local Rayfield = {}
Rayfield.Theme = Theme
_G.Rayfield = Rayfield
if getgenv and type(getgenv) == "function" then
	pcall(function()
		getgenv().Rayfield = Rayfield
	end)
end

--// window -------------------------------------------------------------------

function Rayfield:CreateWindow(options)
	options = options or {}

	local window = {}
	local title = options.Title or "Rayfield"
	local subtitle = options.Subtitle or "v1.0"
	local destroyed = false
	local closeToken = 0

	-- fit the window inside the screen (phones are narrow)
	local view = viewportSize()
	local winW = math.min(560, math.max(280, math.floor(view.X) - 24))
	local winH = math.min(360, math.max(200, math.floor(view.Y) - 96))
	local pillW = math.min(140, math.max(96, math.floor(view.X) - 40))

	-- floating pill: lives as long as the window, never destroyed by the X
	local pill = create("TextButton", {
		Name = "FloatingToggle",
		Size = UDim2.fromOffset(pillW, 36),
		Position = UDim2.new(0, 16, 0.5, -18),
		BackgroundColor3 = Theme.Header,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Active = true,
		ZIndex = 500,
		Parent = screenGui,
	})
	round(pill, 10)
	local pillStroke = outline(pill, Theme.Accent, 1, 0.4)

	create("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = FONT_BOLD,
		Text = "\u{25C8}  Rayfield",
		TextColor3 = Theme.Text,
		TextSize = 14,
		Active = false,
		ZIndex = 501,
		Parent = pill,
	})
	create("Frame", {
		Size = UDim2.fromOffset(6, 6),
		Position = UDim2.new(1, -14, 0, 10),
		BackgroundColor3 = Theme.Accent,
		BorderSizePixel = 0,
		ZIndex = 501,
		Parent = pill,
	}, { create("UICorner", { CornerRadius = UDim.new(1, 0) }) })

	-- main window
	local main = create("Frame", {
		Name = "Window",
		Size = UDim2.fromOffset(winW, winH),
		Position = UDim2.new(0.5, -math.floor(winW / 2), 0.5, -math.floor(winH / 2)),
		BackgroundColor3 = Theme.Background,
		BorderSizePixel = 0,
		Visible = false,
		Active = true,
		ZIndex = 100,
		Parent = screenGui,
	})
	round(main, 12)
	outline(main, Theme.Border, 1)

	local scale = create("UIScale", { Scale = 0.92, Parent = main })

	local header = create("Frame", {
		Size = UDim2.new(1, 0, 0, 42),
		BackgroundColor3 = Theme.Header,
		BorderSizePixel = 0,
		ZIndex = 101,
		Parent = main,
	})
	round(header, 12)
	create("Frame", {
		Size = UDim2.new(1, 0, 0, 12),
		Position = UDim2.new(0, 0, 1, -12),
		BackgroundColor3 = Theme.Header,
		BorderSizePixel = 0,
		ZIndex = 101,
		Parent = header,
	})

	local titleLabel = create("TextLabel", {
		Size = UDim2.new(1, -96, 1, 0),
		Position = UDim2.fromOffset(16, 0),
		BackgroundTransparency = 1,
		Font = FONT_BOLD,
		Text = title,
		TextColor3 = Theme.Text,
		TextSize = 15,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextXAlignment = Enum.TextXAlignment.Left,
		Active = false,
		ZIndex = 102,
		Parent = header,
	})

	create("TextLabel", {
		Size = UDim2.new(1, -16, 1, 0),
		Position = UDim2.fromOffset(16, 0),
		BackgroundTransparency = 1,
		Font = FONT,
		Text = subtitle,
		TextColor3 = Theme.Muted,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Right,
		Active = false,
		ZIndex = 102,
		Parent = header,
	})

	-- drag area: header minus the close button, so tapping X never drags
	local dragArea = create("TextButton", {
		Size = UDim2.new(1, -50, 1, 0),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		Active = true,
		ZIndex = 101,
		Parent = header,
	})

	local closeButton = create("TextButton", {
		Name = "CloseButton",
		Size = UDim2.fromOffset(30, 30),
		Position = UDim2.new(1, -38, 0, 6),
		BackgroundColor3 = Theme.Surface,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = FONT_BOLD,
		Text = "\u{2715}",
		TextColor3 = Theme.Muted,
		TextSize = 14,
		Active = true,
		ZIndex = 103,
		Parent = header,
	})
	round(closeButton, 8)
	closeButton.MouseEnter:Connect(function()
		closeButton.BackgroundColor3 = Theme.Danger
		closeButton.TextColor3 = Theme.Text
	end)
	closeButton.MouseLeave:Connect(function()
		closeButton.BackgroundColor3 = Theme.Surface
		closeButton.TextColor3 = Theme.Muted
	end)
  	-- tabs: rail on wide screens, kept narrow on phones
	local railW = math.min(140, math.max(96, math.floor(winW * 0.28)))

	local tabBar = create("ScrollingFrame", {
		Size = UDim2.new(0, railW, 1, -54),
		Position = UDim2.fromOffset(8, 50),
		BackgroundColor3 = Theme.Header,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = Theme.Border,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 101,
		Parent = main,
	}, {
		create("UICorner", { CornerRadius = UDim.new(0, 10) }),
		create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
		create("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }),
	})
	tabBar.UIListLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center

	local content = create("Frame", {
		Size = UDim2.new(1, -(railW + 20), 1, -54),
		Position = UDim2.fromOffset(railW + 12, 50),
		BackgroundColor3 = Theme.Surface,
		BorderSizePixel = 0,
		ZIndex = 101,
		Parent = main,
	})
	round(content, 10)

	local pages = {}
	local order = 0
	local activeTabButton

	local function setTab(tabButton)
		if activeTabButton == tabButton then
			return
		end
		if activeTabButton then
			activeTabButton.BackgroundColor3 = Theme.Header
			activeTabButton.TextColor3 = Theme.Muted
		end
		activeTabButton = tabButton
		tabButton.BackgroundColor3 = Theme.Surface
		tabButton.TextColor3 = Theme.Text
		for id, page in pairs(pages) do
			page.Visible = id == tabButton
		end
	end

	-- open / close
	local function open()
		if destroyed or main.Visible then
			return
		end
		closeToken += 1
		pillStroke.Transparency = 0.75
		local pos = Vector2.new(main.AbsolutePosition.X, main.AbsolutePosition.Y)
		pos = clampToScreen(pos, main.AbsoluteSize)
		main.Position = UDim2.fromOffset(pos.X, pos.Y)
		main.Visible = true
		scale.Scale = 0.92
		TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Scale = 1,
		}):Play()
	end

	local function close()
		if destroyed or not main.Visible then
			return
		end
		closeToken += 1
		local token = closeToken
		pillStroke.Transparency = 0.4
		local tween = TweenService:Create(scale, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Scale = 0.92,
		})
		tween.Completed:Once(function()
			if token == closeToken and main.Visible then
				main.Visible = false
			end
		end)
		tween:Play()
	end

	local function toggle()
		if main.Visible then
			close()
		else
			open()
		end
	end

	closeButton.MouseButton1Click:Connect(close)

	-- the pill's tap comes from the drag distance only: one code path
	local disconnectPill = makeDraggable(pill, pill, toggle)
	local disconnectWindow = makeDraggable(main, dragArea)

	-- public API
	window.Frame = main

	function window:SetTitle(value)
		title = tostring(value)
		titleLabel.Text = title
	end

	function window:CreateTab(name)
		order += 1
		local orderIndex = order
		local tabButton = create("TextButton", {
			Size = UDim2.new(1, -12, 0, 30),
			LayoutOrder = orderIndex,
			BackgroundColor3 = Theme.Header,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Font = FONT,
			Text = tostring(name),
			TextColor3 = Theme.Muted,
			TextSize = 13,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextXAlignment = Enum.TextXAlignment.Left,
			Active = true,
			ZIndex = 101,
			Parent = tabBar,
		}, { create("UICorner", { CornerRadius = UDim.new(0, 8) }) })
		create("UIPadding", { PaddingLeft = UDim.new(0, 12), Parent = tabButton })

		local page = create("ScrollingFrame", {
			Size = UDim2.new(1, -16, 1, -16),
			Position = UDim2.fromOffset(8, 8),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Visible = false,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = Theme.Border,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ZIndex = 101,
			Parent = content,
		}, {
			create("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
		})
		pages[tabButton] = page

		tabButton.MouseButton1Click:Connect(function()
			setTab(tabButton)
		end)

		if not activeTabButton then
			setTab(tabButton)
		end

		local tab = {}

		local function elementOrder()
			order += 1
			return order
		end

		function tab:CreateSection(text)
			local section = create("Frame", {
				Size = UDim2.new(1, 0, 0, 24),
				BackgroundTransparency = 1,
				LayoutOrder = elementOrder(),
				Parent = page,
			})
			create("TextLabel", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Font = FONT_BOLD,
				Text = string.upper(tostring(text)),
				TextColor3 = Theme.Accent,
				TextSize = 11,
				TextXAlignment = Enum.TextXAlignment.Left,
				Active = false,
				Parent = section,
			})
			return section
		end

		function tab:CreateLabel(text)
			return create("TextLabel", {
				Size = UDim2.new(1, 0, 0, 20),
				BackgroundTransparency = 1,
				Font = FONT,
				Text = tostring(text),
				TextColor3 = Theme.Muted,
				TextSize = 13,
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top,
				AutomaticSize = Enum.AutomaticSize.Y,
				LayoutOrder = elementOrder(),
				Active = false,
				Parent = page,
			})
		end

		function tab:CreateButton(text, callback)
			local button = create("TextButton", {
				Size = UDim2.new(1, 0, 0, 34),
				BackgroundColor3 = Theme.Header,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				Font = FONT,
				Text = tostring(text),
				TextColor3 = Theme.Text,
				TextSize = 13,
				LayoutOrder = elementOrder(),
				Active = true,
				Parent = page,
			})
			round(button, 8)
			outline(button, Theme.Border, 1, 0.4)
			button.MouseEnter:Connect(function()
				TweenService:Create(button, TweenInfo.new(0.12), { BackgroundColor3 = Theme.SurfaceHover }):Play()
			end)
			button.MouseLeave:Connect(function()
				TweenService:Create(button, TweenInfo.new(0.12), { BackgroundColor3 = Theme.Header }):Play()
			end)
			button.MouseButton1Click:Connect(function()
				if callback then
					task.spawn(callback)
				end
			end)
			return button
		end

		function tab:CreateToggle(text, default, callback)
			local state = default and true or false
			local row = create("Frame", {
				Size = UDim2.new(1, 0, 0, 34),
				BackgroundColor3 = Theme.Header,
				BorderSizePixel = 0,
				LayoutOrder = elementOrder(),
				Parent = page,
			})
			round(row, 8)
			create("TextLabel", {
				Size = UDim2.new(1, -60, 1, 0),
				Position = UDim2.fromOffset(12, 0),
				BackgroundTransparency = 1,
				Font = FONT,
				Text = tostring(text),
				TextColor3 = Theme.Text,
				TextSize = 13,
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextXAlignment = Enum.TextXAlignment.Left,
				Active = false,
				Parent = row,
			})

			local backdrop = create("Frame", {
				Size = UDim2.fromOffset(38, 20),
				Position = UDim2.new(1, -50, 0.5, -10),
				BackgroundColor3 = Theme.SurfaceHover,
				BorderSizePixel = 0,
				Parent = row,
			}, { create("UICorner", { CornerRadius = UDim.new(1, 0) }) })

			local knob = create("Frame", {
				Size = UDim2.fromOffset(14, 14),
				Position = UDim2.fromOffset(3, 3),
				BackgroundColor3 = Theme.Text,
				BorderSizePixel = 0,
				Parent = backdrop,
			}, { create("UICorner", { CornerRadius = UDim.new(1, 0) }) })

			-- covers the whole row so a finger anywhere on it flips the toggle
			local button = create("TextButton", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Text = "",
				Active = true,
				Parent = row,
			})

			local function apply(animate)
				local info = TweenInfo.new(animate and 0.14 or 0, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
				TweenService:Create(backdrop, info, {
					BackgroundColor3 = state and Theme.Accent or Theme.SurfaceHover,
				}):Play()
				TweenService:Create(knob, info, {
					Position = state and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3),
				}):Play()
			end

			apply(false)

			function button.Set(value, fire)
				state = value and true or false
				apply(true)
				if fire and callback then
					task.spawn(callback, state)
				end
			end

			function button.Value()
				return state
			end

			-- Activated covers finger and mouse; debounced against the click
			local flipped = 0
			button.Activated:Connect(function()
				local now = os.clock()
				if now - flipped < 0.15 then
					return
				end
				flipped = now
				button.Set(not state, true)
			end)

			return button
		end

		function tab:CreateSlider(text, min, max, default, step, callback)
			min = tonumber(min) or 0
			max = tonumber(max) or 100
			if max <= min then
				max = min + 1
			end
			step = tonumber(step) or 1
			if step <= 0 then
				step = (max - min) / 100
			end
			local value = math.clamp(tonumber(default) or min, min, max)

			local row = create("Frame", {
				Size = UDim2.new(1, 0, 0, 50),
				BackgroundColor3 = Theme.Header,
				BorderSizePixel = 0,
				LayoutOrder = elementOrder(),
				Parent = page,
			})
			round(row, 8)

			create("TextLabel", {
				Size = UDim2.new(1, -64, 0, 22),
				Position = UDim2.fromOffset(12, 4),
				BackgroundTransparency = 1,
				Font = FONT,
				Text = tostring(text),
				TextColor3 = Theme.Text,
				TextSize = 13,
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextXAlignment = Enum.TextXAlignment.Left,
				Active = false,
				Parent = row,
			})

			local valueLabel = create("TextLabel", {
				Size = UDim2.fromOffset(48, 22),
				Position = UDim2.new(1, -60, 0, 4),
				BackgroundTransparency = 1,
				Font = FONT,
				Text = tostring(value),
				TextColor3 = Theme.Muted,
				TextSize = 13,
				TextXAlignment = Enum.TextXAlignment.Right,
				Active = false,
				Parent = row,
			})

			-- taller hit box than the visible track, so a finger can grab it
			local bar = create("TextButton", {
				Size = UDim2.new(1, -24, 0, 22),
				Position = UDim2.fromOffset(12, 26),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Text = "",
				AutoButtonColor = false,
				Active = true,
				Parent = row,
			})

			local track = create("Frame", {
				Size = UDim2.new(1, 0, 0, 5),
				Position = UDim2.new(0, 0, 0.5, -2),
				BackgroundColor3 = Theme.SurfaceHover,
				BorderSizePixel = 0,
				Parent = bar,
			})
			round(track, 3)

			local fill = create("Frame", {
				Size = UDim2.fromScale(0, 1),
				BackgroundColor3 = Theme.Accent,
				BorderSizePixel = 0,
				Parent = track,
			}, { create("UICorner", { CornerRadius = UDim.new(1, 0) }) })

			local dragging = false
			local api = {}

			local function render()
				local alpha = (max > min) and ((value - min) / (max - min)) or 0
				fill.Size = UDim2.fromScale(math.clamp(alpha, 0, 1), 1)
				valueLabel.Text = tostring(value)
			end

			local function commit(positionX)
				local width = track.AbsoluteSize.X
				if width <= 0 then
					return
				end
				local alpha = math.clamp((positionX - track.AbsolutePosition.X) / width, 0, 1)
				local raw = min + (max - min) * alpha
				value = math.clamp(math.floor(raw / step + 0.5) * step, min, max)
				render()
				if callback then
					callback(value)
				end
			end

			bar.InputBegan:Connect(function(input)
				if isPress(input) then
					dragging = true
					commit(input.Position.X)
				end
			end)
			bar.InputChanged:Connect(function(input)
				if dragging and isMove(input) then
					commit(input.Position.X)
				end
			end)
			bar.InputEnded:Connect(function(input)
				if isPress(input) then
					dragging = false
				end
			end)

			render()

			function api.Set(v, fire)
				value = math.clamp(tonumber(v) or min, min, max)
				render()
				if fire and callback then
					task.spawn(callback, value)
				end
			end

			function api.Value()
				return value
			end

			return api
		end

		function tab:CreateInput(placeholder, text, callback)
			local row = create("Frame", {
				Size = UDim2.new(1, 0, 0, 52),
				BackgroundTransparency = 1,
				LayoutOrder = elementOrder(),
				Parent = page,
			})
			create("TextLabel", {
				Size = UDim2.new(1, 0, 0, 18),
				BackgroundTransparency = 1,
				Font = FONT,
				Text = tostring(text),
				TextColor3 = Theme.Text,
				TextSize = 13,
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextXAlignment = Enum.TextXAlignment.Left,
				Active = false,
				Parent = row,
			})
			local box = create("TextBox", {
				Size = UDim2.new(1, 0, 0, 28),
				Position = UDim2.fromOffset(0, 20),
				BackgroundColor3 = Theme.Header,
				BorderSizePixel = 0,
				Font = FONT,
				PlaceholderText = tostring(placeholder),
				PlaceholderColor3 = Theme.Muted,
				Text = "",
				TextColor3 = Theme.Text,
				TextSize = 13,
				TextXAlignment = Enum.TextXAlignment.Left,
				ClearTextOnFocus = false,
				Active = true,
				Parent = row,
			})
			round(box, 8)
			create("UIPadding", { PaddingLeft = UDim.new(0, 10), Parent = box })
			local stroke = outline(box, Theme.Border, 1, 0.4)

			local function submit()
				if not callback then
					return
				end
				local submitted = box.Text
				task.spawn(callback, submitted)
			end

			box.Focused:Connect(function()
				stroke.Color = Theme.Accent
				stroke.Transparency = 0
			end)
			box.FocusLost:Connect(function(enterPressed)
				stroke.Color = Theme.Border
				stroke.Transparency = 0.4
				if enterPressed then
					submit()
				end
			end)
			box:GetPropertyChangedSignal("Text"):Connect(function()
				if box.Text:sub(-1) == "\n" then
					box.Text = box.Text:sub(1, -2)
					submit()
				end
			end)
			return box
		end

		return tab
	end

	function window:Open()
		open()
	end

	function window:Close()
		close()
	end

	function window:Toggle()
		toggle()
	end

	function window:Destroy()
		if destroyed then
			return
		end
		destroyed = true
		disconnectPill()
		disconnectWindow()
		if screenGui and screenGui.Parent then
			screenGui:Destroy()
		end
		if _G.Rayfield == Rayfield then
			_G.Rayfield = nil
		end
	end

	return window
end

--// build, with a real error if anything in here throws -----------------------

local ok, err = xpcall(function()
	local Window = Rayfield:CreateWindow({ Title = "Rayfield", Subtitle = "rebuilt" })

	local Main = Window:CreateTab("Main")
	Main:CreateSection("Interface")
	Main:CreateLabel("Tap the Rayfield pill to open. The X only hides it - nothing is destroyed, so state survives.")
	Main:CreateToggle("Example toggle", true, function(state)
		print("toggle:", state)
	end)
	Main:CreateSlider("Example slider", 0, 100, 35, 1, function(value)
		print("slider:", value)
	end)
	Main:CreateInput("type here...", "Example input (Enter to submit)", function(text)
		print("input:", text)
	end)
	Main:CreateButton("Close the window", function()
		Window:Close()
	end)

	local Settings = Window:CreateTab("Settings")
	Settings:CreateSection("Window")
	Settings:CreateLabel("Tabs, toggles, sliders and text all stay exactly as you left them when you reopen.")
	Settings:CreateButton("Destroy UI completely", function()
		Window:Destroy()
	end)

	Window:Open()
end, debug.traceback)

if not ok then
	warn("[Rayfield] build failed:\n" .. tostring(err))
	return
end

print(("[Rayfield] loaded (parent: %s, touch: %s)"):format(parentKind, tostring(TOUCH)))
