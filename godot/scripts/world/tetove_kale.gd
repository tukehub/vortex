class_name TetoveKale
extends RozafaCastle
## Tetovo Kale (Tetovsko Kale) on Baltepe above the town, from heritage.json
## (tools/pipeline/tetove_heritage.py; data (c) OpenStreetMap contributors),
## built with Rozafa's wall and tower kit: the ruined curtain wall round the
## hilltop, lower than a living castle's, its towers where it turns, the
## flag on its highest point. It stands 1.2 km from the lap, over the
## Charshija.

const DATA_PATH := "res://assets/cities/tetove/heritage.json"

var towers := 0


func build(terrain: Terrain) -> bool:
	_terrain = terrain
	if not FileAccess.file_exists(DATA_PATH):
		return false
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	var kale: Dictionary = data.kale
	wall_rise = 6.0
	_stone = LandmarkKit.begin()
	_roof = LandmarkKit.begin()
	var wall := _points(kale.wall)
	_curtain_wall(wall)
	built["wall"] = 1
	for t: Dictionary in kale.towers:
		var at := Vector2(float(t.at[0]), float(t.at[1]))
		var out := Vector2(float(t.out[0]), float(t.out[1])).normalized()
		var size := float(t.size)
		var ring := PackedVector2Array()
		var side := Vector2(-out.y, out.x)
		var h := size * 0.5
		var c := at + out * size * 0.3
		for p in [c - side * h - out * h, c - side * h + out * h, c + side * h + out * h, c + side * h - out * h]:
			ring.append(p)
		if _signed_area(ring) < 0.0:
			ring.reverse()
		_tower(ring, 9.0, STONE if towers % 2 == 0 else STONE_DARK, false)
		towers += 1
	built["tower"] = towers
	var stone_mat := LandmarkKit.material(0.93)
	stone_mat.albedo_texture = preload("res://assets/textures/castle_wall_diff.jpg")
	stone_mat.albedo_color = Color(0.95, 0.93, 0.88)
	stone_mat.normal_enabled = true
	stone_mat.normal_texture = preload("res://assets/textures/castle_wall_nor.jpg")
	stone_mat.uv1_triplanar = true
	stone_mat.uv1_scale = Vector3.ONE * 0.3
	add_child(LandmarkKit.mesh_node(_stone, stone_mat, "KaleMasonry", REACH))
	var top := wall[0]
	for p in wall:
		if _ground(p) > _ground(top):
			top = p
	var c := _centroid(wall)
	flag_top = _v3(top.lerp(c, 0.08), _ground(top) + wall_rise + 1.5)
	_flag(flag_top)
	return true
