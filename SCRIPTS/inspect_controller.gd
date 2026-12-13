extends Node3D

@onready var player = get_parent()
@onready var camera: Camera3D = $"../Node3D/Camera3D"
@onready var inspect_point: Marker3D = $"../Node3D/Camera3D/inspection_marker"
@onready var ray: RayCast3D = $"../Node3D/Camera3D/RayCast3D"
@onready var crosshair: Control = $"../Node3D/Control"
@onready var grab_marker: Marker3D = $"../Node3D/Camera3D/grab_marker"

var inspecting := false
var inspected_object: Node3D

var mouse_sensitivity := 0.008
var zoom := 1.5
var min_zoom := 0.6
var max_zoom := 3.0

var global_target: Node3D
var saved_transform: Transform3D

var is_sus: bool = false
var pi: float = 3.14159265358979323846264

var old_mouse_mode: Input.MouseMode
var old_player_physics := true
var old_player_input := true
var old_player_unhandled_input := true

var object_grabbed := false

var charging_drop := false
var drop_charge := 0.0

var min_throw_force := 2.0
var max_throw_force := 12.0
var charge_speed := 8.0

var thrown_body: CharacterBody3D
var throw_velocity := Vector3.ZERO
var gravity := 9.8
var bounce_strength := 0.35


func _process(delta: float) -> void:
	if charging_drop:
		drop_charge = min(drop_charge + charge_speed * delta, max_throw_force)


func _physics_process(delta: float) -> void:
	if thrown_body == null:
		return

	if not is_instance_valid(thrown_body):
		thrown_body = null
		return

	if throw_velocity == Vector3.ZERO:
		return

	throw_velocity.y -= gravity * delta

	var collision = thrown_body.move_and_collide(throw_velocity * delta)

	if collision:
		throw_velocity = throw_velocity.bounce(collision.get_normal()) * bounce_strength

		if throw_velocity.length() < 0.5:
			throw_velocity = Vector3.ZERO


func _input(event):
	if event.is_action_pressed("inspect") and not inspecting and not object_grabbed:
		start_inspection()

	if event.is_action_pressed("exit") and inspecting:
		stop_inspection()

	if inspecting:
		if event is InputEventMouseMotion:
			inspected_object.rotate_y(-event.relative.x * mouse_sensitivity)
			inspected_object.rotate_x(-event.relative.y * mouse_sensitivity)

			inspected_object.rotation.x = clamp(inspected_object.rotation.x, -5 * pi / 6, 5 * pi / 6)
			inspected_object.rotation.y = clamp(inspected_object.rotation.y, -5 * pi / 6, 5 * pi / 6)
			inspected_object.rotation.z = clamp(inspected_object.rotation.z, -5 * pi / 6, 5 * pi / 6)

		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				zoom = max(min_zoom, zoom - 0.15)
				inspect_point.position.z = -zoom

			if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				zoom = min(max_zoom, zoom + 0.15)
				inspect_point.position.z = -zoom

		if event.is_action_pressed("grab") and not object_grabbed:
			grab_object()

	if object_grabbed:
		if event.is_action_pressed("drop") and not charging_drop:
			charging_drop = true
			drop_charge = min_throw_force

		if event.is_action_released("drop") and charging_drop:
			throw_object()


func start_inspection():
	ray.force_raycast_update()

	if not ray.is_colliding():
		return

	var target = ray.get_collider()

	while target and not target.is_in_group("objects"):
		target = target.get_parent()

	if target == null or not target is Node3D:
		return

	inspected_object = target.duplicate() as Node3D

	if inspected_object == null:
		return

	global_target = target
	saved_transform = target.global_transform
	target.visible = false

	inspecting = true

	old_mouse_mode = Input.mouse_mode
	old_player_physics = player.is_physics_processing()
	old_player_input = player.is_processing_input()
	old_player_unhandled_input = player.is_processing_unhandled_input()

	player.set_physics_process(false)
	player.set_process_input(false)
	player.set_process_unhandled_input(false)

	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	crosshair.hide()

	zoom = 0.8
	inspect_point.position.z = -zoom

	inspect_point.add_child(inspected_object)
	inspected_object.transform = Transform3D.IDENTITY

	disable_object_collisions(inspected_object)


