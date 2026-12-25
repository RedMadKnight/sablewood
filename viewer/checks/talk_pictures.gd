# For checks (prologue.gd --talk-shots=<folder>): once the quest is done, pictures of what a player
# sees of the talks with people: the list of a person with several talks, the bubble of the talk
# picked (the minimap's marks and the speaking person's Talk clip are in the same picture), the
# talk of a person with one, the log beside the open shop. The hero is sent to the person as a
# click does (hero.interact_with, go_to); if he does not arrive, the use is sent in his place.
extends RefCounted


static func _shot(p, folder: String, name: String) -> void:
	for i in 20:
		await p.get_tree().process_frame
	p.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [folder, name])
	print("talk pictures: %s saved" % name)


static func _use(p, a: Dictionary) -> void:
	var hero = p.view.hero
	var got := [false]
	var on := func(_who): got[0] = true
	hero.interacted.connect(on)
	hero.interact_with = a
	if not hero._use_if_near():
		hero.go_to((a.node as Node3D).position)
	var t0 := Time.get_ticks_msec()
	while not got[0] and Time.get_ticks_msec() - t0 < 20000:
		await p.get_tree().process_frame
	hero.interacted.disconnect(on)
	print("talk pictures: actor %d %s, the hero %.1f m away" % [int(a.actor), "used by the hero's own walk" if got[0] else "NOT reached; the use is sent in his place",
		(a.node as Node3D).position.distance_to(hero.position)])
	if not got[0]:
		hero.interact_with = null
		p.runner._on_interacted(a)


static func run(p, folder: String) -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	var amb = p.view.ambient
	var runner = p.runner
	if amb == null or p.talk == null or runner == null:
		print("talk pictures: no actors, talk screen or quest")
		return
	runner.auto = false
	var many := {}
	var one := {}
	for a in amb.actors:
		if not is_instance_valid(a.node) or not (a.node as Node3D).visible:
			continue
		var n: int = runner._talks_of(a).size()
		if n > 1 and many.is_empty():
			many = a
		elif n == 1 and one.is_empty() and not amb.offers_service(a):
			one = a
	print("talk pictures: several talks: %s, one talk: %s" % [many.get("actor", "nobody"), one.get("actor", "nobody")])
	await _shot(p, folder, "0_before")
	if not many.is_empty():
		await _use(p, many)
		print("talk pictures: the list is %s" % ("open" if p.talk.choice_open() else "NOT open"))
		await _shot(p, folder, "1_list")
		if p.talk.choice_open():
			var buttons: Array = p.talk._choice.find_children("*", "Button", true, false)
			(buttons[0] as Button).pressed.emit()
			await p.get_tree().create_timer(0.8).timeout
			var pl = many.get("player")
			print("talk pictures: the person plays \"%s\", has \"talk\": %s" % [String((pl as AnimationPlayer).assigned_animation) if pl is AnimationPlayer else "?", pl is AnimationPlayer and (pl as AnimationPlayer).has_animation("talk")])
			await _shot(p, folder, "2_bubble")
	if not one.is_empty():
		await _use(p, one)
		await p.get_tree().create_timer(0.8).timeout
		var pl1 = one.get("player")
		print("talk pictures: the person with one talk plays \"%s\", has \"talk\": %s" % [String((pl1 as AnimationPlayer).assigned_animation) if pl1 is AnimationPlayer else "?",
			pl1 is AnimationPlayer and (pl1 as AnimationPlayer).has_animation("talk")])
		await _shot(p, folder, "3_one_talk")
	if p.shop != null and p.vendors != null:
		for a in amb.actors:
			if is_instance_valid(a.node) and p.vendors.category(int(a.get("actor", -1))) == "vendor":
				if p.shop.open(int(a.actor)):
					await _shot(p, folder, "4_shop")
					print("talk pictures: the log is %s beside the shop" % ("hidden" if not p.talk._log.visible else "SHOWN"))
					p.shop.close()
					await _shot(p, folder, "5_after_shop")
				break


# Pictures of the quest's own panel talks while they run (who turned to whom shows there).
static func during(p, folder: String) -> void:
	var count := [0]
	p.runner.said.connect(func(kind, who, text, _at):
		if text == "" or count[0] >= 8:
			return
		count[0] += 1
		var n: int = count[0]
		await p.get_tree().create_timer(1.2).timeout
		print("talk pictures: line %d (kind %d) %s" % [n, kind, who])
		await _shot(p, folder, "q%d_line" % n))


# Pictures after the quest, every 25 s: the next quest's world (the log after a reload).
static func later(p, folder: String) -> void:
	for i in 12:
		await p.get_tree().create_timer(25.0).timeout
		if not is_instance_valid(p):
			return
		print("talk pictures: later %d, log lines %d" % [i, p.talk.log_texts().size() if p.talk != null and is_instance_valid(p.talk) else -1])
		await _shot(p, folder, "9_later_%d" % i)
