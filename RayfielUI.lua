--[[
	RayfieldUI.lua  (executor build, mobile / Delta build)
	A self-contained, Rayfield-style interface that builds every instance from code.
	No asset ids, no loadstring, no dependencies. Works run as a bare chunk.

	BEHAVIOUR
	  * A floating "Rayfield" pill sits on screen and can be dragged anywhere.
	    A tap (under ~10px of travel) opens the window; a drag just moves the pill.
	  * Clicking the X ONLY hides the window. Nothing is destroyed, so tabs,
	    toggles, sliders and typed text all survive and are where you left them.

	MOTION
	  * Dragging is delta-based and applied straight from the move event: the
	    frame sits exactly under the finger on every sample, with no easing lag.
	    Nothing is placed from an absolute input coordinate, so there is no
	    drift and no jump on the first pixel of a drag.

	CLIPPING
	  * The content panel clips to its own rounded corners, every row is inset
	    from the edges, and a ScrollingFrame's scrollbar can no longer eat the
	    right edge of a control.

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

--// input / motion constants -------------------------------------------------

local TAP_MAX_TRAVEL = 10 -- px of net travel that still counts as a tap
local TAP_MAX_TIME = 0.8 -- a "tap" held longer than this is not a tap
local TAP_DEBOUNCE = 0.25 -- guards the double fire (InputEnded then Activated)
local DRAG_DIRECT = true -- apply drag immediately, never lerp toward the finger
local DRAG_SETTLE = 0.12 -- s to wait before the grab feedback settles back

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

-- one tween helper so every animation in here uses the same easing rules
local function fade(inst, info, color)
	if color then
		TweenService:Create(inst, info, { BackgroundColor3 = color }):Play()
	end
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

	WHY IT IS WRITTEN THIS WAY (mobile)
	  A lerp was the thing making this feel bad. It put the frame permanently
	  one frame behind the finger, which reads as rubber-banding, and it needed
	  RenderStepped, which some Android executors sandbox. Now the position is
	  applied straight from the move event: the frame is exactly under the
	  finger on every sample, with no easing lag and no render-step dependency.

	  Nothing is placed from an absolute coordinate either. The grab records the
	  frame's position once, then every move is that origin plus the finger
	  delta - so there is no drift and no jump on the first pixel of movement.

	  At an edge the delta is clipped and the origin is re-anchored, so pushing
	  past the screen edge does not build up slack that snaps back later.
]]
local function makeDraggable(frame, handle, onTap, onGrabChange)
	local conns = {}
	local dragging = false
	local moved = 0
	local beganAt = 0
	local grabPoint
	local origin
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
		if moved > TAP_MAX_TRAVEL or (os.clock() - beganAt) > TAP_MAX_TIME then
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
		grabPoint = flat(input)
		origin = Vector2.new(frame.AbsolutePosition.X, frame.AbsolutePosition.Y)
		if onGrabChange then
			onGrabChange(true)
		end
	end)

	track(handle.InputChanged, function(input)
		if not dragging or not isMove(input) or not origin then
			return
		end

		local pos = flat(input)
		local delta = pos - grabPoint
		moved = delta.Magnitude

		local desired = origin + delta
		local limit = Vector2.new(math.max(0, viewportSize().X - frame.AbsoluteSize.X), math.max(0, viewportSize().Y - frame.AbsoluteSize.Y))
		local clamped = Vector2.new(math.clamp(desired.X, 0, limit.X), math.clamp(desired.Y, 0, limit.Y))

		-- re-anchor at the edge so slack never accumulates
		if clamped ~= desired then
			origin = origin + (clamped - desired)
		end

		frame.Position = UDim2.fromOffset(math.floor(clamped.X), math.floor(clamped.Y))
	end)

	local function release()
		if not dragging then
			return
		end
		dragging = false
		origin = nil
		grabPoint = nil
		if onGrabChange then
			onGrabChange(false)
		end
		tryTap()
	end

	track(handle.InputEnded, function(input)
		if isPress(input) then
			release()
		end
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
		dragging = false
		origin = nil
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

	local view = viewportSize()
	-- floor the width so the tab rail plus a usable panel still fit on a phone
	local winW = math.min(560, math.max(300, math.floor(view.X) - 24))
	local winH = math.min(360, math.max(220, math.floor(view.Y) - 96))
	local pillW = math.min(140, math.max(100, math.floor(view.X) - 40))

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
	create("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), Parent = pill })

	create("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = FONT_BOLD,
		Text = "\u{25C8}  Rayfield",
		TextColor3 = Theme.Text,
		TextSize = 14,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Active = false,
		ZIndex = 501,
		Parent = pill,
	})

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
	local mainStroke = outline(main, Theme.Border, 1)

	local scale = create("UIScale", { Scale = 0.92, Parent = main })

	local header = create("Frame", {
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundColor3 = Theme.Header,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 101,
		Parent = main,
	})
	round(header, 12)

	local titleLabel = create("TextLabel", {
		Size = UDim2.new(1, -128, 0, 18),
		Position = UDim2.fromOffset(16, 7),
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

	-- subtitle keeps its own box so it can never run under the close button
	local subtitleLabel = create("TextLabel", {
		Size = UDim2.new(1, -128, 0, 14),
		Position = UDim2.fromOffset(16, 24),
		BackgroundTransparency = 1,
		Font = FONT,
		Text = subtitle,
		TextColor3 = Theme.Muted,
		TextSize = 12,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextXAlignment = Enum.TextXAlignment.Left,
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
		Position = UDim2.new(1, -38, 0, 7),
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
	local hoverInfo = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	closeButton.MouseEnter:Connect(function()
		fade(closeButton, hoverInfo, Theme.Danger)
		TweenService:Create(closeButton, hoverInfo, { TextColor3 = Theme.Text }):Play()
	end)
	closeButton.MouseLeave:Connect(function()
		fade(closeButton, hoverInfo, Theme.Surface)
		TweenService:Create(closeButton, hoverInfo, { TextColor3 = Theme.Muted }):Play()
	end)
		-- tabs: rail on wide screens, kept narrow on phones
	local railW = math.min(148, math.max(92, math.floor(winW * 0.3)))

	local tabBar = create("ScrollingFrame", {
		Size = UDim2.new(0, railW, 1, -56),
		Position = UDim2.fromOffset(8, 50),
		BackgroundColor3 = Theme.Header,
		BorderSizePixel = 0,
		ClipsDescendants = true,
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
		create("UIPadding", {
			PaddingTop = UDim.new(0, 6),
			PaddingBottom = UDim.new(0, 8),
			PaddingLeft = UDim.new(0, 4),
			PaddingRight = UDim.new(0, 7),
		}),
	})
	tabBar.UIListLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center

	local content = create("Frame", {
		Size = UDim2.new(1, -(railW + 20), 1, -56),
		Position = UDim2.fromOffset(railW + 12, 50),
		BackgroundColor3 = Theme.Surface,
		BorderSizePixel = 0,
		-- clip to the rounded panel so no row can bleed over its edge
		ClipsDescendants = true,
		ZIndex = 101,
		Parent = main,
	})
	round(content, 10)

	-- keep the layout correct when the viewport changes or the device rotates
	local winW, winH = winW, winH
	local function applyMetrics()
		local v = viewportSize()
		winW = math.min(560, math.max(300, math.floor(v.X) - 24))
		winH = math.min(360, math.max(220, math.floor(v.Y) - 96))
		railW = math.min(148, math.max(92, math.floor(winW * 0.3)))
		main.Size = UDim2.fromOffset(winW, winH)
		tabBar.Size = UDim2.new(0, railW, 1, -56)
		content.Position = UDim2.fromOffset(railW + 12, 50)
		content.Size = UDim2.new(1, -(railW + 20), 1, -56)
	end

	local pages = {}
	local order = 0
	local activeTabButton
	local tabInfo = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	local pushInfo = TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

	local function setTab(tabButton)
		if activeTabButton == tabButton then
			return
		end
		if activeTabButton then
			fade(activeTabButton, tabInfo, Theme.Header)
			TweenService:Create(activeTabButton, tabInfo, { TextColor3 = Theme.Muted }):Play()
		end
		activeTabButton = tabButton
		fade(tabButton, tabInfo, Theme.Surface)
		TweenService:Create(tabButton, tabInfo, { TextColor3 = Theme.Text }):Play()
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

		-- Resizing on open is what used to make the window teleport: the stored
		-- Position is centred (0.5 scale), so a new Size moved the frame under
		-- itself. Hold the centre, resize, then re-place from the held centre.
		local before = Vector2.new(main.AbsolutePosition.X, main.AbsolutePosition.Y)
		local centre = before + Vector2.new(main.AbsoluteSize.X, main.AbsoluteSize.Y) / 2

		applyMetrics()

		local view = viewportSize()
		local pos
		if before.X < 0 or before.Y < 0 then
			-- never placed or left off-screen: centre it cleanly
			pos = (view - Vector2.new(winW, winH)) / 2
		else
			pos = centre - Vector2.new(winW, winH) / 2
		end
		pos = clampToScreen(pos, Vector2.new(winW, winH))
		main.Position = UDim2.fromOffset(math.floor(pos.X), math.floor(pos.Y))

		main.Visible = true
		scale.Scale = 0.94
		mainStroke.Transparency = 1
		pillStroke.Transparency = 0.8
		TweenService:Create(scale, TweenInfo.new(0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
			Scale = 1,
		}):Play()
		TweenService:Create(mainStroke, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Transparency = 0,
		}):Play()
	end

	local function close()
		if destroyed or not main.Visible then
			return
		end
		closeToken += 1
		local token = closeToken
		pillStroke.Transparency = 0.4
		local tween = TweenService:Create(scale, TweenInfo.new(0.16, Enum.EasingStyle.Quint, Enum.EasingDirection.In), {
			Scale = 0.95,
		})
		TweenService:Create(mainStroke, TweenInfo.new(0.16), { Transparency = 1 }):Play()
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

	-- grab feedback: the stroke brightens while held, nothing moves by itself
	local function pillGrab(held)
		TweenService:Create(pillStroke, TweenInfo.new(0.15), {
			Transparency = held and 0.1 or 0.4,
			Thickness = held and 2 or 1,
		}):Play()
	end
	local function windowGrab(held)
		TweenService:Create(mainStroke, TweenInfo.new(0.15), {
			Color = held and Theme.Accent or Theme.Border,
			Transparency = held and 0.35 or 0,
		}):Play()
	end

	-- the pill's tap comes from the drag distance only: one code path
	local disconnectPill = makeDraggable(pill, pill, toggle, pillGrab)
	local disconnectWindow = makeDraggable(main, dragArea, nil, windowGrab)

	-- public API
	window.Frame = main

	function window:SetTitle(value)
		title = tostring(value)
		titleLabel.Text = title
	end

	function window:SetSubtitle(value)
		subtitle = tostring(value)
		subtitleLabel.Text = value
	end

	function window:CreateTab(name)
		order += 1
		local orderIndex = order
		local tabButton = create("TextButton", {
			Size = UDim2.new(1, 0, 0, 32),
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
		}, {
			create("UICorner", { CornerRadius = UDim.new(0, 8) }),
			create("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 6) }),
		})

		local page = create("ScrollingFrame", {
			Size = UDim2.new(1, -18, 1, -18),
			Position = UDim2.fromOffset(9, 9),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Visible = false,
			ClipsDescendants = true,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = Theme.Border,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ZIndex = 101,
			Parent = content,
		}, {
			create("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
			create("UIPadding", {
				PaddingTop = UDim.new(0, 2),
				PaddingBottom = UDim.new(0, 14),
				PaddingRight = UDim.new(0, 9),
			}),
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
				Size = UDim2.new(1, 0, 0, 22),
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
				TextTruncate = Enum.TextTruncate.AtEnd,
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
				TextTruncate = Enum.TextTruncate.AtEnd,
				LayoutOrder = elementOrder(),
				Active = true,
				Parent = page,
			})
			round(button, 8)
			outline(button, Theme.Border, 1, 0.4)
			local info = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			button.MouseEnter:Connect(function()
				fade(button, info, Theme.SurfaceHover)
			end)
			button.MouseLeave:Connect(function()
				fade(button, info, Theme.Header)
			end)
			button.Activated:Connect(function()
				local from = button.BackgroundColor3
				button.BackgroundColor3 = Theme.AccentSoft
				TweenService:Create(button, TweenInfo.new(0.22), { BackgroundColor3 = from }):Play()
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
				Size = UDim2.new(1, -62, 1, 0),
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
				if not animate then
					backdrop.BackgroundColor3 = state and Theme.Accent or Theme.SurfaceHover
					knob.Position = state and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3)
					return
				end
				TweenService:Create(backdrop, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					BackgroundColor3 = state and Theme.Accent or Theme.SurfaceHover,
				}):Play()
				-- small overshoot on the knob reads as a physical snap
				TweenService:Create(knob, TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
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
				Size = UDim2.new(1, -68, 0, 22),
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
			local render = TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

			local function paint()
				local alpha = (max > min) and ((value - min) / (max - min)) or 0
				TweenService:Create(fill, render, { Size = UDim2.fromScale(math.clamp(alpha, 0, 1), 1) }):Play()
				valueLabel.Text = tostring(value)
			end

			local function commit(positionX)
				local width = track.AbsoluteSize.X
				if width <= 0 then
					return
				end
				local alpha = math.clamp((positionX - track.AbsolutePosition.X) / width, 0, 1)
				local raw = min + (max - min) * alpha
				local next_value = math.clamp(math.floor(raw / step + 0.5) * step, min, max)
				if next_value == value then
					return
				end
				value = next_value
				paint()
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

			paint()

			function api.Set(v, fire)
				value = math.clamp(tonumber(v) or min, min, max)
				paint()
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
				TweenService:Create(stroke, TweenInfo.new(0.15), { Color = Theme.Accent, Transparency = 0 }):Play()
			end)
			box.FocusLost:Connect(function(enterPressed)
				TweenService:Create(stroke, TweenInfo.new(0.15), { Color = Theme.Border, Transparency = 0.4 }):Play()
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
