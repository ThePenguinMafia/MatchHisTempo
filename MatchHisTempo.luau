--!nonstrict
--[[
    TEMPO - Match His Tempo (Roblox) autoplay + accuracy control
    Made by Penguin Mafia (discord: thepenguinmafia)

    Game: Match His Tempo (place 111601589237975, by Blending In)
    Load: loadstring(game:HttpGet("https://raw.githubusercontent.com/ThePenguinMafia/MatchHisTempo/main/MatchHisTempo.luau"))()
    Hotkey: RightShift shows/hides the window. "-" minimizes to a "T" icon.
    Close (x) unloads the UI and stops autoplay.

    UI shell adapted from Sakizu AutoPlay (github.com/XuYuwan/Sakizu,
    Scripts/JazzBand/AutoPlay.lua). Footer credit: "Made by Penguin Mafia".
    Game binding, timing engine and judgment roll are original.

    HOW IT WORKS
      * Reads the live client session table (notes/done/missed/holds/throw)
        through the Lane1 Pressed handler upvalues.
      * Sends inputs by calling the game's own Lane1..4 Pressed/Released and
        Duck Pressed InputAction handlers.
      * Auto-duck presses Duck ~0.22 s before a chair lands (throw.endBeat).
      * MAIN tab: AUTO PLAY toggle, PRESET (FLAWLESS / CLEAN / HUMAN / CUSTOM),
        GREAT / GOOD / MISS chances, JITTER and OFFSET in ms. Editing a slider
        on a named preset copies it into CUSTOM and switches to CUSTOM.
      * STATUS tab: engine, session, the SONG being played (round.song), the
        SOLO instrument (solo.seat -> Shared.Band.Card, with (YOU) when it is
        your solo), queue, hits, duck, hotkey.
      * AUTO PLAY, the preset and the custom values are saved to
        TEMPO/config.json (or tempo_config.json as fallback) in the executor
        workspace and restored on the next load.

    Verified live 2026-12-31: Flight of the Bumblebee 282/282 presses Perfect
    (the 4 Great on the results card are hold-note completions, a game rule);
    Turkish March 252/252 Perfect; STATUS shows song + solo instrument.
    Auto-duck had no live chair throw to test against yet.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")

local TARGET_PLACE_ID = 111601589237975
local LocalPlayer = Players.LocalPlayer
local PlaceIsTarget = game.PlaceId == TARGET_PLACE_ID

-- Re-execution: tear down a previous instance first.
if type(shared.__TempoUnload) == "function" then
    pcall(shared.__TempoUnload)
end

-- ── Theme / font (Sakizu palette: reference/Sakizu_AutoPlay.lua) ───────────
local WHITE = Color3.fromRGB(237, 237, 237)
local GREY = Color3.fromRGB(138, 138, 138)
local DARK = Color3.fromRGB(13, 13, 13)
local HEAD = Color3.fromRGB(22, 22, 22)
local ROWHL = Color3.fromRGB(30, 30, 30)
local LINE = Color3.fromRGB(58, 58, 58)
local PX = Enum.Font.Arcade

-- ── Presets / config ───────────────────────────────────────────────────────
-- Slider ranges follow the Sakizu UI (see reference/Sakizu_AutoPlay.lua).
-- Accuracy model: MISS chance, then GOOD chance, then GREAT chance, else PERFECT.
local PRESET_NAMES = { "FLAWLESS", "CLEAN", "HUMAN", "CUSTOM" }
local PRESETS = {
    FLAWLESS = { Great = 0, Good = 0, Miss = 0, Jitter = 6, Offset = 0 },
    CLEAN = { Great = 10, Good = 3, Miss = 0, Jitter = 15, Offset = 0 },
    HUMAN = { Great = 18, Good = 7, Miss = 2, Jitter = 24, Offset = 0 },
}
local LIMITS = {
    Great = { 0, 30 },
    Good = { 0, 30 },
    Miss = { 0, 15 },
    Jitter = { 0, 30 },
    Offset = { -30, 30 },
}
local SETTING_DEFS = {
    { key = "Great", label = "GREAT", y = 76, format = function(v) return v .. "%" end },
    { key = "Good", label = "GOOD", y = 104, format = function(v) return v .. "%" end },
    { key = "Miss", label = "MISS", y = 132, format = function(v) return v .. "%" end },
    { key = "Jitter", label = "JITTER", y = 160, format = function(v) return v .. "ms" end },
    { key = "Offset", label = "OFFSET", y = 188, format = function(v) return (v > 0 and "+" or "") .. v .. "ms" end },
}

local CONFIG_PATH = "TEMPO/config.json"
local CONFIG_FALLBACK = "tempo_config.json"
local config = {
    autoplay = false,
    preset = "FLAWLESS",
    custom = { Great = 8, Good = 2, Miss = 0, Jitter = 12, Offset = 0 },
}
local configLoadFailed = false
local lastSavedConfig = nil

local function clampParam(key, v)
    local lim = LIMITS[key]
    return math.clamp(math.floor(v + 0.5), lim[1], lim[2])
end

local function writeConfigFile(encoded)
    if makefolder then
        pcall(function()
            if not isfolder or not isfolder("TEMPO") then makefolder("TEMPO") end
        end)
    end
    if pcall(writefile, CONFIG_PATH, encoded) then return true end
    return pcall(writefile, CONFIG_FALLBACK, encoded)
end

local function saveConfig()
    if not writefile or configLoadFailed then return end
    local ok, encoded = pcall(function() return HttpService:JSONEncode(config) end)
    if not ok or encoded == lastSavedConfig then return end
    if writeConfigFile(encoded) then
        lastSavedConfig = encoded
    end
end

local savePending = false
local function queueSave()
    if savePending then return end
    savePending = true
    task.delay(0.4, function()
        savePending = false
        saveConfig()
    end)
end

local function loadConfig()
    if not isfile or not readfile then
        configLoadFailed = true
        return
    end
    local raw = nil
    for _, path in ipairs({ CONFIG_PATH, CONFIG_FALLBACK }) do
        local okFile, exists = pcall(isfile, path)
        if okFile and exists == true then
            local okRead, text = pcall(readfile, path)
            if okRead and type(text) == "string" and #text > 0 and #text <= 16384 then
                raw = text
                break
            end
        end
    end
    if not raw then return end
    local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
    if not ok or type(decoded) ~= "table" then
        -- Broken file: keep the defaults. The next save overwrites it.
        return
    end
    if type(decoded.autoplay) == "boolean" then config.autoplay = decoded.autoplay end
    if decoded.preset == "FLAWLESS" or decoded.preset == "CLEAN"
        or decoded.preset == "HUMAN" or decoded.preset == "CUSTOM" then
        config.preset = decoded.preset
    end
    if type(decoded.custom) == "table" then
        for key in pairs(LIMITS) do
            if type(decoded.custom[key]) == "number" then
                config.custom[key] = clampParam(key, decoded.custom[key])
            end
        end
    end
end
loadConfig()

-- Engine-facing snapshot of the active settings (read every frame by stepEngine).
local Settings = {
    autoplay = false,
    great = 0,
    good = 0,
    miss = 0,
    jitter = 6, -- ms, random [-jitter, +jitter] added to each hit time
    offset = 0, -- ms, added to every hit time (positive = later)
}

local function currentParams()
    if config.preset == "CUSTOM" then return config.custom end
    return PRESETS[config.preset] or PRESETS.FLAWLESS
end

local function syncSettings()
    local p = currentParams()
    Settings.autoplay = config.autoplay
    Settings.great = p.Great
    Settings.good = p.Good
    Settings.miss = p.Miss
    Settings.jitter = p.Jitter
    Settings.offset = p.Offset
end
syncSettings()

-- ── Game binding (Match His Tempo, place 111601589237975) ──────────────────
-- Provenance (client scripts dumped 2026-12-31 via Potassium decompiler):
--   Client.Controls: builds InputContext "DrumContext" (ReplicatedStorage) with
--     InputActions Lane1..Lane4 and Duck. Pressed/Released handlers call the
--     Client script's local press(lane) / release(lane) and duck().
--   Client main (press): judgeTime = Clock.now() - Menus.tvDelay();
--     Judge.tap(notes, done, first, lane, judgeTime, reach) -> verdict.
--   Shared.Judge + Shared.Config.Timing: |offset| <= 0.028 Perfect,
--     <= 0.05 Great, else Clean (shown as GOOD) up to Late 0.15, else Miss.
--     offset = judgeTime - note.time.
--   Shared.Song.notes: { beat, time, ends, lane (1..4), accent }.
--   Client.Duck + Config.Duck: a duck is safe at chair land when
--     Drop (0.1 s) <= time since duck press <= Seconds (0.55 s).
--   Client autoPlay()/autoDuck() only run when RunService:IsStudio() with
--     workspace attributes, so they never run in a live client.
--
-- Binding contract (used by stepEngine):
--   Binding.name                  string
--   Binding.now()                 seconds, matches note.time
--   Binding.isActive()            true while a song session exists
--   Binding.runToken()            table; changes when a new run starts
--   Binding.epoch()               notes list table; change drops queued hits
--   Binding.poll(now)             array of { id = any, lane = 1..4, time = number }
--   Binding.hit(lane, judgment)   true if the press was emitted
--   Binding.release()             release any held lanes
--   Binding.describe()            nil, or { song, level, soloCard, soloWho, soloStep }

-- Deliberate non-perfect timing offsets (seconds) for the judgment roll.
-- Great window is 0.028..0.05; Clean/GOOD late side is up to 0.15.
local JUDGMENT_BIAS = { PERFECT = 0, GREAT = 0.038, GOOD = 0.075 }

-- Auto duck: press Duck when a chair lands in [DUCK_MIN_REMAIN, AUTO_DUCK_LEAD].
local AUTO_DUCK_LEAD = 0.22
local DUCK_MIN_REMAIN = 0.10

local Binding = nil

local function resolveBinding()
    if not PlaceIsTarget then return nil end

    local client = nil
    do
        local okc, res = pcall(function()
            return LocalPlayer.PlayerScripts:WaitForChild("Client", 5)
        end)
        if okc and typeof(res) == "Instance" then client = res end
    end
    if not client then return nil end

    local function tryRequire(name)
        local m = client:FindFirstChild(name)
        if not m then return nil end
        local ok, mod = pcall(require, m)
        if ok and type(mod) == "table" then return mod end
        return nil
    end

    local Clock = tryRequire("Clock")
    local Duck = tryRequire("Duck")
    local Menus = tryRequire("Menus")
    if not Clock or type(Clock.now) ~= "function" then return nil end

    local Tempo = nil
    do
        local sharedFolder = game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
        local m = sharedFolder and sharedFolder:FindFirstChild("Tempo")
        if m then
            local ok, mod = pcall(require, m)
            if ok and type(mod) == "table" then Tempo = mod end
        end
    end

    -- Shared.Band.Card maps a seat (solo.seat, e.g. "Alto1") to a display name.
    local Band = nil
    do
        local sharedFolder = game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
        local m = sharedFolder and sharedFolder:FindFirstChild("Band")
        if m then
            local ok, mod = pcall(require, m)
            if ok and type(mod) == "table" then Band = mod end
        end
    end

    local ctx = game:GetService("ReplicatedStorage"):FindFirstChild("DrumContext")
    if not ctx then return nil end

    local laneActions = {}
    for i = 1, 4 do
        local a = ctx:FindFirstChild("Lane" .. i)
        if not a then return nil end
        laneActions[i] = a
    end
    local duckAction = ctx:FindFirstChild("Duck")

    local function signalHandler(action, signalName)
        if not action then return nil end
        local ok, conns = pcall(getconnections, action[signalName])
        if not ok or type(conns) ~= "table" then return nil end
        for _, c in ipairs(conns) do
            local okF, f = pcall(function() return c.Function end)
            if okF and type(f) == "function" then return f end
        end
        return nil
    end

    local pressedHandlers, releasedHandlers = {}, {}
    for i = 1, 4 do
        pressedHandlers[i] = signalHandler(laneActions[i], "Pressed")
        releasedHandlers[i] = signalHandler(laneActions[i], "Released")
    end
    local duckHandler = signalHandler(duckAction, "Pressed")
    if not pressedHandlers[1] then return nil end

    -- Lane1.Pressed handler upvalues: [1] = press(lane) local function, [2] = lane.
    local pressFn = nil
    do
        local okU, ups = pcall(getupvalues, pressedHandlers[1])
        if okU and type(ups) == "table" then
            for i = 1, #ups do
                if type(ups[i]) == "function" then
                    pressFn = ups[i]
                    break
                end
            end
        end
    end
    if not pressFn then return nil end

    -- The live session table is one of press()'s upvalues (Client main u4).
    local function currentState()
        local okU, ups = pcall(getupvalues, pressFn)
        if not okU or type(ups) ~= "table" then return nil end
        for i = 1, #ups do
            local v = ups[i]
            if type(v) == "table"
                and type(rawget(v, "notes")) == "table"
                and type(rawget(v, "done")) == "table"
                and rawget(v, "first") ~= nil
            then
                return v
            end
        end
        return nil
    end

    local function isDucking()
        if Duck and type(Duck.down) == "function" then
            local ok, down = pcall(Duck.down)
            if ok and down == true then return true end
        end
        return false
    end

    local pendingReleases = {}

    local function emitRelease(lane)
        local h = releasedHandlers[lane]
        if h then
            pcall(h)
        elseif laneActions[lane] then
            pcall(firesignal, laneActions[lane].Released)
        end
    end

    local binding = { name = "MHT.CLIENT" }

    function binding.now()
        local t = Clock.now()
        local delay = 0
        if Menus and type(Menus.tvDelay) == "function" then
            local okD, v = pcall(Menus.tvDelay)
            if okD and type(v) == "number" then delay = v end
        end
        return t - delay
    end

    function binding.isActive()
        return currentState() ~= nil
    end

    function binding.runToken()
        return currentState()
    end

    function binding.epoch()
        local s = currentState()
        if not s then return nil end
        return rawget(s, "notes")
    end

    function binding.poll(now)
        local s = currentState()
        if not s then return {} end

        -- Auto duck: chair lands at throw.endBeat; press Duck in the safe lead.
        local throw = s.throw
        if throw and type(throw.endBeat) == "number" and Tempo and type(Tempo.seconds) == "function" then
            local okT, endTime = pcall(Tempo.seconds, throw.endBeat)
            if okT and type(endTime) == "number" and not isDucking() then
                local remain = endTime - now
                if remain <= AUTO_DUCK_LEAD and remain >= DUCK_MIN_REMAIN then
                    if duckHandler then
                        pcall(duckHandler)
                    elseif duckAction then
                        pcall(firesignal, duckAction.Pressed)
                    end
                end
            end
        end

        -- Release holds once they passed note.ends (+ small margin).
        for lane, at in pairs(pendingReleases) do
            if now >= at then
                pendingReleases[lane] = nil
                emitRelease(lane)
            end
        end

        -- Upcoming, unresolved lane notes in time order (notes are sorted).
        local notes = s.notes
        local first = s.first or 1
        local done = s.done or {}
        local missed = s.missed or {}
        local out = {}
        for i = first, #notes do
            local n = notes[i]
            local t = n and n.time
            if type(t) ~= "number" then break end
            if t > now + 6 then break end
            if not done[i] and not missed[i] and t >= now - 0.03 then
                local lane = n.lane
                if type(lane) == "number" and lane >= 1 and lane <= 4 then
                    out[#out + 1] = { id = n, lane = lane, time = t }
                end
            end
        end
        return out
    end

    function binding.hit(lane, judgment)
        local press = pressedHandlers[lane]
        if not press then return false end
        if isDucking() then return false end

        local okP = pcall(press)
        if not okP then return false end

        local s = currentState()
        local holdIdx = s and type(s.holds) == "table" and s.holds[lane]
        if holdIdx then
            local note = s.notes[holdIdx]
            if note and type(note.ends) == "number" then
                pendingReleases[lane] = note.ends + 0.06
                return true
            end
        end

        emitRelease(lane)
        return true
    end

    function binding.release()
        for lane in pairs(pendingReleases) do
            pendingReleases[lane] = nil
            emitRelease(lane)
        end
    end

    -- Song + solo info for the STATUS tab, read from the live session table:
    --   round.song      song name (e.g. "Turkish March")
    --   level.Name      chart level (e.g. "Soloist")
    --   solo.seat       seat with the solo this round (Shared.Band.Card name)
    --   solo.who        "You" or a player key (round.people[key].name)
    --   soloStep        Waiting / Lead / Playing / Done
    function binding.describe()
        local s = currentState()
        if not s then return nil end
        local round = rawget(s, "round")
        local song = nil
        if type(round) == "table" and type(round.song) == "string" then song = round.song end
        local level = rawget(s, "level")
        local levelName = nil
        if type(level) == "table" and type(level.Name) == "string" then levelName = level.Name end
        local solo = rawget(s, "solo")
        local card, whoName = nil, nil
        if type(solo) == "table" then
            local seat = solo.seat
            if type(seat) == "string" then
                card = (Band and type(Band.Card) == "table" and Band.Card[seat]) or seat
            end
            local who = solo.who
            if who == "You" then
                whoName = "You"
            elseif who ~= nil and type(round) == "table" and type(round.people) == "table" then
                local person = round.people[who]
                if type(person) == "table" and type(person.name) == "string" then
                    whoName = person.name
                end
            end
        end
        return {
            song = song,
            level = levelName,
            soloCard = card,
            soloWho = whoName,
            soloStep = rawget(s, "soloStep"),
        }
    end

    return binding
end

local Engine = {
    hits = 0,
    misses = 0,
    queue = 0,
    state = "IDLE",
    runToken = nil,
    epoch = nil,
    frameDt = 1 / 60, -- EMA of Heartbeat dt; shifts hits to the center of the frame
    seen = {},
    scheduled = {},
    lastError = nil,
}

local function rollJudgment(s)
    local miss = math.clamp(s.miss, 0, 100)
    local good = math.clamp(s.good, 0, 100)
    local great = math.clamp(s.great, 0, 100)
    local total = miss + good + great
    if total > 100 then
        local scale = 100 / total
        miss, good, great, total = miss * scale, good * scale, great * scale, 100
    end
    local r = math.random() * 100
    if r < miss then return "MISS" end
    if r < miss + good then return "GOOD" end
    if r < total then return "GREAT" end
    return "PERFECT"
end

local function stepEngine(now)
    local b = Binding
    if not b then
        Engine.state = PlaceIsTarget and "UNBOUND" or "NOT IN GAME"
        Engine.queue = 0
        return
    end
    local active = b.isActive()
    local token = active and b.runToken() or nil
    if token ~= Engine.runToken then
        Engine.runToken = token
        Engine.epoch = nil
        Engine.seen = {}
        Engine.scheduled = {}
        Engine.hits = 0
        Engine.misses = 0
        if not active then pcall(b.release) end
    end
    if b.epoch then
        local epoch = b.epoch()
        if epoch ~= Engine.epoch then
            -- Notes list was rebuilt (solo blanks changed): drop queued hits.
            Engine.epoch = epoch
            Engine.scheduled = {}
        end
    end
    if not active then
        Engine.scheduled = {}
        Engine.state = "WAITING"
        Engine.queue = 0
        return
    end
    if not Settings.autoplay then
        Engine.scheduled = {}
        Engine.state = "IDLE"
        Engine.queue = 0
        pcall(b.release)
        return
    end
    Engine.state = "PLAYING"

    local okPoll, notes = pcall(b.poll, now)
    if okPoll and type(notes) == "table" then
        for _, n in ipairs(notes) do
            if not Engine.seen[n.id] then
                Engine.seen[n.id] = true
                local judgment = rollJudgment(Settings)
                local jitterSec = ((math.random() * 2 - 1) * Settings.jitter) / 1000
                local bias = JUDGMENT_BIAS[judgment] or 0
                if bias > 0 then
                    bias = bias * ((math.random() < 0.5) and -1 or 1)
                end
                -- The judge clock advances once per frame, so a hit fired at
                -- now >= due lands with offset in [due - note.time, due - note.time + frame).
                -- Subtract half a frame to center offsets on note.time (measured live:
                -- without it, dense songs and frame hiccups bias late -> Great).
                local halfFrame = math.clamp(Engine.frameDt or (1 / 60), 0, 0.16) * 0.5
                local due = n.time + (Settings.offset / 1000) + jitterSec + bias - halfFrame
                Engine.scheduled[#Engine.scheduled + 1] = {
                    id = n.id,
                    lane = n.lane,
                    due = due,
                    judgment = judgment,
                }
            end
        end
    end

    for i = #Engine.scheduled, 1, -1 do
        local s = Engine.scheduled[i]
        if now >= s.due then
            table.remove(Engine.scheduled, i)
            if s.judgment == "MISS" then
                -- Deliberate miss: do not hit, let the note pass.
                Engine.misses += 1
            else
                local okHit, didHit = pcall(b.hit, s.lane, s.judgment)
                if okHit and didHit then
                    Engine.hits += 1
                else
                    Engine.misses += 1
                end
            end
        end
    end
    Engine.queue = #Engine.scheduled
end

-- ── UI toolkit (layout follows reference/Sakizu_AutoPlay.lua) ──────────────
local connections = {}
local function connect(conn)
    connections[#connections + 1] = conn
    return conn
end

local cleaned = false
local alive = true
local footerTween = nil
local cleanup

local UI = {}
local function uiBase(class, parent, x, y, w, h, defaults, p)
    local o = Instance.new(class)
    if w then
        o.Size = UDim2.fromOffset(w, h)
    end
    if x then
        o.Position = UDim2.fromOffset(x, y)
    end
    for k, v in pairs(defaults) do
        o[k] = v
    end
    for k, v in pairs(p or {}) do
        o[k] = v
    end
    o.Parent = parent
    return o
end
function UI.new(class, parent, p)
    return uiBase(class, parent, nil, nil, nil, nil, {}, p)
end
function UI.frame(parent, x, y, w, h, p)
    return uiBase("Frame", parent, x, y, w, h, { BorderSizePixel = 0 }, p)
end
function UI.label(parent, text, x, y, w, h, p)
    return uiBase("TextLabel", parent, x, y, w, h,
        { BackgroundTransparency = 1, Text = text, Font = PX, TextSize = 12, TextColor3 = WHITE }, p)
end
function UI.button(parent, x, y, w, h, p)
    return uiBase("TextButton", parent, x, y, w, h,
        { BackgroundColor3 = DARK, BorderColor3 = LINE, BorderSizePixel = 1, Text = "",
            Font = PX, TextSize = 12, TextColor3 = WHITE, AutoButtonColor = false }, p)
end
function UI.checkbox(parent, x, y, on)
    local box = UI.frame(parent, x, y, 18, 18,
        { BackgroundColor3 = on and WHITE or DARK, BorderColor3 = Color3.fromRGB(120, 120, 120), BorderSizePixel = 2 })
    local inner = UI.frame(box, 5, 5, 8, 8,
        { BackgroundColor3 = Color3.fromRGB(10, 10, 10), Visible = on })
    return box, inner
end
function UI.toggle(parent, text, y, initial, opts)
    opts = opts or {}
    local on = initial == true
    local row = UI.button(parent, 10, y, 260, 24, {
        Size = UDim2.new(1, -20, 0, 24),
        BackgroundColor3 = ROWHL, BackgroundTransparency = on and 0 or 1, BorderSizePixel = 0 })
    local accent = UI.frame(row, 0, 0, 3, 24, { BackgroundColor3 = WHITE, Visible = on })
    local box, inner = UI.checkbox(row, 8, 3, on)
    UI.label(row, text, 34, 0, 150, 24, {
        Size = UDim2.new(1, -90, 1, 0),
        TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = WHITE })
    local stateLbl = UI.label(row, on and "ON" or "OFF", 210, 0, 40, 24, {
        Position = UDim2.new(1, -50, 0, 0),
        TextXAlignment = Enum.TextXAlignment.Right,
        TextColor3 = on and WHITE or Color3.fromRGB(120, 120, 120) })
    local function set(v, fire)
        on = v == true
        if fire and opts.onSet then
            opts.onSet(on)
        end
        accent.Visible = on
        inner.Visible = on
        row.BackgroundTransparency = on and 0 or 1
        box.BackgroundColor3 = on and WHITE or DARK
        stateLbl.Text = on and "ON" or "OFF"
        stateLbl.TextColor3 = on and WHITE or Color3.fromRGB(120, 120, 120)
    end
    row.Activated:Connect(function()
        set(not on, true)
    end)
    return set
end
function UI.slider(parent, x, y, w, frac, opts, onRel)
    local track = UI.button(parent, x, y, w, 24, {
        BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false })
    local rail = UI.frame(track, 6, 10, nil, 3,
        { Size = UDim2.new(1, -12, 0, 3), BackgroundColor3 = ROWHL, BorderSizePixel = 0 })
    local fill = UI.frame(rail, nil, nil, nil, nil,
        { Size = UDim2.fromScale(frac, 1), BackgroundColor3 = WHITE, BorderSizePixel = 0 })
    local knob = UI.frame(rail, nil, nil, 8, 14,
        { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(frac, 0, 0.5, 0),
            BackgroundColor3 = WHITE, BorderSizePixel = 0, ZIndex = 3 })
    local function setFrac(f)
        fill.Size = UDim2.fromScale(f, 1)
        knob.Position = UDim2.new(f, 0, 0.5, 0)
    end
    local active = nil
    local function setFromX(px)
        local inset = 6 * opts.scale()
        local rel = math.clamp((px - track.AbsolutePosition.X - inset) / math.max(1, track.AbsoluteSize.X - inset * 2), 0, 1)
        setFrac(rel)
        onRel(rel)
    end
    connect(RunService.RenderStepped:Connect(function()
        if active and active.UserInputType == Enum.UserInputType.MouseButton1 then
            if UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
                setFromX(UserInputService:GetMouseLocation().X)
            else
                active = nil
            end
        end
        if active and active.UserInputType == Enum.UserInputType.Touch then
            setFromX(active.Position.X)
        end
    end))
    track.InputBegan:Connect(function(inp)
        if active then
            return
        end
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            active = inp
            setFromX(inp.Position.X)
        end
    end)
    connect(UserInputService.InputChanged:Connect(function(inp)
        if not active then
            return
        end
        if active.UserInputType == Enum.UserInputType.MouseButton1
            and not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
            active = nil
            return
        end
        local mouseMove = active.UserInputType == Enum.UserInputType.MouseButton1
            and inp.UserInputType == Enum.UserInputType.MouseMovement
        if inp == active or mouseMove then
            setFromX(inp.Position.X)
        end
    end))
    connect(UserInputService.InputEnded:Connect(function(inp)
        if inp == active then
            active = nil
        end
    end))
    connect(UserInputService.WindowFocusReleased:Connect(function()
        active = nil
    end))
    return { track = track, fill = fill, knob = knob, set = function(f)
        setFrac(f)
    end }
end

-- Footer: gradient separator line + decrypt-style animated credit
-- (same animation as Sakizu's footer, text changed to the Penguin Mafia credit).
local FOOTER_TARGETS = { "Made by Penguin Mafia", "discord: thepenguinmafia" }
function UI.footer(root)
    local sep = UI.frame(root, nil, nil, nil, 1, {
        Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -32),
        BackgroundColor3 = WHITE })
    local grad = UI.new("UIGradient", sep, {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.5, 0),
            NumberSequenceKeypoint.new(1, 1),
        }),
        Offset = Vector2.new(-1, 0) })
    local tween = TweenService:Create(grad,
        TweenInfo.new(2, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1),
        { Offset = Vector2.new(1, 0) })
    tween:Play()
    footerTween = tween
    local footer = UI.label(root, FOOTER_TARGETS[1], nil, nil, nil, 18, {
        Size = UDim2.new(1, 0, 0, 18), Position = UDim2.new(0, 0, 1, -24),
        Font = Enum.Font.Code, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextColor3 = WHITE })
    task.spawn(function()
        local chars = "!<>-_\\/[]{}=+*^?#01"
        local index = 1
        while alive do
            local target = FOOTER_TARGETS[index]
            index = index % #FOOTER_TARGETS + 1
            for step = 0, #target * 2 do
                if not alive then
                    return
                end
                local revealed = math.floor(step / 2)
                local out = {}
                for i = 1, #target do
                    if i <= revealed then
                        out[i] = string.sub(target, i, i)
                    else
                        local r = math.random(1, #chars)
                        out[i] = string.sub(chars, r, r)
                    end
                end
                footer.Text = table.concat(out)
                task.wait(0.073)
            end
            footer.Text = target
            local holdUntil = os.clock() + 6
            while alive and os.clock() < holdUntil do
                task.wait(0.1)
            end
        end
    end)
end

-- ── Root window ────────────────────────────────────────────────────────────
local gui = Instance.new("ScreenGui")
gui.Name = "TempoUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
do
    local hosts = {}
    if gethui then
        local ok, hui = pcall(gethui)
        if ok and hui then table.insert(hosts, hui) end
    end
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 5)
    if playerGui and playerGui ~= hosts[1] then table.insert(hosts, playerGui) end
    for _, host in ipairs(hosts) do
        local old = host:FindFirstChild("TempoUI")
        while old do
            old:Destroy()
            old = host:FindFirstChild("TempoUI")
        end
    end
    for _, host in ipairs(hosts) do
        local ok = pcall(function() gui.Parent = host end)
        if ok and gui.Parent == host then break end
    end
end

local ROOT_W = 224
local ROOT_H = 308
local root = UI.frame(gui, 20, 90, ROOT_W, ROOT_H,
    { BackgroundColor3 = DARK, BorderColor3 = LINE, BorderSizePixel = 2, Active = true, ZIndex = 10 })
local rootScale = UI.new("UIScale", root)
local iconBtn = nil
local function fitScale()
    local vp = gui.AbsoluteSize
    if vp.X > 0 and vp.Y > 0 then
        rootScale.Scale = math.clamp(math.min((vp.X - 16) / ROOT_W, (vp.Y - 16) / ROOT_H), 0.5, 1)
        local maxX = math.max(0, vp.X - ROOT_W * rootScale.Scale)
        local maxY = math.max(0, vp.Y - ROOT_H * rootScale.Scale)
        root.Position = UDim2.fromOffset(
            math.clamp(root.Position.X.Offset, 0, maxX),
            math.clamp(root.Position.Y.Offset, 0, maxY))
        if iconBtn then
            iconBtn.Position = UDim2.fromOffset(
                math.clamp(iconBtn.Position.X.Offset, 0, math.max(0, vp.X - 44)),
                math.clamp(iconBtn.Position.Y.Offset, 0, math.max(0, vp.Y - 44)))
        end
    end
end
UI.frame(root, 0, 0, nil, 2, { Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = WHITE })
local header = UI.frame(root, 0, 2, nil, 30,
    { Size = UDim2.new(1, 0, 0, 30), BackgroundColor3 = HEAD, Active = true })
UI.frame(header, 10, 11, 8, 8, { BackgroundColor3 = WHITE })
UI.label(header, "TEMPO", 24, 0, nil, 30,
    { Size = UDim2.new(1, -80, 0, 30), TextXAlignment = Enum.TextXAlignment.Left })
local function titleBtn(text, x)
    return UI.button(header, nil, 3, 24, 24,
        { Position = UDim2.new(1, x, 0, 3), Text = text, TextSize = 15, TextColor3 = GREY })
end
local minBtn = titleBtn("-", -62)
local closeBtn = titleBtn("x", -34)
iconBtn = UI.button(gui, 20, 90, 44, 44,
    { Name = "FloatIcon", BorderSizePixel = 2, Text = "T", TextSize = 20, Visible = false, ZIndex = 10 })
UI.frame(iconBtn, 0, 0, nil, 2, { Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = WHITE })
UI.footer(root)

local mainPage = UI.frame(root, 0, 60, ROOT_W, 216, { BackgroundTransparency = 1 })
local statusPage = UI.frame(root, 0, 60, ROOT_W, 216, { BackgroundTransparency = 1, Visible = false })
local tabBtns = {}
local setTab
local setDropdown = function() end
tabBtns.MAIN = UI.button(root, 10, 34, 99, 22, { Text = "MAIN", BackgroundColor3 = WHITE, TextColor3 = DARK })
tabBtns.STATUS = UI.button(root, 115, 34, 99, 22, { Text = "STATUS" })
setTab = function(name)
    local isMain = name ~= "STATUS"
    mainPage.Visible = isMain
    statusPage.Visible = not isMain
    tabBtns.MAIN.BackgroundColor3 = isMain and WHITE or DARK
    tabBtns.MAIN.TextColor3 = isMain and DARK or WHITE
    tabBtns.STATUS.BackgroundColor3 = isMain and DARK or WHITE
    tabBtns.STATUS.TextColor3 = isMain and WHITE or DARK
    setDropdown(false)
end
for name, btn in pairs(tabBtns) do
    btn.Activated:Connect(function()
        setTab(name)
    end)
end

-- ── MAIN page: AUTO PLAY, PRESET, sliders ──────────────────────────────────
local autoPlayVisual
local function setAutoPlay(on, userAction)
    config.autoplay = on == true
    syncSettings()
    if userAction then saveConfig() end
    if autoPlayVisual then autoPlayVisual(config.autoplay, false) end
    if not config.autoplay and Binding then pcall(Binding.release) end
end
autoPlayVisual = UI.toggle(mainPage, "AUTO PLAY", 6, config.autoplay,
    { onSet = function(v) setAutoPlay(v, true) end })

local refreshSlidersHook = nil
local refreshPresetVisual = function() end
local dropdownOpen = false
local presetOptions = {}
local presetMarkers = {}

local presetRow = UI.button(mainPage, 10, 38, 260, 28,
    { Size = UDim2.new(1, -20, 0, 28), BackgroundColor3 = HEAD, BorderSizePixel = 0, Active = true, AutoButtonColor = false })
UI.new("UIStroke", presetRow, { Color = LINE, Thickness = 1 })
UI.label(presetRow, "PRESET", 10, 0, 70, 28,
    { TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GREY })
local presetValue = UI.label(presetRow, config.preset, 0, 0, 120, 28,
    { Position = UDim2.new(1, -146, 0, 0), Size = UDim2.fromOffset(112, 28),
        TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = WHITE })
local presetArrow = UI.label(presetRow, "v", 0, 0, 28, 28,
    { Position = UDim2.new(1, -28, 0, 0), Size = UDim2.fromOffset(28, 28),
        BackgroundColor3 = ROWHL, BackgroundTransparency = 0,
        TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = WHITE })

local presetShadow = UI.frame(mainPage, 14, 72, nil, 120, {
    Size = UDim2.new(1, -20, 0, 120), BackgroundColor3 = Color3.fromRGB(0, 0, 0),
    BackgroundTransparency = 0.45, BorderSizePixel = 0, Visible = false, ZIndex = 19 })

setDropdown = function(open)
    dropdownOpen = open == true
    presetArrow.Text = dropdownOpen and "^" or "v"
    for _, option in ipairs(presetOptions) do
        option.Visible = dropdownOpen
    end
    if presetShadow then
        presetShadow.Visible = dropdownOpen
    end
    if not dropdownOpen and refreshSlidersHook then
        refreshSlidersHook()
    end
end

refreshPresetVisual = function()
    presetValue.Text = config.preset
    for j, other in ipairs(presetOptions) do
        local selected = PRESET_NAMES[j] == config.preset
        other.BackgroundColor3 = selected and ROWHL or HEAD
        presetMarkers[j].Visible = selected
        local lbl = other:FindFirstChildOfClass("TextLabel")
        if lbl then
            lbl.TextColor3 = selected and WHITE or GREY
        end
    end
end

for i, name in ipairs(PRESET_NAMES) do
    local option = UI.button(mainPage, 10, 38 + i * 30, 260, 28, {
        Size = UDim2.new(1, -20, 0, 28), Visible = false,
        BackgroundColor3 = config.preset == name and ROWHL or HEAD, BorderSizePixel = 0,
        ZIndex = 20, Active = true, AutoButtonColor = false })
    UI.new("UIStroke", option, { Color = LINE, Thickness = 1 })
    local marker = UI.frame(option, 10, 11, 6, 6, {
        BackgroundColor3 = WHITE, Visible = config.preset == name, ZIndex = 21 })
    UI.label(option, name, 26, 0, 160, 28, {
        Size = UDim2.new(1, -36, 1, 0), ZIndex = 21,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextColor3 = config.preset == name and WHITE or GREY })
    option.MouseEnter:Connect(function()
        if config.preset ~= name then
            option.BackgroundColor3 = ROWHL
        end
    end)
    option.MouseLeave:Connect(function()
        option.BackgroundColor3 = config.preset == name and ROWHL or HEAD
    end)
    option.Activated:Connect(function()
        config.preset = name
        refreshPresetVisual()
        setDropdown(false)
        if refreshSlidersHook then
            refreshSlidersHook()
        end
        syncSettings()
        saveConfig()
    end)
    presetOptions[#presetOptions + 1] = option
    presetMarkers[#presetMarkers + 1] = marker
end
presetRow.Activated:Connect(function()
    setDropdown(not dropdownOpen)
end)
connect(UserInputService.InputBegan:Connect(function(inp)
    if not dropdownOpen or not root.Visible then return end
    if inp.UserInputType ~= Enum.UserInputType.MouseButton1 and inp.UserInputType ~= Enum.UserInputType.Touch then return end
    local relX = (inp.Position.X - root.AbsolutePosition.X) / rootScale.Scale
    local relY = (inp.Position.Y - root.AbsolutePosition.Y) / rootScale.Scale
    if relX < 8 or relX > 216 or relY < 96 or relY > 250 then
        setDropdown(false)
    end
end))

local settingSliders = {}
local function refreshSliders()
    local params = currentParams()
    for _, setting in ipairs(settingSliders) do
        local value = params[setting.key]
        setting.slider.set((value - setting.min) / (setting.max - setting.min))
        setting.valueLabel.Text = setting.format(value)
    end
end

local function makeSetting(def)
    local minValue, maxValue = LIMITS[def.key][1], LIMITS[def.key][2]
    local labelLabel = UI.label(mainPage, def.label, 10, def.y, 44, 24,
        { TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GREY })
    local valueLabel = UI.label(mainPage, "", 0, def.y, 44, 24,
        { Position = UDim2.new(1, -54, 0, def.y), Size = UDim2.fromOffset(44, 24),
            TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = WHITE })
    local entry = { key = def.key, min = minValue, max = maxValue, format = def.format,
        labelLabel = labelLabel, valueLabel = valueLabel }
    local params = currentParams()
    local slider = UI.slider(mainPage, 54, def.y, 112, (params[def.key] - minValue) / (maxValue - minValue),
        { scale = function() return rootScale.Scale end }, function(rel)
            if dropdownOpen then
                refreshSliders()
                return
            end
            local value = math.floor(entry.min + rel * (entry.max - entry.min) + 0.5)
            local switched = false
            if config.preset ~= "CUSTOM" then
                local base = currentParams()
                config.custom = { Great = base.Great, Good = base.Good, Miss = base.Miss,
                    Jitter = base.Jitter, Offset = base.Offset }
                config.preset = "CUSTOM"
                switched = true
                refreshPresetVisual()
                refreshSliders()
            end
            if switched or config.custom[entry.key] ~= value then
                config.custom[entry.key] = value
                syncSettings()
                queueSave()
            end
            valueLabel.Text = entry.format(value)
        end)
    entry.slider = slider
    settingSliders[#settingSliders + 1] = entry
end
for _, def in ipairs(SETTING_DEFS) do
    makeSetting(def)
end
refreshSliders()
refreshSlidersHook = refreshSliders

-- ── STATUS page ────────────────────────────────────────────────────────────
local statusValues = {}
local function addStatusRow(y, label, compact)
    local row = UI.frame(statusPage, 10, y, 204, 22, { BackgroundColor3 = HEAD })
    UI.new("UIStroke", row, { Color = LINE, Thickness = 1 })
    UI.label(row, label, 8, 0, 60, 22,
        { TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GREY })
    local valueWidth = compact and 150 or 120
    local value = UI.label(row, "-", 0, 0, valueWidth, 22,
        { Position = UDim2.new(1, -(valueWidth + 8), 0, 0), Size = UDim2.fromOffset(valueWidth, 22),
            TextSize = compact and 10 or 12, TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = WHITE })
    return value
end
local statusOrder = {
    { key = "engine", label = "ENGINE" },
    { key = "session", label = "SESSION" },
    { key = "song", label = "SONG", compact = true },
    { key = "solo", label = "SOLO", compact = true },
    { key = "queue", label = "QUEUE" },
    { key = "hits", label = "HITS" },
    { key = "duck", label = "DUCK" },
    { key = "hotkey", label = "HOTKEY" },
}
for i, def in ipairs(statusOrder) do
    statusValues[def.key] = addStatusRow(4 + (i - 1) * 26, def.label, def.compact)
end

local function refreshStatus()
    statusValues.engine.Text = Engine.state
    statusValues.session.Text = Binding and Binding.name or "PENDING"
    local info = nil
    if Binding and type(Binding.describe) == "function" then
        local ok, res = pcall(Binding.describe)
        if ok and type(res) == "table" then info = res end
    end
    if info and type(info.song) == "string" and #info.song > 0 then
        statusValues.song.Text = string.upper(info.song)
    else
        statusValues.song.Text = "-"
    end
    if info and type(info.soloCard) == "string" and #info.soloCard > 0 then
        local txt = string.upper(info.soloCard)
        if info.soloWho == "You" then
            txt = txt .. " (YOU)"
        end
        statusValues.solo.Text = txt
    else
        statusValues.solo.Text = "-"
    end
    statusValues.queue.Text = tostring(Engine.queue)
    statusValues.hits.Text = tostring(Engine.hits) .. " / " .. tostring(Engine.hits + Engine.misses)
    statusValues.duck.Text = Binding and "AUTO" or "-"
    statusValues.hotkey.Text = "R-SHIFT"
end

-- ── Window controls: minimize icon, drag, hotkey, cleanup ──────────────────
local function makeDraggable(handle, target)
    local active, dragStart, frameStart = nil, nil, nil
    handle.InputBegan:Connect(function(inp)
        if active then return end
        if inp.UserInputType ~= Enum.UserInputType.MouseButton1 and inp.UserInputType ~= Enum.UserInputType.Touch then return end
        active = inp
        dragStart = inp.Position
        frameStart = target.Position
    end)
    connect(UserInputService.InputChanged:Connect(function(inp)
        if not active then return end
        if active.UserInputType == Enum.UserInputType.MouseButton1
            and not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
            active = nil
            return
        end
        local sameTouch = inp == active
        local mouseMove = active.UserInputType == Enum.UserInputType.MouseButton1
            and inp.UserInputType == Enum.UserInputType.MouseMovement
        if not sameTouch and not mouseMove then return end
        local d = inp.Position - dragStart
        local vp = gui.AbsoluteSize
        local maxX = math.max(0, vp.X - target.AbsoluteSize.X)
        local maxY = math.max(0, vp.Y - target.AbsoluteSize.Y)
        target.Position = UDim2.fromOffset(
            math.clamp(frameStart.X.Offset + d.X, 0, maxX),
            math.clamp(frameStart.Y.Offset + d.Y, 0, maxY))
    end))
    connect(UserInputService.InputEnded:Connect(function(inp)
        if inp == active then active = nil end
    end))
    connect(UserInputService.WindowFocusReleased:Connect(function()
        active = nil
    end))
end
makeDraggable(header, root)
makeDraggable(iconBtn, iconBtn)

local iconDownPos = nil
iconBtn.InputBegan:Connect(function(inp)
    if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
        iconDownPos = iconBtn.AbsolutePosition
    end
end)
iconBtn.Activated:Connect(function()
    local moved = iconDownPos and (iconBtn.AbsolutePosition - iconDownPos).Magnitude or 0
    iconDownPos = nil
    if moved < 8 then
        root.Position = iconBtn.Position
        iconBtn.Visible = false
        root.Visible = true
        fitScale()
    end
end)

minBtn.Activated:Connect(function()
    setDropdown(false)
    iconBtn.Position = root.Position
    root.Visible = false
    iconBtn.Visible = true
end)

local shiftIsLaneKey = false
do
    local okC, client = pcall(function() return LocalPlayer.PlayerScripts:FindFirstChild("Client") end)
    if okC and client then
        local ctrl = client:FindFirstChild("Controls")
        if ctrl then
            local okK, mod = pcall(require, ctrl)
            if okK and type(mod) == "table" and type(mod.keys) == "function" then
                local okKeys, keys = pcall(mod.keys)
                if okKeys and type(keys) == "table" then
                    for _, k in ipairs(keys) do
                        if k == "RightShift" then shiftIsLaneKey = true end
                    end
                end
            end
        end
    end
end

connect(UserInputService.InputBegan:Connect(function(input, processed)
    if shiftIsLaneKey then return end
    if not processed and input.KeyCode == Enum.KeyCode.RightShift then
        if iconBtn.Visible then
            iconBtn.Visible = false
            root.Visible = true
            fitScale()
        else
            root.Visible = not root.Visible
        end
        if not root.Visible then
            setDropdown(false)
        end
    end
end))

connect(gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitScale))
fitScale()

cleanup = function()
    if cleaned then return end
    cleaned = true
    alive = false
    for _, c in ipairs(connections) do
        pcall(function() c:Disconnect() end)
    end
    table.clear(connections)
    if Binding and Binding.release then
        pcall(Binding.release)
    end
    saveConfig()
    if footerTween then
        pcall(function() footerTween:Cancel() end)
    end
    if gui then
        pcall(function() gui:Destroy() end)
    end
    if shared.__TempoUnload == cleanup then
        shared.__TempoUnload = nil
    end
end
shared.__TempoUnload = cleanup
gui.Destroying:Connect(function()
    if not cleaned then cleanup() end
end)
closeBtn.Activated:Connect(function()
    cleanup()
end)

-- ── Engine loop + status loop ──────────────────────────────────────────────
local resolveClock = 0
if PlaceIsTarget then
    Binding = resolveBinding()
end

connect(RunService.Heartbeat:Connect(function(dt)
    local ok, err = pcall(function()
        if type(dt) == "number" and dt > 0 then
            Engine.frameDt += (math.clamp(dt, 1 / 240, 0.25) - Engine.frameDt) * 0.08
        end
        if not Binding and PlaceIsTarget then
            resolveClock += dt or 0
            if resolveClock >= 1 then
                resolveClock = 0
                Binding = resolveBinding()
            end
        end
        if Binding then
            local okNow, now = pcall(Binding.now)
            if okNow and type(now) == "number" then
                stepEngine(now)
            end
        else
            stepEngine(0)
        end
    end)
    if not ok then
        Engine.state = "ERROR"
        local msg = tostring(err)
        if Engine.lastError ~= msg then
            Engine.lastError = msg
            warn("[TEMPO] engine error: " .. msg)
        end
    end
end))

local statusClock = 0
connect(RunService.Heartbeat:Connect(function(dt)
    statusClock += dt or 0
    if statusClock < 0.2 then return end
    statusClock = 0
    pcall(refreshStatus)
end))

refreshPresetVisual()
refreshSliders()
setTab("MAIN")
refreshStatus()
