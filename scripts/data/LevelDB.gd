class_name LevelDB
## Data-driven level layouts. Coordinates are meters: the car runs along Z (from +length/2 to -length/2),
## X spans the car width (-width/2 .. +width/2, the aisle is around X = 0).
##
## Prop entry:    [prop_key, x, z, yaw_degrees]
## Enemy entry:   [enemy_type, x, z]
## Pickup entry:  [pickup_type, x, z]

## Prop catalogue. `scale` converts KayKit units to meters. Collision is the model's scaled AABB
## unless `col_h` overrides the collision height. Anything taller than the bullet line (1.0 m)
## stops bullets and works as full cover for the AI.
const PROPS := {
	"crate_big": {"path": "res://assets/props/space/cargo_A_stacked.gltf", "scale": 1.5},
	"cargo": {"path": "res://assets/props/space/cargo_A.gltf", "scale": 2.4},
	"cargo_b": {"path": "res://assets/props/space/cargo_B.gltf", "scale": 2.4},
	"box_a": {"path": "res://assets/props/prototype/Box_A.gltf", "scale": 1.3},
	"box_b": {"path": "res://assets/props/prototype/Box_B.gltf", "scale": 1.3},
	"box_c": {"path": "res://assets/props/prototype/Box_C.gltf", "scale": 1.3},
	"pallet": {"path": "res://assets/props/prototype/Pallet_Small_Decorated_A.gltf", "scale": 0.75},
	"containers": {"path": "res://assets/props/space/containers_A.gltf", "scale": 2.0, "collide": false},
	"couch": {"path": "res://assets/props/furniture/couch_pillows.gltf", "scale": 0.8},
	"armchair": {"path": "res://assets/props/furniture/armchair_pillows.gltf", "scale": 0.8},
	"table_low": {"path": "res://assets/props/furniture/table_low.gltf", "scale": 0.55},
	"lamp": {"path": "res://assets/props/furniture/lamp_standing.gltf", "scale": 0.8, "col_shrink": 0.35},
	"rug": {"path": "res://assets/props/furniture/rug_rectangle_stripes_A.gltf", "scale": 0.9, "collide": false, "shadow": false},
	"shelf": {"path": "res://assets/props/furniture/shelf_B_small_decorated.gltf", "scale": 0.8},
	"cabinet": {"path": "res://assets/props/furniture/cabinet_small_decorated.gltf", "scale": 0.8},
	"round_table": {"path": "res://assets/props/restaurant/table_round_A_decorated.gltf", "scale": 0.55, "col_h": 0.75, "col_shrink": 0.8},
	"rchair_a": {"path": "res://assets/props/restaurant/chair_A.gltf", "scale": 0.8, "col_shrink": 0.7},
	"rchair_b": {"path": "res://assets/props/restaurant/chair_B.gltf", "scale": 0.8, "col_shrink": 0.7},
	"stool": {"path": "res://assets/props/restaurant/chair_stool.gltf", "scale": 0.8, "col_shrink": 0.7},
	"counter": {"path": "res://assets/props/restaurant/kitchencounter_straight_A_decorated.gltf", "scale": 0.6, "col_h": 1.25},
	"veg_crate": {"path": "res://assets/props/restaurant/crate_tomatoes.gltf", "scale": 0.55},
	"veg_crate2": {"path": "res://assets/props/restaurant/crate_carrots.gltf", "scale": 0.55},
	"fridge": {"path": "res://assets/props/restaurant/fridge_A.gltf", "scale": 0.6},
}

## Enemy archetypes for the campaign.
const ENEMIES := {
	"grunt_pistol": {"character": "Barbarian", "hp": 70, "armor": 0, "weapon": 0, "speed": 3.8, "aim_time": 0.5, "grenades": 0, "range": 16.0},
	"grunt_smg": {"character": "Barbarian", "hp": 70, "armor": 0, "weapon": 1, "speed": 3.8, "aim_time": 0.55, "grenades": 0, "range": 15.0},
	"heavy": {"character": "Knight", "hp": 130, "armor": 40, "weapon": 2, "speed": 3.0, "aim_time": 0.6, "grenades": 2, "range": 12.0},
	"marksman": {"character": "Mage", "hp": 60, "armor": 0, "weapon": 3, "speed": 3.4, "aim_time": 0.9, "grenades": 0, "range": 22.0},
}

