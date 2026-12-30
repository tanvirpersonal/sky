extends RefCounted

## KSP-Style Articulated Folding/Unfolding Antenna Rig & CommNet Link Engine
## Pure RefCounted module (zero autoload dependencies) shared across VAB Hangar, Flight, and unit tests.
##
## Supports 4 mechanical deploy choreographies exported from Blender 5.3 in deployed (t=1.0) rest pose:
##   - "petal_dish"     (science_dish)  : Arm swings out -> 8 parabolic petals bloom -> Cassegrain feed extends
##   - "whip"           (antenna_whip)  : 5 nested whip stages telescope sequentially out of canister
##   - "clamshell"      (antenna_dts)   : Twin bay doors swing open -> arm swings out -> origami wings unfold
##   - "relay_umbrella" (antenna_relay) : Mast elevates -> 8 golden umbrella petals bloom -> feed tower extends
##
## Also implements authentic KSP CommNet signal propagation, antenna power combining, and planetary occlusion.

const INTERNAL_POD_RANGE_M: float = 25000.0 # Built-in short-range pad/LEO capsule transponder (25 km)


static func _sstep(edge0: float, edge1: float, x: float) -> float:
	if edge1 <= edge0:
		return 1.0 if x >= edge1 else 0.0
	var u: float = clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)


static func _cap(n: Node) -> Dictionary:
	if not (n is Node3D):
		return {}
	var nd := n as Node3D
	return {
		"node": nd,
		"pos": nd.position,
		"basis": nd.basis,
		"scale": nd.scale,
	}


static func bind_antenna_rig(model: Node3D, anim_kind: String) -> Dictionary:
	if model == null or anim_kind == "":
		return {}
	var rig := {
		"kind": anim_kind,
		"valid": false,
		"nodes": {},
		"petals": [],
		"whips": [],
		"break_nodes": [],
	}
	var nodes: Dictionary = rig["nodes"]
	var break_nodes: Array = rig["break_nodes"]

	match anim_kind:
		"petal_dish":
			var arm := model.find_child("AntArm", true, false)
			var hub := model.find_child("AntDishHub", true, false)
			var feed := model.find_child("AntFeed", true, false)
			if arm is Node3D:
				nodes["arm"] = _cap(arm)
				break_nodes.append(arm)
			if hub is Node3D:
				nodes["hub"] = _cap(hub)
			if feed is Node3D:
				nodes["feed"] = _cap(feed)
			var petals: Array = rig["petals"]
			for k in range(8):
				var p := model.find_child("AntPetal_%d" % k, true, false)
				if p is Node3D:
					petals.append(_cap(p))
			rig["valid"] = nodes.has("arm") and not petals.is_empty()

		"whip":
			var whips: Array = rig["whips"]
			for k in range(1, 6):
				var w := model.find_child("WhipSeg_%d" % k, true, false)
				if w is Node3D:
					whips.append(_cap(w))
					if k == 1:
						break_nodes.append(w)
			rig["valid"] = whips.size() >= 3

		"clamshell":
			for pair in [
				["door_l", "ClamDoorL"],
				["door_r", "ClamDoorR"],
				["arm", "AntArm"],
				["hub", "AntDishHub"],
				["wing_l", "DishWingL"],
				["wing_r", "DishWingR"],
			]:
				var nd := model.find_child(pair[1], true, false)
				if nd is Node3D:
					nodes[pair[0]] = _cap(nd)
					if pair[0] == "arm":
						break_nodes.append(nd)
			rig["valid"] = nodes.has("arm") and nodes.has("door_l") and nodes.has("door_r")

		"relay_umbrella":
			var mast := model.find_child("RelayMast", true, false)
			var feed := model.find_child("AntFeed", true, false)
			if mast is Node3D:
				nodes["mast"] = _cap(mast)
				break_nodes.append(mast)
			if feed is Node3D:
				nodes["feed"] = _cap(feed)
			var petals: Array = rig["petals"]
			for k in range(8):
				var p := model.find_child("RelayPetal_%d" % k, true, false)
				if p is Node3D:
					petals.append(_cap(p))
			rig["valid"] = nodes.has("mast") and not petals.is_empty()

	return rig


