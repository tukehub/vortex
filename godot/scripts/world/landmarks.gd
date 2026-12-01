class_name Landmarks
extends Node3D
## Original geometric interpretations, placed at surveyed OSM/DEM anchors.
## No downloaded photographs or proprietary meshes.

var _materials := {}
## Landmarks built larger than life so they read from the road (Vlorë's
## stadium and theatre); their keepouts in cities.py grow with them.
const SCALE := {"flamurtari": 1.2, "petro_marko": 1.3}

func _material(color: Color, metal := 0.0) -> StandardMaterial3D:
	var key := str(color) + str(metal)
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.75 if metal == 0.0 else 0.3
		m.metallic = metal
		_materials[key] = m
	return _materials[key]

func _part(parent: Node3D, mesh: Mesh, pos: Vector3, color: Color, metal := 0.0) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = _material(color, metal)
	n.position = pos
	n.visibility_range_end = 2200.0
	parent.add_child(n)
	return n

func _box(parent: Node3D, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _part(parent, mesh, pos, color)


func _boxes(parent: Node3D, parts: Array, color: Color, metal := 0.0) -> void:
	# Batch repeated architectural features so windows and balconies do not
	# become hundreds of individual draw calls on phones.
	var unit := BoxMesh.new()
	unit.size = Vector3.ONE
	unit.material = _material(color, metal)
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.mesh = unit
	instances.instance_count = parts.size()
	for i in parts.size():
		var p: Vector3 = parts[i][0]
		var sz: Vector3 = parts[i][1]
		instances.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(sz), p))
	var node := MultiMeshInstance3D.new()
	node.multimesh = instances
	node.visibility_range_end = 2200.0
	parent.add_child(node)


func _pyramid_stone() -> StandardMaterial3D:
	if not _materials.has("pyramid_stone"):
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = load("res://assets/textures/landmark_concrete.jpg")
		mat.uv1_triplanar = true
		mat.uv1_scale = Vector3(0.3, 0.3, 0.3)
		mat.roughness = 0.9
		_materials["pyramid_stone"] = mat
	return _materials["pyramid_stone"]


func _ashlar_stone() -> StandardMaterial3D:
	if not _materials.has("ashlar_stone"):
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = load("res://assets/textures/landmark_ashlar.jpg")
		mat.uv1_triplanar = true
		mat.uv1_scale = Vector3(0.55, 0.55, 0.55)
		mat.roughness = 0.92
		_materials["ashlar_stone"] = mat
	return _materials["ashlar_stone"]


func _pyramid_roof(parent: Node3D) -> void:
	# Four sloping glazed planes and batched, individual concrete stair treads.
	# The coloured pavilions remain separate, as on the renovated building.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var outer := [Vector3(-26, 2, -26), Vector3(26, 2, -26), Vector3(26, 2, 26), Vector3(-26, 2, 26)]
	var inner := [Vector3(-4, 16, -4), Vector3(4, 16, -4), Vector3(4, 16, 4), Vector3(-4, 16, 4)]
	for i in 4:
		var j := (i + 1) % 4
		for p in [outer[i], inner[i], outer[j], outer[j], inner[i], inner[j]]:
			st.add_vertex(p)
	st.generate_normals()
	var roof := _part(parent, st.commit(), Vector3.ZERO, Color("e2e1dc"))
	roof.material_override = _pyramid_stone()
	(_pyramid_stone() as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	var treads := []
	for i in 37:
		var r := 25.0 - i * 0.56
		var y := 2.7 + i * 0.36
		for side in [-1.0, 1.0]:
			for offset in [-7.0, 0.0, 7.0]:
				if r < absf(offset) + 2.5:
					continue
				treads.append([Vector3(side * r, y, offset), Vector3(0.58, 0.17, 4.4)])
				treads.append([Vector3(offset, y, side * r), Vector3(4.4, 0.17, 0.58)])
	_boxes(parent, treads, Color("ebe9e2"))
	var steps := parent.get_child(parent.get_child_count() - 1) as MultiMeshInstance3D
	(steps.multimesh.mesh as BoxMesh).material = _pyramid_stone()


func _downtown_glazing(parent: Node3D) -> void:
	# Opaque glazing avoids expensive transparency sorting; a single MultiMesh
	# supplies small variations between panes without a draw call per window.
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("819ca8")
	mat.roughness = 0.27
	mat.metallic = 0.12
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.material = mat
	var transforms := []
	for side in [-1.0, 1.0]:
		for floor_no in 37:
			var y := 5.0 + floor_no * 3.65
			for col in 12:
				transforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(2.74, 3.25, 1)), Vector3(-16.5 + col * 3.0, y, side * 15.03)))
			for col in 9:
				var basis := Basis(Vector3.UP, PI * 0.5).scaled(Vector3(1, 3.25, 2.95))
				transforms.append(Transform3D(basis, Vector3(side * 18.53, y, -12.0 + col * 3.0)))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		var shade := 0.80 + float((i * 37 + floori(float(i) / 11.0)) % 17) * 0.011
		mm.set_instance_color(i, Color(shade, shade, shade, 1.0))
	var panes := MultiMeshInstance3D.new()
	panes.name = "DowntownGlazing"
	panes.multimesh = mm
	panes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	panes.visibility_range_end = 1300.0
	parent.add_child(panes)


