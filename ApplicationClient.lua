-- ApplicationClient (ModuleScript)
-- Full-screen premium Application Center client UI

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local module = {}
module.answerState = {}
module.state = {
	currentApp = nil,
	currentView = "",
	isSubmitting = false,
	isPolling = false,
	questionRefs = {},
	drafts = {},
	connections = {},
	focusedAntiPasteBox = nil,
	pasteIntent = false,
	inputGuardBound = false,
}

local THEME = {
	BG = Color3.fromRGB(10, 12, 18),
	PANEL = Color3.fromRGB(19, 24, 35),
	PANEL_SOFT = Color3.fromRGB(27, 33, 46),
	BORDER = Color3.fromRGB(56, 68, 90),
	ACCENT = Color3.fromRGB(79, 135, 255),
	ACCENT_SOFT = Color3.fromRGB(56, 96, 182),
	TEXT = Color3.fromRGB(237, 242, 252),
	SUBTEXT = Color3.fromRGB(158, 170, 193),
	MUTED = Color3.fromRGB(105, 120, 145),
	SUCCESS = Color3.fromRGB(34, 197, 94),
	ERROR = Color3.fromRGB(239, 68, 68),
	WARNING = Color3.fromRGB(245, 158, 11),
}

local FONT = {
	HEADING = Enum.Font.GothamBold,
	SEMIBOLD = Enum.Font.GothamSemibold,
	BODY = Enum.Font.GothamMedium,
}

local CONFIG_DEFAULT_SINGLE_LINE_MAX_LENGTH = 300
local CONFIG_DEFAULT_MULTILINE_MAX_LENGTH = 2200
local CONFIG_PASTE_DETECTION_THRESHOLD = 3
local CONFIG_MAX_POLLING_ATTEMPTS = 90
local CONFIG_SCROLL_OFFSET_FOR_ERROR = 70
local CONFIG_POLL_INTERVAL_INITIAL = 2
local CONFIG_POLL_INTERVAL_MAX = 6
local CONFIG_POLL_BACKOFF_STEP_SIZE = 20

local function trackConnection(connection)
	table.insert(module.state.connections, connection)
	return connection
end

local function disconnectConnections()
	for _, c in ipairs(module.state.connections) do
		if c and c.Disconnect then
			c:Disconnect()
		end
	end
	table.clear(module.state.connections)
end

local function create(className, props, parent)
	local inst = Instance.new(className)
	for k, v in pairs(props or {}) do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function corner(parent, radius)
	return create("UICorner", { CornerRadius = UDim.new(0, radius or 10) }, parent)
end

