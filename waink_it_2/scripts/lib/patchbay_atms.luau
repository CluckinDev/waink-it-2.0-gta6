-- PATCHBAY cash machines: finds them, and makes them spit out their cash. Original code, no game files.
--
-- They are found by sight, as cameras, alarm panels and safes are (lib/patchbay_cams.luau). Once the lock in front of it is open, a machine throws out bundles
-- that lie on the ground until you walk over them. Each goes into your wallet, as real cash and not into BuckMe. The bundles are things of the game, and fall as such.

local Atms = { version = 1, all = {}, loot = {}, jobs = {}, late = {} }

-- level: how hard the lock is and how much is in it. All there are in the catalogue of the game's things in ViceMenu.
Atms.MODELS = {}
for _, name in ipairs({ "03a", "05a", "05b", "bankofliberty_01a", "bluecourt_01a", "conv_01a", "fircroft_01a", "fleeca_01a", "fleeca_02a", "generic_01a", "generic_02a", "heath_01a",
	"hobbsmilford_01a", "leonida_01a", "lombank_01a", "mazebank_01a", "shorefront_01a" }) do table.insert(Atms.MODELS, { name = "prop_am_atm_" .. name, level = 1 }) end
for _, name in ipairs({ "drivethru_03a", "int_06a", "int_bankofliberty_01a", "int_fleeca_01a", "int_lombank_01a", "int_mazebank_01a", "int_shorefront_01a", "int_snb_01a" }) do
	table.insert(Atms.MODELS, { name = "prop_am_atm_" .. name, level = 2 })
end
-- Drinks and snacks (2.1.0): the game sells them itself. Hacked, the next thing you buy there costs you nothing.
for _, name in ipairs({ "soda_01a", "soda_02a", "water_01a", "coffee_01a", "snacks_01a", "cigarettes_01a" }) do
	table.insert(Atms.MODELS, { name = "prop_am_vending_" .. name, level = 1, snack = true })
end
table.insert(Atms.MODELS, { name = "prop_am_gym_vending_machine_01a", level = 1, snack = true })
-- Fuse boxes and the like (2.2.0), see "cut power".
for _, name in ipairs({
	"dock_electricbox_01a", "dock_electricbox_02a", "dock_electricbox_03a", "dock_electricbox_04a", "dock_electricbox_04b", "electricbox_01a", "electricbox_01b", "electricbox_02a", "electricbox_02b",
	"electricbox_03a", "electricbox_03b", "electricbox_03c", "electricbox_03d", "electricbox_04a", "electricbox_04b", "electricbox_05a", "electricbox_05b", "electricbox_06a",
	"electricbox_06b", "electricbox_07a", "electricbox_08a", "electricbox_09a", "electricbox_10a", "electricbox_11a", "electricbox_12a", "electricbox_13a", "electricbox_14a",
	"electricbox_17a", "electricbox_18a", "electricbox_19a", "electricbox_20a", "electricbox_20b", "electricbox_21a", "electricbox_22a", "electricbox_22b", "electricbox_22c",
	"electricbox_23a", "electricbox_24a", "electricbox_24b", "electricbox_24c", "electricbox_24d", "electricbox_24e", "electricbox_24f", "electricbox_24g", "electricbox_24h",
	"electricbox_24i", "electricbox_25a", "electricbox_25b", "electricbox_25c", "electricbox_26a", "electricbox_27a", "electricbox_28a", "electricbox_29a", "electricbox_29b",
	"electricbox_30a", "electricbox_31a", "electricbox_32a", "electricbox_33a", "electricbox_34a", "electricbox_34b", "electricbox_35a", "electricbox_36a", "electricbox_37a",
	"electricbox_38a", "electricbox_39a", "electricbox_40a", "electricbox_41a", "electricbox_42a", "electricbox_44a", "electricbox_45a", "electricbox_47a", "electricbox_48a",
	"electricbox_49a", "electricbox_50a", "electricbox_51a", "electricbox_55a", "electricbox_56a", "electricbox_56b", "fuse_box_01a", "fuse_box_02a", "ld_electricbox_01a",
	"ld_electricbox_02a", "ld_electricbox_small_01a", "safetyswitch_01a", "safetyswitch_02a", "safetyswitch_03a", "switch_industrial_01a",
}) do table.insert(Atms.MODELS, { name = "prop_am_" .. name, level = 1, power = true }) end
local BUNDLES = { "prop_am_cs_cash_stack_01a", "prop_am_cs_cash_folded_01a", "prop_am_cs_cash_grab_01a", "prop_am_com_cash_bundle_01e" } -- the first that the game has and that fits
local WALLET = 0x96F2DE61 -- from VISE's notes
local REACH, REFILL, SHUT, LIES = 15, 3600, 300, 90 -- metres; seconds until it is full again, until it can be tried again, and until a bundle is gone
local PI = math.pi
local kit, tag, frame = nil, nil, nil

-- given: what lib/patchbay_cams.luau was given, with lock, drop (takes a thing out of the world), pay (into BuckMe) and crowd (people nearby go to something).
Atms.start = function(given, tagger, framer) kit, tag, frame = given, tagger, framer end

local seen = 0

-- hz: how high up it was hit; dx, dy: the way the ray went, so that its front is on the other side.
Atms.note = function(ent, model, hz, dx, dy)
	local x, y, z = kit.coords(ent)
	if x == nil then return end
	local key = math.floor(x + 0.5) .. ":" .. math.floor(y + 0.5)
	local p = Atms.all[key]
	if p == nil then
		p = { x = x, y = y, z = z, id = tag(key), level = model.level, title = model.power and "ELECTRIC BOX" or model.snack and "VENDING MACHINE" or "CASH MACHINE", atm = true, snack = model.snack, power = model.power }
		Atms.all[key], seen = p, seen + 1
		if seen <= 8 then kit.log((model.power and "electric box" or "cash machine") .. ": seen " .. p.id .. ", " .. string.sub(model.name, 9)) end
	end
	p.ent, p.hz, p.dx, p.dy = ent, hz, dx, dy
	frame(p, model.name, hz)
end

Atms.shown = function(out)
	local x, y = kit.coords(kit.player())
	if x == nil then return end
	for key, p in pairs(Atms.all) do
		local far = (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y)
		if far > 200 * 200 and (p.till or 0) < kit.S.clock then
			Atms.all[key] = nil
		elseif far < REACH * REACH and kit.exists(p.ent) then
			table.insert(out, p)
		end
	end
end

local function empty(p) return p.empty == true and p.till > kit.S.clock end
local function no(text)
	kit.toast(text, true)
	return false
end

-- Where its front is: the side of it that was seen.
local function front(p)
	local n = math.sqrt(p.dx * p.dx + p.dy * p.dy)
	local sx, sy = 0, 1
	if n > 0.01 then sx, sy = -p.dx / n, -p.dy / n end
	local fx, fy = kit.direction(0, kit.heading(p.ent))
	local much = fx * sx + fy * sy
	if math.abs(much) < 0.4 then return sx, sy end
	if much < 0 then return -fx, -fy end
	return fx, fy
end

-- The bundle: what it looks like. false: the game has none of them.
local bundle = nil
local function choose()
	if bundle ~= nil then return end
	bundle = false
	for _, name in ipairs(BUNDLES) do
		local model = vise.mm3_64(name)
		local ok, there = kit.call("STREAMING::IS_MODEL_VALID", "u64->b", model)
		if bundle == false and ok and there == true then
			local w, l, h = kit.measure(model)
			if w ~= nil and math.max(w, l, h) > 0.06 and math.max(w, l, h) < 0.6 then bundle = model end
		end
	end
	kit.log("cash machine: " .. (bundle and "bundles are model " .. bundle or "no bundle fits, so it pays right into the wallet"))
end

