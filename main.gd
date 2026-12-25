extends Control
# Seed map for Cube Classic: uses the game's own WorldGen, so the land matches the game.

const PIXEL := 2                 # screen units per map pixel
const PASSES := [8, 3, 1]        # coarse first, then sharper
const FRAME_MS := 30             # drawing time allowed per frame
const COLORS := [Color("6fbf4a"), Color("2f8f3a"), Color("55505a"), Color("9fb8c4"), Color("b5543a"), Color("86c46a")]

var gen := WorldGen.new()
var center := Vector2.ZERO       # world x, z in the middle of the screen
var bpp := 1.0                   # blocks per screen unit (bigger = zoomed out)

var map_view: Control
var seed_edit: LineEdit
var type_box: OptionButton
var info: Label
var status: Label

var tex: ImageTexture            # the finished picture and the view it was drawn for
var tex_origin := Vector2.ZERO    # world position of its top left corner
var tex_scale := 1.0             # blocks per texture pixel

var job: Image
var job_center := Vector2.ZERO
var job_bpp := 2.0
var job_pass := 0
var job_row := 0
var wait := 0.0                  # short pause after moving, before redrawing
var rendering := false

var fingers := {}                # touch index -> position
var moved := 0.0
var marker: Variant = null       # tapped world position


func _ready() -> void:
	map_view = Control.new()
	map_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_view.gui_input.connect(_on_map_input)
	map_view.draw.connect(_on_map_draw)
	map_view.resized.connect(redraw_map)
	map_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST   # sharp pixels, no smearing
	add_child(map_view)

	var top := VBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE, Control.PRESET_MODE_MINSIZE, 8)
	add_child(top)
	var row := HBoxContainer.new()
	top.add_child(row)
	seed_edit = LineEdit.new()
	seed_edit.placeholder_text = "seed (number or word)"
	seed_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_edit.text_submitted.connect(func(_t: String) -> void: load_seed())
	row.add_child(seed_edit)
	var go := Button.new()
	go.text = " Show "
	go.pressed.connect(load_seed)
	row.add_child(go)
	var row2 := HBoxContainer.new()
	top.add_child(row2)
	type_box = OptionButton.new()
	type_box.add_item("New Terrain")
	type_box.add_item("Classic / server")
	type_box.item_selected.connect(func(_i: int) -> void: load_seed())
	type_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(type_box)
	for spec in [["  -  ", 1.5], ["  +  ", 1.0 / 1.5]]:
		var b := Button.new()
		b.text = spec[0]
		var factor: float = spec[1]
		b.pressed.connect(func() -> void: zoom(factor, map_view.size / 2.0))
		row2.add_child(b)
	var home := Button.new()
	home.text = " 0,0 "
	home.pressed.connect(func() -> void:
		center = Vector2.ZERO
		redraw_map())
	row2.add_child(home)

	status = Label.new()
	status.add_theme_color_override("font_outline_color", Color.BLACK)
	status.add_theme_constant_override("outline_size", 6)
	top.add_child(status)

	info = Label.new()
	info.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 10)
	info.grow_vertical = Control.GROW_DIRECTION_BEGIN
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_color_override("font_outline_color", Color.BLACK)
	info.add_theme_constant_override("outline_size", 6)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(info)

	seed_edit.text = "12345"
	load_seed()


# same rule as seed_from_text() in the game
func load_seed() -> void:
	var t := seed_edit.text.strip_edges()
	var value: int
	if t.is_empty():
		value = randi() & 0x7fffffff
		seed_edit.text = str(value)
	elif t.is_valid_int():
		value = int(t) & 0x7fffffff
	else:
		value = t.hash() & 0x7fffffff
	seed_edit.release_focus()
	gen.big_terrain = type_box.selected == 0
	gen.init_world(value)
	tex = null
	marker = null
	info.text = "Drag to move, pinch or +/- to zoom, tap for details."
	redraw_map()


func redraw_map() -> void:
	wait = 0.15
	rendering = false
	job_pass = 0
	map_view.queue_redraw()


func to_world(p: Vector2) -> Vector2:
	return center + (p - map_view.size / 2.0) * bpp


func to_screen(w: Vector2) -> Vector2:
	return (w - center) / bpp + map_view.size / 2.0


func zoom(factor: float, at: Vector2) -> void:
	var keep := to_world(at)
	bpp = clampf(bpp * factor, 0.25, 16.0)
	center = keep - (at - map_view.size / 2.0) * bpp
	redraw_map()


func start_pass() -> void:
	var cell: int = PIXEL * PASSES[job_pass]
	job = Image.create(ceili(map_view.size.x / cell), ceili(map_view.size.y / cell), false, Image.FORMAT_RGB8)
	job_center = center
	job_bpp = bpp
	job_row = 0
	rendering = true