func _university_arches(parent: Node3D) -> void:
	# The front elevation has arched entrance openings and an arched top row.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for base in [Vector3(-6.5, 6.3, -9.26), Vector3(0, 6.3, -9.26), Vector3(6.5, 6.3, -9.26), Vector3(-8, 26.75, -9.26), Vector3(-4, 26.75, -9.26), Vector3(0, 26.75, -9.26), Vector3(4, 26.75, -9.26), Vector3(8, 26.75, -9.26)]:
		var radius := 1.6 if base.y < 10.0 else 1.05
		for i in 12:
			var a := PI * float(i) / 12.0
			var b := PI * float(i + 1) / 12.0
			st.add_vertex(base)
			st.add_vertex(base + Vector3(cos(a) * radius, sin(a) * radius, 0))
			st.add_vertex(base + Vector3(cos(b) * radius, sin(b) * radius, 0))
	st.generate_normals()
	var arches := _part(parent, st.commit(), Vector3.ZERO, Color("3f5055"))
	(arches.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED

func _column(parent: Node3D, pos: Vector3, radius: float, height: float, color: Color, top := -1.0) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius if top < 0.0 else top
	mesh.height = height
	mesh.radial_segments = 16
	return _part(parent, mesh, pos, color)

## `track` and `terrain` let a landmark lay its ground round the road
## (Sheshi i Flamurit's paving).
func load_anchors(anchors: Array, terrain: Terrain = null, track: RaceTrack = null) -> void:
	for anchor in anchors:
		var root := Node3D.new()
		root.name = str(anchor.id)
		add_child(root)
		root.position = Vector3(anchor.x, anchor.y, anchor.z)
		root.rotation.y = deg_to_rad(float(anchor.get("yaw", 0)))
		root.scale = Vector3.ONE * float(SCALE.get(str(anchor.id), 1.0))
		if str(anchor.id) == "air_albania":
			var stadium := preload("res://scripts/world/air_albania_stadium.gd").new()
			stadium.name = "AirAlbaniaStadium"
			root.add_child(stadium)
		elif str(anchor.id) in ["cathedral", "namazgja"]:
			var building := preload("res://scripts/world/religious_landmarks.gd").new()
			building.name = "ReligiousLandmark"
			root.add_child(building)
			building.build(str(anchor.id))
		elif str(anchor.id) == "plaza_tower":
			var plaza := preload("res://scripts/world/plaza_tower.gd").new()
			plaza.name = "PlazaTower"
			root.add_child(plaza)
		elif str(anchor.id) == "flamurtari":
			var stadium := FlamurtariStadium.new()
			stadium.name = "FlamurtariStadium"
			root.add_child(stadium)
		elif str(anchor.id) == "independence":
			var monument := IndependenceMonument.new()
			monument.name = "IndependenceMonument"
			root.add_child(monument)
			if track != null and terrain != null:
				monument.build_square(track, terrain, root.transform)
		elif str(anchor.id) == "rrapi_lion":
			var fountain := RrapiFountain.new()
			root.add_child(fountain)
			fountain.build(track, root.transform)
		elif str(anchor.id) == "rrapi_tree":
			root.add_child(RrapiFountain.plane_tree())
		elif str(anchor.id) == "independence_museum":
			var house := IndependenceHouse.new()
			house.name = "IndependenceHouse"
			root.add_child(house)
		elif str(anchor.id) in ["muradie_mosque", "vlora_house"]:
			var heritage := preload("res://scripts/world/vlore_heritage.gd").new()
			heritage.name = "VloreHeritage"
			root.add_child(heritage)
			heritage.build(str(anchor.id), terrain)
		elif str(anchor.id) in ["vlore_municipality", "petro_marko", "lungomare_gateway", "skela_corner", "skela_roundabout", "flag_square_island"]:
			var model := preload("res://scripts/world/vlore_civic.gd").new()
			model.name = "VloreCivic"
			root.add_child(model)
			model.build(str(anchor.id), anchor)
		elif str(anchor.id) == "waterfront_courts":
			var courts := preload("res://scripts/world/vlore_sports_courts.gd").new()
			courts.name = "WaterfrontCourts"
			root.add_child(courts)
			courts.build()
		elif str(anchor.id) in ["kuzum_baba_tekke", "kuzum_baba_turbe"]:
			var hill := KuzumBaba.new()
			hill.name = "KuzumBaba"
			root.add_child(hill)
			hill.build(str(anchor.id), terrain)
		elif str(anchor.id) == "korce_cathedral":
			var cathedral := KorceCathedral.new()
			cathedral.name = "KorceCathedral"
			root.add_child(cathedral)
			cathedral.build(terrain)
		elif str(anchor.id) in ["mesonjetorja", "national_warrior"]:
			var heritage := KorceHeritage.new()
			heritage.name = "KorceHeritage"
			root.add_child(heritage)
			heritage.build(str(anchor.id), terrain)
		elif str(anchor.id) == "castle_berat" and FileAccess.file_exists(BeratCastle.BERAT_DATA):
			var berat := BeratCastle.new()
			berat.name = "BeratCastle"
			root.add_child(berat)
			berat.build(terrain)
		elif str(anchor.id) == "castle_gjirokaster" and FileAccess.file_exists(GjirokasterCastle.DATA_PATH):
			var gjirokaster := GjirokasterCastle.new()
			gjirokaster.name = "GjirokasterCastle"
			root.add_child(gjirokaster)
			gjirokaster.build(terrain)
		elif str(anchor.id) in ["bazaar_mosque", "cerciz_topulli", "zekate_house"]:
			var heritage := GjirokasterHeritage.new()
			heritage.name = "GjirokasterHeritage"
			root.add_child(heritage)
			heritage.build(str(anchor.id), terrain)
		elif str(anchor.id) in ["painted_mosque", "bey_hamam", "arabati_tekke"]:
			var heritage := TetoveHeritage.new()
			heritage.name = "TetoveHeritage"
			root.add_child(heritage)
			heritage.build(str(anchor.id), terrain)
		elif str(anchor.id) in ["national_library", "prishtine_cathedral", "newborn", "sitting_man", "grand_hotel", "sahat_kulla", "carshi_mosque", "jashar_pasha_mosque"]:
			var prishtine := PrishtineLandmarks.new()
			prishtine.name = "PrishtineLandmarks"
			prishtine.track = track
			root.add_child(prishtine)
			prishtine.build(str(anchor.id), terrain)
		elif str(anchor.id) == "prishtine_skanderbeg":
			# The same bronze as Tirana's, on his plinth at the head of
			# Bulevardi Nëna Terezë.
			build(root, "skanderbeg")
		elif str(anchor.id) == "tetove_kale" and FileAccess.file_exists(TetoveKale.DATA_PATH):
			var kale := TetoveKale.new()
			kale.name = "TetoveKale"
			root.add_child(kale)
			kale.build(terrain)
		elif str(anchor.id) == "rozafa" and FileAccess.file_exists(RozafaCastle.DATA):
			var castle := RozafaCastle.new()
			castle.name = "RozafaCastle"
			root.add_child(castle)
			castle.build(terrain)
		elif str(anchor.id) == "flagpole_big":
			_great_flag(root)
		elif str(anchor.id) == "lungomare_paragliders":
			var flock := Paragliders.new()
			flock.name = "Paragliders"
			root.add_child(flock)
			flock.build()
		elif str(anchor.id) in ["national_museum", "prime_minister"]:
			var civic := preload("res://scripts/world/civic_landmarks.gd").new()
			civic.name = "CivicLandmark"
			root.add_child(civic)
			civic.build(str(anchor.id))
		else:
			build(root, str(anchor.id))

func build(root: Node3D, id: String) -> void:
	var stone := Color("b7aa91")
	var bronze := Color("546656")
	match id:
		"pyramid":
			# Low, broad white pyramid with sloping stairways and a glass centre.
			var base := _box(root, Vector3(0, 1, 0), Vector3(58, 2, 58), Color("d7d2c9"))
			base.material_override = _pyramid_stone()
			_pyramid_roof(root)
			_box(root, Vector3(0, 10, 0), Vector3(8, 14, 8), Color("667f8b"))
			# MVRDV's 2023 renovation introduced small colourful pavilions
			# amongst the white stairways. Keep them within the monument footprint.
			_boxes(root, [
				[Vector3(-19, 8.0, -17), Vector3(6.2, 5.2, 5.4)],
				[Vector3(16, 8.0, 18), Vector3(5.6, 5.2, 5.8)],
			], Color("e3ac54"))
			_boxes(root, [
				[Vector3(18, 8.0, -15), Vector3(5.6, 5.2, 5.8)],
				[Vector3(-16, 8.0, 17), Vector3(6.0, 5.2, 5.4)],
			], Color("a6bbc2"))
			_boxes(root, [
				[Vector3(-17, 8.5, -19.8), Vector3(3.1, 2.7, 0.15)],
				[Vector3(18, 8.5, -18.0), Vector3(3.1, 2.7, 0.15)],
				[Vector3(-16, 8.5, 19.8), Vector3(3.1, 2.7, 0.15)],
				[Vector3(16, 8.5, 21.0), Vector3(3.1, 2.7, 0.15)],
			], Color("607983"), 0.1)
		"downtown_one":
			# MVRDV's 140 m tower has a pale grid and projecting balconies that
			# form a pixelated outline of Albania on the main facades.
			_box(root, Vector3(0, 70, 0), Vector3(37, 140, 30), Color("718d9a"))
			_downtown_glazing(root)
			_box(root, Vector3(0, 3, 0), Vector3(49, 6, 39), Color("d6d4c9"))
			var grid := []
			for side in [-1.0, 1.0]:
				for i in 13:
					grid.append([Vector3(-18.0 + i * 3.0, 71, side * 15.12), Vector3(0.26, 138, 0.26)])
				for i in 37:
					grid.append([Vector3(0, 5.0 + i * 3.65, side * 15.14), Vector3(37, 0.22, 0.24)])
			_boxes(root, grid, Color("d5d2c8"))
			var rows := ["000110000", "001111000", "011111100", "001111110", "001111100", "000111110", "001111100", "001111100", "000111000", "000111000", "000110000", "000100000"]
			var balconies := []
			for side in [-1.0, 1.0]:
				for row in rows.size():
					for col in rows[row].length():
						if rows[row].substr(col, 1) == "1":
							var p := Vector3((col - 4) * 3.6, 122.0 - row * 9.0, side * 16.6)
							balconies.append([p, Vector3(3.0, 0.42, 3.2)])
							balconies.append([p + Vector3(0, 1.1, side * 1.55), Vector3(3.0, 1.7, 0.15)])
			_boxes(root, balconies, Color("dedbd1"))
		"eyes_tirana":
			# Four offset dark glazed volumes with the distinctive recessed bands.
			_box(root, Vector3(0, 4, 0), Vector3(35, 8, 38), Color("283541"))
			for i in 4:
				var x := 3.0 if i % 2 == 1 else -3.0
				_box(root, Vector3(x, 23 + i * 30, 0), Vector3(29, 28, 29), Color("25394b"))
				var fins := []
				for side in [-1.0, 1.0]:
					for col in 10:
						fins.append([Vector3(x - 13.5 + col * 3.0, 23 + i * 30, side * 14.58), Vector3(0.23, 28, 0.2)])
				_boxes(root, fins, Color("171d29"))
			_box(root, Vector3(0, 129, 0), Vector3(25, 2, 26), Color("262a35"))
		"polytechnic":
			# Mother Teresa Square: central tower with two symmetrical lower wings.
			var stone_col := Color("c9c0ad")
			var main := _box(root, Vector3(0, 15, 0), Vector3(24, 30, 18), stone_col)
			main.material_override = _ashlar_stone()
			for side in [-1.0, 1.0]:
				var wing := _box(root, Vector3(side * 28, 8, 0), Vector3(32, 16, 18), stone_col)
				wing.material_override = _ashlar_stone()
			_box(root, Vector3(0, 0.6, -12), Vector3(88, 1.2, 7), Color("b6ae9f"))
			var windows := []
			for side in [-1.0, 1.0]:
				for row in 3:
					for col in 5:
						windows.append([Vector3(side * (15.0 + col * 5.7), 4.5 + row * 4.2, -9.1), Vector3(2.0, 2.7, 0.2)])
			for row in 5:
				for col in 5:
					windows.append([Vector3(-8.0 + col * 4, 8.5 + row * 4.0, -9.1), Vector3(2.1, 2.5, 0.2)])
			for col in [-6.5, 0.0, 6.5]:
				windows.append([Vector3(col, 3.7, -9.15), Vector3(3.2, 5.2, 0.2)])
			_boxes(root, windows, Color("3f5055"))
			var reveals := []
			for window in windows:
				var p: Vector3 = window[0]
				var sz: Vector3 = window[1]
				for edge in [-1.0, 1.0]:
					reveals.append([p + Vector3(edge * sz.x * 0.5, 0, -0.06), Vector3(0.12, sz.y, 0.12)])
				reveals.append([p + Vector3(0, sz.y * 0.5, -0.06), Vector3(sz.x, 0.12, 0.12)])
			_boxes(root, reveals, Color("e2d6c4"))
			_university_arches(root)
			_boxes(root, [
				[Vector3(0, 30.1, 0), Vector3(24.8, 0.5, 18.8)],
				[Vector3(-28, 16.1, 0), Vector3(32.8, 0.5, 18.8)],
				[Vector3(28, 16.1, 0), Vector3(32.8, 0.5, 18.8)],
			], Color("e2d6c4"))
		"toptani":
			# Main mass based on the six-storey, approximately 36 m OSM footprint.
			_box(root, Vector3(0, 18, 0), Vector3(85, 36, 55), Color("697f86"))
			var cladding := []
			for side in [-1.0, 1.0]:
				for i in 20:
					cladding.append([Vector3(-40 + i * 4.2, 18, side * 27.6), Vector3(0.3, 35, 0.2)])
				for i in 7:
					cladding.append([Vector3(0, 3 + i * 5, side * 27.62), Vector3(85, 0.4, 0.2)])
			_boxes(root, cladding, Color("b7b3a8"))
		"cathedral":
			# Orthodox cathedral and separate bell tower. Dome 32.2 m, tower 46 m.
			_column(root, Vector3(0, 9, 0), 17, 18, Color("ddd8c8"))
			_column(root, Vector3(0, 20, 0), 12, 4, Color("d0c8b5"))
			var dome := SphereMesh.new()
			dome.radius = 11.0
			dome.height = 22.0
			dome.is_hemisphere = true
			dome.radial_segments = 24
			dome.rings = 12
			_part(root, dome, Vector3(0, 21.2, 0), Color("96a3a2"), 0.1)
			_column(root, Vector3(0, 31.7, 0), 0.3, 1.0, Color("c6ac6d"))
			_column(root, Vector3(22, 21, 0), 2.0, 42, Color("d7d0c0"))
			_column(root, Vector3(22, 44, 0), 2.5, 4, Color("b6aa8d"), 0.3)
		"bank_albania":
			var bank := _box(root, Vector3(0, 8, 0), Vector3(36, 16, 30), Color("d3c4ac"))
			bank.material_override = _ashlar_stone()
			_box(root, Vector3(0, 16.5, 0), Vector3(38, 1, 32), Color("e3d7c3"))
			_box(root, Vector3(0, 10, -15.4), Vector3(22, 11, 1.0), Color("c1aa8e"))
			for x in [-14.0, -9.0, -4.0, 1.0, 6.0, 11.0, 16.0]:
				_box(root, Vector3(x, 9, -15.6), Vector3(2.6, 7, 0.3), Color("6f7b7c"))
		"international_hotel":
			_box(root, Vector3(0, 24, 0), Vector3(50, 48, 23), Color("d4d3cc"))
			_box(root, Vector3(0, 3, 0), Vector3(56, 6, 32), Color("c7c4ba"))
			# The hotel's characteristic continuous window bands run around its
			# perimeter. Show them on every side, including the race approach.
			var windows := []
			for floor_no in 14:
				var y := 4.8 + floor_no * 3.05
				for side in [-1.0, 1.0]:
					windows.append([Vector3(0, y, side * 11.6), Vector3(48, 1.8, 0.18)])
					windows.append([Vector3(side * 25.1, y, 0), Vector3(0.18, 1.8, 22)])
			_boxes(root, windows, Color("728b96"))
		"skanderbeg":
			# Photogrammetric bronze adapted from two CC BY scans. It is an
			# approximation, not a scan of Tirana's actual monument.
			var plinth := _box(root, Vector3(0, 1.6, 0), Vector3(10, 3.2, 6), stone)
			var plinth_mat := StandardMaterial3D.new()
			plinth_mat.albedo_texture = load("res://assets/landmarks/plinth_stone.jpg")
			plinth_mat.uv1_triplanar = true
			plinth_mat.uv1_scale = Vector3(0.17, 0.17, 0.17)
			plinth_mat.roughness = 0.95
			plinth.material_override = plinth_mat
			var sculpture_scene: PackedScene = load("res://assets/landmarks/skanderbeg_approx.glb")
			if sculpture_scene != null:
				var sculpture: Node3D = sculpture_scene.instantiate()
				sculpture.name = "SkanderbegBronze"
				sculpture.position.y = 3.2
				root.add_child(sculpture)
			# The scans have no sword. Give the figure a bronze sword at the
			# forward hand. Its horizontal projection runs along the finish-road
			# tangent (the start/finish stripe itself runs across that tangent).
			var sword := Node3D.new()
			sword.name = "SkanderbegSword"
			sword.position = Vector3(-0.42, 8.5, 0.70)
			# Local horizontal projection becomes eastward after the monument's
			# 180° placement, parallel to the museum-front finish road.
			var sword_axis := Vector3(-0.996, 2.1, -0.0882).normalized()
			sword.quaternion = Quaternion(Vector3.UP, sword_axis)
			root.add_child(sword)
			var blade := BoxMesh.new()
			blade.size = Vector3(0.13, 2.0, 0.045)
			_part(sword, blade, Vector3(0, 1.05, 0), Color("6e7e6a"), 0.35)
			var tip := CylinderMesh.new()
			tip.bottom_radius = 0.065
			tip.top_radius = 0.0
			tip.height = 0.22
			tip.radial_segments = 4
			_part(sword, tip, Vector3(0, 2.16, 0), Color("6e7e6a"), 0.35)
			var hilt := CylinderMesh.new()
			hilt.top_radius = 0.065
			hilt.bottom_radius = 0.075
			hilt.height = 0.35
			hilt.radial_segments = 8
			_part(sword, hilt, Vector3(0, -0.12, 0), bronze, 0.25)
			_box(sword, Vector3(0, 0.05, 0), Vector3(0.42, 0.07, 0.09), bronze)
		"castle_berat", "castle_gjirokaster", "rozafa":
			_box(root, Vector3(0, 4, 0), Vector3(85, 8, 38), stone.darkened(0.2))
			for x in [-42.0, -14.0, 14.0, 42.0]:
				_box(root, Vector3(x, 7, -18), Vector3(10, 14, 10), stone)
				for dx in [-3.0, 0.0, 3.0]:
					_box(root, Vector3(x + dx, 14.5, -18), Vector3(1.5, 2, 10), stone)
			for x in range(-40, 41, 5):
				_box(root, Vector3(x, 9, 18), Vector3(2, 2, 3), stone)
		"mangalem", "gorica", "stone_roofs":
			for row in 3:
				for col in 5:
					var p := Vector3(col * 10 - 20, row * 3.0, row * 11)
					_box(root, p + Vector3(0, 4, 0), Vector3(8, 8, 9), Color("e4dbc6"))
					_box(root, p + Vector3(0, 8.2, 0), Vector3(9, 0.7, 10), Color("686b68"))
					for x in [-2.5, 0.0, 2.5]:
						_box(root, p + Vector3(x, 5.2, -4.55), Vector3(1.3, 2, 0.1), Color("353a41"))
		"painted_mosque", "mosque", "mosque_lead":
			_box(root, Vector3(0, 5, 0), Vector3(18, 10, 18), Color("e5dbc1"))
			_column(root, Vector3(0, 12, 0), 8.0, 5, Color("738e93"), 0.8)
			_column(root, Vector3(13, 12, 0), 1.2, 24, stone)
			_column(root, Vector3(13, 25, 0), 1.8, 4, Color("58787b"), 0)
			if id == "painted_mosque":
				for side in [-1.0, 1.0]:
					for x in range(-7, 8, 3):
						_box(root, Vector3(x, 5.5, side * 9.05), Vector3(2, 6, 0.15), Color("b76a4f"))
						_box(root, Vector3(x, 6, side * 9.15), Vector3(1, 3, 0.15), Color("4c8788"))
		"mother_teresa":
			_box(root, Vector3(0, 0.2, 0), Vector3(80, 0.4, 55), stone)
			for side in [-1.0, 1.0]:
				_box(root, Vector3(side * 36, 9, 12), Vector3(12, 18, 45), Color("d8c8b0"))
		"clocktower":
			_clocktower(root)
		"bridge_gorica":
			_box(root, Vector3(0, 5, 0), Vector3(70, 2, 8), stone)
			for x in range(-30, 31, 10):
				_box(root, Vector3(x, 1.5, 0), Vector3(2, 7, 8), stone)
		"blloku_sign":
			var label := Label3D.new()
			label.text = Data.t("sign.blloku")
			label.font_size = 96
			label.pixel_size = 0.04
			label.position.y = 6
			label.modulate = Color("ff2d6f")
			root.add_child(label)
		_:
			_column(root, Vector3(0, 9, 0), 0.15, 18, stone)
			_box(root, Vector3(2, 16, 0), Vector3(4, 2.5, 0.1), Color("b3272e"))


func _clocktower(root: Node3D) -> void:
	var body := LandmarkKit.begin()
	var limestone := Color("#d3c2a7")
	LandmarkKit.box(body, Vector3(0, 11.65, 0), Vector3(4.7, 23.3, 4.7), limestone)
	LandmarkKit.box(body, Vector3(0, 23.2, 0), Vector3(5.5, 0.68, 5.5), limestone.lightened(0.07))
	LandmarkKit.box(body, Vector3(0, 25.25, 0), Vector3(4.83, 3.5, 4.83), limestone)
	LandmarkKit.box(body, Vector3(0, 30.27, 0), Vector3(5.2, 0.42, 5.2), limestone)
	for x: float in [-2.16, 2.16]:
		for z: float in [-2.16, 2.16]:
			LandmarkKit.box(body, Vector3(x, 28.75, z), Vector3(0.58, 3.12, 0.58), limestone)
	var stone_mat := LandmarkKit.material(0.86)
	stone_mat.albedo_texture = preload("res://assets/textures/landmark_ashlar.jpg")
	stone_mat.uv1_triplanar = true
	stone_mat.uv1_scale = Vector3.ONE * 0.76
	root.add_child(LandmarkKit.mesh_node(body, stone_mat, "ClocktowerMasonry", 850.0))

	var detail := LandmarkKit.begin()
	var lead := Color("#6b7471")
	var iron := Color("#353b37")
	var roof := [Vector3(-2.66, 30.48, -2.66), Vector3(2.66, 30.48, -2.66),
		Vector3(2.66, 30.48, 2.66), Vector3(-2.66, 30.48, 2.66)]
	for i in 4:
		var apex := Vector3.UP * 34.2
		LandmarkKit.quad_facing(detail, roof[i], roof[(i + 1) % 4], apex, apex, lead, Vector3.UP)
		var basis := Basis(Vector3.UP, i * PI * 0.5)
		var dial := basis * Vector3(0, 25.5, 2.425)
		var axis := basis.z
		LandmarkKit.tube(detail, dial, dial + axis * 0.075, 0.88, 0.88, iron, 24)
		LandmarkKit.tube(detail, dial + axis * 0.075, dial + axis * 0.095, 0.77, 0.77, Color("#ece2c8"), 24)
		for hour in 12:
			var rotation := Basis(axis, hour * TAU / 12.0) * basis
			var tick := dial + axis * 0.103 + rotation.y * 0.645
			LandmarkKit.box(detail, tick, Vector3(0.05, 0.115, 0.021), iron, rotation)
		for hand in [[-0.56, 0.50], [0.94, 0.36]]:
			var rotation := Basis(axis, hand[0]) * basis
			LandmarkKit.box(detail, dial + axis * 0.125 + rotation.y * hand[1] * 0.44,
				Vector3(0.064, hand[1], 0.027), iron, rotation)
		var guard := basis * Vector3(0, 27.6, 2.34)
		LandmarkKit.box(detail, guard, Vector3(4.12, 0.09, 0.09), iron, basis)
		for rail in range(-4, 5):
			LandmarkKit.box(detail, guard + basis.x * rail * 0.43 - Vector3.UP * 0.19,
				Vector3(0.043, 0.38, 0.043), iron, basis)
		for slit_height in [5.7, 13.0, 20.0]:
			LandmarkKit.box(detail, basis * Vector3(0, slit_height, 2.352), Vector3(0.34, 1.25, 0.04), iron, basis)
	var hardware := LandmarkKit.mesh_node(detail, LandmarkKit.material(0.63), "ClocktowerDialAndRoof", 850.0)
	hardware.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(hardware)


## The great flag on Sheshi i Flamurit: a 32 m tapered steel mast on a
## stepped stone plinth, flying an 11.2 x 8 m national flag (5:7) that
## ripples from the hoist in the sea breeze (shaders/flag_cloth.gdshader).
const GREAT_FLAG_SIZE := Vector2(11.2, 8.0)
const GREAT_MAST := 32.0


func _great_flag(root: Node3D) -> void:
	var st := LandmarkKit.begin()
	var stone := Color(0.80, 0.78, 0.73)
	for step in 3:
		var side := 4.6 - step * 1.0
		LandmarkKit.box(st, Vector3(0, -0.55 + step * 0.32, 0), Vector3(side, 0.9, side), stone.darkened(0.04 * step))
	LandmarkKit.tube(st, Vector3(0, 0.35, 0), Vector3(0, 1.6, 0), 0.62, 0.5, Color(0.62, 0.63, 0.64), 16)
	LandmarkKit.tube(st, Vector3(0, 1.6, 0), Vector3(0, GREAT_MAST, 0), 0.34, 0.14, Color(0.78, 0.79, 0.80), 16)
	LandmarkKit.tube(st, Vector3(0, GREAT_MAST, 0), Vector3(0, GREAT_MAST + 0.25, 0), 0.24, 0.24, Color(0.70, 0.71, 0.72), 12)
	LandmarkKit.sphere(st, Vector3(0, GREAT_MAST + 0.62, 0), Vector3(0.36, 0.36, 0.36), Color(0.86, 0.68, 0.26), 8, 12)
	# Halyard down the lee of the mast to its cleat.
	LandmarkKit.tube(st, Vector3(0.2, 2.2, 0), Vector3(0.17, GREAT_MAST - 0.2, 0), 0.018, 0.018, Color(0.85, 0.85, 0.82), 4)
	LandmarkKit.box(st, Vector3(0.36, 2.2, 0), Vector3(0.1, 0.42, 0.12), Color(0.35, 0.36, 0.38))
	root.add_child(LandmarkKit.mesh_node(st, LandmarkKit.material(0.35, 0.65), "FlagMast", 2500.0))
	var flag := MeshInstance3D.new()
	flag.name = "GreatFlag"
	flag.mesh = cloth_grid(GREAT_FLAG_SIZE, 44, 26)
	flag.position = Vector3(0.18, GREAT_MAST - 0.35, 0)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/flag_cloth.gdshader")
	mat.set_shader_parameter("flag_tex", LandmarkKit.albanian_flag())
	mat.set_shader_parameter("width", GREAT_FLAG_SIZE.x)
	mat.set_shader_parameter("height", GREAT_FLAG_SIZE.y)
	flag.material_override = mat
	flag.visibility_range_end = 2500.0
	# The folds move a metre or two either way; keep it from being culled.
	flag.extra_cull_margin = 3.0
	root.add_child(flag)


## A cloth grid in local XY: hoist edge at x = 0, fly to +x, top edge at
## y = 0 down to -size.y; UV (0, 0) at the top of the hoist.
static func cloth_grid(size: Vector2, columns: int, rows: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in rows + 1:
		for i in columns + 1:
			var uv := Vector2(float(i) / columns, float(j) / rows)
			st.set_uv(uv)
			st.set_normal(Vector3.BACK)
			st.add_vertex(Vector3(uv.x * size.x, -uv.y * size.y, 0.0))
	for j in rows:
		for i in columns:
			var a := j * (columns + 1) + i
			var b := a + 1
			var c := a + columns + 1
			var d := c + 1
			for index in [a, b, c, b, d, c]:
				st.add_index(index)
	return st.commit()
