class_name WorldGen
extends Blocks
# World generation, shared by the game client (solo play) and the server app.
# Everything here is a pure function of (world_seed, lift, biomes_on, chunk x, chunk z), so a client and a
# server that know the same seed generate identical terrain. Safe to call from worker threads once init_world
# has run (it only reads its own state).

var world_seed := 0
var lift := DEEP_LIFT         # 0 in worlds saved by older versions
var water_level := WATER_LEVEL + DEEP_LIFT
var big_terrain := false      # "New Terrain" worlds: continents, mountains, cliffs, rivers, ravines
var cont_noise: FastNoiseLite
var erosion_noise: FastNoiseLite
var peak_noise: FastNoiseLite
var stream_noise: FastNoiseLite
var ravine_noise: FastNoiseLite
var cliff_noise: FastNoiseLite
var biomes_on := true         # old worlds (saved before biomes existed) keep their old terrain
var height_noise: FastNoiseLite
var biome_t_noise: FastNoiseLite     # "temperature": hot (+) basalt / redstone, cold (-) mistveil / riverlands
var biome_w_noise: FastNoiseLite     # "wetness"
var detail_noise: FastNoiseLite
var river_noise: FastNoiseLite       # rivers run where this is close to 0 (Riverlands only)
var patch_noise: FastNoiseLite       # where the Basalt Highlands show gravel instead of soil
var massif_noise: FastNoiseLite      # Basalt Highlands: big smooth shapes, high = stepped massif, low = flat basin
var spire_noise: FastNoiseLite       # Basalt Highlands: narrow basalt spires
var cave_noise: FastNoiseLite
var cave_noise2: FastNoiseLite
var cavern_noise: FastNoiseLite

func init_world(seed_value: int) -> void:
	_pond_lock.lock()
	_ponds.clear()      # settings below may differ from the last world
	_pond_lock.unlock()
	world_seed = seed_value
	height_noise = FastNoiseLite.new()
	height_noise.seed = seed_value
	height_noise.frequency = 0.018
	height_noise.fractal_octaves = 4
	biome_t_noise = FastNoiseLite.new()
	biome_t_noise.seed = seed_value ^ 0x3b10e
	biome_t_noise.frequency = BIOME_FREQ
	biome_t_noise.fractal_octaves = 2
	biome_w_noise = FastNoiseLite.new()
	biome_w_noise.seed = seed_value ^ 0x77ac1
	biome_w_noise.frequency = BIOME_FREQ
	biome_w_noise.fractal_octaves = 2
	biomes_on = true
	patch_noise = FastNoiseLite.new()
	patch_noise.seed = seed_value ^ 0x9a7c3
	patch_noise.frequency = 0.045
	patch_noise.fractal_octaves = 2
	massif_noise = FastNoiseLite.new()
	massif_noise.seed = seed_value ^ 0x6c2e9
	massif_noise.frequency = 0.0045
	massif_noise.fractal_octaves = 3
	spire_noise = FastNoiseLite.new()
	spire_noise.seed = seed_value ^ 0x1d4b7
	spire_noise.frequency = 0.09
	river_noise = FastNoiseLite.new()
	river_noise.seed = seed_value ^ 0x4a1b7
	river_noise.frequency = 0.007
	river_noise.fractal_octaves = 2
	detail_noise = FastNoiseLite.new()
	detail_noise.seed = seed_value ^ 0x5bd1e995
	detail_noise.frequency = 0.08
	cave_noise = FastNoiseLite.new()
	cave_noise.seed = seed_value ^ 0x2f31
	cave_noise.frequency = 0.028
	cavern_noise = FastNoiseLite.new()
	cavern_noise.seed = seed_value ^ 0x51c3
	cavern_noise.frequency = 0.014
	cavern_noise.fractal_octaves = 3
	cave_noise2 = FastNoiseLite.new()
	cave_noise2.seed = seed_value ^ 0x7a11
	cave_noise2.frequency = 0.028
	water_level = WATER_LEVEL + lift
	cont_noise = _noise(seed_value ^ 0x11c7, 0.0018, 4)
	erosion_noise = _noise(seed_value ^ 0x22d9, 0.0032, 3)
	peak_noise = _noise(seed_value ^ 0x33e5, 0.0075, 4)
	stream_noise = _noise(seed_value ^ 0x44f1, 0.0028, 2)
	ravine_noise = _noise(seed_value ^ 0x5503, 0.006, 2)
	cliff_noise = _noise(seed_value ^ 0x6611, 0.045, 3)


