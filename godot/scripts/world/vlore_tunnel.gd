extends Node3D
## Uji i Ftohtë's baked limestone cut, concrete portals and original bore.
## Both directions share the same baked surfaces and decorative placements.

## Loaded when built (a const preload would load it with the script,
## for every city).
const MODEL_PATH := "res://assets/cities/vlore/tunnel.glb"
const ROCK := Color("#a3a098")
## Breakwater: boulders between the coastal wall and the water, per metre of
## each approach; scrub and loose rock along the inland seam.
const BREAKWATER_REACH := 95.0
var _shadow_near: Array[MeshInstance3D] = []
var _shadow_high: Array[MeshInstance3D] = []


func build(track: RaceTrack, portals: Array, reverse: bool, terrain: Terrain) -> void:
	var a: Array = portals[1 if reverse else 0]
	var b: Array = portals[0 if reverse else 1]
	var start := track.locate_xz(a[0], a[1]).x
	var length := track.mod_s(track.locate_xz(b[0], b[1]).x - start)
	var inland := 1.0 if reverse else -1.0
	var model := (load(MODEL_PATH) as PackedScene).instantiate()
	var materials := _materials(terrain)
	var props := {}
	var talus: Array[Transform3D] = []
	var maquis := [[], []]
	var shrub_index := 0
	for child: Node3D in model.get_children():
		var at := (model as Node3D).transform * child.transform
		if String(child.name).begins_with("TalusSite"):
			talus.append(at)
			continue
		if String(child.name).begins_with("MaquisSite"):
			maquis[shrub_index % 2].append(at)
			shrub_index += 1
			continue
		var mesh_node := child as MeshInstance3D
		if mesh_node == null:
			continue
		model.remove_child(mesh_node)
		mesh_node.owner = null
		if String(mesh_node.name).begins_with("Scrub"):
			props[String(mesh_node.name)] = mesh_node.mesh
			mesh_node.free()
			continue
		mesh_node.transform = at
		for i in mesh_node.mesh.get_surface_count():
			var slot := mesh_node.mesh.surface_get_material(i).resource_name
			mesh_node.set_surface_override_material(i, materials.get(slot, materials.cliff_rock))
		mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh_node.visibility_range_end = 620.0 if mesh_node.name == "TunnelBore" else 1100.0
		add_child(mesh_node)
		if mesh_node.name == "Portals":
			_shadow_near.append(mesh_node)
		elif mesh_node.name == "WingWalls":
			_shadow_high.append(mesh_node)
	model.free()
	_seawall(track, start, length, -inland, terrain)
	_place_rocks(RaceTrack.load_city("vlore", false) if reverse else track, portals, terrain, talus)
	for i in 2:
		_batch("SeamScrub%d" % i, props.get("Scrub%d" % i), maquis[i], materials.scrub, 210.0)
	Quality.budget_changed.connect(_update_shadows)
	_update_shadows()


func _update_shadows() -> void:
	var portal_mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if Quality.preset != "low" and Quality.pressure_stage < 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var wing_mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if Quality.preset == "high" and Quality.pressure_stage == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mesh in _shadow_near:
		mesh.cast_shadow = portal_mode
	for mesh in _shadow_high:
		mesh.cast_shadow = wing_mode


func _materials(terrain: Terrain) -> Dictionary:
	var cliff := ShaderMaterial.new()
	cliff.shader = preload("res://shaders/vlore_limestone.gdshader")
	cliff.set_shader_parameter("stone_map", load("res://assets/textures/marble_rock_diff.jpg"))
	cliff.set_shader_parameter("rock_arm", load("res://assets/textures/limestone_arm.jpg"))
	cliff.set_shader_parameter("scrub_map", load("res://assets/textures/grass_diff.jpg"))
	cliff.set_shader_parameter("landscape", load("res://assets/cities/vlore/ground_macro.png"))
	cliff.set_shader_parameter("water_y", terrain.water_surface)
	var masonry := ShaderMaterial.new()
	masonry.shader = preload("res://shaders/vlore_portal_concrete.gdshader")
	masonry.set_shader_parameter("concrete", load("res://assets/textures/concrete_wall_diff.jpg"))
	masonry.set_shader_parameter("concrete_normal", load("res://assets/textures/concrete_wall_nor.jpg"))
	var lining := StandardMaterial3D.new()
	lining.resource_name = "tunnel_interior"
	lining.albedo_texture = load("res://assets/textures/concrete_diff.jpg")
	lining.albedo_color = Color(0.58, 0.57, 0.55)
	lining.roughness = 0.82
	lining.uv1_triplanar = true
	lining.uv1_world_triplanar = true
	lining.uv1_scale = Vector3.ONE * 0.25
	# The strips' warm light on the concrete, without a real light.
	lining.emission_enabled = true
	lining.emission = Color(0.42, 0.33, 0.22)
	lining.emission_energy_multiplier = 0.35
	var strips := StandardMaterial3D.new()
	strips.resource_name = "ceiling_lights"
	strips.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	strips.albedo_color = Color(1.0, 0.86, 0.62)
	strips.emission_enabled = true
	strips.emission = Color(1.0, 0.80, 0.52)
	strips.emission_energy_multiplier = 2.4
	var scrub := StandardMaterial3D.new()
	scrub.resource_name = "scrub"
	scrub.vertex_color_use_as_albedo = true
	scrub.albedo_texture = load("res://assets/foliage/tirana/leaf_sprays.png")
	scrub.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	scrub.alpha_scissor_threshold = .36
	scrub.cull_mode = BaseMaterial3D.CULL_DISABLED
	scrub.roughness = .95
	return {"cliff_rock": cliff, "portal_masonry": masonry, "tunnel_interior": lining,
		"ceiling_lights": strips, "scrub": scrub}


