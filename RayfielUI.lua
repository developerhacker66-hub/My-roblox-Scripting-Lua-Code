-- RedzUI.lua - mobile + PC
-- Icon opens, X hides. Offsets only, absolute grab, no drift.
-- Layout: header + search + tile strip + content. No side rail.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local CoreGui
pcall(function() CoreGui = game:GetService("CoreGui") end)

local TAP_LIMIT = 8
local TAP_TIME = 0.7
local TAP_GAP = 0.22
local OFF_LIMIT = 90

local function waitFor(get, tries)
	for i = 1, (tries or 200) do
		local ok, v = pcall(get)
		if ok and v then return v end
		task.wait(0.05)
	end
	return nil
end

local LocalPlayer = waitFor(function()
	return Players.LocalPlayer
end)
if not LocalPlayer then
	warn("[Redz] no LocalPlayer")
	return
end

local playerGui = waitFor(function()
	return LocalPlayer:FindFirstChildOfClass("PlayerGui")
end)
if not playerGui then
	warn("[Redz] no PlayerGui")
	return
end

local Theme = {
	Bg = Color3.fromRGB(13, 13, 16),
	Panel = Color3.fromRGB(19, 19, 24),
	Field = Color3.fromRGB(27, 27, 33),
	FieldOn = Color3.fromRGB(35, 35, 43),
	Line = Color3.fromRGB(45, 45, 55),
	Accent = Color3.fromRGB(126, 118, 255),
	AccentDim = Color3.fromRGB(62, 57, 128),
	Text = Color3.fromRGB(238, 238, 248),
	Muted = Color3.fromRGB(148, 148, 166),
	Red = Color3.fromRGB(228, 76, 90),
}

local FONT = Enum.Font.GothamMedium
local FONT_BOLD = Enum.Font.GothamBold

local function create(class, props, kids)
	local inst = Instance.new(class)
	local parent
	if props then
		parent = props.Parent
		for k, v in pairs(props) do
			if k ~= "Parent" then
				pcall(function() inst[k] = v end)
			end
		end
	end
	if kids then
		for _, kid in ipairs(kids) do
			kid.Parent = inst
		end
	end
	inst.Parent = parent
	return inst
end

local function round(inst, r)
	create("UICorner", { CornerRadius = UDim.new(0, r), Parent = inst })
end

local function stroke(inst, color, thick, trans)
	return create("UIStroke", {
		Color = color,
		Thickness = thick or 1,
		Transparency = trans or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = inst,
	})
end

local function tw(inst, secs, goal, style, dir)
	local info = TweenInfo.new(secs, style or Enum.EasingStyle.Quad,
		dir or Enum.EasingDirection.Out)
	pcall(function()
		TweenService:Create(inst, info, goal):Play()
	end)
end

local function viewport()
	local cam = workspace.CurrentCamera
	local v = cam and cam.ViewportSize
	if v and v.X > 120 and v.Y > 120 then
		return v
	end
	return Vector2.new(1280, 720)
end

local function isPress(i)
	return i.UserInputType == Enum.UserInputType.MouseButton1
		or i.UserInputType == Enum.UserInputType.Touch
end

local function isMove(i)
	return i.UserInputType == Enum.UserInputType.MouseMovement
		or i.UserInputType == Enum.UserInputType.Touch
end

