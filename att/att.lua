-- att.lua (Refactored)
addon.name    = 'att'
addon.author  = 'Nils'
addon.version = '5.2.0'
addon.desc    = 'Attendance manager'

require('common')

local imgui      = require('imgui')
local io_init    = imgui.GetIO()
if io_init then
    io_init.MouseDrawCursor = false
end

-- Localized modules/globals for performance optimization
local os         = os
local string     = string
local table      = table
local math       = math
local AshitaCore = AshitaCore
local chat       = require('chat')
local struct     = require('struct')
local resources  = require('resources')
local memory     = require('memory')
local attendance = require('attendance')
local helpers    = require('helpers')
local ui         = require('ui')
local constants  = require('constants')
local messages   = require('messages')
local function serialize(val)
    local t = type(val)
    if t == "number" then
        return tostring(val)
    elseif t == "boolean" then
        return tostring(val)
    elseif t == "string" then
        return string.format("%q", val)
    elseif t == "table" then
        local parts = {}
        for k, v in pairs(val) do
            local key_str
            if type(k) == "string" then
                key_str = string.format("[%q]", k)
            else
                key_str = string.format("[%s]", tostring(k))
            end
            table.insert(parts, key_str .. " = " .. serialize(v))
        end
        return "{\n" .. table.concat(parts, ",\n") .. "\n}"
    else
        return "nil"
    end
end

local function load_config()
    local path = addon.path .. 'config.lua'
    local f = loadfile(path)
    if f then
        local success, res = pcall(f)
        if success and type(res) == 'table' then
            local loaded = {
                autoPopout = true,
                uiEnabled = true,
                displayMode = 'full',
                selfAttestEvents = {},
                defaultLS2 = false,
                uiScale = 1.0,
                popoutHideTitle = false,
                popoutHideBg = false,
                popoutLockPosition = false,
                popoutTheme = 'Slate',
                popoutRounding = 5.0,
                popoutBtnHeight = 42,
                popoutWidth = 220
            }
            if type(res.autoPopout) == 'boolean' then loaded.autoPopout = res.autoPopout end
            if type(res.uiEnabled) == 'boolean' then loaded.uiEnabled = res.uiEnabled end
            if res.displayMode == 'full' or res.displayMode == 'hnm' then loaded.displayMode = res.displayMode end
            if type(res.defaultLS2) == 'boolean' then loaded.defaultLS2 = res.defaultLS2 end
            if type(res.uiScale) == 'number' then loaded.uiScale = res.uiScale end
            if type(res.popoutHideTitle) == 'boolean' then loaded.popoutHideTitle = res.popoutHideTitle end
            if type(res.popoutHideBg) == 'boolean' then loaded.popoutHideBg = res.popoutHideBg end
            if type(res.popoutLockPosition) == 'boolean' then loaded.popoutLockPosition = res.popoutLockPosition end
            if type(res.popoutTheme) == 'string' then loaded.popoutTheme = res.popoutTheme end
            if type(res.popoutRounding) == 'number' then loaded.popoutRounding = res.popoutRounding end
            if type(res.popoutBtnHeight) == 'number' then loaded.popoutBtnHeight = res.popoutBtnHeight end
            if type(res.popoutWidth) == 'number' then loaded.popoutWidth = res.popoutWidth end
            if type(res.selfAttestEvents) == 'table' then
                for k, v in pairs(res.selfAttestEvents) do
                    loaded.selfAttestEvents[k] = v
                end
            end
            return loaded
        end
    end
    return {
        autoPopout = true,
        uiEnabled = true,
        displayMode = 'full',
        selfAttestEvents = {},
        defaultLS2 = false,
        uiScale = 1.0,
        popoutHideTitle = false,
        popoutHideBg = false,
        popoutLockPosition = false,
        popoutTheme = 'Slate',
        popoutRounding = 5.0,
        popoutBtnHeight = 42,
        popoutWidth = 220
    }
end

local function save_config(cfg)
    local path = addon.path .. 'config.lua'
    local file = io.open(path, 'w')
    if file then
        file:write("return " .. serialize(cfg))
        file:close()
    end
end

local config = load_config()

-- Global State
local state = {
    debugMode    = false,
    selectedMode = 'HNM',
    g_SAMode     = false,
    g_LSMode     = config.defaultLS2 and 'ls2' or 'ls',
    
    isAttendanceWindowOpen = false,
    attendanceDetailedView = false,
    isAttendLauncherOpen   = false,
    isPopoutOpen           = false,
    autoPopout             = config.autoPopout,
    uiEnabled              = (config.uiEnabled ~= false),
    displayMode            = config.displayMode or 'full',
    selfAttestEvents       = config.selfAttestEvents,
    defaultLS2             = config.defaultLS2,
    uiScale                = config.uiScale or 1.0,
    requestedTab           = nil,

    popoutHideTitle        = (config.popoutHideTitle == true),
    popoutHideBg           = (config.popoutHideBg == true),
    popoutLockPosition     = (config.popoutLockPosition == true),
    popoutTheme            = config.popoutTheme or 'Slate',
    popoutRounding         = config.popoutRounding or 5.0,
    popoutBtnHeight        = config.popoutBtnHeight or 42,
    popoutWidth            = config.popoutWidth or 220,

    pendingEventName     = nil,
    pendingAttend        = nil, -- { eventName, useLS2, selfAttest, saStarted, lastSig, anyFound, fireTimes, nextIndex }
    pendingSeaScan       = nil, -- { fireTimes, nextIndex, anyAdded }
    pendingGather        = nil, -- { eventName, fireTimes, nextIndex, lastSig, anyFound, writeMode }

    attendUseLS2         = config.defaultLS2,
    attendDelaySec       = 3,
    attendSelfAttest     = false,

    selfAttendanceStart  = nil,
    saTimerDuration      = constants.DEFAULT_SA_DURATION,
    saAnnounced2Min      = false,
    saAnnounced1Min      = false,
    
    scanNextLetter       = nil,
    isScanningLetter     = false,
    isScanningAll        = false,
    abortScanAll         = false,
    isRefreshing         = false,
    
    suggestions          = { evs={}, zone='' },
    lastDetectedZid      = nil,
    attForceRefreshAt    = nil
}