local function stroke(parent, color, thickness, transparency)
	return create("UIStroke", {
		Color = color or THEME.BORDER,
		Thickness = thickness or 1,
		Transparency = transparency or 0.4,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

local function padding(parent, x, y)
	return create("UIPadding", {
		PaddingLeft = UDim.new(0, x),
		PaddingRight = UDim.new(0, x),
		PaddingTop = UDim.new(0, y),
		PaddingBottom = UDim.new(0, y),
	}, parent)
end

local function tween(instance, duration, goals)
	local tw = TweenService:Create(instance, TweenInfo.new(duration or 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goals)
	tw:Play()
	return tw
end

local function getRF(name)
	return ReplicatedStorage:WaitForChild(name, 10)
end

local function safeInvoke(name, ...)
	local rf = getRF(name)
	if not rf then
		return nil, "Remote unavailable: " .. name
	end
	local ok, result = pcall(function()
		return rf:InvokeServer(...)
	end)
	if not ok then
		return nil, tostring(result)
	end
	return result, nil
end

local function copyMap(t)
	local out = {}
	for k, v in pairs(t or {}) do
		out[k] = v
	end
	return out
end

local function isPasteDetected(currentText, previousText, pasteIntent)
	return pasteIntent or (#currentText - #previousText > CONFIG_PASTE_DETECTION_THRESHOLD and #previousText > 0)
end

local function calculateErrorScrollPosition(errorAbsoluteY, scrollAbsoluteY)
	return math.max(errorAbsoluteY - scrollAbsoluteY - CONFIG_SCROLL_OFFSET_FOR_ERROR, 0)
end

local UI = {}

function UI.label(parent, opts)
	return create("TextLabel", {
		BackgroundTransparency = 1,
		Size = opts.size or UDim2.new(1, 0, 0, opts.height or 20),
		AutomaticSize = opts.autoY and Enum.AutomaticSize.Y or Enum.AutomaticSize.None,
		Text = opts.text or "",
		TextWrapped = opts.wrap == true,
		Font = opts.font or FONT.BODY,
		TextSize = opts.textSize or 14,
		TextColor3 = opts.color or THEME.TEXT,
		TextXAlignment = opts.alignX or Enum.TextXAlignment.Left,
		TextYAlignment = opts.alignY or Enum.TextYAlignment.Top,
		LayoutOrder = opts.layoutOrder or 0,
	}, parent)
end

function UI.card(parent, opts)
	local frame = create("Frame", {
		Name = opts.name or "Card",
		Size = opts.size or UDim2.new(1, 0, 0, opts.height or 100),
		AutomaticSize = opts.autoY and Enum.AutomaticSize.Y or Enum.AutomaticSize.None,
		BackgroundColor3 = opts.background or THEME.PANEL,
		BorderSizePixel = 0,
		LayoutOrder = opts.layoutOrder or 0,
		ClipsDescendants = opts.clips == true,
	}, parent)
	corner(frame, opts.radius or 12)
	stroke(frame, opts.strokeColor or THEME.BORDER, opts.strokeThickness or 1, opts.strokeTransparency or 0.4)
	padding(frame, opts.padX or 14, opts.padY or 12)
	return frame
end

function UI.button(parent, opts)
	local btn = create("TextButton", {
		Size = opts.size or UDim2.new(0, 150, 0, 42),
		BackgroundColor3 = opts.background or THEME.ACCENT,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = opts.layoutOrder or 0,
	}, parent)
	corner(btn, opts.radius or 10)
	stroke(btn, opts.strokeColor or Color3.fromRGB(255, 255, 255), 1, 0.84)
	padding(btn, 12, 8)

	local label = UI.label(btn, {
		size = UDim2.new(1, 0, 1, 0),
		text = opts.text or "Button",
		font = opts.font or FONT.SEMIBOLD,
		textSize = opts.textSize or 14,
		color = opts.textColor or THEME.TEXT,
		alignX = Enum.TextXAlignment.Center,
		alignY = Enum.TextYAlignment.Center,
	})

	local state = {
		disabled = opts.disabled == true,
		loading = false,
		baseText = label.Text,
		baseColor = btn.BackgroundColor3,
	}

	local function apply()
		btn.Active = not (state.disabled or state.loading)
		btn.BackgroundTransparency = state.disabled and 0.2 or 0
		label.TextColor3 = state.disabled and THEME.MUTED or (opts.textColor or THEME.TEXT)
		btn.BackgroundColor3 = state.disabled and THEME.PANEL_SOFT or state.baseColor
	end

	trackConnection(btn.MouseEnter:Connect(function()
		if state.disabled or state.loading then
			return
		end
		tween(btn, 0.12, { BackgroundColor3 = opts.hoverBackground or THEME.ACCENT_SOFT })
	end))
	trackConnection(btn.MouseLeave:Connect(function()
		if state.disabled or state.loading then
			return
		end
		tween(btn, 0.12, { BackgroundColor3 = state.baseColor })
	end))

	local api = { button = btn, label = label }
	function api.setText(text)
		label.Text = text
		state.baseText = text
	end
	function api.setDisabled(value)
		state.disabled = value == true
		apply()
	end
	function api.setLoading(value, loadingText)
		state.loading = value == true
		label.Text = state.loading and (loadingText or "Loading...") or state.baseText
		apply()
	end
	apply()
	return api
end

function UI.toast(text, isError)
	if not module.ToastHolder then
		return
	end
	local toast = UI.card(module.ToastHolder, {
		size = UDim2.new(0, 360, 0, 52),
		background = isError and Color3.fromRGB(58, 22, 22) or Color3.fromRGB(20, 52, 40),
		strokeColor = isError and THEME.ERROR or THEME.SUCCESS,
		radius = 10,
		padX = 10,
		padY = 8,
	})
	toast.BackgroundTransparency = 1
	UI.label(toast, { size = UDim2.new(1, 0, 1, 0), text = text, wrap = true, textSize = 13, font = FONT.SEMIBOLD })
	tween(toast, 0.18, { BackgroundTransparency = 0 })
	task.delay(3, function()
		if toast.Parent then
			local tw = tween(toast, 0.18, { BackgroundTransparency = 1 })
			tw.Completed:Wait()
			if toast.Parent then
				toast:Destroy()
			end
		end
	end)
end

local function renderModal(size, closeOnOutside)
	local overlay = create("TextButton", {
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.35,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 80,
	}, module.Screen)
	local card = UI.card(overlay, {
		size = size or UDim2.new(0, 420, 0, 260),
		background = THEME.PANEL,
		radius = 14,
		padX = 16,
		padY = 14,
	})
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.new(0.5, 0, 0.5, 0)
	card.ZIndex = 81
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10) }, card)

	local closed = false
	local function close()
		if closed then
			return
		end
		closed = true
		overlay:Destroy()
	end
	trackConnection(overlay.MouseButton1Click:Connect(function()
		if closeOnOutside ~= false then
			close()
		end
	end))
	return card, close
end

local function confirmDialog(title, message, onConfirm)
	local card, close = renderModal(UDim2.new(0, 430, 0, 220), false)
	UI.label(card, { text = title or "Confirm", font = FONT.HEADING, textSize = 20, height = 24, layoutOrder = 1 })
	UI.label(card, { text = message or "Are you sure?", textSize = 14, color = THEME.SUBTEXT, wrap = true, autoY = true, layoutOrder = 2 })
	local actions = create("Frame", { Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, LayoutOrder = 3 }, card)
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 8),
	}, actions)
	local cancel = UI.button(actions, { text = "Cancel", size = UDim2.new(0, 104, 0, 40), background = THEME.PANEL_SOFT })
	local confirm = UI.button(actions, { text = "Confirm", size = UDim2.new(0, 120, 0, 40), background = THEME.ACCENT })
	trackConnection(cancel.button.MouseButton1Click:Connect(close))
	trackConnection(confirm.button.MouseButton1Click:Connect(function()
		close()
		if onConfirm then
			onConfirm()
		end
	end))
end

local function errorToString(err)
	if type(err) == "table" then
		return err.message or HttpService:JSONEncode(err)
	end
	return tostring(err or "Unknown error")
end

function module.clearContainer()
	for _, child in ipairs(module.Container:GetChildren()) do
		child:Destroy()
	end
	module.state.questionRefs = {}
end

local function setDraft()
	if module.state.currentApp and module.state.currentApp.id then
		module.state.drafts[module.state.currentApp.id] = copyMap(module.answerState)
	end
end