const CAMPAIGN: Array[Dictionary] = [
	{
		"id": "commuter", "title": "Car 1 - Commuter Express",
		"subtitle": "Rows of seats, one sliding door. Clear the car.",
		"length": 40.0, "seats": true, "partitions": [0.0],
		"theme": {"floor": Color(0.2, 0.21, 0.24), "wall_low": Color(0.25, 0.32, 0.42), "wall_high": Color(0.78, 0.8, 0.78),
			"accent": Color(0.95, 0.65, 0.2), "seat": Color(0.16, 0.33, 0.55), "seat2": Color(0.22, 0.42, 0.66)},
		"props": [["box_b", -1.7, 9.6, 15], ["box_a", 1.6, -6.4, 0], ["box_c", -1.6, -13.0, 40]],
		"barrels": [],
		"player_spawns": [[0.0, 17.0], [0.6, 18.0]],
		"enemies": [["grunt_pistol", 0.0, 9.5], ["grunt_pistol", -0.3, 4.0], ["grunt_smg", 0.3, -5.5],
			["grunt_pistol", 0.0, -11.0], ["grunt_smg", 0.2, -16.0]],
		"pickups": [["medkit", 0.55, 12.5], ["smg", -0.55, 3.0], ["armor", 0.55, -3.0],
			["ammo", 0.55, -8.5], ["grenade", -0.55, -13.5], ["medkit", -0.55, -18.0]],
	},
	{
		"id": "freight", "title": "Car 2 - Freight Hold",
		"subtitle": "Stacked cargo, explosive barrels, heavies with scatter guns.",
		"length": 44.0, "seats": false, "partitions": [3.0],
		"theme": {"floor": Color(0.24, 0.2, 0.16), "wall_low": Color(0.35, 0.27, 0.2), "wall_high": Color(0.52, 0.46, 0.38),
			"accent": Color(0.9, 0.75, 0.2), "seat": Color(0.3, 0.3, 0.3), "seat2": Color(0.3, 0.3, 0.3)},
		"props": [
			["crate_big", -1.6, 17.0, 0], ["pallet", 1.5, 15.6, 0], ["crate_big", 0.0, 11.5, 10],
			["crate_big", 1.6, 6.5, 0], ["cargo", -1.75, 7.6, 20], ["box_c", -2.0, 4.6, 0], ["containers", 1.9, 9.6, 0],
			["pallet", -1.55, -0.6, 0], ["crate_big", 1.6, -2.0, 0], ["box_a", 2.0, 0.6, 30],
			["crate_big", 0.0, -7.2, 5], ["cargo_b", -1.8, -12.0, 0], ["crate_big", 1.6, -12.4, 0],
			["cargo", -1.8, -13.4, 10], ["crate_big", 1.6, -17.0, 0], ["pallet", -1.5, -18.3, 0],
			["box_b", 2.0, -20.5, 0], ["containers", -1.9, 13.4, 0],
		],
		"barrels": [[1.9, 13.0], [-1.9, -6.2], [1.95, -8.2], [-1.95, 2.2], [0.0, -20.6]],
		"player_spawns": [[0.0, 20.5], [0.6, 21.0]],
		"enemies": [["grunt_pistol", -0.2, 9.0], ["grunt_smg", 0.5, 4.6], ["heavy", 0.0, -3.6],
			["grunt_smg", -0.5, -9.6], ["grunt_pistol", 0.4, -14.6], ["heavy", -0.3, -19.8], ["grunt_smg", 0.2, -16.2]],
		"pickups": [["shotgun", 0.55, 15.0], ["medkit", -0.7, 5.4], ["armor", 0.7, -4.8],
			["ammo", 0.6, -10.0], ["grenade", -0.6, -15.4], ["medkit", 0.0, -11.0], ["grenade", 0.6, 1.2]],
	},
	{
		"id": "dining", "title": "Car 3 - Dining & Lounge",
		"subtitle": "Lounge, dining tables and a kitchen. Marksmen guard the end.",
		"length": 44.0, "seats": false, "partitions": [9.0, -8.0],
		"theme": {"floor": Color(0.3, 0.18, 0.14), "wall_low": Color(0.36, 0.16, 0.14), "wall_high": Color(0.86, 0.8, 0.68),
			"accent": Color(0.95, 0.78, 0.35), "seat": Color(0.5, 0.15, 0.15), "seat2": Color(0.6, 0.2, 0.18)},
		"props": [
			["rug", 0.0, 16.0, 90], ["couch", -1.75, 19.0, 90], ["couch", -1.75, 13.8, 90],
			["armchair", 1.85, 18.2, -90], ["armchair", 1.85, 13.6, -90], ["table_low", -0.55, 16.4, 90],
			["lamp", 2.15, 21.0, 0], ["lamp", -2.15, 11.0, 0], ["cabinet", 2.05, 10.8, -90],
			["round_table", -1.55, 5.6, 0], ["rchair_a", -1.55, 6.7, 180], ["rchair_b", -1.55, 4.5, 0],
			["round_table", 1.55, 2.0, 0], ["rchair_a", 1.55, 3.1, 180], ["rchair_b", 1.55, 0.9, 0],
			["round_table", -1.55, -1.6, 0], ["rchair_a", -1.55, -0.5, 180], ["rchair_b", -1.55, -2.7, 0],
			["round_table", 1.55, -5.2, 0], ["rchair_a", 1.55, -4.1, 180], ["rchair_b", 1.55, -6.3, 0],
			["counter", -1.85, -11.0, 90], ["counter", -1.85, -12.4, 90], ["stool", -0.75, -11.0, 0], ["stool", -0.75, -12.4, 0],
			["counter", 1.85, -15.6, -90], ["veg_crate", 1.95, -12.0, 0], ["veg_crate2", -1.95, -16.2, 0],
			["fridge", 1.8, -20.2, -90], ["fridge", -1.8, -20.2, 90], ["counter", 0.0, -17.6, 0],
		],
		"barrels": [[1.95, -10.4]],
		"player_spawns": [[0.0, 21.0], [0.6, 21.4]],
		"enemies": [["grunt_pistol", 0.3, 15.0], ["grunt_smg", -0.4, 11.2], ["grunt_pistol", 0.0, 4.0],
			["marksman", 0.0, -0.4], ["grunt_smg", 0.3, -4.0], ["heavy", 0.0, -13.0],
			["marksman", -0.5, -19.0], ["heavy", 0.6, -21.0]],
		"pickups": [["rifle", 0.6, 20.0], ["medkit", -0.6, 7.6], ["armor", 0.6, 0.2],
			["grenade", -0.6, -3.2], ["medkit", 0.6, -9.8], ["ammo", -0.6, -14.2], ["shotgun", 0.5, -15.2]],
	},
]

