class_name StartGantry
extends Node3D
## The start and finish line's gantry (Vlorë, just before Sheshi i
## Flamurit): two red posts at the road's edges, a chequered beam across the
## road with NISJA · MBËRRITJA on both faces, and a flag on each post, so the
## line reads from the grid and on the run in to the finish. Its own track
## frame at s = 0; one draw call for the steel, one for the flags.

const CLEAR := 7.0               # underside of the beam above the road
const BEAM_H := 1.5
const POST := 0.7
const SQUARE := 0.75             # chequer squares
const RED := Color(0.82, 0.06, 0.08)
const BLACK := Color(0.04, 0.04, 0.045)
const WHITE := Color(0.93, 0.93, 0.92)

var span := 0.0


func build(track: RaceTrack) -> void:
	name = "StartGantry"
	var p := track.pos(0.0, 0.0)
	var t := track.tangent(0.0)
	var fwd := Vector3(t.x, 0.0, t.z).normalized()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	# Local frame: +X across the road (driver's right), -Z along it.
	transform = Transform3D(Basis(right, Vector3.UP, -fwd), p)
	var l := track.edge_left(0.0) + 1.2
	var r := track.edge_right(0.0) + 1.2
	span = l + r
	var mid := (r - l) * 0.5
	var st := LandmarkKit.begin()
	for x: float in [-l, r]:
		LandmarkKit.box(st, Vector3(x, (CLEAR + BEAM_H) * 0.5 - 0.6, 0), Vector3(POST, CLEAR + BEAM_H + 1.2, POST), RED)
		LandmarkKit.box(st, Vector3(x, -0.35, 0), Vector3(POST + 0.5, 0.7, POST + 0.5), Color(0.55, 0.55, 0.53))
		# The flagstaff above the post.
		LandmarkKit.box(st, Vector3(x, CLEAR + BEAM_H + 2.4, 0), Vector3(0.1, 2.4, 0.1), BLACK)
	var y0 := CLEAR
	LandmarkKit.box(st, Vector3(mid, y0 + BEAM_H * 0.5, 0), Vector3(span + POST, BEAM_H, 0.5), BLACK)
	LandmarkKit.box(st, Vector3(mid, y0 + BEAM_H + 0.08, 0), Vector3(span + POST + 0.2, 0.16, 0.62), RED)
	# The chequer on both faces of the beam, two rows.
	var cols := int(floor(span / SQUARE))
	var x0 := mid - cols * SQUARE * 0.5
	for face: float in [-1.0, 1.0]:
		for row in 2:
			for col in cols:
				var colour := WHITE if (row + col) % 2 == 0 else BLACK
				var c := Vector3(x0 + (col + 0.5) * SQUARE, y0 + 0.08 + (row + 0.5) * SQUARE * 0.9, face * 0.26)
				LandmarkKit.box(st, c, Vector3(SQUARE, SQUARE * 0.9, 0.02), colour)
	add_child(LandmarkKit.mesh_node(st, LandmarkKit.material(0.6, 0.2), "GantrySteel", 1400.0))
	for face: float in [-1.0, 1.0]:
		var label := Label3D.new()
		label.name = "GantrySign"
		label.text = Data.t("sign.start_finish")
		label.font_size = 96
		label.pixel_size = 0.0115
		label.modulate = Color(1.0, 0.86, 0.2)
		label.outline_size = 10
		label.outline_modulate = Color(0, 0, 0, 0.9)
		label.double_sided = false
		label.position = Vector3(mid, y0 + BEAM_H + 0.75, face * 0.3)
		label.rotation.y = 0.0 if face > 0.0 else PI
		label.visibility_range_end = 700.0
		add_child(label)
	# A flag flying from each post's top.
	var cloth := SurfaceTool.new()
	cloth.begin(Mesh.PRIMITIVE_TRIANGLES)
	for x: float in [-l, r]:
		var top := Vector3(x, CLEAR + BEAM_H + 2.4, 0)
		var w := 2.3
		var h := w * 0.7
		var side := -1.0 if x < mid else 1.0
		var a := top + Vector3(0, 0.45, 0)
		var b := a + Vector3(side * w, 0, 0.1)
		var c := b + Vector3(0, -h, 0.2)
		var d := a + Vector3(0, -h, 0)
		var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
		if side < 0.0:
			uv = [Vector2(1, 0), Vector2(0, 0), Vector2(0, 1), Vector2(1, 1)]
		var pts := [a, b, c, d]
		for k in [0, 1, 2, 0, 2, 3]:
			cloth.set_normal(Vector3.BACK)
			cloth.set_uv(uv[k])
			cloth.add_vertex(pts[k])
	var flag := StandardMaterial3D.new()
	flag.albedo_texture = LandmarkKit.albanian_flag()
	flag.cull_mode = BaseMaterial3D.CULL_DISABLED
	flag.roughness = 0.85
	add_child(LandmarkKit.mesh_node(cloth, flag, "GantryFlags", 900.0))
