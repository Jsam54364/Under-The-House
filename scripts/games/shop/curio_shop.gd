class_name CurioShop
extends GameMachine
## CURIOS & CHARMS: a vending cabinet with four charms on lit plinths.
##   Tap a charm          look at it up close and read what it does
##   Its BUY button       first press picks it, second press buys it (tickets)
##   REROLL button        new stock for tickets (each reroll this round costs one more)
## Stock is fresh every round. Bought charms go to the shelves under the reels' boards.

const MODEL := preload("res://assets/models/shop.glb")
const FONT := preload("res://assets/fonts/debtor_bold.ttf")
## Display charms are shown bigger than the ones on your shelves.
const DISPLAY_SCALE := 1.55

## Ask main to show a charm's card (and zoom in if `zoom`).
signal inspect_requested(id: StringName, node: Node3D, slot: int, zoom: bool)
signal bought(id: StringName)

var slots: Array[Node3D] = []
var tags: Array[Label3D] = []
var buy_buttons: Array[Node3D] = []
var reroll_button: Node3D
var reroll_tag: Label3D
var marquee_mat: ShaderMaterial
var bulb_lights: Array[OmniLight3D] = []
var selected := -1

var _nodes: Array = []          # per slot: Node3D or null
var _shown: Array[StringName] = []
var _time := 0.0


func _init() -> void:
	station = "Shop"
	display_name = "CURIOS & CHARMS"


func _ready() -> void:
	var model: Node3D = MODEL.instantiate()
	add_child(model)
	MaterialLib.apply(model)
	marquee_mat = MaterialLib.get_material("marquee_shop")
	for i in 4:
		var s := model.find_child("ShopSlot%d" % i, true, false) as Node3D
		s.scale = Vector3.ONE * DISPLAY_SCALE
		slots.append(s)
		_nodes.append(null)
		_shown.append(&"")
		var tag_m := model.find_child("PriceTag%d" % i, true, false) as Node3D
		var tag := _label(20)
		tag_m.add_child(tag)
		tags.append(tag)
		var b := model.find_child("BtnBuy%d" % i, true, false) as Node3D
		buy_buttons.append(b)
		var it := Interactable.wrap(b, StringName("buy%d" % i), station, "", _can_select.bind(i), 0.025)
		it.reason_fn = _buy_reason.bind(i)
		it.activated.connect(func(_it: Interactable) -> void: press_buy(i))
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.8, 0.55)
		light.light_energy = 0.35
		light.omni_range = 0.45
		light.position = s.position + Vector3(0, 0.35, 0.12)
		model.add_child(light)
		bulb_lights.append(light)
	reroll_button = model.find_child("BtnReroll", true, false) as Node3D
	var rit := Interactable.wrap(reroll_button, &"reroll", station, "", func() -> bool: return GameState.run_active and not busy, 0.025)
	rit.activated.connect(func(_it: Interactable) -> void: press_reroll())
	var rm := model.find_child("RerollTag", true, false) as Node3D
	reroll_tag = _label(20)
	rm.add_child(reroll_tag)
	var body := Interactable.wrap(model, &"goto", station, display_name, Callable(), 0.02, false, true)
	body.travel = true
	EventBus.shop_changed.connect(_sync)
	EventBus.tickets_changed.connect(func(_v, _d) -> void: _sync_tags())
	EventBus.charms_changed.connect(_sync_tags)
	_sync()


func _label(size: int) -> Label3D:
	var l := Label3D.new()
	l.font = FONT
	l.font_size = size
	l.pixel_size = 0.0016
	l.outline_size = 0
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	l.shaded = false
	l.double_sided = false
	l.position = Vector3(0, 0, 0.004)
	l.modulate = Color(1.0, 0.85, 0.4)
	return l


func status_text() -> String:
	return "TAP A CHARM TO READ IT  •  ITS BUTTON BUYS IT  •  REROLL FOR NEW STOCK"


func _can_select(i: int) -> bool:
	return GameState.run_active and not busy and i < GameState.shop_stock.size() and GameState.shop_stock[i] != &""


func _buy_reason(i: int) -> String:
	if i >= GameState.shop_stock.size() or GameState.shop_stock[i] == &"":
		return "SOLD OUT. REROLL OR COME BACK NEXT ROUND."
	return ""