function module.initUI()
	disconnectConnections()
	local old = playerGui:FindFirstChild("ApplicationCenter")
	if old then
		old:Destroy()
	end

	local screen = create("ScreenGui", {
		Name = "ApplicationCenter",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 100,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)

	local bg = create("Frame", { Size = UDim2.new(1, 0, 1, 0), BackgroundColor3 = THEME.BG, BorderSizePixel = 0 }, screen)
	create("UIGradient", {
		Rotation = 120,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(10, 12, 18)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(15, 20, 30)),
		}),
	}, bg)

	local shell = UI.card(bg, {
		size = UDim2.new(1, -26, 1, -26),
		background = THEME.PANEL,
		radius = 18,
		padX = 14,
		padY = 14,
	})
	shell.Position = UDim2.new(0, 13, 0, 13)
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10) }, shell)

	local top = UI.card(shell, { size = UDim2.new(1, 0, 0, 74), background = THEME.PANEL_SOFT, radius = 14, padX = 16, padY = 12, layoutOrder = 1 })
	local topList = create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 12),
	}, top)

	local brand = create("Frame", { Size = UDim2.new(1, -220, 1, 0), BackgroundTransparency = 1 }, top)
	UI.label(brand, { text = "Application Center", font = FONT.HEADING, textSize = 26, height = 28 })
	UI.label(brand, {
		text = "Premium candidate intake with AI grading",
		color = THEME.SUBTEXT,
		textSize = 13,
		height = 18,
		size = UDim2.new(1, 0, 0, 18),
		layoutOrder = 2,
	})

	local actions = create("Frame", { Size = UDim2.new(0, 200, 1, 0), BackgroundTransparency = 1 }, top)
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 8),
	}, actions)
	local closeBtn = UI.button(actions, { text = "Close", size = UDim2.new(0, 90, 0, 38), background = THEME.PANEL })
	trackConnection(closeBtn.button.MouseButton1Click:Connect(function()
		confirmDialog("Close Application Center", "The panel will close. Session drafts remain available until you leave.", function()
			screen:Destroy()
		end)
	end))

	local content = create("Frame", { Size = UDim2.new(1, 0, 1, -84), BackgroundTransparency = 1, LayoutOrder = 2 }, shell)
	local toastHolder = create("Frame", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -20, 1, -20),
		Size = UDim2.new(0, 380, 1, -130),
		BackgroundTransparency = 1,
		ZIndex = 120,
	}, bg)
	create("UIListLayout", { VerticalAlignment = Enum.VerticalAlignment.Bottom, HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 8) }, toastHolder)

	module.Screen = screen
	module.Container = content
	module.ToastHolder = toastHolder
end

local function updateScrollCanvas(scroll, layout)
	local function update()
		scroll.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + 12)
	end
	update()
	trackConnection(layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(update))
end

local function setQuestionError(qid, message)
	local ref = module.state.questionRefs[qid]
	if not ref then
		return
	end
	ref.error.Text = message or ""
	ref.error.Visible = message and message ~= "" or false
	local line = ref.card:FindFirstChildOfClass("UIStroke")
	if line then
		line.Color = ref.error.Visible and THEME.ERROR or THEME.BORDER
		line.Transparency = ref.error.Visible and 0.05 or 0.4
	end
end

local function isValuePresent(q, answer)
	if not answer then
		return false
	end
	local v = answer.value
	if q.type == "multi_select" then
		return type(v) == "table" and #v > 0
	end
	if q.type == "checkbox" then
		return v == true
	end
	if type(v) == "string" then
		return string.gsub(v, "%s", "") ~= ""
	end
	return v ~= nil
end

local function createQuestionShell(parent, q, order)
	local card = UI.card(parent, { autoY = true, height = 90, background = THEME.PANEL_SOFT, radius = 12, layoutOrder = order })
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) }, card)
	local top = create("Frame", { Size = UDim2.new(1, 0, 0, 22), BackgroundTransparency = 1, LayoutOrder = 1 }, card)
	UI.label(top, { text = q.label or "Question", font = FONT.SEMIBOLD, textSize = 16, size = UDim2.new(1, -80, 1, 0) })
	if q.required then
		local req = UI.card(top, { size = UDim2.new(0, 70, 0, 20), background = Color3.fromRGB(90, 34, 34), radius = 999, padX = 8, padY = 2, strokeColor = Color3.fromRGB(150, 70, 70) })
		req.Position = UDim2.new(1, -70, 0, 0)
		UI.label(req, { size = UDim2.new(1, 0, 1, 0), text = "Required", textSize = 11, font = FONT.SEMIBOLD, alignX = Enum.TextXAlignment.Center, alignY = Enum.TextYAlignment.Center })
	end
	if q.description and q.description ~= "" then
		UI.label(card, { text = q.description, textSize = 13, color = THEME.SUBTEXT, wrap = true, autoY = true, layoutOrder = 2 })
	end
	local err = UI.label(card, { text = "", textSize = 12, color = THEME.ERROR, wrap = true, autoY = true, layoutOrder = 90 })
	err.Visible = false
	module.state.questionRefs[q.id] = { card = card, error = err, question = q }
	return card
end

local function bindAntiPaste(box)
	box:SetAttribute("AntiPaste", true)
	trackConnection(box.Focused:Connect(function()
		module.state.focusedAntiPasteBox = box
		module.state.pasteIntent = false
	end))
	trackConnection(box.FocusLost:Connect(function()
		if module.state.focusedAntiPasteBox == box then
			module.state.focusedAntiPasteBox = nil
			module.state.pasteIntent = false
		end
	end))
end