--------------------------------------------------------------------------------
-- INITIALIZATION
--------------------------------------------------------------------------------
ashita.events.register('load', 'att_load_cb', function()
    resources.load(addon.path)
    local io = imgui.GetIO()
    if io then
        io.MouseDrawCursor = false
    end
end)

--------------------------------------------------------------------------------
-- UTILS
--------------------------------------------------------------------------------
local function ls_prefix()
    return (state.g_LSMode == 'ls2') and '/l2 ' or '/l '
end

local function resolve_zone_events(zid)
    local rawEvs, zname = attendance.resolve_events_for_zone(zid)
    local evs = {}
    if rawEvs then
        for _, ev in ipairs(rawEvs) do
            if constants.is_event_visible(ev, state.displayMode) then
                table.insert(evs, ev)
            end
        end
    end
    
    -- Sort logic (needs category order from resources)
    if #evs > 1 then
        local order = {}
        local idx = 1
        for _, cat in ipairs(resources.attendCategoriesOrder) do
            for _, ev in ipairs(resources.attendCategories[cat] or {}) do
                order[ev] = idx
                idx = idx + 1
            end
        end
        table.sort(evs, function(a, b)
            local oa = order[a] or 999999
            local ob = order[b] or 999999
            if oa ~= ob then return oa < ob end
            return a < b
        end)
    end
    return evs, zname
end

local function sync_popout_visibility()
    if not state.uiEnabled or not state.autoPopout then
        state.isPopoutOpen = false
    elseif state.suggestions and state.suggestions.evs and #state.suggestions.evs > 0 then
        state.isPopoutOpen = true
    else
        state.isPopoutOpen = false
    end
end

local function update_suggestions()
    local zid = memory.get_current_zone_id()
    local evs, zname = resolve_zone_events(zid)
    state.suggestions = { evs = evs, zone = zname }
    state.lastDetectedZid = zid
end

local function set_display_mode(mode)
    if mode ~= 'full' and mode ~= 'hnm' then return false end
    config.displayMode = mode
    save_config(config)
    state.displayMode = mode
    update_suggestions()
    sync_popout_visibility()
    return true
end

local function set_ui_enabled(enabled)
    enabled = (enabled == true)
    config.uiEnabled = enabled
    save_config(config)
    state.uiEnabled = enabled
    if enabled then
        update_suggestions()
        sync_popout_visibility()
    else
        state.isPopoutOpen = false
    end
end

local function get_sa_flags()
    return state.g_SAMode
end

local function get_search_area(eventName)
    -- 1. Check if the player is currently in one of the credit zones for eventName
    local curZid = memory.get_current_zone_id()
    local curZoneName = resources.attZoneList[curZid]
    if curZoneName then
        local normCurZone = helpers.norm(curZoneName)
        if resources.attCreditZoneIds[eventName] and resources.attCreditZoneIds[eventName][curZid] then
            if resources.zoneToSearchArea[curZoneName] then
                return resources.zoneToSearchArea[curZoneName]
            end
        end
        if resources.attCreditNames[eventName] then
            for _, z in ipairs(resources.attCreditNames[eventName]) do
                if helpers.norm(z) == normCurZone and resources.zoneToSearchArea[z] then
                    return resources.zoneToSearchArea[z]
                end
            end
        end
    end

    -- 2. Explicit event search area if defined
    if resources.attSearchArea[eventName] and resources.attSearchArea[eventName] ~= '' then
        return resources.attSearchArea[eventName]
    end
    
    -- 3. Fallback: first credit zone or zone name
    local zoneName = eventName
    if resources.attCreditNames[eventName] and resources.attCreditNames[eventName][1] then
        zoneName = resources.attCreditNames[eventName][1]
    end
    
    local searchArea = resources.zoneToSearchArea[zoneName]
    if not searchArea then
        searchArea = zoneName:gsub('%-', '_'):match('^[^%s_]+') or zoneName
    end
    return searchArea
end

local function build_populate_offsets(normalDelay)
    local delay = tonumber(normalDelay)
    if delay == nil then delay = 3 end
    if delay < 0 then delay = 0 end

    local offsets = {}
    if delay > 0.5 then
        table.insert(offsets, 0.5)
    end
    if delay > 1.5 then
        table.insert(offsets, 1.5)
    end
    table.insert(offsets, delay)
    return offsets
end

local function build_populate_times(normalDelay)
    local now = os.clock()
    local offsets = build_populate_offsets(normalDelay)
    local times = {}
    for _, off in ipairs(offsets) do
        table.insert(times, now + off)
    end
    return times
end

local function start_sa_mode(eventName, rosterAlreadyBuilt)
    state.g_SAMode = true
    state.selfAttendanceStart = os.time()
    state.saTimerDuration = constants.DEFAULT_SA_DURATION
    state.saAnnounced2Min = false
    state.saAnnounced1Min = false

    if not rosterAlreadyBuilt then
        attendance.build_credit_roster(eventName)
    end

    local pm = AshitaCore:GetMemoryManager():GetParty()
    local selfName = pm and pm:GetMemberName(0)
    attendance.populate_sa_start(eventName, selfName)

    state.isAttendanceWindowOpen = true
    AshitaCore:GetChatManager():QueueCommand(1,
        ls_prefix() .. string.format(messages.SA_START, eventName)
    )
end