## The same scan library as the courts. A canonical track basis keeps the
## deposits on the coast when driving either direction.
func _place_rocks(track: RaceTrack, portals: Array, terrain: Terrain, talus: Array[Transform3D]) -> void:
	var field := RockField.new()
	field.name = "TunnelRockField"
	add_child(field)
	field.start(terrain)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5170
	var start := track.locate_xz(portals[0][0], portals[0][1]).x
	var finish := track.locate_xz(portals[1][0], portals[1][1]).x
	var y := terrain.water_surface
	for span: Vector2 in [Vector2(start - BREAKWATER_REACH, start - 3.0),
			Vector2(finish + 3.0, finish + BREAKWATER_REACH)]:
		var s := span.x + rng.randf_range(1.0, 4.0)
		while s < span.y:
			var stretch := sin(s * .19) * 1.1
			var p := track.pos(s, track.half_w + rng.randf_range(5.1, 9.5) + stretch)
			var forward := track.tangent(s)
			var strike := Vector2(forward.x, forward.z).normalized()
			var allowed := func(q: Vector2, width: float) -> bool:
				var ground := terrain.surface_height_at(q.x, q.y)
				return ground >= y - 3.7 and ground < y + 4.4 and track.dist_to(q.x, q.y) > track.half_w + 3.15 + width*.7
			field.cluster(Vector2(p.x, p.z), strike, rng.randf_range(2.3, 4.5),
				rng.randf_range(1.06, 2.13), 1.0, allowed, rng)
			s += rng.randf_range(4.6, 11.0)
	# Replay baked stations after shoreline generation, using a separate seed.
	rng.seed = 19831
	for site in talus:
		field.add_talus(site, rng)
	field.finish()
	RaceReflections.hide_detail(field)


func _batch(node_name: String, mesh: Mesh, transforms: Array, material: Material, reach: float) -> void:
	if mesh == null or transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var node := MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = mm
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end = reach
	add_child(node)


func _seawall(track: RaceTrack, start: float, length: float, coast_side: float, terrain: Terrain) -> void:
	var st := LandmarkKit.begin()
	for approach in [start - 62.0, start + length]:
		for i in 20:
			var s: float = approach + i * 3.1
			var inside := (track.half_w + 0.95) * coast_side
			var outside := (track.half_w + 3.25) * coast_side
			var a := track.pos(s, outside) - position
			var b := track.pos(s + 3.1, outside) - position
			var a_base := a + position
			var b_base := b + position
			a_base.y = terrain.height_at(a_base.x, a_base.z) - 0.48
			b_base.y = terrain.height_at(b_base.x, b_base.z) - 0.48
			var tint := ROCK.lightened(0.13 + 0.04 * cos(i * 2.4))
			LandmarkKit.quad_facing(st, a_base - position, b_base - position, b, a, tint, track.normal(s) * coast_side)
			LandmarkKit.quad_facing(st, a, b, track.pos(s + 3.1, inside) - position, track.pos(s, inside) - position, tint.lightened(0.15), Vector3.UP)
	var mat := LandmarkKit.material()
	mat.albedo_texture = load("res://assets/textures/concrete_wall_diff.jpg")
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3.ONE * 0.34
	add_child(LandmarkKit.mesh_node(st, mat, "CoastalRetainingWall", 600.0))
