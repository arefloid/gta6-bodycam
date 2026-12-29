-- The weapon in the hands, as a body camera sees it. The hands lead: the muzzle goes into a turn first and swings past when the body
-- stops. The weight hangs back when the body starts, stops or steps aside. Every footfall is a knock of its own, shots push the
-- weapon up and back and pile up in a burst, and tired hands shake. A pistol is quick and nervous, a rifle slow and heavy.
-- Both collarbones move as one solid piece, so the two hands and the weapon stay together. The game's own animation plays on.
-- Everything is worked out as the player sees it (right, forward, up; metres and radians) and turned into the bones' own axes,
-- which are measured in the game and not assumed.
local N = vh.native
local sin, cos, abs, exp, pi = math.sin, math.cos, math.abs, math.exp, math.pi
local function clamp(v, lo, hi) return v < lo and lo or v > hi and hi or v end
local function sound(...)                         -- real numbers, all of them: one that is none spoils a whole skeleton
  for i = 1, select("#", ...) do local v = select(i, ...) if type(v) ~= "number" or v ~= v or abs(v) > 1e6 then return false end end
  return true
end
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function cross(a, b) return {a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1]} end

local function tag(name)                           -- the game's number for a bone's name
  local h = 0
  for i = 1, #name do
    h = ((h << 4) + name:byte(i)) & 0xFFFFFFFF
    local g = h & 0xF0000000
    if g ~= 0 then h = h ~ (g >> 24) end
    h = h & ~g
  end
  return h % 0xFE8F + 0x170
end
local CHEST, LEFT, RIGHT, HAND = tag("SKEL_SPINE3"), tag("SKEL_L_CLAVICLE"), tag("SKEL_R_CLAVICLE"), tag("SKEL_R_HAND")
local ORDER = {CHEST, LEFT, RIGHT, HAND}

-- Place, turn: X right, Y forward, Z up. A turn is about these axes: X muzzle up, Y roll to the right, Z muzzle to the left.
local function spring(freq, damp) return {x = 0, v = 0, w = 2 * pi * freq, d = damp} end
local lead = {spring(1.7, 0.42), spring(1.9, 0.46)}                              -- turning, tilting
local weight = {spring(1.5, 0.48), spring(1.4, 0.55), spring(1.9, 0.42)}         -- the body's starts and stops: right, forward, up
local foot = {spring(2.6, 0.55), spring(2.0, 0.55), spring(2.2, 0.5)}            -- footfalls: down, side, roll
local kick = {spring(4.4, 0.46), spring(4.0, 0.40), spring(3.6, 0.32), spring(3.1, 0.42)}   -- shots: back, muzzle, roll, side
local climb = {x = 0, z = 0}                                                     -- what a burst leaves, let down slowly
-- What a kind of weapon weighs in the hands: how fast it answers, how far it swings, how hard it kicks up and back, how it trembles.
local KINDS = {
  pistol = {quick = 1.35, swing = 0.85, up = 1.7, back = 0.75, shake = 1.35},
  rifle = {quick = 1.0, swing = 1.0, up = 0.85, back = 1.0, shake = 0.8},
  heavy = {quick = 0.8, swing = 1.2, up = 1.6, back = 1.7, shake = 0.9},          -- shotguns, launchers
}
local kind = KINDS.rifle
local function rest()                              -- the springs at rest, so that nothing of the last time is left in them
  for _, group in ipairs({lead, weight, foot, kick}) do for _, s in ipairs(group) do s.x, s.v = 0, 0 end end
  climb.x, climb.z = 0, 0
end
local function step(s, to, h)
  local w = s.w * kind.quick
  s.v = s.v + (w * w * (to - s.x) - 2 * s.d * w * s.v) * h
  s.x = s.x + s.v * h
end

local function hash(n) local v = sin(n * 127.1 + 311.7) * 43758.5453 return (v - math.floor(v)) * 2 - 1 end
local function noise(p, seed)                      -- never the same twice, unlike a sine
  local i = math.floor(p) local f = p - i f = f * f * (3 - 2 * f)
  local a, b = hash(i + seed * 57), hash(i + 1 + seed * 57)
  return a + (b - a) * f
