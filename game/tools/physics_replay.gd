extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var batch := PhysicsReplayBatch.new()
	if "--official" in OS.get_cmdline_user_args():
		var scene := load("res://scenes/main.tscn") as PackedScene
		var game := scene.instantiate() as DuelGame
		root.add_child(game)
		quit(await batch.run(game.race, game.arena, "official"))
	else:
		var race := DuelRace.new()
		root.add_child(race)
		quit(await batch.run(race, null, "headless"))
