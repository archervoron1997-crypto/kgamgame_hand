@tool
extends Panel
## Рука с кольцами. Узел типа Panel.
## Кольца надеваются сами после покупки в магазине (equip_ring) и снимаются при продаже (remove_ring).
## Один слот = одно кольцо. Слоты привязаны к пальцам по ДОЛЯМ картинки руки, поэтому кольца
## всегда остаются на своих пальцах: руку можно двигать, увеличивать и уменьшать.
##
## Двигать руку: тащи узел RingWindow мышкой в 2D-режиме (или меняй Position в инспекторе).
## Размер руки: Hand Scale (1 = как картинка, 0.5 = вдвое меньше).

signal rings_changed(rings: Array)   ## 5 элементов: имя кольца или "" если слот пуст

const FINGERS := ["Большой", "Указательный", "Средний", "Безымянный", "Мизинец"]

@export var hand_texture: Texture2D:     ## ТВОЯ картинка руки (большой палец слева)
	set(v):
		hand_texture = v
		_refresh()
@export var hand_scale := 1.0:           ## размер руки
	set(v):
		hand_scale = v
		_refresh()
@export var window_size := Vector2.ZERO: ## (0, 0) = размер берётся по картинке и Hand Scale. Если задать, руку растянет под этот размер
	set(v):
		window_size = v
		_refresh()
@export var show_background := false:    ## серая подложка за рукой
	set(v):
		show_background = v
		_apply_background()

@export_group("Слоты колец")
## Центры 5 слотов в ДОЛЯХ окна: (0, 0) = левый верхний угол, (1, 1) = правый нижний.
## Порядок: большой, указательный, средний, безымянный, мизинец. Подобрано под твою руку handringpng.
@export var slot_ratios: PackedVector2Array = PackedVector2Array([
	Vector2(0.170, 0.605), Vector2(0.290, 0.435), Vector2(0.449, 0.415), Vector2(0.633, 0.415), Vector2(0.781, 0.452)
]):
	set(v):
		slot_ratios = v
		_refresh()
## Поворот каждого кольца в радианах, чтобы оно охватывало палец поперёк.
@export var slot_rotations: PackedFloat32Array = PackedFloat32Array([-0.785, -0.34, -0.11, 0.145, 0.52]):
	set(v):
		slot_rotations = v
		queue_redraw()
@export var ring_size_ratio := 0.14:        ## размер кольца: доля ширины руки
	set(v):
		ring_size_ratio = v
		_refresh()
@export var ring_squash := 0.55:            ## 1 = круг, меньше = кольцо плотнее прилегает к пальцу
	set(v):
		ring_squash = v
		queue_redraw()
@export var show_frames := true:            ## красные рамки слотов: выключи, когда всё стоит на местах
	set(v):
		show_frames = v
		queue_redraw()

@export_group("Кольца")
@export var ring_names: Array[String] = ["Рубин", "Сапфир", "Изумруд"]
@export var ring_colors: Array[Color] = [Color(0.9, 0.15, 0.2), Color(0.2, 0.45, 0.95), Color(0.2, 0.8, 0.4)]
## Необязательно: свои картинки колец (по порядку), рисуй вид сверху, как кольцо лежит поперёк пальца.
@export var ring_textures: Array[Texture2D] = []

var equipped: Array[int] = [0, 0, 0, 0, 0]               ## 0 = слот пуст, иначе номер кольца (1..N)
var slot_pop: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]   ## анимация "кольцо надевается"
var buttons: Array[Button] = []                          ## невидимые кнопки, нужны только ради подсказки при наведении


func _ready() -> void:
	_apply_background()
	if not Engine.is_editor_hint():
		for i in 5:
			var b := Button.new()
			b.flat = true
			b.focus_mode = Control.FOCUS_NONE
			add_child(b)
			buttons.append(b)
	_refresh()


func _apply_background() -> void:
	if show_background:
		remove_theme_stylebox_override("panel")
	else:
		add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	queue_redraw()


func _refresh() -> void:
	if not is_node_ready():
		return
	var target := window_size
	if target == Vector2.ZERO:
		target = (hand_texture.get_size() if hand_texture else Vector2(320, 360)) * hand_scale
	custom_minimum_size = target
	size = target

	var box := _ring_box()
	for i in buttons.size():
		buttons[i].size = Vector2(box, box)
		buttons[i].position = _slot_px(i) - Vector2(box, box) * 0.5
	_update_tooltips()
	queue_redraw()


# ---------- Слоты ----------

func _ring_box() -> float:
	return size.x * ring_size_ratio


func _slot_px(i: int) -> Vector2:
	if i < slot_ratios.size():
		return slot_ratios[i] * size
	return Vector2.ZERO


