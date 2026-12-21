@tool
extends Panel
## Рука с кольцами. Узел типа Panel.
##
## КАК ПОСТАВИТЬ КОЛЬЦА НА ПАЛЬЦЫ
## Скрипт сам создаёт под рукой 5 дочерних узлов: Slot1 (большой) ... Slot5 (мизинец).
## Выдели Slot в дереве сцены и перетащи мышкой на палец, поверни инструментом вращения (E).
## В редакторе в слотах сразу нарисованы кольца-образцы: как видишь здесь, так будет в игре.
## Слоты сохраняются в сцене и двигаются/масштабируются вместе с рукой.
##
## КАК ПОДКЛЮЧИТЬ МАГАЗИН
## Купили кольцо:   get_tree().call_group("ring_window", "equip_ring", номер_кольца)
## Продали кольцо:  get_tree().call_group("ring_window", "remove_ring_by_index", номер_кольца)
## Номер кольца считается от 0 по списку Ring Names.
##
## Двигать руку: тащи узел RingWindow. Размер руки: Hand Scale.

signal rings_changed(rings: Array)               ## 5 элементов: имя кольца или "" если слот пуст
signal ring_hovered(slot: int, ring_index: int)  ## мышь навели на надетое кольцо
signal ring_unhovered()                          ## мышь ушла с кольца

const SLOT_COUNT := 5
const FINGERS := ["Большой", "Указательный", "Средний", "Безымянный", "Мизинец"]
# Стартовые места слотов (доли картинки) и повороты. Дальше слоты двигаются мышкой в редакторе.
const DEFAULT_RATIOS := [
	Vector2(0.170, 0.605), Vector2(0.290, 0.435), Vector2(0.449, 0.415), Vector2(0.633, 0.415), Vector2(0.781, 0.452)
]
const DEFAULT_ROTATIONS := [-0.785, -0.34, -0.11, 0.145, 0.52]

# Надетые кольца переживают смену сцены (магазин -> бой), пока игра запущена.
static var _kept: Array[int] = [0, 0, 0, 0, 0]

@export var hand_texture: Texture2D:     ## картинка руки
	set(v):
		hand_texture = v
		_refresh()
@export var hand_scale := 1.0:           ## размер руки (1 = как картинка)
	set(v):
		hand_scale = v
		_refresh()
@export var show_background := false:    ## серая подложка за рукой
	set(v):
		show_background = v
		_apply_background()

@export_group("Слоты колец")
@export var ring_size_ratio := 0.14:     ## размер кольца: доля ширины руки
	set(v):
		ring_size_ratio = v
		_layout_slots()
@export var ring_squash := 0.55:         ## 1 = круг, меньше = кольцо плотнее прилегает к пальцу
	set(v):
		ring_squash = v
		_redraw_slots()
@export var show_frames := true:         ## красные рамки слотов (видны только в редакторе)
	set(v):
		show_frames = v
		_redraw_slots()
@export var preview_rings := true:       ## кольца-образцы в слотах (видны только в редакторе)
	set(v):
		preview_rings = v
		_redraw_slots()

@export_group("Кольца")
@export var ring_names: Array[String] = ["Рубин", "Сапфир", "Изумруд"]
## Текст для плашки при наведении, по порядку колец. Можно в несколько строк.
@export_multiline var ring_descriptions: Array[String] = []
@export var ring_colors: Array[Color] = [Color(0.9, 0.15, 0.2), Color(0.2, 0.45, 0.95), Color(0.2, 0.8, 0.4)]
## Необязательно: свои картинки колец (по порядку), вид сверху, как кольцо лежит поперёк пальца.
@export var ring_textures: Array[Texture2D] = []

@export_group("Поведение")
@export var show_plate := true            ## своя плашка с информацией при наведении на кольцо
@export var keep_between_scenes := true   ## кольца не пропадают при смене/перезагрузке сцены

var equipped: Array[int] = [0, 0, 0, 0, 0]               ## 0 = слот пуст, иначе номер кольца (1..N)
var slot_pop: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]   ## анимация "кольцо надевается"

var _hovered := -1
var _plate: PanelContainer
var _plate_label: Label


func _ready() -> void:
	_apply_background()
	_refresh()
	if Engine.is_editor_hint():
		_setup_slots.call_deferred()   # в редакторе ждём, пока сцена откроется целиком
		return
	add_to_group("ring_window")
	if keep_between_scenes:
		equipped = _kept
	_setup_slots()
	_build_plate()


func _apply_background() -> void:
	if show_background:
		remove_theme_stylebox_override("panel")
	else:
		add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	queue_redraw()


