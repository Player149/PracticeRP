@tool
extends Node3D
## Presentation only. Does not modify collision, probability, or save data.
@export var warm_sun := Color(1.0,0.86,0.67)
@export_range(0.2,3,0.05) var sun_energy := 1.35
@export_range(0,0.03,0.001) var sea_haze := 0.007
@export var dry_mud := Color(0.34,0.29,0.23)
@export var wet_mud := Color(0.17,0.20,0.18)
@export_range(0.0,0.3,0.01) var mud_grain := 0.07
@export_range(0.0,0.1,0.005) var wave_height := 0.025
@export var shallow_water := Color(0.28,0.48,0.45)
@export var deep_water := Color(0.07,0.25,0.30)
var mud: ShaderMaterial = preload("res://mud.tres")
func _process(_delta: float) -> void:
	var world=get_parent()
	if not world.has_node("Water") or not world.has_node("Environment"):
		return
	var water: MeshInstance3D=world.get_node("Water")
	var env: Environment=world.get_node("Environment").environment
	env.fog_enabled=true
	env.fog_density=sea_haze
	env.fog_light_color=Color(0.61,0.72,0.72)
	env.fog_sky_affect=0.4
	world.get_node("Sun").light_color=warm_sun
	world.get_node("Sun").light_energy=sun_energy
	mud.set_shader_parameter("water_height",water.position.y)
	mud.set_shader_parameter("dry_color",dry_mud)
	mud.set_shader_parameter("wet_color",wet_mud)
	mud.set_shader_parameter("grain_strength",mud_grain)
	var material: ShaderMaterial=water.material_override
	material.set_shader_parameter("wave_height",wave_height)
	material.set_shader_parameter("shallow_color",shallow_water)
	material.set_shader_parameter("deep_color",deep_water)
	var profile: Node3D=world.get_node("TerrainProfile")
	material.set_shader_parameter("plane_origin",profile.global_position)
	material.set_shader_parameter("plane_normal",profile.global_basis.y.normalized())