func _slot_rot(i: int) -> float:
	return slot_rotations[i] if i < slot_rotations.size() else 0.0


# ---------- Рисование ----------

func _draw() -> void:
	if hand_texture:
		draw_texture_rect(hand_texture, Rect2(Vector2.ZERO, size), false)

	var font := ThemeDB.fallback_font
	var box := _ring_box()
	var half := Vector2(box, box * ring_squash) * 0.5

	for i in 5:
		var c := _slot_px(i)
		var rot := _slot_rot(i)
		var idx := equipped[i]

		if idx != 0:
			# кольцо "падает" на палец: сверху и крупнее, потом встаёт на место
			var pop := slot_pop[i]
			var t := Transform2D(rot, c + Vector2(0.0, -size.y * 0.12 * pop))
			t = t.scaled_local(Vector2.ONE * (1.0 + 0.7 * pop))
			_draw_ring(idx - 1, box, t)

		if show_frames:
			draw_set_transform(c, rot, Vector2.ONE)
			var frame := Rect2(-half, half * 2.0)
			if idx == 0:
				draw_rect(frame, Color(1, 0, 0, 0.25), true)
			draw_rect(frame, Color(1, 0, 0, 0.9), false, 2.0)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			draw_string(font, c + Vector2(-4.0, 5.0), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)


func _draw_ring(ring_index: int, box: float, t: Transform2D) -> void:
	if ring_index < ring_textures.size() and ring_textures[ring_index]:
		draw_set_transform_matrix(t)
		draw_texture_rect(ring_textures[ring_index], Rect2(Vector2(-box, -box) * 0.5, Vector2(box, box)), false)
	else:
		var col := ring_colors[ring_index] if ring_index < ring_colors.size() else Color.WHITE
		# кольцо = приплюснутый круг, длинная сторона поперёк пальца
		draw_set_transform_matrix(t.scaled_local(Vector2(1.0, ring_squash)))
		draw_arc(Vector2.ZERO, box * 0.4, 0.0, TAU, 32, col, box * 0.16, true)
		draw_arc(Vector2.ZERO, box * 0.4, 0.0, TAU, 32, col.lightened(0.4), box * 0.05, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _process(delta: float) -> void:
	var moving := false
	for i in 5:
		if slot_pop[i] > 0.0:
			slot_pop[i] = move_toward(slot_pop[i], 0.0, delta * 2.5)
			moving = true
	if moving:
		queue_redraw()


# ---------- Кольца (вызывается из магазина) ----------

## Надевает кольцо (номер от 0: 0 = первое в Ring Names) в первый свободный слот.
## Возвращает false, если свободных слотов нет.
func equip_ring(ring_index: int) -> bool:
	if ring_index < 0 or ring_index >= ring_names.size():
		return false
	for i in 5:
		if equipped[i] == 0:
			equipped[i] = ring_index + 1
			slot_pop[i] = 1.0
			_update_tooltips()
			queue_redraw()
			rings_changed.emit(get_rings())
			return true
	return false


## Снимает кольцо из слота (0..4). Возвращает номер кольца (от 0) или -1, если слот пуст.
func remove_ring(slot: int) -> int:
	if slot < 0 or slot > 4 or equipped[slot] == 0:
		return -1
	var ring := equipped[slot] - 1
	equipped[slot] = 0
	slot_pop[slot] = 0.0
	_update_tooltips()
	queue_redraw()
	rings_changed.emit(get_rings())
	return ring


## Какое кольцо в слоте: номер от 0 или -1, если пусто.
func ring_in_slot(slot: int) -> int:
	if slot < 0 or slot > 4:
		return -1
	return equipped[slot] - 1


func has_free_slot() -> bool:
	return equipped.has(0)


## Уже надето кольцо этого вида?
func has_ring(ring_index: int) -> bool:
	return equipped.has(ring_index + 1)


## Снять все кольца (новая игра).
func clear_rings() -> void:
	equipped = [0, 0, 0, 0, 0]
	slot_pop = [0.0, 0.0, 0.0, 0.0, 0.0]
	_update_tooltips()
	queue_redraw()
	rings_changed.emit(get_rings())


## По каждому пальцу: имя кольца или "" если пусто.
func get_rings() -> Array:
	var result: Array = []
	for i in 5:
		result.append("" if equipped[i] == 0 else ring_names[equipped[i] - 1])
	return result


func _update_tooltips() -> void:
	for i in buttons.size():
		var ring := "пусто" if equipped[i] == 0 else ring_names[equipped[i] - 1]
		buttons[i].tooltip_text = "%s палец: %s" % [FINGERS[i], ring]