func _refresh() -> void:
	if not is_node_ready():
		return
	var old_size := size
	var target: Vector2 = hand_texture.get_size() if hand_texture else Vector2(320, 360)
	custom_minimum_size = target
	size = target
	scale = Vector2.ONE * hand_scale   # слоты-дети масштабируются вместе с рукой
	# если поменялась картинка руки, слоты остаются на тех же долях картинки
	if old_size.x > 0.0 and old_size.y > 0.0 and not old_size.is_equal_approx(target):
		for i in SLOT_COUNT:
			var slot := _slot(i)
			if slot:
				var center := (slot.position + slot.size * 0.5) * target / old_size
				slot.position = center - slot.size * 0.5
	_layout_slots()
	queue_redraw()


func _draw() -> void:
	if hand_texture:
		draw_texture_rect(hand_texture, Rect2(Vector2.ZERO, size), false)


# ---------- Слоты ----------

func _slot(i: int) -> Control:
	return get_node_or_null("Slot%d" % (i + 1)) as Control


func _ring_box() -> float:
	return size.x * ring_size_ratio


func _setup_slots() -> void:
	var in_editor := Engine.is_editor_hint()
	var box := _ring_box()
	for i in SLOT_COUNT:
		var slot := _slot(i)
		if slot == null:
			slot = Control.new()
			slot.name = "Slot%d" % (i + 1)
			slot.size = Vector2(box, box)
			slot.position = DEFAULT_RATIOS[i] * size - slot.size * 0.5
			slot.rotation = DEFAULT_ROTATIONS[i]
			add_child(slot)
			if in_editor:
				# owner нужен, чтобы слот появился в дереве сцены и сохранился вместе с ней
				var root := get_tree().edited_scene_root
				if root and (root == self or root.is_ancestor_of(self)):
					slot.owner = root
		slot.mouse_filter = Control.MOUSE_FILTER_PASS
		if slot.draw.get_connections().is_empty():
			slot.draw.connect(_draw_slot.bind(slot, i))
		if not in_editor:
			slot.mouse_entered.connect(_on_slot_entered.bind(i))
			slot.mouse_exited.connect(_on_slot_exited.bind(i))
	_layout_slots()


## Размер слота = размер кольца. Центр слота при этом остаётся на месте.
func _layout_slots() -> void:
	if not is_node_ready():
		return
	var box := _ring_box()
	for i in SLOT_COUNT:
		var slot := _slot(i)
		if slot == null:
			continue
		var center := slot.position + slot.size * 0.5
		slot.size = Vector2(box, box)
		slot.pivot_offset = slot.size * 0.5
		slot.position = center - slot.size * 0.5
		slot.queue_redraw()


func _redraw_slots() -> void:
	if not is_node_ready():
		return
	for i in SLOT_COUNT:
		var slot := _slot(i)
		if slot:
			slot.queue_redraw()


# ---------- Рисование (каждый слот рисует своё кольцо сам, в своих координатах) ----------

func _draw_slot(slot: Control, i: int) -> void:
	var c := slot.size * 0.5
	var box := slot.size.x
	var in_editor := Engine.is_editor_hint()
	var idx := equipped[i]

	if idx != 0:
		# кольцо "падает" на палец: сверху и крупнее, потом встаёт на место
		var pop := slot_pop[i]
		var fall := Vector2(0.0, -size.y * 0.12 * pop).rotated(-slot.rotation)
		_draw_ring(slot, idx - 1, box, c + fall, 1.0 + 0.7 * pop, 1.0)
	elif in_editor and preview_rings and not ring_names.is_empty():
		_draw_ring(slot, i % ring_names.size(), box, c, 1.0, 0.75)

	if in_editor and show_frames:
		var half := Vector2(box, box * ring_squash) * 0.5
		slot.draw_rect(Rect2(c - half, half * 2.0), Color(1, 0, 0, 0.9), false, 2.0)
		slot.draw_string(ThemeDB.fallback_font, c + Vector2(-4.0, 5.0), str(i + 1),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)


func _draw_ring(slot: Control, ring_index: int, box: float, center: Vector2, k: float, alpha: float) -> void:
	if ring_index < ring_textures.size() and ring_textures[ring_index]:
		slot.draw_set_transform(center, 0.0, Vector2.ONE * k)
		slot.draw_texture_rect(ring_textures[ring_index],
				Rect2(Vector2(-box, -box) * 0.5, Vector2(box, box)), false, Color(1, 1, 1, alpha))
	else:
		var col: Color = ring_colors[ring_index] if ring_index < ring_colors.size() else Color.WHITE
		col.a = alpha
		# кольцо = приплюснутый круг, длинная сторона поперёк пальца
		slot.draw_set_transform(center, 0.0, Vector2(k, k * ring_squash))
		slot.draw_arc(Vector2.ZERO, box * 0.4, 0.0, TAU, 32, col, box * 0.16, true)
		slot.draw_arc(Vector2.ZERO, box * 0.4, 0.0, TAU, 32, col.lightened(0.4), box * 0.05, true)
	slot.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _process(delta: float) -> void:
	for i in SLOT_COUNT:
		if slot_pop[i] > 0.0:
			slot_pop[i] = move_toward(slot_pop[i], 0.0, delta * 2.5)
			var slot := _slot(i)
			if slot:
				slot.queue_redraw()
	if _plate and _plate.visible:
		_place_plate()