local function queue_attend_launch(eventName)
    local area = get_search_area(eventName)
    
    if not area or area == '' then
        print(string.format('[att] No search area found for "%s".', eventName))
        return
    end

    attendance.clear()
    state.selectedMode = 'HNM'
    state.g_LSMode = state.attendUseLS2 and 'ls2' or 'ls'
    state.g_SAMode = false
    state.selfAttendanceStart = nil
    state.scanNextLetter = nil
    state.isScanningLetter = false
    state.isScanningAll = false
    state.abortScanAll = false
    state.isRefreshing = false
    state.pendingSeaScan = nil
    state.pendingGather = nil
    state.pendingAttend = nil
    state.pendingEventName = eventName
    state.isAttendanceWindowOpen = true

    if eventName == 'Current Zone' then
        local zid = memory.get_current_zone_id()
        local zname = resources.attZoneList[zid] or 'UnknownZone'
        resources.attCreditNames['Current Zone']   = { zname }
        resources.attCreditZoneIds['Current Zone'] = { [zid] = true }
    end

    local lsSearch = state.attendUseLS2 and 'linkshell2' or 'linkshell'
    AshitaCore:GetChatManager():QueueCommand(1, string.format('/sea %s %s', area, lsSearch))

    state.pendingAttend = {
        eventName  = eventName,
        useLS2     = state.attendUseLS2,
        selfAttest = state.attendSelfAttest or (state.selfAttestEvents[eventName] == true),
        saStarted  = false,
        lastSig    = nil,
        anyFound   = false,
        fireTimes  = build_populate_times(state.attendDelaySec),
        nextIndex  = 1,
    }
end

