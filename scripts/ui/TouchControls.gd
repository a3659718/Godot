class_name TouchControls
extends Control
## On-screen controls for one player.
##   TWIN_STICK   - full screen: left = move stick, right = aim stick (auto-fire past 75%),
##                  action buttons above the aim stick (campaign / online).
##   VERSUS_LEFT  - left half of the screen: move stick + FIRE + grenade/dash (aim assist).
##   VERSUS_RIGHT - right half, mirrored.

enum Layout { TWIN_STICK, VERSUS_LEFT, VERSUS_RIGHT }

var layout: Layout = Layout.TWIN_STICK
var move_stick: VirtualJoystick
var aim_stick: VirtualJoystick
var fire_button: TouchButton
var grenade_button: TouchButton
var dash_button: TouchButton
var reload_button: TouchButton
var swap_button: TouchButton


func setup(l: Layout) -> void:
	layout = l
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	match layout:
		Layout.TWIN_STICK:
			set_anchors_preset(Control.PRESET_FULL_RECT)
			move_stick = _stick(Vector2(0.0, 0.0), Vector2(0.5, 1.0), Vector2(0.28, 0.72), false)
			aim_stick = _stick(Vector2(0.5, 0.0), Vector2(1.0, 1.0), Vector2(0.62, 0.72), true)
			grenade_button = _button("BOMB", Vector2(1, 1), Vector2(-96, -300), Color(1.0, 0.55, 0.15, 0.25))
			dash_button = _button("DASH", Vector2(1, 1), Vector2(-206, -330), Color(0.3, 0.8, 1.0, 0.25))
			swap_button = _button("SWAP", Vector2(1, 1), Vector2(-96, -410), Color(1, 1, 1, 0.18), 36.0)
			reload_button = _button("R", Vector2(1, 1), Vector2(-306, -390), Color(1, 1, 1, 0.18), 34.0)
		Layout.VERSUS_LEFT, Layout.VERSUS_RIGHT:
			var left := layout == Layout.VERSUS_LEFT
			if left:
				anchor_left = 0.0
				anchor_right = 0.5
			else:
				anchor_left = 0.5
				anchor_right = 1.0
			anchor_top = 0.0
			anchor_bottom = 1.0
			offset_left = 0
			offset_right = 0
			offset_top = 0
			offset_bottom = 0
			move_stick = _stick(Vector2(0, 0), Vector2(1, 1), Vector2(0.3 if left else 0.7, 0.7), false)
			var sx := 1.0 if left else 0.0
			var dir := -1.0 if left else 1.0
			fire_button = _button("FIRE", Vector2(sx, 1), Vector2(dir * 120.0 - 46.0, -170), Color(1, 0.3, 0.25, 0.3), 56.0)
			grenade_button = _button("BOMB", Vector2(sx, 1), Vector2(dir * 230.0 - 46.0, -120), Color(1.0, 0.55, 0.15, 0.25), 40.0)
			dash_button = _button("DASH", Vector2(sx, 1), Vector2(dir * 210.0 - 46.0, -250), Color(0.3, 0.8, 1.0, 0.25), 40.0)


func _stick(a0: Vector2, a1: Vector2, rest: Vector2, fire_ring: bool) -> VirtualJoystick:
	var js := VirtualJoystick.new()
	js.anchor_left = a0.x
	js.anchor_top = a0.y
	js.anchor_right = a1.x
	js.anchor_bottom = a1.y
	js.rest_position_ratio = rest
	js.show_fire_ring = fire_ring
	if layout != Layout.TWIN_STICK:
		js.rest_position_ratio = rest
		js.base_radius = 95.0
	add_child(js)
	return js


func _button(label: String, anchor: Vector2, offset: Vector2, color: Color, r: float = 44.0) -> TouchButton:
	var b := TouchButton.new()
	b.text = label
	b.radius = r
	b.color = color
	b.anchor_left = anchor.x
	b.anchor_right = anchor.x
	b.anchor_top = anchor.y
	b.anchor_bottom = anchor.y
	b.offset_left = offset.x
	b.offset_top = offset.y
	b.offset_right = offset.x + r * 2.0
	b.offset_bottom = offset.y + r * 2.0
	add_child(b)
	return b


## Bits: 1 grenade, 2 dash, 4 reload, 8 swap
func get_action_bits() -> int:
	var bits := 0
	if grenade_button and grenade_button.is_pressed():
		bits |= 1
	if dash_button and dash_button.is_pressed():
		bits |= 2
	if reload_button and reload_button.is_pressed():
		bits |= 4
	if swap_button and swap_button.is_pressed():
		bits |= 8
	return bits


func update_from(s: Soldier) -> void:
	if s == null:
		return
	if dash_button:
		dash_button.set_cooldown(s.dash_ready_ratio())
	if grenade_button:
		grenade_button.set_badge(str(s.grenades))
