-- PhoenixRM: A CAR FROM THE LOBBY, out of the game's own vehicle selector. While the
-- Garage List is enforced the selector shows only what the server lets drive: the
-- list's models under Model, else its saved configurations. lobby.lua opens it and
-- comes back after it.
--
-- NOT EVERY CAR ON THE LIST IS IN A SELECTOR. One built in a session, or from a file
-- this player lacks, is no saved configuration here: the lobby's own list has it, with
-- Take. Nothing here is a check: the server judges the car that comes, as any other.

local D = {}

D.ROUTE = 'menu.vehiclesnew'

local host
local allow = nil    -- what may show, from ruleOf; nil is everything
local undo = nil     -- puts the selector's own filter back

local function key(v)
  return type(v) == 'string' and v ~= '' and v:lower() or nil
end

-- nil when any car may drive. An empty list enforces nothing, as on the server.
local function ruleOf(g)
  if type(g) ~= 'table' or g.garageEnforce ~= true then return nil end
  local list = type(g.garage) == 'table' and g.garage or {}
  if #list == 0 then return nil end
  local rule = { byModel = g.garageMode == 'model', set = {}, list = {} }
  for _, e in ipairs(list) do
    local model = type(e) == 'table' and key(e.model)
    local config = model and key(e.config)
    if model and (rule.byModel or config) then
      rule.set[rule.byModel and model or model .. '/' .. config] = true
      rule.list[#rule.list + 1] = e
    end
  end
  return rule
end

local function allows(rule, model, config)
  model, config = key(model), key(config)
  if not model then return false end
  if rule.byModel then return rule.set[model] == true end
  return config ~= nil and rule.set[model .. '/' .. config] == true
end

-- One of them is on this PC. Asked on the press only: the game may read every car for it.
local function anyHere(rule)
  for _, e in ipairs(rule.list) do
    local ok, m = pcall(core_vehicles.getModel, e.model)
    if ok and type(m) == 'table' and type(m.configs) == 'table' then
      if rule.byModel then return true end
      for name in pairs(m.configs) do
        if key(name) == key(e.config) then return true end
      end
    end
  end
  return false
end

-- A saved car with no info file is hidden unless the player shows those. An approved one
-- is not, except from a search.
local function bare(sel, item)
  local ok, c = pcall(core_vehicles.getConfig, item.model, item.config)
  if not ok or type(c) ~= 'table' or c.infoFilename then return false end
  local okS, text = pcall(sel.getSearchText)
  return not okS or text == nil or text == ''
end

local function filter(sel)
  local own = sel.passesFilters
  local function ours(item, ...)
    -- The game may have kept this one: with no rule it is only the game's own.
    if not allow or type(item) ~= 'table' then return own(item, ...) end
    return allows(allow, item.model, item.config) and (own(item, ...) or bare(sel, item)) or false
  end
  sel.passesFilters = ours
  undo = function () if sel.passesFilters == ours then sel.passesFilters = own end end
end

function D.close()
  if undo then undo() end
  undo, allow = nil, nil
end

-- What the page offers: 'any', 'list' (only what the list allows), or nil.
function D.offer(g)
  local rule = ruleOf(g)
  if not rule then return 'any' end
  return #rule.list > 0 and 'list' or nil
end

local function take(sel, model, config, extra)
  if allow and not allows(allow, model, config) then
    return host.say('That car is not on the Garage List.')
  end
  local opts = { config = config }
  -- The paint goes in the options, by the names the selector sends.
  local ok, m = pcall(core_vehicles.getModel, model)
  local paints = ok and type(m) == 'table' and type(m.model) == 'table' and m.model.paints
  if type(paints) == 'table' and type(extra) == 'table' then
    for _, slot in ipairs({ 'paint', 'paint2', 'paint3' }) do
      if extra[slot] ~= nil then opts[slot] = paints[extra[slot]] end
    end
  end
  if type(sanitizeVehicleSpawnOptions) == 'function' then opts = sanitizeVehicleSpawnOptions(model, opts) end
  local swapped, err = pcall(host.swapCar, model, opts)
  if not swapped then
    log('E', 'raceManager', 'Could not take ' .. tostring(model) .. ' from the selector: ' .. tostring(err))
    return host.say('The game refused that car.')
  end
  if sel.trackRecentVehicle then pcall(sel.trackRecentVehicle, model, config) end
end

-- Opens it. `done` once a car was picked. Backing out is not told here: nothing in the
-- game's page calls the exit callback any more, only its closed hook (lobby.lua).
-- Returns false and why not.
function D.choose(g, done)
  local sel = extensions and extensions.ui_vehicleSelector_general
  if type(sel) ~= 'table' or not sel.openVehicleSelectorForChallenge or not sel.passesFilters
     or not (core_vehicles and core_vehicles.replaceVehicle and core_vehicles.getModel) then
    return false, 'This game has no vehicle selector the lobby can open.'
  end
  D.close()
  local rule = ruleOf(g)
  if rule and not anyHere(rule) then
    return false, 'None of the approved cars is in the selector on this PC. Take one from the list.'
  end
  allow = rule
  if rule then filter(sel) end
  -- unrestricted: with a list, the player's own old filters could hide all of it.
  local ok, err = pcall(sel.openVehicleSelectorForChallenge, function (model, config, extra)
    if not model then return end
    take(sel, model, config, extra)
    done()
  end, D.ROUTE, { unrestricted = rule ~= nil })
  if ok then return true end
  D.close()
  log('E', 'raceManager', 'The vehicle selector did not open: ' .. tostring(err))
  return false, 'The game did not open its vehicle selector.'
end

function D.init(h) host = h end

return D
