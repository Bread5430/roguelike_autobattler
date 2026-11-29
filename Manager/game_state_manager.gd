# MainGame.gd
extends Node

enum GameState {
	MAP_EXPLORATION,
	BATTLE_PREPARATION,
	BATTLE_ACTIVE,
	BATTLE_COMPLETE,
	CAMPAIGN_COMPLETE
}




@onready var battle_manager = $BattleManager
@onready var generic_worker_pool: GenericWorkerPool = $GenericWorkerPool
@onready var viewport = $Viewport
@onready var gui = $UICanvas/Gui
@onready var pause_menu = $UICanvas/PauseMenu
@onready var loss_screen = $UICanvas/LossScreen
@onready var map_generator = $MapManager
@onready var player_health: PlayerHealthManager = $PlayerHealthManager
@onready var bandwidth: BandwidthManager = $BandwidthManager
@onready var shop_control: ShopControl = $ShopControl
@onready var rest_control: RestControl = $RestControl
@onready var random_event_control: RandomEventControl = $RandomEventControl
@onready var quest_control: QuestControl = $QuestControl

var current_state: GameState = GameState.MAP_EXPLORATION
var current_battle_node: MapNode
var run_gold: int = 0
var run_components: int = 0
const BANDWIDTH_UPGRADE_COST: int = 2
const BANDWIDTH_UPGRADE_AMOUNT: int = 10
const FORTRESS_UPGRADE_PCT: int = 10
const SPELL_POWER_UPGRADE_PCT: int = 10
const UNIT_HP_UPGRADE_PCT: int = 10
const UNIT_DMG_UPGRADE_PCT: int = 10
const DEFAULT_SPELL_SLOTS: int = 5
const SPELL_SLOTS_UPGRADE_AMOUNT: int = 1

@export var fortress_upgrade_cost: int = 2
@export var spell_power_upgrade_cost: int = 2
@export var spell_slots_upgrade_cost: int = 2
@export var unit_hp_upgrade_cost: int = 2
@export var unit_dmg_upgrade_cost: int = 2

var fortress_bonus_pct: int = 0
var spell_power_bonus_pct: int = 0
var friendly_hp_bonus_pct: int = 0
var friendly_dmg_bonus_pct: int = 0
var max_spell_slots: int = DEFAULT_SPELL_SLOTS

var shop_visit_active: bool = false
var rest_visit_active: bool = false
var event_visit_active: bool = false
var encounter_visit_active: bool = false
var _pending_after_encounter: String = "" ## "", "shop", "rest", "event", "map"

const MAIN_MENU_SCENE := "res://UI/Menus/MainMenu.tscn"

signal run_currency_changed(gold: int, components: int)

# =============================================================================
# INITIALIZATION AND SETUP
# =============================================================================

func _ready():
	# Connect signals
	connect_systems()
	
	#Sync all children to post ready state
	post_ready()
	
func post_ready():
	if shop_control:
		shop_control.setup(self)
	if rest_control:
		rest_control.setup(self)
	if random_event_control:
		random_event_control.setup(self)
	if quest_control:
		quest_control.setup(self)
	for i in get_children():
		if i.has_method("post_ready"):
			i.post_ready()

	if pause_menu:
		pause_menu.setup(self, gui)
	if loss_screen:
		loss_screen.setup(self)

	if SaveManager.pending_load:
		SaveManager.pending_load = false
		load_campaign_progress(SaveManager.load_run())
	elif SaveManager.pending_new_run:
		SaveManager.pending_new_run = false
		start_new_campaign()

func connect_systems():
	gui.preperation_ended.connect(_end_prep_phase)
	battle_manager.battle_ended.connect(_on_battle_ended)
	battle_manager.factory_destroyed.connect(_on_factory_destroyed)
	battle_manager.friendly_unit_died.connect(_on_friendly_unit_died)
	map_generator.selected_node.connect(_on_map_node_selected)

