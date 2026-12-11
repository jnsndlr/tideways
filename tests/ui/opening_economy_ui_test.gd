extends "res://tests/support/ui_test_driver.gd"
## Exercise Play, the first sailing's finances, and Port Rosario's first lane purchase.


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	root.size = Vector2i(1366, 1024)
	var folder := DirAccess.create_temp("opening-economy-ui")
	if not folder:
		quit(1)
		return
	SaveGame._path = folder.get_current_dir().path_join("company.json")
	var passed := await play_opening()
	SaveGame._path = SaveGame.PATH
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	if passed:
		print("TEST PASSED")
	quit(0 if passed else 1)


func play_opening() -> bool:
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	if not await enter_game("New company", Scenes.MAIN_MAP):
		return false
	var sim: Simulation = current_scene.sim
	var hud: Hud = current_scene.hud
	if sim.ferries.size() != 1 or sim.ferries[0].ferry_name != "Hiyu":
		return fail("Expected Hiyu on the opening route")
	var boat := sim.ferries[0]
	var port := boat.here()
	if port.town.name != "Port Rosario" or port.capacity() != 14:
		return fail("Expected 14 holding spaces at Port Rosario before the first sailing")
	if not await click_speed_stop(Hud.SLIDER_SPEEDS.find(Hud.Speed.FAST)):
		return false
	for frame in 1200:
		await process_frame
		if boat.trips > 0:
			break
	if boat.trips != 1 or not boat.here().town.key.begins_with("island-2/"):
		return fail("Hiyu did not complete her first sailing to Madrona")
	return (
		await check_finances(hud, sim.ledger)
		and await check_route_fares(hud, boat)
		and await inspect_port(hud, port)
		and await buy_lane(hud, port, sim.ledger)
	)


func check_finances(hud: Hud, ledger: CompanyLedger) -> bool:
	if not await click_speed_stop(0) or not await press("FINANCES"):
		return false
	var panel := ui_control(hud, "Finances")
	if (
		not panel.is_visible_in_tree()
		or ui_label(panel, "AvailableCash").text != HudStyle.fmt_money(ledger.cash)
	):
		return fail("Finances did not show the company's current cash")
	for line: String in ["fares", "fuel", "crew"]:
		var amount: float = ledger.today[line]
		var expected := HudStyle.fmt_money(amount)
		if line != "fares":
			expected = "-" + expected
		if amount <= 0.0 or ui_label(panel, line + "_today").text != expected:
			return fail("Finances should show the posted first-sailing %s" % line)
	var net := CompanyLedger.net(ledger.today)
	var displayed_net := ("+" if net > 0.0 else "") + HudStyle.fmt_money(net)
	if ui_label(panel, "net_today").text != displayed_net:
		return fail("Finances did not show the net after operating costs")
	return await press("FINANCES")


func inspector_observes(port: Terminal) -> bool:
	for connection in port.queue_changed.get_connections():
		if connection.callable.get_object() is TerminalInspectorRows:
			return true
	return false


func inspect_port(hud: Hud, port: Terminal) -> bool:
	# Frame the port before clicking its map label, independent of the opening camera.
	hud.rig.focus_on(port.town.town_center, 390.0)
	hud.rig.snap()
	await process_frame
	var label: Control = ui_control(hud, "Town%d" % port.town.id)
	if not click_control(label, label.size * 0.5, "Port Rosario") or hud.selected_town != port.town:
		return fail("Port Rosario's map label did not open its inspector")
	if ui_control(hud, "SelectionInspector").visible or not ui_control(hud, "TerminalBar").visible:
		return fail("Selecting Port Rosario should open the compact terminal bar")
	# Let several periodic refreshes run with only the compact terminal bar open.
	for frame in 100:
		await process_frame
	if inspector_observes(port) or ui_control(hud, "UpgradeRows").get_child_count() != 0:
		return fail("The compact port bar populated a closed inspector page")
	if (
		not await press("Details")
		or not inspector_observes(port)
		or not ui_control(hud, "InspectorDetails").visible
	):
		return fail("Opening Details should populate the current port rows")
	if ui_control(hud, "UpgradeRows").get_child_count() != 0:
		return fail("Viewing Details populated the hidden Upgrades page")
	return await press("Upgrades")