## Rebuild the charm figures if the stock changed (new round, reroll, a sale).
func _sync() -> void:
	var stock := GameState.shop_stock
	var rerolled := false
	for i in slots.size():
		var id: StringName = stock[i] if i < stock.size() else &""
		if _shown[i] == id:
			continue
		rerolled = rerolled or _shown[i] != &""
		var old: Node3D = _nodes[i]
		if old != null and is_instance_valid(old) and not old.has_meta("sold"):
			CharmVisuals.vanish(old, false)
		_nodes[i] = null
		_shown[i] = id
		if id != &"":
			var n := CharmVisuals.make(id)
			slots[i].add_child(n)
			_nodes[i] = n
			var it := Interactable.wrap(n, StringName("look%d" % i), station, "", Callable(), 0.015)
			it.glint = true
			it.activated.connect(func(_it: Interactable) -> void: _select(i, true))
			CharmVisuals.pop_in(n, 0.08 * i + (0.25 if rerolled else 0.0))
	if selected >= 0 and (selected >= stock.size() or stock[selected] == &""):
		selected = -1
	_sync_tags()


func _sync_tags() -> void:
	for i in tags.size():
		var id: StringName = GameState.shop_stock[i] if i < GameState.shop_stock.size() else &""
		if id == &"":
			tags[i].text = "SOLD"
			tags[i].modulate = Color(0.5, 0.35, 0.2)
			continue
		var c := CharmSystem.get_charm(id)
		var price := CharmSystem.price_of(c)
		tags[i].text = "%d ¤" % price
		tags[i].modulate = c.rarity_color() if GameState.tickets >= price else Color(0.9, 0.3, 0.22)
	if reroll_tag:
		reroll_tag.text = "REROLL %d ¤" % GameState.reroll_cost()


func _select(i: int, zoom: bool) -> void:
	if i >= GameState.shop_stock.size() or GameState.shop_stock[i] == &"":
		return
	selected = i
	AudioManager.play("blip", 1.1, -8.0)
	inspect_requested.emit(GameState.shop_stock[i], _nodes[i], i, zoom)


func press_buy(i: int) -> void:
	_press(buy_buttons[i])
	if busy or not GameState.run_active:
		return
	if selected != i:
		_select(i, false)
		EventBus.tooltip.emit("PRESS AGAIN TO BUY")
		return
	var why := GameState.shop_block_reason(i)
	if why != "":
		AudioManager.play("thunk", 0.8, -6.0)
		EventBus.tooltip.emit(why)
		return
	var n: Node3D = _nodes[i]
	var c := GameState.shop_buy(i)
	if c == null:
		return
	selected = -1
	if n and is_instance_valid(n):
		n.set_meta("sold", true)
		_nodes[i] = null
		CharmVisuals.vanish(n)
	AudioManager.play("kaching", 1.3, -3.0)
	AudioManager.play_chain_bell(6, -6.0)
	AudioManager.haptic(40, 0.5)
	EventBus.tooltip.emit("BOUGHT %s" % c.display_name)
	bought.emit(c.id)
	if c.rarity >= CharmData.Rarity.RARE:
		EventBus.house_says.emit(["THAT WON'T SAVE YOU.", "PRETTY. USELESS.", "I SOLD THAT TO THE LAST ONE TOO."].pick_random(), &"annoyed")


func press_reroll() -> void:
	_press(reroll_button, true)
	if busy or not GameState.run_active:
		return
	if not GameState.shop_reroll():
		AudioManager.play("thunk", 0.8, -6.0)
		EventBus.tooltip.emit("REROLL COSTS %d ¤" % GameState.reroll_cost())
		return
	selected = -1
	AudioManager.play("reel_stop", 0.8, -2.0)
	AudioManager.play("tick", 1.2, -6.0)
	EventBus.tooltip.emit("NEW STOCK")


func _press(n: Node3D, facing := false) -> void:
	if n == null:
		return
	var base: Vector3 = n.get_meta("base_pos", n.position)
	n.set_meta("base_pos", base)
	var dir := -n.basis.y if not facing else -n.basis.y
	var t := create_tween()
	t.tween_property(n, "position", base + dir * 0.012, 0.05)
	t.tween_property(n, "position", base, 0.14)
	AudioManager.play("button", 1.0, -6.0)


func _process(delta: float) -> void:
	_time += delta
	var p := power()
	if marquee_mat:
		marquee_mat.set_shader_parameter("glow_pulse", (0.1 * sin(_time * 1.7)) * p + (p - 1.0))
	for i in bulb_lights.size():
		var lit := i < GameState.shop_stock.size() and GameState.shop_stock[i] != &""
		var target := (0.35 + (0.25 * (0.5 + 0.5 * sin(_time * 6.0)) if i == selected else 0.0)) * p if lit else 0.04 * p
		bulb_lights[i].light_energy = lerpf(bulb_lights[i].light_energy, target, minf(1.0, delta * 8.0))
	# The selected charm turns slowly on its plinth so you can see it.
	for i in _nodes.size():
		var n: Node3D = _nodes[i]
		if n == null or not is_instance_valid(n):
			continue
		var want := sin(_time * 1.5) * 0.6 if i == selected else 0.0
		n.rotation.y = lerpf(n.rotation.y, want, minf(1.0, delta * 4.0))