local function buildChoiceButtons(parent, q, options, multi)
	local wrap = create("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 10 }, parent)
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, wrap)
	local selectedSingle = nil
	local selectedMulti = {}
	local function updateAnswer()
		if multi then
			local vals = {}
			for id, on in pairs(selectedMulti) do
				if on then
					table.insert(vals, id)
				end
			end
			module.answerState[q.id] = { type = q.type, value = vals }
		else
			module.answerState[q.id] = { type = q.type, value = selectedSingle }
		end
		setDraft()
	end
	for i, opt in ipairs(options or {}) do
		local btn = UI.button(wrap, { text = "  " .. tostring(opt.label or opt.id), size = UDim2.new(1, 0, 0, 40), background = Color3.fromRGB(14, 18, 26), hoverBackground = THEME.PANEL })
		btn.button.LayoutOrder = i
		btn.label.TextXAlignment = Enum.TextXAlignment.Left
		trackConnection(btn.button.MouseButton1Click:Connect(function()
			if multi then
				selectedMulti[opt.id] = not selectedMulti[opt.id]
			else
				selectedSingle = opt.id
			end
			updateAnswer()
			for _, c in ipairs(wrap:GetChildren()) do
				if c:IsA("TextButton") then
					local textLabel = c:FindFirstChildOfClass("TextLabel")
					if textLabel then
						local candidate = string.gsub(textLabel.Text, "^%s+", "")
						local on = false
						for _, o in ipairs(options or {}) do
							if tostring(o.label or o.id) == candidate then
								on = multi and (selectedMulti[o.id] == true) or (selectedSingle == o.id)
								break
							end
						end
						c.BackgroundColor3 = on and THEME.ACCENT or Color3.fromRGB(14, 18, 26)
						textLabel.TextColor3 = on and Color3.new(1, 1, 1) or THEME.TEXT
					end
				end
			end
		end))
	end
end

local function openCalendarPicker(title, callback)
	local card, close = renderModal(UDim2.new(0, 370, 0, 410), true)
	UI.label(card, { text = title or "Select Date", font = FONT.HEADING, textSize = 19, height = 22, layoutOrder = 1 })
	local monthRow = create("Frame", { Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1, LayoutOrder = 2 }, card)
	local monthText = UI.label(monthRow, { text = "", textSize = 15, font = FONT.SEMIBOLD, alignX = Enum.TextXAlignment.Center, size = UDim2.new(1, -96, 1, 0) })
	monthText.Position = UDim2.new(0, 48, 0, 0)
	local prev = UI.button(monthRow, { text = "<", size = UDim2.new(0, 36, 0, 36), background = THEME.PANEL_SOFT })
	local next = UI.button(monthRow, { text = ">", size = UDim2.new(0, 36, 0, 36), background = THEME.PANEL_SOFT })
	next.button.Position = UDim2.new(1, -36, 0, 0)
	local gridWrap = create("Frame", { Size = UDim2.new(1, 0, 1, -86), BackgroundTransparency = 1, LayoutOrder = 3 }, card)
	create("UIGridLayout", { CellSize = UDim2.new(1 / 7, -4, 0, 36), CellPadding = UDim2.new(0, 4, 0, 4) }, gridWrap)
	local d = os.date("*t")
	local y, m = d.year, d.month
	local function render()
		for _, c in ipairs(gridWrap:GetChildren()) do
			if not c:IsA("UIGridLayout") then
				c:Destroy()
			end
		end
		monthText.Text = os.date("%B %Y", os.time({ year = y, month = m, day = 1 }))
		local first = os.date("*t", os.time({ year = y, month = m, day = 1 })).wday
		local days = os.date("*t", os.time({ year = y, month = m + 1, day = 0 })).day
		for _ = 1, first - 1 do
			create("Frame", { BackgroundTransparency = 1 }, gridWrap)
		end
		for day = 1, days do
			local b = UI.button(gridWrap, { text = tostring(day), size = UDim2.new(1, 0, 0, 36), background = Color3.fromRGB(14, 18, 26), hoverBackground = THEME.PANEL })
			trackConnection(b.button.MouseButton1Click:Connect(function()
				close()
				callback(string.format("%04d-%02d-%02d", y, m, day))
			end))
		end
	end
	trackConnection(prev.button.MouseButton1Click:Connect(function()
		m -= 1
		if m < 1 then
			m = 12
			y -= 1
		end
		render()
	end))
	trackConnection(next.button.MouseButton1Click:Connect(function()
		m += 1
		if m > 12 then
			m = 1
			y += 1
		end
		render()
	end))
	render()
end

