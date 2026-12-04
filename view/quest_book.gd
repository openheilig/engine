extends Control
## UI_WND_QUESTBOOK: six mounted 256px sheets; quest data belongs to the session.
signal closed
var _index := ItemList.new()
var _title := Label.new()
var _body := Label.new()
var _number := Label.new()
var _back := Button.new()
var _next := Button.new()
var _pages := PackedStringArray()
var _entries: Array[Dictionary] = []
var _quest := -1
var _page := 0
var _pak: Sacred.Pak
var _ui: UiElements
var _paper := Control.new()
var _loaded := false
const INK := Color(0.15,0.10,0.20)

func _init() -> void:
	size = Vector2(1024,768)
	add_child(_paper)
	_label("Paths of Destiny", Rect2(149,150,319,52), 25)
	place(_index, Rect2(154,215,313,344))
	_index.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
	_index.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_index.add_theme_color_override("font_color", INK)
	_index.item_selected.connect(_select)
	place(_title,Rect2(542,150,311,54)); _title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_color_override("font_color",Color.DARK_RED); _title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	place(_body,Rect2(548,215,297,328)); _body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.vertical_alignment = VERTICAL_ALIGNMENT_TOP; _body.add_theme_color_override("font_color",INK)
	place(_number,Rect2(622,565,140,48)); _number.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER; _number.add_theme_color_override("font_color",INK)
	_button(_back,"‹",Rect2(550,567,45,42),func(): _show_page(_page-1))
	_button(_next,"›",Rect2(801,567,45,42),func(): _show_page(_page+1))
	_button(Button.new(),"×",Rect2(862,128,32,32),func(): closed.emit())

func place(node: Control, rect: Rect2) -> void:
	add_child(node); node.position=rect.position; node.size=rect.size

func _label(caption: String, rect: Rect2, pixels: int) -> void:
	var label:=Label.new(); label.text=caption; label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color",Color.DARK_RED); label.add_theme_font_size_override("font_size",pixels); place(label,rect)

func _button(button:Button, caption:String, rect:Rect2, action:Callable) -> void:
	button.text=caption; button.flat=true; button.add_theme_color_override("font_color", INK); place(button,rect); button.pressed.connect(action)

func configure(pak: Sacred.Pak, ui: UiElements) -> void:
	_pak = pak
	_ui = ui

func focus_entries() -> void:
	_index.grab_focus()

func turn_page(direction: int) -> void:
	_show_page(_page + direction)

func jump_page(last: bool) -> void:
	_show_page(_pages.size() - 1 if last else 0)


func set_entries(entries: Array[Dictionary]) -> void:
	if not _loaded and _pak!=null:
		for i in 6:
			var name:="GUI_BOOK_BASE%d.TGA" % (i+1)
			var id:=Sacred.TextureFormat.find_model_texture(_pak,name)
			var img:=Sacred.decode_texture(_pak,id) if id>=0 else null
			if img==null: push_error("Missing quest book sheet: "+name); continue
			var tile:=TextureRect.new(); tile.texture=ImageTexture.create_from_image(img); tile.position=Vector2(128+256*(i%3),128+256*(i/3)); tile.mouse_filter=Control.MOUSE_FILTER_IGNORE; _paper.add_child(tile)
		# 8552FA2 overlays four paper strips on each half of the leather cover.
		var cache := {}
		for side in 2:
			for part in 4:
				var id := 1448 + side*4 + part
				var atlas := AtlasTexture.new()
				atlas.atlas = _ui.sheet(id, _pak, cache)
				var region := _ui.rect(id)
				atlas.region = Rect2(region.position, region.size + Vector2i.ONE)
				var tile := TextureRect.new()
				tile.texture = atlas
				tile.position = Vector2(128 + side*384 + (256 if part >= 2 else 0), 128 + (part%2)*256)
				tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_paper.add_child(tile)
		_loaded=true
	var retained_page:=_page
	var retained_quest:=_quest
	_entries=entries; _index.clear(); var selected:=0
	for i in entries.size():
		var entry := entries[i]
		var suffix := " (failed)" if entry.get("failed", false) else (" (completed)" if entry.done else "")
		_index.add_item(str(entry.title) + suffix)
		if entry.id == _quest: selected = i
	if not entries.is_empty(): _index.select(selected)
	_select(selected)
	if _quest==retained_quest: _show_page(retained_page)

func _select(i:int) -> void:
	_pages.clear(); _quest=-1; _title.text="Quest journal"
	if i < _entries.size():
		var entry:=_entries[i]; _quest=entry.id; _title.text=entry.title
		for text:String in entry.pages: _paginate(text)
	if _pages.is_empty(): _pages.append("No journal entries yet." if _quest<0 else _title.text)
	_show_page(0)

func _paginate(text:String) -> void:
	var font:=_body.get_theme_font("font");var px:=_body.get_theme_font_size("font_size")
	var page:=""
	for line in text.split("\n"):
		for word in line.split(" ",false):
			var candidate:=page+("" if page.is_empty() or page.ends_with("\n") else " ")+word
			if not page.is_empty() and font.get_multiline_string_size(candidate,HORIZONTAL_ALIGNMENT_LEFT,_body.size.x,px).y > 285:
				_pages.append(page.strip_edges()); page=word
			else: page=candidate
		page+="\n"
	if not page.strip_edges().is_empty(): _pages.append(page.strip_edges())

func _show_page(n:int) -> void:
	if _pages.is_empty(): return
	_page=clampi(n,0,_pages.size()-1); _body.text=_pages[_page]; _number.text="%d / %d"%[_page+1,_pages.size()]; _back.disabled=_page==0; _next.disabled=_page==_pages.size()-1
