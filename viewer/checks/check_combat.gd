# Prints what combat.gd and stats.gd read for every player class and for the monsters named.
#
#   Godot --headless --path <repo> res://viewer/checks/check_combat.tscn -- <game dir> <definitions.json> [monster actor ...] [set=<marker set>]
#
# A scene, not a --script: combat.gd and what it loads name the autoload Game, which a script alone does not have (61 errors then).
# It fails (exit 1) when a class has no basic attack or a monster asked for is none. A script error would leave it hanging: run it under `timeout`.
extends Node

const Combat = preload("res://viewer/combat.gd")


var failed := 0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("usage: -- <game dir> <definitions.json> [monster actor ...] [set=<marker set>]")
		get_tree().quit(2)
		return
	var s = ClassDB.instantiate("SwStorage")
	if not s.open(args[0]) or not s.load_definitions(args[1]):
		print("cannot open: ", s.get_error())
		get_tree().quit(1)
		return
	var c := Combat.new(s)
	print("level 1: hero life %.1f, weapon damage (ours) %.1f, default variance %.2f" % [c.stats.player_life(1), c.stats.weapon_damage(1), c.stats.damage_variance])
	for e in s.toc_entries(74):
		var r = JSON.parse_string(s.record_json(int(e.id)))
		if not (r is Dictionary):
			continue
		for k in ["snoActorMale", "snoActorFemale"]:
			if not (r.get(k) is Dictionary):
				continue
			var actor := int(r[k].get("sno", -1))
			var b: Dictionary = c.hero_attack(actor)
			if b.is_empty():
				failed += 1
				print("FAIL  %s %d: no basic attack" % [r[k].get("name", "?"), actor])
				continue
			print("%s %d: %s (%d) share %.3f class scalar #%d reach %.1f%s type %d | clip %d set %d classes %s hit at %.3f s, free at %.3f s, length %.3f s, permutations %d%s | damage at level 1: %.2f..%.2f | impact %d %s, swing %d, cast %d" % [
				r[k].get("name", "?"), actor, b.name, int(b.power), float(b.scalar), int(b.class_scalar), float(b.reach), " (ranged)" if b.ranged else "", int(b.damage_type),
				int(b.anim), int(b.anim_set), b.weapon_classes, float(b.hit_at), float(b.recover), float(b.clip_length), int(b.permutations), " alternating" if b.alternates else "",
				c.stats.hit_damage(b, 1, 0.0), c.stats.hit_damage(b, 1, 1.0), int(b.impact), (b.impact_objects as Array).map(func(o): return "%s (group %d)" % [o.name, int(o.group)]), int(b.swing_effect), int(b.cast)])
	for a in args.slice(2):
		if a.begins_with("set="):
			var rec = JSON.parse_string(s.record_json(int(a.trim_prefix("set="))))
			if rec is Dictionary:
				var pl: Dictionary = c.placements(rec)
				print("marker set %s: condition %d, %d monsters, %d spawners" % [a.trim_prefix("set="), int(pl.condition), (pl.monsters as Array).size(), (pl.spawners as Array).size()])
				var by := {}
				for pm in pl.monsters:
					by[int(pm.actor)] = int(by.get(int(pm.actor), 0)) + 1
				for k in by:
					print("  monster %d %s x%d" % [k, s.sno_info(k).get("name", "?"), by[k]])
				for sp in pl.spawners:
					print("  spawner %d at %s: %d %s, radius %.1f, trigger %d, key %s, delay %s every %s quantity %s, alive %d total %d, at links %s %s" % [int(sp.id), (sp.position as Vector3).snapped(Vector3.ONE * 0.1), int(sp.actor),
						s.sno_info(int(sp.actor)).get("name", "?"), float(sp.radius), int(sp.trigger), sp.summon_key, sp.delay, sp.every, sp.quantity, int(sp.most_alive), int(sp.most_total), sp.at_links, sp.links])
			continue
		var actor := int(a)
		var m: Dictionary = c.monster(actor)
		if m.is_empty():
			failed += 1
			print("FAIL  %d: no monster" % actor)
			continue
		var an: Dictionary = s.actor_animations(actor).get("animations", {})
		print("%d %s: life at level 1 %.1f, walk %.1f run %.1f sprint %.1f, body lies %.1f s fades %.1f s, jitter %s, family %d, damage scalar %.2f (not applied)" % [actor, s.sno_info(actor).get("name", "?"),
			c.stats.actor_life(actor, 1), float(m.walk), float(m.run), float(m.sprint), float(m.corpse_stay), float(m.corpse_fade), m.jitter, int(m.family), float(m.damage_scalar)])
		print("  clips to load: %s; death key %s; hit sides %s" % [c.clip_slots(actor, an), Combat.Stats.death_key(an, 0), Combat.KEY_HIT_SIDES.values().filter(func(k): return an.has(k))])
		for at in m.attacks:
			print("  attack %s (%d): share %.3f -> %.2f damage at level 1 (hero life 50), reach %.2f, start %.1f, clip %d hit at %.3f s free at %.3f s length %.3f s" % [at.name, int(at.power), float(at.scalar),
				c.stats.monster_damage(float(at.scalar), 1), float(at.reach), float(at.start), int(at.anim), float(at.hit_at), float(at.recover), float(at.clip_length)])
	print("check_combat: %d failed" % failed)
	get_tree().quit(1 if failed > 0 else 0)
