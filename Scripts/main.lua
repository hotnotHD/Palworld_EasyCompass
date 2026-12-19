-- EasyCompass 0.5.4 | Метки гильдии и меню настроек.
local settings = { enabled = false, fontSize = 10, halfAngle = 90,
    showName = true, showDistance = true, color = 1, shape = 1, edges = true }
local shapes = {"▲", "▼", "◆", "●", "★", "+"}
local translations = {
    ru = {
        compass="Компас", color="Цвет", size="Размер", icon="Значок",
        colors={"Мятный","Голубой","Золотой","Розовый"},
        toggles={"Стрелки за краями компаса  ◀ ▶","Имя","Расстояние"},
        guild="Гильдия", player="Игрок", hide="Скрыть метки", show="Показать метки",
        help="↑ ↓   Выбор      ← →   Изменить      Esc   Закрыть"
    },
    en = {
        compass="Compass", color="Color", size="Size", icon="Icon",
        colors={"Mint","Blue","Gold","Pink"},
        toggles={"Arrows at compass edges  ◀ ▶","Name","Distance"},
        guild="Guild", player="Player", hide="Hide markers", show="Show markers",
        help="↑ ↓   Select      ← →   Change      Esc   Close"
    }
}

local function languageTag()
    local lib = StaticFindObject("/Script/Engine.Default__KismetInternationalizationLibrary")
    local tag = lib:GetCurrentLanguage()
    return type(tag)=="string" and tag or tag:ToString()
end

local function interfaceText()
    local ok, tag = pcall(languageTag)
    if ok and type(tag)=="string" and tag:lower():match("^[a-z]+")=="ru" then
        return translations.ru
    end
    return translations.en
end
local hidden = {}
local colors = {
    {R=0.15,G=1,B=0.5,A=1}, {R=0.2,G=0.8,B=1,A=1},
    {R=1,G=0.75,B=0.1,A=1}, {R=1,G=0.35,B=0.65,A=1}
}
local session
local function log(message)
    print("[EasyCompass 0.5.4] " .. message .. "\n")
end

-- Читаем только известные параметры. В файл не попадают имена и координаты.
local function configPath()
    local source = debug and debug.getinfo and debug.getinfo(1,"S").source or ""
    local dir = source:match("^@(.+[/\\]EasyAtlas[/\\])Scripts[/\\]main%.lua$")
    for _, root in ipairs({dir or "Mods/EasyAtlas/", "../../../Mods/NativeMods/UE4SS/Mods/EasyAtlas/"}) do
        local f = io.open(root .. "Scripts/main.lua", "r")
        if f then f:close(); return root .. "settings.ini" end
    end
end

local path
local function loadSettings()
    path = configPath()
    if not path then return end
    local file = io.open(path, "r")
    if not file then return end
    local data = file:read(65536) or ""
    file:close()
    for line in data:gmatch("[^\r\n]+") do
        local key, value = line:match("^(%a+)=(%w+)$")
        if (key == "enabled" or key == "showName" or key == "showDistance" or key == "edges") and (value == "true" or value == "false") then
            settings[key] = value == "true"
        elseif key == "fontSize" and (value == "8" or value == "10" or value == "12") then
            settings.fontSize = tonumber(value)
        elseif key == "color" and colors[tonumber(value)] then
            settings.color = tonumber(value)
        elseif key == "shape" and shapes[tonumber(value)] then
            settings.shape = tonumber(value)
        elseif key == "hide" and #value == 16 and value:match("^%x+$") then
            hidden[value] = true
        end
    end
end

