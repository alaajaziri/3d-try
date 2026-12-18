extends SceneTree

func _initialize() -> void:
	_run()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image(); img.resize(960, 540); img.save_jpg("res://_patch/" + name + ".jpg", 0.8)


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 10:
		await process_frame
	await _shot("shot_menu")
	main.call("_on_host_pressed", false)
	for i in 120:
		await process_frame
	await _shot("shot_game1")
	print("BLADES: ", main.get_node("GrassBlades").multimesh.instance_count)
	for i in 400:
		await process_frame
	await _shot("shot_game2")
	quit()