func _noise(s: int, freq: float, octaves: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = s
	n.frequency = freq
	n.fractal_octaves = octaves
	return n


# ---------------------------------------------------------------- New Terrain
# how far inland: below -0.2 is ocean. The area around the world's start is always land.
func continent_at(x: int, z: int) -> float:
	var near := 1.0 - smoothstep(60.0, 320.0, sqrt(float(x * x + z * z)))
	return lerpf(cont_noise.get_noise_2d(x, z) * 1.6, 0.25, near)


# 0 = flat country, 1 = high mountains
func mountain_at(x: int, z: int) -> float:
	var inland := smoothstep(0.0, 0.3, continent_at(x, z))
	return inland * smoothstep(0.02, 0.38, -erosion_noise.get_noise_2d(x, z))


func big_height(x: int, z: int, base: float) -> float:
	var c := continent_at(x, z)
	var h: float
	if c < -0.2:
		h = lerpf(18.0, 4.0, smoothstep(0.2, 0.6, -c)) + base * 3.0          # sea floor, deeper further out
	else:
		h = lerpf(17.0, 23.0, smoothstep(-0.2, -0.08, c)) + absf(base) * lerpf(3.0, 10.0, smoothstep(0.0, 0.4, c))
	var mount := mountain_at(x, z)
	if mount > 0.0:
		var ridge := 1.0 - absf(peak_noise.get_noise_2d(x, z))                # sharp crests
		h += mount * (8.0 + pow(ridge, 3.0) * 36.0 + base * 6.0)
	# winding rivers: bent twice (wide meanders, then small kinks), with uneven width, depth and banks
	var wx := x + patch_noise.get_noise_2d(x * 0.55, z * 0.55) * 26.0 + detail_noise.get_noise_2d(x * 0.9, z * 0.9) * 4.0
	var wz := z + patch_noise.get_noise_2d(x * 0.55 + 700.0, z * 0.55) * 26.0 + detail_noise.get_noise_2d(x * 0.9 + 300.0, z * 0.9) * 4.0
	var width := 0.05 + maxf(-0.02, patch_noise.get_noise_2d(x * 0.3 + 90.0, z * 0.3) * 0.07)
	var dist := absf(stream_noise.get_noise_2d(wx, wz))
	var fade := (1.0 - smoothstep(0.1, 0.45, mount)) * smoothstep(20.0, 90.0, sqrt(float(x * x + z * z)))   # not in mountains or at the start
	# first a shallow valley, so the water in it never breaks up into puddles, then the channel itself
	var valley := (1.0 - smoothstep(width, width * 4.0, dist)) * fade
	if valley > 0.0 and h > 18.5:
		h = lerpf(h, 18.5, valley)
	var river := (1.0 - smoothstep(width * 0.5, width * 1.6, dist)) * fade
	if river > 0.0 and h > 15.0:
		var bed := 14.5 + detail_noise.get_noise_2d(x * 0.7, z * 0.7) * 3.0
		h = lerpf(h, bed, river) + detail_noise.get_noise_2d(x * 1.3 + 50.0, z * 1.3) * 2.0 * river * (1.0 - river)
	return h


# cliffs and overhangs on the mountains, and ravines on high inland ground. Returns the new top of the column
# ravines on high inland ground (never on mountain sides). Returns the new top of the column
func shape_column(c: Chunk, lx: int, lz: int, x: int, z: int, h: int) -> int:
	var rv := absf(ravine_noise.get_noise_2d(x, z))
	if rv < 0.02 and h > water_level + 4 and mountain_at(x, z) < 0.15 and continent_at(x, z) > 0.12 and cliff_noise.get_noise_2d(x * 0.08, z * 0.08) > 0.12:
		var depth := int(22.0 * (1.0 - rv / 0.02)) + 4
		for y in range(maxi(12, h - depth), h + 1):
			c.data[(y * CS + lz) * CS + lx] = AIR
		return maxi(12, h - depth) - 1
	return h


func ihash(a: int, b: int, c: int) -> int:
	# small deterministic integer hash (same result on every run / engine version), returns 0 .. 2^31-1
	var h := ((a * 73856093) ^ (b * 19349663) ^ (c * 83492791)) & 0x7fffffff
	h = (((h >> 15) ^ h) * 0x2c1b3c6d) & 0x7fffffff
	h = (((h >> 12) ^ h) * 0x297a2d39) & 0x7fffffff
	return (h >> 15) ^ h


func biome_from(t: float, w: float) -> int:
	if t > BIOME_HOT_EDGE:
		return B_BASALT if w < BIOME_WET_HOT else B_REDSTONE
	if t < -BIOME_EDGE:
		return B_MISTVEIL if w < BIOME_WET else B_RIVER
	if w > BIOME_VERDANT:
		return B_VERDANT
	return B_MEADOW


func biome_raw(x: int, z: int) -> int:
	if not biomes_on:
		return B_MEADOW
	return biome_from(biome_t_noise.get_noise_2d(x, z), biome_w_noise.get_noise_2d(x, z))


func biome_at(x: int, z: int) -> int:
	var b := biome_raw(x, z)
	if b != B_BASALT and biomes_on and volcano_at(x, z)[0] != 0:
		return B_BASALT          # a volcano always stands in the Basalt Highlands, whatever the noise says at its foot
	return b


# ---------------------------------------------------------------- Basalt Highlands land
# Wide flat basins of dry basalt, rimmed by massifs built of 3 block high steps (like stacked basalt slabs), narrow spires
# on the massifs, and now and then a volcano. Heights are "raw" (before `lift`).

const VOLCANO_CELL := 420
const VOLCANO_R := 135.0       # cone radius
const VOLCANO_CRATER := 15.0   # crater radius


func volcano_info(qx: int, qz: int) -> PackedInt32Array:
	# the volcano of cell (qx, qz): [1, centre x, centre z], or [0, 0, 0]; the cone always stays inside its own cell
	var none := PackedInt32Array([0, 0, 0])
	var hv := ihash(qx, qz, world_seed + 81)
	if hv % 100 >= 92:
		return none
	return PackedInt32Array([1, qx * VOLCANO_CELL + 140 + (hv >> 8) % (VOLCANO_CELL - 280), qz * VOLCANO_CELL + 140 + (hv >> 16) % (VOLCANO_CELL - 280)])


func nearest_volcano(x: int, z: int) -> PackedInt32Array:
	# [found, centre x, centre z] of the closest volcano that really exists (centre inside the Basalt Highlands)
	var best := PackedInt32Array([0, 0, 0])
	var bd := 1e18
	var cx := floori(float(x) / VOLCANO_CELL)
	var cz := floori(float(z) / VOLCANO_CELL)
	for qx in range(cx - 4, cx + 5):
		for qz in range(cz - 4, cz + 5):
			var v := volcano_info(qx, qz)
			if v[0] == 0 or biome_raw(v[1], v[2]) != B_BASALT:
				continue
			var d := float((v[1] - x) * (v[1] - x) + (v[2] - z) * (v[2] - z))
			if d < bd:
				bd = d
				best = v
	return best


func volcano_at(x: int, z: int) -> PackedInt32Array:
	# the volcano whose cone covers (x, z) and sits in the middle of the Basalt Highlands, else [0, 0, 0]
	var v := volcano_info(floori(float(x) / VOLCANO_CELL), floori(float(z) / VOLCANO_CELL))
	if v[0] == 0:
		return v
	var dx := float(x - v[1])
	var dz := float(z - v[2])
	if dx * dx + dz * dz > VOLCANO_R * VOLCANO_R:
		return PackedInt32Array([0, 0, 0])
	if biome_raw(v[1], v[2]) != B_BASALT:
		return PackedInt32Array([0, 0, 0])
	return v


func volcano_cone(x: int, z: int, vo: PackedInt32Array) -> float:
	var d := sqrt(float((x - vo[1]) * (x - vo[1]) + (z - vo[2]) * (z - vo[2])))
	var cone := 23.0 + 42.0 * pow(1.0 - d / VOLCANO_R, 1.2)
	if d < VOLCANO_CRATER:
		cone -= (1.0 - d / VOLCANO_CRATER) * 8.0                   # the crater
	var u := cone / 3.0                                                # 3 block steps
	var fl := floorf(u)
	return (fl + smoothstep(0.78, 1.0, u - fl)) * 3.0


func basalt_land(x: int, z: int, base: float) -> float:
	var m := massif_noise.get_noise_2d(x, z)
	var mount := smoothstep(0.12, 0.5, m)                              # 0 = basin floor, 1 = massif
	var ridge := 1.0 - absf(detail_noise.get_noise_2d(x * 0.35, z * 0.35))
	var v := 23.0 + base * 2.0 + mount * (7.0 + ridge * 14.0)
	var vo := volcano_at(x, z)
	var cone := 0.0
	if vo[0] != 0:
		var d := sqrt(float((x - vo[1]) * (x - vo[1]) + (z - vo[2]) * (z - vo[2])))
		cone = 23.0 + 42.0 * pow(1.0 - d / VOLCANO_R, 1.2)
		if d < VOLCANO_CRATER:
			cone -= (1.0 - d / VOLCANO_CRATER) * 8.0                   # the crater
		v = maxf(v, cone)
	var u := v / 3.0                                                   # 3 block steps with sharp edges
	var fl := floorf(u)
	v = (fl + smoothstep(0.78, 1.0, u - fl)) * 3.0
	var sp := spire_noise.get_noise_2d(x, z)
	if sp > 0.72 and mount > 0.3 and vo[0] == 0:
		v += (sp - 0.72) * 60.0                                        # spires, up to about 15 blocks
	return v


func magma_at(x: int, z: int) -> bool:
	# glowing streaks running down a volcano's sides, and its crater floor
	var vo := volcano_at(x, z)
	if vo[0] == 0:
		return false
	var dx := float(x - vo[1])
	var dz := float(z - vo[2])
	var d := sqrt(dx * dx + dz * dz)
	if d < 5.0:
		return true                                   # a small glowing pool in the middle of the crater
	if d > VOLCANO_R * 0.8:
		return false
	return absf(sin(atan2(dz, dx) * 7.0 + d * 0.03 + sin(d * 0.15) * 0.5)) < 0.07   # thin streaks running down the slopes


func terrain_height(x: int, z: int) -> int:
	var base := height_noise.get_noise_2d(x, z)
	var hf := 22.0 + base * 14.0
	if big_terrain:
		hf = big_height(x, z, base)
		# the Basalt Highlands keep their stacked 3 block steps
		var t2 := biome_t_noise.get_noise_2d(x, z)
		var hot2 := smoothstep(BIOME_HOT_EDGE - 0.12, BIOME_HOT_EDGE + 0.12, t2) * (1.0 - smoothstep(BIOME_WET_HOT - 0.12, BIOME_WET_HOT + 0.12, biome_w_noise.get_noise_2d(x, z)))
		if volcano_at(x, z)[0] != 0:
			hot2 = 1.0
		if hot2 > 0.0:
			hf = lerpf(hf, maxf(hf, 22.0), smoothstep(0.0, 0.3, hot2))    # dry land: ponds are its only water
			var u := hf / 3.0
			var fl := floorf(u)
			hf = lerpf(hf, maxf(22.0, (fl + smoothstep(0.7, 1.0, u - fl)) * 3.0), hot2)
	elif biomes_on:
		# every biome reshapes the land a little; the weights fade in over a narrow band so borders have no cliffs
		var t := biome_t_noise.get_noise_2d(x, z)
		var hot := smoothstep(BIOME_HOT_EDGE - 0.12, BIOME_HOT_EDGE + 0.12, t)   # wide band: no cliff wall at the border
		var cold := smoothstep(BIOME_EDGE - 0.06, BIOME_EDGE + 0.06, -t)
		if hot > 0.0 or cold > 0.0:
			var wet := smoothstep(BIOME_WET - 0.08, BIOME_WET + 0.08, biome_w_noise.get_noise_2d(x, z))
			var mist := cold * (1.0 - wet)
			var river := cold * wet
			var wet_hot := smoothstep(BIOME_WET_HOT - 0.12, BIOME_WET_HOT + 0.12, biome_w_noise.get_noise_2d(x, z))
			var redstone := hot * wet_hot
			var basalt := hot * (1.0 - wet_hot)
			if mist > 0.0:
				hf = lerpf(hf, 26.0 + base * 7.0, mist)                        # higher, rolling hills
			if river > 0.0:
				hf = lerpf(hf, 21.0 + base * 3.0, river)                       # low, gentle plains ...
				var rn := absf(river_noise.get_noise_2d(x, z))
				var channel := 1.0 - smoothstep(0.0, 0.07, rn)                 # ... with a river where the noise is near 0
				hf = lerpf(hf, 12.0 + rn * 60.0, channel * river)
			if redstone > 0.0:
				var u := (22.0 + base * 17.0) / 3.0                           # terraces 3 blocks high
				var fl := floorf(u)
				hf = lerpf(hf, (fl + smoothstep(0.5, 1.0, u - fl)) * 3.0, redstone)
			if basalt > 0.0:
				hf = lerpf(hf, basalt_land(x, z, base), basalt)
	if biomes_on:
		var vo := volcano_at(x, z)
		if vo[0] != 0:
			var dv := sqrt(float((x - vo[1]) * (x - vo[1]) + (z - vo[2]) * (z - vo[2])))
			hf = lerpf(hf, maxf(hf, volcano_cone(x, z, vo)), smoothstep(0.0, 0.2, 1.0 - dv / VOLCANO_R))
	return clampi(int(hf), 2, mini(68, SY - 14 - lift) if not big_terrain else SY - 14 - lift) + lift


func generate_chunk(cx: int, cz: int) -> Chunk:
	# Everything here is a pure function of (world_seed, cx, cz) so unedited chunks can be thrown away and
	# regenerated identically. Trees reach over chunk borders, so each chunk plants every tree whose
	# canopy can touch it and keeps only the blocks that fall inside itself.
	var c := Chunk.new()
	c.data.resize(CS * SY * CS) # zero filled = air
	var ox := cx * CS
	var oz := cz * CS
	var hmap := PackedInt32Array()
	hmap.resize(CS * CS)
	var top := 0
	# New Terrain also needs the heights one block outside the chunk, to know which block sides can be seen
	var around := PackedInt32Array()
	var W2 := CS + 2
	if big_terrain:
		around.resize(W2 * W2)
		for ax in W2:
			for az in W2:
				around[ax * W2 + az] = terrain_height(ox + ax - 1, oz + az - 1)
	for lx in CS:
		for lz in CS:
			var x := ox + lx
			var z := oz + lz
			var h := around[(lx + 1) * W2 + lz + 1] if big_terrain else terrain_height(x, z)
			hmap[lx * CS + lz] = h
			var seen_from := h + 1       # lowest block of this column that shows on a slope
			if big_terrain:
				var k := (lx + 1) * W2 + lz + 1
				seen_from = mini(mini(around[k - 1], around[k + 1]), mini(around[k - W2], around[k + W2])) + 1
			var bm := biome_at(x, z)
			var beach := (bm == B_MEADOW or bm == B_VERDANT or bm == B_RIVER) and h <= 19 + lift
			if big_terrain:
				# sand only under water and in short, broken stretches of shore
				beach = bm != B_BASALT and (h < water_level or (h == water_level and patch_noise.get_noise_2d(x * 1.7, z * 1.7) > 0.3))
			for y in range(0, h + 1):
				var id := STONE
				if y == 0:
					id = BEDROCK
				elif y >= seen_from and not beach:
					id = surface_block(bm, false, 0, x, z)    # hillsides are covered too: no bare dirt or stone
				elif y >= h - 3:
					id = surface_block(bm, beach, h - y, x, z)
					if bm == B_REDSTONE and y < h and detail_noise.get_noise_3d(x, y, z) > 0.55:
						id = REDSTONE_ORE                  # redstone showing in the terrace walls
				elif detail_noise.get_noise_3d(x, y, z) > 0.45:
					id = GRAVEL
				c.data[(y * CS + lz) * CS + lx] = id
			if h < water_level:
				if ihash(x >> 2, z >> 2, world_seed + 31) % 100 < (60 if bm == B_RIVER else 40):
					c.data[(h * CS + lz) * CS + lx] = MUD
				for y in range(h + 1, water_level + 1):
					c.data[(y * CS + lz) * CS + lx] = WATER
				top = maxi(top, water_level)
			top = maxi(top, h)
			if big_terrain and h >= water_level:
				var nh := shape_column(c, lx, lz, x, z, h)
				hmap[lx * CS + lz] = nh
				top = maxi(top, nh)
	for x in range(ox - 8, ox + CS + 8):
		for z in range(oz - 8, oz + CS + 8):
			var hv := ihash(x, z, world_seed) % 1000
			if hv >= 40:
				continue
			var tb := biome_at(x, z)
			var th := terrain_height(x, z)
			if big_terrain and (mountain_at(x, z) > 0.3 or (absf(ravine_noise.get_noise_2d(x, z)) < 0.03 and continent_at(x, z) > 0.1)):
				continue      # cliffs and ravines stay bare: a tree there could hang in the air
			match tb:
				B_MEADOW:
					if hv < 12 and th > 19 + lift:               # no trees on beaches
						top = maxi(top, plant_sunblossom(c, ox, oz, x, th + 1, z))
				B_VERDANT:
					if hv < 30 and th > 19 + lift:
						top = maxi(top, plant_ironwood(c, ox, oz, x, th + 1, z))
				B_BASALT:
					if hv < 3 and th > water_level + 1 and not near_pond(x, z):
						top = maxi(top, plant_stonebark(c, ox, oz, x, th + 1, z))
				B_MISTVEIL:
					if hv < 22 and th > water_level + 1:
						top = maxi(top, plant_mistpine(c, ox, oz, x, th + 1, z))
				B_REDSTONE:
					if hv < 8 and th > water_level + 1:
						top = maxi(top, plant_dustwood(c, ox, oz, x, th + 1, z))
				B_RIVER:
					if hv < 14 and th > 19 + lift:
						top = maxi(top, plant_rivershade(c, ox, oz, x, th + 1, z))
	scatter_ores(c, cx, cz, hmap)
	if lift > 0:
		var walls := PackedInt32Array()      # per column: where the rock wall beside a lake starts (computed once per chunk)
		walls.resize(CS * CS)
		for lx in CS:
			for lz in CS:
				walls[lx * CS + lz] = lake_wall_y(ox + lx, oz + lz)
		carve_caves(c, ox, oz, hmap, walls)
		carve_entrances(c, ox, oz, walls)
		add_dripstone(c, ox, oz, hmap)
		expose_cave_ores(c, ox, oz, hmap)
		add_waterfall(c, ox, oz, cx, cz, hmap)
	carve_ponds(c, ox, oz, hmap)
	scatter_flowers(c, ox, oz, hmap)
	c.top = maxi(c.top, top)
	return c


var ore_tables := []   # [normal, deep]: the ore constants as plain packed arrays, safe to read from the worker threads

func build_ore_tables() -> void:
	# (reading the nested constant arrays from several generator threads at once could fail with "Out of bounds get index")
	var t := [[], []]
	for spec in ORE_SPECS:
		t[0].append(PackedFloat64Array(spec))
	for spec in DEEP_ORE_SPECS:
		t[1].append(PackedFloat64Array(spec))
	ore_tables = t


func scatter_ores(c: Chunk, cx: int, cz: int, hmap: PackedInt32Array) -> void:
	# veins stay inside their own chunk so no cross-chunk bookkeeping is needed
	var rng := RandomNumberGenerator.new()
	rng.seed = ihash(cx, cz, world_seed + 7919)
	if ore_tables.is_empty():
		build_ore_tables()
	for sp: PackedFloat64Array in (ore_tables[1] if lift > 0 else ore_tables[0]):
		var rate: float = sp[1]
		rate *= 0.4   # fewer ore veins
		var veins := int(rate)
		if rng.randf() < rate - floorf(rate):
			veins += 1
		for _v in veins:
			var x := rng.randi_range(0, CS - 1)
			var z := rng.randi_range(0, CS - 1)
			var ymin := int(sp[4])
			var ymax := mini(int(sp[3]), hmap[x * CS + z] - 4)
			if ymax < ymin:
				continue
			var y := rng.randi_range(ymin, ymax)
			for _k in int(sp[2]):
				var i := (y * CS + z) * CS + x
				if c.data[i] == STONE:
					c.data[i] = int(sp[0])
				x = clampi(x + rng.randi_range(-1, 1), 0, CS - 1)
				y = clampi(y + rng.randi_range(-1, 1), ymin, ymax)
				z = clampi(z + rng.randi_range(-1, 1), 0, CS - 1)


func lake_wall_y(x: int, z: int) -> int:
	# Lakes are generated as static water. A cave cell that touches a lake from the side would leave a wall of water
	# hanging open in the cave (and it only started to flow once something next to it was edited). So no cave may be
	# carved beside a lake: this is the lowest y (the bed of the lowest lake next door) from which cells up to the
	# water level must stay solid in this column. SY means no lake next to this column.
	var lowest := SY
	for d in 4:
		var n: Vector3i = BED_DIRS[d]
		var hn := terrain_height(x + n.x, z + n.z)
		if hn < water_level:
			lowest = mini(lowest, hn)
	return lowest


func carve_caves(c: Chunk, ox: int, oz: int, hmap: PackedInt32Array, walls: PackedInt32Array) -> void:
	# winding tunnels where two noise fields are both near zero, plus a few large caverns
	for lx in CS:
		for lz in CS:
			var x := ox + lx
			var z := oz + lz
			var h := hmap[lx * CS + lz]
			# a crust stays over most columns (always under lakes); some open into cave entrances
			var roof := h - 4
			if h > water_level + 1 and detail_noise.get_noise_2d(x * 0.6, z * 0.6) > 0.42 and not (big_terrain and mountain_at(x, z) > 0.1):
				roof = h
			var wall := walls[lx * CS + lz]
			for y in range(2, roof + 1):
				if y >= wall and y <= water_level:
					continue   # keep a wall of rock between caves and lakes
				# wide winding tunnels, plus big open caverns (halls) that the tunnels run into
				var tunnel := absf(cave_noise.get_noise_3d(x, y * 1.3, z)) < 0.12 and absf(cave_noise2.get_noise_3d(x, y * 1.3, z)) < 0.12
				# huge domed halls: a low-frequency blob field squashed vertically so they are wide, with rounded roofs
				# giant open "cheese" caves like Minecraft's deep layers: widest deep down, smaller near the surface
				var hall := false
				if y > 3 and y < h - 6:
					var limit := lerpf(0.08, 0.34, clampf(float(y - 18) / 22.0, 0.0, 1.0))
					hall = cavern_noise.get_noise_3d(x, y * 1.5, z) > limit
					# leave a few thick stone pillars standing inside the halls
					if hall and detail_noise.get_noise_2d(x * 1.6 + 500.0, z * 1.6) > 0.5:
						hall = false
				if tunnel or hall:
					c.data[(y * CS + lz) * CS + lx] = AIR


const ENTRANCE_GRID := 34     # one cave mouth in every square of this size (on dry land)

func carve_entrances(c: Chunk, ox: int, oz: int, walls: PackedInt32Array) -> void:
	# a sloping tunnel from the surface down into a cave room. Depends only on the seed, so every chunk
	# it crosses carves its own share and they match up
	for gx in range(floori(float(ox - 32) / ENTRANCE_GRID), floori(float(ox + CS + 32) / ENTRANCE_GRID) + 1):
		for gz in range(floori(float(oz - 32) / ENTRANCE_GRID), floori(float(oz + CS + 32) / ENTRANCE_GRID) + 1):
			for attempt in 6:
				var r := ihash(gx, gz, world_seed + 900 + attempt)
				var sx := gx * ENTRANCE_GRID + 8 + r % (ENTRANCE_GRID - 16)
				var sz := gz * ENTRANCE_GRID + 8 + (r >> 8) % (ENTRANCE_GRID - 16)
				var sh := terrain_height(sx, sz)
				if sh <= water_level + 1 or (big_terrain and mountain_at(sx, sz) > 0.05):
					continue
				var dir: Vector3i = BED_DIRS[(r >> 16) % 4]
				for step in 27:
					var x := sx + dir.x * step
					var z := sz + dir.z * step
					var floor_y := sh - step * 3 / 4
					if step < 26:
						carve_room(c, ox, oz, x, floor_y, z, 2, 5, walls)
					else:
						carve_room(c, ox, oz, x, floor_y, z, 6, 8, walls)
				break


func add_dripstone(c: Chunk, ox: int, oz: int, hmap: PackedInt32Array) -> void:
	# stalactites hang from tall cave ceilings and stalagmites grow from the floor (plain stone pillars)
	var L := CS * CS
	for lx in range(1, CS - 1):
		for lz in range(1, CS - 1):
			var top := mini(hmap[lx * CS + lz] - 6, SY - 8)
			for y in range(7, top):          # ascending: hanging pillars never chain
				var i := (y * CS + lz) * CS + lx
				if c.data[i] != AIR or c.data[i + L] != STONE:
					continue
				if c.data[i - L] != AIR or c.data[i - 2 * L] != AIR or c.data[i - 3 * L] != AIR or c.data[i - 4 * L] != AIR:
					continue
				var r := ihash(ox + lx, y * 31 + lz, world_seed + 7001) % 1000
				if r >= 45:
					continue
				var n := 1 + r % 4
				for k in n:
					var j := i - k * L
					if c.data[j] != AIR or c.data[j - L] != AIR:
						break
					c.data[j] = STONE
			for y in range(top, 6, -1):      # descending: standing pillars never chain
				var i2 := (y * CS + lz) * CS + lx
				if c.data[i2] != AIR or c.data[i2 - L] != STONE:
					continue
				if c.data[i2 + L] != AIR or c.data[i2 + 2 * L] != AIR or c.data[i2 + 3 * L] != AIR or c.data[i2 + 4 * L] != AIR:
					continue
				var r2 := ihash(ox + lx, y * 37 + lz, world_seed + 7002) % 1000
				if r2 >= 40:
					continue
				var n2 := 1 + r2 % 3
				for k in n2:
					var j2 := i2 + k * L
					if c.data[j2] != AIR or c.data[j2 + L] != AIR:
						break
					c.data[j2] = STONE


func add_waterfall(c: Chunk, ox: int, oz: int, cx: int, cz: int, hmap: PackedInt32Array) -> void:
	# Some tall halls get a waterfall: a spring block is set into the wall high above the floor. The air cell next
	# to it is queued for the water code when the chunk loads, which then lets the water pour down and form a pool.
	var L := CS * CS
	var r := ihash(cx, cz, world_seed + 8101)
	if r % 100 >= 18:
		return
	var sx := 2 + (r >> 8) % (CS - 4)
	var sz := 2 + (r >> 16) % (CS - 4)
	for t in CS * CS:
		var lx := 2 + (sx - 2 + t % (CS - 4)) % (CS - 4)
		var lz := 2 + (sz - 2 + t / (CS - 4)) % (CS - 4)
		var top := mini(hmap[lx * CS + lz] - 8, SY - 6)
		for y in range(top, 14, -1):
			var i := (y * CS + lz) * CS + lx
			if c.data[i] != AIR:
				continue
			# the air column must be at least 7 tall below this cell, and not touch a lake
			var tall := true
			for k in range(1, 8):
				if c.data[i - k * L] != AIR:
					tall = false
					break
			if not tall:
				continue
			for d in 4:
				var dd: Vector3i = BED_DIRS[d]
				var si := i + dd.x + dd.z * CS
				var fi := si + dd.x + dd.z * CS
				var wx := lx + dd.x
				var wz := lz + dd.z
				if wx < 1 or wx > CS - 2 or wz < 1 or wz > CS - 2:
					continue
				if c.data[si] != STONE or c.data[fi] != STONE or c.data[si + L] != STONE or c.data[si - L] != STONE:
					continue
				var side_ok := true
				for e in 4:
					var ed: Vector3i = BED_DIRS[e]
					if e != d and c.data[si + ed.x + ed.z * CS] == AIR and ed.x + ed.z * CS != -(dd.x + dd.z * CS):
						side_ok = false
				if not side_ok:
					continue
				# a fixed waterfall (nothing to simulate, so it costs no frame time): spring in the wall, a column of
				# falling water and a small pool on the floor
				c.data[si] = WATER
				var j := i
				while c.data[j - L] == AIR:
					c.data[j] = WFALL
					j -= L
				c.data[j] = WATER
				for e in 4:
					var ed2: Vector3i = BED_DIRS[e]
					var pj := j + ed2.x + ed2.z * CS
					if c.data[pj] == AIR and c.data[pj - L] != AIR and c.data[pj - L] != WATER:
						c.data[pj] = WATER
				return


func expose_cave_ores(c: Chunk, ox: int, oz: int, hmap: PackedInt32Array) -> void:
	# Minecraft style: ore shows on the open walls, floors and ceilings of caves, richer the deeper you go
	for lx in CS:
		for lz in CS:
			var h := hmap[lx * CS + lz]
			for y in range(3, mini(h - 5, SY - 2)):
				var i := (y * CS + lz) * CS + lx
				if c.data[i] != STONE:
					continue
				var open := c.data[i + CS * CS] == AIR or c.data[i - CS * CS] == AIR
				if not open and lx > 0 and lx < CS - 1 and lz > 0 and lz < CS - 1:
					open = c.data[i + 1] == AIR or c.data[i - 1] == AIR or c.data[i + CS] == AIR or c.data[i - CS] == AIR
				if not open:
					continue
				var hv := ihash(ox + lx, y * 977 + lz, world_seed + 4242)
				var r := hv % 1000
				if r >= 8:
					continue    # about 0.8% of the cave surface is ore
				var pick := (hv / 1000) % 100
				var ore := COAL_ORE
				if y <= 16 and pick < 12:
					ore = DIAMOND_ORE
				elif y <= 24 and pick < 25:
					ore = REDSTONE_ORE
				elif y <= 28 and pick < 35:
					ore = GOLD_ORE
				elif y <= 32 and pick < 42:
					ore = LAPIS_ORE
				elif y <= 38 and pick < 44:
					ore = EMERALD_ORE
				elif y <= 42 and pick < 75:
					ore = IRON_ORE
				c.data[i] = ore


func carve_room(c: Chunk, ox: int, oz: int, x: int, y: int, z: int, radius: int, height: int, walls: PackedInt32Array) -> void:
	for dx in range(-radius, radius + 1):
		for dz in range(-radius, radius + 1):
			var lx := x + dx - ox
			var lz := z + dz - oz
			if lx < 0 or lx >= CS or lz < 0 or lz >= CS:
				continue
			var wall := walls[lx * CS + lz]
			for dy in height:
				var yy := y + 1 + dy
				if yy < 2 or yy >= SY - 1:
					continue
				if yy >= wall and yy <= water_level:
					continue
				var i := (yy * CS + lz) * CS + lx
				# never open a lake into the tunnel
				if c.data[i] != WATER and c.data[i + CS * CS] != WATER:
					c.data[i] = AIR


func scatter_flowers(c: Chunk, ox: int, oz: int, hmap: PackedInt32Array) -> void:
	for lx in CS:
		for lz in CS:
			var x := ox + lx
			var z := oz + lz
			var h := hmap[lx * CS + lz]
			if h + 1 >= SY or h < water_level:
				continue
			var rr := ihash(x, z, world_seed + 55) % 1000
			var i := ((h + 1) * CS + lz) * CS + lx
			var gid: int = c.data[(h * CS + lz) * CS + lx]
			if rr < 30 and gid == GRASS and c.data[i] == AIR:
				# flowers of one colour grow in patches
				c.data[i] = FLOWER + ihash(x >> 3, z >> 3, world_seed + 56) % 4
				c.top = maxi(c.top, h + 1)
			elif (gid == HIGHLAND_SOIL or gid == BASALT_GRAVEL) and c.data[i] == AIR and highland_grass_at(x, z):
				c.data[i] = DRY_GRASS              # Highland Grass: sparse, irregular clumps
				c.top = maxi(c.top, h + 1)


func highland_grass_at(x: int, z: int) -> bool:
	# Each 8x8 cell may hold one ragged clump (dense in the middle, thinning out); a few single tufts grow between clumps.
	if ihash(x, z, world_seed + 61) % 1000 < 6:
		return true
	for cx in range((x >> 3) - 1, (x >> 3) + 2):
		for cz in range((z >> 3) - 1, (z >> 3) + 2):
			if ihash(cx, cz, world_seed + 58) % 100 >= 45:
				continue
			var dx := x - (cx * 8 + ihash(cx, cz, world_seed + 59) % 8)
			var dz := z - (cz * 8 + ihash(cx, cz, world_seed + 60) % 8)
			var r := 1.6 + float(ihash(cx, cz, world_seed + 62) % 14) * 0.1   # 1.6 .. 2.9
			var d := sqrt(float(dx * dx + dz * dz))
			if d <= r and ihash(x, z, world_seed + 63) % 100 < int(95.0 - 70.0 * d / r):
				return true
	return false


# ---------------------------------------------------------------- Thermobasalt ponds (Basalt Highlands only)
# Round ponds on fairly flat ground. They hold ordinary source water; the game draws water over Basalt Gravel / Highland Soil
# dark with warm glints ("thermobasalt water"). It has no other use yet. Each 48x48 cell of the world may hold one pond.

const POND_CELL := 48
const POND_CHANCE := 90       # percent of the cells that try to hold a pond (only counts when the spot is in the Basalt Highlands)


var _ponds := {}
var _pond_lock := Mutex.new()


func pond_info(qx: int, qz: int) -> PackedInt32Array:
	var key := Vector3i(qx, qz, world_seed)
	_pond_lock.lock()
	var known: Variant = _ponds.get(key)
	_pond_lock.unlock()
	if known != null:
		return known
	var p := _make_pond(qx, qz)
	_pond_lock.lock()
	_ponds[key] = p
	_pond_lock.unlock()
	return p


func _make_pond(qx: int, qz: int) -> PackedInt32Array:
	# the pond of cell (qx, qz): [1, centre x, centre z, radius, water level], or [0, ...] when the cell has none
	var none := PackedInt32Array([0, 0, 0, 0, 0])
	var hv := ihash(qx, qz, world_seed + 71)
	if hv % 100 >= POND_CHANCE:
		return none
	var px := qx * POND_CELL + 12 + (hv >> 8) % (POND_CELL - 24)
	var pz := qz * POND_CELL + 12 + (hv >> 16) % (POND_CELL - 24)
	var r := 4 + (hv >> 24) % 3
	if biome_at(px, pz) != B_BASALT:
		return none
	var lo := terrain_height(px, pz)
	var hi := lo
	for k in 8:
		var a := float(k) * TAU / 8.0
		var sx := px + int(roundf(cos(a) * float(r + 2)))
		var sz := pz + int(roundf(sin(a) * float(r + 2)))
		if biome_at(sx, sz) != B_BASALT:
			return none
		var hh := terrain_height(sx, sz)
		lo = mini(lo, hh)
		hi = maxi(hi, hh)
	if hi - lo > 4 or lo < water_level + 2:
		return none
	return PackedInt32Array([1, px, pz, r, lo - 1])


func near_pond(x: int, z: int) -> bool:
	for qx in range(floori(float(x - 14) / POND_CELL), floori(float(x + 14) / POND_CELL) + 1):
		for qz in range(floori(float(z - 14) / POND_CELL), floori(float(z + 14) / POND_CELL) + 1):
			var p := pond_info(qx, qz)
			if p[0] != 0 and (p[1] - x) * (p[1] - x) + (p[2] - z) * (p[2] - z) <= (p[3] + 10) * (p[3] + 10):
				return true
	return false


func _seal_below(c: Chunk, lx: int, lz: int, bed: int) -> void:
	# caves must never open into a pond: fill any hollow within 10 blocks under its bed with stone
	for y in range(maxi(2, bed - 10), bed):
		if c.data[(y * CS + lz) * CS + lx] == AIR:
			c.data[(y * CS + lz) * CS + lx] = STONE


func carve_ponds(c: Chunk, ox: int, oz: int, hmap: PackedInt32Array) -> void:
	for qx in range(floori(float(ox - 12) / POND_CELL), floori(float(ox + CS + 12) / POND_CELL) + 1):
		for qz in range(floori(float(oz - 12) / POND_CELL), floori(float(oz + CS + 12) / POND_CELL) + 1):
			var p := pond_info(qx, qz)
			if p[0] == 0:
				continue
			var px := p[1]
			var pz := p[2]
			var r := p[3]
			var lvl := p[4]
			for x in range(maxi(ox, px - r - 3), mini(ox + CS, px + r + 4)):
				for z in range(maxi(oz, pz - r - 3), mini(oz + CS, pz + r + 4)):
					var lx := x - ox
					var lz := z - oz
					var d := sqrt(float((x - px) * (x - px) + (z - pz) * (z - pz)))
					var re := float(r) + float(ihash(x >> 1, z >> 1, world_seed + 73) % 3 - 1) * 0.7   # ragged shore
					var h := hmap[lx * CS + lz]
					if d <= re:
						var fy := lvl - (1 + int(2.0 * (1.0 - d / re)))       # 1 to 3 blocks deep, deepest in the middle
						for y in range(fy + 1, maxi(h, lvl) + 1):
							c.data[(y * CS + lz) * CS + lx] = AIR
						for y in range(fy + 1, lvl + 1):
							c.data[(y * CS + lz) * CS + lx] = WATER
						c.data[(fy * CS + lz) * CS + lx] = BASALT_GRAVEL
						hmap[lx * CS + lz] = fy
						_seal_below(c, lx, lz, fy)
					elif d <= re + 1.6 and h < lvl + 1:
						for y in range(h + 1, lvl + 2):       # raise a low shore so the water cannot run out
							c.data[(y * CS + lz) * CS + lx] = HIGHLAND_SOIL
						hmap[lx * CS + lz] = lvl + 1
					if d <= re + 3.0:
						_seal_below(c, lx, lz, mini(h, lvl))


func surface_block(bm: int, beach: bool, depth: int, x: int, z: int) -> int:
	# the block at `depth` under the top of a column (0 = the top block, 1..3 = the layers below it); 0 means plain stone
	if beach:
		return SAND
	match bm:
		B_VERDANT:
			return VERDANT_GRASS if depth == 0 else DIRT
		B_BASALT:
			# Highland Soil with patches of Basalt Gravel (the patches are the same for all 4 layers); magma on volcanoes
			if depth <= 1 and magma_at(x, z):
				return MAGMA_ROCK
			return BASALT_GRAVEL if patch_noise.get_noise_2d(x, z) > 0.22 else HIGHLAND_SOIL
		B_MISTVEIL:
			return MIST_MOSS if depth == 0 else DIRT
		B_REDSTONE:
			return RED_SOIL
	return GRASS if depth == 0 else DIRT


# ---------------------------------------------------------------- the six trees
# Every tree is a pure function of (x, z, world_seed). They reach up to 8 blocks over a chunk border, so each chunk plants
# every tree whose crown can touch it (see generate_chunk). Leaves never replace other blocks, the trunk is placed last.

func _rim(h: int, x: int, z: int, salt: int, percent: int) -> bool:
	return ihash(x, z, world_seed + salt + h) % 100 < percent


func plant_sunblossom(c: Chunk, ox: int, oz: int, x: int, y: int, z: int) -> int:
	# Amaltas (golden shower): medium tree, wide round crown of yellow blossom, chains of blossom hanging at its rim
	var h := 5 + (ihash(x, z, world_seed + 1) & 1)
	for dy in range(h - 2, h + 2):
		var r := 3 if dy < h else (2 if dy == h else 1)
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				var d2 := dx * dx + dz * dz
				if d2 > r * r + 1:
					continue
				chunk_put(c, ox, oz, x + dx, y + dy, z + dz, SUNBLOSSOM_LEAVES, true)
				if dy == h - 2 and d2 >= 8 and _rim(dy, x + dx, z + dz, 90, 55):
					chunk_put(c, ox, oz, x + dx, y + dy - 1, z + dz, SUNBLOSSOM_LEAVES, true)
					if _rim(dy, x + dx, z + dz, 91, 30):
						chunk_put(c, ox, oz, x + dx, y + dy - 2, z + dz, SUNBLOSSOM_LEAVES, true)
	for i in h:
		chunk_put(c, ox, oz, x, y + i, z, LOG, false)
	return mini(y + h + 1, SY - 1)


func plant_ironwood(c: Chunk, ox: int, oz: int, x: int, y: int, z: int) -> int:
	# Sal: tall straight trunk, narrow dense oval crown
	var h := 8 + ihash(x, z, world_seed + 5) % 3
	for dy in range(h - 4, h + 2):
		var r := 1 if (dy == h - 4 or dy == h + 1) else 2
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if r == 2 and abs(dx) == 2 and abs(dz) == 2:
					continue
				chunk_put(c, ox, oz, x + dx, y + dy, z + dz, LEAVES, true)
	chunk_put(c, ox, oz, x, y + h + 2, z, LEAVES, true)
	for i in h:
		chunk_put(c, ox, oz, x, y + i, z, IRONWOOD_LOG, false)
	return mini(y + h + 2, SY - 1)


func _clump(c: Chunk, ox: int, oz: int, cx: int, cy: int, cz: int, r: int, leaf: int, salt: int) -> void:
	# a thick, slightly flattened ball of leaves; only its outermost shell is ragged
	for dx in range(-r, r + 1):
		for dy in range(-r, r):
			for dz in range(-r, r + 1):
				var d2 := dx * dx + dz * dz + dy * dy * 2
				if d2 > r * r + 1:
					continue
				if d2 > r * r - 2 and _rim(dy, cx + dx, cz + dz, salt, 30):
					continue
				if _rim(dy, cx + dx, cz + dz, salt + 7, 12):
					continue                      # a few holes inside too
				chunk_put(c, ox, oz, cx + dx, cy + dy, cz + dz, leaf, true)


func plant_stonebark(c: Chunk, ox: int, oz: int, x: int, y: int, z: int) -> int:
	# Dhaora, a big highland tree: a thick 2x2 trunk with roots and eight long branches that climb outwards at two
	# heights (side ones low, diagonal ones high). The four low branches fork into a twig. Every branch ends in its own
	# small ball of leaves with air between the balls, so the branches stay visible. The 2x2 trunk covers x..x+1, z..z+1.
	# The crown reaches 7-8 blocks sideways (see the margin in generate_chunk).
	var h := 6 + ihash(x, z, world_seed + 6) % 2
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	var branches := []        # [x, y, z] of every branch block, placed as logs after the leaves
	for k in 8:
		var d: Vector2i = dirs[k]
		var low := k < 4
		var blen := 4 + ihash(x, z, world_seed + 20 + k) % 2
		var base := y + h - 3 if low else y + h - 1
		var sx := x + (1 if d.x > 0 else 0)
		var sz := z + (1 if d.y > 0 else 0)
		var tw := Vector3i(0, 0, 0)        # where the twig of a low branch starts
		for i in range(1, blen + 1):
			var bx := sx + d.x * i
			var bz := sz + d.y * i
			var by := base + i / 2
			branches.append([bx, by, bz])
			if i == 2:
				tw = Vector3i(bx, by, bz)
			if i == blen:
				_clump(c, ox, oz, bx, by + 1, bz, 2, STONEBARK_LEAVES, 100 + k)
			elif i == 3 and ihash(x, z, world_seed + 50 + k) % 2 == 0:
				_clump(c, ox, oz, bx, by + 1, bz, 1, STONEBARK_LEAVES, 120 + k)
		if low:
			var sgn := 1 if ihash(x, z, world_seed + 60 + k) % 2 == 0 else -1
			var px := -d.y * sgn
			var pz := d.x * sgn
			for j in range(1, 3):
				branches.append([tw.x + px * j, tw.y + j, tw.z + pz * j])
			_clump(c, ox, oz, tw.x + px * 2, tw.y + 3, tw.z + pz * 2, 1, STONEBARK_LEAVES, 130 + k)
	_clump(c, ox, oz, x, y + h + 2, z, 2, STONEBARK_LEAVES, 140)
	for bl in branches:
		chunk_put(c, ox, oz, bl[0], bl[1], bl[2], STONEBARK_LOG, false)
	for i in h + 2:
		for tx in 2:
			for tz in 2:
				chunk_put(c, ox, oz, x + tx, y + i, z + tz, STONEBARK_LOG, false)
	for k in 4:      # roots: short logs around the foot of the trunk
		var d4: Vector2i = dirs[k]
		var rx := x + (2 if d4.x > 0 else (-1 if d4.x < 0 else ihash(x, z, world_seed + 30 + k) % 2))
		var rz := z + (2 if d4.y > 0 else (-1 if d4.y < 0 else ihash(x, z, world_seed + 34 + k) % 2))
		chunk_put(c, ox, oz, rx, y, rz, STONEBARK_LOG, true)
	return mini(y + h + 5, SY - 1)


func plant_dustwood(c: Chunk, ox: int, oz: int, x: int, y: int, z: int) -> int:
	# Khejri: small desert tree, thin trunk with a bent branch and a light feathery crown
	var h := 2 + (ihash(x, z, world_seed + 8) & 1)
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			if abs(dx) + abs(dz) <= 2 and _rim(h, x + dx, z + dz, 94, 70):
				chunk_put(c, ox, oz, x + dx, y + h, z + dz, DUSTWOOD_LEAVES, true)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			if abs(dx) + abs(dz) <= 1:
				chunk_put(c, ox, oz, x + dx, y + h + 1, z + dz, DUSTWOOD_LEAVES, true)
	var dir := ihash(x, z, world_seed + 9) % 4
	var bx := 1 if dir == 0 else (-1 if dir == 1 else 0)
	var bz := 1 if dir == 2 else (-1 if dir == 3 else 0)
	chunk_put(c, ox, oz, x + bx, y + h - 1, z + bz, DUSTWOOD_LOG, false)
	chunk_put(c, ox, oz, x + bx, y + h, z + bz, DUSTWOOD_LEAVES, true)
	for i in h:
		chunk_put(c, ox, oz, x, y + i, z, DUSTWOOD_LOG, false)
	return mini(y + h + 2, SY - 1)


func plant_rivershade(c: Chunk, ox: int, oz: int, x: int, y: int, z: int) -> int:
	# Arjun: large pale tree with a flared base and a wide, flat, spreading crown
	var h := 6 + (ihash(x, z, world_seed + 10) & 1)
	for dy in range(h - 1, h + 3):
		var r := 3 if dy < h + 1 else (2 if dy == h + 1 else 1)
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if dx * dx + dz * dz > r * r + 1:
					continue
				chunk_put(c, ox, oz, x + dx, y + dy, z + dz, RIVERSHADE_LEAVES, true)
	for i in 2:
		chunk_put(c, ox, oz, x + 1, y + i, z, RIVERSHADE_LOG, true)
		chunk_put(c, ox, oz, x - 1, y + i, z, RIVERSHADE_LOG, true)
		chunk_put(c, ox, oz, x, y + i, z + 1, RIVERSHADE_LOG, true)
		chunk_put(c, ox, oz, x, y + i, z - 1, RIVERSHADE_LOG, true)
	for i in h:
		chunk_put(c, ox, oz, x, y + i, z, RIVERSHADE_LOG, false)
	return mini(y + h + 2, SY - 1)


func plant_mistpine(c: Chunk, ox: int, oz: int, x: int, y: int, z: int) -> int:
	# Deodar: tall cone of drooping needle tiers, wide at the bottom, a spike at the top
	var h := 9 + ihash(x, z, world_seed + 11) % 3
	for dy in range(3, h + 1):
		var t := float(dy - 3) / float(h - 3)
		var r := int(3.0 * (1.0 - t) + 0.5)
		if dy % 2 == 1:
			r = maxi(r - 1, 0)
		if r == 0:
			continue
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if dx * dx + dz * dz <= r * r + 1:
					chunk_put(c, ox, oz, x + dx, y + dy, z + dz, MISTPINE_LEAVES, true)
	chunk_put(c, ox, oz, x, y + h + 1, z, MISTPINE_LEAVES, true)
	chunk_put(c, ox, oz, x, y + h + 2, z, MISTPINE_LEAVES, true)
	for i in h + 1:
		chunk_put(c, ox, oz, x, y + i, z, MISTPINE_LOG, false)
	return mini(y + h + 2, SY - 1)


func chunk_put(c: Chunk, ox: int, oz: int, x: int, y: int, z: int, id: int, only_air: bool) -> void:
	var lx := x - ox
	var lz := z - oz
	if lx < 0 or lx >= CS or lz < 0 or lz >= CS or y < 0 or y >= SY:
		return
	var i := (y * CS + lz) * CS + lx
	if only_air and c.data[i] != AIR:
		return
	c.data[i] = id


func scan_top(data: PackedByteArray) -> int:
	for i in range(data.size() - 1, -1, -1):
		if data[i] != AIR:
			return i >> (CSH * 2)
	return 0