end
local function hand(p, seed) return noise(p, seed) + 0.5 * noise(p * 2.3, seed + 20) + 0.22 * noise(p * 5.1, seed + 40) end

-- Nothing here is faster than 6 times a second: the game shows about 25 poses a second, and faster trembling turns into jerks.
local function tremble(p, seed) return noise(p * 2.4, seed) + 0.5 * noise(p * 5.3, seed + 20) end

local M = {on = 0}
local frames, at, turn_of, phase, t, pace, aim, was_air, shots, holder = {}, {}, 0, 0, 0, 0, 0, false, nil, nil
local tired, nerves, low, was, vel, side = 0, 0, 0, nil, nil, 1
local buf
local function weapon_kind(ped)                    -- reads only
  buf = buf or vh.buffer(16)
  if not N("WEAPON::GET_CURRENT_PED_WEAPON", ped, buf, 0, true) then return KINDS.rifle end
  local w = buf:u32(0)
  if N("WEAPON::IS_WEAPON_PISTOL", w) or N("WEAPON::IS_WEAPON_REVOLVER", w) then return KINDS.pistol end
  if N("WEAPON::IS_WEAPON_SHOTGUN", w) then return KINDS.heavy end
  return KINDS.rifle
end

local function basis(look)                         -- the camera's right, forward and up
  local p, y = look.x, look.z
  local f = {-sin(y) * cos(p), cos(y) * cos(p), sin(p)}
  local r = {cos(y), sin(y), 0}
  return r, f, cross(r, f)
end

-- One bone a frame: where it is and how its axes lie, as the camera sees it. The body turns with the camera, so it stays true.
local function measure(ped, bone, eye, r, f, u)
  local function to(x, y, z)
    local v = N("PED::GET_PED_BONE_COORDS", ped, bone, {x = x, y = y, z = z})
    return {v.x, v.y, v.z}
  end
  local function seen(v) return {dot(v, r), dot(v, f), dot(v, u)} end
  local o, x, y = to(0, 0, 0), to(0.1, 0, 0), to(0, 0.1, 0)
  if o[1] == 0 and o[2] == 0 and o[3] == 0 then return false end
  if not sound(o[1], o[2], o[3], x[1], x[2], x[3], y[1], y[2], y[3]) then return false end
  at[bone] = seen({o[1] - eye.x, o[2] - eye.y, o[3] - eye.z})
  if bone == HAND then return true end
  local ax, ay = seen({(x[1] - o[1]) * 10, (x[2] - o[2]) * 10, (x[3] - o[3]) * 10}), seen({(y[1] - o[1]) * 10, (y[2] - o[2]) * 10, (y[3] - o[3]) * 10})
  if abs(dot(ax, ax) - 1) > 0.1 or abs(dot(ay, ay) - 1) > 0.1 or abs(dot(ax, ay)) > 0.1 then return false end
  frames[bone] = {ax, ay, cross(ax, ay)}
  return true
end

function M.off()
  if holder and M.set then vh.bones(holder, {{bone = LEFT, clear = true}, {bone = RIGHT, clear = true}}) end
  rest()
  pace, aim, tired, nerves, low = 0, 0, 0, 0, 0
  M.set, M.on, holder, shots, frames, at, was, vel, M.kind_at = false, 0, nil, nil, {}, {}, nil, nil, nil
end