func buy_lane(hud: Hud, port: Terminal, ledger: CompanyLedger) -> bool:
	var cash_before := ledger.cash
	if not is_zero_approx(ledger.today["purchases"]):
		return fail("Opening company already recorded a purchase")
	await process_frame
	await process_frame
	var lane_button: Button
	for button: Button in hud.find_children("*", "Button", true, false):
		if button.text == "Holding lane (+7 spaces) · $2.5K" and button.is_visible_in_tree():
			lane_button = button
			break
	if lane_button == null:
		return fail("Port Rosario did not offer its first holding lane")
	# A player may hold a button through the inspector’s quarter-second refresh.
	var point := lane_button.get_global_transform_with_canvas() * (lane_button.size * 0.5)
	var move := InputEventMouseMotion.new()
	move.position = point
	root.push_input(move, true)
	if root.gui_get_hovered_control() != lane_button:
		return fail("Another control covers the holding lane button")
	var down := InputEventMouseButton.new()
	down.position = point
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	root.push_input(down, true)
	for i in 18:
		await process_frame
	if not is_instance_valid(lane_button) or not lane_button.is_inside_tree():
		return fail("Refreshing the catalogue replaced the button during a press")
	var up := down.duplicate() as InputEventMouseButton
	up.pressed = false
	root.push_input(up, true)
	if absf(ledger.cash - (cash_before - 2500.0)) > 0.0001 or ledger.today["purchases"] != 2500.0:
		return fail("Buying one lane should debit exactly $2,500 from cash and purchases")
	if port.work_stage != Terminal.WorkStage.DRAINING or port.capacity() != 14:
		return fail("Construction should start before the extra spaces open")
	if not await click_speed_stop(Hud.SLIDER_SPEEDS.find(Hud.Speed.FAST)):
		return false
	for frame in 1200:
		await process_frame
		if port.work_stage == Terminal.WorkStage.PAVING:
			break
	if port.work_stage != Terminal.WorkStage.PAVING:
		return fail("Lane never reached paving before saving")
	hud.set_speed(0)
	var key := port.town.key
	var remaining := port.build_remaining
	if current_scene.save_company() != OK:
		return fail("Could not save the company during paving")
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	if not await enter_game("Continue", Scenes.MAIN_MAP):
		return false
	var restored: WorldSession = current_scene
	hud = restored.hud
	ledger = restored.sim.ledger
	port = restored.sim.terminals[restored.sim.map.town_by_key(key).id]
	if port.work_stage != Terminal.WorkStage.PAVING or absf(port.build_remaining - remaining) > 2.0:
		return fail("Continue failed to restore paving progress")
	if ledger.today["purchases"] != 2500.0 or port.buy_holding_lane():
		return fail("Continue lost the lane purchase or allowed a duplicate")
	hud.select_town(port.town, true)
	hud.set_speed(Hud.Speed.FAST)
	for frame in 1200:
		await process_frame
		if port.work_stage == Terminal.WorkStage.OPEN:
			break
	if port.work_stage != Terminal.WorkStage.OPEN or port.capacity() != 21:
		return fail("Construction did not open all 21 holding spaces")
	if ledger.today["purchases"] != 2500.0:
		return fail("Finishing construction should not charge for the lane again")
	var expected_cash := CompanyLedger.STARTING_CASH + CompanyLedger.net(ledger.today)
	if absf(ledger.cash - expected_cash) > 0.0001:
		return fail("Cash no longer reconciles with the day's fares, expenses and one purchase")
	if not await press("Details") or not ui_control(hud, "InspectorDetails").is_visible_in_tree():
		return fail("The updated capacity should be visible on Details")
	for frame in 12:
		await process_frame
	var details := ui_control(hud, "InspectorDetails")
	for i in range(0, details.get_child_count(), 2):
		if details.get_child(i).text == "Holding capacity":
			if details.get_child(i + 1).text == "21 car spaces":
				return await buy_working_slip(hud, port, ledger)
			break
	return fail("The Port Rosario inspector did not show 21 usable car spaces")


func buy_working_slip(hud: Hud, port: Terminal, ledger: CompanyLedger) -> bool:
	if not await click_speed_stop(0) or not await press("Upgrades"):
		return false
	var offer := port.find_upgrade(TerminalUpgrade.Kind.SLIP)
	if offer == null or not offer.blocked.is_empty():
		return fail("The opening terminal had no second working slip to buy")
	var label := "%s · %s" % [offer.title, HudStyle.fmt_money(offer.price)]
	for button: Button in hud.find_children("*", "Button", true, false):
		if button.text != label or not button.is_visible_in_tree():
			continue
		var scroll := ui_control(hud, "InspectorScroll") as ScrollContainer
		scroll.ensure_control_visible(button)
		await process_frame
		await process_frame
		if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled:
			return fail("The quoted second slip is unavailable in the inspector")
		# Take both ledger readings around the same input dispatch.
		var spent: float = ledger.today["purchases"]
		var cash := ledger.cash
		if not click_control(button, button.size * 0.5, label):
			return false
		if (
			not is_equal_approx(ledger.cash, cash - offer.price)
			or ledger.today["purchases"] != spent + offer.price
		):
			return fail(
				(
					"Second slip quoted %d, cash delta %.2f, purchases delta %.2f"
					% [offer.price, ledger.cash - cash, ledger.today["purchases"] - spent]
				)
			)
		if not port.refit_new or port.town.working_slips() != 1:
			return fail("A purchased slip must remain under construction until it opens")
		if port.buy(offer) or not is_equal_approx(ledger.cash, cash - offer.price):
			return fail("A repeated slip purchase charged the company during construction")
		return true
	return fail("Missing second working slip in the terminal inspector")


