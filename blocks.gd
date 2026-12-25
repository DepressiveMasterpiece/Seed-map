class_name Blocks
extends RefCounted
# Shared constants: block ids, world geometry, biomes and ore tables. Used by the game client, the
# server app and the world generator, so every program agrees on what each number means.

const SY := 112         # world height; the world is unbounded in x/z
const CS := 16          # chunk size (x/z), chunks span the full height
const CSH := 4          # log2(CS), for fast floor-division of (possibly negative) coordinates
const CMASK := 15       # CS - 1, for fast positive modulo
const WATER_LEVEL := 17       # lakes fill terrain lower than this (plus lift)
const DEEP_LIFT := 24         # new worlds have this much extra stone below, for caves
const DEEP_ORE_SPECS := [     # block, veins per chunk, vein size, highest y, lowest y
	[COAL_ORE, 7.5, 8, 58, 4],
	[IRON_ORE, 6.8, 6, 42, 3],
	[DIAMOND_ORE, 2.2, 5, 16, 1],
	[GOLD_ORE, 2.6, 5, 28, 2],
	[REDSTONE_ORE, 3.7, 6, 24, 1],
	[LAPIS_ORE, 1.5, 5, 32, 3],
	[EMERALD_ORE, 0.45, 2, 38, 3],
]
const TORCH := 45
const FLOWER := 41            # 41..44 red, yellow, blue, white
# Block ids (also item ids)
const AIR := 0
const GRASS := 1
const DIRT := 2
const STONE := 3
const COBBLE := 4
const PLANKS := 5
const LOG := 6
const LEAVES := 7
const SAND := 8
const BEDROCK := 9
const GRAVEL := 10
const COAL_ORE := 11
const IRON_ORE := 12
const DIAMOND_ORE := 13
const GOLD_ORE := 46
const REDSTONE_ORE := 47
const LAPIS_ORE := 48
const EMERALD_ORE := 49
const CRAFTING_TABLE := 14
const FURNACE := 15
const CHEST := 50             # storage block: right click to open (27 slots), contents spill out when it is broken
const CHEST_SLOTS := 27
# --- biome blocks (ids 51-64). Grounds 51-54, tree logs 55-59, leaves 60-64.
# The Meadow tree (Sunblossom) uses the plain LOG, the Verdant Expanse tree (Ironwood) uses the plain LEAVES.
# Every log breaks into a normal LOG, every kind of leaves drops like normal leaves.
const BASALT := 68            # smelted from Basalt Gravel + Highland Soil
const POLISHED_BASALT := 69   # crafted from 4 Basalt
const BASALT_GRAVEL := 51     # Basalt Highlands ground (patches)
const HIGHLAND_SOIL := 65     # Basalt Highlands ground (main)
const MAGMA_ROCK := 66        # glowing rock on volcanoes (decoration, not a liquid)
const DRY_GRASS := 67         # yellow grass tufts of the Basalt Highlands (a cross plant, behaves like a flower)
const VERDANT_GRASS := 52     # Verdant Expanse ground
const RED_SOIL := 53          # Redstone Frontier ground
const MIST_MOSS := 54         # Mistveil Region ground
const STONEBARK_LOG := 55     # Dhaora
const IRONWOOD_LOG := 56      # Sal
const DUSTWOOD_LOG := 57      # Khejri
const RIVERSHADE_LOG := 58    # Arjun
const MISTPINE_LOG := 59      # Deodar
const SUNBLOSSOM_LEAVES := 60 # Amaltas
const STONEBARK_LEAVES := 61
const DUSTWOOD_LEAVES := 62
const RIVERSHADE_LEAVES := 63
const MISTPINE_LEAVES := 64
# --- biomes: two slow noise fields (t, w) pick the biome, the meadow is in the middle so the start is always a meadow
const B_MEADOW := 0           # Meadow: grass and flowers, Sunblossom trees (Amaltas)
const B_VERDANT := 1          # Verdant Expanse: lush rolling forest of tall Ironwood trees (Sal)
const B_BASALT := 2           # Basalt Highlands: dark volcanic ridges, sparse Stonebark trees (Dhaora)
const B_MISTVEIL := 3         # Mistveil Region: cold misty hills of Mistpine conifers (Deodar)
const B_REDSTONE := 4         # Redstone Frontier: red terraced plateaus with redstone in the cliffs, Dustwood trees (Khejri)
const B_RIVER := 5            # Riverlands: low green plains cut by rivers, big Rivershade trees (Arjun)
const BIOME_NAMES := ["Meadow", "Verdant Expanse", "Basalt Highlands", "Mistveil Region", "Redstone Frontier", "Riverlands"]
const BIOME_FREQ := 0.0020    # smaller = larger biomes
const BIOME_EDGE := 0.25      # |t| above this: a hot (basalt / redstone) or cold (mistveil / riverlands) region
const BIOME_WET := 0.05       # w above this: the wet partner of that region (cold side)
const BIOME_HOT_EDGE := 0.16  # t above this: the hot region (lower than BIOME_EDGE: the Basalt Highlands / Redstone Frontier are large)
const BIOME_WET_HOT := 0.30   # in the hot region, w above this is the Redstone Frontier, below it the (big) Basalt Highlands
const BIOME_VERDANT := 0.30   # in the middle band, w above this is the Verdant Expanse
const FARMLAND := 16
const FARMLAND_WET := 17
const WATER := 18            # source water block
const WHEAT0 := 19           # crop growth stages 0-3 (3 = ripe)
const WHEAT1 := 20
const WHEAT2 := 21
const WHEAT3 := 22
# Flowing water: FLOW1..FLOW7 (23-29) = strength 1..7, WFALL = falling water. WATER itself is the permanent source block (strength 8).
const FLOW1 := 23
const FLOW7 := 29
const BED := 31             # single-block bed: sleep through the night (right click) and set your respawn point
const BED_FOOT := 33          # 33..36 = foot half, by direction towards the head (+x, -x, +z, -z)
const BED_HEAD := 37          # 37..40 = pillow half, same order
const BED_DIRS := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
const WFALL := 30            # falling water (a full block with water above it). WATER..WFALL (18-30) are all see-through: no collision, never hide neighbouring faces
const MUD := 32               # found on lake beds; 3 mud craft a bottle
# per chunk: [ore block, average veins, vein size, highest y, lowest y] - veins only replace stone
const ORE_SPECS := [
	[COAL_ORE, 4.2, 7, 40, 2],
	[IRON_ORE, 2.5, 5, 22, 2],
	[DIAMOND_ORE, 0.65, 3, 10, 1],
	[GOLD_ORE, 0.9, 4, 14, 2],
	[REDSTONE_ORE, 1.5, 5, 12, 1],
	[LAPIS_ORE, 0.6, 4, 16, 2],
	[EMERALD_ORE, 0.22, 2, 18, 2],
]
# --- simulation tuning (water flow, crops)
const WATER_TICK := 0.25     # seconds between water flow steps
const WATER_BUDGET := 700    # max cells re-evaluated per flow step
const FARM_CROP_WET_SECONDS := 45.0    # average seconds per growth stage on wet farmland
const FARM_CROP_DRY_SECONDS := 150.0   # ... on dry farmland
const WATER_DIRS := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]