func disable_object_collisions(node: Node):
	if node is CollisionObject3D:
		node.collision_layer = 0
		node.collision_mask = 0

		if node is RigidBody3D:
			node.freeze = true

	if node is CollisionShape3D:
		node.disabled = true

	node.set_process(false)
	node.set_physics_process(false)

	for child in node.get_children():
		disable_object_collisions(child)


func stop_inspection():
	if not inspecting:
		return

	inspecting = false

	if inspected_object != null:
		inspected_object.queue_free()
		inspected_object = null

	if global_target != null:
		global_target.global_transform = saved_transform
		global_target.visible = true

	global_target = null

	crosshair.show()

	player.set_physics_process(old_player_physics)
	player.set_process_input(old_player_input)
	player.set_process_unhandled_input(old_player_unhandled_input)

	Input.mouse_mode = old_mouse_mode


func grab_object():
	inspected_object.reparent(grab_marker, false)

	inspected_object.position = Vector3.ZERO
	inspected_object.rotation = Vector3(-pi, pi, pi / 2)
	inspected_object.scale = Vector3(0.6, 0.6, 0.6)

	object_grabbed = true
	inspecting = false

	crosshair.show()

	player.set_physics_process(old_player_physics)
	player.set_process_input(old_player_input)
	player.set_process_unhandled_input(old_player_unhandled_input)

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func throw_object():
	charging_drop = false

	if inspected_object == null:
		return

	var collision_shape = find_collision_shape(inspected_object)

	if collision_shape == null or collision_shape.shape == null:
		push_warning("У предмета не найдена CollisionShape3D!")
		return

	var shape_transform = get_shape_transform(collision_shape, inspected_object)
	var throw_force = clamp(drop_charge, min_throw_force, max_throw_force)
	var aim_point = get_aim_point()
	var throw_direction = (aim_point - grab_marker.global_position).normalized()

	if throw_direction.length() < 0.01:
		throw_direction = -camera.global_transform.basis.z

	var object_transform = inspected_object.global_transform

	var body := CharacterBody3D.new()
	body.name = "ThrownObject"
	body.collision_layer = 3
	body.collision_mask = 1
	body.floor_stop_on_slope = false
	body.add_to_group("objects")

	get_tree().current_scene.add_child(body)
	body.global_transform = object_transform

	var new_shape := CollisionShape3D.new()
	new_shape.shape = collision_shape.shape.duplicate()
	new_shape.transform = shape_transform
	body.add_child(new_shape)

	inspected_object.reparent(body, false)
	inspected_object.transform = Transform3D.IDENTITY

	enable_visual_processing(inspected_object)

	thrown_body = body
	throw_velocity = throw_direction * throw_force

	if global_target != null:
		global_target.queue_free()
		global_target = null

	inspected_object = null
	object_grabbed = false
	drop_charge = 0.0


func find_collision_shape(node: Node) -> CollisionShape3D:
	if node is CollisionShape3D and node.shape != null:
		return node

	for child in node.get_children():
		var result = find_collision_shape(child)
		if result != null:
			return result

	return null


func get_shape_transform(shape: CollisionShape3D, root: Node3D) -> Transform3D:
	var result = shape.transform
	var current = shape.get_parent()

	while current != null and current != root:
		if current is Node3D:
			result = current.transform * result
		current = current.get_parent()

	return result


func get_aim_point() -> Vector3:
	var viewport_size = get_viewport().get_visible_rect().size
	var center = viewport_size / 2.0
	var ray_origin = camera.project_ray_origin(center)
	var ray_direction = camera.project_ray_normal(center)

	var query = PhysicsRayQueryParameters3D.create(ray_origin, ray_origin + ray_direction * 1000.0)
	query.collision_mask = 1

	var result = get_world_3d().direct_space_state.intersect_ray(query)

	if result:
		return result.position

	return ray_origin + ray_direction * 100.0


func enable_visual_processing(node: Node):
	node.set_process(true)
	node.set_physics_process(true)

	for child in node.get_children():
		enable_visual_processing(child)
