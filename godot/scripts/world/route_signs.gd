extends Node3D
## One continuous chevron band along the outside of every bend, from where
## the turn starts to where it ends, just beyond the barrier, on posts. The
## chevrons point the way the race goes, so the band reads as the bend
## itself. The whole route is one mesh and one batch of posts.

const Guide = preload("res://scripts/sim/route_guide.gd")
const BAND_SHADER := preload("res://shaders/turn_band.gdshader")
const OUTSIDE := 1.75        # metres beyond the road edge
const LEAD := 8.0            # the band starts this far before the bend and ends as far after
const STEP := 1.0            # metres between band vertices, along the road centre
const BOTTOM := 0.55         # band height above the ground
const TOP := 1.75
const CHEVRON := 1.4         # metres of band per chevron
const CHEVRON_HAIRPIN := 1.0 # tighter chevrons on the hardest bends
## Board colour by RouteGuide severity (1 gentle .. 3 hairpin); alpha sets
## how fast the chase lights run.
const SEVERITY_TINT := {1: Color(1.0, 0.7, 0.08, 0.0), 2: Color(1.0, 0.38, 0.04, 0.4), 3: Color(0.95, 0.08, 0.06, 0.9)}
const POST_EVERY := 10.0

var band: MeshInstance3D
var posts: MultiMeshInstance3D
## One entry per bend: {"turn", "from", "to" (lap metres), "d", "points" (band
## bottoms), "shown" (per point: false where the band is left out)}.
var bands: Array[Dictionary] = []


## Lateral offset of the band at `s` for a band meant at `d`: `d` itself,
## past the far edge of a joined road on that side, or NAN where that road
## is narrowing to split (the band would stand on the other carriageway).
static func _offset(track: RaceTrack, s: float, d: float) -> float:
	# A sprint's turn past the line is not raced or drawn.
	if track.hidden(s):
		return NAN
	if track.PAIR.size() != track.M:
		return d
	var k := posmod(roundi(s / track.ds), track.M)
	if RoadMesh.joined_side(track, k) != signf(d):
		# Facing a roundabout island the road runs to its kerb: no boards.
		return NAN if RoadMesh.isle_side(track, k) == signf(d) else d
	var edge := track.EDGE_L[k] if d < 0.0 else track.EDGE_R[k]
	if edge < track.half_w + 2.0 * absf(track.JOIN[k]) - 0.05:
		return NAN
	return signf(d) * (edge + OUTSIDE)


## `views`: [[x, z, radius], ...] round landmarks the road must show
## (track.json "views"): no band stands within them.
func build(track: RaceTrack, guide: Guide, height_at := Callable(), views: Array = []) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var post_transforms: Array[Transform3D] = []
	for turn: Dictionary in guide.turns:
		var from := float(turn.start) - LEAD
		var length := float(turn.span) + LEAD * 2.0
		# The turn past a sprint's finish is never raced: no boards for it.
		if track.hidden(float(turn.start)) or track.hidden(float(turn.start) + float(turn.span) * 0.5) or track.hidden(float(turn.start) + float(turn.span)):
			continue
		var d := -float(turn.side) * (track.half_w + OUTSIDE)
		var count := maxi(2, ceili(length / STEP) + 1)
		var points: Array[Vector3] = []
		# Where the other carriageway runs alongside on the outside of the
		# bend (one road, Vlorë), the band stands beyond that road's far edge;
		# where the two are about to split it is left out, never in the road.
		var shown: Array[bool] = []
		for i in count:
			var s := from + length * float(i) / float(count - 1)
			var at_d := _offset(track, s, d)
			shown.append(not is_nan(at_d))
			var p := track.pos(s, d if is_nan(at_d) else at_d)
			for v in views:
				if Vector2(p.x - float(v[0]), p.z - float(v[1])).length() < float(v[2]):
					shown[shown.size() - 1] = false
			if height_at.is_valid():
				p.y = maxf(p.y, float(height_at.call(p.x, p.z)))
			points.append(p)
		# A strip of quads; u runs along the race direction in chevrons.
		var severity := clampi(int(turn.get("severity", 1)), 1, 3)
		var tint: Color = SEVERITY_TINT[severity]
		var chevron := CHEVRON_HAIRPIN if severity == 3 else CHEVRON
		var u := 0.0
		for i in count - 1:
			var a := points[i]
			var b := points[i + 1]
			var next_u := u + a.distance_to(b) / chevron
			if not shown[i] or not shown[i + 1] or a.distance_to(b) > STEP * 4.0:
				u = next_u
				continue
			var quad := [a + Vector3.UP * BOTTOM, b + Vector3.UP * BOTTOM, b + Vector3.UP * TOP, a + Vector3.UP * TOP]
			var uvs := [Vector2(u, 1.0), Vector2(next_u, 1.0), Vector2(next_u, 0.0), Vector2(u, 0.0)]
			var normal := (b - a).cross(Vector3.UP).normalized()
			for k in [0, 1, 2, 0, 2, 3]:
				st.set_color(tint)
				st.set_normal(normal)
				st.set_uv(uvs[k])
				st.add_vertex(quad[k])
			u = next_u
		var travelled := 0.0
		var next_post := 0.0
		for i in count:
			if i > 0:
				travelled += points[i - 1].distance_to(points[i])
			if shown[i] and (travelled >= next_post or i == count - 1):
				post_transforms.append(Transform3D(Basis.IDENTITY, points[i] + Vector3.UP * 0.6))
				next_post = travelled + POST_EVERY
		bands.append({"turn": turn, "from": track.mod_s(from), "to": track.mod_s(from + length), "length": length, "d": d, "points": points, "shown": shown})
	band = MeshInstance3D.new()
	band.name = "CornerBands"
	band.mesh = st.commit()
	var material := ShaderMaterial.new()
	material.shader = BAND_SHADER
	material.set_shader_parameter("sign_face", preload("res://assets/textures/turn_chevron.png"))
	band.material_override = material
	band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(band)
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.045
	pole_mesh.bottom_radius = 0.055
	pole_mesh.height = 1.2
	pole_mesh.radial_segments = 6
	pole_mesh.rings = 0
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.16, 0.17, 0.17)
	pole_mat.roughness = 0.85
	pole_mesh.material = pole_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = pole_mesh
	mm.instance_count = post_transforms.size()
	for i in post_transforms.size():
		mm.set_instance_transform(i, post_transforms[i])
	posts = MultiMeshInstance3D.new()
	posts.name = "CornerPosts"
	posts.multimesh = mm
	posts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(posts)