-- absolute grab offset; a full-screen layer keeps the gesture alive off-frame
local function draggable(frame, handle, onTap, onHold)
	local conns = {}
	local cap
	local capConns = {}
	local id
	local down = false
	local travel = 0
	local at = 0
	local gapAt = 0
	local offX, offY
	local lastX, lastY
	local limX, limY
	local vw, vh

	local function keep(sig, fn)
		if sig then
			conns[#conns + 1] = sig:Connect(fn)
		end
	end

	local function capKeep(sig, fn)
		if sig then
			capConns[#capConns + 1] = sig:Connect(fn)
		end
	end

	local function tap()
		if not onTap then return end
		if travel > TAP_LIMIT then return end
		if (os.clock() - at) > TAP_TIME then return end
		if (os.clock() - gapAt) < TAP_GAP then return end
		gapAt = os.clock()
		onTap()
	end

	local function push(px, py)
		local x = math.clamp(px - offX, 0, limX)
		local y = math.clamp(py - offY, 0, limY)
		frame.Position = UDim2.fromOffset(x, y)
	end

	-- same coordinates arrive twice when the cap sits over the frame;
	-- an absolute write is idempotent and the second delta is zero
	local function onMove(px, py)
		if px < -OFF_LIMIT or py < -OFF_LIMIT then return end
		if px > vw + OFF_LIMIT or py > vh + OFF_LIMIT then return end
		if lastX then
			local dx = px - lastX
			local dy = py - lastY
			travel = travel + math.sqrt(dx * dx + dy * dy)
		end
		lastX = px
		lastY = py
		push(px, py)
	end

	local function hit(i)
		return down and i == id and isMove(i)
	end

	local function up(i)
		if not down then return end
		if i and i ~= id then return end
		down = false
		id = nil
		lastX = nil
		lastY = nil
		if cap then
			cap.Visible = false
			cap.Active = false
		end
		if onHold then onHold(false) end
		tap()
	end

	local function buildCap()
		if cap and cap.Parent then
			cap.Visible = true
			cap.Active = true
			return
		end
		local host = frame.Parent
		if not host then return end
		cap = create("Frame", {
			Name = "DragCapture",
			Size = UDim2.fromScale(1, 1),
			Position = UDim2.fromOffset(0, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Visible = true,
			Active = true,
			ZIndex = 500,
			Parent = host,
		})
		capKeep(cap.InputChanged, function(i)
			if hit(i) then
				onMove(i.Position.X, i.Position.Y)
			end
		end)
		capKeep(cap.InputEnded, function(i)
			if isPress(i) then up(i) end
		end)
	end

	keep(handle.InputBegan, function(i)
		if not isPress(i) or down then return end
		id = i
		down = true
		travel = 0
		at = os.clock()
		lastX = nil
		lastY = nil
		local v = viewport()
		vw = v.X
		vh = v.Y
		limX = math.max(0, vw - frame.Size.X.Offset)
		limY = math.max(0, vh - frame.Size.Y.Offset)
		offX = i.Position.X - frame.Position.X.Offset
		offY = i.Position.Y - frame.Position.Y.Offset
		buildCap()
		if onHold then onHold(true) end
	end)

	keep(handle.InputChanged, function(i)
		if hit(i) then
			onMove(i.Position.X, i.Position.Y)
		end
	end)

	keep(handle.InputEnded, function(i)
		if isPress(i) then up(i) end
	end)
	keep(handle.Activated, function()
		if not down then tap() end
	end)

	return function()
		down = false
		id = nil
		for _, c in ipairs(capConns) do
			pcall(function() c:Disconnect() end)
		end
		for _, c in ipairs(conns) do
			pcall(function() c:Disconnect() end)
		end
		if cap then
			pcall(function() cap:Destroy() end)
			cap = nil
		end
	end
end

local host = playerGui
local hostKind = "gui"
local hid = nil
if gethui then
	pcall(function() hid = gethui() end)
end
if hid then
	host = hid
	hostKind = "gethui"
elseif CoreGui then
	host = CoreGui
	hostKind = "core"
end

local screen = create("ScreenGui", {
	Name = "RedzUI",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Global,
	DisplayOrder = 2147483000,
})

local attached = pcall(function() screen.Parent = host end)
if not attached or not screen.Parent then
	pcall(function() screen.Parent = playerGui end)
	hostKind = "gui"
end
if not screen.Parent then
	warn("[Redz] could not attach")
	return
end

local Redz = { Theme = Theme }
_G.Redz = Redz

function Redz:Window(opts)
	opts = opts or {}
	local win = {}
	local destroyed = false
	local serial = 0
	local vis = false
	local small = false
	local winPos
	local WW = 400
	local WH = 300

	local v = viewport()
	WW = math.min(460, math.max(300, math.floor(v.X) - 28))
	WH = math.min(400, math.max(260, math.floor(v.Y) - 96))

	local icon = create("TextButton", {
		Name = "Icon",
		Size = UDim2.fromOffset(50, 50),
		Position = UDim2.fromOffset(16, math.floor(v.Y / 2) - 25),
		BackgroundColor3 = Theme.Panel,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Active = true,
		ZIndex = 400,
		Parent = screen,
	})
	round(icon, 25)
	local iconLine = stroke(icon, Theme.Accent, 1.5, 0.2)

	create("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = FONT_BOLD,
		Text = "R",
		TextColor3 = Theme.Accent,
		TextSize = 21,
		Active = false,
		ZIndex = 401,
		Parent = icon,
	})

	local main = create("Frame", {
		Name = "Main",
		Size = UDim2.fromOffset(WW, WH),
		Position = UDim2.fromOffset(0, 0),
		BackgroundColor3 = Theme.Bg,
		BorderSizePixel = 0,
		Visible = false,
		Active = true,
		ZIndex = 200,
		Parent = screen,
	})
	round(main, 14)
	local mainLine = stroke(main, Theme.Line, 1)

	local sc = create("UIScale", { Scale = 0.9, Parent = main })

	local head = create("Frame", {
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundColor3 = Theme.Panel,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 201,
		Parent = main,
	})
	round(head, 14)

	local title = create("TextLabel", {
		Size = UDim2.new(1, -110, 1, 0),
		Position = UDim2.fromOffset(16, 0),
		BackgroundTransparency = 1,
		Font = FONT_BOLD,
		Text = tostring(opts.Title or "Redz Hub"),
		TextColor3 = Theme.Text,
		TextSize = 14,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextXAlignment = Enum.TextXAlignment.Left,
		Active = false,
		ZIndex = 202,
		Parent = head,
	})

	local grip = create("TextButton", {
		Size = UDim2.new(1, -96, 1, 0),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		Active = true,
		ZIndex = 201,
		Parent = head,
	})

	local function headBtn(text, xPos)
		local b = create("TextButton", {
			Size = UDim2.fromOffset(28, 28),
			Position = UDim2.new(1, xPos, 0, 8),
			BackgroundColor3 = Theme.Field,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Font = FONT_BOLD,
			Text = text,
			TextColor3 = Theme.Muted,
			TextSize = 13,
			Active = true,
			ZIndex = 203,
			Parent = head,
		})
		round(b, 7)
		return b
	end

	local mini = headBtn("-", -70)
	local shut = headBtn("X", -36)

	shut.MouseEnter:Connect(function()
		tw(shut, 0.12, {
			BackgroundColor3 = Theme.Red,
			TextColor3 = Theme.Text,
		})
	end)
	shut.MouseLeave:Connect(function()
		tw(shut, 0.12, {
			BackgroundColor3 = Theme.Field,
			TextColor3 = Theme.Muted,
		})
	end)

	local searchWrap = create("Frame", {
		Size = UDim2.new(1, -24, 0, 32),
		Position = UDim2.fromOffset(12, 50),
		BackgroundColor3 = Theme.Field,
		BorderSizePixel = 0,
		ZIndex = 201,
		Parent = main,
	})
	round(searchWrap, 8)
	local searchLine = stroke(searchWrap, Theme.Line, 1, 0.5)
	create("UIPadding", {
		PaddingLeft = UDim.new(0, 10),
		Parent = searchWrap,
	})

	local search = create("TextBox", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = FONT,
		PlaceholderText = "Search...",
		PlaceholderColor3 = Theme.Muted,
		Text = "",
		TextColor3 = Theme.Text,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
		Active = true,
		ZIndex = 202,
		Parent = searchWrap,
	})

	search.Focused:Connect(function()
		tw(searchLine, 0.14, { Color = Theme.Accent, Transparency = 0 })
	end)
	search.FocusLost:Connect(function()
		tw(searchLine, 0.14, { Color = Theme.Line, Transparency = 0.5 })
	end)
		local rail = create("ScrollingFrame", {
		Size = UDim2.new(1, -24, 0, 54),
		Position = UDim2.fromOffset(12, 88),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ScrollBarThickness = 0,
		CanvasSize = UDim2.fromOffset(0, 0),
		ScrollingDirection = Enum.ScrollingDirection.X,
		ZIndex = 201,
		Parent = main,
	})

	local tiles = create("UIListLayout", {
		Padding = UDim.new(0, 6),
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = rail,
	})

	local body = create("ScrollingFrame", {
		Size = UDim2.new(1, -24, 1, -156),
		Position = UDim2.fromOffset(12, 148),
		BackgroundColor3 = Theme.Panel,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = Theme.Line,
		CanvasSize = UDim2.fromOffset(0, 0),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 201,
		Parent = main,
	})
	round(body, 10)

	local pages = {}
	local rows = {}
	local n = 0
	local current
	local query = ""

	tiles:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
		local s = tiles.AbsoluteContentSize
		rail.CanvasSize = UDim2.fromOffset(math.floor(s.X) + 4, 0)
	end)

	local function applySize()
		local v2 = viewport()
		local w = math.min(460, math.max(300, math.floor(v2.X) - 28))
		local full = math.min(400, math.max(260, math.floor(v2.Y) - 96))
		WW = w
		WH = small and 44 or full
		main.Size = UDim2.fromOffset(WW, WH)
		body.Visible = not small
		rail.Visible = not small
		searchWrap.Visible = not small
	end

	local function pick(tile)
		if current == tile then return end
		if current then
			tw(current, 0.14, { BackgroundColor3 = Theme.Field })
		end
		current = tile
		tw(tile, 0.14, { BackgroundColor3 = Theme.AccentDim })
		for id, p in pairs(pages) do
			p.Visible = id == tile
		end
		pcall(function() body.CanvasPosition = Vector2.new() end)
	end

	local function filter()
		local q = query
		for _, row in ipairs(rows) do
			if row.Frame and row.Frame.Parent then
				if q == "" then
					row.Frame.Visible = true
				else
					row.Frame.Visible =
						string.find(row.Text, q, 1, true) ~= nil
				end
			end
		end
	end

	search:GetPropertyChangedSignal("Text"):Connect(function()
		query = string.lower(search.Text or "")
		filter()
	end)

	local function clampWin()
		local v2 = viewport()
		local limX = math.max(0, v2.X - WW)
		local limY = math.max(0, v2.Y - WH)
		local x = winPos and winPos.X or 0
		local y = winPos and winPos.Y or 0
		winPos = Vector2.new(
			math.clamp(x, 0, limX),
			math.clamp(y, 0, limY)
		)
	end

	local function place()
		if not winPos then return end
		clampWin()
		main.Position = UDim2.fromOffset(
			math.floor(winPos.X), math.floor(winPos.Y)
		)
	end

	local function show()
		if destroyed or vis then return end
		vis = true
		serial += 1
		small = false
		applySize()

		if not winPos then
			local v2 = viewport()
			winPos = Vector2.new(
				math.floor((v2.X - WW) / 2),
				math.floor((v2.Y - WH) / 2)
			)
		end
		place()

		main.Visible = true
		sc.Scale = 0.9
		mainLine.Transparency = 1
		iconLine.Transparency = 0.6
		tw(sc, 0.24, { Scale = 1 }, Enum.EasingStyle.Back)
		tw(mainLine, 0.22, { Transparency = 0 })
	end

	local function hide()
		if destroyed or not vis then return end
		vis = false
		serial += 1
		local mine = serial
		iconLine.Transparency = 0.2
		tw(sc, 0.15, { Scale = 0.92 },
			Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		tw(mainLine, 0.15, { Transparency = 1 })
		task.delay(0.16, function()
			if mine == serial and not vis then
				main.Visible = false
			end
		end)
	end

	local function flip()
		if vis then hide() else show() end
	end

	shut.MouseButton1Click:Connect(hide)

	mini.MouseButton1Click:Connect(function()
		small = not small
		applySize()
		place()
	end)

	local function iconHold(on)
		tw(iconLine, 0.14, {
			Transparency = on and 0 or 0.2,
			Thickness = on and 2.5 or 1.5,
		})
		tw(icon, 0.14, {
			BackgroundColor3 = on and Theme.FieldOn or Theme.Panel,
		})
	end

	local stopIcon = draggable(icon, icon, flip, iconHold)
	local stopGrip = draggable(main, grip, nil, function(on)
		if not on then
			winPos = Vector2.new(
				main.Position.X.Offset,
				main.Position.Y.Offset
			)
		end
		tw(mainLine, 0.14, {
			Color = on and Theme.Accent or Theme.Line,
			Transparency = on and 0.4 or 0,
		})
	end)

	win.Gui = main

	function win:SetTitle(t)
		title.Text = tostring(t)
	end

	-- auto equip best
	local equipOn = false
	local equipThread
	local eggAction

	local function remote()
		if eggAction and eggAction.Parent then
			return eggAction
		end
		local rs = game:GetService("ReplicatedStorage")
		local rem = rs:FindFirstChild("Remotes")
		eggAction = rem and rem:FindFirstChild("EggAction")
		return eggAction
	end

	local function equipBest()
		local ev = remote()
		if not ev then return false end
		return (pcall(function() ev:FireServer("EquipBest", nil) end))
	end

	function win:EquipOnce()
		return equipBest()
	end

	local function setEquip(on)
		equipOn = on and true or false
		if not equipOn or equipThread then return end
		equipThread = task.spawn(function()
			while equipOn and not destroyed do
				equipBest()
				task.wait(10)
			end
			equipThread = nil
		end)
	end

	function win:AutoEquip(on)
		setEquip(on)
	end

	function win:CreateTab(name)
		name = tostring(name)
		local base = n + 1
		n = n + 1
		local tile = create("TextButton", {
			Size = UDim2.fromOffset(70, 54),
			LayoutOrder = base,
			BackgroundColor3 = Theme.Field,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			Active = true,
			ZIndex = 201,
			Parent = rail,
		})
		round(tile, 8)

		create("TextLabel", {
			Size = UDim2.new(1, 0, 0, 24),
			Position = UDim2.fromOffset(0, 6),
			BackgroundTransparency = 1,
			Font = FONT_BOLD,
			Text = string.upper(string.sub(name, 1, 1)),
			TextColor3 = Theme.Accent,
			TextSize = 15,
			Active = false,
			ZIndex = 202,
			Parent = tile,
		})

		create("TextLabel", {
			Size = UDim2.new(1, -6, 0, 16),
			Position = UDim2.fromOffset(3, 30),
			BackgroundTransparency = 1,
			Font = FONT,
			Text = name,
			TextColor3 = Theme.Muted,
			TextSize = 10,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Active = false,
			ZIndex = 202,
			Parent = tile,
		})

		local page = create("Frame", {
			Size = UDim2.new(1, 0, 0, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Visible = false,
			AutomaticSize = Enum.AutomaticSize.Y,
			ZIndex = 201,
			Parent = body,
		})

		create("UIListLayout", {
			Padding = UDim.new(0, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
			Parent = page,
		})

		pages[tile] = page
		tile.MouseButton1Click:Connect(function() pick(tile) end)
		if not current then pick(tile) end

		local tab = {}
		local function nextOrder()
			n += 1
			return n
		end

		local function register(frame, text)
			local t = string.lower(tostring(text or ""))
			rows[#rows + 1] = { Frame = frame, Text = t }
			if query ~= "" then
				frame.Visible = string.find(t, query, 1, true) ~= nil
			end
		end

		function tab:Section(text)
			local row = create("Frame", {
				Size = UDim2.new(1, 0, 0, 18),
				BackgroundTransparency = 1,
				LayoutOrder = nextOrder(),
				Parent = page,
			})
			create("TextLabel", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Font = FONT_BOLD,
				Text = string.upper(tostring(text)),
				TextColor3 = Theme.Accent,
				TextSize = 10,
				TextXAlignment = Enum.TextXAlignment.Left,
				Active = false,
				Parent = row,
			})
			return row
		end

		function tab:Label(text)
			local row = create("TextLabel", {
				Size = UDim2.new(1, 0, 0, 16),
				BackgroundTransparency = 1,
				Font = FONT,
				Text = tostring(text),
				TextColor3 = Theme.Muted,
				TextSize = 12,
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top,
				AutomaticSize = Enum.AutomaticSize.Y,
				LayoutOrder = nextOrder(),
				Active = false,
				Parent = page,
			})
			register(row, text)
			return row
		end

		function tab:Button(text, fn)
			local b = create("TextButton", {
				Size = UDim2.new(1, 0, 0, 30),
				BackgroundColor3 = Theme.Field,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				Font = FONT,
				Text = tostring(text),
				TextColor3 = Theme.Text,
				TextSize = 12,
				TextTruncate = Enum.TextTruncate.AtEnd,
				LayoutOrder = nextOrder(),
				Active = true,
				Parent = page,
			})
			round(b, 7)

			b.MouseEnter:Connect(function()
				tw(b, 0.12, { BackgroundColor3 = Theme.FieldOn })
			end)
			b.MouseLeave:Connect(function()
				tw(b, 0.12, { BackgroundColor3 = Theme.Field })
			end)
			b.Activated:Connect(function()
				tw(b, 0.1, { BackgroundColor3 = Theme.AccentDim })
				task.delay(0.11, function()
					tw(b, 0.18, { BackgroundColor3 = Theme.Field })
				end)
			end)
			b.MouseButton1Click:Connect(function()
				if fn then task.spawn(fn) end
			end)

			register(b, text)
			return b
		end

		function tab:Toggle(text, on, fn)
			local state = on and true or false
			local row = create("Frame", {
				Size = UDim2.new(1, 0, 0, 30),
				BackgroundColor3 = Theme.Field,
				BorderSizePixel = 0,
				LayoutOrder = nextOrder(),
				Parent = page,
			})
			round(row, 7)

			create("TextLabel", {
				Size = UDim2.new(1, -58, 1, 0),
				Position = UDim2.fromOffset(10, 0),
				BackgroundTransparency = 1,
				Font = FONT,
				Text = tostring(text),
				TextColor3 = Theme.Text,
				TextSize = 12,
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextXAlignment = Enum.TextXAlignment.Left,
				Active = false,
				Parent = row,
			})

			local pill = create("Frame", {
				Size = UDim2.fromOffset(34, 18),
				Position = UDim2.new(1, -44, 0.5, -9),
				BackgroundColor3 = Theme.FieldOn,
				BorderSizePixel = 0,
				Parent = row,
			})
			round(pill, 9)

			local dot = create("Frame", {
				Size = UDim2.fromOffset(12, 12),
				Position = UDim2.fromOffset(3, 3),
				BackgroundColor3 = Theme.Text,
				BorderSizePixel = 0,
				Parent = pill,
			})
			round(dot, 6)

			local hit = create("TextButton", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Text = "",
				Active = true,
				Parent = row,
			})

			local function draw(anim)
				local x = state and 19 or 3
				local col = state and Theme.Accent or Theme.FieldOn
				if not anim then
					pill.BackgroundColor3 = col
					dot.Position = UDim2.fromOffset(x, 3)
					return
				end
				tw(pill, 0.18, { BackgroundColor3 = col })
				tw(dot, 0.2, { Position = UDim2.fromOffset(x, 3) },
					Enum.EasingStyle.Back)
			end

			draw(false)

			function hit.Set(v, fire)
				state = v and true or false
				draw(true)
				if fire and fn then task.spawn(fn, state) end
			end

			function hit.Value()
				return state
			end

			local gap = 0
			hit.Activated:Connect(function()
				local now = os.clock()
				if now - gap < 0.14 then return end
				gap = now
				hit.Set(not state, true)
			end)

			register(row, text)
			return hit
		end

		function tab:Slider(text, minV, maxV, def, step, fn)
			minV = tonumber(minV) or 0
			maxV = tonumber(maxV) or 100
			if maxV <= minV then maxV = minV + 1 end
			step = tonumber(step) or 1
			if step <= 0 then step = (maxV - minV) / 100 end
			local val = math.clamp(tonumber(def) or minV, minV, maxV)

			local row = create("Frame", {
				Size = UDim2.new(1, 0, 0, 44),
				BackgroundColor3 = Theme.Field,
				BorderSizePixel = 0,
				LayoutOrder = nextOrder(),
				Parent = page,
			})
			round(row, 7)

			create("TextLabel", {
				Size = UDim2.new(1, -60, 0, 20),
				Position = UDim2.fromOffset(10, 3),
				BackgroundTransparency = 1,
				Font = FONT,
				Text = tostring(text),
				TextColor3 = Theme.Text,
				TextSize = 12,
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextXAlignment = Enum.TextXAlignment.Left,
				Active = false,
				Parent = row,
			})

			local read = create("TextLabel", {
				Size = UDim2.fromOffset(44, 20),
				Position = UDim2.new(1, -52, 0, 3),
				BackgroundTransparency = 1,
				Font = FONT,
				Text = tostring(val),
				TextColor3 = Theme.Muted,
				TextSize = 11,
				TextXAlignment = Enum.TextXAlignment.Right,
				Active = false,
				Parent = row,
			})

			local grab = create("TextButton", {
				Size = UDim2.new(1, -20, 0, 20),
				Position = UDim2.fromOffset(10, 22),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Text = "",
				AutoButtonColor = false,
				Active = true,
				Parent = row,
			})

			local track = create("Frame", {
				Size = UDim2.new(1, 0, 0, 4),
				Position = UDim2.new(0, 0, 0.5, -2),
				BackgroundColor3 = Theme.FieldOn,
				BorderSizePixel = 0,
				Parent = grab,
			})
			round(track, 2)

			local fill = create("Frame", {
				Size = UDim2.fromScale(0, 1),
				BackgroundColor3 = Theme.Accent,
				BorderSizePixel = 0,
				Parent = track,
			})
			round(fill, 2)

			local held = false
			local api = {}

			local function draw(smooth)
				local a = (maxV > minV) and ((val - minV) / (maxV - minV)) or 0
				a = math.clamp(a, 0, 1)
				if smooth then
					tw(fill, 0.08, { Size = UDim2.fromScale(a, 1) })
				else
					fill.Size = UDim2.fromScale(a, 1)
				end
				read.Text = tostring(val)
			end

			local function setFrom(x)
				local w = track.AbsoluteSize.X
				if w <= 0 then return end
				local a = math.clamp((x - track.AbsolutePosition.X) / w, 0, 1)
				local raw = minV + (maxV - minV) * a
				local nv = math.clamp(
					math.floor(raw / step + 0.5) * step, minV, maxV
				)
				if nv == val then return end
				val = nv
				draw(false)
				if fn then
					pcall(fn, val)
				end
			end

			grab.InputBegan:Connect(function(i)
				if isPress(i) then
					held = true
					setFrom(i.Position.X)
				end
			end)
			grab.InputChanged:Connect(function(i)
				if held and isMove(i) then setFrom(i.Position.X) end
			end)
			grab.InputEnded:Connect(function(i)
				if isPress(i) then held = false end
			end)

			draw(false)

			function api.Set(v, fire)
				val = math.clamp(tonumber(v) or minV, minV, maxV)
				draw(true)
				if fire and fn then task.spawn(fn, val) end
			end

			function api.Value()
				return val
			end

			register(row, text)
			return api
		end

		function tab:Input(placeholder, text, fn)
			local row = create("Frame", {
				Size = UDim2.new(1, 0, 0, 46),
				BackgroundTransparency = 1,
				LayoutOrder = nextOrder(),
				Parent = page,
			})

			create("TextLabel", {
				Size = UDim2.new(1, 0, 0, 16),
				BackgroundTransparency = 1,
				Font = FONT,
				Text = tostring(text),
				TextColor3 = Theme.Text,
				TextSize = 11,
				TextXAlignment = Enum.TextXAlignment.Left,
				Active = false,
				Parent = row,
			})

			local box = create("TextBox", {
				Size = UDim2.new(1, 0, 0, 26),
				Position = UDim2.fromOffset(0, 18),
				BackgroundColor3 = Theme.Field,
				BorderSizePixel = 0,
				Font = FONT,
				PlaceholderText = tostring(placeholder),
				PlaceholderColor3 = Theme.Muted,
				Text = "",
				TextColor3 = Theme.Text,
				TextSize = 12,
				TextXAlignment = Enum.TextXAlignment.Left,
				ClearTextOnFocus = false,
				Active = true,
				Parent = row,
			})
			round(box, 7)
			create("UIPadding", {
				PaddingLeft = UDim.new(0, 9),
				Parent = box,
			})
			local line = stroke(box, Theme.Line, 1, 0.45)

			local function send()
				if not fn then return end
				local v = box.Text
				task.spawn(fn, v)
			end

			box.Focused:Connect(function()
				tw(line, 0.14, { Color = Theme.Accent, Transparency = 0 })
			end)
			box.FocusLost:Connect(function(enter)
				tw(line, 0.14, {
					Color = Theme.Line,
					Transparency = 0.45,
				})
				if enter then send() end
			end)
			box:GetPropertyChangedSignal("Text"):Connect(function()
				if box.Text:sub(-1) == "\n" then
					box.Text = box.Text:sub(1, -2)
					send()
				end
			end)

			register(row, text)
			return box
		end

		return tab
	end

	function win:Show() show() end
	function win:Hide() hide() end
	function win:Toggle() flip() end

	function win:Destroy()
		if destroyed then return end
		destroyed = true
		equipOn = false
		pcall(stopIcon)
		pcall(stopGrip)
		pcall(function() screen:Destroy() end)
		if _G.Redz == Redz then
			_G.Redz = nil
		end
	end

	return win
end

local ok, err = xpcall(function()
	local ui = Redz:Window({ Title = "Redz Hub" })

	local tab = ui:CreateTab("Main")
	tab:Section("Pets")
	tab:Label("Auto equip best fires every 10s while switched on.")
	tab:Toggle("Auto Equip Best", false, function(on)
		ui:AutoEquip(on)
	end)
	tab:Button("Equip Best Now", function()
		if not ui:EquipOnce() then
			warn("[Redz] EggAction missing")
		end
	end)
	tab:Button("Hide window", function() ui:Hide() end)

	local about = ui:CreateTab("About")
	about:Section("Info")
	about:Label("Icon and header both drag, and the drag holds outside the frame.")
	about:Button("Destroy UI", function() ui:Destroy() end)

	ui:Show()
end, debug.traceback)

if not ok then
	warn("[Redz] build failed:\n" .. tostring(err))
	return
end

print(("[Redz] loaded (%s)"):format(hostKind))