func _process(delta: float) -> void:
	if wait > 0.0:
		wait -= delta
		if wait <= 0.0 and fingers.is_empty():
			start_pass()
		elif wait <= 0.0:
			wait = 0.1
		return
	if not rendering:
		return
	var step: float = PIXEL * PASSES[job_pass] * job_bpp
	var origin := job_center - map_view.size / 2.0 * job_bpp
	var began := Time.get_ticks_msec()
	status.text = "Sharpening %d/%d: %d%%" % [job_pass + 1, PASSES.size(), 100 * job_row / job.get_height()]
	while job_row < job.get_height() and Time.get_ticks_msec() - began < FRAME_MS:
		var z := floori(origin.y + (job_row + 0.5) * step)
		var last_h := -1
		for col in job.get_width():
			var x := floori(origin.x + (col + 0.5) * step)
			var h := gen.terrain_height(x, z)
			job.set_pixel(col, job_row, color_at(x, z, h, h if last_h < 0 else last_h))
			last_h = h
		job_row += 1
	if job_row >= job.get_height():
		tex = ImageTexture.create_from_image(job)
		tex_origin = origin
		tex_scale = step
		map_view.queue_redraw()
		job_pass += 1
		if job_pass < PASSES.size():
			start_pass()
		else:
			rendering = false
			status.text = ""


func in_ravine(x: int, z: int, h: int) -> bool:
	return gen.big_terrain and h > gen.water_level + 4 and absf(gen.ravine_noise.get_noise_2d(x, z)) < 0.02 \
		and gen.mountain_at(x, z) < 0.15 and gen.continent_at(x, z) > 0.12 \
		and gen.cliff_noise.get_noise_2d(x * 0.08, z * 0.08) > 0.12


func in_pond(x: int, z: int) -> bool:
	var p := gen.pond_info(floori(float(x) / gen.POND_CELL), floori(float(z) / gen.POND_CELL))
	return p[0] != 0 and Vector2(x - p[1], z - p[2]).length() <= p[3]


func color_at(x: int, z: int, h: int, west_h: int) -> Color:
	if h < gen.water_level:
		var deep := clampf((gen.water_level - h) / 14.0, 0.0, 1.0)
		return Color("4a9fe0").lerp(Color("12356e"), deep)
	var biome := gen.biome_at(x, z)
	if biome == gen.B_BASALT:
		if gen.magma_at(x, z):
			return Color("ff7a1a")
		if in_pond(x, z):
			return Color("4a9fe0")
	if in_ravine(x, z, h):
		return Color("1c1410")
	var c: Color = COLORS[biome]
	var above := h - gen.water_level
	c = c.darkened(0.15).lerp(c.lightened(0.55), clampf(above / 45.0, 0.0, 1.0))
	var slope := clampf((h - west_h) * 0.06, -0.25, 0.25)
	return c.lightened(slope) if slope > 0.0 else c.darkened(-slope)


func _on_map_draw() -> void:
	map_view.draw_rect(Rect2(Vector2.ZERO, map_view.size), Color("101418"))
	if tex:
		var blocks := Vector2(tex.get_width(), tex.get_height()) * tex_scale
		map_view.draw_texture_rect(tex, Rect2(to_screen(tex_origin), blocks / bpp), false)
	var s := to_screen(Vector2.ZERO)
	map_view.draw_circle(s, 5.0, Color.WHITE)
	map_view.draw_circle(s, 3.0, Color.RED)
	if marker != null:
		map_view.draw_arc(to_screen(marker), 9.0, 0.0, TAU, 24, Color.YELLOW, 2.0)


func show_info(p: Vector2) -> void:
	var w := to_world(p)
	var x := floori(w.x)
	var z := floori(w.y)
	var h := gen.terrain_height(x, z)
	var kind := "land"
	if h < gen.water_level:
		kind = "water, %d deep" % (gen.water_level - h)
	elif in_ravine(x, z, h):
		kind = "ravine"
	elif gen.biome_at(x, z) == gen.B_BASALT and in_pond(x, z):
		kind = "pond"
	marker = Vector2(x + 0.5, z + 0.5)
	info.text = "X %d   Z %d   height %d\n%s, %s" % [x, z, h, gen.BIOME_NAMES[gen.biome_at(x, z)], kind]
	map_view.queue_redraw()


func _on_map_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed:
			if fingers.is_empty():
				moved = 0.0
			else:
				moved = 100.0     # two fingers: not a tap
			fingers[e.index] = e.position
			seed_edit.release_focus()
		else:
			fingers.erase(e.index)
			if fingers.is_empty():
				if moved < 10.0:
					show_info(e.position)
				else:
					redraw_map()
	elif e is InputEventScreenDrag and fingers.has(e.index):
		moved += e.relative.length()
		if fingers.size() == 1:
			center -= e.relative * bpp
			rendering = false
			map_view.queue_redraw()
		else:
			var other := Vector2.ZERO
			for k in fingers:
				if k != e.index:
					other = fingers[k]
					break
			var before: float = (fingers[e.index] as Vector2).distance_to(other)
			var after: float = e.position.distance_to(other)
			if before > 1.0 and after > 1.0:
				zoom(before / after, (e.position + other) / 2.0)
		fingers[e.index] = e.position
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom(1.0 / 1.25, e.position)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom(1.25, e.position)