-- Says how much it is by now, on one line that counts up. Not only at the end: that is when the last bundle is gone, up to a minute and a half later.
local function tell(job)
	-- Without a display of its own the game says it, one after the other for 4 s each, so there it waits until no more is picked up.
	if kit.ctl.plain() and job.due == nil or job.due ~= nil and kit.S.clock < job.due then
		job.due = kit.S.clock + 1.5
		return
	end
	job.due = nil
	local said = kit.S.toasts
	for i = #said, 1, -1 do
		if said[i] == job.said then table.remove(said, i) end
	end
	if job.got > 0 then kit.toast("You got $" .. job.got .. " in cash" .. (job.lost > 0 and ", others $" .. job.lost or ""))
	else kit.toast("Others got $" .. job.lost, true) end
	job.said = said[#said]
end

local function earn(job, amount)
	local ok, balance = kit.call("VISE::_ADD_CASH", "u32,i64->i64", WALLET, amount)
	if ok and type(balance) == "number" and balance >= 0 or kit.pay(amount) then
		job.got = job.got + amount
		tell(job)
	end
end

local function worth(job) return 15 + math.random(0, 4) * 5 end -- of one bundle

local function begin(p, me)
	choose()
	local fx, fy = front(p)
	local many = 3
	local job = { p = p, fx = fx, fy = fy, left = many, many = many, asked = {}, got = 0, lost = 0, from = kit.S.clock, next = 0, people = {} }
	-- The ground in front of it: the lowest of three spots, as somebody may stand there.
	for i = -1, 1 do
		local x, y = p.x + fx * 1.1 - fy * i * 0.8, p.y + fy * 1.1 + fx * i * 0.8
		local hit, _, _, _, low = kit.probe(x, y, p.hz + 0.2, x, y, p.hz - 3)
		if hit and (job.ground == nil or low < job.ground) then job.ground = low end
	end
	if job.ground == nil then
		local _, _, z = kit.coords(me)
		job.ground = (z or p.hz) - 1
	end
	p.empty, p.till = true, kit.S.clock + REFILL
	if not bundle then
		job.left = 0
		earn(job, many * 25)
		table.insert(Atms.jobs, job)
		return
	end
	kit.toast("It pays out: grab the cash")
	-- Nobody runs for the cash (2.0.29): it is yours. Those who saw you still react, further down.
	table.insert(Atms.jobs, job)
end

---------------------------------------------------------------- it is a crime

-- An officer who sees it: one star, at once. Passers-by who see it are told so by the game's own event and do what the game has them do; one of them may
-- phone the police, and unless that is stopped (they are hurt, scared off or have to run) there is a star at the end of the call.
local SEEN, CALL, CHANCE = 25, 9, 0.5 -- metres; seconds on the phone; that somebody who saw it phones
-- What the game itself sends when somebody makes a scene in the street, heard up to 25 m away.
local EVENT = "800000002F1A6F6A1A1714581173266B98000200000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000C841000080BF00000000000080BF000080BF000080BF000080BF000080BF00003443FFFFFFFFFFFFFFFF00000100000000000000000000000000000080BF000000000000000000000000"
local crime = nil

local function star(why)
	local me = kit.player()
	local ok, level = kit.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me)
	if ok and type(level) == "number" and level < 1 then kit.call("PLAYER::SET_PLAYER_WANTED_LEVEL", "h,i32->", me, 1) end
	kit.log("cash machine: a star, " .. why .. ", you had " .. tostring(ok and level))
end

