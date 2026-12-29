-- Bodycam 2.1: reads what the player does and sends it to BodycamLens.asi, which moves and bends the picture.
-- The view itself is the game's own first person, so turning and aiming are as exact as without the mod.
-- F12 on / off (F7 is VODKA's own first person). Settings: F4 > Lua mods > Bodycam. For ViceHook 0.32.0 or newer, story mode.
local N = vh.native
local weapon = require("weapon")
local faces = require("faces")
local function clamp(v, lo, hi) return v < lo and lo or v > hi and hi or v end
local function wrap(a) return (a + math.pi) % (2 * math.pi) - math.pi end

-- vh.settings forgets a saved false when the default is true, so these three are a choice of two words
local ON_OFF = {"On", "Off"}
local cfg = vh.settings({
  {key = "on", label = "Bodycam on", default = true},
  {key = "first_person", label = "First person on foot", default = "On", options = ON_OFF},
  {key = "vehicles", label = "Also in vehicles", default = "On", options = ON_OFF},
  {key = "shake2", label = "Body movement", default = 1.0, min = 0, max = 2, step = 0.1},
  {key = "weapon", label = "Movement of the weapon", default = 1.0, min = 0, max = 2, step = 0.1},
  {key = "fisheye", label = "Fisheye", default = 1.0, min = 0, max = 1.3, step = 0.1},
  {key = "fisheye_car", label = "Fisheye in vehicles", default = 0.4, min = 0, max = 1.3, step = 0.1},
  {key = "faces", label = "Frames on faces", default = "On", options = ON_OFF},
  {key = "faces_delay", label = "Frames on faces: delay, ms", default = 70, min = 0, max = 200, step = 10},
  {key = "wide", label = "Wide view", default = 1.0, min = 0, max = 2, step = 0.1},
  {key = "clean", label = "Hide the crosshair", default = false},
  {key = "car", label = "Movement in vehicles", default = 1.0, min = 0, max = 2, step = 0.1},
  {key = "mask", label = "Dark corners", default = 1.0, min = 0, max = 1, step = 0.1},
  {key = "fringe", label = "Colour fringe", default = 1.0, min = 0, max = 2, step = 0.1},
  {key = "soft", label = "Soft edges", default = 1.0, min = 0, max = 2, step = 0.1},
  {key = "glow", label = "Glow of bright parts", default = 1.0, min = 0, max = 2, step = 0.1},
  {key = "cold", label = "Cold, faded colour", default = 1.0, min = 0, max = 1, step = 0.1},
  {key = "noise", label = "Sensor noise", default = 0.6, min = 0, max = 2, step = 0.1},
  {key = "exposure", label = "Auto exposure", default = 0.8, min = 0, max = 1, step = 0.1},
})

local asked, ask_at, told = false, 0, false
local function first_person(on)
  if on and vh.ticks() >= ask_at then
    ask_at = vh.ticks() + 500                      -- refused until ViceHook has found the camera: ask again
    if not asked or vh.camera_view_mode() == 0 then
      local ok, why = vh.camera_view_mode_set(2)
      asked = ok == true
      if not ok and why and not told then told = true vh.log("first person: " .. tostring(why)) end
    end
  elseif not on and asked then
    vh.camera_view_mode_set(-1)
    asked, ask_at = false, 0
  end
end

local shots, hits, force = 0, 0, 0
local last, yaw, pitch, car_yaw, health, shot_at, crash_at
local told_view, past, seen, tick = 0, {}, {}, 0          -- PAST: the car's last speeds
local held, look_again = false, 0
local noted, notes, note_at = nil, 0, 0

-- What the game says about the player on foot, written to the log when it changes: for the time the body or the weapon is not seen.
local function note(ped, eye, now)
  if now < note_at or notes >= 120 then return end
  note_at = now + 1000
  local gun = N("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", ped, 0)
  local c = N("CAM::GET_FINAL_RENDERED_CAM_COORD")
  local far = math.sqrt((c.x - eye.x) ^ 2 + (c.y - eye.y) ^ 2 + (c.z - eye.z) ^ 2)
  local line = ("on foot: view %s, body %s (%s of 255), weapon %s, camera %s, arms %s"):format(tostring(vh.camera_view_mode()),
    N("ENTITY::IS_ENTITY_VISIBLE", ped) and "shown" or "HIDDEN", tostring(N("ENTITY::GET_ENTITY_ALPHA", ped)),
    not gun and "none" or N("ENTITY::IS_ENTITY_VISIBLE", gun) and "shown" or "HIDDEN",
    far ~= far and "NOWHERE" or far < 1.3 and "in the head" or "away", weapon.set and "moved by the mod" or "the game's own")
  if line ~= noted then noted, notes = line, notes + 1 vh.log(line) end
end

local function send(on, s)
  vh.emit("bodycam_state", ("%d %.3f %.3f %.3f %.2f %.2f %d %d %d %d %d %d %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %d %.2f %.2f %.2f"):format(
    on and 1 or 0, s.speed or 0, s.yaw_rate or 0, s.pitch_rate or 0, s.along or 0, s.across or 0, s.aim and 1 or 0,
    s.car and 1 or 0, s.down and 1 or 0, s.air and 1 or 0, shots, hits, force, cfg.shake2, cfg.fisheye, cfg.mask,
    cfg.fringe, cfg.soft, cfg.glow, cfg.cold, cfg.noise, cfg.exposure, cfg.wide, cfg.clean and seen.armed and not s.car and 1 or 0, cfg.car, s.bump or 0, cfg.fisheye_car))
end

local function stop()
  if last then send(false, {}) end
  weapon.off()
  faces.off()
  last, yaw, car_yaw, health, past, seen = nil, nil, nil, nil, {}, {}
end

local function blocked()                           -- the game shows something that isn't the player's own view
  local now = vh.ticks()
  if now >= look_again then
    look_again = now + 200
    local s = vh.game_state()
    held = s and (s.loading or s.faded_out or s.map or s.pause_menu or s.switching or s.cutscene or s.shop_menu or s.phone
      or s.not_ready) or false
  end
  return held
end

vh.on_unload(function() stop() first_person(false) end)
vh.hotkey("F12", function()
  cfg.on = not cfg.on
  vh.log(cfg.on and "F12: on" or "F12: off")
  local saved = vh.store.get("settings", {})       -- as the settings page keeps it
  saved.on = cfg.on
  vh.store.set("settings", saved)
end)

vh.on_frame(function()
  local ped = N("PLAYER::PLAYER_PED_ID")
  if not cfg.on or not ped then stop() return first_person(false) end
  if blocked() then return stop() end
  tick = tick + 1
  local slow = tick % 3                              -- what can wait is asked in turns, one part a frame
  if slow == 0 or seen.car == nil then seen.car = N("PED::GET_VEHICLE_PED_IS_USING", ped, false) or false end
  local car = seen.car or nil
  if not car then first_person(cfg.first_person == "On") end
  if car and cfg.vehicles ~= "On" then return stop() end

  local now = vh.ticks()
  local dt = last and (now - last) / 1000 or 0
  last = now
  local s = {car = car, speed = N("ENTITY::GET_ENTITY_SPEED", car or ped)}
  local look = N("CAM::GET_GAMEPLAY_CAM_ROT", 2)
  if yaw and dt > 0 then
    local turn, tilt = wrap(look.z - yaw), look.x - pitch
    if math.abs(turn) < 1.2 and math.abs(tilt) < 1 then   -- more is a cut to another view
      s.yaw_rate, s.pitch_rate = clamp(turn / dt, -12, 12), clamp(tilt / dt, -12, 12)
    end
  end
  local eye = N("ENTITY::GET_ENTITY_COORDS", ped, true)
  local sum = look.x + look.z + eye.x + eye.y + eye.z + s.speed
  if sum ~= sum or math.abs(sum) > 1e6 then        -- the game had no true answer in this frame: leave it out
    seen.spoilt = (seen.spoilt or 0) + 1
    if seen.spoilt == 1 then vh.log("the game gave no true number for the camera or the player; that frame is left out") end
    yaw = nil
    return
  end
  yaw, pitch = look.z, look.x

  if slow == 1 then
    local hp = N("ENTITY::GET_ENTITY_HEALTH", ped)
    if health and hp < health then hits, force = hits + 1, clamp((health - hp) / 60, 0.1, 1) end
    health = hp
  end
  if N("PED::IS_PED_SHOOTING", ped) and now - (shot_at or -1000) > 55 then shot_at, shots = now, shots + 1 end

  if car then
    local heading = N("ENTITY::GET_ENTITY_HEADING", car)
    past[#past + 1] = {at = now, speed = s.speed, z = N("ENTITY::GET_ENTITY_COORDS", car, true).z, turn = car_yaw and wrap(heading - car_yaw) or 0}
    while #past > 2 and now - past[1].at > 260 do table.remove(past, 1) end
    local n = #past                                  -- the road under the wheels: how much the climb changes in two frames
    if n > 2 then past[n].up = (past[n].z - past[n - 2].z) / ((now - past[n - 2].at) / 1000) end
    if n > 2 and past[n - 2].up then
      local jolt = (past[n].up - past[n - 2].up) / ((now - past[n - 2].at) / 1000)
      s.bump = math.abs(jolt) > 1.5 and clamp(jolt - (jolt > 0 and 1.5 or -1.5), -30, 30) or 0
    end
    local first = past[1]
    local span = (now - first.at) / 1000             -- over a quarter of a second: one uneven frame can't jerk the view
    if span > 0.1 then
      local turned = 0
      for i = 2, #past do turned = turned + past[i].turn end
      s.along = clamp((s.speed - first.speed) / span, -60, 60)
      s.across = clamp(turned / span, -3, 3) * s.speed
      if first.speed - s.speed > 8 and s.along < -32 and now - (crash_at or -2000) > 1500 then   -- a crash, not the brakes
        crash_at, hits, force = now, hits + 1, 0.45
      end
    end
    car_yaw, noted = heading, nil                    -- after a ride the state is noted anew
    -- Looking back moves the view up or down on some bikes. While the head is turned, say where the game's own camera is.
    local side = math.deg(wrap(look.z - heading))
    if math.abs(side) > 40 and told_view < 60 and now - (seen.view or -1000) > 300 then
      seen.view, told_view = now, told_view + 1
      local c, me, r = N("CAM::GET_FINAL_RENDERED_CAM_COORD"), N("ENTITY::GET_ENTITY_COORDS", ped, true), N("CAM::GET_FINAL_RENDERED_CAM_ROT", 2)
      vh.log(("head turned %.0f: camera %.2f m up, %.2f m away, tilt %.0f, asked %.0f, roll %.0f"):format(side, c.z - me.z,
        math.sqrt((c.x - me.x) ^ 2 + (c.y - me.y) ^ 2), math.deg(r.x), math.deg(look.x), math.deg(r.y)))
    end
  else
    car_yaw = nil
    if #past > 0 then past = {} end
    if slow == 1 then seen.down = N("PED::IS_PED_RAGDOLL", ped) end
    if slow == 2 then seen.air = N("PED::IS_PED_JUMPING", ped) or N("PED::IS_PED_FALLING", ped) end
    s.down, s.air = seen.down, seen.air
  end
  if slow == 0 and not car then -- never GET_WEAPON_OBJECT_FROM_PED here: it takes the weapon out of the hand and drops it
    seen.armed = N("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", ped, 0) and true or false
  end
  if slow == 2 then seen.aim = N("PLAYER::IS_PLAYER_FREE_AIMING", N("PLAYER::GET_PLAYER_INDEX")) end
  s.aim = seen.aim
  send(true, s)
  if cfg.faces == "On" then faces.update(ped, car, look, eye, now, math.floor(cfg.faces_delay)) else faces.off() end
  if car then
    weapon.off()
  else
    weapon.update(ped, s, look, eye, dt, shots, seen.armed, cfg.weapon)
    note(ped, eye, now)
  end
  if tick % 1500 == 0 then vh.log(("%.1f ms a frame on average, %.1f at most"):format(vh.perf())) end
end)
