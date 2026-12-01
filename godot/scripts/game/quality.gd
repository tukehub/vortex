extends Node
## Quality presets (low / medium / high) and device auto-detection.
## World builders read the exported fields; environments/viewports get
## configured through apply_*().
##
## Renderer truth: Android ships Godot's Mobile renderer and desktop runs
## Forward+ (project.godot, rendering_method[.mobile]). PRESETS say what a
## tier asks for; `p` is what the active renderer and the current pressure
## stage actually deliver. Read `p`, never PRESETS, and never ask the
## RenderingServer which renderer is running: `renderer` already says.

signal preset_changed(preset: String)
signal budget_changed
const Governor = preload("res://scripts/game/performance_governor.gd")

## Godot 4.4 runs these under Forward+ only; Mobile and Compatibility ignore
## them without an error, so `p` switches them off there.
const FORWARD_PLUS_ONLY: Array[String] = ["ssao", "sdfgi", "ssr", "vol_fog", "sun_penumbra"]
## Mobile and Compatibility light one mesh with at most eight omni lights.
## The road is one mesh, so street lamps and combat lights share those eight.
## Forward+ clusters lights and has no such cap.
const OMNI_LIGHTS_PER_MESH := 8
const SPOT_LIGHTS_PER_MESH := 8
const MESH_OMNI_SHARE := {"lamp_lights": 6, "fx_light_limit": 2}
## Mobile and Compatibility also blend at most eight reflection probes into one
## mesh: the follow probe plus the landmark probes must fit (3.3).
const REFLECTION_PROBES_PER_MESH := 8

const PRESETS := {
	"low": {
		"detail_distance": 50.0,
		"scale": 0.7, "msaa": Viewport.MSAA_DISABLED, "fxaa": true, "mip_bias": -0.2,
		"ssao": false, "ssao_q": RenderingServer.ENV_SSAO_QUALITY_VERY_LOW, "sdfgi": false, "ssr": false, "ssr_steps": 16,
		"vol_fog": false, "glow": true, "glow_levels": 2,
		"shadow_size": 1024, "shadow_splits": 1, "shadow_dist": 70.0, "car_shadows": false,
		"building_dist": 600.0, "tree_mul": 0.35, "lamp_lights": 0, "probe": false, "wet_reflections": false,
		"props_dist": 350.0, "anisotropy": 1, "max_fps": 60,
	},
	"medium": {
		"detail_distance": 90.0,
		"scale": 0.9, "msaa": Viewport.MSAA_2X, "fxaa": false, "mip_bias": -0.35,
		"ssao": true, "ssao_q": RenderingServer.ENV_SSAO_QUALITY_VERY_LOW, "sdfgi": false, "ssr": true, "ssr_steps": 24,
		"vol_fog": false, "glow": true, "glow_levels": 3,
		"shadow_size": 2048, "shadow_splits": 1, "shadow_dist": 80.0, "car_shadows": false,
		"building_dist": 1000.0, "tree_mul": 0.6, "lamp_lights": 6, "probe": true, "wet_reflections": true,
		"props_dist": 600.0, "anisotropy": 2, "max_fps": 60,
	},
	"high": {
		"detail_distance": 140.0,
		"scale": 1.0, "msaa": Viewport.MSAA_2X, "fxaa": false, "mip_bias": 0.0,
		"ssao": true, "ssao_q": RenderingServer.ENV_SSAO_QUALITY_LOW, "sdfgi": true, "ssr": true, "ssr_steps": 48,
		"vol_fog": true, "glow": true, "glow_levels": 4,
		"shadow_size": 4096, "shadow_splits": 4, "shadow_dist": 220.0, "car_shadows": true,
		"building_dist": 2400.0, "tree_mul": 1.0, "lamp_lights": 14, "probe": true, "wet_reflections": true,
		"props_dist": 1000.0, "anisotropy": 4, "max_fps": 60,
	},
}

## Vegetation scales independently from the baked city density.
const TREE_QUALITY := {
	"low": [28.0, 76.0, 9, 45, 0.0],
	"medium": [50.0, 125.0, 20, 92, 0.033],
	"high": [70.0, 160.0, 30, 144, 0.058],
}