static func apply_pose(rig: Dictionary, deploy_t: float, broken: bool = false) -> void:
	if rig.is_empty() or not bool(rig.get("valid", false)):
		return
	var break_nodes: Array = rig.get("break_nodes", [])
	for bn in break_nodes:
		if bn is Node3D and is_instance_valid(bn):
			(bn as Node3D).visible = not broken
	if broken:
		return

	var t: float = clampf(deploy_t, 0.0, 1.0)
	var kind: String = str(rig.get("kind", ""))
	var nodes: Dictionary = rig["nodes"]

	match kind:
		"petal_dish":
			# Phase 1: Boom swings out from hull (0.00 -> 0.48)
			# Phase 2: 8 curved parabolic petals bloom open (0.36 -> 0.86)
			# Phase 3: Cassegrain feed horn telescopes to focal point (0.68 -> 1.00)
			var arm_t: float = _sstep(0.00, 0.48, t)
			var petal_t: float = _sstep(0.36, 0.86, t)
			var feed_t: float = _sstep(0.68, 1.00, t)

			if nodes.has("arm"):
				var c: Dictionary = nodes["arm"]
				var nd: Node3D = c["node"]
				if is_instance_valid(nd):
					nd.basis = (c["basis"] as Basis) * Basis(Vector3.BACK, deg_to_rad(70.0 * (1.0 - arm_t)))
			if nodes.has("hub"):
				var c: Dictionary = nodes["hub"]
				var nd: Node3D = c["node"]
				if is_instance_valid(nd):
					# Keeps closed petal tulip pointing straight vertically (+Y) along hull when arm is stowed!
					nd.basis = (c["basis"] as Basis) * Basis(Vector3.BACK, deg_to_rad(-22.0 * (1.0 - arm_t)))
			var fold_rad: float = deg_to_rad(66.0 * (1.0 - petal_t))
			for pc in rig["petals"]:
				var pnd: Node3D = pc["node"]
				if is_instance_valid(pnd):
					pnd.basis = (pc["basis"] as Basis) * Basis(Vector3.BACK, fold_rad)
			if nodes.has("feed"):
				var c: Dictionary = nodes["feed"]
				var nd: Node3D = c["node"]
				if is_instance_valid(nd):
					var bs: Vector3 = c["scale"]
					nd.scale = Vector3(bs.x, bs.y * lerpf(0.34, 1.0, feed_t), bs.z)

		"whip":
			# 5 physically nested segments telescope sequentially out of the canister!
			var whips: Array = rig["whips"]
			var n: int = whips.size()
			for i in range(n):
				var wc: Dictionary = whips[i]
				var nd: Node3D = wc["node"]
				if not is_instance_valid(nd):
					continue
				var t0: float = float(i) * 0.16
				var t1: float = minf(t0 + 0.36, 1.0)
				var st: float = _sstep(t0, t1, t)
				var bpos: Vector3 = wc["pos"]
				var stowed_x: float = 0.04 if i == 0 else 0.01
				nd.position = Vector3(lerpf(stowed_x, bpos.x, st), bpos.y, bpos.z)

		"clamshell":
			# Phase 1: Twin bay doors swing open 118 deg (0.00 -> 0.36)
			# Phase 2: Boom swings out 90 deg while dish hub counter-rotates (0.28 -> 0.74)
			# Phase 3: Tri-fold origami side wings unfold flat 172 deg (0.64 -> 1.00)
			var door_t: float = _sstep(0.00, 0.36, t)
			var arm_t: float = _sstep(0.28, 0.74, t)
			var wing_t: float = _sstep(0.64, 1.00, t)

			if nodes.has("door_l"):
				var c: Dictionary = nodes["door_l"]
				var nd: Node3D = c["node"]
				if is_instance_valid(nd):
					nd.basis = (c["basis"] as Basis) * Basis(Vector3.UP, deg_to_rad(-118.0 * (1.0 - door_t)))
			if nodes.has("door_r"):
				var c: Dictionary = nodes["door_r"]
				var nd: Node3D = c["node"]
				if is_instance_valid(nd):
					nd.basis = (c["basis"] as Basis) * Basis(Vector3.UP, deg_to_rad(118.0 * (1.0 - door_t)))
			if nodes.has("arm"):
				var c: Dictionary = nodes["arm"]
				var nd: Node3D = c["node"]
				if is_instance_valid(nd):
					nd.basis = (c["basis"] as Basis) * Basis(Vector3.BACK, deg_to_rad(90.0 * (1.0 - arm_t)))
			if nodes.has("hub"):
				var c: Dictionary = nodes["hub"]
				var nd: Node3D = c["node"]
				if is_instance_valid(nd):
					nd.basis = (c["basis"] as Basis) * Basis(Vector3.BACK, deg_to_rad(-90.0 * (1.0 - arm_t)))
					# Tuck folded dish slightly deeper into the clamshell cavity so closed bay doors seal 100% flush!
					var bpos: Vector3 = c["pos"]
					nd.position = bpos + Vector3(0.0, 0.055 * (1.0 - arm_t), 0.0)
			if nodes.has("wing_l"):
				var c: Dictionary = nodes["wing_l"]
				var nd: Node3D = c["node"]
				if is_instance_valid(nd):
					nd.basis = (c["basis"] as Basis) * Basis(Vector3.UP, deg_to_rad(-172.0 * (1.0 - wing_t)))
			if nodes.has("wing_r"):
				var c: Dictionary = nodes["wing_r"]
				var nd: Node3D = c["node"]
				if is_instance_valid(nd):
					nd.basis = (c["basis"] as Basis) * Basis(Vector3.UP, deg_to_rad(172.0 * (1.0 - wing_t)))

		"relay_umbrella":
			# Phase 1: Elevation mast telescopes up out of gold plinth (0.00 -> 0.42)
			# Phase 2: 8 giant golden parabolic umbrella petals blossom open (0.30 -> 0.84)
			# Phase 3: Deep-space Cassegrain feed tower extends to focus (0.66 -> 1.00)
			var mast_t: float = _sstep(0.00, 0.42, t)
			var petal_t: float = _sstep(0.30, 0.84, t)
			var feed_t: float = _sstep(0.66, 1.00, t)

			if nodes.has("mast"):
				var c: Dictionary = nodes["mast"]
				var nd: Node3D = c["node"]
				if is_instance_valid(nd):
					var bpos: Vector3 = c["pos"]
					nd.position = Vector3(bpos.x, lerpf(0.04, bpos.y, mast_t), bpos.z)
			var fold_rad: float = deg_to_rad(68.0 * (1.0 - petal_t))
			for pc in rig["petals"]:
				var pnd: Node3D = pc["node"]
				if is_instance_valid(pnd):
					pnd.basis = (pc["basis"] as Basis) * Basis(Vector3.BACK, fold_rad)
			if nodes.has("feed"):
				var c: Dictionary = nodes["feed"]
				var nd: Node3D = c["node"]
				if is_instance_valid(nd):
					var bs: Vector3 = c["scale"]
					nd.scale = Vector3(bs.x, bs.y * lerpf(0.42, 1.0, feed_t), bs.z)