local function saveSettings()
    local file = assert(io.open(path, "w"))
    local lines = {}
    for _, key in ipairs({"showName","showDistance","fontSize","color","shape","edges","enabled"}) do
        lines[#lines+1] = key .. "=" .. tostring(settings[key])
    end
    for id in pairs(hidden) do
        if #id == 16 and id:match("^%x+$") then lines[#lines+1] = "hide=" .. id end
    end
    local ok = file:write(table.concat(lines, "\n") .. "\n")
    assert(file:close() and ok)
end

if not pcall(loadSettings) or not path then log("Settings available for this session only") end

-- UE использует сантиметры. Для азимута нужна только горизонтальная плоскость.
local function project(player, yaw, target)
    if not target or not target.ally then return end
    local dx, dy, dz = target.X-player.X, target.Y-player.Y, target.Z-player.Z
    local squared = dx*dx + dy*dy + dz*dz
    if not (squared < math.huge and math.abs(yaw) < math.huge) or dx*dx + dy*dy < 1 then return end
    local bearing = math.deg((math.atan2 or math.atan)(dy, dx))
    local angle = (bearing - yaw + 180) % 360 - 180
    local offset = math.max(-1, math.min(1, angle / settings.halfAngle))
    local meters = math.floor(math.sqrt(squared)/100 + 0.5)
    local label = settings.showName and target.name or ""
    if settings.showDistance then
        label = label .. (label ~= "" and " " or "") .. meters .. " m"
    end
    if not settings.edges and math.abs(angle) > settings.halfAngle then return end
    local arrow = shapes[settings.shape]
    if angle < -settings.halfAngle then arrow = "◀" end
    if angle > settings.halfAngle then arrow = "▶" end
    return 0.5 + 0.42 * offset, label ~= "" and (arrow .. "\n" .. label) or arrow
end

local function valid(obj)
    return obj and obj:IsValid()
end

local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

-- Короткий локальный ключ для исключений. Если GUID ещё нет, выбор временный.
local function memberKey(state)
    local g = state.PlayerUId
    if not g or (g.A==0 and g.B==0 and g.C==0 and g.D==0) then return nil end
    local str = table.concat({g.A,g.B,g.C,g.D}, "/")
    local a,b = 17,31
    for i=1,#str do
        a = (a*131 + str:byte(i)) % 2147483647
        b = (b*257 + str:byte(i)) % 2147483629
    end
    return string.format("%08x%08x",a,b)
end

local function playerName(state)
    local value = state:GetPlayerName()
    local name = type(value) == "string" and value or value:ToString()
    if #name>256 or (utf8 and utf8.len and not utf8.len(name)) then return nil end
    name = name:gsub("\226\128[\168-\174]", ""):gsub("\226\129[\166-\169]", "")
    name = name:gsub("%c", " "):match("^%s*(.-)%s*$")
    local cut = utf8 and utf8.offset and utf8.offset(name, 21)
    return cut and name:sub(1,cut-1) .. "…" or name
end

local function scan(s, me)
    s.members = {}
    s.menuDirty = true
    local world = s.clock:GetGameState(s.pawn)
    if not valid(world) or not valid(me) then return end
    local guild = me.GuildBelongTo
    if not valid(guild) then return end
    local function collect(item)
        local other = item:get()
        if not valid(other) or same(other, me) then return end
        if same(guild, other.GuildBelongTo) then
            local ok, name = pcall(playerName, other)
            local known, id = pcall(memberKey, other)
            if not known or not id then id = "temporary:" .. tostring(other:GetAddress()) end
            s.members[#s.members+1] = {state=other, id=id, name=ok and name~="" and name or nil}
        end
    end
    world.PlayerArray:ForEach(function(_, item)
        pcall(collect,item)
    end)
end

local function localState(pawn)
    local pc = pawn:GetController()
    if valid(pc) and valid(pc.PlayerState) then return pc.PlayerState end
    return pawn.PlayerState
end

local function refresh(s)
    s.clock = s.clock or StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local now = s.clock:GetTimeSeconds(s.pawn)
    local ok,me = pcall(localState,s.pawn)
    if not ok then me=s.pawn.PlayerState end
    s.me=me
    if not s.lastScan or now < s.lastScan or now - s.lastScan >= 0.5 then
        s.lastScan = now
        if not pcall(scan,s,me) then s.members = {} end
    end
end

local function positionOf(p)
    local x,y,z = p.X,p.Y,p.Z
    if not (x*x+y*y+z*z < math.huge) then return end
    return {ally=true,X=x,Y=y,Z=z}
end

local function liveTarget(other, pawn)
    local actor = other:GetPawn()
    if valid(actor) then
        if same(actor,pawn) then return false end
        return positionOf(actor:K2_GetActorLocation())
    end
end

local function mapTarget(other)
    local info = other:GetPlayerInfoForMap()
    local t = positionOf(info.Transform.Translation)
    if t and (t.X~=0 or t.Y~=0 or t.Z~=0) then return t end
end

local function partnerTarget(s, member)
    if hidden[member.id] then return end
    local me, other = s.me, member.state
    if not valid(other) or not valid(me) or same(other, me)
        or not same(me.GuildBelongTo, other.GuildBelongTo) then return end
    local ok,t = pcall(liveTarget,other,s.pawn)
    if ok and t==false then return end
    if not ok or not t then
        -- Map positions expire with the member list (0.5 s).
        if not member.checked then
            member.checked=true
            local found,point=pcall(mapTarget,other)
            if found then member.point=point end
            if member.point and not s.mapUsed then
                log("Using guild map position")
                s.mapUsed=true
            elseif not member.point and not s.noPoint then
                log("Guild position unavailable")
                s.noPoint=true
            end
        end
        t=member.point
    else
        member.point=nil
        member.checked=nil
    end
    if t then t.name=member.name; return t end
end

local retry=0
local function toggle()
    settings.enabled=not settings.enabled
    retry=0
    if not path or not pcall(saveSettings) then log("Settings not saved") end
end

local function remove(widget)
    pcall(function() if valid(widget) then widget:RemoveFromParent() end end)
end

local closeMenu
local function stop(reason)
    if reason:find("^Failed") or reason=="Marker lost" then retry=10 end
    local old = session
    session = nil
    if old then
        if old.timer then pcall(CancelDelayedAction, old.timer) end
        for _, mark in ipairs(old.marks) do remove(mark.text) end
        closeMenu(old,reason)
    end
    log(reason)
end

local function style(s)
    s.slot:SetPosition({X=0, Y=-settings.fontSize-3})
    local font = s.text.Font
    font.Size = settings.fontSize
    s.text:SetFont(font)
    s.text:SetColorAndOpacity({SpecifiedColor=colors[settings.color], ColorUseRule=0})
end

-- Создаём один TextBlock в панели штатного компаса. Он не перехватывает мышь.
local function attach(s)
    s.stage = "text"
    local text = StaticConstructObject(StaticFindObject("/Script/UMG.TextBlock"), s.hud.WidgetTree)
    assert(valid(text))
    s.text = text
    text:SetVisibility(1)
    s.stage = "canvas"
    local slot = s.hud.IconCanvas:AddChildToCanvas(text)
    assert(valid(slot))
    s.slot = slot
    slot:SetAutoSize(true)
    slot:SetAlignment({X=0.5, Y=0})
    slot:SetZOrder(50)
    s.stage = "style"
    style(s)
    text:SetJustification(1) -- ETextJustify::Center, стрелка по центру подписи
    text:SetShadowOffset({X=1,Y=1})
    text:SetShadowColorAndOpacity({R=0,G=0,B=0,A=1})
end

-- Панель добавляется поверх HUD, чтобы компас не обрезал кнопки и клики.
local adjust
local function nativeEscapeMenu()
    for _, widget in ipairs(FindAllOf("WBP_MenuESC_C") or {}) do
        if valid(widget) and widget:IsActivated() then return widget end
    end
end
local function releaseButton(b)
    -- Кнопка подписана на себя. Не читаем делегат при уничтожении виджета.
    remove(b.container or b.widget)
end

-- Штатное окно иногда ещё закрывается, когда наша панель уже снята.
-- Отложенный возврат ввода действует только для последней открытой панели.
local inputGeneration = 0
local function restoreInput(menu, retries)
    if menu.generation~=inputGeneration or not valid(menu.pc) then return end
    local checked, native = pcall(nativeEscapeMenu)
    if checked and native then
        if retries>0 then
            ExecuteInGameThreadAfterFrames(2,function() restoreInput(menu,retries-1) end)
        else
            log("Input left with native menu")
        end
        return
    end
    local pc = menu.pc
    local ok = pcall(function() menu.lib:SetInputMode_GameOnly(pc,true) end)
    local cursor = pcall(function() pc.bShowMouseCursor = menu.wasVisible end)
    local focus = pcall(function() menu.lib:SetFocusToGameViewport() end)
    if not (ok and cursor and focus) then log("Input restore incomplete") end
end

closeMenu = function(s, reason)
    local menu = s.menu
    if not menu then return end
    s.menu = nil
    for _, b in ipairs(menu.buttons) do releaseButton(b) end
    local root = menu.root or menu.panel
    if valid(root) then
        pcall(function() menu.viewport:RemoveWidget(root) end)
        remove(root)
    end
    remove(menu.anchor)
    if menu.input then restoreInput(menu,15) end
end

-- Как в EasySearch, ResetCursor служит событием без параметров.
-- Реагируем только на кнопки текущей панели, действие выполняем после клика.
local clickReady = false
local entry, openFromOptions
local function onClick(context)
    local link = entry
    if link and context:get():GetAddress()==link.buttonId then
        ExecuteInGameThread(function()
            if entry==link and not pcall(openFromOptions,link) then log("Settings click failed") end
        end)
        return
    end
    local s = session
    local menu = s and s.menu
    if not menu then return end
    local source = context:get()
    for _, b in ipairs(menu.buttons) do
        if same(source,b.widget) then
            local action = b.action
            ExecuteInGameThread(function()
                if session==s and s.menu==menu and not pcall(action) then
                    closeMenu(s,"click failed")
                end
            end)
            return
        end
    end
end

local white = {R=0.93,G=0.97,B=1,A=1}
local dark = {R=0.035,G=0.075,B=0.12,A=1}
local activeColor = {R=0.06,G=0.34,B=0.32,A=1}
local function make(menu, kind)
    local w = StaticConstructObject(StaticFindObject("/Script/UMG."..kind), menu.tree)
    assert(valid(w))
    return w
end

local function layout(menu, widget, x,y,w,h)
    local slot = menu.panel:AddChildToCanvas(widget)
    slot:SetPosition({X=x,Y=y})
    slot:SetSize({X=w,Y=h})
end

local function caption(menu, label, size, color)
    local t = make(menu,"TextBlock")
    t:SetVisibility(3)
    local font = t.Font
    font.Size = size
    t:SetFont(font)
    t:SetText(FText(label))
    t:SetColorAndOpacity({SpecifiedColor=color or white,ColorUseRule=0})
    return t
end

local function button(menu,label,action,index,value)
    local w = make(menu,"Button")
    local b = {widget=w, action=action, index=index, value=value}
    menu.buttons[#menu.buttons+1] = b
    w.IsFocusable = false
    w:SetClickMethod(0)
    w:SetVisibility(0)
    b.text = caption(menu,label,13,index==1 and colors[value] or white)
    w:SetContent(b.text)
    w.OnClicked:Add(w,FName("ResetCursor"))
    return b
end

local function ensureClickHook()
    if not clickReady then
        RegisterHook("/Script/UMG.Widget:ResetCursor", onClick)
        clickReady = true
    end
end

local function openMenu(s,host)
    s.stage = "click hook"
    ensureClickHook()
    s.stage = "controller"
    local pc = s.pawn:GetController()
    assert(valid(pc))
    if host then
        assert(valid(host) and host:IsActivated() and host:GetIsEnabled())
    elseif pc.bShowMouseCursor or nativeEscapeMenu() then
        log("Close other menus first")
        return
    end
    local menu = {tree=s.hud.WidgetTree, pc=pc, buttons={}, wasVisible=pc.bShowMouseCursor,host=host and host:GetAddress()}
    local tr = interfaceText()
    menu.tr = tr
    s.menu = menu
    s.stage = "viewport"
    menu.viewport = FindFirstOf("GameViewportSubsystem")
    menu.lib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    assert(valid(menu.viewport) and valid(menu.lib))
    s.stage = "buttons"
    menu.panel = make(menu,"CanvasPanel")
    menu.panel:SetVisibility(4)
    -- У viewport нет гарантии владения обычным CanvasPanel. Невидимый виджет
    -- под компасом хранит ссылку UE на панель только до закрытия меню.
    menu.anchor = make(menu,"TextBlock")
    menu.anchor:SetVisibility(1)
    if host then
        -- Прозрачный слой перехватывает мышь, сохраняя оформление штатных кнопок.
        menu.root = make(menu,"CanvasPanel")
        menu.root:SetVisibility(0)
        local shield = make(menu,"Image")
        shield:SetVisibility(0)
        shield:SetColorAndOpacity({R=0,G=0,B=0,A=0})
        local cover = menu.root:AddChildToCanvas(shield)
        cover:SetAnchors({Minimum={X=0,Y=0},Maximum={X=1,Y=1}})
        cover:SetOffsets({Left=0,Top=0,Right=0,Bottom=0})
    end
    menu.anchor.ToolTipWidget = menu.root or menu.panel
    assert(valid(s.hud.IconCanvas:AddChildToCanvas(menu.anchor)))
    local bg = make(menu,"Image")
    bg:SetColorAndOpacity({R=0.012,G=0.026,B=0.045,A=0.98})
    local panelWidth = 584
    local rowWidth = panelWidth - 46
    layout(menu,bg,0,0,panelWidth,556)
    layout(menu,caption(menu,"EasyCompass   /   "..tr.compass,18),22,14,410,32)
    local exit = button(menu,"X",function() closeMenu(s,"X") end)
    layout(menu,exit.widget,panelWidth-62,10,42,34)
    local function options(index,title,values,y)
        layout(menu,caption(menu,title,13),22,y+6,92,28)
        local width = (panelWidth-136)/#values
        for i,label in ipairs(values) do
            local choice = i
            local b = button(menu,label,function() adjust(s,index,0,choice) end,index,i)
            layout(menu,b.widget,116+(i-1)*width,y,width-4,33)
        end
    end
    options(1,tr.color,tr.colors,54)
    options(2,tr.size,{"8","10","12"},94)
    options(3,tr.icon,shapes,134)
    for i,title in ipairs(tr.toggles) do
        local index = i+3
        local b = button(menu,title,function() adjust(s,index,1) end,index)
        b.title = title
        layout(menu,b.widget,22,174+(i-1)*36,rowWidth,32)
    end
    menu.heading = caption(menu,tr.guild,14)
    layout(menu,menu.heading,22,289,470,26)
    menu.list = make(menu,"ScrollBox")
    menu.list:SetVisibility(0)
    layout(menu,menu.list,22,318,rowWidth,142)
    menu.show = button(menu,"",function()
        toggle()
        s.menuDirty = true
    end)
    layout(menu,menu.show.widget,22,470,rowWidth,34)
    menu.show.widget.IsFocusable = true
    layout(menu,caption(menu,tr.help,12),22,517,480,28)
    menu.fixed = #menu.buttons
    s.cursor = 1
    s.stage = "add panel"
    local a = {X=0.5,Y=0.5}
    if menu.root then
        local slot = menu.root:AddChildToCanvas(menu.panel)
        slot:SetAnchors({Minimum=a,Maximum=a})
        slot:SetAlignment(a)
        slot:SetPosition({X=0,Y=0})
        slot:SetSize({X=panelWidth,Y=556})
        slot:SetZOrder(1)
        menu.viewport:AddWidget(menu.root,{Anchors={Minimum={X=0,Y=0},Maximum={X=1,Y=1}},
            Offsets={Left=0,Top=0,Right=0,Bottom=0},Alignment={X=0,Y=0},ZOrder=500})
    else
        menu.viewport:AddWidget(menu.panel,{Anchors={Minimum=a,Maximum=a},
            Offsets={Left=0,Top=0,Right=panelWidth,Bottom=556},Alignment=a,ZOrder=500})
    end
    assert(menu.viewport:IsWidgetAdded(menu.root or menu.panel))
    s.stage = "cursor"
    inputGeneration = inputGeneration + 1
    menu.generation = inputGeneration
    if host then
        -- Курсор и режим ввода принадлежат штатным настройкам.
        return
    end
    menu.input = true
    pc.bShowMouseCursor = true
    menu.lib:SetInputMode_UIOnlyEx(pc,menu.show.widget,0,true)
end

local function maintainMenu(s)
    local menu = s.menu
    if not menu or menu.closing then return end
    if not valid(menu.pc) then return closeMenu(s,"controller lost") end
    local lost = not valid(menu.panel)
    menu.frames = ((menu.frames or 0)+1)%30
    if not lost and (s.menuDirty or menu.frames==0) then
        lost = not menu.viewport:IsWidgetAdded(menu.root or menu.panel)
    end
    if not lost then return end
    local cursor = s.cursor
    closeMenu(s,"panel detached")
    if menu.recovered or menu.host then return end
    -- Одна попытка, чтобы при постоянной ошибке не перехватывать ввод в цикле.
    if not pcall(openMenu,s) then return closeMenu(s,"restore failed") end
    if s.menu then
        s.menu.recovered = true
        s.cursor, s.menuDirty = cursor, true
        log("Panel restored")
    end
end

local function drawMenu(s)
    local menu = s.menu
    local function label(b,value)
        if value~=b.label then b.text:SetText(FText(value)); b.label=value end
    end
    label(menu.show,settings.enabled and menu.tr.hide or menu.tr.show)
    local ids = {}
    for i,m in ipairs(s.members) do ids[i]=m.id end
    local signature = table.concat(ids,"/")
    if signature ~= menu.signature then
        for i=#menu.buttons,menu.fixed+1,-1 do releaseButton(table.remove(menu.buttons)) end
        menu.signature = signature
        menu.heading:SetText(FText(menu.tr.guild.."   ("..#ids..")"))
        for i,m in ipairs(s.members) do
            local id = m.id
            local b = button(menu,"",function()
                for j,current in ipairs(s.members) do
                    if current.id==id then return adjust(s,6+j,1) end
                end
            end,6+i)
            b.container = make(menu,"SizeBox")
            b.container:SetHeightOverride(34)
            b.container:SetContent(b.widget)
            menu.list:AddChild(b.container)
        end
    end
    s.cursor = math.min(s.cursor,6+#s.members)
    local choices = {settings.color,(settings.fontSize-6)/2,settings.shape,
        settings.edges,settings.showName,settings.showDistance}
    for _,b in ipairs(menu.buttons) do
        local i = b.index
        local on = false
        if i and i<=3 then
            on = choices[i]==b.value
        elseif i then
            local m = s.members[i-6]
            local title = b.title
            if m then
                on = not hidden[m.id]
                title = m.name or (menu.tr.player.." "..(i-6))
            else on = choices[i] end
            local label = (on and "[x]  " or "[ ]  ") .. title
            if label~=b.label then b.text:SetText(FText(label)); b.label=label end
        end
        local focused = i==s.cursor
        if focused~=b.focused or on~=b.on then
            b.widget:SetBackgroundColor(on and activeColor or dark)
            b.on,b.focused=on,focused
            local color = i==1 and colors[b.value] or white
            b.text:SetColorAndOpacity({SpecifiedColor=focused and i~=1 and colors[3] or color,ColorUseRule=0})
        end
        if focused and b.container and menu.scrollToSelection then
            menu.list:ScrollWidgetIntoView(b.container,false,0,0)
        end
    end
    menu.scrollToSelection = false
    s.menuDirty = false
end

local function render(s, x, label)
    if not x then
        if s.visible then s.text:SetVisibility(1) end
        s.visible = false
        return
    end
    if x ~= s.x then
        local anchor = {X=x, Y=0.5}
        s.slot:SetAnchors({Minimum=anchor, Maximum=anchor})
        s.x = x
    end
    if label ~= s.label then
        s.text:SetText(FText(label))
        s.label = label
    end
    if not s.visible then s.text:SetVisibility(3) end
    s.visible = true
end

local function update(s)
    s.stage = "HUD"
    if not valid(s.hud) or not valid(s.hud:GetParent()) then
        return stop("HUD lost")
    end
    local pawn = s.hud:GetOwningPlayerPawn()
    local camera = s.hud:GetOwningPlayerCameraManager()
    if not valid(pawn) then return stop("Pawn unavailable") end
    if not valid(camera) then return stop("Camera unavailable") end
    if not same(pawn,s.pawn) then
        s.pawn=pawn
        s.members={}
        s.lastScan=nil
        log("Pawn rebound")
    end
    s.stage = "guild"
    refresh(s)
    if s.menu and not pcall(maintainMenu,s) then closeMenu(s,"panel check failed") end
    if s.menu and s.menuDirty and not pcall(drawMenu,s) then closeMenu(s,"draw failed") end
    local position, yaw = pawn:K2_GetActorLocation(), camera:GetCameraRotation().Yaw
    s.stage = "render"
    local n = math.max(1,#s.members)
    while #s.marks > n do remove(table.remove(s.marks).text) end
    for i=1,n do
        local mark = s.marks[i]
        if not mark then
            mark = {hud=s.hud}
            s.marks[i] = mark
            attach(mark)
        end
        if not valid(mark.slot) or not valid(mark.text) then return stop("Marker lost") end
        local target
        if settings.enabled and s.members[i] then
            local ok, current = pcall(partnerTarget,s,s.members[i])
            if ok then target = current end
        end
        render(mark, project(position, yaw, target))
    end
end

local function start()
    for _, hud in ipairs(FindAllOf("WBP_Ingame_Compass_C") or {}) do
        if valid(hud) and valid(hud:GetParent()) and valid(hud.IconCanvas) and valid(hud.WidgetTree) then
            local pawn = hud:GetOwningPlayerPawn()
            if valid(pawn) and valid(hud:GetOwningPlayerCameraManager()) then
                local s = {hud=hud, pawn=pawn,
                    members={}, marks={{hud=hud}}}
                session = s
                attach(s.marks[1])
                s.stage = "timer"
                s.timer = LoopInGameThreadAfterFrames(1, function()
                    if session == s and not pcall(update, s) then stop("Failed: " .. s.stage) end
                end)
                return
            end
        end
    end

end

adjust = function(s, index, step, choice)
    s.cursor=index
    if choice and index==1 then settings.color=choice
    elseif choice and index==2 then settings.fontSize=6+choice*2
    elseif choice and index==3 then settings.shape=choice
    elseif index==1 then settings.color=(settings.color-1+step)%#colors+1
    elseif index==2 then settings.fontSize=8+(settings.fontSize-8+step*2)%6
    elseif index==3 then settings.shape=(settings.shape-1+step)%#shapes+1
    elseif index==4 then settings.edges=not settings.edges
    elseif index==5 then settings.showName=not settings.showName
    elseif index==6 then settings.showDistance=not settings.showDistance
    else
        local m = s.members[index-6]
        if not m then return end
        hidden[m.id] = not hidden[m.id] or nil
    end
    if not path or not pcall(saveSettings) then log("Settings not saved") end
    if s then
        s.lastScan = nil
        s.menuDirty = true
        update(s)
        if session==s and index<=2 then
            for _, mark in ipairs(s.marks) do style(mark) end
        end
    end
end

-- Ссылки на объекты настроек действуют только во время текущего обхода.
-- В Lua остаются числа для сравнения, их не преобразуем обратно в указатели.
local function currentOptions()
    for _,host in ipairs(FindAllOf("WBP_OptionSettings_C") or {}) do
        if valid(host) and host:IsActivated() and valid(host.WidgetTree)
            and valid(host:GetOwningPlayerPawn()) then return host end
    end
end

local function entryParent(host)
    local other = host.WBP_OptionSettings_MenuButton_Other
    local parent = valid(other) and other:GetParent()
    local vertical = StaticFindObject("/Script/UMG.VerticalBox")
    if valid(parent) and valid(vertical) and parent:IsA(vertical) then return parent end
end

local function stillAttached(host,link)
    if not link or host:GetAddress()~=link.hostId then return false end
    local parent = entryParent(host)
    if not valid(parent) then return false end
    for i=0,parent:GetChildrenCount()-1 do
        local child = parent:GetChildAt(i)
        if valid(child) and child:GetAddress()==link.childId then
            if not child:IsA(StaticFindObject("/Script/UMG.SizeBox")) then return false end
            local w = child:GetContent()
            if valid(w) and w:GetAddress()==link.buttonId then return w end
            return false
        end
    end
    return false
end

openFromOptions = function(link)
    local host = currentOptions()
    if not host or not stillAttached(host,link) or not host:GetIsEnabled() then return end
    if not session then start() end
    local s = session
    if not s or s.menu or not same(s.pawn,host:GetOwningPlayerPawn()) then return end
    s.menuDirty = true
    if not pcall(openMenu,s,host) then
        closeMenu(s,"Options open failed")
        log("Options unavailable: "..s.stage)
    end
end

local function checkOptions()
    local host = currentOptions()
    local s = session
    if s and s.menu and s.menu.host and (not host or host:GetAddress()~=s.menu.host) then
        closeMenu(s,"Options closed")
    end
    if not host then
        if entry then entry.inactive=true end
        return
    end
    if entry and host:GetAddress()==entry.hostId then
        local w = stillAttached(host,entry)
        if w then
            local title = interfaceText().compass
            if entry.title~=title then
                w:GetContent():SetText(FText("EasyCompass · "..title))
                entry.title=title
            end
            entry.inactive=false
            return
        end
        -- Не спорим с другим модом, который перестроил тот же список.
        if not entry.inactive then return end
    end
    local parent = entryParent(host)
    if not valid(parent) then return end
    ensureClickHook()
    local ui = {tree=host.WidgetTree,buttons={}}
    local title = interfaceText().compass
    local w = button(ui,"EasyCompass · "..title,nil).widget
    w:SetBackgroundColor(activeColor)
    local child = make(ui,"SizeBox")
    child:SetHeightOverride(44)
    child:SetContent(w)
    assert(valid(parent:AddChildToVerticalBox(child)))
    entry = {title=title,hostId=host:GetAddress(),childId=child:GetAddress(),buttonId=w:GetAddress()}
end

local warned = false
local function pollOptions()
    if settings.enabled and not session then
        if retry>0 then retry=retry-1
        else
            retry=1
            if not pcall(start) then stop("Failed: reconnect")
            elseif session then retry=0; log("Compass connected") end
        end
    elseif session and not settings.enabled and not session.menu then
        stop("Guild mode off")
    end
    if not pcall(checkOptions) and not warned then
        log("Options entry unavailable")
        warned=true
    end
end
local optionsTimer = LoopInGameThreadWithDelay(500,pollOptions)

local shortcuts = {N=5,T=6,B=2,C=1}
local function command(key)
    local s = session
    if key=="ESCAPE" then
        if not s or not s.menu or s.menu.closing then return end
        local menu = s.menu
        if menu.host then return closeMenu(s,"Options Esc") end
        menu.closing = true
        -- Дать игре обработать это нажатие, пока EasyCompass ещё удерживает UI.
        -- Не трогаем другие окна и не обрабатываем Esc при закрытой панели.
        ExecuteInGameThreadAfterFrames(2,function()
            if session~=s or s.menu~=menu then return end
            local ok = pcall(function()
                local native = nativeEscapeMenu()
                if native then
                    native:Close()
                    log("Esc also opened native menu")
                end
            end)
            if not ok then log("Native Esc check failed") end
            closeMenu(s,"Esc")
        end)
        return
    end
    if shortcuts[key] then return adjust(s,shortcuts[key],1) end
    if key=="O" then
        if not s then start(); s=session end
        if not s then return end
        if s.menu then return closeMenu(s,"Alt+O") end
        s.menuDirty = true
        local ok, host = pcall(currentOptions)
        if not ok or not host or not same(host:GetOwningPlayerPawn(),s.pawn) then host=nil end
        if not pcall(openMenu,s,host) then closeMenu(s,"open failed"); log("Menu unavailable: "..s.stage) end
        return
    end
    if key:find("_ARROW") then
        if not s or not s.menu then return end
        if key=="UP_ARROW" or key=="DOWN_ARROW" then
            local step = key=="UP_ARROW" and -1 or 1
            s.cursor=(s.cursor-1+step)%(6+#s.members)+1
            s.menu.scrollToSelection = true
            drawMenu(s)
        else
            adjust(s,s.cursor,key=="LEFT_ARROW" and -1 or 1)
        end
        return
    end
    if key=="G" then
        if s and s.menu then return s.menu.show.action() end
        toggle()
        if not settings.enabled then return stop("Guild mode off") end
        if not s then start() end
    end
end

local function bind(key)
    local function pressed()
        ExecuteInGameThread(function()
            if not pcall(command, key) then
                stop("Failed: " .. (session and session.stage or "lookup") .. " key=" .. key)
            end
        end)
    end
    if key=="O" then
        RegisterKeyBind(Key.O,{ModifierKey.ALT},pressed)
    elseif key=="ESCAPE" then
        -- EasySearch тоже слушает Esc. UE4SS добавляет обработчики в список.
        RegisterKeyBind(Key.ESCAPE,pressed)
    elseif key:find("_ARROW") then
        if IsKeyBindRegistered(Key[key]) then return log("Key busy: " .. key) end
        RegisterKeyBind(Key[key],pressed)
    else
        local modifiers = {ModifierKey.ALT}
        if IsKeyBindRegistered(Key[key], modifiers) then return log("Key busy: " .. key) end
        RegisterKeyBind(Key[key], modifiers, pressed)
    end
end

for _, key in ipairs({"G","N","T","B","C"}) do bind(key) end
for _, key in ipairs({"O","ESCAPE","UP_ARROW","DOWN_ARROW","LEFT_ARROW","RIGHT_ARROW"}) do bind(key) end
log("Loaded. Alt+G guild, Alt+O settings")