var preset := "medium"
var p: Dictionary = PRESETS.medium
var detected := "medium"
var detect_reason := ""
## "forward_plus" (desktop), "mobile" (Android) or "gl_compatibility" (fallback).
var renderer := "forward_plus"
var frame_target := 60
var adaptive_enabled := true
var pressure_stage := 0
var governor := Governor.new()
var _settings_signature := {}


func _ready() -> void:
	renderer = RenderingServer.get_current_rendering_method()
	detected = detect()
	configure_from_settings()
	Settings.changed.connect(configure_from_settings)


func configure_from_settings() -> void:
	var signature := {"quality": Settings.quality, "fps": Settings.frame_target, "adaptive": Settings.adaptive_quality}
	if signature == _settings_signature:
		return
	_settings_signature = signature
	frame_target = 30 if Settings.frame_target == 30 else 60
	adaptive_enabled = Settings.adaptive_quality
	set_preset(Settings.quality)


func set_preset(name: String) -> void:
	var want := name
	if want == "auto" or not PRESETS.has(want):
		want = detected
	preset = want
	pressure_stage = 0
	governor.reset(frame_target)
	_derive_budget()
	preset_changed.emit(preset)
	budget_changed.emit()


func _derive_budget() -> void:
	p = PRESETS[preset].duplicate(true)
	var stage := pressure_stage
	p.scale = maxf(0.6, float(p.scale) * [1.0, 0.9, 0.8, 0.7][stage])
	p.max_fps = frame_target
	p.rain_density = [1.0, 0.85, 0.65, 0.45][stage] * (0.8 if frame_target == 30 else 1.0)
	p.mirror_interval = 3 + stage
	p.mirror_width = 256 if stage == 0 else (192 if stage == 1 else 128)
	p.fx_extras = preset != "low" and stage < 2
	p.paint_flakes = p.fx_extras
	# The radial blur copies and re-reads the whole native-resolution screen
	# every fast frame. A phone pays that only on high.
	p.speed_post = p.fx_extras and (renderer == "forward_plus" or preset == "high")
	p.driving_cars = maxi(0, {"low": 0, "medium": 2, "high": 3}[preset] - stage) if stage < 2 else 0
	p.fx_flash_limit = maxi(2, {"low": 3, "medium": 5, "high": 8}[preset] - stage * 2)
	p.fx_ring_limit = maxi(0, {"low": 2, "medium": 4, "high": 6}[preset] - stage * 2)
	p.fx_light_limit = maxi(0, {"low": 0, "medium": 2, "high": 4}[preset] - stage)
	p.fx_sparks = stage < 2 and preset != "low"
	p.lamp_lights = mini(int(p.lamp_lights), [14, 6, 3, 2][stage])
	p.shadow_dist = maxf(50.0, float(p.shadow_dist) * (1.0 - stage * 0.15))
	# Distance shader LOD: past this many metres the road, terrain and facade
	# shaders draw the average of their fine detail (fewer texture fetches and
	# no normal maps). Under pressure it comes closer.
	p.detail_distance = float(p.detail_distance) * [1.0, 0.85, 0.7, 0.55][stage]
	var tree: Array = TREE_QUALITY[preset]
	var distance_scale: float = [1.0, 0.92, 0.81, 0.70][stage]
	p.tree_near_m = float(tree[0]) * distance_scale
	p.tree_mid_m = float(tree[1]) * distance_scale
	p.tree_near_limit = maxi(4, roundi(int(tree[2]) * distance_scale))
	p.tree_mid_limit = maxi(22, roundi(int(tree[3]) * distance_scale))
	p.tree_wind_m = float(tree[4]) * (1.0 if stage == 0 else (0.65 if stage == 1 else 0.0))
	p.tree_near_shadows = preset == "high" and stage == 0
	# Reflections (3.3): one probe follows the player on medium and high and
	# re-renders (one cube face a frame) after every `probe_step` metres;
	# high adds static probes at the landmarks nearest the road.
	p.probe = bool(p.probe) and stage < 3
	# Each step is six cube-face scene renders plus a radiance filter; at
	# racing speed medium re-rendered almost continuously at 45 m.
	# Under pressure the probe re-renders less often and with coarser meshes.
	p.probe_step = (30.0 if preset == "high" else 90.0) * [1.0, 1.25, 1.5, 1.5][stage]
	p.probe_lod = [4.0, 6.0, 8.0, 8.0][stage]
	p.landmark_probes = 6 if preset == "high" and stage < 2 else 0
	# Street furniture (3.4): benches, bins and bollards only where there is room.
	p.street_small = preset != "low" and stage < 2
	# Supplied prop models (the 5k-triangle traffic light) near the camera.
	p.street_detail = preset != "low" and stage < 2
	# Road marks (3.5): crossings always; manholes, gullies and patches not on low.
	p.road_detail = preset != "low" and stage < 3
	# Medium and high resolve edges with MSAA 2x (cheap on tile-based phone
	# GPUs, and unlike FXAA it does not smear road markings and texture
	# detail); stage 2 trades it for FXAA. A negative mip bias puts back
	# the texture detail a reduced 3D scale loses (Mobile has no FSR).
	p.player_shadow = bool(p.car_shadows) or (preset == "medium" and stage < 2)
	if stage >= 2:
		p.msaa = Viewport.MSAA_DISABLED
		p.fxaa = true
		p.mip_bias = maxf(float(p.mip_bias), -0.2)
		p.car_shadows = false
		p.shadow_splits = 1
		p.shadow_size = mini(1024, int(p.shadow_size))
		p.ssr = false
		p.vol_fog = false
	if stage >= 3:
		p.sdfgi = false
		p.ssao = false
	# Soft sun shadows cost a penumbra search; only an unpressured high tier pays.
	p.sun_penumbra = preset == "high" and stage == 0
	if renderer != "forward_plus":
		for key in FORWARD_PLUS_ONLY:
			p[key] = false
		for key in MESH_OMNI_SHARE:
			p[key] = mini(int(p[key]), int(MESH_OMNI_SHARE[key]))
	Engine.max_fps = _fps_cap()
	RenderingServer.global_shader_parameter_set("detail_distance", float(p.detail_distance))