local function buildQuestion(parent, q, order)
	if q.type == "section_break" then
		local sec = UI.card(parent, { autoY = true, height = 60, background = Color3.fromRGB(21, 30, 44), radius = 10, layoutOrder = order })
		UI.label(sec, { text = q.label or "Section", font = FONT.HEADING, textSize = 18, height = 22 })
		if q.description and q.description ~= "" then
			UI.label(sec, { text = q.description, textSize = 13, color = THEME.SUBTEXT, wrap = true, autoY = true })
		end
		return
	end
	if q.type == "info" then
		local info = UI.card(parent, { autoY = true, height = 60, background = Color3.fromRGB(19, 32, 46), strokeColor = THEME.ACCENT, radius = 10, layoutOrder = order })
		UI.label(info, { text = q.label or "Information", font = FONT.SEMIBOLD, textSize = 15, height = 20 })
		UI.label(info, { text = q.description or "", textSize = 13, color = THEME.SUBTEXT, wrap = true, autoY = true })
		return
	end

	local card = createQuestionShell(parent, q, order)

	if q.type == "multiple_choice" then
		buildChoiceButtons(card, q, q.options or {}, false)
	elseif q.type == "true_false" then
		buildChoiceButtons(card, q, { { id = "true", label = "True" }, { id = "false", label = "False" } }, false)
	elseif q.type == "multi_select" then
		buildChoiceButtons(card, q, q.options or {}, true)
	elseif q.type == "short_answer" or q.type == "paragraph" or q.type == "numeric" then
		local multiline = q.type == "paragraph"
		local boxWrap = UI.card(card, { size = UDim2.new(1, 0, 0, multiline and 108 or 46), background = Color3.fromRGB(14, 18, 26), radius = 10, padX = 10, padY = 8, layoutOrder = 10 })
		local box = create("TextBox", {
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Text = "",
			ClearTextOnFocus = false,
			MultiLine = multiline,
			PlaceholderText = q.placeholder or (multiline and "Type your response..." or "Type your answer..."),
			PlaceholderColor3 = THEME.MUTED,
			TextColor3 = THEME.TEXT,
			TextSize = 14,
			Font = FONT.BODY,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = multiline and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
		}, boxWrap)
		bindAntiPaste(box)
		local maxLen = q.maxLength or (multiline and CONFIG_DEFAULT_MULTILINE_MAX_LENGTH or CONFIG_DEFAULT_SINGLE_LINE_MAX_LENGTH)
		local counter = UI.label(card, { text = "0/" .. tostring(maxLen), textSize = 11, color = THEME.MUTED, alignX = Enum.TextXAlignment.Right, size = UDim2.new(1, 0, 0, 14), layoutOrder = 11 })
		local prior = ""
		trackConnection(box:GetPropertyChangedSignal("Text"):Connect(function()
			local t = box.Text
			if isPasteDetected(t, prior, module.state.pasteIntent) then
				box.Text = prior
				box.CursorPosition = #prior + 1
				module.state.pasteIntent = false
				UI.toast("Paste is blocked for typed answer fields.", true)
				return
			end
			if #t > maxLen then
				t = string.sub(t, 1, maxLen)
				box.Text = t
			end
			if q.type == "numeric" then
				local cleaned = string.gsub(t, "[^%d%.%-]", "")
				if cleaned ~= t then
					t = cleaned
					box.Text = cleaned
				end
			end
			prior = t
			counter.Text = tostring(#t) .. "/" .. tostring(maxLen)
			module.answerState[q.id] = { type = q.type, value = t }
			setDraft()
		end))
	elseif q.type == "date" then
		local btn = UI.button(card, { text = "  Select date", size = UDim2.new(1, 0, 0, 42), background = Color3.fromRGB(14, 18, 26), hoverBackground = THEME.PANEL, layoutOrder = 10 })
		btn.label.TextXAlignment = Enum.TextXAlignment.Left
		btn.label.TextColor3 = THEME.SUBTEXT
		trackConnection(btn.button.MouseButton1Click:Connect(function()
			openCalendarPicker(q.label, function(iso)
				btn.setText("  " .. iso)
				btn.label.TextColor3 = THEME.TEXT
				module.answerState[q.id] = { type = "date", value = iso }
				setDraft()
			end)
		end))
	elseif q.type == "dropdown" then
		local drop = UI.button(card, { text = "  Select option", size = UDim2.new(1, 0, 0, 42), background = Color3.fromRGB(14, 18, 26), hoverBackground = THEME.PANEL, layoutOrder = 10 })
		drop.label.TextXAlignment = Enum.TextXAlignment.Left
		drop.label.TextColor3 = THEME.SUBTEXT
		trackConnection(drop.button.MouseButton1Click:Connect(function()
			local modal, close = renderModal(UDim2.new(0, 420, 0, 320), true)
			UI.label(modal, { text = q.label or "Select an option", font = FONT.HEADING, textSize = 18, height = 22, layoutOrder = 1 })
			local listWrap = create("ScrollingFrame", { Size = UDim2.new(1, 0, 1, -38), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 6, LayoutOrder = 2 }, modal)
			local list = create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, listWrap)
			updateScrollCanvas(listWrap, list)
			for i, opt in ipairs(q.options or {}) do
				local b = UI.button(listWrap, { text = "  " .. tostring(opt.label or opt.id), size = UDim2.new(1, 0, 0, 38), background = Color3.fromRGB(14, 18, 26), hoverBackground = THEME.PANEL, layoutOrder = i })
				b.label.TextXAlignment = Enum.TextXAlignment.Left
				trackConnection(b.button.MouseButton1Click:Connect(function()
					close()
					drop.setText("  " .. tostring(opt.label or opt.id))
					drop.label.TextColor3 = THEME.TEXT
					module.answerState[q.id] = { type = "dropdown", value = opt.id }
					setDraft()
				end))
			end
		end))
	elseif q.type == "checkbox" then
		local row = create("Frame", { Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, LayoutOrder = 10 }, card)
		UI.label(row, { text = q.toggleLabel or "I confirm this statement", textSize = 14, size = UDim2.new(1, -70, 1, 0), alignY = Enum.TextYAlignment.Center })
		local toggle = create("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.new(0, 56, 0, 28), Text = "", AutoButtonColor = false, BackgroundColor3 = THEME.PANEL, BorderSizePixel = 0 }, row)
		corner(toggle, 999)
		local knob = create("Frame", { Size = UDim2.new(0, 22, 0, 22), Position = UDim2.new(0, 3, 0.5, -11), BackgroundColor3 = THEME.TEXT, BorderSizePixel = 0 }, toggle)
		corner(knob, 999)
		local on = false
		local function paint()
			toggle.BackgroundColor3 = on and THEME.ACCENT or THEME.PANEL
			knob.Position = on and UDim2.new(1, -25, 0.5, -11) or UDim2.new(0, 3, 0.5, -11)
		end
		trackConnection(toggle.MouseButton1Click:Connect(function()
			on = not on
			module.answerState[q.id] = { type = "checkbox", value = on }
			setDraft()
			paint()
		end))
		paint()
	elseif q.type == "rating" or q.type == "scale" then
		local maxScale = q.max or 5
		local opts = {}
		for i = 1, maxScale do
			table.insert(opts, { id = tostring(i), label = tostring(i) })
		end
		buildChoiceButtons(card, q, opts, false)
	else
		UI.label(card, { text = "Unsupported question type: " .. tostring(q.type), color = THEME.WARNING, textSize = 12, wrap = true, autoY = true, layoutOrder = 10 })
	end
end

local function validateAnswers(app)
	local ok = true
	local firstInvalidY = nil
	for _, q in ipairs(app.questions or {}) do
		setQuestionError(q.id, nil)
		if q.type ~= "section_break" and q.type ~= "info" then
			local ans = module.answerState[q.id]
			if q.required and not isValuePresent(q, ans) then
				ok = false
				setQuestionError(q.id, "This field is required.")
				local ref = module.state.questionRefs[q.id]
				if ref and not firstInvalidY then
					firstInvalidY = ref.card.AbsolutePosition.Y
				end
			elseif q.type == "numeric" and ans and tostring(ans.value or "") ~= "" then
				local n = tonumber(ans.value)
				if not n then
					ok = false
					setQuestionError(q.id, "Enter a valid number.")
				elseif q.min and n < q.min then
					ok = false
					setQuestionError(q.id, "Must be at least " .. tostring(q.min) .. ".")
				elseif q.max and n > q.max then
					ok = false
					setQuestionError(q.id, "Must be at most " .. tostring(q.max) .. ".")
				end
			end
		end
	end
	return ok, firstInvalidY
end

local function updateProgress(app, label, bar)
	local required, complete = 0, 0
	for _, q in ipairs(app.questions or {}) do
		if q.required and q.type ~= "section_break" and q.type ~= "info" then
			required += 1
			if isValuePresent(q, module.answerState[q.id]) then
				complete += 1
			end
		end
	end
	label.Text = required > 0 and string.format("Required completion: %d / %d", complete, required) or "No required questions"
	bar.Size = UDim2.new(required > 0 and (complete / required) or 1, 0, 1, 0)
end

function module.ShowLoading(text)
	module.clearContainer()
	module.state.currentView = "loading"
	local card = UI.card(module.Container, { size = UDim2.new(0.62, 0, 0, 170), background = THEME.PANEL_SOFT, radius = 14, padX = 20, padY = 16 })
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.new(0.5, 0, 0.45, 0)
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10), HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center }, card)
	UI.label(card, { text = text or "Loading...", font = FONT.HEADING, textSize = 24, height = 30, alignX = Enum.TextXAlignment.Center, layoutOrder = 1 })
	UI.label(card, { text = "Please wait while we prepare your content.", color = THEME.SUBTEXT, textSize = 13, height = 18, alignX = Enum.TextXAlignment.Center, layoutOrder = 2 })
	local progress = create("Frame", { Size = UDim2.new(1, -20, 0, 10), BackgroundColor3 = THEME.PANEL, BorderSizePixel = 0, LayoutOrder = 3 }, card)
	corner(progress, 999)
	local fill = create("Frame", { Size = UDim2.new(0.15, 0, 1, 0), BackgroundColor3 = THEME.ACCENT, BorderSizePixel = 0 }, progress)
	corner(fill, 999)
	task.spawn(function()
		local p = 0.15
		while card.Parent and module.state.currentView == "loading" do
			p += 0.06
			if p > 0.85 then
				p = 0.15
			end
			fill.Size = UDim2.new(p, 0, 1, 0)
			task.wait(0.2)
		end
	end)