static func is_flower(id: int) -> bool:
	# flowers and other cross plants (they have no collision, break instantly, need ground below)
	return (id >= FLOWER and id < FLOWER + 4) or id == DRY_GRASS

static func is_wood(id: int) -> bool:
	# any tree trunk block
	return id == LOG or (id >= STONEBARK_LOG and id <= MISTPINE_LOG)

static func is_leaf(id: int) -> bool:
	# any kind of leaves
	return id == LEAVES or (id >= SUNBLOSSOM_LEAVES and id <= MISTPINE_LEAVES)

# --- items: names, stacks, tools, smelting
const ITEM_DYE := 150         # 150..165, in the order of DYE_NAMES
const DYE_NAMES := ["White", "Orange", "Magenta", "Light Blue", "Yellow", "Lime", "Pink", "Gray", "Light Gray", "Cyan", "Purple", "Blue", "Brown", "Green", "Red", "Black"]
const TOOL_BASE := 110
const MAX_STACK := 64
const TYPE_NAMES := ["Pickaxe", "Axe", "Shovel", "Sword", "Hoe"]
const TIER_NAMES := ["Wooden", "Stone", "Iron", "Diamond"]
const TIER_DUR := [60, 132, 251, 1562]            # uses before the tool breaks
const BASE_NAMES := {
	1: "Grass", 2: "Dirt", 3: "Stone", 4: "Cobblestone", 5: "Planks", 6: "Sunblossom Log",
	7: "Ironwood Leaves", 8: "Sand", 9: "Bedrock", 10: "Gravel", 11: "Coal Ore", 12: "Iron Ore",
	13: "Diamond Ore", 14: "Crafting Table", 15: "Furnace", 50: "Chest", 51: "Basalt Gravel", 65: "Highland Soil", 66: "Magma Rock", 68: "Basalt", 69: "Polished Basalt", 67: "Dry Grass", 52: "Verdant Grass", 53: "Red Soil", 54: "Mist Moss", 55: "Stonebark Log", 56: "Ironwood Log", 57: "Dustwood Log", 58: "Rivershade Log", 59: "Mistpine Log", 60: "Sunblossom Leaves", 61: "Stonebark Leaves", 62: "Dustwood Leaves", 63: "Rivershade Leaves", 64: "Mistpine Needles", 16: "Farmland", 17: "Farmland", 18: "Water",
	19: "Wheat Crop", 20: "Wheat Crop", 21: "Wheat Crop", 22: "Wheat Crop", 31: "Bed", 32: "Mud", 146: "Mud Bottle", 147: "Water Bottle", 148: "Wool Cloth",
	100: "Apple", 101: "Pork Chop", 102: "Cooked Pork", 103: "Stick", 104: "Coal",
	105: "Raw Iron", 106: "Iron Ingot", 107: "Diamond", 108: "Seeds", 109: "Wheat",
	130: "Bread", 131: "Bucket", 132: "Water Bucket",
	133: "Rotten Flesh", 134: "Bone", 135: "Arrow", 136: "Gunpowder", 137: "String", 138: "Leather",
	139: "Raw Beef", 140: "Steak", 141: "Raw Chicken", 142: "Cooked Chicken", 143: "Feather",
	144: "Wool", 145: "Bow",
	46: "Gold Ore", 47: "Redstone Ore", 48: "Lapis Ore", 49: "Emerald Ore",
	250: "Raw Gold", 251: "Gold Ingot", 252: "Redstone", 253: "Lapis Lazuli", 254: "Emerald", 255: "Golden Apple",
}
const FUEL_VALUE := {ITEM_COAL: 8.0, LOG: 3.0, PLANKS: 1.0, ITEM_STICK: 0.5}
const COOK_TIME := 3.0           # seconds to smelt one item; a fuel's value is how many items it smelts