## Menus left alone draw at 30 FPS: the turning garage car does not need 60,
## and a phone resting on the title screen should not heat up. Any touch
## brings the chosen rate back at once.
const IDLE_FPS := 30
var idle_paced := false

func set_idle_paced(on: bool) -> void:
	if on == idle_paced:
		return
	idle_paced = on
	Engine.max_fps = _fps_cap()


func _fps_cap() -> int:
	return mini(IDLE_FPS, frame_target) if idle_paced else frame_target


func observe_frame(dt: float, active := true) -> void:
	if adaptive_enabled and governor.observe(dt, active):
		set_pressure_stage(governor.stage)


func set_pressure_stage(stage: int) -> void:
	pressure_stage = clampi(stage, 0, Governor.MAX_STAGE)
	governor.stage = pressure_stage
	_derive_budget()
	budget_changed.emit()


func reset_observation(grace := Governor.WARMUP) -> void:
	governor.reset(frame_target, true, grace)


func snapshot() -> Dictionary:
	var result := governor.snapshot()
	result.merge({"preset": preset, "adaptive": adaptive_enabled, "render_scale": p.scale,
		"rain_density": p.rain_density, "mirror_interval": p.mirror_interval,
		"mirror_width": p.mirror_width, "detail_distance": p.detail_distance, "fx_light_limit": p.fx_light_limit,
		"lamp_lights": p.lamp_lights, "renderer": renderer}, true)
	result.merge({"paint_flakes": p.paint_flakes, "speed_post": p.speed_post, "driving_cars": p.driving_cars,
		"probe": p.probe, "landmark_probes": p.landmark_probes, "probe_step": p.probe_step, "probe_lod": p.probe_lod,
		"msaa": int(p.msaa), "fxaa": bool(p.fxaa), "mip_bias": float(p.mip_bias),
		"player_shadow": bool(p.player_shadow), "car_shadows": bool(p.car_shadows)})
	# What the renderer was really asked to draw, for PROFILE comparisons.
	for key in FORWARD_PLUS_ONLY:
		result[key] = bool(p[key])
	return result