local function shock(me)
	local b = buffer.create(0xA0)
	for i = 0, math.min(0xA0, #EVENT / 2) - 1 do buffer.writeu8(b, i, tonumber(string.sub(EVENT, i * 2 + 1, i * 2 + 2), 16)) end
	buffer.writestring(b, 4, me, 16)
	local ok, id = kit.call("EVENT::_CREATE_SHOCKING_EVENT", "buf->i32", b)
	return ok and type(id) == "number" and id > 0 and id or nil
end

-- You are in front of them, not too far, and nothing is in between.
local function sees(ped, me, x, y, z)
	local px, py, pz = kit.coords(ped)
	if px == nil then return false end
	local dx, dy = x - px, y - py
	local flat = math.sqrt(dx * dx + dy * dy)
	if flat > SEEN or math.abs(z - pz) > 6 then return false end
	if flat > 3 then
		local fx, fy = kit.direction(0, kit.heading(ped))
		if (fx * dx + fy * dy) / flat < 0.5 then return false end
	end
	local ok, clear = kit.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", ped, me, true, true)
	return ok and clear == true
end

Atms.shock, Atms.sees = shock, sees -- for the cameras

local function watched()
	local c = crime
	if c == nil then return end
	local now, me = kit.S.clock, kit.player()
	if c.caller ~= nil then
		if kit.S.acting[c.caller] ~= c.acting or not kit.exists(c.caller) then
			kit.log("cash machine: the call was cut short after " .. math.floor(now - c.called) .. " s")
			c.caller = nil
		elseif now - c.called >= CALL then
			c.caller, c.starred = nil, true
			star("somebody phoned the police")
		end
	end
	if c.starred or (c.till ~= nil and now > c.till and c.caller == nil) then
		crime = nil
		return
	end
	if now < c.look or c.till ~= nil and now > c.till then return end
	c.look = now + 0.7
	if vise.exports.has("police.delit") then
		local ok, seen = pcall(vise.exports.call, "police.delit", "distributeur pirate", 1)
		if ok and seen == true then
			c.starred = true
			kit.log("cash machine: an officer saw it")
			return
		end
	end
	local x, y, z = kit.coords(me)
	if x == nil then return end
	for _, ped in ipairs(kit.folk()) do
		if c.count >= 6 then break end
		if not c.saw[ped] and ped ~= me and kit.near.free(ped) and sees(ped, me, x, y, z) then
			c.saw[ped], c.count = true, c.count + 1
			if c.caller == nil and not c.phoned and math.random() < CHANCE then
				c.phoned = true
				kit.near.perform(ped, { "stand_cellphone" }, 0.5, CALL + 1)
				c.caller, c.called, c.acting = ped, now, kit.S.acting[ped]
				kit.log("cash machine: a passer-by saw it and phones the police")
			else
				c.event = c.event or shock(me) or false
				if c.event then kit.call("TASK::TASK_SHOCKING_EVENT_REACT", "h,i32,b->", ped, c.event, false) end
				kit.log("cash machine: a passer-by saw it" .. (c.event and "" or ", no event"))
			end
		end
	end
end

local JACKPOT = { id = "jackpot", name = "Hack ATM", slot = 1, cost = 0, cool = 0, trace = 60, about = "It spits out cash", only = function(t) return t.cam.atm and not t.cam.snack and not t.cam.power and not empty(t.cam) end }
JACKPOT.run = function(t)
	local p, me = t.cam, kit.player()
	local x, y = kit.coords(me)
	if x == nil then return false end
	if (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y) > REACH * REACH then return no("Too far: get within " .. REACH .. " m") end
	local left = math.ceil((p.till or 0) - kit.S.clock)
	if left > 0 then return no("It has locked up for another " .. left .. " s") end
	crime = { from = kit.S.clock, look = kit.S.clock + 1, saw = {}, count = 0 }
	kit.lock("Jackpot", p.level, nil, function(free)
		if crime ~= nil then crime.till = kit.S.clock + 8 end
		if free then
			kit.S.charge = kit.S.charge + JACKPOT.cost
			kit.toast("Fast work: charge returned")
		end
		if not kit.exists(p.ent) then return no("Signal lost") end
		begin(p, kit.player())
	end, function()
		if crime ~= nil then crime.till = kit.S.clock end
		p.empty, p.till = false, kit.S.clock + SHUT
		kit.toast("The machine locks up for " .. SHUT .. " s", true)
	end)
	return true
end

-- The machine sells as the game has it; what it takes from your wallet or your account is given back, once.
local BANK, FREE, NEAR, MOST = 0x545AA73A, 90, 3, 25 -- your account, from VISE's notes; seconds you have to buy; metres; the dearest thing it may be
local free = nil
local function has(account)
	local ok, n = kit.call("VISE::_ADD_CASH", "u32,i64->i64", account, 0)
	return ok and type(n) == "number" and n >= 0 and n or nil
end
local function treat()
	local f = free
	if f == nil or kit.S.clock < f.look then return end
	f.look = kit.S.clock + 0.2
	if kit.S.clock > f.till then
		free, f.p.empty, f.p.till = nil, false, 0
		kit.log("vending machine: nothing bought in time")
		return
	end
	local x, y = kit.coords(kit.player())
	local near = x ~= nil and (f.p.x - x) * (f.p.x - x) + (f.p.y - y) * (f.p.y - y) < NEAR * NEAR
	for account, before in pairs(f.had) do
		local now = has(account)
		if now ~= nil then
			local paid = before - now
			if near and paid > 0 and paid <= MOST then
				kit.call("VISE::_ADD_CASH", "u32,i64->i64", account, paid)
				free, f.p.till = nil, kit.S.clock + 600
				kit.log("vending machine: $" .. paid .. " given back")
				return
			end
			f.had[account] = now
		end
	end
end
local SNACK = { id = "snack", name = "Free item", slot = 1, cost = 0, cool = 0, trace = 60, about = "The next thing you buy is free", only = function(t) return t.cam.atm and t.cam.snack and not empty(t.cam) end }
SNACK.run = function(t)
	local p = t.cam
	local x, y = kit.coords(kit.player())
	if x == nil then return false end
	if (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y) > REACH * REACH then return no("Too far: get within " .. REACH .. " m") end
	if (p.till or 0) > kit.S.clock then return no("It has locked up") end
	crime = { from = kit.S.clock, look = kit.S.clock + 1, saw = {}, count = 0 }
	kit.lock("Free item", 0, nil, function()
		if crime ~= nil then crime.till = kit.S.clock + 4 end
		if not kit.exists(p.ent) then return no("Signal lost") end
		p.empty, p.till = true, kit.S.clock + FREE
		if free ~= nil then free.p.empty, free.p.till = false, 0 end
		free = { p = p, till = p.till, look = 0, had = { [WALLET] = has(WALLET), [BANK] = has(BANK) } }
		kit.log("vending machine: hacked, the next purchase is free")
	end, function()
		if crime ~= nil then crime.till = kit.S.clock end
		p.empty, p.till = false, kit.S.clock + SHUT
	end)
	return true
end

---------------------------------------------------------------- cut power

-- The cameras of the shop it stands in go out (lib/patchbay_cams.luau), the lamps around it too for a while, and one person nearby comes to have a look.
-- They still notice everything on the way.
local WALK, LOOK, OFF = 45, 8, 60 -- seconds to get there, to look at it, and that the lamps stay out; then the box can be used again

-- Somebody wonders what that was: they stop, turn to it and say so, walk over, have a look round, and go back to what they were doing, the very spot of
-- the game if they were at one. For everything of this mod that draws people.
local LINES = { "GENERIC_SHOCKED", "GENERIC_SHOCKED_HIGH", "GENERIC_CURSE_HIGH" } -- the first their voice has
local visits = {}
local function say(ped)
	for _, name in ipairs(LINES) do
		local line = vise.joaat(name)
		local ok, has = kit.call("AUDIO::DOES_CONTEXT_EXIST_FOR_THIS_PED", "h,u32,b->b", ped, line, true)
		if ok and has == true then
			local b = buffer.create(0x60) -- as the game's own scripts fill it in
			for at, v in pairs({ [0x10] = line, [0x18] = 0xFFFFFFFF, [0x1C] = 0xA7D938A5, [0x20] = 1, [0x24] = 4, [0x28] = 2, [0x3C] = 2, [0x40] = 2, [0x44] = 0x00010101 }) do buffer.writeu32(b, at, v) end
			local ok2, said = kit.call("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", "h,buf->b", ped, b)
			return ok2 and said == true and name or name .. ", not said"
		end
	end
	return "no line"
end
local function calm(ped)
	local ok, fights = kit.call("PED::IS_PED_IN_COMBAT", "h,h->b", ped, kit.player())
	return not (ok and fights == true)
end
-- To a spot next to the thing, given as metres to the east and north of its middle.
local function walk_to(v, dx, dy, z, pace, near)
	local hx, hy = kit.direction(0, kit.heading(v.ent))
	local _, _, tz = kit.coords(v.ent)
	kit.call("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,b,b,b,b,b->", v.ped, v.ent, dx * hy - dy * hx, dx * hx + dy * hy, z - (tz or z), pace, -1, near,
		true, false, false, false, false)
end
local function face(v, x, y, z) kit.call("TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", v.ped, x, y, z, 1500) end
local function over(v, why)
	visits[v.ped] = nil
	if kit.exists(v.ped) then kit.call("PED::_CLEAR_PED_MAX_MOVE_BLEND_RATIO", "h->", v.ped) end
	if kit.S.acting[v.ped] == v then kit.S.acting[v.ped] = nil end
	if v.told then kit.log("curious: " .. why) end
end
local function home(v, why)
	if v.told then kit.log("curious: " .. why) end
	v.stage, v.since, v.still = "back", kit.S.clock, 0
	kit.call("TASK::CLEAR_PED_TASKS", "h,b->", v.ped, true)
	if v.staff then return over(v, "back to work") end
	if v.moving then
		kit.call("TASK::TASK_WANDER_STANDARD", "h,f32,i32->", v.ped, 10.0, 10)
		return over(v, "walks on")
	end
	if v.point ~= nil then
		local ok, there = kit.call("TASK::DOES_SCENARIO_POINT_EXIST", "h->b", v.point)
		if ok and there == true then
			kit.call("TASK::TASK_USE_SCENARIO_POINT", "h,h,i32,i32,b,b,u32,b,f32,b,b->", v.ped, v.point, 0, -1, true, false, 0, false, -1.0, false, false)
			return
		end
		v.point = nil
	end
	local x, y = kit.coords(v.ent)
	if x ~= nil then walk_to(v, v.hx - x, v.hy - y, v.hz, 1.0, 0.5) end
end
-- thing: what made the noise. dx, dy: where to stand, from its middle; without them, on their side of it. staff: somebody who works here.
Atms.curious = function(ped, thing, near, pace, staff, dx, dy)
	local x, y, z = kit.coords(ped)
	local tx, ty, tz = kit.coords(thing)
	if x == nil or tx == nil or visits[ped] ~= nil then return false end
	if dx == nil then
		local n = math.max(0.1, math.sqrt((x - tx) ^ 2 + (y - ty) ^ 2))
		dx, dy = (x - tx) / n * near, (y - ty) / n * near
	end
	local v = { ped = ped, ent = thing, x = tx, y = ty, z = tz, dx = dx, dy = dy, pace = pace or 1.0, staff = staff, hx = x, hy = y, hz = z, h = kit.heading(ped) or 0,
		stage = "hear", since = kit.S.clock, look = 0, still = 0, told = Atms.told < 12 }
	Atms.told = Atms.told + 1
	local ok, busy = kit.call("PED::IS_PED_USING_ANY_SCENARIO", "h,b->b", ped, true)
	if ok and busy == true then
		local ok2, point = kit.call("TASK::_GET_SCENARIO_POINT_PED_IS_USING", "h,b->h", ped, true)
		if ok2 and type(point) == "string" and point ~= string.rep("\0", 16) then v.point = point end
	else
		local ok3, fast = kit.call("ENTITY::GET_ENTITY_SPEED", "h->f32", ped)
		v.moving = ok3 and type(fast) == "number" and fast > 0.4
	end
	visits[ped], kit.S.acting[ped] = v, v
	kit.call("PED::SET_PED_MAX_MOVE_BLEND_RATIO", "h,f32->", ped, v.pace) -- 1 is a walk: on their own they ran
	kit.call("TASK::CLEAR_PED_TASKS", "h,b->", ped, true)
	if v.told then kit.log(string.format("curious: %s, %.0f m away, was %s", staff and "one of the staff" or "a passer-by", math.sqrt((x - tx) ^ 2 + (y - ty) ^ 2),
		v.point and "at a spot of the game" or busy == true and "busy, no spot" or v.moving and "walking" or "standing")) end
	return true
end
Atms.told = 0

local function visited()
	local now, again = kit.S.clock, {}
	for ped, v in pairs(visits) do
		if now >= v.look then
			v.look = now + 0.4
			local x, y, z = kit.coords(ped)
			local age = now - v.since
			if x == nil or not kit.near.free(ped, true) or not calm(ped) or kit.S.acting[ped] ~= v then
				over(v, "no longer, they are gone, hurt or have something else on their mind")
			elseif not kit.exists(v.ent) and v.stage ~= "back" then home(v, "it is gone")
			elseif v.stage == "hear" then
				if not v.turned then
					v.turned = true
					face(v, v.x, v.y, v.z)
				elseif not v.said and age > 0.7 then
					v.said = say(ped)
					if v.told then kit.log("curious: " .. v.said) end
				elseif age > 2.2 then
					v.stage, v.since = "go", now
					walk_to(v, v.dx, v.dy, z, v.pace, 0.6)
				end
			elseif v.stage == "go" or v.stage == "back" then
				local gx, gy = v.hx, v.hy
				if v.stage == "go" then gx, gy = v.x + v.dx, v.y + v.dy end
				local far = math.sqrt((x - gx) ^ 2 + (y - gy) ^ 2)
				v.still = v.px ~= nil and math.abs(x - v.px) + math.abs(y - v.py) < 0.1 and v.still + 1 or 0
				v.px, v.py = x, y
				local there = far < 1 or far < 3.5 and v.still >= 3
				if v.stage == "go" then
					if there then
						v.stage, v.since, v.still = "look", now, 0
						face(v, v.x, v.y, v.z)
						if v.told then kit.log(string.format("curious: there, %.1f m from the spot", far)) end
					elseif age > WALK or v.still >= 12 then 
						home(v, string.format("did not get there, %.0f m left", far))
						if v.box ~= nil then -- somebody else, and not them again
							v.box.tried = v.box.tried or {}
							v.box.tried[ped] = true
							table.insert(again, v.box)
						end
					end
				elseif v.point ~= nil then
					local ok, busy = kit.call("PED::IS_PED_USING_ANY_SCENARIO", "h,b->b", ped, true)
					if ok and busy == true and there then over(v, "back at their spot")
					elseif v.still >= 10 or age > WALK + 15 then
						v.point, v.since, v.still = nil, now, 0
						kit.call("TASK::TASK_USE_NEAREST_SCENARIO_TO_COORD", "h,v3,f32,i32,b,b,b,b->", ped, v.hx, v.hy, v.hz, 4.0, -1, false, false, false, false)
						v.nearest = true
					end
				elseif there or age > WALK then
					if not v.nearest then
						local fx, fy = kit.direction(0, v.h)
						face(v, x + fx * 5, y + fy * 5, z)
					end
					over(v, string.format("back, %.1f m from where they were", far))
				end
			elseif v.stage == "look" then
				if not v.round and age > 1.6 then
					v.round = true
					kit.call("TASK::TASK_INVESTIGATE", "h,v3,i32,i32->", ped, v.x, v.y, v.z, 0, 0) -- the game's own way to look into something
				elseif age > LOOK then home(v, "has seen enough") end
			end
		end
	end
	for _, p in ipairs(again) do
		if p.empty and now < p.till then Atms.send(p) end
	end
end

-- The nearest one who is free: first somebody in uniform (police, guards and so on, as the Undercover mod tells them apart), then who works here, then a passer-by.
local NOBODY_SPECIAL = { civil = true, prisoner = true, gang = true }
local function uniform(ped)
	if not vise.exports.has("infiltration.metier") then return nil end
	local ok, job = pcall(vise.exports.call, "infiltration.metier", ped)
	return ok and type(job) == "string" and not NOBODY_SPECIAL[job] and job or nil
end
local function send_one(p)
	local me, best, least, works, what = kit.player(), nil, nil, false, nil
	for _, ped in ipairs(kit.folk()) do
		local x, y, z = kit.coords(ped)
		if ped ~= me and x ~= nil and not (p.tried and p.tried[ped]) and math.abs(z - p.z) < 5 and kit.S.acting[ped] == nil and kit.near.free(ped, true) and calm(ped) then
			local far = math.sqrt((x - p.x) ^ 2 + (y - p.y) ^ 2)
			if far > 2.5 and far < 40 then
				local job = uniform(ped)
				local staff = job == nil and far < 25 and Atms.works ~= nil and Atms.works(ped, p)
				if job ~= nil or staff or far < 25 and kit.near.free(ped) then
					local rank = far + (job and 0 or staff and 100 or 200)
					if least == nil or rank < least then best, least, works, what = ped, rank, staff, job end
				end
			end
		end
	end
	if best == nil then return kit.log("electric box: nobody near to come and look") end
	if what ~= nil then kit.log("electric box: in uniform: " .. what) end
	local fx, fy = front(p)
	if Atms.curious(best, p.ent, 1.1, 1.0, works, fx * 1.1, fy * 1.1) then visits[best].box = p end
end
Atms.send = send_one

-- The lamps around it: the game can set how strong those of one thing are, but not tell how strong they were, which differs from lamp to lamp. That is
-- read from its memory (build 1.0.2.1, reading only), and a lamp it cannot be read for is left alone. The far lights of the city go out with them.
local BASE, WIDE = 0x140000000, 2 -- rings of squares around the box
local function read(a, n) return vise.memory.read(a, n) end
local function u32(a) local b = read(a, 4) return b and buffer.readu32(b, 0) end
local function u64(a) local b = read(a, 8) return b and buffer.readu32(b, 0) + buffer.readu32(b, 4) * 4294967296 end
-- 64 bits as two halves, low one first.
local function mul(al, ah, bl, bh)
	local a0, a1, b0, b1 = al % 65536, al // 65536, bl % 65536, bl // 65536
	local low, mid = a0 * b0, a1 * b0 + a0 * b1
	local sum = low + (mid % 65536) * 65536
	local carry = sum // 4294967296 + mid // 65536 + a1 * b1
	local function part(x, y) return ((x % 65536) * y + ((x // 65536) * (y % 65536) % 65536) * 65536) % 4294967296 end
	local h1, h2 = part(al, bh), part(bl, ah)
	return sum % 4294967296, (carry + h1 + h2) % 4294967296
end
local function add(al, ah, bl, bh)
	local l = al + bl
	return l % 4294967296, (ah + bh + l // 4294967296) % 4294967296
end
local function roll(l, h, n) -- to the left, n under 32
	return bit32.bor(bit32.lshift(l, n), bit32.rshift(h, 32 - n)), bit32.bor(bit32.lshift(h, n), bit32.rshift(l, 32 - n))
end
local function mix(l, h)
	l = bit32.bxor(l, bit32.rshift(h, 1))
	l, h = mul(l, h, 0xED558CCD, 0xFF51AFD7)
	l = bit32.bxor(l, bit32.rshift(h, 1))
	l, h = mul(l, h, 0x1A85EC53, 0xC4CEB9FE)
	return bit32.bxor(l, bit32.rshift(h, 1)), h
end
local function hash(ent) -- of the 16 bytes that stand for a thing
	local b = buffer.fromstring(ent)
	local al, ah = mul(buffer.readu32(b, 0), buffer.readu32(b, 4), 0x114253D5, 0x87C37B91)
	al, ah = roll(al, ah, 31)
	al, ah = mul(al, ah, 0x2745937F, 0x4CF5AD43)
	al, ah = roll(al, ah, 27)
	al, ah = mul(al, ah, 5, 0)
	al, ah = add(al, ah, 0x52DCE729, 0)
	local bl, bh = mul(buffer.readu32(b, 8), buffer.readu32(b, 12), 0x2745937F, 0x4CF5AD43)
	bl, bh = roll(bh, bl, 1) -- 33 to the left
	bl, bh = mul(bl, bh, 0x114253D5, 0x87C37B91)
	bl, bh = roll(bl, bh, 31)
	bl, bh = add(bl, bh, al, ah)
	bl, bh = mul(bl, bh, 5, 0)
	bl, bh = add(bl, bh, 0x38495AB5, 0)
	al, bl = bit32.bxor(al, 16), bit32.bxor(bl, 16)
	al, ah = add(al, ah, bl, bh)
	bl, bh = add(bl, bh, al, ah)
	al, ah = mix(al, ah)
	bl, bh = mix(bl, bh)
	return (add(al, ah, bl, bh))
end
Atms.hash = hash
local hashes, hashed = {}, 0 -- worked out once for each thing: it is long
local function hash_of(ent)
	local h = hashes[ent]
	if h == nil then
		if hashed > 4000 then hashes, hashed = {}, 0 end
		h = hash(ent)
		hashes[ent], hashed = h, hashed + 1
	end
	return h
end
-- How strong each of its lights is. nil: none, or it cannot be told.
Atms.strong = function(ent)
	local many, groups = u32(BASE + 0x7445E40), u64(BASE + 0x7445E48)
	if many == nil or groups == nil or many < 1 or groups < 0x10000 or type(ent) ~= "string" or #ent ~= 16 then return nil end
	local at, thing = bit32.rshift(hash_of(ent), 7), nil
	for k = 0, 3 do
		local b = read(groups + bit32.band(at + k * (k + 1) // 2, many - 1) * 0x190, 0x190)
		if b == nil or buffer.len(b) < 0x190 then return nil end
		for i = 0, 15 do
			if buffer.readstring(b, 16 + i * 24, 16) == ent then
				local p = buffer.readu32(b, 32 + i * 24) + buffer.readu32(b, 36 + i * 24) * 4294967296
				thing = p > 0x10000 and u64(p + 0x18)
			end
		end
		if thing ~= nil then break end
	end
	local h = thing and thing > 0x10000 and u32(thing + 0x9C)
	if not h then return nil end
	local t = read(BASE + 0xABBF3B0 + bit32.extract(h, 17, 5) * 0x238, 0x64)
	if t == nil or buffer.len(t) < 0x64 then return nil end
	local wide, which = buffer.readu32(t, 0x14), buffer.readu8(t, 0x60)
	if wide == 0 or wide > 256 or which >= wide then return nil end
	local slots, pools = buffer.readu32(t, 0x20) + buffer.readu32(t, 0x24) * 4294967296, buffer.readu32(t, 0x30) + buffer.readu32(t, 0x34) * 4294967296
	local s = read(slots + (bit32.band(h, 0x1FFFF) * wide + which) * 2, 2)
	s = s and buffer.readu16(s, 0)
	if s == nil or s == 0xFFFF then return nil end
	local pool, big = u64(pools + which * 16), u32(pools + which * 16 + 8)
	if pool == nil or pool < 0x10000 or big == nil then return nil end
	local n, list, out = u32(pool + big * s + 0x2C), u64(pool + big * s + 0x30), {}
	if n == nil or n < 1 or n > 32 or list == nil or list < 0x10000 then return nil end
	for i = 0, n - 1 do
		local one = u64(list + i * 8)
		local rec = one ~= nil and one > 0x10000 and u64(one + 0xE0)
		local b = rec and rec > 0x10000 and read(rec, 0x120)
		if not b or buffer.len(b) < 0x120 then return nil end
		local kind, v = buffer.readu8(b, 0x11D), buffer.readf32(b, 0x2C)
		if kind ~= 1 and kind ~= 2 and kind ~= 4 and kind ~= 32 or v ~= v or v < 0 or v > 1e7 then return nil end
		table.insert(out, v)
	end
	return out
end
-- Everything that stands there, 256 at most.
Atms.around = function(x, y, z, radius)
	local out = {}
	local ok, set = kit.call("ITEMSETS::CREATE_ITEMSET", "b->i32", true)
	if not ok or type(set) ~= "number" or set <= 0 then return out, 0 end
	local ok2, n = kit.call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", x, y, z, radius, set, 3)
	n = ok2 and type(n) == "number" and n or 0
	for i = 0, math.min(n, 1500) - 1 do
		local ok3, item = kit.call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
		local ok4, ent = false, nil
		if ok3 and type(item) == "number" then ok4, ent = kit.call("0x2B1050F111FB3F50", "i32->h", item) end
		if ok4 and kit.exists(ent) then table.insert(out, ent) end
	end
	kit.call("ITEMSETS::DESTROY_ITEMSET", "i32->", set)
	return out, n
end
-- The same, also where there is more than the game tells at a time, as in a full room: then in smaller parts.
Atms.everything = function(x, y, z, radius)
	local list, n = Atms.around(x, y, z, radius)
	if (n or 0) < 250 or radius < 4 then return list end
	local have = {}
	for _, ent in ipairs(list) do have[ent] = true end
	for i = 0, 7 do
		local h = radius / 2
		for _, ent in ipairs((Atms.everything(x + (i % 2 * 2 - 1) * h, y + (i // 2 % 2 * 2 - 1) * h, z + (i // 4 * 2 - 1) * h, radius * 0.75))) do
			if not have[ent] then
				have[ent] = true
				table.insert(list, ent)
			end
		end
	end
	return list
end
local night = nil
-- Known by where it stands: after a while the game gives the same lamp another handle.
local function spot_of(ent)
	local x, y, z = kit.coords(ent)
	return x and string.format("%.1f %.1f %.1f", x, y, z)
end
local function squares()
	local out = {}
	for ix = -WIDE, WIDE do
		for iy = -WIDE, WIDE do table.insert(out, { ix * 18, iy * 18 }) end
	end
	table.sort(out, function(a, b) return a[1] * a[1] + a[2] * a[2] < b[1] * b[1] + b[2] * b[2] end)
	return out
end
-- One thing: put out, or lit again as strong as it was. What it took: 1 when it was looked into.
local plain = {} -- kinds of things: how many without a lamp so far, false once one had some
local function lamp(d, ent)
	if d.seen[ent] then return 0.1 end
	d.seen[ent], d.things = true, d.things + 1
	-- All at once: only those put out are looked into, or it is too much for one tick.
	local ok, now, at = true, nil, nil
	if d.fast then at = spot_of(ent) end
	if not d.fast or at and d.was[at] ~= nil then
		local ok2, model = kit.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ent)
		if not ok2 then model = nil end
		if model ~= nil and (plain[model] or 0) >= 8 then return 0.2 end
		ok, now = pcall(Atms.strong, ent)
		if model ~= nil and ok then
			if now ~= nil then plain[model] = false
			elseif plain[model] ~= false then plain[model] = (plain[model] or 0) + 1 end
		end
	end
	at = ok and now ~= nil and (at or spot_of(ent))
	if at then
		local top = math.max(table.unpack(now))
		if d.back ~= nil then
			local v = d.was[at]
			if v == nil and top == 0 and not d.zero[at] then -- pushed over, or counted under another spot: as strong as others of its kind
				local ok3, kind = kit.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ent)
				v = ok3 and d.kinds[kind] or nil
			end
			if v ~= nil then
				if d.was[at] ~= nil then d.was[at], d.left = nil, d.left - 1 end
				if top == 0 then
					d.back = d.back + 1
					kit.call("GRAPHICS::_SET_LIGHTS_INTENSITY_FOR_ENTITY", "h,f32->", ent, v)
				else d.lit = d.lit + 1 end
			end
		elseif top > 0 then
			if d.was[at] == nil then d.count, d.left = d.count + 1, d.left + 1 end
			d.was[at], d.ents[at] = top, ent
			local ok3, kind = kit.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ent)
			if ok3 and kind ~= nil then d.kinds[kind] = top end
			local ok2, room = kit.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ent)
			if ok2 and type(room) == "number" and room ~= 0 then d.inside = (d.inside or 0) + 1 end
			kit.call("GRAPHICS::_SET_LIGHTS_INTENSITY_FOR_ENTITY", "h,f32->", ent, 0.0)
		elseif d.again == nil and d.was[at] == nil then d.zero[at] = true end -- was out before
	end
	return 1
end
-- A whole square at once: only to light all again when the mod stops.
local function square(d, q)
	for _, z in ipairs({ 0, 8 }) do
		for _, ent in ipairs(Atms.everything(d.p.x + q[1], d.p.y + q[2], d.p.z + z, 13.5)) do lamp(d, ent) end
	end
end
-- Otherwise a bit in each tick: a crowded square in one go stopped the whole mod (2/1/2027). What is found is seen to at once, as the game
-- only keeps a few things at hand for scripts: left for the next ticks, they were lost and their lamps stayed lit.
local A_TICK = 200
local function afresh(d) d.squares, d.boxes = squares(), {} end
local function some(d)
	local cost = 0
	while cost < A_TICK and #d.boxes > 0 do
		local b = table.remove(d.boxes)
		local list, n = Atms.around(b[1], b[2], b[3], b[4])
		for _, ent in ipairs(list) do cost = cost + lamp(d, ent) end
		cost = cost + 5
		if (n or 0) >= 250 and b[4] >= 7 and not b.once then -- more than the game tells at a time: in smaller parts
			local h = b[4] / 2
			for k = 0, 7 do table.insert(d.boxes, { b[1] + (k % 2 * 2 - 1) * h, b[2] + (k // 2 % 2 * 2 - 1) * h, b[3] + (k // 4 * 2 - 1) * h, b[4] * 0.6 }) end
			table.insert(d.boxes, { b[1], b[2], b[3], b[4] * 0.6 })
		end
	end
end
local function lights_on(why)
	local d = night
	if d == nil or d.back ~= nil then return end
	d.back, d.lit, d.seen, d.again, d.till = 0, 0, {}, nil, kit.S.clock + 300
	afresh(d)
	kit.call("GRAPHICS::DISABLE_LODLIGHTS", "b->", false)
	kit.log("electric box: " .. why)
end
-- Square by square, from the box outwards: so the dark spreads, and the light.
local function dim()
	local d = night
	if d == nil then return end
	if kit.S.clock > d.till and d.back == nil then lights_on("the power is back") end
	if #d.boxes == 0 then
		-- Gone through time and again, to put out what comes later (a room you walk into only gets its lamps then), and to light what was missed.
		if d.again ~= nil then
			if kit.S.clock < d.again then return end
			d.again = kit.S.clock + 0.25
			if #d.squares == 0 then
				d.squares = squares()
				if d.back ~= nil then d.seen = {} end
			end
		end
		local q = table.remove(d.squares, 1)
		if q == nil then return end
		-- The first time around, what is further off is only gone over quickly.
		local once = d.again == nil and math.max(math.abs(q[1]), math.abs(q[2])) > 18
		for _, z in ipairs({ 8, 0 }) do table.insert(d.boxes, { d.p.x + q[1], d.p.y + q[2], d.p.z + z, 13.5, once = once }) end
	end
	some(d)
	if #d.boxes > 0 then return end
	if d.back ~= nil and (d.left <= 0 or kit.S.clock > d.till) and #d.squares == 0 then
		night = nil
		if d.next ~= nil then Atms.out(d.next) end
		return kit.log("electric box: all done, " .. d.back .. " lamp(s) on again, " .. d.lit .. " were already, " .. d.left .. " not found, " .. (d.inside or 0) .. " indoors")
	end
	if #d.squares > 0 or d.again ~= nil then return end
	d.again = 0
	if d.back ~= nil and d.next ~= nil then -- lit again once over: now the other box
		night = nil
		Atms.out(d.next)
	end
	if d.back == nil then return kit.log("electric box: " .. d.count .. " lamp(s) out, of " .. d.things .. " things around, in " .. string.format("%.1f s", kit.S.clock - (d.from or kit.S.clock))) end
	kit.log("electric box: " .. d.back .. " of " .. d.count .. " lamp(s) on again, " .. d.lit .. " were already, " .. d.left .. " still to find")
end
local function all_on(why) -- at once
	lights_on(why)
	local d = night
	if d == nil then return end
	d.fast, d.seen = true, {}
	for at, ent in pairs(d.ents) do -- those still known by the same handle, without looking into them
		if d.was[at] ~= nil and kit.exists(ent) and spot_of(ent) == at then
			kit.call("GRAPHICS::_SET_LIGHTS_INTENSITY_FOR_ENTITY", "h,f32->", ent, d.was[at])
			d.was[at], d.left, d.seen[ent] = nil, d.left - 1, true
		end
	end
	if d.left <= 0 then
		night = nil
		return
	end
	for _, q in ipairs(squares()) do square(d, q) end
	night = nil
end
local function lights_off(p)
	local d = night
	if d ~= nil and d.p == p then -- the same box again, its light not all back yet: what is known of its lamps is kept
		d.back, d.again, d.next, d.seen, d.things, d.inside, d.count, d.till = nil, nil, nil, {}, 0, 0, d.left, kit.S.clock + OFF
		afresh(d)
	elseif d ~= nil then -- another one: first the light comes back there
		lights_on("another box")
		d.next = p
		if d.again ~= nil then
			d.again, d.seen = nil, {}
			afresh(d)
		end
		return
	else
		night = { p = p, was = {}, ents = {}, boxes = {}, from = kit.S.clock, count = 0, left = 0, things = 0, seen = {}, zero = {}, kinds = {}, squares = squares(), till = kit.S.clock + OFF }
	end
	kit.call("GRAPHICS::DISABLE_LODLIGHTS", "b->", true)
end
Atms.out = lights_off
-- For Undercover: is this spot within a power cut right now?
pcall(vise.exports.provide, "waink.noir", function(x, y, z)
	local d = night
	if d == nil or d.back ~= nil or type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then return false end
	local wide = WIDE * 18 + 9
	return math.abs(d.p.x - x) <= wide and math.abs(d.p.y - y) <= wide and math.abs(d.p.z - z) <= 20
end)

-- In the dark of a power cut, people near you see less far, crimes included: the game's own short-sighted profile (9 m, 12 at the most, instead of 60 and 120).
-- At night, or indoors at any hour, and never in a mission. Given back after.
local DULL, SHORT = 0.35, 0xA1EA4E52
local dulled, dull, dull_at, dull_count, dull_said = {}, false, 0, 0, 0
local function reach(ped)
	local ok, far = kit.call("PED::_GET_PED_SEEING_RANGE", "h->f32", ped)
	return ok and type(far) == "number" and far or -1
end
local function keen(ped)
	dulled[ped] = nil
	if kit.exists(ped) then kit.call("PED::_RESET_PED_SENSES_PROFILE", "h->", ped) end
end
local function gloom()
	if not dull and night == nil or kit.S.clock < dull_at then return end
	dull_at = kit.S.clock + 0.25
	local me = kit.player()
	local x, y, z = kit.coords(me)
	local d, now = night, false
	local _, mission = pcall(vise.gameui.mission_flag)
	if d ~= nil and d.back == nil and x ~= nil and mission ~= true then
		local wide = WIDE * 18 + 9
		now = math.abs(d.p.x - x) <= wide and math.abs(d.p.y - y) <= wide and math.abs(d.p.z - z) <= 20
		if now then
			local ok, room = kit.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", me)
			if not ok or room == 0 then
				local ok2, hour = kit.call("CLOCK::GET_CLOCK_HOURS", "->i32")
				now = ok2 and type(hour) == "number" and (hour >= 20 or hour < 6)
			end
		end
	end
	if now then
		if not dull then dull_count, dull_said = 0, 0 end
		kit.near.folk()
		local few = 0
		for _, ped in ipairs(kit.folk()) do
			if few < 12 and ped ~= me and dulled[ped] == nil and kit.exists(ped) then
				local before = dull_said < 6 and reach(ped) or nil
				local done = kit.call("PED::_SET_PED_SENSES_PROFILE", "h,u32->", ped, SHORT)
				dulled[ped], few = true, few + 1
				if done then dull_count = dull_count + 1 end
				if before ~= nil then
					dull_said = dull_said + 1
					kit.log(string.format("sight: %.0f m, now %.0f m", before, reach(ped)))
				end
			end
		end
	elseif dull then
		for ped in pairs(table.clone(dulled)) do keen(ped) end
	end
	if now ~= dull then kit.log(now and "dark around you: people see less far" or "no longer in the dark: " .. dull_count .. " people see as before") end
	dull = now
end
-- For our other mods: how far people see you, 1 as usual.
pcall(vise.exports.provide, "waink.vue", function() return dull and DULL or 1 end)

local POWER = { id = "power", name = "Cut power", slot = 1, cost = 0, cool = 0, trace = 60, about = "Lights and cameras go out", only = function(t) return t.cam.atm and t.cam.power and not empty(t.cam) end }
POWER.run = function(t)
	local p = t.cam
	local x, y = kit.coords(kit.player())
	if x == nil then return false end
	if (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y) > REACH * REACH then return no("Too far: get within " .. REACH .. " m") end
	kit.lock("Cut power", -1, nil, function()
		if not kit.exists(p.ent) then return no("Signal lost") end
		p.empty, p.till = true, kit.S.clock + OFF
		local out = Atms.dark ~= nil and Atms.dark(p) or 0
		kit.log("electric box: " .. p.id .. " off, " .. out .. " camera(s) out")
		lights_off(p)
		kit.near.folk()
		send_one(p)
	end, function()
		kit.log("electric box: given up, it can be tried again") -- nothing on the screen would say that it is locked
	end)
	return true
end
Atms.hacks = { JACKPOT, SNACK, POWER }

---------------------------------------------------------------- taken to a box, from the test menu

-- The nearest electric box the game has around you, or the spot where the last one was known. You end up in front of it: on the side from which a ray
-- meets the box itself, with floor under your feet.
local HOME = { x = -2604.84, y = -3497.22, z = 9.12, h = 3.049 } -- a spot in front of one
local trip = nil
-- They belong to the map itself, and the question for the closest thing of a model finds none of them: so all things around are gone through.
local NAMES = {}
for _, m in ipairs(Atms.MODELS) do
	if m.power then NAMES[vise.mm3_64(m.name)] = m.name end
end
Atms.boxes = function(x, y, z, radius)
	local out, all, n = {}, Atms.around(x, y, z, radius)
	for _, ent in ipairs(all) do
		local ok, model = kit.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ent)
		if ok and NAMES[model] ~= nil then table.insert(out, { ent = ent, name = NAMES[model] }) end
	end
	return out, n
end
-- The game gives 256 things at most at a time, so the place is gone through in squares, from you outwards, one a tick. True when all is done.
local STEP, RINGS = 18, 5
local SQUARES = {}
for ix = -RINGS, RINGS do
	for iy = -RINGS, RINGS do table.insert(SQUARES, { ix * STEP, iy * STEP, math.max(math.abs(ix), math.abs(iy)) }) end
end
table.sort(SQUARES, function(a, b) return a[1] * a[1] + a[2] * a[2] < b[1] * b[1] + b[2] * b[2] end)
local function search(s)
	s.i = s.i + 1
	local q = SQUARES[s.i]
	if q == nil or s.best ~= nil and s.i > s.stop then return true end
	for _, b in ipairs((Atms.boxes(s.x + q[1], s.y + q[2], s.z, STEP * 0.75))) do
		local bx, by, bz = kit.coords(b.ent)
		local key = bx ~= nil and string.format("%.1f %.1f %.1f", bx, by, bz) or ""
		if bx ~= nil and not s.seen[key] then
			s.seen[key], s.count = true, s.count + 1
			local far = math.sqrt((bx - s.x) ^ 2 + (by - s.y) ^ 2 + (bz - s.z) ^ 2)
			if s.best == nil or far < s.best.far then
				local spot = Atms.before(b.ent, b.name, bx, by, bz)
				if spot ~= nil then
					if s.best == nil then s.stop = s.i + 9 end
					spot.far, spot.name, s.best = far, b.name, spot
				elseif s.count <= 8 then kit.log("electric box: " .. b.name .. " " .. key .. ", no place in front of it") end
			end
		end
	end
	return false
end
local function begin_search()
	local x, y, z = kit.coords(kit.player())
	return { t = 0, i = 0, stop = 0, count = 0, seen = {}, x = x or 0, y = y or 0, z = z or 0 }
end
Atms.before = function(ent, name, bx, by, bz)
	local least, most = kit.extent(vise.mm3_64(name))
	local mid = least ~= nil and bz + (least[3] + most[3]) / 2 or bz
	local best, least = nil, -2
	for _, far in ipairs({ 1.1, 0.8 }) do
		for i = 0, 7 do
			local dx, dy = kit.direction(0, kit.heading(ent) + i * PI / 4)
			local x, y = bx + dx * far, by + dy * far
			local hit, what, _, _, _, nx, ny = kit.probe(x, y, mid, bx, by, mid)
			local square = hit and nx ~= nil and nx * dx + ny * dy or -1 -- the most head-on of them
			if hit and what == ent and square > least + 0.05 then
				local floor, _, _, _, low = kit.probe(x, y, mid, x, y, mid - 3)
				if floor and low < mid - 0.2 and not kit.blocked(x, y, low + 0.3, x, y, low + 1.8) then best, least = { x = x, y = y, z = low + 1, h = math.atan2(dx, -dy) }, square end
			end
		end
		if best ~= nil then return best end
	end
	return nil
end
local function put(s)
	local me = kit.player()
	kit.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", me, s.x, s.y, s.z, false, false, false, 0.0)
	kit.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", me, s.h)
end
pcall(function()
	vise.exports.provide("waink.boitier", function()
		local ok, car = kit.call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", kit.player(), false, false, false)
		local ok2, mission = pcall(vise.gameui.mission_flag)
		if not ok or car ~= false or ok2 and mission == true or trip ~= nil then
			kit.log("electric box: not taken there, on foot and outside missions only")
			return false
		end
		trip = begin_search()
		return true
	end)
end)
local function travel(dt)
	local s = trip
	if s == nil then return end
	s.t = s.t + dt
	if s.far then -- held still until the place is there
		kit.call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", HOME.x, HOME.y, HOME.z)
		local ok, there = kit.call("ENTITY::HAS_COLLISION_LOADED_AROUND_ENTITY", "h->b", kit.player())
		if s.t < 4 or not (ok and there == true) and s.t < 12 then return end
		put(HOME)
		kit.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", kit.player(), false)
		trip = nil
		return kit.log("electric box: taken to the known one")
	end
	if not search(s) then return end
	local spot = s.best
	if spot ~= nil then
		trip = nil
		put(spot)
		return kit.log(string.format("electric box: taken to %s, %.0f m away, %.2f %.2f %.2f, %.2f", spot.name, spot.far, spot.x, spot.y, spot.z, spot.h))
	end
	kit.log("electric box: " .. s.count .. " around here, no way to stand in front of one")
	if HOME == nil then
		trip = nil
		return kit.toast("No electric box around here", true)
	end
	kit.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", kit.player(), true)
	put(HOME)
	s.far, s.t = true, 0
end


-- One comes out: it drops from the front of the machine, and the game does the rest.
local function throw(job, ent)
	local p = job.p
	local turn, far = (math.random() - 0.5) * 1.2, 0.35 + math.random() * 0.35
	local dx, dy = job.fx * math.cos(turn) - job.fy * math.sin(turn), job.fx * math.sin(turn) + job.fy * math.cos(turn)
	local deep = 0.4
	if p.least ~= nil then deep = math.clamp(math.min(p.most[1] - p.least[1], p.most[2] - p.least[2]) / 2 + 0.12, 0.3, 0.7) end
	local x, y, z = p.x + job.fx * deep, p.y + job.fy * deep, job.ground + 0.9
	if kit.blocked(x, y, z, x + dx * far, y + dy * far, z) then far = 0.2 end
	local tx, ty = x + dx * far, y + dy * far
	local hit, _, _, _, floor = kit.probe(tx, ty, z, tx, ty, z - 2.5)
	if hit and floor > job.ground + 0.4 then floor = job.ground end -- on somebody's head, or a car
	kit.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ent, true, true)
	kit.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", ent, x, y, z, false, false, false)
	kit.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ent, math.random() * 2 * PI)
	kit.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ent, true, true, false)
	kit.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ent, false)
	kit.call("ENTITY::SET_ENTITY_DYNAMIC", "h,b->", ent, true)
	kit.call("PHYSICS::ACTIVATE_PHYSICS", "h->", ent)
	kit.call("ENTITY::SET_ENTITY_HAS_GRAVITY", "h,b->", ent, true)
	kit.call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ent, dx * far * 2.2, dy * far * 2.2, 0)
	kit.call("ENTITY::SET_ENTITY_ANGULAR_VELOCITY", "h,v3->", ent, (math.random() - 0.5) * 8, (math.random() - 0.5) * 8, (math.random() - 0.5) * 4)
	table.insert(Atms.loot, { ent = ent, job = job, x = x, y = y, z = z, tx = tx, ty = ty, tz = (hit and floor or job.ground) + 0.02, t = 0, long = 0.43, free = true, floor = job.ground, low = (hit and floor or job.ground) + 0.02,
		worth = worth(job) })
	kit.sound("note_" .. (job.many - job.left) % 6 + 1)
end

-- The game gives no handle for what it makes, so it is looked for where it was asked for.
local function look_for(a)
	local found = nil
	for _, mission in ipairs({ true, false }) do
		local ok, h = kit.call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", a.x, a.y, a.z, 0.3, bundle, "0x0000000000000000", mission)
		if found == nil and ok and kit.exists(h) then found = h end
	end
	for _, it in ipairs(Atms.loot) do
		if it.ent == found then found = nil end
	end
	return found
end

local function pay_out(job)
	local p, clock = job.p, kit.S.clock
	for i = #job.asked, 1, -1 do
		local a = job.asked[i]
		local found = look_for(a)
		if found ~= nil then
			table.remove(job.asked, i)
			throw(job, found)
		elseif clock - a.at > 8 then
			table.insert(Atms.late, table.remove(job.asked, i))
			earn(job, worth(job)) -- it does not come, or too late
		end
	end
	if job.left > 0 and clock >= job.next and #job.asked < 3 then
		-- Made inside the machine, where nobody sees it, each at a height of its own so that they can be told apart.
		job.next = clock + 0.35
		local a = { x = p.x, y = p.y, z = job.ground + 0.5 + job.left % 4 * 0.3, at = clock }
		local ok, taken = kit.call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", bundle, a.x, a.y, a.z, true)
		job.left = job.left - 1
		if ok and taken ~= 0 then table.insert(job.asked, a) else earn(job, worth(job)) end
	end
end

local function gone(i)
	local it = table.remove(Atms.loot, i)
	if it.pick ~= nil then kit.call("OBJECT::REMOVE_PICKUP", "h->", it.pick) end
	if not it.live then kit.drop(it.ent) end
	return it
end

-- Whether one that falls by itself is down, and where it is by now. One that hangs in the air or went through the ground is brought down by hand.
local function fell(it)
	if it.t > 4 then return true end
	local x, y, z = kit.coords(it.ent)
	if x == nil then return false end
	local hangs, through = it.t > 0.3 and not it.moved and z > it.z - 0.05, z < it.floor - 0.6
	if hangs or through then
		it.free, it.t = false, through and it.long or 0
		it.tz, it.down = it.low, false
		kit.call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", it.ent, false, false, false)
		kit.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", it.ent, true)
		if not Atms.stuck then
			Atms.stuck = true
			kit.log("cash machine: the cash " .. (hangs and "does not fall by itself" or "falls through the ground"))
		end
		return false
	end
	it.moved = it.moved or z < it.z - 0.05
	it.tx, it.ty, it.tz, it.down = x, y, z, it.t > 0.7
	return it.down
end

-- Once it lies still the bundle makes way for the game's own cash to pick up, of the kind people drop: how it is taken and what it adds is up to the game.
-- Read from the game (2026-12-30): it looks the kind up by its name and gives nothing back for one it does not have; the amount is the fourth value.
local KINDS, NONE = { "PICKUP_PED_CASH_DROP", "PICKUP_MONEY_VARIABLE" }, string.rep("\0", 16)
local CASH = "u32,v3,i32,i32,b,u64,i32,f32,h,i32->h"
local kind = 1
local function real(it)
	if it.pick == nil then
		if it.fake or kind > #KINDS then return false end
		local ok, h = kit.call("OBJECT::CREATE_PICKUP", CASH, vise.joaat(KINDS[kind]), it.tx, it.ty, it.tz + 0.03, 0, it.worth, false, bundle, 0, 0.0, NONE, 0)
		if not ok or type(h) ~= "string" or h == NONE then
			kit.log("cash machine: the game makes no " .. KINDS[kind])
			kind = kind + 1
			return false
		end
		it.pick, it.made = h, it.t
	end
	local ok, there = kit.call("OBJECT::DOES_PICKUP_EXIST", "h->b", it.pick)
	there = ok and there == true
	if not it.live then
		local ok2, thing = kit.call("OBJECT::GET_PICKUP_OBJECT", "h->h", it.pick)
		if there and ok2 and type(thing) == "string" and thing ~= NONE then
			it.live = true
			kit.drop(it.ent)
			if not Atms.told then
				Atms.told = true
				kit.log("cash machine: the game's own cash lies there, " .. KINDS[kind] .. ", after " .. math.floor((it.t - it.made) * 100) / 100 .. " s")
			end
		elseif it.t - it.made > 2 then -- ours stays, as before
			if there then kit.call("OBJECT::REMOVE_PICKUP", "h->", it.pick) end
			it.pick, it.fake = nil, true
			kit.log("cash machine: " .. KINDS[kind] .. " did not show")
			return false
		end
		return true
	end
	-- Seen in the game: a pickup that was taken still exists for it, only its object is gone. Far away the object may be gone for other reasons.
	if there then
		local x, y = kit.coords(kit.player())
		if x ~= nil and (it.tx - x) * (it.tx - x) + (it.ty - y) * (it.ty - y) < 4 * 4 then
			local ok2, thing = kit.call("OBJECT::GET_PICKUP_OBJECT", "h->h", it.pick)
			if ok2 and (type(thing) ~= "string" or thing == NONE or not kit.exists(thing)) then
				it.missing = it.missing or it.t
				if it.t - it.missing > 2 then -- the game has had time to pay
					kit.call("OBJECT::REMOVE_PICKUP", "h->", it.pick) -- so that it cannot come back
					there = false
				end
			else
				it.missing = nil
			end
		end
	end
	return true, there
end

-- Every tick. dt: seconds.
Atms.tend = function(dt)
	watched()
	treat()
	visited()
	dim()
	gloom()
	travel(dt)
	for i = #Atms.late, 1, -1 do
		local a = Atms.late[i]
		if kit.S.clock >= (a.look or 0) then
			a.look = kit.S.clock + 0.5
			local found = look_for(a)
			if found ~= nil then kit.drop(found) end
			if found ~= nil or kit.S.clock - a.at > 120 then table.remove(Atms.late, i) end
		end
	end
	if #Atms.jobs == 0 and #Atms.loot == 0 then return end
	local x, y, z = kit.coords(kit.player())
	for i = #Atms.loot, 1, -1 do
		local it = Atms.loot[i]
		it.t = it.t + dt
		local falling = it.pick == nil and it.free and not fell(it)
		local own, there = false, nil
		if it.down and (it.live or kit.exists(it.ent)) then own, there = real(it) end
		if own and there == false then
			-- Taken. By you, if you are next to it: the game has paid it out.
			table.remove(Atms.loot, i)
			local near = x ~= nil and (it.tx - x) * (it.tx - x) + (it.ty - y) * (it.ty - y) < 4 * 4
			if near then it.job.got = it.job.got + it.worth end
			kit.log("cash machine: $" .. it.worth .. (near and " picked up" or " gone, you were not near"))
		elseif not it.live and not kit.exists(it.ent) then
			if it.pick ~= nil then kit.call("OBJECT::REMOVE_PICKUP", "h->", it.pick) end
			table.remove(Atms.loot, i)
		elseif falling then -- on its way down
		elseif not it.down then
			local k = math.min(1, it.t / it.long)
			it.down = k == 1
			local high = it.z + (it.tz - it.z) * k * k -- as things fall
			kit.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", it.ent, it.x + (it.tx - it.x) * k, it.y + (it.ty - it.y) * k, high, false, false, false)
		elseif not own and x ~= nil and (it.tx - x) * (it.tx - x) + (it.ty - y) * (it.ty - y) < 1.3 * 1.3 and math.abs(z - it.tz) < 2 then
			gone(i)
			earn(it.job, it.worth)
			kit.sound("note_" .. math.random(3, 6))
		elseif it.t > LIES then
			gone(i)
		else
			local people = own and {} or it.job.people -- the game's own cash is for you
			for n = #people, 1, -1 do
				local px, py = nil, nil
				if Atms.loot[i] == it and kit.exists(people[n]) then px, py = kit.coords(people[n]) end
				if px ~= nil and (it.tx - px) * (it.tx - px) + (it.ty - py) * (it.ty - py) < 0.9 * 0.9 then
					gone(i)
					table.remove(people, n)
					it.job.lost = it.job.lost + it.worth
					tell(it.job)
				end
			end
		end
	end
	for i = #Atms.jobs, 1, -1 do
		local job, lying = Atms.jobs[i], false
		pay_out(job)
		if job.due ~= nil and kit.S.clock >= job.due then tell(job) end
		for _, it in ipairs(Atms.loot) do lying = lying or it.job == job end
		if lying then
			kit.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", job.p.x + job.fx * 1.2, job.p.y + job.fy * 1.2, job.ground + 0.5, 90, 235, 120, 0.8, 3.5)
		elseif job.left == 0 and #job.asked == 0 and job.due == nil then
			table.remove(Atms.jobs, i)
			kit.log("cash machine: " .. job.p.id .. ", $" .. job.got .. " for you, $" .. job.lost .. " for others, done after " .. math.floor(kit.S.clock - job.from) .. " s")
			if job.got == 0 and job.lost == 0 then kit.toast("The cash is gone", true) end -- all else has been said by now
		end
	end
end

Atms.leave = function()
	crime, free = nil, nil
	for ped, v in pairs(visits) do
		if kit.near.free(ped, true) and calm(ped) then home(v, "mod off") end
	end
	pcall(all_on, "mod off")
	for ped in pairs(table.clone(dulled)) do pcall(keen, ped) end
	dull = false
	if trip ~= nil and trip.far then kit.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", kit.player(), false) end
	trip = nil
	while #Atms.loot > 0 do gone(#Atms.loot) end
	Atms.jobs = {}
end

return Atms