const ITEM_APPLE := 100
const ITEM_ARROW := 135
const ITEM_BED_BASE := 170    # 170 + colour; red keeps the old BED id
const ITEM_BONE := 134
const ITEM_BOTTLE := 146
const ITEM_BOW := 145
const ITEM_BREAD := 130
const ITEM_BUCKET := 131
const ITEM_COAL := 104
const ITEM_COOKED_CHICKEN := 142
const ITEM_COOKED_PORK := 102
const ITEM_DIAMOND := 107
const ITEM_FEATHER := 143
const ITEM_GOLD := 251
const ITEM_GOLDEN_APPLE := 255
const ITEM_IRON := 106
const ITEM_LAPIS := 253
const ITEM_PORK := 101
const ITEM_RAW_BEEF := 139
const ITEM_RAW_CHICKEN := 141
const ITEM_RAW_GOLD := 250
const ITEM_RAW_IRON := 105
const ITEM_REDSTONE := 252
const ITEM_STEAK := 140
const ITEM_STICK := 103
const ITEM_STRING := 137
const ITEM_WATER_BUCKET := 132
const ITEM_WHEAT := 109
const ITEM_WOOL := 144
const ITEM_WOOL_CLOTH := 148
const RED := 14

# --- dropped items
const DROP_PICKUP_DIST := 1.25      # walk this close (blocks) and it is collected
const DROP_MAGNET_DIST := 2.0       # from this close an item slides towards you (only if it fits in the inventory)
const DROP_DELAY := 0.8             # seconds after popping out before it can be collected
const DROP_LIFETIME := 300.0        # seconds before an unclaimed item disappears
const DROP_MAX := 200               # more than this and the oldest ones vanish
const DROP_SIZE := 0.3              # edge length of the little cube / sprite

static func is_solid_block(id: int) -> bool:
	# stops arrows, sight lines and dropped items. Air, water, crops, flowers and torches let them through
	return id > AIR and not (id >= WATER and id <= WFALL) and not is_flower(id) and id != TORCH

const HOSTILE_KINDS := ["zombie", "skeleton", "creeper", "spider"]

const DAY_LENGTH := 600.0        # seconds for a full day/night cycle
const INV_SIZE := 36    # slots 0-8 = hotbar, 9-35 = main inventory
const SEASON_DAYS := 3              # in-game days before the season changes by itself