# ---------- Плашка при наведении ----------

func _build_plate() -> void:
	_plate = PanelContainer.new()
	_plate.name = "RingPlate"
	_plate.top_level = true          # не масштабируется вместе с рукой
	_plate.z_index = 100
	_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate.visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.12, 0.12, 0.95)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	_plate.add_theme_stylebox_override("panel", style)
	_plate_label = Label.new()
	_plate.add_child(_plate_label)
	add_child(_plate)


func _on_slot_entered(i: int) -> void:
	_hovered = i
	_update_plate()


func _on_slot_exited(i: int) -> void:
	if _hovered == i:
		_hovered = -1
		_update_plate()


func _update_plate() -> void:
	var on_ring := _hovered >= 0 and equipped[_hovered] != 0
	if on_ring:
		ring_hovered.emit(_hovered, equipped[_hovered] - 1)
	else:
		ring_unhovered.emit()
	if _plate == null:
		return
	_plate.visible = on_ring and show_plate
	if _plate.visible:
		_plate_label.text = get_ring_info(_hovered)
		_plate.reset_size()
		_place_plate()


func _place_plate() -> void:
	var screen := get_viewport_rect().size
	var p := get_viewport().get_mouse_position() + Vector2(18, 18)
	p.x = clampf(p.x, 4.0, maxf(4.0, screen.x - _plate.size.x - 4.0))
	p.y = clampf(p.y, 4.0, maxf(4.0, screen.y - _plate.size.y - 4.0))
	_plate.global_position = p


## Текст плашки для слота (0..4): название, описание, палец. "" если слот пуст.
func get_ring_info(slot: int) -> String:
	var ring := ring_in_slot(slot)
	if ring < 0:
		return ""
	var lines: Array[String] = [_ring_name(ring)]
	if ring < ring_descriptions.size() and ring_descriptions[ring] != "":
		lines.append(ring_descriptions[ring])
	lines.append("%s палец" % FINGERS[slot])
	return "\n".join(lines)


func _ring_name(ring_index: int) -> String:
	return ring_names[ring_index] if ring_index >= 0 and ring_index < ring_names.size() else "Кольцо"


# ---------- Кольца (вызывается из магазина) ----------

## Надевает кольцо (номер от 0: 0 = первое в Ring Names) в первый свободный слот
## или в указанный слот (0..4). Возвращает false, если места нет.
func equip_ring(ring_index: int, slot := -1) -> bool:
	if ring_index < 0 or ring_index >= ring_names.size():
		push_warning("RingWindow: нет кольца с номером %d (в Ring Names их %d)" % [ring_index, ring_names.size()])
		return false
	if slot < 0:
		slot = equipped.find(0)
	if slot < 0 or slot >= SLOT_COUNT or equipped[slot] != 0:
		return false
	equipped[slot] = ring_index + 1
	slot_pop[slot] = 1.0
	_changed()
	return true


## Снимает кольцо из слота (0..4). Возвращает номер кольца (от 0) или -1, если слот пуст.
func remove_ring(slot: int) -> int:
	if slot < 0 or slot >= SLOT_COUNT or equipped[slot] == 0:
		return -1
	var ring := equipped[slot] - 1
	equipped[slot] = 0
	slot_pop[slot] = 0.0
	_changed()
	return ring


## Снимает кольцо по его номеру (для продажи в магазине). false, если такого кольца на руке нет.
func remove_ring_by_index(ring_index: int) -> bool:
	return remove_ring(equipped.find(ring_index + 1)) != -1


## Какое кольцо в слоте: номер от 0 или -1, если пусто.
func ring_in_slot(slot: int) -> int:
	if slot < 0 or slot >= SLOT_COUNT:
		return -1
	return equipped[slot] - 1


func has_free_slot() -> bool:
	return equipped.has(0)


## Уже надето кольцо этого вида?
func has_ring(ring_index: int) -> bool:
	return equipped.has(ring_index + 1)


## Снять все кольца (новая игра).
func clear_rings() -> void:
	equipped.fill(0)
	slot_pop.fill(0.0)
	_changed()


## По каждому пальцу: имя кольца или "" если пусто.
func get_rings() -> Array:
	var result: Array = []
	for i in SLOT_COUNT:
		result.append("" if equipped[i] == 0 else _ring_name(equipped[i] - 1))
	return result


func _changed() -> void:
	_redraw_slots()
	if not Engine.is_editor_hint():
		_update_plate()
	rings_changed.emit(get_rings())
