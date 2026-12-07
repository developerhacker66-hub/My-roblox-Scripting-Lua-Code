-- Redz Hub UI  part 1/2
if _G.Redz then
	pcall(function() _G.Redz:Destroy() end)
	_G.Redz = nil
end

local Players = game:GetService("Players")
local plr = Players.LocalPlayer

local hostKind = "live"
do
	local ok, stud = pcall(function()
		return game:GetService("RunService"):IsStudio()
	end)
	if ok and stud then hostKind = "studio" end
end

local function viewport()
	local cam = workspace.CurrentCamera
	if cam then return cam.ViewportSize end
	return Vector2.new(1280, 720)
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

local FONT = Enum.Font.Gotham
local FONT_BOLD = Enum.Font.GothamBold

local TAP_LIMIT = 6
local TAP_TIME = 0.5

local function tw(obj, dur, goal, style, dir)
	local t = TweenInfo.new(
		dur, style or Enum.EasingStyle.Quad,
		dir or Enum.EasingDirection.Out
	)
	local ok, tween = pcall(function()
		return game:GetService("TweenService"):Create(obj, t, goal)
	end)
	if ok and tween then tween:Play() end
end

local function create(class, props)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		o[k] = v
	end
	return o
end

local function round(o, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = o
	return c
end

local function stroke(o, color, thick, alpha)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thick
	s.Transparency = alpha or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = o
	return s
end

local function isPress(i)
	return i.UserInputType == Enum.UserInputType.Touch
		or i.UserInputType == Enum.UserInputType.MouseButton1
end

local function isMove(i)
	return i.UserInputType == Enum.UserInputType.Touch
		or i.UserInputType == Enum.UserInputType.MouseMovement
end

local parentGui
do
	local ok, hui = pcall(function() return gethui() end)
	parentGui = (ok and hui) or plr:WaitForChild("PlayerGui")
end

local screen = create("ScreenGui", {
	Name = "RedzUi",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	DisplayOrder = 999,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = parentGui,
})

local cap = create("Frame", {
	Name = "DragCapture",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Active = false,
	Visible = false,
	ZIndex = 500,
	Parent = screen,
})

local capMove
local capStop

local function capOff()
	capMove = nil
	capStop = nil
	cap.Active = false
	cap.Visible = false
end

local Redz = {}
local WW, WH = 0, 0
local vis = false
local destroyed = false
local serial = 0
local small = false
local winPos

local function draggable(target, handle, bag, onTap, onHold)
	local down = false
	local ox, oy = 0, 0
	local grab = Vector2.new()
	local travel = 0
	local pressed = 0

	local function paint()
		local v2 = viewport()
		local sz = target.AbsoluteSize
		local lx = math.max(0, v2.X - sz.X)
		local ly = math.max(0, v2.Y - sz.Y)
		bag.x = math.clamp(bag.x, 0, lx)
		bag.y = math.clamp(bag.y, 0, ly)
		target.Position = UDim2.fromOffset(bag.x, bag.y)
	end

	local function move(input)
		if not down then return end
		local p = input.Position
		bag.x = p.X - ox
		bag.y = p.Y - oy
		local d = (p - grab).Magnitude
		if d > travel then travel = d end
		if not cap.Visible and travel > TAP_LIMIT then
			cap.Active = true
			cap.Visible = true
		end
		paint()
	end

	local function stop()
		if not down then return end
		down = false
		capOff()
		if onHold then onHold(false) end
		local quick = os.clock() - pressed <= TAP_TIME
		if travel <= TAP_LIMIT and quick and onTap then
			onTap()
		end
	end

	handle.InputBegan:Connect(function(i)
		if down or not isPress(i) then return end
		down = true
		local p = i.Position
		ox = p.X - bag.x
		oy = p.Y - bag.y
		grab = p
		travel = 0
		pressed = os.clock()
		capMove = move
		capStop = stop
		paint()
		if onHold then onHold(true) end
	end)

	handle.InputChanged:Connect(function(i)
		if down and isMove(i) then move(i) end
	end)

	handle.InputEnded:Connect(function(i)
		if down and isPress(i) then stop() end
	end)

	return stop
end

cap.InputChanged:Connect(function(i)
	if capMove then capMove(i) end
end)

cap.InputEnded:Connect(function(i)
	if capStop then capStop(i) end
end)

function Redz:Window(cfg)
	cfg = cfg or {}
	local win = {}
	local iconBag = { x = 0, y = 0 }
	local winBag = { x = 0, y = 0 }
	winPos = nil

	local v0 = viewport()
	iconBag.x = math.floor((v0.X - 46) / 2)
	iconBag.y = 10

	local icon = create("TextButton", {
		Name = "Icon",
		Size = UDim2.fromOffset(46, 46),
		Position = UDim2.fromOffset(iconBag.x, iconBag.y),
		BackgroundColor3 = Theme.Panel,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Active = true,
		ZIndex = 400,
		Parent = screen,
	})
	round(icon, 14)
	local iconLine = stroke(icon, Theme.Accent, 1.5, 0.2)

	create("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = FONT_BOLD,
		Text = "R",
		TextColor3 = Theme.Text,
		TextSize = 20,
		Active = false,
		ZIndex = 401,
		Parent = icon,
	})

	local main = create("Frame", {
		Name = "Main",
		Size = UDim2.fromOffset(440, 340),
		Position = UDim2.fromOffset(-999, 0),
		BackgroundColor3 = Theme.Bg,
		BorderSizePixel = 0,
		Visible = false,
		Active = true,
		ZIndex = 200,
		Parent = screen,
	})
	round(main, 12)
	local mainLine = stroke(main, Theme.Line, 1, 0)

	local sc = Instance.new("UIScale")
	sc.Parent = main

	create("Frame", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = Theme.Panel,
		BorderSizePixel = 0,
		Active = false,
		ZIndex = 201,
		Parent = main,
	})

	local grip = create("TextButton", {
		Name = "Grip",
		Size = UDim2.new(1, -92, 0, 34),
		Position = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		Active = true,
		ZIndex = 202,
		Parent = main,
	})

	local title = create("TextLabel", {
		Size = UDim2.new(1, -100, 0, 34),
		Position = UDim2.fromOffset(14, 0),
		BackgroundTransparency = 1,
		Font = FONT_BOLD,
		Text = tostring(cfg.Title or "Redz Hub"),
		TextColor3 = Theme.Text,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Active = false,
		ZIndex = 203,
		Parent = main,
	})

	local mini = create("TextButton", {
		Size = UDim2.fromOffset(28, 24),
		Position = UDim2.new(1, -62, 0, 5),
		BackgroundColor3 = Theme.Field,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = FONT_BOLD,
		Text = "-",
		TextColor3 = Theme.Muted,
		TextSize = 15,
		Active = true,
		ZIndex = 204,
		Parent = main,
	})
	round(mini, 7)

	local shut = create("TextButton", {
		Size = UDim2.fromOffset(28, 24),
		Position = UDim2.new(1, -31, 0, 5),
		BackgroundColor3 = Theme.Field,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = FONT_BOLD,
		Text = "X",
		TextColor3 = Theme.Red,
		TextSize = 12,
		Active = true,
		ZIndex = 204,
		Parent = main,
	})
	round(shut, 7)

	mini.MouseEnter:Connect(function()
		tw(mini, 0.12, { BackgroundColor3 = Theme.FieldOn })
	end)
	mini.MouseLeave:Connect(function()
		tw(mini, 0.12, { BackgroundColor3 = Theme.Field })
	end)
	shut.MouseEnter:Connect(function()
		tw(shut, 0.12, { BackgroundColor3 = Theme.FieldOn })
	end)
	shut.MouseLeave:Connect(function()
		tw(shut, 0.12, { BackgroundColor3 = Theme.Field })
	end)

	local searchWrap = create("Frame", {
		Size = UDim2.new(1, -24, 0, 30),
		Position = UDim2.fromOffset(12, 42),
		BackgroundColor3 = Theme.Field,
		BorderSizePixel = 0,
		Active = false,
		ZIndex = 201,
		Parent = main,
	})
	round(searchWrap, 8)
	local searchLine = stroke(searchWrap, Theme.Line, 1, 0.5)

	create("TextLabel", {
		Size = UDim2.fromOffset(22, 30),
		BackgroundTransparency = 1,
		Font = FONT,
		Text = "/",
		TextColor3 = Theme.Muted,
		TextSize = 13,
		Active = false,
		ZIndex = 202,
		Parent = searchWrap,
	})

	local search = create("TextBox", {
		Size = UDim2.new(1, -26, 1, 0),
		Position = UDim2.fromOffset(22, 0),
		BackgroundTransparency = 1,
		Font = FONT,
		Text = "",
		PlaceholderText = "Search",
		PlaceholderColor3 = Theme.Muted,
		TextColor3 = Theme.Text,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
		Active = true,
		ZIndex = 202,
		Parent = searchWrap,
	})

	search.Focused:Connect(function()
		tw(searchLine, 0.14, {
			Color = Theme.Accent,
			Transparency = 0,
		})
	end)

	search.FocusLost:Connect(function()
		tw(searchLine, 0.14, {
			Color = Theme.Line,
			Transparency = 0.5,
		})
	end)

	-- auto equip best: own state, own loop, nothing shared
	local autoOn = false
	local autoGen = 0
	local autoNext = 0
	local eggAction

	local function remote()
		if eggAction and eggAction.Parent then
			return eggAction
		end
		local okr, rs = pcall(function()
			return game:GetService("ReplicatedStorage")
		end)
		if not okr then
			eggAction = nil
			return nil
		end
		local rem = rs:FindFirstChild("Remotes")
		eggAction = rem and rem:FindFirstChild("EggAction")
		return eggAction
	end

	function win:EquipOnce()
		local ev = remote()
		if not ev then
			warn("[Redz] EggAction missing")
			return false
		end
		return (pcall(function() ev:FireServer("EquipBest", nil) end))
	end

	local function autoLoop(gen)
		while autoOn and gen == autoGen and not destroyed do
			if os.clock() >= autoNext then
				win:EquipOnce()
				autoNext = os.clock() + 10
			end
			task.wait(0.1)
		end
	end

	function win:AutoEquip(on)
		on = on and true or false
		if on == autoOn then
			return autoOn
		end
		autoOn = on
		autoGen += 1
		if not on or destroyed then
			return autoOn
		end
		local gen = autoGen
		task.spawn(function()
			win:EquipOnce()
			autoNext = os.clock() + 10
			autoLoop(gen)
		end)
		return autoOn
	end

	function win:IsAutoEquip()
		return autoOn
	end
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

	local function place()
		local v2 = viewport()
		local limX = math.max(0, v2.X - WW)
		local limY = math.max(0, v2.Y - WH)
		winBag.x = math.clamp(winBag.x, 0, limX)
		winBag.y = math.clamp(winBag.y, 0, limY)
		main.Position = UDim2.fromOffset(winBag.x, winBag.y)
		winPos = Vector2.new(winBag.x, winBag.y)
	end

	local function clampIcon()
		local v2 = viewport()
		local sz = icon.AbsoluteSize
		local lx = math.max(0, v2.X - sz.X)
		local ly = math.max(0, v2.Y - sz.Y)
		iconBag.x = math.clamp(iconBag.x, 0, lx)
		iconBag.y = math.clamp(iconBag.y, 0, ly)
		icon.Position = UDim2.fromOffset(iconBag.x, iconBag.y)
	end

	local function applySize()
		local v2 = viewport()
		local w = math.min(460, math.max(300, math.floor(v2.X) - 28))
		local full = math.min(400, math.max(250, math.floor(v2.Y) - 110))
		WW = w
		WH = small and 44 or full
		main.Size = UDim2.fromOffset(WW, WH)
		body.Visible = not small
		rail.Visible = not small
		searchWrap.Visible = not small
		if winPos then place() end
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
			local f = row.Frame
			if f and f.Parent then
				if q == "" then
					f.Visible = true
				else
					f.Visible = string.find(row.Text, q, 1, true) ~= nil
				end
			end
		end
	end

	search:GetPropertyChangedSignal("Text"):Connect(function()
		query = string.lower(search.Text or "")
		filter()
	end)

	local function show()
		if destroyed or vis then return end
		vis = true
		serial += 1
		small = false
		applySize()

		if not winPos then
			local v2 = viewport()
			winBag.x = math.floor((v2.X - WW) / 2)
			winBag.y = math.floor((v2.Y - WH) / 2)
		end
		place()

		main.Visible = true
		sc.Scale = 0.92
		mainLine.Transparency = 1
		iconLine.Transparency = 0.6
		tw(sc, 0.2, { Scale = 1 }, Enum.EasingStyle.Back)
		tw(mainLine, 0.2, { Transparency = 0 })
	end

	local function hide()
		if destroyed or not vis then return end
		vis = false
		serial += 1
		local mine = serial
		iconLine.Transparency = 0.2
		tw(sc, 0.13, { Scale = 0.94 },
			Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		tw(mainLine, 0.13, { Transparency = 1 })
		task.delay(0.14, function()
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
	end)

	local function iconHold(on)
		tw(iconLine, 0.09, {
			Transparency = on and 0 or 0.2,
			Thickness = on and 2.5 or 1.5,
		})
		tw(icon, 0.09, {
			BackgroundColor3 = on and Theme.FieldOn or Theme.Panel,
		})
	end

	local stopIcon = draggable(icon, icon, iconBag, flip, iconHold)

	local stopGrip = draggable(main, grip, winBag, nil, function(on)
		winPos = Vector2.new(winBag.x, winBag.y)
		tw(mainLine, 0.09, {
			Color = on and Theme.Accent or Theme.Line,
			Transparency = on and 0.4 or 0,
		})
	end)

	win.Gui = main

	function win:SetTitle(t)
		title.Text = tostring(t)
	end

	local cam = workspace.CurrentCamera
	if cam then
		cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			if destroyed then return end
			clampIcon()
			if vis then applySize() end
		end)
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
				tw(b, 0.1, { BackgroundColor3 = Theme.FieldOn })
			end)
			b.MouseLeave:Connect(function()
				tw(b, 0.1, { BackgroundColor3 = Theme.Field })
			end)
			b.MouseButton1Click:Connect(function()
				tw(b, 0.08, { BackgroundColor3 = Theme.AccentDim })
				task.delay(0.1, function()
					tw(b, 0.16, { BackgroundColor3 = Theme.Field })
				end)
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
				Active = false,
				ZIndex = 202,
				Parent = row,
			})
			round(pill, 9)

			local dot = create("Frame", {
				Size = UDim2.fromOffset(12, 12),
				Position = UDim2.fromOffset(3, 3),
				BackgroundColor3 = Theme.Text,
				BorderSizePixel = 0,
				Active = false,
				ZIndex = 203,
				Parent = pill,
			})
			round(dot, 6)

			local hit = create("TextButton", {
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = Theme.Field,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Text = "",
				AutoButtonColor = false,
				Active = true,
				ZIndex = 204,
				Parent = row,
			})

			local api = {}

			local function draw(anim)
				local x = state and 19 or 3
				local col = state and Theme.Accent or Theme.FieldOn
				if not anim then
					pill.BackgroundColor3 = col
					dot.Position = UDim2.fromOffset(x, 3)
					return
				end
				tw(pill, 0.16, { BackgroundColor3 = col })
				tw(dot, 0.18, { Position = UDim2.fromOffset(x, 3) },
					Enum.EasingStyle.Back)
			end

			draw(false)

			function api.Set(v, fire)
				state = v and true or false
				draw(true)
				if fire and fn then task.spawn(fn, state) end
			end

			function api.Value()
				return state
			end

			local gap = 0
			hit.MouseButton1Click:Connect(function()
				local now = os.clock()
				if now - gap < 0.12 then return end
				gap = now
				state = not state
				draw(true)
				if fn then task.spawn(fn, state) end
			end)

			register(row, text)
			return api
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
				Active = false,
				Parent = grab,
			})
			round(track, 2)

			local fill = create("Frame", {
				Size = UDim2.fromScale(0, 1),
				BackgroundColor3 = Theme.Accent,
				BorderSizePixel = 0,
				Active = false,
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
				if fn then pcall(fn, val) end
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
				tw(line, 0.12, { Color = Theme.Accent, Transparency = 0 })
			end)
			box.FocusLost:Connect(function(enter)
				tw(line, 0.12, {
					Color = Theme.Line,
					Transparency = 0.45,
				})
				if enter then send() end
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
		autoOn = false
		autoGen += 1
		capOff()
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
	_G.Redz = ui

	local tab = ui:CreateTab("Main")
	tab:Section("Pets")
	local tgl
	tgl = tab:Toggle("Auto Equip Best", false, function(on)
		ui:AutoEquip(on)
		local real = ui:IsAutoEquip()
		if tgl and tgl.Value() ~= real then tgl.Set(real, false) end
	end)
	tab:Label("Equips best every 10s while on.")
	tab:Button("Equip Best Now", function()
		ui:EquipOnce()
	end)
	tab:Button("Hide window", function()
		ui:Hide()
	end)

	local about = ui:CreateTab("About")
	about:Section("Info")
	about:Label("Icon and header drag on first touch.")
	about:Label("Drag keeps tracking outside the frame.")
	about:Button("Destroy UI", function()
		ui:Destroy()
	end)

	ui:Show()
end, debug.traceback)

if not ok then
	warn("[Redz] build failed:\n" .. tostring(err))
	return
end

print("[Redz] loaded")