static func combine_antenna_powers(powers: Array[float]) -> float:
	## Authentic KSP CommNet combinable antenna power formula:
	##   P_total = P_strongest * (sum(P_i) / P_strongest) ^ 0.75
	if powers.is_empty():
		return INTERNAL_POD_RANGE_M
	var p_max: float = 0.0
	var p_sum: float = 0.0
	for p in powers:
		if p > 0.0:
			p_sum += p
			p_max = maxf(p_max, p)
	if p_max <= 0.0:
		return INTERNAL_POD_RANGE_M
	var combined: float = p_max * pow(p_sum / p_max, 0.75)
	return maxf(combined, INTERNAL_POD_RANGE_M)


static func is_line_occluded_by_sphere(p0_d: PackedFloat64Array, p1_d: PackedFloat64Array,
		center_d: PackedFloat64Array, occluder_r: float) -> bool:
	## 64-bit segment-vs-sphere occlusion check (KSP CommNet planetary horizon blocking).
	if p0_d.size() < 3 or p1_d.size() < 3 or center_d.size() < 3 or occluder_r <= 1.0:
		return false
	var dx: float = p1_d[0] - p0_d[0]
	var dy: float = p1_d[1] - p0_d[1]
	var dz: float = p1_d[2] - p0_d[2]
	var seg_len_sq: float = dx * dx + dy * dy + dz * dz
	if seg_len_sq < 1.0:
		return false
	var fx: float = center_d[0] - p0_d[0]
	var fy: float = center_d[1] - p0_d[1]
	var fz: float = center_d[2] - p0_d[2]
	var t: float = (fx * dx + fy * dy + fz * dz) / seg_len_sq
	# Only occludes if the closest point along the ray lies strictly between vessel and Terra!
	if t <= 0.0 or t >= 1.0:
		return false
	var cx: float = p0_d[0] + dx * t - center_d[0]
	var cy: float = p0_d[1] + dy * t - center_d[1]
	var cz: float = p0_d[2] + dz * t - center_d[2]
	var closest_sq: float = cx * cx + cy * cy + cz * cz
	return closest_sq < (occluder_r * occluder_r)