func change_state(new_state: GameState):
	"""Change the current game state"""
	var old_state = current_state
	current_state = new_state
	
	print("State changed: %s -> %s" % [GameState.keys()[old_state], GameState.keys()[new_state]])
	
	# Handle state-specific logic
	match new_state:
		GameState.MAP_EXPLORATION:
			enable_map_interaction()
		GameState.BATTLE_PREPARATION:
			prepare_battle()
		GameState.BATTLE_ACTIVE:
			start_battle_sequence()
		GameState.BATTLE_COMPLETE:
			handle_battle_completion()
		GameState.CAMPAIGN_COMPLETE:
			handle_campaign_completion()

# =============================================================================
# MAP EXPLORATION STATE
# =============================================================================

func enable_map_interaction():
	"""Enable map interaction and disable battle systems"""

	gui.enter_map_exploration()

	map_generator.set_process_input(true)
	map_generator.show()
	
	battle_manager.set_process(false)
	battle_manager.hide()
	
	# Center camera on map (player/current node) and reset zoom so the view is correct after combat
	var center : Vector2 = map_generator.get_camera_center_position()
	viewport.center_on(center)
	viewport.reset_zoom()
	
	print("Map exploration enabled. Available nodes: %d" % map_generator.get_available_nodes().size())


func _notify_map_node_completed() -> void:
	map_generator.on_map_node_completed()

func _on_map_node_selected(node: MapNode):
	"""Handle when player selects a map node"""
	if current_state != GameState.MAP_EXPLORATION:
		return
	
	if node.completed:
		print("Node %d has already been visited." % node.id)
		return

	if shop_visit_active:
		if node == current_battle_node:
			return
		_leave_shop_visit_for_node(node)
		return

	if rest_visit_active:
		if node == current_battle_node:
			return
		_leave_rest_visit_for_node(node)
		return

	if event_visit_active or encounter_visit_active:
		return

	current_battle_node = node
	_route_map_node(node)


func _leave_shop_visit_for_node(next_node: MapNode) -> void:
	gui.close_shop()
	end_shop_visit()
	current_battle_node = next_node
	_route_map_node(next_node)


func _leave_rest_visit_for_node(next_node: MapNode) -> void:
	gui.close_rest()
	end_rest_visit()
	current_battle_node = next_node
	_route_map_node(next_node)

func leave_shop_visit() -> void:
	gui.close_shop()
	end_shop_visit()
	current_battle_node = null

func leave_rest_visit() -> void:
	gui.close_rest()
	end_rest_visit()
	current_battle_node = null

func _route_map_node(node: MapNode) -> void:
	match node.content_type:
		MapNode.ContentType.BATTLE, MapNode.ContentType.BLOCKADE:
			change_state(GameState.BATTLE_PREPARATION)
		MapNode.ContentType.RANDOM_EVENT:
			_enter_random_event_node(node)
		MapNode.ContentType.REPAIR_SITE:
			_enter_repair_site_node(node)
		MapNode.ContentType.SHOP:
			_enter_shop_node(node)
		_:
			push_warning("Unknown map node content type at node %d" % node.id)
			change_state(GameState.BATTLE_PREPARATION)

func _enter_random_event_node(_node: MapNode) -> void:
	open_event_visit()


func open_event_visit() -> void:
	if quest_control and quest_control.should_trigger_on_visit(current_battle_node):
		_open_quest_encounter("event")
		return
	event_visit_active = true
	var payload = random_event_control.build_event_payload(current_battle_node)
	gui.open_random_event(payload)


func end_event_visit() -> void:
	if current_battle_node:
		map_generator.complete_map_node(current_battle_node)
		_notify_map_node_completed()
	event_visit_active = false
	current_battle_node = null
	gui.close_random_event()
	change_state(GameState.MAP_EXPLORATION)

func _enter_repair_site_node(_node: MapNode) -> void:
	open_rest_visit()


func open_rest_visit() -> void:
	if quest_control and quest_control.should_trigger_on_visit(current_battle_node):
		_open_quest_encounter("rest")
		return
	rest_visit_active = true
	var offers = rest_control.generate_offers()
	gui.open_rest(offers)


func end_rest_visit() -> void:
	if current_battle_node:
		map_generator.complete_map_node(current_battle_node)
		_notify_map_node_completed()
	rest_visit_active = false

func _enter_shop_node(_node: MapNode) -> void:
	open_shop_visit()


