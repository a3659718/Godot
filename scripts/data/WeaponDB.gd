class_name WeaponDB
## Static weapon definitions. Weapons are referenced by a small integer index (cheap to send over the network).

const PISTOL := 0
const SMG := 1
const SHOTGUN := 2
const RIFLE := 3

const IDS: PackedStringArray = ["pistol", "smg", "shotgun", "rifle"]

## reserve = -1 means infinite reserve ammo.
const DEFS: Array[Dictionary] = [
	{
		"name": "Blaster", "model": "res://assets/weapons/blaster.glb", "model_scale": 0.3,
		"tint": Color(1, 1, 1), "two_handed": false,
		"damage": 18, "pellets": 1, "rate": 4.5, "speed": 48.0, "spread": 2.0,
		"mag": 12, "reserve": -1, "reload": 1.0, "sound": "shot_pistol",
		"tracer": Color(1.0, 0.85, 0.4), "move_mult": 1.0,
	},
	{
		"name": "Repeater SMG", "model": "res://assets/weapons/blaster-repeater.glb", "model_scale": 0.3,
		"tint": Color(1, 1, 1), "two_handed": true,
		"damage": 11, "pellets": 1, "rate": 11.0, "speed": 50.0, "spread": 5.5,
		"mag": 30, "reserve": 90, "reload": 1.4, "sound": "shot_smg",
		"tracer": Color(0.5, 0.9, 1.0), "move_mult": 0.97,
	},
	{
		"name": "Scatter Gun", "model": "res://assets/weapons/blaster.glb", "model_scale": 0.42,
		"tint": Color(0.55, 0.35, 0.25), "two_handed": true,
		"damage": 10, "pellets": 7, "rate": 1.3, "speed": 40.0, "spread": 15.0,
		"mag": 6, "reserve": 24, "reload": 1.6, "sound": "shot_shotgun",
		"tracer": Color(1.0, 0.55, 0.2), "move_mult": 0.93,
	},
	{
		"name": "Rail Rifle", "model": "res://assets/weapons/blaster-repeater.glb", "model_scale": 0.4,
		"tint": Color(0.45, 0.5, 0.7), "two_handed": true,
		"damage": 48, "pellets": 1, "rate": 1.6, "speed": 80.0, "spread": 0.4,
		"mag": 6, "reserve": 24, "reload": 1.9, "sound": "shot_rifle",
		"tracer": Color(0.75, 0.55, 1.0), "move_mult": 0.9,
	},
]


static func get_def(index: int) -> Dictionary:
	return DEFS[clampi(index, 0, DEFS.size() - 1)]


static func index_of(id: String) -> int:
	return IDS.find(id)