static func compute_commnet_link(vessel_pos_d: PackedFloat64Array, terra_pos_d: PackedFloat64Array,
		dominant_body, active_powers: Array[float], has_active_relay: bool,
		has_stowed_antennas: bool = false) -> Dictionary:
	## Computes authentic KSP CommNet link strength [0..1], range, occlusion, and link status.
	var range_m: float = combine_antenna_powers(active_powers)
	var dist_m: float = 0.0
	if vessel_pos_d.size() == 3 and terra_pos_d.size() == 3:
		var rx: float = vessel_pos_d[0] - terra_pos_d[0]
		var ry: float = vessel_pos_d[1] - terra_pos_d[1]
		var rz: float = vessel_pos_d[2] - terra_pos_d[2]
		dist_m = sqrt(rx * rx + ry * ry + rz * rz)
		# Subtract Terra radius so launchpad / low Terra orbit distance measures from ground station network!
		if dominant_body != null and str(dominant_body.id) == "terra":
			dist_m = maxf(0.0, dist_m - float(dominant_body.radius))

	# Planetary occlusion behind a non-Terra moon/planet (e.g., far side of Luna, Ares, Cryon!)
	var occluded: bool = false
	if dominant_body != null and not bool(dominant_body.is_star) and str(dominant_body.id) != "terra":
		var occ_mult: float = 0.90 if bool(dominant_body.has_atmosphere) else 0.95
		occluded = is_line_occluded_by_sphere(
			vessel_pos_d, terra_pos_d, dominant_body.pos_d, float(dominant_body.radius) * occ_mult
		)

	if occluded:
		return {
			"signal": 0.0,
			"distance_m": dist_m,
			"range_m": range_m,
			"occluded": true,
			"status": "OCCLUDED",
		}

	if dist_m >= range_m:
		return {
			"signal": 0.0,
			"distance_m": dist_m,
			"range_m": range_m,
			"occluded": false,
			"status": "STOWED" if has_stowed_antennas else "NO SIGNAL",
		}

	# Exact KSP CommNet cubic signal falloff curve: s = (3 - 2*x) * x^2 where x = 1 - d / R
	var x: float = clampf(1.0 - (dist_m / maxf(range_m, 1.0)), 0.0, 1.0)
	var sig_val: float = (3.0 - 2.0 * x) * x * x
	var status: String = "LOCAL"
	if not active_powers.is_empty():
		status = "RELAY" if has_active_relay else "DIRECT"
	return {
		"signal": clampf(sig_val, 0.0, 1.0),
		"distance_m": dist_m,
		"range_m": range_m,
		"occluded": false,
		"status": status,
	}


static func format_range_m(range_m: float) -> String:
	if range_m >= 1.0e9:
		return "%.1f Gm" % (range_m / 1.0e9)
	if range_m >= 1.0e6:
		return "%.1f Mm" % (range_m / 1.0e6)
	if range_m >= 1.0e3:
		return "%.0f km" % (range_m / 1.0e3)
	return "%.0f m" % range_m