func open_shop_visit() -> void:
	if quest_control and quest_control.should_trigger_on_visit(current_battle_node):
		_open_quest_encounter("shop")
		return
	shop_visit_active = true
	var stock = shop_control.generate_stock()
	gui.open_shop(stock)


func end_shop_visit() -> void:
	if current_battle_node:
		map_generator.complete_map_node(current_battle_node)
		_notify_map_node_completed()
	shop_visit_active = false


func _open_quest_encounter(continue_as: String) -> void:
	if current_battle_node == null or quest_control == null:
		return
	var payload = quest_control.build_encounter_payload(current_battle_node)
	if payload.is_empty():
		quest_control.complete_mark(current_battle_node)
		_continue_after_encounter(continue_as)
		return
	_pending_after_encounter = continue_as
	encounter_visit_active = true
	event_visit_active = true
	gui.open_random_event(payload)


func end_quest_encounter_visit() -> void:
	var continue_as = _pending_after_encounter
	_pending_after_encounter = ""
	encounter_visit_active = false
	event_visit_active = false
	var marked_node = current_battle_node
	if quest_control and marked_node:
		quest_control.complete_mark(marked_node)
	gui.close_random_event()
	_continue_after_encounter(continue_as)


func _continue_after_encounter(continue_as: String) -> void:
	match continue_as:
		"shop":
			shop_visit_active = true
			var stock = shop_control.generate_stock()
			gui.open_shop(stock)
		"rest":
			rest_visit_active = true
			var offers = rest_control.generate_offers()
			gui.open_rest(offers)
		"event":
			event_visit_active = true
			var payload = random_event_control.build_event_payload(current_battle_node)
			gui.open_random_event(payload)
		"map":
			var is_campaign_end = current_battle_node != null and current_battle_node.node_type == "end"
			current_battle_node = null
			if is_campaign_end:
				change_state(GameState.CAMPAIGN_COMPLETE)
			else:
				change_state(GameState.MAP_EXPLORATION)
		_:
			change_state(GameState.MAP_EXPLORATION)

func _complete_special_node_visit(_node: MapNode) -> void:
	map_generator.complete_current_battle()
	current_battle_node = null
	change_state(GameState.MAP_EXPLORATION)

# =============================================================================
# BATTLE PREPARATION STATE
# =============================================================================

func prepare_battle():
	"""Prepare for battle at the selected node"""
	if not current_battle_node:
		push_error("No battle node selected")
		return
	
	print("Preparing battle at node %d (Stage: %d, Difficulty: %s)" % 
		  [current_battle_node.id, current_battle_node.stage, current_battle_node.difficulty])
	
	viewport.enable_zoom()
	
	# Setup battle environment
	setup_battle_environment()
	

func setup_battle_environment():
	"""Setup the battle environment for the current node"""
	battle_manager.show()
	battle_manager.set_process(true)
	
	# Clear any existing units
	battle_manager.clear_battlefield()
	
	# Setup battle-specific parameters based on node
	var is_blockade := current_battle_node.content_type == MapNode.ContentType.BLOCKADE
	var is_chaser_pressured_exit := (
		current_battle_node.node_type == "end"
		and current_battle_node.chaser_blockaded
	)
	battle_manager.setup_battle({
		"stage": current_battle_node.stage,
		"difficulty": _resolve_battle_difficulty(current_battle_node),
		"node_type": current_battle_node.node_type,
		"is_blockade": is_blockade,
		"is_chaser_pressured_exit": is_chaser_pressured_exit,
	})
	_begin_prep_bandwidth()
	
	print("stage " + str(current_battle_node.stage) + 
		" difficulty " + _resolve_battle_difficulty(current_battle_node) +
		" node_type "+ current_battle_node.node_type)
	
	gui.start_prep_phase()

	# Hide map during battle
	map_generator.hide()
	map_generator.set_process_input(false)

func _begin_prep_bandwidth() -> void:
	if bandwidth == null:
		return
	bandwidth.begin_prep()
	gui.refresh_bandwidth()