end

local function pollSubmission(submissionId)
	module.state.isPolling = true
	module.ShowLoading("AI is grading your response...")
	local attempts = 0
	while module.state.isPolling and attempts < CONFIG_MAX_POLLING_ATTEMPTS do
		attempts += 1
		local waitTime = math.min(CONFIG_POLL_INTERVAL_INITIAL + math.floor(attempts / CONFIG_POLL_BACKOFF_STEP_SIZE), CONFIG_POLL_INTERVAL_MAX)
		task.wait(waitTime)
		local res = safeInvoke("AppCenterPoll", submissionId)
		if res and res.success and res.submission then
			if res.submission.status == "completed" then
				module.state.isPolling = false
				module.ShowResult(res.submission)
				return
			elseif res.submission.status == "failed" then
				module.state.isPolling = false
				UI.toast("Grading failed. Please retry.", true)
				module.ShowAppList()
				return
			end
		end
	end
	module.state.isPolling = false
	UI.toast("Polling timed out. Please try again.", true)
	module.ShowAppList()
end

function module.ShowResult(subData)
	module.clearContainer()
	module.state.currentView = "result"
	local listRoot = create("Frame", { Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1 }, module.Container)
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10) }, listRoot)
	local hero = UI.card(listRoot, { size = UDim2.new(1, 0, 0, 104), background = THEME.PANEL_SOFT, radius = 12, layoutOrder = 1 })
	UI.label(hero, { text = subData.passed and "Application Passed" or "Application Failed", font = FONT.HEADING, textSize = 28, height = 32 })
	UI.label(hero, { text = "Total Score: " .. tostring(subData.totalScore or 0) .. " / 100", textSize = 16, font = FONT.SEMIBOLD, color = THEME.SUBTEXT, height = 20, layoutOrder = 2 })
	local status = UI.card(listRoot, {
		autoY = true,
		height = 54,
		background = subData.passed and Color3.fromRGB(21, 54, 42) or Color3.fromRGB(58, 24, 24),
		strokeColor = subData.passed and THEME.SUCCESS or THEME.ERROR,
		radius = 10,
		layoutOrder = 2,
	})
	UI.label(status, {
		text = subData.passed and ((subData.messages and subData.messages.passed) or "You passed.") or ((subData.messages and subData.messages.failed) or "You did not pass."),
		wrap = true,
		autoY = true,
		textSize = 14,
	})
	local feedback = create("ScrollingFrame", {
		Size = UDim2.new(1, 0, 1, -234),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollBarThickness = 6,
		LayoutOrder = 3,
	}, listRoot)
	local fList = create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10) }, feedback)
	updateScrollCanvas(feedback, fList)
	if subData.aiComments then
		local ai = UI.card(feedback, { autoY = true, height = 100, background = THEME.PANEL_SOFT, radius = 10, layoutOrder = 1 })
		UI.label(ai, { text = "AI Feedback", font = FONT.HEADING, textSize = 20, height = 24 })
		UI.label(ai, { text = tostring(subData.aiComments.overall or ""), wrap = true, autoY = true, textSize = 14, color = THEME.SUBTEXT, layoutOrder = 2 })
		for i, comment in ipairs(subData.aiComments.perQuestion or {}) do
			UI.label(ai, {
				text = string.format("Q%d: %s", i, tostring(comment.comment or "")),
				wrap = true,
				autoY = true,
				textSize = 13,
				color = THEME.SUBTEXT,
				layoutOrder = 10 + i,
			})
		end
	end
	local actions = create("Frame", { Size = UDim2.new(1, 0, 0, 46), BackgroundTransparency = 1, LayoutOrder = 4 }, listRoot)
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 8),
	}, actions)
	local back = UI.button(actions, { text = "Back to Applications", size = UDim2.new(0, 185, 0, 42), background = THEME.PANEL_SOFT })
	trackConnection(back.button.MouseButton1Click:Connect(function()
		module.ShowAppList()
	end))
	if subData.passed and subData.promotionEligible then
		local claim = UI.button(actions, { text = "Claim Promotion", size = UDim2.new(0, 165, 0, 42), background = THEME.ACCENT })
		trackConnection(claim.button.MouseButton1Click:Connect(function()
			claim.setLoading(true, "Processing...")
			local claimRes = safeInvoke("AppCenterClaim", subData.id)
			if claimRes and claimRes.success then
				claim.setLoading(false)
				claim.setText("Promoted!")
				claim.button.BackgroundColor3 = THEME.SUCCESS
				claim.setDisabled(true)
			else
				claim.setLoading(false)
				claim.setText("Claim Failed")
				claim.button.BackgroundColor3 = THEME.ERROR
			end
		end))
	end
