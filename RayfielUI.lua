-- RayfieldUI.lua - executor build, mobile + PC
-- Pill opens/closes the window. X hides only, nothing is destroyed.
-- Drag is delta-based: no lerp, no UserInputService, no absolute input coords.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local TOUCH = UserInputService.TouchEnabled

local TAP_MAX_TRAVEL = 10
local TAP_MAX_TIME = 0.8
local TAP_DEBOUNCE = 0.25

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
	for _ = 1, 200 do
		task.wait(0.05)
		LocalPlayer = Players.LocalPlayer
		if LocalPlayer then break end
	end
end
if not LocalPlayer then
	warn("[Rayfield] no LocalPlayer")
	return
end

local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
if not playerGui then
	for _ = 1, 200 do
		task.wait(0.05)
		playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
		if playerGui then break end
	end
end
if not playerGui then
	warn("[Rayfield] no PlayerGui")
	return
end

local FONT = Enum.Font.GothamMedium
local FONT_BOLD = Enum.Font.GothamBold
pcall(function()
	FONT = Enum.Font.GothamMedium
	FONT_BOLD = Enum.Font.GothamBold
end)
if #tostring(FONT) == 0 then
	FONT = Enum.Font.SourceSans
	FONT_BOLD = Enum.Font.SourceSansBold
end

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

local function create(class, props, children)
	local inst = Instance.new(class)
	local parent
	if props then
		parent = props.Parent
		for key, value in pairs(props) do
			if key ~= "Parent" then
				-- a stripped Enum must not kill the build
				pcall(function() inst[key] = value end)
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

local function fade(inst, info, color)
	if color then
		TweenService:Create(inst, info, { BackgroundColor3 = color }):Play()
	end
end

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

