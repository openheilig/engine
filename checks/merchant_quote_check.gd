extends "res://checks/check.gd"
const Quote := preload("res://world/merchant_quote.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var balance := Sacred.Balance.new(install)
	if not expect(balance.found, "owned balance data mounts"):
		finish()
		return
	var item := ItemInstances.Instance.new()
	item.native_inline.resize(ItemInstances.NATIVE_PAYLOAD_SIZE)
	item.native_inline.encode_u32(8, 600)
	for row: Array in [[1.0, 878, 209], [2.28, 384, 114]]:
		expect(Quote.price(item, balance, row[0], 0, 2, 18, true) == row[1],
			"buy quote uses the source region divisor and Trading spread")
		expect(Quote.price(item, balance, row[0], 0, 2, 18, false) == row[2],
			"sell quote also applies the source level and Charisma curve")
	expect(Quote.price(item, balance, 1.0, 25, 2, 18, true) \
		< Quote.price(item, balance, 1.0, 0, 2, 18, true),
		"Trading reduces the purchase premium")
	var socket := PackedByteArray()
	socket.resize(ItemInstances.NATIVE_PAYLOAD_SIZE)
	socket.encode_u32(8, 520)
	item.native_modifiers.append(socket)
	expect(Quote.price(item, balance, 1.0, 0, 2, 18, true) == 1639
		and Quote.price(item, balance, 1.0, 0, 2, 18, false) == 300,
		"socket prices are added before either quote is computed")
	expect(Quote.price(item, balance, 0.0, 0, 2, 18, true) < 0,
		"missing region factor cannot become a valid quote")
	item.native_modifiers[0] = socket.slice(0, 11)
	expect(Quote.price(item, balance, 1.0, 0, 2, 18, false) < 0,
		"truncated item modifiers cannot be priced")
	finish()