## Rough device tiering from GPU name and RAM. Desktop always high.
func detect() -> String:
	var os_name := OS.get_name()
	var ram_gb := float(OS.get_memory_info().get("physical", 0)) / (1024.0 * 1024.0 * 1024.0)
	var gpu := RenderingServer.get_video_adapter_name().to_lower()
	detect_reason = "%s / %.1f GB" % [gpu, ram_gb]
	if os_name != "Android" and os_name != "iOS":
		return "high"
	var tier := 1
	var re := RegEx.new()
	re.compile("adreno[^0-9]*(\\d{3})")
	var m := re.search(gpu)
	if m:
		var num := int(m.get_string(1))
		tier = 2 if num >= 730 else (1 if num >= 640 else 0)
	elif gpu.find("xclipse") >= 0:
		re.compile("xclipse[^0-9]*(\\d{3})")
		m = re.search(gpu)
		var num := int(m.get_string(1)) if m else 500
		tier = 2 if num >= 900 else 1
	elif gpu.find("immortalis") >= 0:
		tier = 2
	elif gpu.find("mali") >= 0:
		re.compile("mali-g(\\d+)")
		m = re.search(gpu)
		var num := int(m.get_string(1)) if m else 50
		tier = 2 if num >= 715 else (1 if num >= 68 else 0)
	elif gpu.find("powervr") >= 0:
		tier = 0
	if ram_gb > 0.0 and ram_gb < 5.5:
		tier = mini(tier, 0)
	elif ram_gb > 0.0 and ram_gb < 7.5:
		tier = mini(tier, 1)
	# Auto mode stops at medium on a phone. High there means native
	# resolution, MSAA, a 4096 shadow atlas in four cascades and car shadows
	# (no GI: the Mobile renderer has none); players may still select it.
	return ["low", "medium", "high"][mini(tier, 1)]


func apply_viewport(vp: Viewport) -> void:
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = float(p.scale)
	vp.msaa_3d = p.msaa
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if p.fxaa else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_debanding = true
	vp.texture_mipmap_bias = float(p.mip_bias)
	vp.positional_shadow_atlas_size = 1024 if preset == "low" else 2048
	vp.anisotropic_filtering_level = p.anisotropy


func apply_env(env: Environment, wet: bool) -> void:
	env.ssao_enabled = bool(p.ssao)
	env.sdfgi_enabled = bool(p.sdfgi)
	if env.sdfgi_enabled:
		env.sdfgi_cascades = 4
		env.sdfgi_min_cell_size = 0.5
		env.sdfgi_use_occlusion = true
		# sky light read by SDFGI blows out upward-facing surfaces (car roofs);
		# keep the sky in the regular ambient term and let SDFGI do sun bounce only
		env.sdfgi_read_sky_light = false
		env.sdfgi_energy = 0.35
		env.sdfgi_bounce_feedback = 0.2
	env.ssr_enabled = bool(p.ssr) and wet
	env.ssr_max_steps = int(p.ssr_steps)
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.3
	env.volumetric_fog_enabled = bool(p.vol_fog)
	env.glow_enabled = bool(p.glow)
	for i in 7:
		env.set_glow_level(i, 1.0 if i < int(p.glow_levels) else 0.0)
	RenderingServer.environment_set_ssao_quality(p.ssao_q, true, 0.5, 2, 50.0, 300.0)


func apply_sun(sun: DirectionalLight3D) -> void:
	var splits := int(p.shadow_splits)
	if splits >= 4:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	elif splits == 2:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	else:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = float(p.shadow_dist)
	sun.directional_shadow_split_1 = 0.08
	sun.directional_shadow_split_2 = 0.25
	sun.directional_shadow_split_3 = 0.55
	sun.directional_shadow_blend_splits = splits > 1
	sun.directional_shadow_fade_start = 0.8
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.5
	RenderingServer.directional_shadow_atlas_set_size(int(p.shadow_size), true)