-- Drag + tap on GuiObject signals only.
-- Adds the DELTA between samples, so GUI inset cancels out and nothing drifts.
-- Edges eat the slack, so releasing at a border never snaps back.
local function makeDraggable(frame, handle, onTap, onGrabChange)
	local conns = {}
	local dragging = false
	local travel = 0
	local beganAt = 0
	local origin
	local accum
	local lastInput
	local lastTap = 0

	local function track(signal, fn)
		local conn = signal:Connect(fn)
		conns[#conns + 1] = conn
		return conn
	end

	local function tryTap()
		if not onTap then return end
		if travel > TAP_MAX_TRAVEL or (os.clock() - beganAt) > TAP_MAX_TIME then return end
		local now = os.clock()
		if now - lastTap < TAP_DEBOUNCE then return end
		lastTap = now
		onTap()
	end

	local function place(pos)
		frame.Position = UDim2.fromOffset(math.floor(pos.X), math.floor(pos.Y))
	end

	track(handle.InputBegan, function(input)
		if not isPress(input) then return end
		dragging = true
		travel = 0
		beganAt = os.clock()
		origin = Vector2.new(frame.AbsolutePosition.X, frame.AbsolutePosition.Y)
		place(origin)
		accum = Vector2.new()
		lastInput = nil
		if onGrabChange then onGrabChange(true) end
	end)

	track(handle.InputChanged, function(input)
		if not dragging or not isMove(input) then return end
		local pos = flat(input)
		-- first sample, or an absurd jump: resync, move nothing
		if not lastInput or (pos - lastInput).Magnitude > 200 then
			lastInput = pos
			return
		end
		local delta = pos - lastInput
		lastInput = pos
		if delta.Magnitude < 0.01 then return end
		travel += delta.Magnitude

		accum += delta
		local size = frame.AbsoluteSize
		local view = viewportSize()
		local limit = Vector2.new(math.max(0, view.X - size.X), math.max(0, view.Y - size.Y))
		local desired = origin + accum
		local nextPos = Vector2.new(math.clamp(desired.X, 0, limit.X), math.clamp(desired.Y, 0, limit.Y))
		if nextPos ~= desired then
			accum = nextPos - origin
		end
		place(nextPos)
	end)

	local function release()
		if not dragging then return end
		dragging = false
		origin = nil
		accum = nil
		lastInput = nil
		if onGrabChange then onGrabChange(false) end
		tryTap()
	end

	track(handle.InputEnded, function(input)
		if isPress(input) then release() end
	end)

	track(handle.Activated, function()
		if not dragging then tryTap() end
	end)
	if handle:IsA("GuiObject") then
		track(handle.TouchTap, function()
			tryTap()
		end)
	end

	return function()
		dragging = false
		origin = nil
		accum = nil
		for _, conn in ipairs(conns) do
			pcall(function() conn:Disconnect() end)
		end
		table.clear(conns)
	end
end

local function resolveParent()
	if gethui and type(gethui) == "function" then
		local ok, handle = pcall(gethui)
		if ok and handle then return handle, "gethui" end
	end
	if syn and type(syn) == "table" and type(syn.protect_gui) == "function" then
		return playerGui, "gui+protect"
	end
	if RunService:IsStudio() then return playerGui, "gui" end
	local ok, coreGui = pcall(function()
		return game:GetService("CoreGui")
	end)
	if ok and coreGui then return coreGui, "core" end
	return playerGui, "gui"
end

local parentTarget, parentKind = resolveParent()

if parentTarget then
	local ok, children = pcall(function() return parentTarget:GetChildren() end)
	if ok and children then
		for _, existing in ipairs(children) do
			if existing.Name == "RayfieldUI" and existing:IsA("ScreenGui") then
				pcall(function() existing:Destroy() end)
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
		pcall(function() screenGui.Parent = playerGui end)
		parentKind = "gui"
	end
	if not screenGui.Parent then
		warn("[Rayfield] could not attach the UI")
		return
	end
end

local Rayfield = {}
Rayfield.Theme = Theme
_G.Rayfield = Rayfield
if getgenv and type(getgenv) == "function" then
	pcall(function() getgenv().Rayfield = Rayfield end)
end

function Rayfield:CreateWindow(options)
	options = options or {}

	local window = {}
	local title = options.Title or "Rayfield"
	local subtitle = options.Subtitle or "v1.0"
	local destroyed = false
	local closeToken = 0
	local winPos
	local winW, winH, railW

	local view = viewportSize()
	winW = math.min(560, math.max(300, math.floor(view.X) - 24))
	winH = math.min(360, math.max(220, math.floor(view.Y) - 96))
	railW = math.min(148, math.max(92, math.floor(winW * 0.3)))
	local pillW = math.min(140, math.max(100, math.floor(view.X) - 40))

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
	create("UIPadding", {
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
		Parent = pill,
	})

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

	-- header minus the close button, so tapping X never drags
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
		local lastW, lastH
	local function applyMetrics()
		local v = viewportSize()
		local w = math.min(560, math.max(300, math.floor(v.X) - 24))
		local h = math.min(360, math.max(220, math.floor(v.Y) - 96))
		if w == lastW and h == lastH then return end
		lastW, lastH = w, h
		winW, winH = w, h
		railW = math.min(148, math.max(92, math.floor(winW * 0.3)))
		main.Size = UDim2.fromOffset(winW, winH)
		tabBar.Size = UDim2.new(0, railW, 1, -56)
		content.Position = UDim2.fromOffset(railW + 12, 50)
		content.Size = UDim2.new(1, -(railW + 20), 1, -56)
	end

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
		create("UIListLayout", {
			Padding = UDim.new(0, 4),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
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
		ClipsDescendants = true,
		ZIndex = 101,
		Parent = main,
	})
	round(content, 10)

	local pages = {}
	local order = 0
	local activeTabButton
	local tabInfo = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	local function setTab(tabButton)
		if activeTabButton == tabButton then return end
		if activeTabButton then
			fade(activeTabButton, tabInfo, Theme.Header)
			TweenService:Create(activeTabButton, tabInfo, {
				TextColor3 = Theme.Muted,
			}):Play()
		end
		activeTabButton = tabButton
		fade(tabButton, tabInfo, Theme.Surface)
		TweenService:Create(tabButton, tabInfo, {
			TextColor3 = Theme.Text,
		}):Play()
		for id, page in pairs(pages) do
			page.Visible = id == tabButton
		end
	end

	local function open()
		if destroyed or main.Visible then return end
		closeToken += 1
		applyMetrics()

		local size = Vector2.new(winW, winH)
		if not winPos then
			winPos = (viewportSize() - size) / 2
		end
		winPos = clampToScreen(winPos, size)
		main.Position = UDim2.fromOffset(math.floor(winPos.X), math.floor(winPos.Y))

		main.Visible = true
		scale.Scale = 0.94
		mainStroke.Transparency = 1
		pillStroke.Transparency = 0.8
		TweenService:Create(scale, TweenInfo.new(0.24, Enum.EasingStyle.Quint,
			Enum.EasingDirection.Out), { Scale = 1 }):Play()
		TweenService:Create(mainStroke, TweenInfo.new(0.3, Enum.EasingStyle.Quad,
			Enum.EasingDirection.Out), { Transparency = 0 }):Play()
	end

	local function close()
		if destroyed or not main.Visible then return end
		closeToken += 1
		local token = closeToken
		pillStroke.Transparency = 0.4
		local tween = TweenService:Create(scale, TweenInfo.new(0.16,
			Enum.EasingStyle.Quint, Enum.EasingDirection.In), { Scale = 0.95 })
		TweenService:Create(mainStroke, TweenInfo.new(0.16), {
			Transparency = 1,
		}):Play()
		tween.Completed:Once(function()
			if token == closeToken and main.Visible then
				main.Visible = false
			end
		end)
		tween:Play()
	end

	local function toggle()
		if main.Visible then close() else open() end
	end

	closeButton.MouseButton1Click:Connect(close)

	local function pillGrab(held)
		TweenService:Create(pillStroke, TweenInfo.new(0.15), {
			Transparency = held and 0.1 or 0.4,
			Thickness = held and 2 or 1,
		}):Play()
	end

	local function windowGrab(held)
		if not held then
			winPos = Vector2.new(main.AbsolutePosition.X, main.AbsolutePosition.Y)
		end
		TweenService:Create(mainStroke, TweenInfo.new(0.15), {
			Color = held and Theme.Accent or Theme.Border,
			Transparency = held and 0.35 or 0,
		}):Play()
	end

	local disconnectPill = makeDraggable(pill, pill, toggle, pillGrab)
	local disconnectWindow = makeDraggable(main, dragArea, nil, windowGrab)

	window.Frame = main

	function window:SetTitle(value)
		title = tostring(value)
		titleLabel.Text = title
	end

	function window:SetSubtitle(value)
		subtitle = tostring(value)
		subtitleLabel.Text = subtitle
	end

	function window:CreateTab(name)
		order += 1
		local tabButton = create("TextButton", {
			Size = UDim2.new(1, 0, 0, 32),
			LayoutOrder = order,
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
			create("UIPadding", {
				PaddingLeft = UDim.new(0, 10),
				PaddingRight = UDim.new(0, 6),
			}),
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
			create("UIListLayout", {
				Padding = UDim.new(0, 8),
				SortOrder = Enum.SortOrder.LayoutOrder,
			}),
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
		if not activeTabButton then setTab(tabButton) end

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
			local info = TweenInfo.new(0.14, Enum.EasingStyle.Quad,
				Enum.EasingDirection.Out)
			button.MouseEnter:Connect(function()
				fade(button, info, Theme.SurfaceHover)
			end)
			button.MouseLeave:Connect(function()
				fade(button, info, Theme.Header)
			end)
			button.Activated:Connect(function()
				local from = button.BackgroundColor3
				button.BackgroundColor3 = Theme.AccentSoft
				TweenService:Create(button, TweenInfo.new(0.22), {
					BackgroundColor3 = from,
				}):Play()
			end)
			button.MouseButton1Click:Connect(function()
				if callback then task.spawn(callback) end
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

			-- covers the row so a finger anywhere flips it
			local button = create("TextButton", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Text = "",
				Active = true,
				Parent = row,
			})

			local function apply(animate)
				local on = state
				if not animate then
					backdrop.BackgroundColor3 = on and Theme.Accent or Theme.SurfaceHover
					knob.Position = UDim2.fromOffset(on and 21 or 3, 3)
					return
				end
				TweenService:Create(backdrop, TweenInfo.new(0.2,
					Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					BackgroundColor3 = on and Theme.Accent or Theme.SurfaceHover,
				}):Play()
				TweenService:Create(knob, TweenInfo.new(0.24,
					Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
					Position = UDim2.fromOffset(on and 21 or 3, 3),
				}):Play()
			end

			apply(false)

			function button.Set(value, fire)
				state = value and true or false
				apply(true)
				if fire and callback then task.spawn(callback, state) end
			end

			function button.Value()
				return state
			end

			local flipped = 0
			button.Activated:Connect(function()
				local now = os.clock()
				if now - flipped < 0.15 then return end
				flipped = now
				button.Set(not state, true)
			end)

			return button
		end

		function tab:CreateSlider(text, min, max, default, step, callback)
			min = tonumber(min) or 0
			max = tonumber(max) or 100
			if max <= min then max = min + 1 end
			step = tonumber(step) or 1
			if step <= 0 then step = (max - min) / 100 end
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

			-- taller hit box than the track, so a finger can grab it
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
			local render = TweenInfo.new(0.1, Enum.EasingStyle.Quad,
				Enum.EasingDirection.Out)

			local function paint()
				local alpha = (max > min) and ((value - min) / (max - min)) or 0
				TweenService:Create(fill, render, {
					Size = UDim2.fromScale(math.clamp(alpha, 0, 1), 1),
				}):Play()
				valueLabel.Text = tostring(value)
			end

			local function commit(positionX)
				local width = track.AbsoluteSize.X
				if width <= 0 then return end
				local alpha = math.clamp((positionX - track.AbsolutePosition.X) / width, 0, 1)
				local raw = min + (max - min) * alpha
				local next_value = math.clamp(math.floor(raw / step + 0.5) * step, min, max)
				if next_value == value then return end
				value = next_value
				paint()
				if callback then callback(value) end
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
				if isPress(input) then dragging = false end
			end)

			paint()

			function api.Set(v, fire)
				value = math.clamp(tonumber(v) or min, min, max)
				paint()
				if fire and callback then task.spawn(callback, value) end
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
				if not callback then return end
				local submitted = box.Text
				task.spawn(callback, submitted)
			end

			box.Focused:Connect(function()
				TweenService:Create(stroke, TweenInfo.new(0.15), {
					Color = Theme.Accent,
					Transparency = 0,
				}):Play()
			end)
			box.FocusLost:Connect(function(enterPressed)
				TweenService:Create(stroke, TweenInfo.new(0.15), {
					Color = Theme.Border,
					Transparency = 0.4,
				}):Play()
				if enterPressed then submit() end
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

	function window:Open() open() end
	function window:Close() close() end
	function window:Toggle() toggle() end

	function window:Destroy()
		if destroyed then return end
		destroyed = true
		disconnectPill()
		disconnectWindow()
		if screenGui and screenGui.Parent then screenGui:Destroy() end
		if _G.Rayfield == Rayfield then _G.Rayfield = nil end
	end

	return window
end

local ok, err = xpcall(function()
	local Window = Rayfield:CreateWindow({ Title = "Rayfield", Subtitle = "rebuilt" })

	local Main = Window:CreateTab("Main")
	Main:CreateSection("Interface")
	Main:CreateLabel("Tap the pill to open. The X only hides it - all state survives.")
	Main:CreateToggle("Example toggle", true, function(state)
		print("toggle:", state)
	end)
	Main:CreateSlider("Example slider", 0, 100, 35, 1, function(value)
		print("slider:", value)
	end)
	Main:CreateInput("type here...", "Example input", function(text)
		print("input:", text)
	end)
	Main:CreateButton("Close the window", function()
		Window:Close()
	end)

	local Settings = Window:CreateTab("Settings")
	Settings:CreateSection("Window")
	Settings:CreateLabel("Tabs, toggles, sliders and text are kept when you reopen.")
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