end

function module.ShowAppForm(appData)
	module.clearContainer()
	module.state.currentView = "form"
	local app = appData and appData.application
	if not app then
		module.ShowAppList()
		return
	end
	module.state.currentApp = app
	module.answerState = copyMap(module.state.drafts[app.id] or {})

	local top = UI.card(module.Container, { size = UDim2.new(1, 0, 0, 112), background = THEME.PANEL_SOFT, radius = 12, layoutOrder = 1 })
	UI.label(top, { text = app.title or "Application", font = FONT.HEADING, textSize = 27, height = 30 })
	UI.label(top, { text = app.description or "", wrap = true, autoY = true, textSize = 13, color = THEME.SUBTEXT, layoutOrder = 2 })
	local progressLabel = UI.label(top, { text = "Required completion: 0 / 0", textSize = 12, color = THEME.SUBTEXT, height = 16, layoutOrder = 3 })
	local progressBack = create("Frame", { Size = UDim2.new(1, 0, 0, 8), BackgroundColor3 = THEME.PANEL, BorderSizePixel = 0, LayoutOrder = 4 }, top)
	corner(progressBack, 999)
	local progressFill = create("Frame", { Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = THEME.ACCENT, BorderSizePixel = 0 }, progressBack)
	corner(progressFill, 999)

	local scroll = create("ScrollingFrame", {
		Size = UDim2.new(1, 0, 1, -188),
		Position = UDim2.new(0, 0, 0, 122),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollBarThickness = 6,
	}, module.Container)
	local qList = create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10) }, scroll)
	updateScrollCanvas(scroll, qList)

	for i, q in ipairs(app.questions or {}) do
		buildQuestion(scroll, q, i)
	end

	local footer = create("Frame", { Size = UDim2.new(1, 0, 0, 48), Position = UDim2.new(0, 0, 1, -48), BackgroundTransparency = 1 }, module.Container)
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 8),
	}, footer)
	local back = UI.button(footer, { text = "Back", size = UDim2.new(0, 106, 0, 42), background = THEME.PANEL_SOFT })
	local save = UI.button(footer, { text = "Save Draft", size = UDim2.new(0, 120, 0, 42), background = THEME.PANEL_SOFT })
	local submit = UI.button(footer, { text = "Submit Application", size = UDim2.new(0, 186, 0, 42), background = THEME.ACCENT })

	local function refreshProgress()
		updateProgress(app, progressLabel, progressFill)
	end
	refreshProgress()

	if not module.state.inputGuardBound then
		module.state.inputGuardBound = true
		trackConnection(UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if gameProcessed or not module.state.focusedAntiPasteBox then
				return
			end
			if input.UserInputType == Enum.UserInputType.Keyboard then
			local ctrl = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
			local cmd = UserInputService:IsKeyDown(Enum.KeyCode.LeftMeta) or UserInputService:IsKeyDown(Enum.KeyCode.RightMeta)
			local shift = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
			if ((ctrl or cmd) and input.KeyCode == Enum.KeyCode.V) or (shift and input.KeyCode == Enum.KeyCode.Insert) then
				module.state.pasteIntent = true
			end
		end
	end))
	end

	task.spawn(function()
		while module.state.currentView == "form" and top.Parent do
			refreshProgress()
			task.wait(0.2)
		end
	end)

	trackConnection(back.button.MouseButton1Click:Connect(function()
		setDraft()
		module.ShowAppList()
	end))
	trackConnection(save.button.MouseButton1Click:Connect(function()
		setDraft()
		UI.toast("Draft saved for this session.", false)
	end))
	trackConnection(submit.button.MouseButton1Click:Connect(function()
		if module.state.isSubmitting then
			return
		end
		local valid, firstInvalidY = validateAnswers(app)
		if not valid then
			UI.toast("Please complete required fields and fix invalid values.", true)
			if firstInvalidY then
				local targetY = calculateErrorScrollPosition(firstInvalidY, scroll.AbsolutePosition.Y)
				local maxY = math.max(scroll.CanvasSize.Y.Offset - scroll.AbsoluteSize.Y, 0)
				if maxY > 0 then
					scroll.CanvasPosition = Vector2.new(0, math.clamp(targetY, 0, maxY))
				end
			end
			return
		end
		confirmDialog("Submit Application", "You are about to submit your answers for AI grading. Continue?", function()
			module.state.isSubmitting = true
			submit.setLoading(true, "Submitting...")
			submit.setDisabled(true)
			local formatted = {}
			for _, q in ipairs(app.questions or {}) do
				local a = module.answerState[q.id]
				if a and a.value ~= nil then
					table.insert(formatted, { questionId = q.id, type = a.type, value = a.value })
				end
			end
			local res, err = safeInvoke("AppCenterSubmit", app.id, formatted)
			if res and res.success then
				module.state.drafts[app.id] = nil
				module.state.isSubmitting = false
				pollSubmission(res.submissionId)
			else
				module.state.isSubmitting = false
				submit.setLoading(false)
				submit.setDisabled(false)
				UI.toast("Submit failed: " .. errorToString(err or (res and res.error)), true)
			end
		end)
	end))
