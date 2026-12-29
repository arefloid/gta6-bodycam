-- Finds the faces the camera can see and sends their places to the lens, which draws the frames: people within 30 metres, alive,
-- turned towards the camera, with nothing in between. Only reads the game.
local N = vh.native
local MOST, FAR = 6, 30
local HEAD = 21030                                  -- SKEL_HEAD
local function sub(a, b) return {x = a.x - b.x, y = a.y - b.y, z = a.z - b.z} end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function add(a, b, n) return {x = a.x + b.x * n, y = a.y + b.y * n, z = a.z + b.z * n} end
local function cross(a, b) return {x = a.y * b.z - a.z * b.y, y = a.z * b.x - a.x * b.z, z = a.x * b.y - a.y * b.x} end

local M = {}
local people, held, scan_at, turn, serial, silent = {}, {}, 0, 0, 0, true

-- Which way a head bone's axes lie is learned from people standing about: the axis that agrees with where they face, and the one up.
local sums, seen, front, above = {{0, 0}, {0, 0}, {0, 0}}, 0, {2, 1}, {1, 1}      -- until then as in the games before
local function learn(ped, axes)
  if seen >= 60 then return end
  local ahead = N("ENTITY::GET_ENTITY_FORWARD_VECTOR", ped)
  if not ahead or dot(ahead, ahead) < 0.5 then return end
  seen = seen + 1
  for i = 1, 3 do sums[i][1], sums[i][2] = sums[i][1] + dot(axes[i], ahead), sums[i][2] + axes[i].z end
  if seen < 60 then return end
  local function best(k, but)
    local b
    for i = 1, 3 do if i ~= but and (not b or math.abs(sums[i][k]) > math.abs(sums[b][k])) then b = i end end
    return {b, sums[b][k] < 0 and -1 or 1}
  end
  local a = best(2) local f = best(1, a[1])
  if math.abs(sums[a[1]][2]) > 30 and math.abs(sums[f[1]][1]) > 24 then front, above = f, a end
  vh.log(("faces: front is axis %d (%+d), up is axis %d (%+d)"):format(front[1], front[2], above[1], above[2]))
end

local function face(ped)                           -- the middle of the face and which way it looks
  local o = N("PED::GET_PED_BONE_COORDS", ped, HEAD, {x = 0, y = 0, z = 0})
  if not o or (o.x == 0 and o.y == 0 and o.z == 0) then return end
  local x, y = N("PED::GET_PED_BONE_COORDS", ped, HEAD, {x = 0.1, y = 0, z = 0}), N("PED::GET_PED_BONE_COORDS", ped, HEAD, {x = 0, y = 0.1, z = 0})
  local ax, ay = sub(x, o), sub(y, o)
  for _, v in ipairs({ax, ay}) do v.x, v.y, v.z = v.x * 10, v.y * 10, v.z * 10 end
  if math.abs(dot(ax, ax) - 1) > 0.15 or math.abs(dot(ay, ay) - 1) > 0.15 then return end
  local axes = {ax, ay, cross(ax, ay)}
  learn(ped, axes)
  local f, u = axes[front[1]], axes[above[1]]
  return add(add(o, u, 0.075 * above[2]), f, 0.085 * front[2]), {x = f.x * front[2], y = f.y * front[2], z = f.z * front[2]}
end

function M.off()
  if not silent then vh.emit("bodycam_faces", "0 0") silent = true end
  people, held, scan_at = {}, {}, 0
end

function M.update(me, car, look, eye, now, delay)
  if now >= scan_at then
    scan_at = now + 300
    people = {}
    for _, p in ipairs(vh.nearby("ped", eye, FAR) or {}) do
      if #people >= 14 then break end
      if p ~= me and N("PED::IS_PED_HUMAN", p) and not N("ENTITY::IS_ENTITY_DEAD", p) then people[#people + 1] = p end
    end
  end
  if #people == 0 and next(held) == nil then return M.off() end
  turn = turn + 1
  local cam = N("CAM::GET_FINAL_RENDERED_CAM_COORD")
  local right = {x = math.cos(look.z), y = math.sin(look.z), z = 0}
  local list, still = {}, {}
  for i, p in ipairs(people) do
    local at, front_of = face(p)
    if at and #list < MOST then
      local to = sub(cam, at) local far = math.sqrt(dot(to, to))
      local x, y = vh.world_to_screen(at)
      -- a face, not the back of a head; one already held may turn a little further
      if x and far > 0.4 and far < FAR + 2 and dot(front_of, to) / far > (held[p] and 0.10 or 0.25) then
        local h = held[p]
        if not h or (turn + i) % 4 == 0 then       -- is anything in between? not for everyone every frame
          local start = add(at, to, math.max(far - 0.6, 0) / far)
          local hit, why = vh.raycast(start, at, {ignore = car or me, options = 7})
          local clear = not why and (not hit or hit.entity == p or dot(sub(hit.pos, at), sub(hit.pos, at)) < 0.16)
          if clear then
            if not h then serial = serial % 9999 + 1 h = {id = serial} end
            h.seen = now
          end
        end
        if h and now - h.seen < 450 then
          local side = vh.world_to_screen(add(at, right, 0.14))
          h.half = side and math.abs(side - x) or h.half or 0.14 / far / 3.4
          still[p] = h
          list[#list + 1] = ("%d %.5f %.5f %.5f"):format(h.id, x, y, h.half)
        end
      end
    end
  end
  held = still
  if #list == 0 and silent then return end
  silent = #list == 0
  vh.emit("bodycam_faces", ("%d %d %s"):format(#list, delay, table.concat(list, " ")))
end

return M
