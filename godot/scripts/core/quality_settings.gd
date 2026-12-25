class_name QualitySettings
extends RefCounted
## Graphics quality presets. A per-player, local setting (`user://settings.json`), never world state.

enum Preset { SAVER, LOW, MEDIUM, HIGH }

const DEFAULT_PRESET: Preset = Preset.MEDIUM
const SETTINGS_PATH: String = "user://settings.json"
const KEY_OFFERED: String = "quality_offered"
const OFFERED_PRESET: Preset = Preset.LOW
const OFFER_TEXT: String = "Bez samostatné grafické karty poběží hra plynuleji na kvalitě Nízká."
const OFFER_TAKE: String = "Přepnout na Nízkou"
const OFFER_KEEP: String = "Nechat, jak je"
const LABELS: Dictionary[Preset, String] = {
	Preset.SAVER: "Úsporná",
	Preset.LOW: "Nízká",
	Preset.MEDIUM: "Střední",
	Preset.HIGH: "Vysoká",
}

## render_scale < 1 renders 3D smaller and sharpens it back up (FSR 1); fxaa / msaa smooth the edges.
## Measured in the clubhouse with three characters at 1920 x 1080 on integrated graphics (Intel Iris Xe):
## SAVER about 80 fps, LOW 46 to 69, MEDIUM 45 to 53, HIGH 25. Skin subsurface scattering alone costs about 4 ms
## there, so only HIGH turns it on. SOFT_LOW shadows show a dot pattern on faces, so only SAVER uses them.
const PRESETS: Dictionary[Preset, Dictionary] = {
	Preset.SAVER: {
		"render_scale": 0.75, "msaa": Viewport.MSAA_DISABLED, "fxaa": true, "skin_sss": false,
		"ssao": false, "ssao_quality": RenderingServer.ENV_SSAO_QUALITY_VERY_LOW, "glow": true,
		"shadow_atlas": 2048, "shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_LOW,
	},
	Preset.LOW: {
		"render_scale": 1.0, "msaa": Viewport.MSAA_DISABLED, "fxaa": true, "skin_sss": false,
		"ssao": true, "ssao_quality": RenderingServer.ENV_SSAO_QUALITY_VERY_LOW, "glow": true,
		"shadow_atlas": 2048, "shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
	},
	Preset.MEDIUM: {
		"render_scale": 1.0, "msaa": Viewport.MSAA_2X, "fxaa": false, "skin_sss": false,
		"ssao": true, "ssao_quality": RenderingServer.ENV_SSAO_QUALITY_LOW, "glow": true,
		"shadow_atlas": 4096, "shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
	},
	Preset.HIGH: {
		"render_scale": 1.0, "msaa": Viewport.MSAA_4X, "fxaa": false, "skin_sss": true,
		"ssao": true, "ssao_quality": RenderingServer.ENV_SSAO_QUALITY_MEDIUM, "glow": true,
		"shadow_atlas": 4096, "shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
	},
}


static func label(preset: Preset) -> String:
	return LABELS[preset]


## Starting preset for a machine with no saved choice: MEDIUM on a dedicated graphics card, LOW otherwise.
static func recommended_preset() -> Preset:
	if RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
		return DEFAULT_PRESET
	return Preset.LOW


## Applies a preset to the viewport that renders the 3D world and to its environment.
static func apply(preset: Preset, viewport: Viewport, environment: Environment) -> void:
	apply_config(PRESETS[preset], viewport, environment)


## Applies one settings dictionary (same keys as an entry of `PRESETS`).
static func apply_config(cfg: Dictionary, viewport: Viewport, environment: Environment) -> void:
	var scale: float = cfg["render_scale"]
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 1.0 else Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = scale
	viewport.fsr_sharpness = 0.25
	viewport.msaa_3d = cfg["msaa"]
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if cfg["fxaa"] else Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_taa = false
	viewport.positional_shadow_atlas_size = cfg["shadow_atlas"]
	RenderingServer.positional_soft_shadow_filter_set_quality(cfg["shadow_filter"])
	RenderingServer.sub_surface_scattering_set_quality(
			RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_MEDIUM if cfg["skin_sss"] else RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_DISABLED)
	if environment != null:
		environment.ssao_enabled = cfg["ssao"]
		if cfg["ssao"]:
			RenderingServer.environment_set_ssao_quality(
					cfg.get("ssao_quality", RenderingServer.ENV_SSAO_QUALITY_LOW), true, 0.5, 2, 50.0, 300.0)
		environment.glow_enabled = cfg["glow"]


static func load_preset() -> Preset:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return recommended_preset()
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
	if parsed is Dictionary:
		# stored by name, so adding a preset later never shifts a saved choice
		var key: String = str((parsed as Dictionary).get("quality", ""))
		if Preset.has(key):
			return Preset[key] as Preset
	return recommended_preset()


static func save_preset(preset: Preset) -> void:
	var settings: Dictionary = _stored()
	settings["quality"] = Preset.find_key(preset)
	_store(settings)


## The lighter preset is offered once on a machine without a dedicated graphics card whose saved choice is heavier
## than the recommended one (measured 2026-12-25 on Intel Iris Xe at Full HD: Střední 28 to 35 frames a second,
## Nízká 41 to 45). An offer, never a silent change: the saved choice may be the player's own.
static func offer_due() -> bool:
	return offer_due_for(RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU, _stored())


static func offer_due_for(dedicated_card: bool, settings: Dictionary) -> bool:
	if dedicated_card or bool(settings.get(KEY_OFFERED, false)):
		return false
	var key: String = str(settings.get("quality", ""))
	return Preset.has(key) and int(Preset[key]) > int(OFFERED_PRESET)


## The offer was answered, either way: it does not come again.
static func mark_offered() -> void:
	var settings: Dictionary = _stored()
	settings[KEY_OFFERED] = true
	_store(settings)


static func _stored() -> Dictionary:
	if FileAccess.file_exists(SETTINGS_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
		if parsed is Dictionary:
			return parsed
	return {}


static func _store(settings: Dictionary) -> void:
	var file: FileAccess = FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(settings, "\t"))
		file.close()