# TODO: relic — scale player bandwidth from enemy bandwidth total.
func _sum_enemy_bandwidth_on_board() -> int:
	var total = 0
	var unit_parent = battle_manager.get_node("Unit_Parent")
	for child in unit_parent.get_children():
		if child is Base_Unit and not (child as Base_Unit).faction:
			total += (child as Base_Unit).bandwidth_cost
	return total

func _end_prep_phase():
	# Create breif countdown to 
	await get_tree().create_timer(1.0).timeout
	change_state(GameState.BATTLE_ACTIVE)


# =============================================================================
# BATTLE ACTIVE STATE
# =============================================================================

func start_battle_sequence():
	"""Start the actual battle"""
	print("Battle started at node %d" % current_battle_node.id)
	if player_health:
		player_health.snapshot_health_for_battle()
	if bandwidth:
		bandwidth.on_combat_start()
		gui.refresh_bandwidth()
	battle_manager.start_battle()
	if gui:
		gui.show_battle_speed_bar()
	# The battle will run until _on_battle_ended is called

func _settle_bandwidth() -> void:
	if bandwidth:
		bandwidth.settle_battle()
	gui.refresh_bandwidth()


func _on_friendly_unit_died(unit: Base_Unit) -> void:
	if bandwidth == null or current_state != GameState.BATTLE_ACTIVE:
		return
	var breakpoint_hp = bandwidth.on_friendly_unit_died(unit.bandwidth_cost)
	gui.refresh_bandwidth()
	_apply_bandwidth_breakpoint_damage(breakpoint_hp)


func _apply_bandwidth_breakpoint_damage(amount: int) -> void:
	if amount <= 0:
		return
	var factory = null
	if battle_manager and battle_manager.has_method("get_living_factory"):
		factory = battle_manager.get_living_factory()
	if factory != null:
		factory.take_damage(amount, false)
		return
	if player_health:
		player_health.apply_damage(amount)

func _on_battle_ended(victory: bool):
	"""Handle battle completion from battle manager"""
	print("Battle ended. Victory: %s" % victory)
	
	_settle_bandwidth()
	
	# Store battle result
	current_battle_node.completed = victory
	
	if victory:
		change_state(GameState.BATTLE_COMPLETE)
	else:
		# Handle defeat - could retry, return to map, etc.
		handle_battle_defeat()
		
	battle_manager.clear_battlefield()

func handle_battle_defeat():
	"""Handle what happens when player loses a battle"""
	print("Battle defeat")
	
	# return to map
	change_state(GameState.MAP_EXPLORATION)


func _on_factory_destroyed() -> void:
	_settle_bandwidth()
	handle_game_over()


func handle_game_over() -> void:
	get_tree().paused = true
	if loss_screen:
		loss_screen.open()


func return_to_main_menu() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)


func save_and_exit_to_menu() -> void:
	SaveManager.save_run(save_campaign_progress())
	return_to_main_menu()

# =============================================================================
# BATTLE COMPLETE STATE
# =============================================================================

func handle_battle_completion():
	"""Handle successful battle completion"""
	if not current_battle_node:
		return
	
	print("Battle completed successfully at node %d" % current_battle_node.id)
	
	# Mark node as completed
	map_generator.complete_current_battle()
	_notify_map_node_completed()
	
	var is_campaign_end = current_battle_node.node_type == "end"
	var reward_payload = calculate_battle_rewards()
	print("Battle rewards: %s" % str(reward_payload))
	await gui.show_battle_rewards(reward_payload)
	
	if quest_control and quest_control.should_trigger_after_battle(current_battle_node):
		_open_quest_encounter("map")
		return
	
	current_battle_node = null
	
	if is_campaign_end:
		change_state(GameState.CAMPAIGN_COMPLETE)
	else:
		change_state(GameState.MAP_EXPLORATION)

func add_gold(amount: int) -> void:
	if amount <= 0:
		return
	run_gold += amount
	print("Gold gained: +%d (total: %d)" % [amount, run_gold])
	_emit_run_currency_changed()


func spend_gold(amount: int) -> bool:
	if amount <= 0:
		return true
	if run_gold < amount:
		return false
	run_gold -= amount
	print("Gold spent: -%d (total: %d)" % [amount, run_gold])
	_emit_run_currency_changed()
	return true


