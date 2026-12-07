-- RedzUI.lua - mobile + PC
-- Icon toggles the window. Offset-only coords, delta drag, no teleport.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

local TAP_LIMIT = 8
local TAP_TIME = 0.7
local TAP_GAP = 0.22

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
	for _ = 1, 200 do
		task.wait(0.05)
		LocalPlayer = Players.LocalPlayer
		if LocalPlayer then break end
	end
end
if not LocalPlayer then
	warn("[Redz] no LocalPlayer")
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
	warn("[Redz] no PlayerGui")
	return
end

local Theme = {
	Bg = Color3.fromRGB(18, 18, 23),
	Header = Color3.fromRGB(25, 25, 32),
	Row = Color3.fromRGB(30, 30, 38),
	RowOn = Color3.fromRGB(42, 42, 54),
	Line = Color3.fromRGB(52, 52, 66),
	Accent = Color3.fromRGB(138, 105, 255),
	AccentDim = Color3.fromRGB(74, 58, 138),
	Text = Color3.fromRGB(236, 236, 246),
	Muted = Color3.fromRGB(150, 150, 168),
	Red = Color3.fromRGB(230, 78, 92),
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
	TweenService:Create(inst, info, goal):Play()
end

local function viewport()
	local cam = workspace.CurrentCamera
	local v = cam and cam.ViewportSize
	if v and v.X > 120 and v.Y > 120 then return v end
	return Vector2.new(1280, 720)
end

-- clamp in offset space: frame size is offset-only, so this is exact
local function limitOf(frame)
	local v = viewport()
	local w = frame.Size.X.Offset
	local h = frame.Size.Y.Offset
	return math.max(0, v.X - w), math.max(0, v.Y - h)
end

local function isPress(i)
	return i.UserInputType == Enum.UserInputType.MouseButton1
		or i.UserInputType == Enum.UserInputType.Touch
end

local function isMove(i)
	return i.UserInputType == Enum.UserInputType.MouseMovement
		or i.UserInputType == Enum.UserInputType.Touch
end

-- Position offsets are the truth. Nothing is read from AbsolutePosition,
-- so GUI inset and parent space can never shift the frame.
local function draggable(frame, handle, onTap, onHold)
	local conns = {}
	local down = false
	local moved = 0
	local at = 0
	local base
	local last
	local gapAt = 0

	local function keep(sig, fn)
		conns[#conns + 1] = sig:Connect(fn)
	end

	local function tap()
		if not onTap then return end
		if moved > TAP_LIMIT or (os.clock() - at) > TAP_TIME then return end
		if (os.clock() - gapAt) < TAP_GAP then return end
		gapAt = os.clock()
		onTap()
	end

	local function put(x, y)
		frame.Position = UDim2.fromOffset(math.floor(x), math.floor(y))
	end

	keep(handle.InputBegan, function(i)
		if not isPress(i) then return end
		down = true
		moved = 0
		at = os.clock()
		base = Vector2.new(frame.Position.X.Offset, frame.Position.Y.Offset)
		last = nil
		if onHold then onHold(true) end
	end)

	keep(handle.InputChanged, function(i)
		if not down or not isMove(i) then return end
		local p = Vector2.new(i.Position.X, i.Position.Y)
		if not last or (p - last).Magnitude > 180 then
			last = p
			return
		end
		local d = p - last
		last = p
		if d.Magnitude < 0.01 then return end
		moved = math.max(moved, d.Magnitude)
		local limX, limY = limitOf(frame)
		local nx = base.X + d.X
		local ny = base.Y + d.Y
		local cx = math.clamp(nx, 0, limX)
		local cy = math.clamp(ny, 0, limY)
		if nx ~= cx then base = Vector2.new(cx, base.Y) end
		if ny ~= cy then base = Vector2.new(base.X, cy) end
		put(cx, cy)
	end)

	local function up()
		if not down then return end
		down = false
		base = nil
		last = nil
		if onHold then onHold(false) end
		tap()
	end

	keep(handle.InputEnded, function(i)
		if isPress(i) then up() end
	end)
	keep(handle.Activated, function()
		if not down then tap() end
	end)
	keep(handle.TouchTap, function() tap() end)

	return function()
		down = false
		for _, c in ipairs(conns) do
			pcall(function() c:Disconnect() end)
		end
		table.clear(conns)
	end
end

local function parentFor()
	if gethui then
		local ok, h = pcall(gethui)
		if ok and h then return h, "gethui" end
	end
	local ok, core = pcall(function()
		return game:GetService("CoreGui")
	end)
	if ok and core then return core, "core" end
	return playerGui, "gui"
end

local host, hostKind = parentFor()

local screen = create("ScreenGui", {
	Name = "RedzUI",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Global,
	DisplayOrder = 2147483000,
})

do
	local ok = pcall(function() screen.Parent = host end)
	if not ok or not screen.Parent then
		pcall(function() screen.Parent = playerGui end)
		hostKind = "gui"
	end
	if not screen.Parent then
		warn("[Redz] could not attach")
		return
	end
end

local Redz = { Theme = Theme }
_G.Redz = Redz

function Redz:Window(opts)
	opts = opts or {}
	local win = {}
	local destroyed = false
	local serial = 0
	local vis = false
	local winPos

	local v = viewport()
	local WW = math.min(520, math.max(300, math.floor(v.X) - 28))
	local WH = math.min(340, math.max(240, math.floor(v.Y) - 110))

	-- icon: round, offset-only position from the start
	local icon = create("TextButton", {
		Name = "Icon",
		Size = UDim2.fromOffset(52, 52),
		Position = UDim2.fromOffset(18, math.floor(v.Y / 2) - 26),
		BackgroundColor3 = Theme.Header,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Active = true,
		ZIndex = 400,
		Parent = screen,
	})
	round(icon, 26)
	local iconLine = stroke(icon, Theme.Accent, 1.5, 0.25)

	create("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = FONT_BOLD,
		Text = "R",
		TextColor3 = Theme.Accent,
		TextSize = 22,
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

	local bar = create("Frame", {
		Size = UDim2.new(1, 0, 0, 46),
		BackgroundColor3 = Theme.Header,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 201,
		Parent = main,
	})
	round(bar, 14)

	local nameLabel = create("TextLabel", {
		Size = UDim2.new(1, -110, 1, 0),
		Position = UDim2.fromOffset(16, 0),
		BackgroundTransparency = 1,
		Font = FONT_BOLD,
		Text = opts.Title or "Redz Hub",
		TextColor3 = Theme.Text,
		TextSize = 15,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextXAlignment = Enum.TextXAlignment.Left,
		Active = false,
		ZIndex = 202,
		Parent = bar,
	})

	local grip = create("TextButton", {
		Size = UDim2.new(1, -54, 1, 0),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		Active = true,
		ZIndex = 201,
		Parent = bar,
	})

	local shut = create("TextButton", {
		Size = UDim2.fromOffset(30, 30),
		Position = UDim2.new(1, -38, 0, 8),
		BackgroundColor3 = Theme.Row,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = FONT_BOLD,
		Text = "X",
		TextColor3 = Theme.Muted,
		TextSize = 13,
		Active = true,
		ZIndex = 203,
		Parent = bar,
	})
	round(shut, 8)
	shut.MouseEnter:Connect(function()
		tw(shut, 0.12, { BackgroundColor3 = Theme.Red })
		tw(shut, 0.12, { TextColor3 = Theme.Text })
	end)
	shut.MouseLeave:Connect(function()
		tw(shut, 0.12, { BackgroundColor3 = Theme.Row })
		tw(shut, 0.12, { TextColor3 = Theme.Muted })
	end)
		local railW = math.min(140, math.max(88, math.floor(WW * 0.3)))

	local function applySize()
		local v2 = viewport()
		local w = math.min(520, math.max(300, math.floor(v2.X) - 28))
		local h = math.min(340, math.max(240, math.floor(v2.Y) - 110))
		if w == WW and h == WH then return end
		WW, WH = w, h
		railW = math.min(140, math.max(88, math.floor(WW * 0.3)))
		main.Size = UDim2.fromOffset(WW, WH)
		rail.Size = UDim2.new(0, railW, 1, -56)
		body.Position = UDim2.fromOffset(railW + 12, 50)
		body.Size = UDim2.new(1, -(railW + 20), 1, -56)
	end

	local rail = create("ScrollingFrame", {
		Size = UDim2.new(0, railW, 1, -56),
		Position = UDim2.fromOffset(8, 50),
		BackgroundColor3 = Theme.Header,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = Theme.Line,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 201,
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
	rail.UIListLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center

	local body = create("Frame", {
		Size = UDim2.new(1, -(railW + 20), 1, -56),
		Position = UDim2.fromOffset(railW + 12, 50),
		BackgroundColor3 = Theme.Row,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 201,
		Parent = main,
	})
	round(body, 10)

	local pages = {}
	local n = 0
	local current

	local function pick(btn)
		if current == btn then return end
		if current then
			tw(current, 0.14, { BackgroundColor3 = Theme.Header })
			tw(current, 0.14, { TextColor3 = Theme.Muted })
		end
		current = btn
		tw(btn, 0.14, { BackgroundColor3 = Theme.Row })
		tw(btn, 0.14, { TextColor3 = Theme.Text })
		for id, p in pairs(pages) do
			p.Visible = id == btn
		end
	end

	local function show()
		if destroyed or vis then return end
		vis = true
		serial += 1
		applySize()

		local size = Vector2.new(WW, WH)
		if not winPos then
			local v2 = viewport()
			winPos = Vector2.new(math.floor((v2.X - WW) / 2),
				math.floor((v2.Y - WH) / 2))
		end
		local limX = math.max(0, viewport().X - WW)
		local limY = math.max(0, viewport().Y - WH)
		winPos = Vector2.new(math.clamp(winPos.X, 0, limX), math.clamp(winPos.Y, 0, limY))
		main.Position = UDim2.fromOffset(math.floor(winPos.X), math.floor(winPos.Y))

		main.Visible = true
		sc.Scale = 0.9
		mainLine.Transparency = 1
		iconLine.Transparency = 0.65
		tw(sc, 0.26, { Scale = 1 }, Enum.EasingStyle.Back)
		tw(mainLine, 0.24, { Transparency = 0 })
	end

	local function hide()
		if destroyed or not vis then return end
		vis = false
		serial += 1
		local mine = serial
		iconLine.Transparency = 0.25
		tw(sc, 0.15, { Scale = 0.92 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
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

	local function iconHold(on)
		tw(iconLine, 0.14, {
			Transparency = on and 0 or 0.25,
			Thickness = on and 2.5 or 1.5,
		})
		tw(icon, 0.14, { BackgroundColor3 = on and Theme.RowOn or Theme.Header })
	end

	local function gripHold(on)
		tw(mainLine, 0.14, {
			Color = on and Theme.Accent or Theme.Line,
			Transparency = on and 0.4 or 0,
		})
	end

	local stopIcon = draggable(icon, icon, flip, iconHold)
	local stopGrip = draggable(main, grip, nil, function(on)
		if not on then
			winPos = Vector2.new(main.Position.X.Offset, main.Position.Y.Offset)
		end
		gripHold(on)
	end)

	win.Gui = main

	function win:SetTitle(t)
		nameLabel.Text = tostring(t)
	end

	function win:CreateTab(name)
		n += 1
		local btn = create("TextButton", {
			Size = UDim2.new(1, 0, 0, 32),
			LayoutOrder = n,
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
			ZIndex = 201,
			Parent = rail,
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
			ScrollBarImageColor3 = Theme.Line,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ZIndex = 201,
			Parent = body,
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
		pages[btn] = page
		btn.MouseButton1Click:Connect(function() pick(btn) end)
		if not current then pick(btn) end

		local tab = {}
		local function nextOrder()
			n += 1
			return n
		end

		function tab:Section(text)
			local row = create("Frame", {
				Size = UDim2.new(1, 0, 0, 20),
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
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextXAlignment = Enum.TextXAlignment.Left,
				Active = false,
				Parent = row,
			})
			return row
		end

		function tab:Label(text)
			return create("TextLabel", {
				Size = UDim2.new(1, 0, 0, 18),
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
		end

		function tab:Button(text, fn)
			local b = create("TextButton", {
				Size = UDim2.new(1, 0, 0, 33),
				BackgroundColor3 = Theme.Header,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				Font = FONT,
				Text = tostring(text),
				TextColor3 = Theme.Text,
				TextSize = 13,
				TextTruncate = Enum.TextTruncate.AtEnd,
				LayoutOrder = nextOrder(),
				Active = true,
				Parent = page,
			})
			round(b, 8)
			stroke(b, Theme.Line, 1, 0.4)
			b.MouseEnter:Connect(function()
				tw(b, 0.12, { BackgroundColor3 = Theme.RowOn })
			end)
			b.MouseLeave:Connect(function()
				tw(b, 0.12, { BackgroundColor3 = Theme.Header })
			end)
			b.Activated:Connect(function()
				tw(b, 0.1, { BackgroundColor3 = Theme.AccentDim })
				task.delay(0.11, function()
					tw(b, 0.18, { BackgroundColor3 = Theme.Header })
				end)
			end)
			b.MouseButton1Click:Connect(function()
				if fn then task.spawn(fn) end
			end)
			return b
		end

		function tab:Toggle(text, on, fn)
			local state = on and true or false
			local row = create("Frame", {
				Size = UDim2.new(1, 0, 0, 33),
				BackgroundColor3 = Theme.Header,
				BorderSizePixel = 0,
				LayoutOrder = nextOrder(),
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

			local pill = create("Frame", {
				Size = UDim2.fromOffset(38, 20),
				Position = UDim2.new(1, -50, 0.5, -10),
				BackgroundColor3 = Theme.RowOn,
				BorderSizePixel = 0,
				Parent = row,
			}, { create("UICorner", { CornerRadius = UDim.new(1, 0) }) })

			local dot = create("Frame", {
				Size = UDim2.fromOffset(14, 14),
				Position = UDim2.fromOffset(3, 3),
				BackgroundColor3 = Theme.Text,
				BorderSizePixel = 0,
				Parent = pill,
			}, { create("UICorner", { CornerRadius = UDim.new(1, 0) }) })

			local hit = create("TextButton", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Text = "",
				Active = true,
				Parent = row,
			})

			local function draw(anim)
				local x = state and 21 or 3
				if not anim then
					pill.BackgroundColor3 = state and Theme.Accent or Theme.RowOn
					dot.Position = UDim2.fromOffset(x, 3)
					return
				end
				tw(pill, 0.18, {
					BackgroundColor3 = state and Theme.Accent or Theme.RowOn,
				})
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

			return hit
		end

		function tab:Slider(text, min, max, def, step, fn)
			min = tonumber(min) or 0
			max = tonumber(max) or 100
			if max <= min then max = min + 1 end
			step = tonumber(step) or 1
			if step <= 0 then step = (max - min) / 100 end
			local val = math.clamp(tonumber(def) or min, min, max)

			local row = create("Frame", {
				Size = UDim2.new(1, 0, 0, 48),
				BackgroundColor3 = Theme.Header,
				BorderSizePixel = 0,
				LayoutOrder = nextOrder(),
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

			local read = create("TextLabel", {
				Size = UDim2.fromOffset(46, 22),
				Position = UDim2.new(1, -58, 0, 4),
				BackgroundTransparency = 1,
				Font = FONT,
				Text = tostring(val),
				TextColor3 = Theme.Muted,
				TextSize = 12,
				TextXAlignment = Enum.TextXAlignment.Right,
				Active = false,
				Parent = row,
			})

			local grab = create("TextButton", {
				Size = UDim2.new(1, -24, 0, 22),
				Position = UDim2.fromOffset(12, 25),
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
				BackgroundColor3 = Theme.RowOn,
				BorderSizePixel = 0,
				Parent = grab,
			})
			round(track, 3)

			local fill = create("Frame", {
				Size = UDim2.fromScale(0, 1),
				BackgroundColor3 = Theme.Accent,
				BorderSizePixel = 0,
				Parent = track,
			}, { create("UICorner", { CornerRadius = UDim.new(1, 0) }) })

			local held = false
			local api = {}

			local function draw(smooth)
				local a = (max > min) and ((val - min) / (max - min)) or 0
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
				local raw = min + (max - min) * a
				local nv = math.clamp(math.floor(raw / step + 0.5) * step, min, max)
				if nv == val then return end
				val = nv
				draw(false)
				if fn then fn(val) end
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
				val = math.clamp(tonumber(v) or min, min, max)
				draw(true)
				if fire and fn then task.spawn(fn, val) end
			end

			function api.Value()
				return val
			end

			return api
		end

		function tab:Input(placeholder, text, fn)
			local row = create("Frame", {
				Size = UDim2.new(1, 0, 0, 50),
				BackgroundTransparency = 1,
				LayoutOrder = nextOrder(),
				Parent = page,
			})
			create("TextLabel", {
				Size = UDim2.new(1, 0, 0, 18),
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
			local box = create("TextBox", {
				Size = UDim2.new(1, 0, 0, 27),
				Position = UDim2.fromOffset(0, 19),
				BackgroundColor3 = Theme.Header,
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
			round(box, 8)
			create("UIPadding", { PaddingLeft = UDim.new(0, 10), Parent = box })
			local line = stroke(box, Theme.Line, 1, 0.4)

			local function send()
				if not fn then return end
				local v = box.Text
				task.spawn(fn, v)
			end

			box.Focused:Connect(function()
				tw(line, 0.14, { Color = Theme.Accent, Transparency = 0 })
			end)
			box.FocusLost:Connect(function(enter)
				tw(line, 0.14, { Color = Theme.Line, Transparency = 0.4 })
				if enter then send() end
			end)
			box:GetPropertyChangedSignal("Text"):Connect(function()
				if box.Text:sub(-1) == "\n" then
					box.Text = box.Text:sub(1, -2)
					send()
				end
			end)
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
		stopIcon()
		stopGrip()
		pcall(function() screen:Destroy() end)
		if _G.Redz == Redz then _G.Redz = nil end
	end

	return win
end

local ok, err = xpcall(function()
	local ui = Redz:Window({ Title = "Redz Hub" })

	local home = ui:CreateTab("Home")
	home:Section("Main")
	home:Label("Tap R to open. X hides it - state is kept.")
	home:Toggle("Example toggle", true, function(v)
		print("toggle", v)
	end)
	home:Slider("Example slider", 0, 100, 40, 1, function(v)
		print("slider", v)
	end)
	home:Input("type...", "Example input", function(t)
		print("input", t)
	end)
	home:Button("Hide window", function() ui:Hide() end)

	local about = ui:CreateTab("About")
	about:Section("Build")
	about:Label("Offset-only coords, delta drag, no drift.")
	about:Button("Destroy UI", function() ui:Destroy() end)

	ui:Show()
end, debug.traceback)

if not ok then
	warn("[Redz] build failed:\n" .. tostring(err))
	return
end

print(("[Redz] loaded (%s)"):format(hostKind))