func check_route_fares(hud: Hud, boat: Ferry) -> bool:
	var ledger := hud.sim.ledger
	var route := boat.schedule_routes().front() as MapData.Route
	var cash := ledger.cash
	var receipts := ledger.revenue_today
	ledger.set_route_vehicle_fare(route.id, 12)
	ledger.set_route_passenger_fare(route.id, 4)
	if not (
		await press("FINANCES")
		and await exercise_fares(ui_control(hud, "Finances"), ledger, route.id)
		and await press("FINANCES")
	):
		return false
	hud.select_ferry(boat)
	if not (
		await press("Schedule")
		and await exercise_fares(ui_control(hud, "FerryInspector"), ledger, route.id)
	):
		return false
	hud.clear_selection()
	if ledger.cash != cash or ledger.revenue_today != receipts:
		return fail("Quoting a ticket posted a charge")
	if ledger.vehicle_fare_for(-1) != 18 or ledger.passenger_fare_for(-1) != 6:
		return fail("Editing a single route changed the company defaults")
	ledger.set_route_vehicle_fare(route.id, ledger.vehicle_fare)
	ledger.set_route_passenger_fare(route.id, ledger.passenger_fare)
	return true


func exercise_fares(panel: Control, ledger: CompanyLedger, route_id: int) -> bool:
	await process_frame
	await process_frame
	var row := ui_control(panel, "RouteFare%d" % route_id)
	if not row or not row.is_visible_in_tree():
		return fail("Missing route fare controls in " + panel.name)
	return (
		check_quote(row, ledger, route_id, 12, 4, "+17%", "+17%")
		and await tap_fare(row, "CarUp")
		and await tap_fare(row, "WalkUp")
		and check_quote(row, ledger, route_id, 13, 5, "+14%", "+8%")
		and await check_fare_limits(row, ledger, route_id)
	)


func check_fare_limits(row: Control, ledger: CompanyLedger, route_id: int) -> bool:
	for limit: int in [0, 1]:
		var car := 60 if limit else 0
		var walk := 30 if limit else 0
		var step := 1 if limit else -1
		ledger.set_route_vehicle_fare(route_id, car - step)
		ledger.set_route_passenger_fare(route_id, walk - step)
		for twice in 2:
			for kind in ["Car", "Walk"]:
				if not await tap_fare(row, kind + ("Up" if limit else "Down")):
					return false
			if not check_quote(
				row,
				ledger,
				route_id,
				car,
				walk,
				"-88%" if limit else "+50%",
				"-97%" if limit else "+50%"
			):
				return false
	# Finish on a real tap so the next panel has to read this route's overrides.
	ledger.set_route_vehicle_fare(route_id, 13)
	ledger.set_route_passenger_fare(route_id, 5)
	return await tap_fare(row, "CarDown") and await tap_fare(row, "WalkDown")


func tap_fare(row: Control, button: String) -> bool:
	await process_frame
	await process_frame
	var control := ui_control(row, button)
	if not control:
		return fail("Missing fare button " + button)
	return click_control(control, control.size * 0.5, button)


func check_quote(
	row: Control,
	ledger: CompanyLedger,
	route_id: int,
	car: int,
	walk: int,
	car_effect: String,
	walk_effect: String
) -> bool:
	if ledger.vehicle_fare_for(route_id) != car or ledger.passenger_fare_for(route_id) != walk:
		return fail("Expected one fare step per tap within route limits")
	var expected := {
		"CarPrice": "$%d" % car,
		"WalkPrice": "$%d" % walk,
		"CarDemand": car_effect,
		"WalkDemand": walk_effect,
		"VehicleTiers": "2× $%d · 3× $%d" % [car * 2, car * 3]
	}
	for key: String in expected:
		var label := ui_label(row, key)
		if label.text != expected[key]:
			return fail("%s shows %s, expected %s" % [key, label.text, expected[key]])
	return true