func add_components(amount: int) -> void:
	if amount <= 0:
		return
	run_components += amount
	print("Components gained: +%d (total: %d)" % [amount, run_components])
	_emit_run_currency_changed()


func spend_components(amount: int) -> bool:
	if amount <= 0:
		return true
	if run_components < amount:
		return false
	run_components -= amount
	print("Components spent: -%d (total: %d)" % [amount, run_components])
	_emit_run_currency_changed()
	return true


func try_upgrade_bandwidth() -> bool:
	if bandwidth == null:
		return false
	if not spend_components(BANDWIDTH_UPGRADE_COST):
		return false
	bandwidth.increase_max(BANDWIDTH_UPGRADE_AMOUNT)
	return true


func scale_stat(base: int, pct: int) -> int:
	return maxi(1, int(round(float(base) * (1.0 + float(pct) / 100.0))))


func try_upgrade_fortress() -> bool:
	if not spend_components(fortress_upgrade_cost):
		return false
	fortress_bonus_pct += FORTRESS_UPGRADE_PCT
	if player_health:
		player_health.set_max_health_from_base(PlayerHealthManager.BASE_MAX_HEALTH, fortress_bonus_pct)
	return true


func try_upgrade_spell_power() -> bool:
	if not spend_components(spell_power_upgrade_cost):
		return false
	spell_power_bonus_pct += SPELL_POWER_UPGRADE_PCT
	apply_spell_power_upgrade()
	return true


func apply_spell_power_upgrade() -> void:
	# TODO: apply spell_power_bonus_pct to spell effects
	pass


func try_upgrade_spell_slots() -> bool:
	if not spend_components(spell_slots_upgrade_cost):
		return false
	max_spell_slots += SPELL_SLOTS_UPGRADE_AMOUNT
	_apply_spell_slot_count()
	return true


func _apply_spell_slot_count() -> void:
	if gui == null or gui.spell_bar == null:
		return
	gui.spell_bar.set_slot_count(max_spell_slots)


func try_upgrade_unit_hp() -> bool:
	if not spend_components(unit_hp_upgrade_cost):
		return false
	friendly_hp_bonus_pct += UNIT_HP_UPGRADE_PCT
	return true


func try_upgrade_unit_dmg() -> bool:
	if not spend_components(unit_dmg_upgrade_cost):
		return false
	friendly_dmg_bonus_pct += UNIT_DMG_UPGRADE_PCT
	return true


func apply_friendly_spawn_modifiers(unit: Base_Unit) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	if not unit.faction or unit is FactoryUnit:
		return
	if friendly_hp_bonus_pct > 0:
		unit.max_hp = scale_stat(unit.max_hp, friendly_hp_bonus_pct)
		unit.curr_hp = unit.max_hp
	if friendly_dmg_bonus_pct > 0:
		unit.base_damage = scale_stat(unit.base_damage, friendly_dmg_bonus_pct)


func apply_fortress_spawn_modifiers(unit: Base_Unit) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	if fortress_bonus_pct <= 0:
		return
	unit.max_hp = scale_stat(unit.max_hp, fortress_bonus_pct)
	unit.base_damage = scale_stat(unit.base_damage, fortress_bonus_pct)


func try_duplicate_unit(item_id: String, inventory: Inventory, components_cost: int, scrap_cost: int) -> bool:
	if inventory == null or item_id.is_empty():
		return false
	if run_components < components_cost or run_gold < scrap_cost:
		return false
	if inventory.get_slot_to_add(item_id) == null:
		return false
	if not spend_components(components_cost):
		return false
	if not spend_gold(scrap_cost):
		add_components(components_cost)
		return false
	inventory.add_item(item_id, 1)
	return true


func _emit_run_currency_changed() -> void:
	run_currency_changed.emit(run_gold, run_components)

func award_battle_rewards():
	"""Deprecated: rewards are applied interactively via battle rewards UI."""
	pass

