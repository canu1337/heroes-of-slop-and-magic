extends "res://tests/framework/test_case.gd"
## StackToken facing: units turn toward who they fight, and back to their side's facing after moving.


func _token(side: int) -> StackToken:
	var tok := StackToken.new()
	tok.setup(BattleStack.new(UnitDB.get_type("levy"), 5, side, 0), 43.0)
	tok.position = Vector2(500, 300)
	return tok


func test_default_facing_is_towards_the_enemy_side() -> void:
	var a := _token(0)
	var b := _token(1)
	check_eq(a.facing(), 1.0)
	check_eq(b.facing(), -1.0)
	a.free()
	b.free()


func test_turns_toward_a_target_behind_it_and_stays_turned() -> void:
	var tok := _token(0)
	tok.face_toward(Vector2(420, 330))
	check_eq(tok.facing(), -1.0)
	tok.reset_pose()  # end-of-action snap keeps the facing
	check_eq(tok.facing(), -1.0)
	tok.face_toward(Vector2(500, 230))  # straight above: no clear side, keep it
	check_eq(tok.facing(), -1.0)
	tok.free()


func test_moving_resets_facing_to_the_side_default() -> void:
	var tok := _token(1)
	tok.face_toward(Vector2(600, 300))
	check_eq(tok.facing(), 1.0)
	var pts: Array[Vector2] = [tok.position, Vector2(560, 300)]
	tok.move_along(pts, 0.0)
	check_eq(tok.facing(), -1.0)
	tok.free()
