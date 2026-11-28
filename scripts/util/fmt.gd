class_name Fmt
extends RefCounted
## Number formatting for chunky pixel displays.


## 1234 -> "1,234"; 12_345_678 -> "12.3M" once it gets long.
static func coins(n: int, max_digits := 7) -> String:
	var neg := n < 0
	var v := absi(n)
	var s := ""
	if str(v).length() <= max_digits:
		s = group(v)
	else:
		var units := ["K", "M", "B", "T", "Q"]
		var f := float(v)
		var u := -1
		while f >= 1000.0 and u < units.size() - 1:
			f /= 1000.0
			u += 1
		s = ("%.2f" % f if f < 10.0 else ("%.1f" % f if f < 100.0 else "%d" % int(f))) + units[u]
	return ("-" if neg else "") + s


static func group(v: int) -> String:
	var raw := str(v)
	var out := ""
	var count := 0
	for i in range(raw.length() - 1, -1, -1):
		out = raw[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return out