-- S as main.lua sends it to the lens, LOOK the camera's turn, EYE the ped's place, ARMED a weapon is in the hands.
function M.update(ped, s, look, eye, dt, fired, armed, size)
  if holder ~= ped then M.off() holder = ped end
  if dt <= 0 or not sound(look.x, look.z, eye.x, eye.y, eye.z, s.speed or 0, s.yaw_rate or 0, s.pitch_rate or 0) then return end
  dt = math.min(dt, 0.1)
  local want = armed and not s.down and size > 0 and 1 or 0
  if want == 0 and not M.set then shots = fired return end
  M.on = M.on + (want - M.on) * (1 - exp(-7 * dt))
  if want == 0 and M.on < 0.02 then return M.off() end

  local r, f, u = basis(look)
  turn_of = turn_of % #ORDER + 1
  local bone = ORDER[turn_of]
  if not measure(ped, bone, eye, r, f, u) then M.bad = (M.bad or 0) + 1 end
  if M.bad == 40 then vh.log("weapon: the arm bones can't be read here, so the weapon keeps the game's own movement") M.bad = 41 end
  if not (frames[CHEST] and frames[LEFT] and frames[RIGHT] and at[HAND]) then shots = fired return end

  t = t + dt
  if not M.kind_at or t - M.kind_at > 1 then M.kind_at = t kind = weapon_kind(ped) end
  local function ease(v, to, rate) return v + (to - v) * (1 - exp(-rate * dt)) end
  aim = ease(aim, s.aim and 1 or 0, 6)
  local speed = s.air and 0 or clamp(s.speed or 0, 0, 7)
  pace = ease(pace, speed, 6)
  local walk, run = clamp(pace / 1.4, 0, 1), clamp((pace - 2.2) / 3.5, 0, 1)
  tired = ease(tired, run > 0.4 and 1 or 0, run > 0.4 and 0.10 or 0.07)
  nerves = ease(nerves, 0, 1.6)
  low = ease(low, s.aim and 0 or run, s.aim and 9 or 4)                          -- running: the muzzle hangs down across the body

  -- How the body itself moves, from its place: what is in the hands wants to stay behind.
  local push = {0, 0, 0}
  if was then
    local v = {(eye.x - was[1]) / dt, (eye.y - was[2]) / dt, (eye.z - was[3]) / dt}
    if v[1] * v[1] + v[2] * v[2] + v[3] * v[3] < 400 then                        -- more is a jump to another place
      vel = vel or {0, 0, 0}
      local g = {}
      for i = 1, 3 do g[i] = (v[i] - vel[i]) * 6 vel[i] = ease(vel[i], v[i], 6) end
      push = {clamp(dot(g, r), -14, 14), clamp(dot(g, f), -14, 14), clamp(dot(g, u), -14, 14)}
    end
  end
  was = {eye.x, eye.y, eye.z}

  -- Footfalls: a knock down, one to the side of that foot, no two alike.
  local before = math.floor(phase * 2)
  phase = (phase + dt * (0.92 + 0.52 * clamp((pace - 1.4) / 4.6, 0, 1)) * (pace > 0.3 and 1 or 0)) % 1000
  if math.floor(phase * 2) ~= before and walk > 0.1 then
    side = -side
    local n = walk * (0.38 + 0.62 * run) * (0.75 + 0.5 * math.random()) * (1 - 0.72 * aim)
    foot[1].v = foot[1].v - 0.50 * n
    foot[2].v = foot[2].v + side * 0.27 * n * (0.7 + 0.6 * math.random())
    foot[3].v = foot[3].v + side * 0.85 * n * (0.7 + 0.6 * math.random())
  end
  if shots and fired > shots then
    local n = math.min(fired - shots, 3)
    kick[1].v = kick[1].v - 1.35 * n * kind.back * (0.85 + 0.3 * math.random())
    kick[2].v = kick[2].v + (2.9 + 1.2 * math.random()) * n * kind.up
    kick[3].v = kick[3].v + (math.random() - 0.5) * 3.4 * n * kind.up
    kick[4].v = kick[4].v + (math.random() - 0.38) * 1.9 * n * kind.up
    climb.x = math.min(climb.x + 0.011 * n * kind.up, 0.06)
    climb.z = clamp(climb.z + (math.random() - 0.45) * 0.012 * n, -0.03, 0.03)
    nerves = math.min(nerves + 0.35 * n, 1.5)
  end
  shots = fired
  climb.x, climb.z = ease(climb.x, 0, 2.6), ease(climb.z, 0, 2.6)
  if was_air and not s.air then foot[1].v = foot[1].v - 0.75 foot[3].v = foot[3].v + (math.random() - 0.5) * 1.4 nerves = nerves + 0.3 end
  was_air = s.air
  local yaw, pitch = clamp(s.yaw_rate or 0, -5, 5), clamp(s.pitch_rate or 0, -4, 4)
  local left = dt
  while left > 1e-6 do
    local h = math.min(left, 1 / 240)
    step(lead[1], yaw, h) step(lead[2], pitch, h)
    for i = 1, 3 do step(weight[i], -push[i] * 0.0038, h) end
    step(foot[1], s.air and 0.02 or 0, h) step(foot[2], 0, h) step(foot[3], 0, h)
    for i = 1, 4 do step(kick[i], 0, h) end
    left = left - h
  end

  -- Down the sights the weapon has to point where the shot goes: little sway, all of the kick.
  local k, free, g = size * M.on, 1 - 0.85 * aim, kind.swing
  local shake = kind.shake * (1 + 1.6 * tired + 1.3 * nerves) * (1 - 0.6 * aim)
  local breath = sin(t * (1.35 + 1.9 * tired)) * (0.0022 + 0.0065 * tired) * (1 - 0.7 * aim)
  local ly, lp = lead[1].x, lead[2].x
  local move = {
    (-ly * 0.0085 * g + weight[1].x * g + foot[2].x + 0.0030 * hand(t * 0.55, 1)) * free + 0.0009 * shake * tremble(t, 2),
    (weight[2].x * g - 0.030 * low + 0.0020 * noise(t * 0.4, 3)) * free + clamp(kick[1].x, -0.07, 0.025),
    (lp * 0.0065 * g + weight[3].x * g + foot[1].x - 0.045 * low + 0.0030 * hand(t * 0.5, 4)) * free + breath + 0.0009 * shake * tremble(t, 5),
  }
  local turn = {
    (lp * 0.026 * g + weight[2].x * 0.9 + foot[1].x * 1.5 - 0.20 * low + 0.007 * hand(t * 0.45, 6)) * free
      + kick[2].x + climb.x - breath * 0.7 + 0.0028 * shake * tremble(t, 7),
    (-ly * 0.024 * g + weight[1].x * 1.3 + foot[3].x + 0.12 * low - 0.035 + 0.008 * hand(t * 0.4, 8)) * free + kick[3].x,
    (ly * 0.034 * g - weight[1].x * 0.7 + foot[2].x * 1.1 + 0.16 * low + 0.007 * hand(t * 0.5, 9)) * free
      + kick[4].x * 0.6 + climb.z + 0.0028 * shake * tremble(t, 10),
  }
  for i = 1, 3 do move[i], turn[i] = clamp(move[i] * k, -0.11, 0.11), clamp(turn[i] * k, -0.32, 0.32) end

  -- The same turn round the hand and the same move for both arms, each written in the axes its bone uses.
  local chest, list = frames[CHEST], {}
  for i, b in ipairs({LEFT, RIGHT}) do
    local arm = {at[b][1] - at[HAND][1], at[b][2] - at[HAND][2], at[b][3] - at[HAND][3]}
    local swing, own = cross(turn, arm), frames[b]
    local d = {move[1] + swing[1], move[2] + swing[2], move[3] + swing[3]}
    list[i] = {
      bone = b,
      pos = {clamp(dot(d, chest[1]), -0.2, 0.2), clamp(dot(d, chest[2]), -0.2, 0.2), clamp(dot(d, chest[3]), -0.2, 0.2)},
      rot = {math.deg(dot(turn, own[1])), math.deg(dot(turn, own[2])), math.deg(dot(turn, own[3]))},
    }
  end
  for _, b in ipairs(list) do
    if not sound(b.pos[1], b.pos[2], b.pos[3], b.rot[1], b.rot[2], b.rot[3]) then
      M.spoilt = (M.spoilt or 0) + 1
      if M.spoilt <= 5 then vh.log("weapon: a movement came out as no number; the arms go back to the game's own") end
      M.set = true
      return M.off()
    end
  end
  local done, refused = vh.bones(ped, list)
  M.set = true
  M.move, M.turn = move, turn
  if not M.said then
    M.said = true
    vh.log(done == 2 and "weapon: both arms follow" or "weapon: the arms can't be moved here: " .. (type(refused) == "string" and refused or tostring(done) .. " of 2"))
  end
end

M.tag = tag
return M