end

function module.ShowAppList()
	module.ShowLoading("Fetching applications...")
	local res, err = safeInvoke("AppCenterGetApps")

	module.clearContainer()
	module.state.currentView = "list"

	local header = UI.card(module.Container, { size = UDim2.new(1, 0, 0, 92), background = THEME.PANEL_SOFT, radius = 12, layoutOrder = 1 })
	UI.label(header, { text = "Browse Applications", font = FONT.HEADING, textSize = 27, height = 30 })
	UI.label(header, { text = "Choose an application to begin. Draft answers are saved during this session.", textSize = 13, color = THEME.SUBTEXT, wrap = true, autoY = true, layoutOrder = 2 })

	local scroll = create("ScrollingFrame", {
		Size = UDim2.new(1, 0, 1, -104),
		Position = UDim2.new(0, 0, 0, 104),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollBarThickness = 6,
	}, module.Container)
	local grid = create("UIGridLayout", { CellSize = UDim2.new(0.5, -8, 0, 184), CellPadding = UDim2.new(0, 10, 0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, scroll)
	trackConnection(scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local w = scroll.AbsoluteSize.X
		local columns = w > 1080 and 3 or (w > 700 and 2 or 1)
		local cellW = math.floor((w - ((columns - 1) * 10)) / columns)
		grid.CellSize = UDim2.new(0, cellW, 0, 184)
	end))
	trackConnection(grid:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
		scroll.CanvasSize = UDim2.new(0, 0, 0, grid.AbsoluteContentSize.Y + 10)
	end))

	if not res or not res.success or not res.applications then
		local bad = UI.card(scroll, { size = UDim2.new(1, 0, 0, 130), background = Color3.fromRGB(60, 24, 24), strokeColor = THEME.ERROR, radius = 10, layoutOrder = 1 })
		UI.label(bad, { text = "Failed to load applications", font = FONT.HEADING, textSize = 20, height = 24 })
		UI.label(bad, { text = errorToString(err or (res and res.error)), wrap = true, autoY = true, textSize = 13, color = THEME.SUBTEXT, layoutOrder = 2 })
		local retry = UI.button(bad, { text = "Retry", size = UDim2.new(0, 100, 0, 38), background = THEME.ERROR, layoutOrder = 3 })
		trackConnection(retry.button.MouseButton1Click:Connect(function()
			module.ShowAppList()
		end))
		return
	end

	local shown = 0
	for i, app in ipairs(res.applications) do
		if app.enabled then
			shown += 1
			local card = UI.card(scroll, { size = UDim2.new(1, 0, 0, 184), background = THEME.PANEL, radius = 12, layoutOrder = app.sortOrder or i })
			create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) }, card)
			UI.label(card, { text = app.title or "Application", font = FONT.HEADING, textSize = 22, height = 26, layoutOrder = 1 })
			UI.label(card, {
				text = (app.description or "No description") .. " (" .. tostring(app.questionCount or 0) .. " Questions)",
				wrap = true,
				autoY = true,
				textSize = 13,
				color = THEME.SUBTEXT,
				layoutOrder = 2,
			})
			local badgeRow = create("Frame", { Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1, LayoutOrder = 3 }, card)
			local badge = UI.card(badgeRow, { size = UDim2.new(0, 110, 0, 20), background = THEME.ACCENT_SOFT, radius = 999, strokeColor = THEME.ACCENT_SOFT, padX = 8, padY = 2 })
			UI.label(badge, { size = UDim2.new(1, 0, 1, 0), text = "Open", textSize = 11, font = FONT.SEMIBOLD, alignX = Enum.TextXAlignment.Center, alignY = Enum.TextYAlignment.Center })
			local open = UI.button(card, { text = "Open Application", size = UDim2.new(0, 160, 0, 40), background = THEME.ACCENT, layoutOrder = 10 })
			trackConnection(open.button.MouseButton1Click:Connect(function()
				open.setLoading(true, "Loading...")
				local detailRes, detailErr = safeInvoke("AppCenterGetAppDetails", app.id)
				if detailRes and detailRes.success then
					module.ShowAppForm(detailRes)
				else
					open.setLoading(false)
					UI.toast("Failed to open application: " .. errorToString(detailErr or (detailRes and detailRes.error)), true)
				end
			end))
		end
	end
	if shown == 0 then
		local empty = UI.card(scroll, { size = UDim2.new(1, 0, 0, 120), background = THEME.PANEL_SOFT, radius = 10, layoutOrder = 1 })
		UI.label(empty, { text = "No applications available", font = FONT.HEADING, textSize = 20, height = 24 })
		UI.label(empty, { text = "Please check again later.", textSize = 13, color = THEME.SUBTEXT, wrap = true, autoY = true, layoutOrder = 2 })
	end
end

function module.Start()
	module.initUI()
	module.ShowAppList()
end

return module