func calculate_battle_rewards() -> Dictionary:
	"""Calculate rewards based on node difficulty and performance."""
	var is_blockade := current_battle_node.content_type == MapNode.ContentType.BLOCKADE
	var gold_amount := 100
	
	match _resolve_battle_difficulty(current_battle_node):
		"light":
			gold_amount = int(gold_amount * 1)
		"medium":
			gold_amount = int(gold_amount * 1.5)
		"heavy":
			gold_amount = int(gold_amount * 2)
	
	gold_amount += current_battle_node.stage * 10
	if is_blockade:
		gold_amount = int(gold_amount * 1.5)
	
	var entries: Array = [
		{
			"id": "gold",
			"kind": "instant",
			"label": "Collect scrap (+%d)" % gold_amount,
			"gold": gold_amount,
			"claimed": false
		},
	]
	if not is_blockade:
		var unit_options := _pick_random_unit_reward_options(3)
		entries.append({
			"id": "unit_pick",
			"kind": "unit_choice",
			"label": "Recruit a unit",
			"options": unit_options,
			"claimed": false
		})
	
	if bandwidth:
		var bonus := bandwidth.get_bonus_gold()
		if bonus > 0:
			entries.append({
				"id": "scrap_bonus",
				"kind": "instant",
				"label": "Collect scrap surplus (+%d)" % bonus,
				"gold": bonus,
				"claimed": false
			})
	
	return {"entries": entries}


func _resolve_battle_difficulty(node: MapNode) -> String:
	if node != null and not node.special_mark.is_empty():
		var override_diff = str(node.special_mark.get("difficulty_override", "")).strip_edges()
		if not override_diff.is_empty():
			return override_diff
	var base = node.difficulty
	if node.content_type == MapNode.ContentType.BLOCKADE:
		match base:
			"light":
				return "medium"
			"medium", "heavy":
				return "heavy"
	if node.node_type == "end" and node.chaser_blockaded:
		# TODO: Replace exit with a dedicated boss fight; make boss harder when blockaded.
		return "heavy"
	return base


func _get_unit_reward_pool() -> Array[String]:
	var pool: Array[String] = []
	for map_item in ITEM_NAME.unit_role_map:
		var item_id: String = map_item[1]
		var scene: PackedScene = ITEM_NAME.item_lookup(item_id)
		if scene == null:
			continue
		var path := scene.resource_path
		if "Spells/" in path:
			continue
		var probe = scene.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED)
		if probe is Unit_Card and (probe as Unit_Card).enemy_formation_only:
			probe.queue_free()
			continue
		if probe:
			probe.queue_free()
		pool.append(item_id)
	return pool

func _pick_random_unit_reward_options(count: int) -> Array[String]:
	var pool := _get_unit_reward_pool()
	if pool.is_empty():
		return []
	var shuffled := pool.duplicate()
	shuffled.shuffle()
	var options: Array[String] = []
	for i in mini(count, shuffled.size()):
		options.append(shuffled[i])
	while options.size() < count and not pool.is_empty():
		options.append(pool[options.size() % pool.size()])
	return options

# =============================================================================
# CAMPAIGN COMPLETE STATE
# =============================================================================

func handle_campaign_completion():
	"""Handle campaign completion"""
	print("=== CAMPAIGN COMPLETED ===")
	
	# Show victory screen, unlock new campaigns, etc.
	show_campaign_victory()

func show_campaign_victory():
	"""Show campaign victory screen"""
	print("Showing campaign victory screen")
	# TODO: Implement your victory screen UI here


# =============================================================================
# PUBLIC INTERFACE
# =============================================================================

func start_new_campaign():
	"""Start a new campaign"""
	print("Starting new campaign")
	
	# Reset systems
	current_battle_node = null
	run_gold = 0
	run_components = 0
	fortress_bonus_pct = 0
	spell_power_bonus_pct = 0
	friendly_hp_bonus_pct = 0
	friendly_dmg_bonus_pct = 0
	max_spell_slots = DEFAULT_SPELL_SLOTS
	shop_visit_active = false
	rest_visit_active = false
	event_visit_active = false
	encounter_visit_active = false
	_pending_after_encounter = ""
	_emit_run_currency_changed()
	if quest_control:
		quest_control.reset_run_state()
	if gui:
		gui.close_shop()
		gui.close_rest()
		gui.close_random_event()
	if player_health:
		player_health.reset_for_new_campaign()
	if bandwidth:
		bandwidth.reset()
	_apply_spell_slot_count()
	UnitUpgradeRegistry.reset_for_new_campaign()
	
	# Generate new map
	if map_generator:
		map_generator.regenerate_map()
	
	change_state(GameState.MAP_EXPLORATION)