const VERSUS: Dictionary = {
	"versus_lounge": {
		"id": "versus_lounge", "title": "Versus - Lounge Car",
		"subtitle": "Symmetric arena car with respawning weapons.",
		"length": 36.0, "seats": false, "partitions": [],
		"theme": {"floor": Color(0.18, 0.2, 0.26), "wall_low": Color(0.18, 0.24, 0.36), "wall_high": Color(0.7, 0.74, 0.8),
			"accent": Color(0.3, 0.85, 0.95), "seat": Color(0.3, 0.3, 0.3), "seat2": Color(0.3, 0.3, 0.3)},
		"props": [
			["crate_big", -1.6, 12.0, 0], ["crate_big", 1.6, -12.0, 0],
			["counter", 1.85, 7.0, -90], ["counter", -1.85, -7.0, 90],
			["round_table", -1.55, 3.0, 0], ["round_table", 1.55, -3.0, 0],
			["crate_big", 0.0, 0.0, 45],
			["pallet", 1.5, 15.6, 0], ["pallet", -1.5, -15.6, 0],
			["couch", -1.75, 7.2, 90], ["couch", 1.75, -7.2, -90],
		],
		"barrels": [[1.95, 12.0], [-1.95, -12.0]],
		"player_spawns": [[0.0, 16.5], [0.0, -16.5], [1.7, 9.6], [-1.7, -9.6], [-0.6, 5.0], [0.6, -5.0]],
		"enemies": [],
		"pickups": [["smg", -0.6, 9.0], ["smg", 0.6, -9.0], ["rifle", 1.85, 0.0], ["shotgun", -1.85, 0.0],
			["medkit", 0.6, 14.0], ["medkit", -0.6, -14.0], ["armor", -1.8, 4.6], ["armor", 1.8, -4.6],
			["grenade", 0.6, 5.4], ["grenade", -0.6, -5.4], ["ammo", 0.4, 12.0], ["ammo", -0.4, -12.0]],
		"respawn_pickups": true,
	},
}


static func get_level(mode: int, index: int, versus_id: String) -> Dictionary:
	if mode == GameState.Mode.CAMPAIGN:
		return CAMPAIGN[clampi(index, 0, CAMPAIGN.size() - 1)]
	return VERSUS.get(versus_id, VERSUS["versus_lounge"])