--------------------------------------------------------------------------------
local function trigger_refresh()
    if state.isScanningAll or state.isScanningLetter or state.isRefreshing then return end

    local ev = state.pendingEventName
    if not ev or ev == '' then
        local curZid = memory.get_current_zone_id()
        ev = state.suggestions.zone or resources.attZoneList[curZid] or 'Current Zone'
        state.pendingEventName = ev
    end

    local area = get_search_area(ev)
    if not area or area == '' then
        local curZid = memory.get_current_zone_id()
        local curZoneName = resources.attZoneList[curZid]
        if curZoneName then
            area = resources.zoneToSearchArea[curZoneName] or curZoneName:gsub('%-', '_'):match('^[^%s_]+')
        end
    end

    local lsSearch = (state.g_LSMode == 'ls2' or state.attendUseLS2) and 'linkshell2' or 'linkshell'
    local is_sa = get_sa_flags()

    state.pendingAttend = nil
    state.pendingGather = nil
    state.pendingSeaScan = nil
    state.isRefreshing = true
    state.isAttendanceWindowOpen = true

    ashita.tasks.once(0, function()
        -- 1. Close open search window with 3 escape presses
        for i = 1, 3 do
            AshitaCore:GetChatManager():QueueCommand(-1, '/sendkey escape down')
            coroutine.sleep(0.06)
            AshitaCore:GetChatManager():QueueCommand(-1, '/sendkey escape up')
            coroutine.sleep(0.06)
        end

        -- 2. 1 second delay between escapes and new search
        coroutine.sleep(1.0)

        -- 3. Reopen search window for current event
        if ev == 'Global Search' or area == 'all' then
            AshitaCore:GetChatManager():QueueCommand(1, string.format('/sea all %s', lsSearch))
        elseif area and area ~= '' then
            AshitaCore:GetChatManager():QueueCommand(1, string.format('/sea %s %s', area, lsSearch))
        else
            print(string.format('[att] No search area found to refresh for "%s".', tostring(ev or 'Current Zone')))
        end

        -- 4 & 5. Populate at 0.5s, 1.5s, and normal delay
        local waitSec = tonumber(state.attendDelaySec) or 2
        if waitSec < 2 then waitSec = 2 end
        local offsets = build_populate_offsets(waitSec)
        local prevOffset = 0
        local anyAdded = false
        for idx, off in ipairs(offsets) do
            local delta = off - prevOffset
            if delta > 0 then
                coroutine.sleep(delta)
            end
            prevOffset = off
            local isFinal = (idx >= #offsets)
            local added = attendance.gather_zone(ev, is_sa, not isFinal or anyAdded)
            if added > 0 then anyAdded = true end
        end

        AshitaCore:GetChatManager():QueueCommand(-1, '/releasekeys')
        state.isRefreshing = false
        print(string.format('[att] Refreshed attendance for "%s".', tostring(ev)))
    end)
end

--------------------------------------------------------------------------------
local function trim_to_party()
    local pm = AshitaCore:GetMemoryManager():GetParty()
    if not pm then return 0, 0 end

    local partyNames = {}
    local activeCount = 0
    for i = 0, 17 do
        local isActive = true
        if pm.GetMemberIsActive then
            isActive = (pm:GetMemberIsActive(i) == 1)
        end
        if isActive then
            local name = pm:GetMemberName(i)
            if name and type(name) == 'string' then
                name = helpers.trim(name)
                if #name > 0 then
                    partyNames[name:lower()] = true
                    activeCount = activeCount + 1
                end
            end
        end
    end

    if activeCount == 0 then
        print(chat.header('att') .. 'No active party or alliance members found.')
        return 0, 0
    end

    local beforeCount = #attendance.data
    local filtered = {}
    for _, r in ipairs(attendance.data) do
        local cleanName = helpers.clean_name(r.name):lower()
        if partyNames[cleanName] then
            table.insert(filtered, r)
        end
    end
    local removed = beforeCount - #filtered
    attendance.data = filtered
    print(chat.header('att') .. string.format('Trimmed attendance to %d party/alliance member(s) (removed %d).', #attendance.data, removed))
    return #attendance.data, removed
end

-- COMMAND HANDLERS
--------------------------------------------------------------------------------
-- /att
ashita.events.register('command', 'att_command_cb', function(e)
    local args = e.command:args()
    if #args == 0 or args[1]:lower() ~= '/att' then return end
    e.blocked = true

    if #args == 1 then
        print(chat.header('att') .. 'Available Commands:')
        print(' - /attend : Toggles the Main Menu (Events, Preferences, Tools).')
        print(' - /attui [on|off] : Toggles the floating zone popout UI (commands still work).')
        print(' - /attmode [full|hnm] : Switches between Full and HNM-only display modes.')
        print(' - /att here : Scans attendance for the current zone\'s event.')
        print(' - /att all : Scans all online linkshell members.')
        print(' - /att refresh : Refreshes attendance search for current event.')
        print(' - /att party : Trims attendance to current party/alliance members.')
        print(' - /att add <name> : Manually adds or confirms a player.')
        print(' - /att status [name] : Checks check-in status for a player.')
        print(' - /att [ls / ls2] [h / e] [sa] <event> : Scans a specific event.')
        print('      - ls / ls2: Linkshell 1 or 2 (Default: ' .. (state.defaultLS2 and 'LS2' or 'LS') .. ')')
        print('      - h / e: Auto-save to HNM (h) or Event (e) format')
        print('      - sa: Run in Self-Attendance check-in mode')
        print(' - /att pref : Opens preferences in the Main Menu.')
        print(' - /att scale [value] : Gets or sets the UI scale (0.5 - 3.0).')
        print(' - /att debugmode : Toggle verbose debug logging.')
        return
    end

    -- /att status [name]
    if #args >= 2 and args[2]:lower() == 'status' then
        local targetName = args[3]
        if not targetName or targetName == '' then
            local pm = AshitaCore:GetMemoryManager():GetParty()
            targetName = pm and pm:GetMemberName(0) or ''
        end
        local statusCode, statusLabel = attendance.get_player_status(targetName)
        print(chat.header('att') .. string.format('Status for %s: %s', targetName, statusLabel))
        return
    end

    -- /att add <name>
    if #args >= 3 and args[2]:lower() == 'add' then
        local targetName = args[3]
        local success, msg = attendance.manual_add_player(targetName)
        print(chat.header('att') .. string.format('%s: %s', targetName, msg or (success and 'Added' or 'Failed')))
        return
    end

    -- /att pref
    if #args == 2 and (args[2]:lower() == 'pref' or args[2]:lower() == 'menu') then
        state.isAttendLauncherOpen = true
        if args[2]:lower() == 'pref' then
            state.requestedTab = 'Preferences'
        end
        update_suggestions()
        return
    end

    -- /att scale [value]
    if #args >= 2 and (args[2]:lower() == 'scale' or args[2]:lower() == 'uiscale') then
        if #args >= 3 then
            local num = tonumber(args[3])
            if num and num >= 0.5 and num <= 3.0 then
                num = math.floor(num * 100 + 0.5) / 100
                config.uiScale = num
                save_config(config)
                state.uiScale = num
                print(chat.header('att') .. string.format('UI Scale set to %.2fx (%.0f%%).', num, num * 100))
            else
                print(chat.header('att') .. 'Invalid scale value. Specify a number between 0.5 and 3.0 (e.g. /att scale 1.25).')
            end
        else
            print(chat.header('att') .. string.format('Current UI Scale: %.2fx (%.0f%%). Use /att scale <0.5-3.0> to change.', state.uiScale or 1.0, (state.uiScale or 1.0) * 100))
        end
        return
    end

    -- /att debugmode
    if #args == 2 and args[2]:lower() == 'debugmode' then
        state.debugMode = not state.debugMode
        attendance.debug = state.debugMode
        print(chat.header('att') .. 'Debug Mode: ' .. (state.debugMode and 'ON (Verbose)' or 'OFF'))
        return
    end

    -- /att here
    if #args == 2 and args[2]:lower() == 'here' then
        local zid = memory.get_current_zone_id()
        local evs, _ = resolve_zone_events(zid)
        if evs and evs[1] then
            local lsFlag = state.defaultLS2 and 'ls2' or 'ls'
            state.isAttendanceWindowOpen = true
            AshitaCore:GetChatManager():QueueCommand(1, string.format('/att %s "%s"', lsFlag, evs[1]))
        else
            if state.displayMode == 'hnm' then
                print('[att] No active HNM/NM event found for current zone (HNM mode). Use /attmode full for all events.')
            else
                print('[att] No event found for current zone.')
            end
        end
        return
    end

    -- /att refresh
    if #args == 2 and args[2]:lower() == 'refresh' then
        trigger_refresh()
        return
    end

    -- /att party / partyonly
    if #args == 2 and (args[2]:lower() == 'party' or args[2]:lower() == 'partyonly') then
        trim_to_party()
        return
    end

    
    -- /att memscan
    if #args == 2 and args[2]:lower() == 'memscan' then
        local ptr = memory.find_entity_list()
        if ptr ~= 0 then
             print(string.format('[att] Suggested Pointer: 0x%08X', ptr))
        else
             print('[att] Could not find Entity List via signature.')
        end
        return
    end

    -- /att all
    if #args == 2 and args[2]:lower() == 'all' then
        attendance.clear()
        state.selectedMode = 'HNM' 
        state.g_LSMode = state.defaultLS2 and 'ls2' or 'ls'
        state.g_SAMode = false
        state.selfAttendanceStart = nil
        state.pendingAttend = nil
        state.pendingSeaScan = nil
        state.pendingEventName = 'Global Search'
        
        -- Dynamic resource mapping to support "all" area
        resources.attSearchArea['Global Search'] = 'all'
        
        local lsSearch = (state.g_LSMode == 'ls2') and 'linkshell2' or 'linkshell'
        AshitaCore:GetChatManager():QueueCommand(1, string.format('/sea all %s', lsSearch))
        state.pendingGather = {
            eventName = 'Global Search',
            fireTimes = build_populate_times(state.attendDelaySec),
            nextIndex = 1,
            lastSig   = nil,
            anyFound  = false,
            writeMode = nil
        }
        state.isAttendanceWindowOpen = true
        return
    end

    -- Reset
    attendance.clear()
    state.selectedMode = 'HNM'
    state.g_LSMode     = nil
    state.g_SAMode     = false
    state.selfAttendanceStart = nil
    state.scanNextLetter      = nil
    state.isScanningLetter    = false
    state.isScanningAll       = false
    state.abortScanAll        = false
    state.isRefreshing        = false
    state.pendingSeaScan      = nil
    state.pendingAttend       = nil
    state.pendingGather       = nil
    state.isAttendanceWindowOpen = true

    local lsMode, writeMode, saFlag = nil, nil, false
    local aliasParts = {}

    for i = 2, #args do
        local a  = args[i]
        local al = a:lower()
        if     al == 'ls'  then lsMode    = 'ls'
        elseif al == 'ls2' then lsMode    = 'ls2'
        elseif al == 'h'   then writeMode = 'HNM'
        elseif al == 'e'   then writeMode = 'Event'
        elseif al == 'sa'  then saFlag    = true
        else table.insert(aliasParts, a) end
    end

    local alias = table.concat(aliasParts, ' '):gsub('^"(.*)"$', '%1')
    if lsMode == nil then
        lsMode = state.defaultLS2 and 'ls2' or 'ls'
    end
    state.g_LSMode = lsMode

    -- Resolve Event
    local doSearch = (alias ~= '')
    if alias ~= '' then
        state.pendingEventName = resources.attShortNames[alias:lower()] or alias
    else
        state.pendingEventName = 'Current Zone'
    end

    -- Special handling for Current Zone
    if state.pendingEventName == 'Current Zone' then
        local zid = memory.get_current_zone_id()
        local zname = resources.attZoneList[zid] or 'UnknownZone'
        resources.attCreditNames['Current Zone']   = { zname }
        resources.attCreditZoneIds['Current Zone'] = { [zid] = true }
    end

    -- SA MODE
    local isSelfAttest = saFlag
    if state.selfAttestEvents[state.pendingEventName] and not (alias == '' and state.pendingEventName == 'Current Zone') then
        isSelfAttest = true
    end

    if isSelfAttest then
        start_sa_mode(state.pendingEventName, false)
        return
    end

    -- POPULATION / GATHER FLOW
    -- 1. Determine Search Area
    local area = get_search_area(state.pendingEventName)
    
    if not saFlag and area and area ~= '' and doSearch then
        -- Trigger Search
        local lsSearch = (state.g_LSMode == 'ls2') and 'linkshell2' or 'linkshell'
        
        -- Queue /sea command
        AshitaCore:GetChatManager():QueueCommand(1, string.format('/sea %s %s', area, lsSearch))
        print(string.format('[att] Scanning %s (Waiting for results)...', area))
        
        -- Set Pending State (populate at 0.5s, 1.5s, then normal delay)
        state.pendingGather = {
            eventName = state.pendingEventName,
            fireTimes = build_populate_times(state.attendDelaySec),
            nextIndex = 1,
            lastSig   = nil,
            anyFound  = false,
            writeMode = writeMode  -- If set, will write file after final gather
        }
        
        -- Open window immediately so user sees results window pop up first
        state.isAttendanceWindowOpen = true
        return
    else
        -- Fallback OR Skipped Search: Immediate Gather
        local is_sa = get_sa_flags()
        attendance.gather_zone(state.pendingEventName, is_sa)
        
        if writeMode then
            state.selectedMode = writeMode
            local count, msg = attendance.write_file(addon.path, writeMode, state.pendingEventName)
            if count and msg then
                AshitaCore:GetChatManager():QueueCommand(1, ls_prefix() .. msg)
            end
        end
        state.isAttendanceWindowOpen = true
    end
end)

-- /attend or /attpref (Main Menu)
ashita.events.register('command', 'att_attend_cmd', function(e)
    local args = e.command:args()
    if #args == 0 then return end
    local cmd = args[1]:lower()
    if cmd ~= '/attend' and cmd ~= '/attpref' and cmd ~= '/attmenu' then return end
    e.blocked = true
    
    if cmd == '/attpref' then
        state.isAttendLauncherOpen = true
        state.requestedTab = 'Preferences'
        update_suggestions()
        return
    end

    -- Toggle/Open logic
    if #args > 1 and args[2]:lower() == 'close' then
        state.isAttendLauncherOpen = false
    else
        state.isAttendLauncherOpen = not state.isAttendLauncherOpen
    end
    
    if state.isAttendLauncherOpen then
        update_suggestions()
    end
end)

-- /attui [on|off] (Toggle floating zone popout UI; slash commands remain active)
ashita.events.register('command', 'att_ui_cmd', function(e)
    local args = e.command:args()
    if #args == 0 or args[1]:lower() ~= '/attui' then return end
    e.blocked = true

    local target
    if #args == 1 then
        target = not state.uiEnabled
    else
        local arg = args[2]:lower()
        if arg == 'on' or arg == 'enable' or arg == 'show' then
            target = true
        elseif arg == 'off' or arg == 'disable' or arg == 'hide' then
            target = false
        else
            print(chat.header('att') .. 'Usage: /attui [on|off]')
            return
        end
    end

    set_ui_enabled(target)
    if state.uiEnabled then
        if state.autoPopout then
            print(chat.header('att') .. 'Zone Popout UI: ON.')
        else
            print(chat.header('att') .. 'Zone Popout UI: ON (note: Auto-Open on Zone is disabled in Preferences).')
        end
    else
        print(chat.header('att') .. 'Zone Popout UI: OFF (/attend and /att commands still work).')
    end
end)

-- /attmode [full|hnm] (Toggle Full vs HNM-only display mode)
ashita.events.register('command', 'att_mode_cmd', function(e)
    local args = e.command:args()
    if #args == 0 or args[1]:lower() ~= '/attmode' then return end
    e.blocked = true

    local target
    if #args == 1 then
        target = (state.displayMode == 'hnm') and 'full' or 'hnm'
    else
        local arg = args[2]:lower()
        if arg == 'full' or arg == 'all' then
            target = 'full'
        elseif arg == 'hnm' or arg == 'hnms' then
            target = 'hnm'
        else
            print(chat.header('att') .. 'Usage: /attmode [full|hnm]')
            return
        end
    end

    set_display_mode(target)
    if state.displayMode == 'hnm' then
        print(chat.header('att') .. 'Display Mode: HNM (active HNMs & NMs only).')
    else
        print(chat.header('att') .. 'Display Mode: Full (all events).')
    end
end)

--------------------------------------------------------------------------------
-- PACKET (SA)
--------------------------------------------------------------------------------
ashita.events.register('packet_in', 'att_packet_in', function(e)
    if e.id ~= 0x017 then return end
    
    local mode = struct.unpack('b', e.data_modified, 0x04 + 1)
    local char = struct.unpack('c15', e.data_modified, 0x08 + 1):gsub('%z+$', '')
    char = helpers.clean_name(char)
    local raw  = struct.unpack('s',  e.data_modified, 0x17 + 1)
    local msg  = helpers.clean_str(raw):lower()

    if state.debugMode then
        print(string.format('[att-pkt] 0x017 Mode:0x%02X Name:"%s" Msg:"%s"', mode, char, msg))
        -- Hex Dump First 64 bytes
        local hex = ''
        for i = 0, math.min(63, e.size - 1) do
            local b = struct.unpack('b', e.data_modified, i)
            hex = hex .. string.format('%02X ', b % 256)
        end
        print('[att-pkt] Dump: ' .. hex)
    end

    -- Status query: !attstatus (ONLY detected on incoming tells, mode == 0x03)
    if mode == 0x03 and msg:match('^!attstatus') then
        local evName = (state.pendingEventName and state.pendingEventName ~= '') and state.pendingEventName or nil
        local statusCode, statusLabel = attendance.get_player_status(char)
        
        local reply = ''
        if statusCode == 'checked_in' then
            if evName then
                reply = string.format('[ATT] Status: Checked in for %s.', evName)
            else
                reply = '[ATT] Status: Checked in.'
            end
        elseif statusCode == 'pending_approval' then
            if evName then
                reply = string.format('[ATT] Status: Pending approval for %s.', evName)
            else
                reply = '[ATT] Status: Pending approval.'
            end
        else -- not_checked_in
            if evName then
                reply = string.format('[ATT] Status: Not checked in for %s. Type !here in linkshell to check in.', evName)
            else
                reply = '[ATT] Status: Not checked in. Type !here in linkshell to check in.'
            end
        end

        AshitaCore:GetChatManager():QueueCommand(1, string.format('/t %s %s', char, reply))
        print(string.format('[att] Status response sent to %s: %s', char, statusLabel))
        return
    end

    -- SA mode check-in commands (!here, !present, etc.)
    if not state.g_SAMode then return end

    for _, trig in ipairs(constants.CONFIRM_COMMANDS) do
        if msg:match('^!' .. trig) then
            attendance.handle_checkin(char)
            return
        end
    end
end)

--------------------------------------------------------------------------------
-- D3D PRESENT
--------------------------------------------------------------------------------
ashita.events.register('d3d_present', 'att_present_cb', function()
    -- Ensure Dear ImGui software cursor is disabled so native/hardware cursor is used
    local io = imgui.GetIO()
    if io and io.MouseDrawCursor then
        io.MouseDrawCursor = false
    end

    -- Pending Attend Launch (attempts at 0.5s, 1.5s, then normal delay)
    if state.pendingAttend then
        local pa = state.pendingAttend
        local nextFire = pa.fireTimes and pa.fireTimes[pa.nextIndex]
        if nextFire and os.clock() >= nextFire then
            local isFinal = (pa.nextIndex >= #pa.fireTimes)
            if pa.selfAttest then
                if not pa.saStarted then
                    local count = attendance.build_credit_roster(pa.eventName, not isFinal)
                    if count > 0 or isFinal then
                        if count > 0 and not isFinal then
                            print(string.format('[att] credit roster: %d eligible', count))
                        end
                        start_sa_mode(pa.eventName, true)
                        pa.saStarted = true
                        pa.anyFound = (count > 0)
                        state.attForceRefreshAt = os.clock() + 0.05
                    end
                else
                    attendance.merge_sa_zone(pa.eventName, true)
                end
            else
                local count, newSig = attendance.refresh_zone_snapshot(pa.eventName, false, pa.lastSig, not isFinal or pa.anyFound)
                pa.lastSig = newSig
                if count > 0 then pa.anyFound = true end
                if pa.nextIndex == 1 or isFinal then
                    state.attForceRefreshAt = os.clock() + 0.05
                end
            end

            pa.nextIndex = pa.nextIndex + 1
            if pa.nextIndex > #pa.fireTimes then
                state.pendingAttend = nil
            end
        end
    end

    -- Pending Sea Scan (attempts at 0.5s, 1.5s, then normal delay)
    if state.pendingSeaScan then
        local ps = state.pendingSeaScan
        local nextFire = ps.fireTimes and ps.fireTimes[ps.nextIndex]
        if nextFire and os.clock() >= nextFire then
            local isFinal = (ps.nextIndex >= #ps.fireTimes)
            local is_sa = get_sa_flags()
            local added = attendance.gather_zone(state.pendingEventName, is_sa, not isFinal or ps.anyAdded)
            if added > 0 then ps.anyAdded = true end

            ps.nextIndex = ps.nextIndex + 1
            if ps.nextIndex > #ps.fireTimes then
                state.pendingSeaScan = nil
            end
        end
    end

    -- Pending Gather (Normal /att flow: attempts at 0.5s, 1.5s, then normal delay)
    if state.pendingGather then
        local pg = state.pendingGather
        local nextFire = pg.fireTimes and pg.fireTimes[pg.nextIndex]
        if nextFire and os.clock() >= nextFire then
            local isFinal = (pg.nextIndex >= #pg.fireTimes)
            local ev = pg.eventName
            local is_sa = get_sa_flags()
            local count, newSig = attendance.refresh_zone_snapshot(ev, is_sa, pg.lastSig, not isFinal or pg.anyFound)
            pg.lastSig = newSig
            if count > 0 then pg.anyFound = true end

            state.isAttendanceWindowOpen = true

            if isFinal then
                -- Handle Write if requested (only after final gather)
                if pg.writeMode then
                    state.selectedMode = pg.writeMode
                    local writeCount, msg = attendance.write_file(addon.path, pg.writeMode, ev)
                    if writeCount and msg then
                        AshitaCore:GetChatManager():QueueCommand(1, ls_prefix() .. msg)
                    end
                end
                state.pendingGather = nil
            else
                pg.nextIndex = pg.nextIndex + 1
            end
        end
    end

    -- Auto Refresh Suggestions
    local zidNow = memory.get_current_zone_id()
    if zidNow ~= state.lastDetectedZid then
        update_suggestions()
        sync_popout_visibility()
    end
    
    if state.attForceRefreshAt and os.clock() >= state.attForceRefreshAt then
        update_suggestions()
        state.attForceRefreshAt = nil
    end

    -- SA Timers (Simplified logic for brevity)
    if state.g_SAMode and state.selfAttendanceStart then
        local elapsed = os.time() - state.selfAttendanceStart
        local remaining = state.saTimerDuration - elapsed
        if remaining < 0 then remaining = 0 end

        -- 2 minutes left announcement (120 seconds remaining)
        if remaining <= 120 and not state.saAnnounced2Min then
            local missing = {}
            for _, row in ipairs(attendance.data) do
                if helpers.is_pending(row.name) then
                    table.insert(missing, helpers.strip_prefix(row.name))
                end
            end
            local missingStr = #missing > 0 and table.concat(missing, ', ') or 'None'
            AshitaCore:GetChatManager():QueueCommand(1, ls_prefix() .. string.format(messages.SA_MISSING, missingStr))
            state.saAnnounced2Min = true
        end

        -- 1 minute left announcement (60 seconds remaining)
        if remaining <= 60 and not state.saAnnounced1Min then
            local missing = {}
            for _, row in ipairs(attendance.data) do
                if helpers.is_pending(row.name) then
                    table.insert(missing, helpers.strip_prefix(row.name))
                end
            end
            local missingStr = #missing > 0 and table.concat(missing, ', ') or 'None'
            AshitaCore:GetChatManager():QueueCommand(1, ls_prefix() .. string.format(messages.SA_MISSING, missingStr))
            state.saAnnounced1Min = true
        end

        -- Complete
        if elapsed >= state.saTimerDuration then
             local _, msg = attendance.write_file(addon.path, state.selectedMode, state.pendingEventName)
             if msg then AshitaCore:GetChatManager():QueueCommand(1, ls_prefix() .. msg) end
             state.isAttendanceWindowOpen = false
             state.g_SAMode = false
             state.selfAttendanceStart = nil
        end
    end

    -- CALLBACKS for UI
    local callbacks = {
        on_party_only = function()
            return trim_to_party()
        end,
        on_write = function(close)
            local _, msg = attendance.write_file(addon.path, state.selectedMode, state.pendingEventName)
            if msg then AshitaCore:GetChatManager():QueueCommand(1, ls_prefix() .. msg) end
            if close then
                state.isAttendanceWindowOpen = false
                state.g_SAMode = false
            end
        end,
        on_show_pending = function()
             local p = {}
             for _, r in ipairs(attendance.data) do
                 if helpers.is_pending(r.name) then table.insert(p, helpers.strip_prefix(r.name)) end
             end
             if #p > 0 then
                 AshitaCore:GetChatManager():QueueCommand(1, ls_prefix() .. string.format(messages.PENDING_LIST, table.concat(p, ', ')))
             end
        end,
        on_refresh_sa = function()
             -- Re-scan logic for SA...
             attendance.build_credit_roster(state.pendingEventName)
             -- Logic to merge... (omitted detailed merge logic for now, just rebuilds roster)
        end,
        on_refresh = function()
             trigger_refresh()
        end,
        on_launch_event = function(ev)
             queue_attend_launch(ev)
        end,
        on_update_zone = function() update_suggestions() end,
        on_scan_letter = function(letter)
             if state.isScanningLetter or state.isScanningAll then return end

             local area = get_search_area(state.pendingEventName)
             if area and area ~= '' then
                 state.pendingAttend = nil
                 state.pendingGather = nil
                 state.isScanningLetter = true
                 local lsSearch = (state.g_LSMode == 'ls2') and 'linkshell2' or 'linkshell'

                 -- Send 3 presses of the escape key before running the /sea search command
                 ashita.tasks.once(0, function()
                     for i = 1, 3 do
                         AshitaCore:GetChatManager():QueueCommand(-1, '/sendkey escape down')
                         coroutine.sleep(0.06)
                         AshitaCore:GetChatManager():QueueCommand(-1, '/sendkey escape up')
                         coroutine.sleep(0.06)
                     end

                     -- 1 second delay between escapes and the new search
                     coroutine.sleep(1.0)

                     AshitaCore:GetChatManager():QueueCommand(1, string.format('/sea %s %s %s', area, lsSearch, letter))
                     state.pendingSeaScan = {
                         fireTimes = build_populate_times(state.attendDelaySec),
                         nextIndex = 1,
                         anyAdded  = false,
                     }
                     state.isScanningLetter = false
                 end)
             end
        end,
        on_scan_all = function()
             if state.isScanningAll or state.isScanningLetter then return end

             local area = get_search_area(state.pendingEventName)
             if not area or area == '' then
                 print(string.format('[att] No search area found for "%s".', tostring(state.pendingEventName)))
                 return
             end

             state.pendingAttend = nil
             state.pendingGather = nil
             state.pendingSeaScan = nil
             state.isScanningAll = true
             state.abortScanAll = false
             local lsSearch = (state.g_LSMode == 'ls2') and 'linkshell2' or 'linkshell'
             local is_sa = get_sa_flags()

             local current = state.scanNextLetter
             if not current or current == '' then
                 local last = attendance.data[#attendance.data]
                 local cleanLast = last and helpers.strip_prefix(last.name)
                 local ch = (cleanLast and cleanLast ~= '') and cleanLast:match('^(%a)') or 'A'
                 current = ch:upper()
             end

             ashita.tasks.once(0, function()
                 while state.isScanningAll and not state.abortScanAll do
                     state.scanNextLetter = current
                     print(string.format('[att] Scan all: scanning letter %s (%s)...', current, area))

                     -- 1. Three escape keypresses to close any open search window
                     for i = 1, 3 do
                         if state.abortScanAll then break end
                         AshitaCore:GetChatManager():QueueCommand(-1, '/sendkey escape down')
                         coroutine.sleep(0.06)
                         AshitaCore:GetChatManager():QueueCommand(-1, '/sendkey escape up')
                         coroutine.sleep(0.06)
                     end
                     if state.abortScanAll then break end

                     -- 2. One second delay between escapes and new search
                     coroutine.sleep(1.0)
                     if state.abortScanAll then break end

                     -- 3. Run the search
                     AshitaCore:GetChatManager():QueueCommand(1, string.format('/sea %s %s %s', area, lsSearch, current))

                     -- 4 & 5. Populate at 0.5s, 1.5s, and normal delay
                     local waitSec = tonumber(state.attendDelaySec) or 2
                     if waitSec < 2 then waitSec = 2 end
                     local offsets = build_populate_offsets(waitSec)
                     local prevOffset = 0
                     local anyAdded = false
                     for idx, off in ipairs(offsets) do
                         local delta = off - prevOffset
                         if delta > 0 then
                             coroutine.sleep(delta)
                         end
                         if state.abortScanAll then break end
                         prevOffset = off
                         local isFinal = (idx >= #offsets)
                         local added = attendance.gather_zone(state.pendingEventName, is_sa, not isFinal or anyAdded)
                         if added > 0 then anyAdded = true end
                     end
                     if state.abortScanAll then break end

                     -- 6. Advance to next letter; stop once wrapped back to A
                     local nextLetter = helpers.get_next_letter(current)
                     state.scanNextLetter = nextLetter
                     if nextLetter == 'A' then
                         print('[att] Scan all complete (wrapped back to A).')
                         break
                     end
                     current = nextLetter
                 end

                 AshitaCore:GetChatManager():QueueCommand(-1, '/releasekeys')
                 state.isScanningAll = false
                 state.abortScanAll = false
             end)
        end,
        on_stop_scan = function()
             state.abortScanAll = true
             AshitaCore:GetChatManager():QueueCommand(-1, '/releasekeys')
             print('[att] Stopping scan all...')
        end,
        on_auto_popout_change = function(val)
             config.autoPopout = val
             save_config(config)
             state.autoPopout = val
             update_suggestions()
             sync_popout_visibility()
        end,
        on_ui_enabled_change = function(val)
             set_ui_enabled(val)
        end,
        on_display_mode_change = function(val)
             set_display_mode(val)
        end,
        on_self_attest_change = function()
             save_config(config)
        end,
        on_default_ls2_change = function(val)
             config.defaultLS2 = val
             save_config(config)
             state.defaultLS2 = val
             state.attendUseLS2 = val
             state.g_LSMode = val and 'ls2' or 'ls'
        end,
        on_ui_scale_change = function(val)
             config.uiScale = val
             save_config(config)
             state.uiScale = val
        end,
        on_popout_config_change = function()
             config.popoutHideTitle = state.popoutHideTitle
             config.popoutHideBg = state.popoutHideBg
             config.popoutLockPosition = state.popoutLockPosition
             config.popoutTheme = state.popoutTheme
             config.popoutRounding = state.popoutRounding
             config.popoutBtnHeight = state.popoutBtnHeight
             config.popoutWidth = state.popoutWidth
             save_config(config)
        end
    }

    if state.isAttendanceWindowOpen then
        state.isAttendanceWindowOpen = ui.draw_attendance_window(state.isAttendanceWindowOpen, attendance, state, callbacks)
        if not state.isAttendanceWindowOpen then state.g_SAMode = false end
    end
    
    if state.isAttendLauncherOpen then
        state.isAttendLauncherOpen = ui.draw_launcher(state.isAttendLauncherOpen, state, callbacks)
    end
    
    if state.isPopoutOpen and state.uiEnabled then
        state.isPopoutOpen = ui.draw_popout(state.isPopoutOpen, state, callbacks)
    end
end)

ashita.events.register('unload', 'att_unload_cb', function()
    state.abortScanAll = true
    state.isScanningAll = false
    state.isScanningLetter = false
    state.isRefreshing = false
    AshitaCore:GetChatManager():QueueCommand(-1, '/releasekeys')
    local io = imgui.GetIO()
    if io then
        io.MouseDrawCursor = false
    end
end)

