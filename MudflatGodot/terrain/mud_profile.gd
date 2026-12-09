@tool
extends RefCounted

var relief := FastNoiseLite.new()
var channel := FastNoiseLite.new()

var amplitude: float
var depth: float

func _init(world_seed: int, relief_amplitude := 0.58, channel_depth := 0.46) -> void:
	amplitude = relief_amplitude
	depth = channel_depth
	relief.seed = world_seed
	relief.frequency = 0.065
	channel.seed = world_seed + 83
	channel.frequency = 0.046

func height_at(x: float, z: float) -> float:
	var inland := smoothstep(10.0, 20.0, z)
	var bank := 0.27 + (z - 17.0) * 0.038
	var ripple := relief.get_noise_2d(x, z) * amplitude
	var creek := 1.0 - smoothstep(0.025, 0.33, absf(channel.get_noise_2d(x, z)))
	return lerpf(bank + ripple - creek * depth, 0.30, inland)

func wetness_at(x: float, z: float) -> float:
	return clampf(0.48 - height_at(x, z) * 0.38 + relief.get_noise_2d(x + 50.0, z) * 0.4, 0.1, 0.95)
