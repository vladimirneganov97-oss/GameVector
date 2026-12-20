extends Node

## WaveManager
## Handles wave sequencing, spawning, and round structure.
## Uses global Balance for unit counts and Siege data.

const SIEGE = {
    "ram": {"count": 0, "hp": 1200, "speed": 45, "dmg": 40, "target": &"gate"},
    "catapult": {"count": 0, "hp": 500, "range": 1800, "splash": 300, "target": &"tower"},
    "trebuchet": {"count": 0, "hp": 700, "range": 2400, "splash": 380, "target": &"tower"},
    "siege_tower": {"count": 0, "hp": 900, "squad": 6, "target": &"wall"},
    "ladder_man": {"count": 0, "hp": 70, "speed": 120, "target": &"wall"}
}

var current_wave: int = 0
var total_waves: int = 0
var main
var unit_manager
var beacon_system

func setup(p_main, p_unit_manager, p_beacon_system) -> void:
    main = p_main
    unit_manager = p_unit_manager
    beacon_system = p_beacon_system
    total_waves = 5  # placeholder, will be scaled by level

func start_battle() -> void:
    current_wave = 1
    _spawn_wave(current_wave)

func _spawn_wave(wave: int) -> void:
    # Basic wave composition: increase units each wave
    var multiplier = 1 + wave * 0.2
    # Spawn infantry
    for i in range(10 * multiplier):
        unit_manager.spawn_enemy(&"enemy_infantry", unit_manager.layout.spawn_point_for_wave(wave))
    # Spawn siege based on type
    for type_name in SIEGE.keys():
        var cfg = SIEGE[type_name]
        for i in range(cfg.count * multiplier):
            unit_manager.spawn_enemy(&type_name, unit_manager.layout.spawn_point_for_wave(wave))

func next_wave() -> void:
    if current_wave < total_waves:
        current_wave += 1
        _spawn_wave(current_wave)
    else:
        main.phase_changed.emit(&"results")
