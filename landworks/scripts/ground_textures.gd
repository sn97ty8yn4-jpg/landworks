# The supplied ground textures (assets/ground): two tiling colour maps and
# two grass overlays with alpha. Read from the PNG at run time, as the
# models are (model_library.gd), so nothing needs importing; each is loaded
# once and mipmapped. A missing file gives null and the caller draws its
# own colour instead.
extends RefCounted

const DIR := "res://landworks/assets/ground/"

static var _cache := {}

static func tile(name: String) -> Texture2D:
	if _cache.has(name):
		return _cache[name]
	var path := DIR + name + ".png"
	var texture: Texture2D = null
	if FileAccess.file_exists(path):
		var image := Image.load_from_file(path)
		if image != null and not image.is_empty():
			# Halved: 1254 px over 2 m is far finer than the screen shows,
			# and a quarter of the memory.
			if image.get_width() > 1024:
				image.resize(image.get_width() / 2, image.get_height() / 2, Image.INTERPOLATE_LANCZOS)
			image.generate_mipmaps()
			texture = ImageTexture.create_from_image(image)
	_cache[name] = texture
	return texture

# The mean colour of a tile, to grade drawn colours toward it.
static func mean(name: String) -> Color:
	var texture := tile(name)
	if texture == null:
		return Color(0, 0, 0, 0)
	var image := texture.get_image()
	image.resize(8, 8, Image.INTERPOLATE_BILINEAR)
	var sum := Color(0, 0, 0, 0)
	for y in 8:
		for x in 8:
			sum += image.get_pixel(x, y)
	return sum / 64.0