func save_campaign_progress() -> Dictionary:
	"""Save current campaign progress"""
	var save_data = {
		"current_state": int(current_state),
		"current_battle_node_id": current_battle_node.id if current_battle_node else -1,
		"run_gold": run_gold,
		"run_components": run_components,
		"max_bandwidth": bandwidth.max_bandwidth if bandwidth else BandwidthManager.DEFAULT_MAX_BANDWIDTH,
		"fortress_bonus_pct": fortress_bonus_pct,
		"spell_power_bonus_pct": spell_power_bonus_pct,
		"friendly_hp_bonus_pct": friendly_hp_bonus_pct,
		"friendly_dmg_bonus_pct": friendly_dmg_bonus_pct,
		"max_spell_slots": max_spell_slots,
		"player_max_health": player_health.max_health if player_health else PlayerHealthManager.BASE_MAX_HEALTH,
		"player_curr_health": player_health.curr_health if player_health else PlayerHealthManager.BASE_MAX_HEALTH,
	}
	
	# Add map state
	if map_generator:
		save_data.map_state = map_generator.save_map_state()
	
	return save_data

func load_campaign_progress(save_data: Dictionary):
	"""Load campaign progress from save data"""
	# Load map state first (regenerates topology from saved seed, then applies progress)
	if map_generator and save_data.has("map_state"):
		map_generator.restore_map_from_save(save_data.map_state)
	
	# Restore current state
	var saved_state = int(save_data.get("current_state", GameState.MAP_EXPLORATION))
	change_state(saved_state as GameState)
	
	# Restore current battle node if applicable
	var battle_node_id = save_data.get("current_battle_node_id", -1)
	if battle_node_id >= 0:
		for node in map_generator.nodes:
			if node.id == battle_node_id:
				current_battle_node = node
				break

	run_gold = int(save_data.get("run_gold", 0))
	run_components = int(save_data.get("run_components", 0))
	fortress_bonus_pct = int(save_data.get("fortress_bonus_pct", 0))
	spell_power_bonus_pct = int(save_data.get("spell_power_bonus_pct", 0))
	friendly_hp_bonus_pct = int(save_data.get("friendly_hp_bonus_pct", 0))
	friendly_dmg_bonus_pct = int(save_data.get("friendly_dmg_bonus_pct", 0))
	max_spell_slots = int(save_data.get("max_spell_slots", DEFAULT_SPELL_SLOTS))
	_apply_spell_slot_count()
	if bandwidth:
		bandwidth.set_max_bandwidth(int(save_data.get("max_bandwidth", BandwidthManager.DEFAULT_MAX_BANDWIDTH)))
	if player_health:
		player_health.set_max_health_from_base(PlayerHealthManager.BASE_MAX_HEALTH, fortress_bonus_pct)
		player_health.restore_curr_health(int(save_data.get("player_curr_health", player_health.max_health)))
	_emit_run_currency_changed()
	if quest_control:
		quest_control.sync_active_quests_from_map()

func get_campaign_progress() -> Dictionary:
	"""Get current campaign progress for UI display"""
	var progress = {
		"state": GameState.keys()[current_state],
		"current_node": current_battle_node.id if current_battle_node else -1
	}
	
	if map_generator:
		progress.merge(map_generator.get_map_progress())
	
	return progress
	


# =============================================================================
# DEBUG INTERFACE
# =============================================================================

func force_battle_victory():
	"""Debug: Force current battle to end in victory"""
	if current_state == GameState.BATTLE_ACTIVE:
		_on_battle_ended(true)

func force_battle_defeat():
	"""Debug: Force current battle to end in defeat"""
	if current_state == GameState.BATTLE_ACTIVE:
		_on_battle_ended(false)

func skip_to_end():
	"""Debug: Skip to campaign end"""
	if map_generator and map_generator.end_node:
		current_battle_node = map_generator.end_node
		change_state(GameState.CAMPAIGN_COMPLETE)
