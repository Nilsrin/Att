-- constants.lua
local constants = {}

constants.DEFAULT_SA_DURATION = 300
constants.CONFIRM_COMMANDS    = { 'here', 'present', 'herebrother', 'addme' }

-- Active HNMs & NMs shown when displayMode == 'hnm' (/attmode hnm)
constants.HNM_MODE_EVENTS = {
    -- Core HNMs
    ['Nidhogg']          = true,
    ['King Behemoth']    = true,
    ['Aspidochelone']    = true,
    ['Jormungand']       = true,
    ['Tiamat']           = true,
    ['Vrtra']            = true,
    ['Khimaira']         = true,
    ['Hydra']            = true,
    ['Cerberus']         = true,
    -- Active NMs
    ['Shikigami Weapon'] = true,
    ['King Arthro']      = true,
    ['King Vinegarroon'] = true,
    ['Bloodsucker']      = true,
    ['Simurgh']          = true,
    ['Serket']           = true,
}

function constants.is_event_visible(eventName, displayMode)
    if displayMode ~= 'hnm' then
        return true
    end
    return constants.HNM_MODE_EVENTS[eventName] == true
end

return constants
