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
local BUNDLES = { "prop_am_cs_cash_stack_01a", "prop_am_cs_cash_folded_01a", "prop_am_cs_cash_grab_01a", "prop_am_com_cash_bundle_01e" } -- the first that the game has and that fits
local WALLET = 0x96F2DE61 -- from VISE's notes
local REACH, REFILL, SHUT, LIES = 4, 3600, 300, 90 -- metres; seconds until it is full again, until it can be tried again, and until a bundle is gone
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
		p = { x = x, y = y, z = z, id = tag(key), level = model.level, title = "CASH MACHINE", atm = true }
		Atms.all[key], seen = p, seen + 1
		if seen <= 8 then kit.log("cash machine: seen " .. p.id .. ", " .. string.sub(model.name, 13)) end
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

local JACKPOT = { id = "jackpot", name = "Hack ATM", slot = 1, cost = 0, cool = 0, trace = 60, about = "It spits out cash", only = function(t) return t.cam.atm and not empty(t.cam) end }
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
Atms.hacks = { JACKPOT }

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
	crime = nil
	while #Atms.loot > 0 do gone(#Atms.loot) end
	Atms.jobs = {}
end

return Atms
